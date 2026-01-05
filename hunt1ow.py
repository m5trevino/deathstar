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

# --- CONFIG ---
ZIP = "95380"
RADIUS = 600
DB_PATH = os.path.expanduser("~/deathstar/seen.db")
BASE_URL = "https://www.publicsurplus.com/sms/browse/search"
REFRESH_MINUTES = 25

HEADERS = {
    "user-agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/8.2 Chrome/63.0.3239.111 Safari/537.36",
    "accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8",
}
scraper = cloudscraper.create_scraper()

def init_db():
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
    conn.commit()
    conn.close()

def parse_money(text):
    if not text or "No bids" in text: return 0.0
    return float(text.replace("$","").replace(",","").strip())

def scrape_auction_details(url):
    try:
        resp = scraper.get(url, headers=HEADERS, timeout=45)
        resp.raise_for_status()
        soup = BeautifulSoup(resp.text, "html.parser")
        
        end_time = "N/A"
        ends_header = soup.find('div', class_='auctitle', string=re.compile(r'Auction Ends'))
        if ends_header and ends_header.find_next_sibling('div'):
            end_time = ends_header.find_next_sibling('div').contents[0].strip()

        city, agency = None, None
        location_header = soup.find('div', class_='auctitle', string=re.compile(r'Pick-up Location'))
        if location_header:
            container = location_header.find_next_sibling('div')
            if container:
                agency_div = container.find('div')
                if agency_div: agency = agency_div.get_text(strip=True)
                maps_button = container.find('button', onclick=re.compile(r"mapit"))
                if maps_button:
                    match = re.search(r'([A-Za-z\s\.]+?),\s*([A-Z]{2})', maps_button.get_text())
                    if match: city = match.group(1).strip()
        
        photos = []
        gallery_iframe = soup.find('iframe', src=re.compile(r'/sms/auction/auctiongallery'))
        if gallery_iframe:
            gallery_url = "https://www.publicsurplus.com" + gallery_iframe['src']
            gallery_resp = scraper.get(gallery_url, headers=HEADERS, timeout=30)
            script_match = re.search(r'var aImages\s*=\s*new Array\((.*?)\);', gallery_resp.text, re.DOTALL)
            if script_match:
                img_urls = re.findall(r'sUrl:"(https.*?)"', script_match.group(1))
                photos = list(set([url.replace('\\/', '/') for url in img_urls]))

        return end_time, city, agency, json.dumps(photos)
    except:
        return "Error", None, None, "[]"

def scan_and_update():
    print(f"\n[{datetime.now()}] 🔥 COMMENCE PRIMARY IGNITION. Targeting Sector {ZIP}...")
    for page in range(15):
        print(f"  → Scanning Coordinate Grid {page+1}...")
        params = {"posting": "y", "page": page, "catId": 1, "milesLocation": RADIUS, "zipCode": ZIP}
        try:
            resp = scraper.get(BASE_URL, headers=HEADERS, params=params, timeout=30)
            soup = BeautifulSoup(resp.text, "html.parser")
            rows = soup.find_all("tr", id=re.compile(r"searchList$"))
            if not rows:
                print("  → Sector clear. Ending scan."); break
            
            print(f"  → {len(rows)} Targets Acquired.")
            for row in rows:
                auction_id = row.find('td').get_text(strip=True)
                link_tag = row.select_one('td:nth-of-type(2) a')
                if not link_tag: continue
                
                full_link = "https://www.publicsurplus.com" + link_tag["href"]
                end_time, city, agency, photos = scrape_auction_details(full_link)
                
                conn = sqlite3.connect(DB_PATH)
                c = conn.cursor()
                c.execute("""
                    INSERT INTO auctions (auction_id, title, current_bid, location, end_time, link, seen_at, city, agency, photos) 
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(auction_id) DO UPDATE SET
                        title=excluded.title, current_bid=excluded.current_bid, end_time=excluded.end_time,
                        city=excluded.city, agency=excluded.agency, photos=excluded.photos, seen_at=excluded.seen_at
                """, (
                    auction_id, link_tag.get_text(strip=True),
                    parse_money(row.select_one('td:nth-of-type(6)').get_text(strip=True)),
                    row.select_one('td:nth-of-type(4)').get_text(strip=True), end_time, full_link,
                    int(time.time()), city, agency, photos
                ))
                conn.commit()
                conn.close()
                time.sleep(random.uniform(4, 8))
        except Exception as e:
            print(f"  → MALFUNCTION: {e}"); break

def main():
    init_db()
    print(f"[{datetime.now()}] DEATH STAR WEAPON SYSTEMS ONLINE.")
    while True:
        scan_and_update()
        print(f"[{datetime.now()}] Sequence complete. Recharging laser for {REFRESH_MINUTES} minutes.")
        time.sleep(REFRESH_MINUTES * 60)

if __name__ == "__main__":
    main()
