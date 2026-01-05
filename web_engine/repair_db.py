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
