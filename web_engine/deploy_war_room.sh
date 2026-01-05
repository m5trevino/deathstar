#!/bin/bash

BASE_DIR="$HOME/deathstar/web_engine"

echo -e "\033[1;31m[NEXUS] DEPLOYING WAR ROOM PROTOCOLS...\033[0m"

# ------------------------------------------------------------------------------
# 1. UPGRADE SERVER (Logic for Triage & Sorting)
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
    view_mode = request.args.get('view', 'feed') # feed, war_room, archive
    sort_by = request.args.get('sort', 'time') # time, price, new
    
    conn = get_db()
    
    # --- FILTER LOGIC ---
    if view_mode == 'feed':
        # Show only Untriaged items
        where_clause = "triage_status = 'Untriaged'"
    elif view_mode == 'war_room':
        # Show Hot, Interested, Maybe
        where_clause = "triage_status IN ('HOT', 'INTERESTED', 'MAYBE')"
    elif view_mode == 'archive':
        # Show Trash
        where_clause = "triage_status = 'NO'"
    else:
        where_clause = "1=1"

    # --- SORT LOGIC ---
    if sort_by == 'price_asc':
        order_clause = "current_bid ASC"
    elif sort_by == 'price_desc':
        order_clause = "current_bid DESC"
    elif sort_by == 'new':
        order_clause = "seen_at DESC"
    else: # Default to time ending soonest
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

@app.route('/api/triage', methods=['POST'])
def triage_item():
    data = request.json
    aid = data.get('id')
    status = data.get('status') # HOT, INTERESTED, MAYBE, NO
    
    if status in ['HOT', 'INTERESTED', 'MAYBE', 'NO', 'Untriaged']:
        conn = get_db()
        conn.execute("UPDATE auctions SET triage_status = ? WHERE auction_id = ?", (status, aid))
        conn.commit()
        conn.close()
        return jsonify({"success": True})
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
    print("⚡ DEATH STAR WAR ROOM ONLINE: http://localhost:5000")
    app.run(port=5000, debug=True)
EOF

# ------------------------------------------------------------------------------
# 2. UPGRADE FRONTEND (The Triage Interface)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/templates/index.html"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>Death Star | War Room</title>
    <link rel="stylesheet" href="/static/css/style.css">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/bootstrap-icons@1.11.1/font/bootstrap-icons.css">
</head>
<body>
    <!-- NAVBAR -->
    <nav class="navbar">
        <div class="logo">DEATH<span style="color:#d93025">STAR</span></div>
        <div class="nav-items">
            <a href="#" id="nav-feed" class="active" onclick="switchView('feed')">INCOMING FEED</a>
            <a href="#" id="nav-war" onclick="switchView('war_room')">WAR ROOM</a>
            <a href="#" id="nav-archive" onclick="switchView('archive')">ARCHIVE</a>
        </div>
        <div class="nav-right">
            <button class="btn-launch" onclick="window.location.href='/hunt'">🚀 LAUNCH HUNTER</button>
        </div>
    </nav>

    <!-- TOOLBAR (Sorting & Stats) -->
    <div class="toolbar">
        <div class="tool-left">
            <span id="view-label">INCOMING TARGETS</span>
            <span class="count-badge" id="item-count">0</span>
        </div>
        <div class="tool-right">
            <span style="font-size:12px; font-weight:bold; color:#666; margin-right:10px;">SORT BY:</span>
            <select id="sort-select" onchange="refreshFeed()">
                <option value="time">Ending Soonest</option>
                <option value="price_asc">Price: Low to High</option>
                <option value="price_desc">Price: High to Low</option>
                <option value="new">Newest Scraped</option>
            </select>
        </div>
    </div>

    <!-- MAIN LAYOUT -->
    <div class="container">
        <!-- LEFT: THE FEED -->
        <div class="feed-col" id="feed-container">
            <!-- Cards injected here -->
        </div>

        <!-- RIGHT: THE DETAIL -->
        <div class="detail-col" id="detail-view">
            <div class="empty-state">
                <i class="bi bi-crosshair" style="font-size: 40px; margin-bottom: 10px;"></i>
                <div>SELECT A TARGET</div>
            </div>
        </div>
    </div>

    <script src="/static/js/app.js"></script>
</body>
</html>
EOF

# ------------------------------------------------------------------------------
# 3. UPGRADE STYLES (The Triage Buttons & War Room Look)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/static/css/style.css"
:root { 
    --primary: #2557a7; 
    --bg: #f3f2f1; 
    --text: #2d2d2d; 
    --border: #d4d2d0; 
    --hot: #d93025;
    --interested: #188038;
    --maybe: #f9ab00;
    --no: #5f6368;
}

body { margin: 0; font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif; background: var(--bg); color: var(--text); height: 100vh; overflow: hidden; display: flex; flex-direction: column; }

/* NAV */
.navbar { background: #202124; height: 60px; display: flex; align-items: center; padding: 0 20px; flex-shrink: 0; color: white; }
.logo { font-weight: 900; font-size: 20px; letter-spacing: 1px; margin-right: 40px; }
.nav-items a { text-decoration: none; color: #9aa0a6; margin-right: 25px; font-weight: 700; font-size: 13px; transition: color 0.2s; }
.nav-items a:hover { color: white; }
.nav-items a.active { color: white; border-bottom: 3px solid var(--primary); padding-bottom: 19px; }
.nav-right { margin-left: auto; }
.btn-launch { background: #333; color: #fff; border: 1px solid #555; padding: 6px 12px; border-radius: 4px; font-weight: bold; cursor: pointer; font-size: 12px; }
.btn-launch:hover { background: #444; border-color: #fff; }

/* TOOLBAR */
.toolbar { background: white; height: 50px; border-bottom: 1px solid var(--border); display: flex; align-items: center; justify-content: space-between; padding: 0 20px; flex-shrink: 0; }
.tool-left { display: flex; align-items: center; gap: 10px; font-weight: 800; font-size: 14px; color: #202124; }
.count-badge { background: #e8f0fe; color: var(--primary); padding: 2px 8px; border-radius: 12px; font-size: 12px; }
#sort-select { padding: 5px; border-radius: 4px; border: 1px solid #ccc; font-size: 12px; font-weight: bold; }

/* LAYOUT */
.container { display: flex; max-width: 1600px; margin: 0 auto; width: 100%; height: calc(100vh - 110px); padding: 20px; gap: 20px; }
.feed-col { width: 40%; min-width: 450px; overflow-y: auto; padding-right: 10px; padding-bottom: 100px; }
.detail-col { width: 60%; background: white; border: 1px solid var(--border); border-radius: 8px; overflow-y: auto; position: relative; box-shadow: 0 4px 12px rgba(0,0,0,0.05); }

/* CARDS */
.card { background: white; border: 1px solid var(--border); border-radius: 8px; padding: 15px; margin-bottom: 12px; cursor: pointer; transition: all 0.1s; position: relative; border-left: 4px solid transparent; }
.card:hover { border-color: #999; box-shadow: 0 2px 5px rgba(0,0,0,0.1); }
.card.active { background: #f8f9fa; border-color: #bbb; }

/* STATUS BORDERS */
.card.status-HOT { border-left-color: var(--hot); }
.card.status-INTERESTED { border-left-color: var(--interested); }
.card.status-MAYBE { border-left-color: var(--maybe); }

.card-header { display: flex; justify-content: space-between; margin-bottom: 5px; }
.time-tag { font-size: 12px; font-weight: bold; color: #d93025; }
.time-tag.safe { color: #188038; }
.card-title { font-size: 16px; font-weight: 700; color: #202124; line-height: 1.3; margin-bottom: 4px; }
.card-meta { font-size: 13px; color: #5f6368; margin-bottom: 10px; }
.price { font-weight: 800; color: #202124; font-size: 15px; }

/* TRIAGE BAR (ON CARD) */
.triage-bar { display: flex; gap: 5px; margin-top: 12px; border-top: 1px solid #eee; padding-top: 10px; }
.t-btn { flex: 1; border: 1px solid #ddd; background: white; padding: 6px; border-radius: 4px; font-size: 11px; font-weight: 800; cursor: pointer; color: #5f6368; transition: all 0.1s; }
.t-btn:hover { transform: translateY(-1px); }

.t-hot { color: var(--hot); border-color: #fad2cf; } .t-hot:hover { background: var(--hot); color: white; }
.t-int { color: var(--interested); border-color: #ceead6; } .t-int:hover { background: var(--interested); color: white; }
.t-may { color: var(--maybe); border-color: #feefc3; } .t-may:hover { background: var(--maybe); color: white; }
.t-no { color: var(--no); border-color: #f1f3f4; } .t-no:hover { background: #5f6368; color: white; }

/* DETAIL VIEW */
.detail-content { padding: 30px; }
.detail-header { border-bottom: 1px solid #eee; padding-bottom: 20px; margin-bottom: 20px; }
.detail-title { font-size: 24px; font-weight: 800; margin-bottom: 10px; color: #202124; }
.detail-meta { font-size: 14px; color: #5f6368; margin-bottom: 20px; }
.btn-bid { background: var(--primary); color: white; border: none; padding: 10px 24px; border-radius: 4px; font-weight: bold; font-size: 14px; cursor: pointer; }
.btn-bid:hover { background: #1a458c; }

.gallery { display: flex; gap: 10px; overflow-x: auto; margin: 20px 0; padding-bottom: 10px; }
.img-link { display: inline-block; padding: 6px 12px; border: 1px solid #ddd; border-radius: 4px; text-decoration: none; color: var(--primary); font-size: 12px; font-weight: bold; white-space: nowrap; }
.img-link:hover { background: #f1f3f4; }

.notes-area { width: 100%; height: 120px; border: 1px solid #ccc; border-radius: 4px; padding: 10px; margin-top: 10px; font-family: sans-serif; resize: none; }
.empty-state { display: flex; flex-direction: column; align-items: center; justify-content: center; height: 100%; color: #ccc; font-weight: bold; }
EOF

# ------------------------------------------------------------------------------
# 4. UPGRADE LOGIC (The Brains)
# ------------------------------------------------------------------------------
cat << 'EOF' > "$BASE_DIR/static/js/app.js"
let globalFeed = [];
let currentId = null;
let currentView = 'feed';

document.addEventListener('DOMContentLoaded', () => {
    loadFeed();
});

function switchView(view) {
    currentView = view;
    
    // Update Nav
    document.querySelectorAll('.nav-items a').forEach(a => a.classList.remove('active'));
    if(view === 'feed') document.getElementById('nav-feed').classList.add('active');
    if(view === 'war_room') document.getElementById('nav-war').classList.add('active');
    if(view === 'archive') document.getElementById('nav-archive').classList.add('active');
    
    // Update Label
    const labels = { 'feed': 'INCOMING TARGETS', 'war_room': 'WAR ROOM ASSETS', 'archive': 'TRASH BIN' };
    document.getElementById('view-label').innerText = labels[view];
    
    loadFeed();
}

function refreshFeed() {
    loadFeed();
}

async function loadFeed() {
    const sort = document.getElementById('sort-select').value;
    const container = document.getElementById('feed-container');
    container.innerHTML = '<div style="padding:20px; text-align:center; color:#666;">Scanning Sector...</div>';
    
    try {
        const res = await fetch(`/api/feed?view=${currentView}&sort=${sort}`);
        globalFeed = await res.json();
        document.getElementById('item-count').innerText = globalFeed.length;
        renderFeed(globalFeed);
    } catch (e) {
        console.error(e);
    }
}

function renderFeed(data) {
    const container = document.getElementById('feed-container');
    container.innerHTML = '';
    
    if (data.length === 0) {
        container.innerHTML = '<div style="padding:40px; text-align:center; color:#999; font-weight:bold;">SECTOR CLEAR</div>';
        return;
    }

    data.forEach(item => {
        const card = document.createElement('div');
        card.className = `card status-${item.status}`;
        card.id = `card-${item.id}`;
        
        // Time Logic
        let timeClass = 'time-tag';
        if (item.end_time.includes('Days') || item.end_time.includes('Weeks')) timeClass += ' safe';

        // Triage Buttons (Only show if NOT in Archive, or maybe allow re-triage everywhere)
        // We will show them everywhere to allow moving items around.
        const triageHtml = `
            <div class="triage-bar" onclick="event.stopPropagation()">
                <button class="t-btn t-hot" onclick="setStatus('${item.id}', 'HOT')">🔥 HOT</button>
                <button class="t-btn t-int" onclick="setStatus('${item.id}', 'INTERESTED')">✅ YES</button>
                <button class="t-btn t-may" onclick="setStatus('${item.id}', 'MAYBE')">🤔 MAYBE</button>
                <button class="t-btn t-no" onclick="setStatus('${item.id}', 'NO')">⛔ NO</button>
            </div>
        `;

        card.innerHTML = `
            <div class="card-content" onclick="showDetail('${item.id}')">
                <div class="card-header">
                    <div class="time-tag ${timeClass}">${item.end_time}</div>
                </div>
                <div class="card-title">${item.title}</div>
                <div class="card-meta">${item.agency} • ${item.city}</div>
                <div class="price">$${item.bid} <span style="font-weight:normal; color:#666; font-size:12px;">(Current)</span></div>
            </div>
            ${triageHtml}
        `;
        container.appendChild(card);
    });
}

async function setStatus(id, status) {
    // Optimistic UI Update
    const card = document.getElementById(`card-${id}`);
    
    // If we are in a specific view, remove the card if it no longer belongs
    // Feed: Remove anything that isn't Untriaged (which is everything you click)
    // War Room: Remove if set to NO or Untriaged (unlikely)
    // Archive: Remove if set to HOT/INT/MAYBE
    
    let shouldRemove = false;
    if (currentView === 'feed') shouldRemove = true;
    if (currentView === 'war_room' && status === 'NO') shouldRemove = true;
    if (currentView === 'archive' && status !== 'NO') shouldRemove = true;

    if (shouldRemove) {
        card.style.transition = "all 0.2s";
        card.style.opacity = "0";
        card.style.transform = "translateX(20px)";
        setTimeout(() => card.remove(), 200);
        // Update count
        const countEl = document.getElementById('item-count');
        countEl.innerText = parseInt(countEl.innerText) - 1;
    } else {
        // Just update the border color
        card.className = `card status-${status}`;
    }

    // Send to Server
    await fetch('/api/triage', {
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({ id: id, status: status })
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
        galleryHtml = `<div class="gallery">` + item.photos.map((url, i) => `<a href="${url}" target="_blank" class="img-link">IMAGE ${i+1} <i class="bi bi-box-arrow-up-right"></i></a>`).join('') + `</div>`;
    } else {
        galleryHtml = `<div style="padding:10px 0; color:#999; font-size:12px;">[NO IMAGES]</div>`;
    }

    detail.innerHTML = `
        <div class="detail-content">
            <div class="detail-header">
                <div class="detail-title">${item.title}</div>
                <div class="detail-meta">
                    ${item.agency}<br>
                    ${item.city}<br>
                    <span style="color:#d93025; font-weight:bold;">Ends: ${item.end_time}</span>
                </div>
                <button class="btn-bid" onclick="window.open('${item.link}', '_blank')">View on PublicSurplus <i class="bi bi-box-arrow-up-right"></i></button>
            </div>
            
            <div style="margin-bottom:5px; font-weight:bold; font-size:12px; color:#666; text-transform:uppercase;">Visual Intel</div>
            ${galleryHtml}
            
            <div style="margin-top:30px;">
                <div style="font-weight:bold; font-size:12px; color:#666; text-transform:uppercase; margin-bottom:5px;">Tactical Notes</div>
                <textarea class="notes-area" placeholder="Enter bid strategy, max price, or condition notes..." onblur="saveNote(this.value)">${item.notes || ''}</textarea>
            </div>
        </div>
    `;
}

async function saveNote(text) {
    if (!currentId) return;
    await fetch('/api/note', {
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({ id: currentId, note: text })
    });
}
EOF

echo -e "\033[1;32m[NEXUS] WAR ROOM DEPLOYED.\033[0m"
echo "Restart the server (Ctrl+C, then python3 server.py) to engage."
