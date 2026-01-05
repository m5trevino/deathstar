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

function exportIntel() {
    const url = `/api/export?view=${currentView}`;
    window.open(url, '_blank');
}
