#!/bin/bash

# CONFIGURATION
BASE_DIR="$HOME/deathstar/web_engine"
ROOT_DIR="$HOME/deathstar"

echo -e "\033[1;36m[NEXUS] INTEGRATING HUNTER-KILLER PROTOCOL...\033[0m"

# ------------------------------------------------------------------------------
# 1. REFACTOR HUNTNOW.PY (Make it Web-Compatible)
# ------------------------------------------------------------------------------
# We are creating a wrapper that imports your existing logic but redirects output.
cat << 'EOF' > "$ROOT_DIR/hunt_core.py"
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
        
        end_time = "N/A"
        ends_header = soup.find('div', class_='auctitle', string=re.compile(r'Auction Ends'))
        if ends_header and ends_header.find_next_sibling('div'):
            end_time = ends_header.find_next_sibling('div').get_text(strip=True)

        city, agency = "Unknown", "Unknown"
        # (Simplified scraping logic for brevity/reliability in web mode)
        loc_header = soup.find('div', class_='auctitle', string=re.compile(r'Pick-up Location'))
        if loc_header:
            c = loc_header.find_next_sibling('div')
            if c:
                ad = c.find('div')
                if ad: agency = ad.get_text(strip=True)
                # Try to grab city from map button or text
                txt = c.get_text()
                match = re.search(r'([A-Za-z\s\.]+?),\s*([A-Z]{2})', txt)
                if match: city = f"{match.group(1).strip()}, {match.group(2)}"

        photos = []
        iframe = soup.find('iframe', src=re.compile(r'/sms/auction/auctiongallery'))
        if iframe:
            g_url = "https://www.publicsurplus.com" + iframe['src']
            try:
                g_resp = scraper.get(g_url, headers=HEADERS, timeout=10)
                # Regex for photos
                urls = re.findall(r'sUrl:"(https.*?)"', g_resp.text)
                photos = list(set([u.replace('\\/', '/') for u in urls]))
            except: pass
            
        return end_time, city, agency, json.dumps(photos)
    except: return "N/A", "Unknown", "Unknown", "[]"

def execute_web_mission(profile, radius, end_hours, start_hours, sectors, logger):
    logger(f"🚀 MISSION STARTED: {profile}")
    logger(f"ℹ️ CONFIG: Radius={radius}m | End<{end_hours}h | Start<{start_hours}h")
    logger(f"🎯 SECTORS: {', '.join(sectors)}")
    
    conn = sqlite3.connect(DB_PATH)
    c = conn.cursor()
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
        
        for page in range(5): # Limit pages for web speed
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
                        
                        # Check DB
                        conn = sqlite3.connect(DB_PATH)
                        exists = conn.execute("SELECT 1 FROM auctions WHERE auction_id=?", (aid,)).fetchone()
                        conn.close()
                        
                        if exists:
                            # logger(f"    - Known: {title[:20]}...")
                            continue
                            
                        # New Target
                        logger(f"    + NEW TARGET: {title[:40]}... (${bid})")
                        end_time, city, agency, photos = scrape_details(full_link)
                        
                        conn = sqlite3.connect(DB_PATH)
                        conn.execute("""
                            INSERT OR REPLACE INTO auctions 
                            (auction_id, title, current_bid, location, end_time, link, seen_at, city, agency, photos, category)
                            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """, (aid, title, bid, "WebScan", end_time, full_link, int(time.time()), city, agency, photos, cat_name))
                        conn.commit()
                        conn.close()
                        time.sleep(1)
                        
                    except Exception as e:
                        pass
            except Exception as e:
                logger(f"  ! ERROR: {str(e)}")
                break
                
    logger("\n✅ MISSION COMPLETE. RETURNING TO BASE.")
EOF

# ------------------------------------------------------------------------------
# 2. UPDATE SERVER (Add Hunter Routes)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/server.py"
from flask import Flask, jsonify, request, send_from_directory, Response
import sqlite3
import json
import os
import sys
import threading
import queue
import time

# Add root dir to path to import hunt_core
sys.path.append(os.path.expanduser("~/deathstar"))
try:
    import hunt_core
except ImportError:
    print("Warning: hunt_core not found. Hunting disabled.")

app = Flask(__name__)
DB_PATH = os.path.expanduser("~/deathstar/seen.db")

# LOGGING QUEUE
log_queue = queue.Queue()

def logger(msg):
    print(msg)
    log_queue.put(msg)

def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn

@app.route('/')
def index(): return send_from_directory('templates', 'index.html')

@app.route('/hunt')
def hunt_page(): return send_from_directory('templates', 'hunt.html')

@app.route('/api/feed')
def get_feed():
    status = request.args.get('status', 'Untriaged')
    conn = get_db()
    if status == 'Active':
        query = "SELECT * FROM auctions WHERE triage_status != 'Trash' ORDER BY end_time ASC LIMIT 200"
    elif status == 'Watchlist':
        query = "SELECT * FROM auctions WHERE triage_status IN ('Watching', 'Bidding') ORDER BY end_time ASC"
    else:
        query = f"SELECT * FROM auctions WHERE triage_status = '{status}' ORDER BY end_time ASC LIMIT 100"
    rows = conn.execute(query).fetchall()
    conn.close()
    data = []
    for r in rows:
        try: photos = json.loads(r['photos'])
        except: photos = []
        data.append({
            "id": r['auction_id'], "title": r['title'], "bid": r['current_bid'],
            "agency": r['agency'], "city": r['city'], "end_time": r['end_time'],
            "photos": photos, "link": r['link'], "status": r['triage_status'], "notes": r['my_notes']
        })
    return jsonify(data)

@app.route('/api/action', methods=['POST'])
def take_action():
    data = request.json
    aid = data.get('id')
    action = data.get('action')
    status_map = { 'watch': 'Watching', 'trash': 'Trash', 'bid': 'Bidding' }
    new_status = status_map.get(action)
    if new_status:
        conn = get_db()
        conn.execute("UPDATE auctions SET triage_status = ? WHERE auction_id = ?", (new_status, aid))
        conn.commit(); conn.close()
        return jsonify({"success": True})
    return jsonify({"success": False})

@app.route('/api/note', methods=['POST'])
def save_note():
    data = request.json
    conn = get_db()
    conn.execute("UPDATE auctions SET my_notes = ? WHERE auction_id = ?", (data['note'], data['id']))
    conn.commit(); conn.close()
    return jsonify({"success": True})

# --- HUNTER ROUTES ---

@app.route('/api/hunt/start', methods=['POST'])
def start_hunt():
    data = request.json
    profile = data.get('profile')
    
    # Map Profile to Config
    radius = 600
    end_hours = -1
    start_hours = -1
    sectors = list(hunt_core.CAT_MAP.keys())

    if profile == "SNIPER":
        sectors = ["Computers"]
    elif profile == "QUICK":
        radius = 100; end_hours = 6
    elif profile == "FRESH":
        start_hours = 24
    elif profile == "DAILY":
        end_hours = 24
    elif profile == "MANUAL":
        radius = int(data.get('radius', 600))
        end_hours = int(data.get('time', -1))
        sectors = data.get('sectors', [])

    # Run in background thread
    thread = threading.Thread(target=hunt_core.execute_web_mission, args=(profile, radius, end_hours, start_hours, sectors, logger))
    thread.start()
    
    return jsonify({"status": "started"})

@app.route('/api/hunt/stream')
def stream_logs():
    def generate():
        while True:
            try:
                msg = log_queue.get(timeout=1)
                yield f"data: {msg}\n\n"
            except queue.Empty:
                yield ": keep-alive\n\n"
    return Response(generate(), mimetype='text/event-stream')

if __name__ == '__main__':
    print("⚡ DEATH STAR WEB ONLINE: http://localhost:5000")
    app.run(port=5000, debug=True, threaded=True)
EOF

# ------------------------------------------------------------------------------
# 3. CREATE HUNT.HTML (The Mission Control)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/templates/hunt.html"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>Mission Control | Death Star</title>
    <link rel="stylesheet" href="/static/css/style.css">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/bootstrap-icons@1.11.1/font/bootstrap-icons.css">
    <style>
        .mission-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 15px; margin-bottom: 30px; }
        .mission-card { background: white; border: 1px solid var(--border); padding: 20px; border-radius: 8px; cursor: pointer; text-align: center; transition: all 0.2s; }
        .mission-card:hover { border-color: var(--primary); box-shadow: 0 4px 12px rgba(37, 87, 167, 0.15); }
        .mission-card.active { background: #f0f7ff; border: 2px solid var(--primary); }
        .mission-icon { font-size: 32px; margin-bottom: 10px; display: block; }
        .mission-title { font-weight: bold; font-size: 16px; color: var(--text); }
        .mission-desc { font-size: 12px; color: #666; margin-top: 5px; }

        .config-panel { background: white; border: 1px solid var(--border); padding: 20px; border-radius: 8px; margin-bottom: 20px; display: none; }
        .config-panel.show { display: block; }
        
        .cat-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(140px, 1fr)); gap: 10px; margin-top: 10px; }
        .cat-check { display: flex; align-items: center; gap: 8px; font-size: 13px; }

        .terminal { background: #0a0a0a; color: #00ff41; font-family: 'Courier New', monospace; padding: 20px; border-radius: 8px; height: 400px; overflow-y: auto; font-size: 13px; line-height: 1.4; border: 1px solid #333; box-shadow: inset 0 0 20px rgba(0,0,0,0.8); }
        .log-line { margin-bottom: 4px; border-bottom: 1px solid #111; }
        
        .launch-btn { width: 100%; padding: 15px; background: #d93025; color: white; font-weight: bold; font-size: 18px; border: none; border-radius: 8px; cursor: pointer; margin-top: 20px; }
        .launch-btn:hover { background: #b31b12; }
        .launch-btn:disabled { background: #ccc; cursor: not-allowed; }
    </style>
</head>
<body>
    <nav class="navbar">
        <div class="logo">indeed <span style="font-size:10px; color:#666;">(DEATHSTAR)</span></div>
        <div class="nav-items">
            <a href="/">Back to Feed</a>
            <a href="#" class="active">Mission Control</a>
        </div>
    </nav>

    <div class="container" style="display:block; max-width: 900px;">
        <h1 style="margin-bottom: 20px;">Select Mission Profile</h1>
        
        <div class="mission-grid">
            <div class="mission-card" onclick="selectMission('SNIPER')">
                <span class="mission-icon">🎯</span>
                <div class="mission-title">ORIGINAL SNIPER</div>
                <div class="mission-desc">Computers Only • 600mi • All Time</div>
            </div>
            <div class="mission-card" onclick="selectMission('QUICK')">
                <span class="mission-icon">⚡</span>
                <div class="mission-title">QUICK STRIKE</div>
                <div class="mission-desc">All Cats • 100mi • Ends < 6h</div>
            </div>
            <div class="mission-card" onclick="selectMission('FRESH')">
                <span class="mission-icon">🥩</span>
                <div class="mission-title">FRESH MEAT</div>
                <div class="mission-desc">All Cats • 600mi • Listed < 24h</div>
            </div>
            <div class="mission-card" onclick="selectMission('DAILY')">
                <span class="mission-icon">💀</span>
                <div class="mission-title">DAILY GRIND</div>
                <div class="mission-desc">All Cats • 600mi • Ends < 24h</div>
            </div>
            <div class="mission-card" onclick="selectMission('MANUAL')">
                <span class="mission-icon">🛠️</span>
                <div class="mission-title">MANUAL CONFIG</div>
                <div class="mission-desc">Custom Radius & Sectors</div>
            </div>
        </div>

        <div id="manual-config" class="config-panel">
            <h3>Manual Configuration</h3>
            <div style="display:flex; gap: 20px; margin-bottom: 20px;">
                <div>
                    <label>Radius (Miles)</label>
                    <select id="cfg-radius" style="padding:5px;">
                        <option value="20">20</option>
                        <option value="50">50</option>
                        <option value="100">100</option>
                        <option value="600" selected>600</option>
                        <option value="1500">1500</option>
                    </select>
                </div>
                <div>
                    <label>Time Filter</label>
                    <select id="cfg-time" style="padding:5px;">
                        <option value="-1">All Time</option>
                        <option value="1">Ends in 1h</option>
                        <option value="6">Ends in 6h</option>
                        <option value="24">Ends in 24h</option>
                    </select>
                </div>
            </div>
            <label>Target Sectors</label>
            <div class="cat-grid" id="cat-container">
                <!-- JS Injects Categories -->
            </div>
        </div>

        <button id="btn-launch" class="launch-btn" onclick="launchMission()" disabled>SELECT A MISSION</button>

        <h3 style="margin-top: 30px;">Live Telemetry</h3>
        <div class="terminal" id="terminal">
            <div class="log-line">> SYSTEM READY. WAITING FOR COMMAND.</div>
        </div>
    </div>

    <script>
        let selectedProfile = null;
        const CAT_MAP = ["Computers", "Heavy Equipment", "Motor Pool", "Aviation", "Industrial", "Marine", "Tools/Machinery", "Electronics", "Building Materials", "Office Equip", "Furniture", "Airport", "Animals/Livestock", "Clothing", "Collectibles", "Food Service", "For Children", "Housewares"];

        // Init Categories
        const catBox = document.getElementById('cat-container');
        CAT_MAP.forEach(cat => {
            catBox.innerHTML += `<label class="cat-check"><input type="checkbox" value="${cat}" checked> ${cat}</label>`;
        });

        function selectMission(profile) {
            selectedProfile = profile;
            document.querySelectorAll('.mission-card').forEach(c => c.classList.remove('active'));
            event.currentTarget.classList.add('active');
            
            const btn = document.getElementById('btn-launch');
            btn.disabled = false;
            btn.innerText = `LAUNCH ${profile} PROTOCOL`;
            
            const manual = document.getElementById('manual-config');
            if(profile === 'MANUAL') manual.classList.add('show');
            else manual.classList.remove('show');
        }

        async function launchMission() {
            const btn = document.getElementById('btn-launch');
            btn.disabled = true;
            btn.innerText = "MISSION IN PROGRESS...";
            btn.style.background = "#333";
            
            const payload = { profile: selectedProfile };
            
            if (selectedProfile === 'MANUAL') {
                payload.radius = document.getElementById('cfg-radius').value;
                payload.time = document.getElementById('cfg-time').value;
                const checked = Array.from(document.querySelectorAll('#cat-container input:checked')).map(c => c.value);
                payload.sectors = checked;
            }

            // Start Stream Listener
            const evtSource = new EventSource("/api/hunt/stream");
            evtSource.onmessage = function(e) {
                const term = document.getElementById('terminal');
                const div = document.createElement('div');
                div.className = 'log-line';
                div.innerText = e.data;
                term.appendChild(div);
                term.scrollTop = term.scrollHeight;
            };

            // Trigger Backend
            await fetch('/api/hunt/start', {
                method: 'POST',
                headers: {'Content-Type': 'application/json'},
                body: JSON.stringify(payload)
            });
        }
    </script>
</body>
</html>
EOF

# ------------------------------------------------------------------------------
# 4. UPDATE INDEX.HTML (Add Link)
# ------------------------------------------------------------------------------
# We inject the "Launch Hunter" button into the navbar of the main page
sed -i 's|<a href="#" onclick="loadFeed('\''Watchlist'\'')">My Watchlist</a>|<a href="#" onclick="loadFeed('\''Watchlist'\'')">My Watchlist</a>\n            <a href="/hunt" style="color:#d93025; font-weight:bold;">🚀 LAUNCH HUNTER</a>|' "$BASE_DIR/templates/index.html"

echo -e "\033[1;32m[NEXUS] HUNTER INTEGRATION COMPLETE.\033[0m"
echo -e "Restart the server to activate Mission Control."
