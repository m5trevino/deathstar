#!/usr/bin/env python3
import cloudscraper
from bs4 import BeautifulSoup
import sqlite3
import time
import random
import json
from datetime import datetime
import re
import os
import sys
import subprocess
from tqdm import tqdm
from colorama import Fore, Style, init
import questionary 
import pytz

# IMPORT CORE LOGIC TO AVOID DUPLICATION
try:
    import hunt_core
except ImportError:
    print("CRITICAL: hunt_core.py not found.")
    sys.exit(1)

init(autoreset=True)

# --- CONFIG ---
DB_PATH = os.path.expanduser("~/deathstar/seen.db")
ZIP_CODE = "95380"
MAX_PAGES = 10
REFRESH_MINUTES = 25

def log(msg, type="INFO"):
    ts = datetime.now().strftime("%H:%M:%S")
    color = Fore.CYAN
    if type == "SUCCESS": color = Fore.GREEN
    elif type == "WARN": color = Fore.YELLOW
    elif type == "ERROR": color = Fore.RED
    elif type == "SYSTEM": color = Fore.MAGENTA
    print(f"{color}[{ts}] {msg}")

def init_db():
    if not os.path.exists(os.path.dirname(DB_PATH)):
        os.makedirs(os.path.dirname(DB_PATH))
    conn = sqlite3.connect(DB_PATH)
    c = conn.cursor()
    c.execute('''
        CREATE TABLE IF NOT EXISTS auctions (
            auction_id TEXT PRIMARY KEY, title TEXT, current_bid REAL,
            location TEXT, end_time TEXT, link TEXT, seen_at INTEGER,
            my_notes TEXT, city TEXT, agency TEXT, photos TEXT,
            triage_status TEXT DEFAULT 'Untriaged',
            model_number TEXT DEFAULT '',
            service_tag TEXT DEFAULT '',
            user_rating INTEGER DEFAULT 0,
            compare_group TEXT DEFAULT ''
        )
    ''')
    try: c.execute("ALTER TABLE auctions ADD COLUMN category TEXT")
    except: pass
    conn.commit()
    conn.close()

def clean_graveyard():
    log("--- INITIATING GRAVEYARD PURGE PROTOCOL ---", "SYSTEM")
    conn = sqlite3.connect(DB_PATH)
    c = conn.cursor()
    c.execute("SELECT auction_id, end_time, triage_status FROM auctions")
    rows = c.fetchall()
    
    ids_to_purge = []
    skipped = 0
    
    tz_map = { 'EST':'US/Eastern', 'EDT':'US/Eastern', 'CST':'US/Central', 'CDT':'US/Central', 'MST':'US/Mountain', 'MDT':'US/Mountain', 'PST':'US/Pacific', 'PDT':'US/Pacific' }
    pacific = pytz.timezone('US/Pacific')
    now = datetime.now(pacific)
    
    for aid, end_str, status in rows:
        should_purge = False
        if not end_str or end_str in ["N/A", "Error", "Unknown"]:
            should_purge = True
        else:
            try:
                parts = end_str.strip().split()
                if len(parts) > 1 and parts[-1] in tz_map:
                    dt = datetime.strptime(" ".join(parts[:-1]), "%b %d, %Y %I:%M %p")
                    auction_tz = pytz.timezone(tz_map[parts[-1]])
                    item_end = auction_tz.localize(dt).astimezone(pacific)
                    if item_end < now: should_purge = True
                else: should_purge = True
            except: should_purge = True
        
        if should_purge:
            if status == 'Bidding': skipped += 1
            else: ids_to_purge.append(aid)
            
    if ids_to_purge:
        c.executemany("DELETE FROM auctions WHERE auction_id=?", [(i,) for i in ids_to_purge])
        conn.commit()
        log(f"PURGED {len(ids_to_purge)} EXPIRED TARGETS.", "SUCCESS")
    else:
        log("NO EXPIRED TARGETS FOUND.", "INFO")
    conn.close()

def process_category(cat_name, cat_id, radius, end_hours, start_hours):
    log(f"--- SCANNING SECTOR: {cat_name.upper()} ---", "SYSTEM")
    
    for page in range(MAX_PAGES):
        params = {
            "posting": "y", "page": page, "catId": cat_id, 
            "milesLocation": radius, "zipCode": ZIP_CODE,
            "endHours": end_hours, "startHours": start_hours
        }
        
        try:
            resp = hunt_core.scraper.get(hunt_core.BASE_URL, headers=hunt_core.HEADERS, params=params, timeout=30)
            soup = BeautifulSoup(resp.text, "html.parser")
            rows = soup.find_all("tr", id=re.compile(r"searchList$"))
            
            if not rows: break 
            
            for row in rows:
                try:
                    aid = row.find('td').get_text(strip=True)
                    link = row.select_one('td:nth-of-type(2) a')
                    if not link: continue
                    
                    title = link.get_text(strip=True)
                    full_link = "https://www.publicsurplus.com" + link["href"]
                    bid = hunt_core.parse_money(row.select_one('td:nth-of-type(6)').get_text(strip=True))
                    loc_raw = row.select_one('td:nth-of-type(4)').get_text(strip=True)

                    conn = sqlite3.connect(DB_PATH)
                    exists = conn.execute("SELECT 1 FROM auctions WHERE auction_id=?", (aid,)).fetchone()
                    conn.close()

                    if exists:
                        print(f"{Fore.GREEN}   → KNOWN. Updating: {title[:40]}... ${bid}")
                        conn = sqlite3.connect(DB_PATH)
                        conn.execute("UPDATE auctions SET current_bid=?, seen_at=?, category=? WHERE auction_id=?", (bid, int(time.time()), cat_name, aid))
                        conn.commit(); conn.close()
                        continue 

                    print(f"{Fore.WHITE}--------------------------------------------------")
                    print(f"{Fore.YELLOW}NEW TARGET [{cat_name}]: {Fore.WHITE}{title}")
                    
                    # USE CORE SURGICAL SCRAPER
                    end_time, city, agency, photos, _ = hunt_core.scrape_details(full_link) + (0,) # Handle tuple mismatch if any
                    
                    print(f"   {Fore.CYAN}→ {city} | {agency} | ${bid}")

                    conn = sqlite3.connect(DB_PATH)
                    conn.execute("""
                        INSERT INTO auctions (auction_id, title, current_bid, location, end_time, link, seen_at, city, agency, photos, category) 
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT(auction_id) DO UPDATE SET
                            title=excluded.title, current_bid=excluded.current_bid, end_time=excluded.end_time,
                            city=excluded.city, agency=excluded.agency, photos=excluded.photos, seen_at=excluded.seen_at, category=excluded.category
                    """, (aid, title, bid, loc_raw, end_time, full_link, int(time.time()), city, agency, photos, cat_name))
                    conn.commit(); conn.close()
                    time.sleep(random.uniform(1.5, 3.0))

                except Exception as e: continue
        except Exception as e: break

def main():
    init_db()
    print(f"{Fore.CYAN}{Style.BRIGHT}--- DEATH STAR MISSION COMMAND ---")
    clean_graveyard()

    mission_type = questionary.select(
        "SELECT MISSION PROFILE:",
        choices=[
            "🎯 ORIGINAL SNIPER (600mi / All Time / Computers Only)",
            "⚡ QUICK STRIKE: LOCAL PANIC (100mi / Ends 6h / All Cats)",
            "🥩 FRESH MEAT: REGIONAL (600mi / Listed 24h / All Cats)",
            "💀 THE DAILY GRIND (600mi / Ends 24h / All Cats)",
            "🛠️ MANUAL CONFIGURATION"
        ]
    ).ask()

    radius = 600; end_hours = -1; start_hours = -1; sectors = hunt_core.CAT_MAP.keys()

    if "ORIGINAL SNIPER" in mission_type:
        radius = 600; sectors = ["Computers"]
    elif "QUICK STRIKE" in mission_type:
        radius = 100; end_hours = 6
    elif "FRESH MEAT" in mission_type:
        radius = 600; start_hours = 24
    elif "DAILY GRIND" in mission_type:
        radius = 600; end_hours = 24
    else:
        radius = questionary.select("Select Radius:", choices=["20", "50", "100", "600", "1500"]).ask()
        time_filt = questionary.select("Select Time:", choices=["All (-1)", "End 1h", "End 6h", "End 24h"]).ask()
        if "End 1h" in time_filt: end_hours = 1
        elif "End 6h" in time_filt: end_hours = 6
        elif "End 24h" in time_filt: end_hours = 24
        sel_list = questionary.checkbox("Select Sectors:", choices=list(hunt_core.CAT_MAP.keys())).ask()
        if not sel_list: sys.exit()
        sectors = sel_list

    while True:
        for name in sectors:
            cat_id = hunt_core.CAT_MAP[name]
            process_category(name, cat_id, radius, end_hours, start_hours)
            time.sleep(1)
        
        log("MISSION CYCLE COMPLETE.", "SUCCESS")
        
        next_step = questionary.select("COMMAND DECISION:", choices=["🖥️ Open CLI WAR ROOM", "🌐 Open Web Dashboard", "🔄 Hunt Again", "❌ Exit"]).ask()
        
        if "CLI WAR ROOM" in next_step:
            subprocess.run(["python3", "war_room.py"]); sys.exit()
        elif "Web Dashboard" in next_step:
            print("Start web engine manually: cd web_engine && python3 server.py"); sys.exit()
        elif "Exit" in next_step: sys.exit()
        else:
            log("STANDBY MODE ENGAGED.", "SYSTEM")
            for _ in tqdm(range(REFRESH_MINUTES * 60), desc="RECHARGE", ncols=80, colour='red'): time.sleep(1)

if __name__ == "__main__":
    main()
