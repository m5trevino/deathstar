#!/bin/bash

# ==============================================================================
# 💀 DEATH STAR WEB ENGINE: DEPLOYMENT PROTOCOL
# ==============================================================================

# CONFIGURATION
BASE_DIR="$HOME/deathstar/web_engine"
DB_PATH="$HOME/deathstar/seen.db"

echo -e "\033[1;36m[NEXUS] INITIALIZING DEATH STAR WEB ENGINE...\033[0m"

# 1. Create Directory Structure
mkdir -p "$BASE_DIR/static/css"
mkdir -p "$BASE_DIR/static/js"
mkdir -p "$BASE_DIR/templates"

# ------------------------------------------------------------------------------
# 2. THE BACKEND (server.py)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/server.py"
from flask import Flask, jsonify, request, send_from_directory
import sqlite3
import json
import os
from datetime import datetime
import pytz

app = Flask(__name__)
DB_PATH = os.path.expanduser("~/deathstar/seen.db")

def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn

@app.route('/')
def index():
    return send_from_directory('templates', 'index.html')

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
        conn.commit()
        conn.close()
        return jsonify({"success": True, "new_status": new_status})
    return jsonify({"success": False})

@app.route('/api/note', methods=['POST'])
def save_note():
    data = request.json
    conn = get_db()
    conn.execute("UPDATE auctions SET my_notes = ? WHERE auction_id = ?", (data['note'], data['id']))
    conn.commit()
    conn.close()
    return jsonify({"success": True})

if __name__ == '__main__':
    print("⚡ DEATH STAR WEB ONLINE: http://localhost:5000")
    app.run(port=5000, debug=True)
EOF

# ------------------------------------------------------------------------------
# 3. THE FRONTEND (index.html)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/templates/index.html"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>Public Surplus | Search</title>
    <link rel="stylesheet" href="/static/css/style.css">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/bootstrap-icons@1.11.1/font/bootstrap-icons.css">
</head>
<body>
    <nav class="navbar">
        <div class="logo">indeed <span style="font-size:10px; color:#666;">(DEATHSTAR)</span></div>
        <div class="nav-items">
            <a href="#" class="active" onclick="loadFeed('Active')">Find auctions</a>
            <a href="#" onclick="loadFeed('Watchlist')">My Watchlist</a>
        </div>
        <div class="nav-right">
            <i class="bi bi-chat-left-text"></i>
            <i class="bi bi-bell"></i>
            <div class="avatar"></div>
        </div>
    </nav>

    <div class="search-bar-container">
        <div class="search-bar">
            <div class="input-group">
                <span class="label">What</span>
                <input type="text" id="search-text" placeholder="Auction title, keywords, or agency">
                <i class="bi bi-search"></i>
            </div>
            <div class="divider"></div>
            <div class="input-group">
                <span class="label">Where</span>
                <input type="text" placeholder="City, state, or zip code" value="95380">
                <i class="bi bi-geo-alt-fill"></i>
            </div>
            <button class="btn-find" onclick="filterFeed()">Find auctions</button>
        </div>
    </div>

    <div class="container">
        <div class="feed-col" id="feed-container"></div>
        <div class="detail-col" id="detail-view">
            <div class="empty-state">Select an auction to view details</div>
        </div>
    </div>
    <script src="/static/js/app.js"></script>
</body>
</html>
EOF

# ------------------------------------------------------------------------------
# 4. THE STYLING (style.css) - FULL FILE
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/static/css/style.css"
:root { --primary: #2557a7; --bg: #f3f2f1; --text: #2d2d2d; --border: #d4d2d0; }
body { margin: 0; font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif; background: var(--bg); color: var(--text); height: 100vh; overflow: hidden; }

/* NAV */
.navbar { background: white; height: 65px; border-bottom: 1px solid var(--border); display: flex; align-items: center; padding: 0 20px; }
.logo { font-weight: bold; font-size: 24px; color: var(--primary); margin-right: 30px; font-family: sans-serif; letter-spacing: -1px; }
.nav-items a { text-decoration: none; color: var(--text); margin-right: 20px; font-weight: 500; font-size: 14px; }
.nav-items a.active { border-bottom: 2px solid var(--primary); padding-bottom: 21px; }
.nav-right { margin-left: auto; display: flex; gap: 20px; align-items: center; color: var(--text); }
.avatar { width: 30px; height: 30px; background: #ccc; border-radius: 50%; }

/* SEARCH */
.search-bar-container { background: white; padding: 20px; border-bottom: 1px solid var(--border); display: flex; justify-content: center; }
.search-bar { display: flex; border: 1px solid #999; border-radius: 8px; padding: 8px; width: 900px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
.input-group { display: flex; align-items: center; flex: 1; padding: 0 10px; }
.input-group .label { font-weight: bold; font-size: 14px; margin-right: 10px; }
.input-group i { color: #666; }
.input-group input { border: none; outline: none; font-size: 16px; width: 100%; font-weight: 500; color: #333; }
.divider { width: 1px; background: #ccc; height: 30px; margin: 0 10px; }
.btn-find { background: var(--primary); color: white; font-weight: bold; border: none; border-radius: 6px; padding: 0 24px; font-size: 16px; cursor: pointer; }
.btn-find:hover { background: #164081; }

/* LAYOUT */
.container { display: flex; max-width: 1200px; margin: 20px auto; gap: 20px; height: calc(100vh - 130px); }
.feed-col { width: 40%; overflow-y: auto; padding-right: 10px; }
.detail-col { width: 60%; background: white; border: 1px solid var(--border); border-radius: 8px; overflow-y: auto; position: relative; }
.empty-state { display: flex; align-items: center; justify-content: center; height: 100%; color: #999; font-weight: bold; }

/* CARDS */
.card { background: white; border: 1px solid var(--border); border-radius: 8px; padding: 16px; margin-bottom: 16px; cursor: pointer; transition: box-shadow 0.2s; }
.card:hover { border-color: #999; box-shadow: 0 2px 8px rgba(0,0,0,0.1); }
.card.active { border: 2px solid var(--primary); background: #f0f7ff; }
.card-header { display: flex; justify-content: space-between; margin-bottom: 8px; }
.badge { font-size: 12px; font-weight: bold; color: #d93025; }
.title { font-size: 18px; font-weight: bold; color: #2d2d2d; margin-bottom: 4px; }
.agency { font-size: 14px; color: #2d2d2d; margin-bottom: 4px; }
.location { font-size: 14px; color: #595959; }
.price-tag { background: #f3f2f1; padding: 4px 8px; border-radius: 4px; font-weight: bold; font-size: 14px; display: inline-block; margin-top: 10px; }

/* DETAIL VIEW */
.detail-content { padding: 24px; }
.detail-header { border-bottom: 1px solid var(--border); padding-bottom: 20px; margin-bottom: 20px; }
.detail-title { font-size: 24px; font-weight: bold; margin-bottom: 10px; }
.btn-apply { background: var(--primary); color: white; border: none; padding: 12px 32px; border-radius: 8px; font-weight: bold; font-size: 16px; cursor: pointer; margin-right: 10px; }
.btn-save { background: #e4e2e0; color: #333; border: none; padding: 12px 20px; border-radius: 8px; font-weight: bold; cursor: pointer; }
.btn-trash { background: white; border: 1px solid #d93025; color: #d93025; padding: 12px; border-radius: 8px; cursor: pointer; float: right; }
.gallery { display: flex; gap: 10px; overflow-x: auto; margin: 20px 0; }
.gallery img { height: 150px; border-radius: 4px; border: 1px solid #ddd; }
.notes-area { width: 100%; height: 100px; border: 1px solid #ccc; border-radius: 4px; padding: 10px; margin-top: 20px; font-family: sans-serif; resize: none; }
EOF

# ------------------------------------------------------------------------------
# 5. THE BRAIN (app.js)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/static/js/app.js"
let globalFeed = [];
let currentId = null;

document.addEventListener('DOMContentLoaded', () => {
    loadFeed('Active');
});

async function loadFeed(status) {
    document.getElementById('feed-container').innerHTML = '<div style="padding:20px; text-align:center; color:#666;">Loading Sector...</div>';
    
    // Update Nav UI
    document.querySelectorAll('.nav-items a').forEach(a => a.classList.remove('active'));
    if(status === 'Active') document.querySelector('.nav-items a:first-child').classList.add('active');
    else document.querySelector('.nav-items a:nth-child(2)').classList.add('active');

    try {
        const res = await fetch(`/api/feed?status=${status}`);
        globalFeed = await res.json();
        renderFeed(globalFeed);
    } catch (e) {
        console.error(e);
    }
}

function renderFeed(data) {
    const container = document.getElementById('feed-container');
    container.innerHTML = '';
    
    if (data.length === 0) {
        container.innerHTML = '<div style="padding:20px; text-align:center;">No targets found.</div>';
        return;
    }

    data.forEach(item => {
        const card = document.createElement('div');
        card.className = 'card';
        card.id = `card-${item.id}`;
        card.onclick = () => showDetail(item.id);
        
        const isUrgent = item.end_time.includes('Today') || item.end_time.includes('Hours');
        const badge = isUrgent ? '<div class="badge">🔥 ENDING SOON</div>' : '<div class="badge" style="color:#2a8547">NEW</div>';

        card.innerHTML = `
            <div class="card-header">${badge}</div>
            <div class="title">${item.title}</div>
            <div class="agency">${item.agency}</div>
            <div class="location">${item.city}</div>
            <div class="price-tag">$${item.bid}</div>
        `;
        container.appendChild(card);
    });
}

function showDetail(id) {
    currentId = id;
    const item = globalFeed.find(i => i.id === id);
    
    document.querySelectorAll('.card').forEach(c => c.classList.remove('active'));
    document.getElementById(`card-${id}`).classList.add('active');

    const detail = document.getElementById('detail-view');
    
    let galleryHtml = '';
    if (item.photos && item.photos.length > 0) {
        galleryHtml = `<div class="gallery">` + item.photos.map(url => `<img src="${url}">`).join('') + `</div>`;
    }

    detail.innerHTML = `
        <div class="detail-content">
            <div class="detail-header">
                <div class="detail-title">${item.title}</div>
                <div style="color:#595959; margin-bottom:20px;">
                    ${item.agency} • ${item.city} • Ends: ${item.end_time}
                </div>
                <button class="btn-apply" onclick="window.open('${item.link}', '_blank')">Bid on PublicSurplus</button>
                <button class="btn-save" onclick="doAction('watch')">Watch</button>
                <button class="btn-trash" onclick="doAction('trash')"><i class="bi bi-trash"></i></button>
            </div>
            ${galleryHtml}
            <div style="margin-top:20px;">
                <h3>Captain's Log</h3>
                <textarea class="notes-area" placeholder="Add tactical notes..." onblur="saveNote(this.value)">${item.notes || ''}</textarea>
            </div>
        </div>
    `;
}

async function doAction(action) {
    if (!currentId) return;
    await fetch('/api/action', {
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({ id: currentId, action: action })
    });
    
    const card = document.getElementById(`card-${currentId}`);
    if (card) {
        card.style.opacity = '0.5';
        card.style.background = '#f0f0f0';
    }
    document.getElementById('detail-view').innerHTML = '<div class="empty-state">Target Processed. Select next.</div>';
}

async function saveNote(text) {
    if (!currentId) return;
    await fetch('/api/note', {
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({ id: currentId, note: text })
    });
}

function filterFeed() {
    const term = document.getElementById('search-text').value.toLowerCase();
    const filtered = globalFeed.filter(i => 
        i.title.toLowerCase().includes(term) || 
        i.agency.toLowerCase().includes(term)
    );
    renderFeed(filtered);
}
EOF

# ------------------------------------------------------------------------------
# 6. LAUNCH INSTRUCTIONS
# ------------------------------------------------------------------------------
echo -e "\033[1;32m[NEXUS] DEATH STAR WEB ENGINE DEPLOYED.\033[0m"
echo -e "To launch the console:"
echo -e "  1. cd $BASE_DIR"
echo -e "  2. python3 server.py"
echo -e "  3. Open http://localhost:5000"
