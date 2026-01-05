#!/usr/bin/env python3
import streamlit as st
import pandas as pd
import sqlite3
import re
import os
import json
import time
from datetime import datetime, timedelta
import pytz
from fpdf import FPDF

# --- PAGE CONFIG ---
st.set_page_config(page_title="DEATH STAR // v14", layout="wide")

# --- CSS ---
st.markdown("""
<style>
    html, body, [data-testid="stAppViewContainer"], .main { background-color: #050505 !important; color: #d0d0d0; }
    h1, h2, h3 { font-family: 'Courier New', monospace; text-transform: uppercase; }
    h1 { color: #00ffff; text-align: center; text-shadow: 0 0 15px #00ffff; }
    .stTabs [data-baseweb="tab-list"] { gap: 20px; }
    .stTabs [data-baseweb="tab"] { height: 50px; white-space: pre-wrap; background-color: #1a1a1a; color: #fff; border-radius: 5px; }
    .stTabs [aria-selected="true"] { background-color: #00ffff; color: #000; font-weight: bold; border: 1px solid #00ffff; }
    .row-container { padding: 4px 0; border-left: 3px solid #333; padding-left: 5px; margin-bottom: 2px; align-items: center; display: flex; }
    .row-odd { background-color: #0f0f0f; }
    .row-even { background-color: #161616; }
    .row-vip { background-color: #1a0f0f !important; border-left: 5px solid #ff00ff !important; border-top: 1px solid #ff00ff30; border-bottom: 1px solid #ff00ff30; }
    .grid-text { font-size: 0.95rem; font-family: sans-serif; margin-left: 10px; }
    .grid-header { color: #666; font-weight: bold; letter-spacing: 1px; font-size: 0.8rem; text-transform: uppercase; }
    .thumb-img { height: 50px; width: 66px; object-fit: cover; border-radius: 4px; border: 1px solid #333; }
    .time-critical { color: #ff3333; font-weight: 900; }
    .time-warning { color: #ffff33; font-weight: bold; }
    .time-safe { color: #33ff33; }
    a { color: #bbb !important; text-decoration: none; }
    a:hover { color: #fff !important; text-decoration: underline; }
    .stButton>button { border: 1px solid #444; background: #111; color: #00ffff !important; border-radius: 0; }
    .stButton>button:hover { border-color: #00ffff; background: #003333; }
    .dossier-sheet { background-color: #e0e0e0; color: #000; padding: 30px; border-radius: 2px; font-family: 'Courier New', Courier, monospace; }
</style>
""", unsafe_allow_html=True)

# --- DB & FUNCTIONS ---
DB_PATH = os.path.expanduser("~/deathstar/seen.db")
if 'dossier_target' not in st.session_state: st.session_state.dossier_target = None

def parse_raw_time(t_str):
    """Parses string to a timezone-aware datetime object (or None)."""
    if not isinstance(t_str, str): return None
    tz_map = { 'EST':'US/Eastern', 'EDT':'US/Eastern', 'CST':'US/Central', 'CDT':'US/Central', 'MST':'US/Mountain', 'MDT':'US/Mountain', 'PST':'US/Pacific', 'PDT':'US/Pacific' }
    try:
        parts = t_str.strip().split()
        if len(parts) > 1 and parts[-1] in tz_map:
            dt = datetime.strptime(" ".join(parts[:-1]), "%b %d, %Y %I:%M %p")
            # Return aware datetime in original timezone
            return pytz.timezone(tz_map[parts[-1]]).localize(dt)
        return None
    except: return None

@st.cache_data(ttl=5)
def load_data():
    if not os.path.exists(DB_PATH): return pd.DataFrame()
    conn = sqlite3.connect(DB_PATH)
    try: df = pd.read_sql("SELECT * FROM auctions", conn)
    except: return pd.DataFrame()
    conn.close()
    
    if df.empty: return df

    if 'category' not in df.columns: df['category'] = 'Unclassified'
    df['category'] = df['category'].fillna('Unclassified')
    
    df['current_bid'] = pd.to_numeric(df['current_bid'], errors='coerce').fillna(0)
    df['full_location'] = df.apply(lambda row: f"{row['location']} • {row['city'] or '?'} • {row['agency'] or '?'}", axis=1)
    
    # --- ROBUST TIMEZONE HANDLING ---
    # 1. Parse strings to Python datetime objects (aware)
    df['temp_obj'] = df['end_time'].apply(parse_raw_time)
    
    # 2. Convert to UTC column (Guaranteed Aware)
    # 'coerce' handles NaTs gracefully
    df['utc_dt'] = pd.to_datetime(df['temp_obj'], utc=True)
    
    # 3. Create Pacific column for DISPLAY ONLY
    df['pacific_dt'] = df['utc_dt'].dt.tz_convert('US/Pacific')
    
    return df

def update_db(query, params=()):
    conn = sqlite3.connect(DB_PATH)
    conn.execute(query, params)
    conn.commit(); conn.close()
    st.cache_data.clear()

def clean_text(text):
    if not text: return ""
    return text.replace("•", "-").replace("—", "-").encode('latin-1', 'ignore').decode('latin-1')

def create_pdf(item):
    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Courier", "B", 20)
    pdf.cell(0, 10, "TARGET DOSSIER", ln=True, align='C')
    pdf.ln(10)
    pdf.set_font("Arial", "B", 12)
    pdf.multi_cell(0, 10, f"{clean_text(item['title'])}", border=1)
    pdf.ln(5)
    end_str = item['pacific_dt'].strftime("%Y-%m-%d %I:%M %p") if pd.notna(item['pacific_dt']) else str(item['end_time'])
    data = [("ID", str(item['auction_id'])), ("PRICE", f"${item['current_bid']}"), ("ENDS", end_str), ("LOC", clean_text(item['full_location']))]
    for k, v in data:
        pdf.set_font("Arial", "B", 10); pdf.cell(30, 8, k, border=1)
        pdf.set_font("Arial", "", 10); pdf.cell(0, 8, v, border=1, ln=True)
    filename = f"TARGET_{item['auction_id']}.pdf"
    pdf.output(filename)
    return filename

def get_time_display(utc_dt):
    if pd.isna(utc_dt): return "<span style='color:#666'>UNK</span>"
    # Compare UTC to UTC
    now = datetime.now(pytz.utc)
    delta = utc_dt - now
    total_seconds = int(delta.total_seconds())
    if total_seconds < 0: return "<span style='color:#666;text-decoration:line-through'>CLOSED</span>"
    hours = total_seconds // 3600
    minutes = (total_seconds % 3600) // 60
    time_str = f"{hours:02d}:{minutes:02d}"
    if hours < 2: return f"<span class='time-critical'>🔥 {time_str}</span>"
    elif hours < 24: return f"<span class='time-warning'>⚠️ {time_str}</span>"
    return f"<span class='time-safe'>{time_str}</span>"

def display_zebra_grid(title, df, key_prefix):
    if df.empty: return
    st.subheader(title)
    cols = st.columns([6, 1, 2, 3, 1])
    cols[0].markdown("<span class='grid-header'>ASSET IDENTIFICATION</span>", unsafe_allow_html=True)
    cols[1].markdown("<span class='grid-header'>BID</span>", unsafe_allow_html=True)
    cols[2].markdown("<span class='grid-header'>T-MINUS</span>", unsafe_allow_html=True)
    cols[3].markdown("<span class='grid-header'>LOC</span>", unsafe_allow_html=True)
    cols[4].markdown("<span class='grid-header'>ACT</span>", unsafe_allow_html=True)

    for idx, row in enumerate(df.itertuples()):
        is_vip = (row.user_rating >= 3)
        row_class = "row-vip" if is_vip else "row-even" if idx % 2 == 0 else "row-odd"
        thumb_html = ""
        if row.photos and row.photos != '[]':
            try:
                url = json.loads(row.photos)[0]
                thumb_html = f"<img src='{url}' class='thumb-img'>"
            except: pass
        with st.container():
            st.markdown(f'<div class="row-container {row_class}">', unsafe_allow_html=True)
            c = st.columns([6, 1, 2, 3, 1])
            title_html = f"<div style='display:flex; align-items:center;'>{thumb_html}<a href='{row.link}' target='_blank' class='grid-text'>{row.title}</a></div>"
            c[0].markdown(title_html, unsafe_allow_html=True)
            c[1].markdown(f"<span class='grid-text'>${row.current_bid:,.0f}</span>", unsafe_allow_html=True)
            # Pass UTC time to display function
            c[2].markdown(get_time_display(row.utc_dt), unsafe_allow_html=True)
            c[3].markdown(f"<span class='grid-text'>{row.full_location.split('•')[0]}</span>", unsafe_allow_html=True)
            if c[4].button("SEL", key=f"sel_{key_prefix}_{row.auction_id}"):
                st.query_params["select"] = row.auction_id
            st.markdown('</div>', unsafe_allow_html=True)

# --- MAIN ---
st.title("⚡ DEATH STAR // v14 OMNI ⚡")
df = load_data()
tab_grid, tab_cal = st.tabs(["📡 SECTOR SCAN", "🗓️ BATTLE PLAN"])

# --- SIDEBAR STATUS ---
st.sidebar.title("SYSTEM STATUS")
if not df.empty and 'seen_at' in df.columns:
    last_ts = df['seen_at'].max()
    if pd.notna(last_ts):
        diff = int(time.time() - last_ts)
        mins = diff // 60
        if mins < 15:
            st.sidebar.markdown(f"🟢 **INTEL FRESH** ({mins}m ago)")
        else:
            st.sidebar.markdown(f"🔴 **DATA STALE** ({mins}m ago)")
            st.sidebar.warning("Run 'huntnow.py' to update.")

# --- SIDEBAR DETAILS ---
sel_id = st.query_params.get("select")
if sel_id and not df.empty:
    row_match = df[df['auction_id'] == sel_id]
    if not row_match.empty:
        item = row_match.iloc[0]
        st.sidebar.markdown("---")
        st.sidebar.info(f"TARGET: {item['title']}")
        if item['photos'] and item['photos'] != '[]':
            try: st.sidebar.image(json.loads(item['photos'])[0])
            except: pass
        c1, c2 = st.sidebar.columns(2)
        if c1.button("🎯 BID"): update_db("UPDATE auctions SET triage_status='Bidding' WHERE auction_id=?", (sel_id,)); st.rerun()
        if c2.button("👀 WATCH"): update_db("UPDATE auctions SET triage_status='Watching' WHERE auction_id=?", (sel_id,)); st.rerun()
        with st.sidebar.form("edit"):
            nt = st.text_area("Notes", item['my_notes'])
            rt = st.slider("Rating", 0, 5, int(item['user_rating'] or 0))
            if st.form_submit_button("SAVE"):
                update_db("UPDATE auctions SET my_notes=?, user_rating=? WHERE auction_id=?", (nt, rt, sel_id))
                st.rerun()

# --- TAB 1: SECTORS ---
with tab_grid:
    st.sidebar.markdown("---")
    if st.sidebar.button("🔥 REFRESH"): st.cache_data.clear(); st.rerun()
    
    if df.empty:
        st.error("DATABASE EMPTY. START HUNTER.")
    else:
        # FILTERING ON UTC (Safe & Robust)
        now_utc = datetime.now(pytz.utc)
        
        # Filter: Time > Now OR Time is NaT (Unknown)
        df_active = df[(df['utc_dt'] > now_utc) | (df['utc_dt'].isna())].sort_values('utc_dt')
        
        display_zebra_grid("🎯 BIDDING WAR ROOM", df_active[df_active['triage_status'] == 'Bidding'], "bid")
        display_zebra_grid("👀 WATCHLIST", df_active[df_active['triage_status'] == 'Watching'], "watch")
        
        untriaged = df_active[df_active['triage_status'] == 'Untriaged']
        if 'category' in untriaged.columns:
            unique_cats = untriaged['category'].unique()
            if "Computers" in unique_cats:
                display_zebra_grid("💻 COMPUTERS", untriaged[untriaged['category'] == 'Computers'], "comp")
            for cat in sorted(unique_cats):
                if cat == "Computers": continue
                display_zebra_grid(f"📦 {cat.upper()}", untriaged[untriaged['category'] == cat], f"cat_{cat}")

# --- TAB 2: CALENDAR ---
with tab_cal:
    st.header("🗓️ 7-DAY ATTACK SCHEDULE")
    if not df.empty:
        # Use UTC for filtering here too
        now_utc = datetime.now(pytz.utc)
        vip_df = df[ (df['user_rating'] >= 3) & ((df['utc_dt'] > now_utc) | (df['utc_dt'].isna())) ].copy()
        
        c1, c2 = st.columns([1, 2])
        with c1:
            for i in range(7):
                # Calculate date based on Pacific time for the user's sanity
                d_pacific = datetime.now(pytz.timezone('US/Pacific')).date() + timedelta(days=i)
                
                # Filter using the Pacific column for date matching (safe for equality checks)
                items = vip_df[vip_df['pacific_dt'].dt.date == d_pacific]
                
                if not items.empty:
                    st.subheader(d_pacific.strftime("%A %b %d"))
                    for _, item in items.iterrows():
                        if st.button(f"{item['title'][:20]}.. ${item['current_bid']:.0f}", key=f"c_{item['auction_id']}"):
                            st.session_state.dossier_target = item['auction_id']
        with c2:
            did = st.session_state.get('dossier_target')
            if did:
                item = df[df['auction_id'] == did].iloc[0]
                st.markdown(f"<div class='dossier-sheet'><h3>{item['title']}</h3><b>Price:</b> ${item['current_bid']} | <b>Loc:</b> {item['city']}</div>", unsafe_allow_html=True)
                if item['photos'] and item['photos'] != '[]':
                    try: 
                        cols = st.columns(3)
                        for i, p in enumerate(json.loads(item['photos'])[:6]):
                            cols[i%3].image(p)
                    except: pass
                if st.button("DOWNLOAD PDF"):
                     fn = create_pdf(item)
                     with open(fn, "rb") as f: st.download_button("SAVE", f, file_name=fn)

