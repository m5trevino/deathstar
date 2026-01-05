from flask import Flask, jsonify, request, send_from_directory, Response
import sqlite3
import json
import os
import sys
import threading
import queue
import time
from datetime import datetime
import pytz

# --- IMPORT HUNTER CORE ---
sys.path.append(os.path.expanduser("~/deathstar"))
try:
    import hunt_core
except ImportError:
    print("Warning: hunt_core not found. Hunting disabled.")

app = Flask(__name__)
DB_PATH = os.path.expanduser("~/deathstar/seen.db")

# LOGGING QUEUE FOR HUNTER
log_queue = queue.Queue()

def logger(msg):
    print(msg)
    log_queue.put(msg)

def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn

# --- PAGE ROUTES ---

@app.route('/')
def index():
    return send_from_directory('templates', 'index.html')

@app.route('/hunt')
def hunt_page():
    return send_from_directory('templates', 'hunt.html')

# --- WAR ROOM API ---

@app.route('/api/feed')
def get_feed():
    view_mode = request.args.get('view', 'feed') # feed, war_room, archive
    sort_by = request.args.get('sort', 'time') # time, price, new
    
    conn = get_db()
    
    # FILTER LOGIC
    if view_mode == 'feed':
        where_clause = "triage_status = 'Untriaged'"
    elif view_mode == 'war_room':
        where_clause = "triage_status IN ('HOT', 'INTERESTED', 'MAYBE')"
    elif view_mode == 'archive':
        where_clause = "triage_status = 'NO'"
    else:
        where_clause = "1=1"

    # SORT LOGIC
    if sort_by == 'price_asc':
        order_clause = "current_bid ASC"
    elif sort_by == 'price_desc':
        order_clause = "current_bid DESC"
    elif sort_by == 'new':
        order_clause = "seen_at DESC"
    else: 
        order_clause = "end_time ASC"

    query = f"SELECT * FROM auctions WHERE {where_clause} ORDER BY {order_clause} LIMIT 500"
    
    rows = conn.execute(query).fetchall()
    conn.close()
    
    data = []
    for r in rows:
        try: photos = json.loads(r['photos'])
        except: photos = []
        
        data.append({
            "id": r['auction_id'],
            "title": r['title'],
            "bid": r['current_bid'],
            "agency": r['agency'],
            "city": r['city'],
            "end_time": r['end_time'],
            "photos": photos,
            "link": r['link'],
            "status": r['triage_status'],
            "notes": r['my_notes']
        })
    return jsonify(data)

@app.route('/api/export')
def export_intel():
    view_mode = request.args.get('view', 'feed')
    conn = get_db()
    
    # Same filter logic as feed
    if view_mode == 'feed': where = "triage_status = 'Untriaged'"
    elif view_mode == 'war_room': where = "triage_status IN ('HOT', 'INTERESTED', 'MAYBE')"
    elif view_mode == 'archive': where = "triage_status = 'NO'"
    else: where = "1=1"
    
    rows = conn.execute(f"SELECT * FROM auctions WHERE {where} ORDER BY end_time ASC").fetchall()
    conn.close()
    
    # Generate Markdown
    md = f"# DEATH STAR INTEL REPORT\n"
    md += f"**SECTOR:** {view_mode.upper()}\n"
    md += f"**GENERATED:** {datetime.now().strftime('%Y-%m-%d %H:%M')}\n"
    md += f"**TARGETS:** {len(rows)}\n\n"
    md += "---\n\n"
    
    for r in rows:
        md += f"## {r['title']}\n"
        md += f"- **Status:** {r['triage_status']}\n"
        md += f"- **Bid:** ${r['current_bid']}\n"
        md += f"- **Ends:** {r['end_time']}\n"
        md += f"- **Location:** {r['city']} ({r['agency']})\n"
        md += f"- **Link:** {r['link']}\n"
        if r['my_notes']:
            md += f"- **TACTICAL NOTES:** {r['my_notes']}\n"
        md += "\n"
        
    return Response(
        md,
        mimetype="text/markdown",
        headers={"Content-disposition": f"attachment; filename=deathstar_intel_{view_mode}.md"}
    )

@app.route('/api/triage', methods=['POST'])
def triage_item():
    data = request.json
    aid = data.get('id')
    status = data.get('status')
    
    if status in ['HOT', 'INTERESTED', 'MAYBE', 'NO', 'Untriaged']:
        conn = get_db()
        conn.execute("UPDATE auctions SET triage_status = ? WHERE auction_id = ?", (status, aid))
        conn.commit()
        conn.close()
        return jsonify({"success": True})
    return jsonify({"success": False})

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

# --- HUNTER API ---

@app.route('/api/hunt/start', methods=['POST'])
def start_hunt():
    data = request.json
    profile = data.get('profile')
    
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
    print("⚡ DEATH STAR OMNI-SERVER ONLINE: http://localhost:5000")
    app.run(port=5000, debug=True, threaded=True)
