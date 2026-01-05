#!/usr/bin/env python3
import streamlit as st
import pandas as pd
import sqlite3
import json
import requests
import zipfile, io
import os
from datetime import datetime

st.set_page_config(page_title="DEATH STAR v6", layout="wide")
st.markdown("""
<style>
    .main {background:#000;color:#0f0;}
    h1 {font-family:'Courier New';text-align:center;color:#0ff;text-shadow:0 0 20px #0ff;}
    .bid {padding:12px;border-radius:8px;text-align:center;font-weight:bold;color:white;}
    .stButton>button {background:#111;border:1px solid #0ff;color:#0ff;}
    .stButton>button:hover {background:#0ff;color:#000;}
</style>
""", unsafe_allow_html=True)

st.title("⚡ WEST COAST DEATH STAR v6 ⚡")
st.markdown("<h3 style='text-align:center;color:#ff00ff;'>Professional Flipper Command Center</h3>", unsafe_allow_html=True)

DB = os.path.expanduser("~/deathstar/seen.db")

@st.cache_data(ttl=30)
def load():
    conn = sqlite3.connect(DB)
    # Only select columns that actually exist — bulletproof
    df = pd.read_sql("""
        SELECT auction_id, title, current_bid, location, end_time, link, seen_at,
               city, agency, photos, my_notes,
               COALESCE(is_favorite, 0) as is_favorite,
               COALESCE(model_number, '') as model_number,
               COALESCE(service_tag, '') as service_tag,
               COALESCE(user_rating, 0) as user_rating,
               COALESCE(compare_group, '') as compare_group
        FROM auctions
        ORDER BY is_favorite DESC, seen_at DESC
    """, conn)
    conn.close()
    df["current_bid"] = pd.to_numeric(df["current_bid"], errors="coerce").fillna(0)
    return df

df = load()

# COMPARISON MODE
groups = [g for g in df["compare_group"].unique() if g and g.strip()]
if groups:
    sel = st.selectbox("🔥 COMPARISON GROUP", ["None"] + groups)
    if sel != "None":
        comp = df[df["compare_group"] == sel].copy()
        if len(comp) >= 2:
            show = comp[["title","model_number","service_tag","current_bid","end_time","city","agency","user_rating","my_notes"]].set_index("title").T
            show.index = ["Model","Tag","$ Bid","Ends","City","Agency","⭐ Rating","Notes"]
            st.success(f"HEAD-TO-HEAD: {sel} ({len(comp)} lots)")
            st.dataframe(show, use_container_width=True)
            if st.button("🗑️ Clear Group"):
                sqlite3.connect(DB).execute("UPDATE auctions SET compare_group=NULL WHERE compare_group=?", (sel,)).close()
                st.rerun()

# MAIN LIST
for _, r in df.iterrows():
    bid = float(r["current_bid"])
    color = "#00ff0030" if bid<=100 else "#90ee9030" if bid<=300 else "#ffff0030" if bid<=1000 else "#ff000030"
    star = "⭐ " if r["is_favorite"] else ""
    c1,c2,c3,c4 = st.columns([4,1.5,2,3])
    with c1:
        st.markdown(f"**{star}[{r['title']}]({r['link']})**", unsafe_allow_html=True)
        st.caption(f"📍 {r['location']} • {r['city'] or '?'} • {r['agency'] or '?'} • ⏰ {r['end_time']}")
        if r["my_notes"]: st.success(f"→ {r['my_notes']}")
    with c2:
        st.markdown(f"<div class='bid' style='background:{color}'>${bid:,.0f}</div>", unsafe_allow_html=True)
    with c3:
        if st.button("⭐", key=f"f{r.auction_id}"):
            sqlite3.connect(DB).execute("UPDATE auctions SET is_favorite=1-is_favorite WHERE auction_id=?", (r.auction_id,)).close()
            st.rerun()
    with c4:
        m = st.text_input("Model", r["model_number"], key=f"m{r.auction_id}", label_visibility="collapsed")
        t = st.text_input("Tag", r["service_tag"], key=f"t{r.auction_id}", label_visibility="collapsed")
        rat = st.selectbox("⭐", [0,1,2,3,4,5], r["user_rating"], key=f"r{r.auction_id}")
        grp = st.text_input("Compare Group", r["compare_group"], key=f"g{r.auction_id}")
        if m != r["model_number"]: sqlite3.connect(DB).execute("UPDATE auctions SET model_number=? WHERE auction_id=?", (m,r.auction_id)).close()
        if t != r["service_tag"]: sqlite3.connect(DB).execute("UPDATE auctions SET service_tag=? WHERE auction_id=?", (t,r.auction_id)).close()
        if rat != r["user_rating"]: sqlite3.connect(DB).execute("UPDATE auctions SET user_rating=? WHERE auction_id=?", (rat,r.auction_id)).close()
        if grp != r["compare_group"]: sqlite3.connect(DB).execute("UPDATE auctions SET compare_group=? WHERE auction_id=?", (grp or None,r.auction_id)).close()
    photos = json.loads(r["photos"]) if r["photos"] and r["photos"] != "[]" else []
    if photos and st.button(f"📸 {len(photos)} pics", key=f"p{r.auction_id}"):
        with st.expander("Photos"):
            cols = st.columns(3)
            for i,u in enumerate(photos[:9]): cols[i%3].image(u)
            if len(photos)>9: st.write(f"+{len(photos)-9} more")
            buf = io.BytesIO()
            with zipfile.ZipFile(buf,"w") as z:
                for i,u in enumerate(photos):
                    try: z.writestr(f"img_{i+1}.jpg", requests.get(u,timeout=10).content)
                    except: pass
            buf.seek(0)
            st.download_button("⬇️ ALL PICS", buf, f"{r.auction_id}.zip")
    st.divider()

st.sidebar.success(f"{len(df)} lots loaded • {datetime.now().strftime('%H:%M')}")
