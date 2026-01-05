#!/bin/bash

echo -e "\033[1;33m[NEXUS] INITIATING EMERGENCY REPAIR...\033[0m"

# ==============================================================================
# 1. THE DATABASE REPAIR TOOL
# ==============================================================================
cat << 'EOF' > repair_db.py
import sqlite3
import os

DB_PATH = os.path.expanduser("~/deathstar/seen.db")

def repair():
    if not os.path.exists(DB_PATH):
        print("❌ No Database Found.")
        return

    conn = sqlite3.connect(DB_PATH)
    c = conn.cursor()
    
    # 1. Fix Null Statuses
    print("🔧 Scanning for invisible targets...")
    c.execute("SELECT count(*) FROM auctions WHERE triage_status IS NULL")
    count = c.fetchone()[0]
    
    if count > 0:
        print(f"⚠️ Found {count} invisible items. Fixing...")
        c.execute("UPDATE auctions SET triage_status = 'Untriaged' WHERE triage_status IS NULL")
        conn.commit()
        print("✅ Targets revealed.")
    else:
        print("✅ No null statuses found.")

    # 2. Verify Schema
    print("🔧 Verifying schema integrity...")
    try:
        c.execute("ALTER TABLE auctions ADD COLUMN category TEXT")
    except: pass
    
    conn.commit()
    conn.close()
    print("🚀 REPAIR COMPLETE. REFRESH YOUR BROWSER.")

if __name__ == "__main__":
    repair()
EOF

# Run the repair immediately
python3 repair_db.py

# ==============================================================================
# 2. THE HUNTER PATCH (Smart Upsert)
# ==============================================================================
echo -e "\033[1;33m[NEXUS] PATCHING HUNTER LOGIC (PRESERVING DATA)...\033[0m"

cat << 'EOF' > /home/flintx/deathstar/hunt_core.py
import cloudscraper
from bs4 import BeautifulSoup
import sqlite3
import time
import random
import json
from datetime import datetime
import re
import os

# --- CONFIG ---
DB_PATH = os.path.expanduser("~/deathstar/seen.db")
BASE_URL = "https://www.publicsurplus.com/sms/browse/search"
HEADERS = {
    "user-agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.114 Safari/537.36",
    "accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8",
}
scraper = cloudscraper.create_scraper()

CAT_MAP = {
    "Computers": 1, "Heavy Equipment": 17, "Motor Pool": 4, "Aviation": 19,
    "Industrial": 6, "Marine": 20, "Tools/Machinery": 15, "Electronics": 2,
    "Building Materials": 10, "Office Equip": 12, "Furniture": 14, "Airport": 22,
    "Animals/Livestock": 24, "Clothing": 16, "Collectibles": 18, "Food Service": 7,
    "For Children": 28, "Housewares": 27
}

def parse_money(text):
    if not text or "No bids" in text: return 0.0
    try: return float(text.replace("$","").replace(",","").strip())
    except: return 0.0

def scrape_details(url):
    try:
        resp = scraper.get(url, headers=HEADERS, timeout=15)
        soup = BeautifulSoup(resp.text, "html.parser")
        
        # 1. END TIME
        end_time = "N/A"
        ends_label = soup.find(string=re.compile("Auction Ends"))
        if ends_label:
            parent = ends_label.find_parent('div')
            if parent:
                value_div = parent.find_next_sibling('div')
                if value_div: end_time = value_div.get_text(strip=True)

        # 2. LOCATION & AGENCY
        city, agency = "Unknown", "Unknown"
        loc_label = soup.find(string=re.compile("Pick-up Location"))
        if loc_label:
            parent = loc_label.find_parent('div')
            if parent:
                info_div = parent.find_next_sibling('div')
                if info_div:
                    agency_tag = info_div.find('a')
                    if agency_tag: agency = agency_tag.get_text(strip=True)
                    else: agency = info_div.get_text(separator="\n", strip=True).split('\n')[0]

                    full_text = info_div.get_text(" ", strip=True)
                    match = re.search(r'([^,]+),\s*([A-Z]{2})\s+(\d{5})', full_text)
                    if match:
                        pre_comma = match.group(1).strip()
                        state = match.group(2)
                        words = pre_comma.split()
                        if len(words) >= 2: city = f"{words[-2]} {words[-1]}, {state}"
                        else: city = f"{pre_comma}, {state}"
                    else: city = full_text.replace(agency, "").strip()[:40]

        # 3. PHOTOS
        photos = []
        iframe = soup.find('iframe', src=re.compile(r'/sms/auction/auctiongallery'))
        if iframe:
            g_url = "https://www.publicsurplus.com" + iframe['src']
            try:
                g_resp = scraper.get(g_url, headers=HEADERS, timeout=10)
                urls = re.findall(r'sUrl:"(https.*?)"', g_resp.text)
                photos = list(set([u.replace('\\/', '/') for u in urls]))
            except: pass
            
        return end_time, city, agency, json.dumps(photos)
    except: return "N/A", "Unknown", "Unknown", "[]"

def execute_web_mission(profile, radius, end_hours, start_hours, sectors, logger):
    logger(f"🚀 MISSION STARTED: {profile}")
    
    conn = sqlite3.connect(DB_PATH)
    c = conn.cursor()
    # Ensure table exists with correct defaults
    c.execute('''CREATE TABLE IF NOT EXISTS auctions (
        auction_id TEXT PRIMARY KEY, title TEXT, current_bid REAL,
        location TEXT, end_time TEXT, link TEXT, seen_at INTEGER,
        my_notes TEXT, city TEXT, agency TEXT, photos TEXT,
        triage_status TEXT DEFAULT 'Untriaged', category TEXT
    )''')
    conn.commit()
    conn.close()

    for cat_name in sectors:
        cat_id = CAT_MAP.get(cat_name, 1)
        logger(f"\n--- SCANNING SECTOR: {cat_name.upper()} ---")
        
        for page in range(5): 
            params = {
                "posting": "y", "page": page, "catId": cat_id, 
                "milesLocation": radius, "zipCode": "95380",
                "endHours": end_hours, "startHours": start_hours
            }
            
            try:
                resp = scraper.get(BASE_URL, headers=HEADERS, params=params, timeout=20)
                soup = BeautifulSoup(resp.text, "html.parser")
                rows = soup.find_all("tr", id=re.compile(r"searchList$"))
                
                if not rows: 
                    logger(f"  > Page {page+1}: Sector Clear.")
                    break
                
                logger(f"  > Page {page+1}: Analyzing {len(rows)} signals...")
                
                for row in rows:
                    try:
                        aid = row.find('td').get_text(strip=True)
                        link = row.select_one('td:nth-of-type(2) a')
                        if not link: continue
                        
                        title = link.get_text(strip=True)
                        full_link = "https://www.publicsurplus.com" + link["href"]
                        bid = parse_money(row.select_one('td:nth-of-type(6)').get_text(strip=True))
                        
                        # SMART UPSERT LOGIC
                        # 1. Check if exists
                        conn = sqlite3.connect(DB_PATH)
                        c = conn.cursor()
                        c.execute("SELECT triage_status FROM auctions WHERE auction_id=?", (aid,))
                        existing = c.fetchone()
                        
                        if existing:
                            # Update only dynamic fields (Price, Time, Seen)
                            # DO NOT TOUCH STATUS OR NOTES
                            c.execute("""
                                UPDATE auctions SET 
                                    current_bid=?, seen_at=?, end_time=?, category=?
                                WHERE auction_id=?
                            """, (bid, int(time.time()), "PENDING_UPDATE", cat_name, aid))
                            conn.commit()
                            conn.close()
                            continue
                            
                        # 2. Insert New
                        logger(f"    + NEW TARGET: {title[:40]}... (${bid})")
                        end_time, city, agency, photos = scrape_details(full_link)
                        
                        c.execute("""
                            INSERT INTO auctions 
                            (auction_id, title, current_bid, location, end_time, link, seen_at, city, agency, photos, category, triage_status)
                            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Untriaged')
                        """, (aid, title, bid, "WebScan", end_time, full_link, int(time.time()), city, agency, photos, cat_name))
                        conn.commit()
                        conn.close()
                        time.sleep(1)
                        
                    except Exception as e: pass
            except Exception as e:
                logger(f"  ! ERROR: {str(e)}")
                break
                
    logger("\n✅ MISSION COMPLETE. RETURNING TO BASE.")
EOF

echo -e "\033[1;32m[NEXUS] REPAIR COMPLETE.\033[0m"
echo "1. Refresh your browser (The items should appear now)."
echo "2. The Hunter is now patched to prevent invisible items in the future."
