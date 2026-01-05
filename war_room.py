#!/usr/bin/env python3
import sqlite3
import os
import sys
import pandas as pd
from datetime import datetime, timedelta
import pytz
import webbrowser
import re
from rich.console import Console
from rich.table import Table
from rich.panel import Panel
from rich.text import Text
from rich.align import Align
from rich import box
import questionary
from rich.style import Style

# --- CONFIG ---
DB_PATH = os.path.expanduser("~/deathstar/seen.db")
console = Console()

# --- UTILS ---
def parse_pacific(t_str):
    tz_map = { 'EST':'US/Eastern', 'EDT':'US/Eastern', 'CST':'US/Central', 'CDT':'US/Central', 'MST':'US/Mountain', 'MDT':'US/Mountain', 'PST':'US/Pacific', 'PDT':'US/Pacific' }
    try:
        parts = t_str.strip().split()
        if len(parts) > 1 and parts[-1] in tz_map:
            dt = datetime.strptime(" ".join(parts[:-1]), "%b %d, %Y %I:%M %p")
            return pytz.timezone(tz_map[parts[-1]]).localize(dt)
        return pd.NaT
    except: return pd.NaT

def get_time_remaining(pacific_dt):
    if pd.isna(pacific_dt): return "UNK"
    now = datetime.now(pytz.timezone('US/Pacific'))
    delta = pacific_dt - now
    total_seconds = int(delta.total_seconds())
    
    if total_seconds < 0: return "CLOSED"
    
    days = total_seconds // 86400
    hours = (total_seconds % 86400) // 3600
    minutes = (total_seconds % 3600) // 60
    
    if days > 0: return f"{days}d {hours}h"
    return f"{hours}h {minutes}m"

def clean_location(row):
    loc = str(row.get('location', ''))
    if not loc or loc.lower() == 'unknown' or loc == '':
        loc = str(row.get('city', 'Unknown'))
    loc = re.sub(r'\s\d{5}$', '', loc)
    if re.match(r'^\d+\s', loc):
        parts = loc.split(',')
        if len(parts) > 1:
            return ",".join(parts[1:]).strip()
    return loc

def load_data():
    conn = sqlite3.connect(DB_PATH)
    try: conn.execute("ALTER TABLE auctions ADD COLUMN last_examined INTEGER")
    except: pass
    
    try:
        df = pd.read_sql("SELECT * FROM auctions", conn)
        if 'category' not in df.columns: df['category'] = 'Unclassified'
        if 'triage_status' not in df.columns: df['triage_status'] = 'Untriaged'
        df['category'] = df['category'].fillna('Unclassified')
        if 'location' not in df.columns: df['location'] = ''
        
        # --- FIX: FORCE TIMEZONE AWARENESS ---
        temp_dates = df['end_time'].apply(parse_pacific)
        df['pacific_dt'] = pd.to_datetime(temp_dates, utc=True).dt.tz_convert('US/Pacific')
        
    except:
        df = pd.DataFrame()
    conn.close()
    return df

def update_status(auction_id, status=None, note=None, examined=False):
    conn = sqlite3.connect(DB_PATH)
    if status:
        conn.execute("UPDATE auctions SET triage_status=? WHERE auction_id=?", (status, auction_id))
    if note is not None:
        conn.execute("UPDATE auctions SET my_notes=? WHERE auction_id=?", (note, auction_id))
    if examined:
        conn.execute("UPDATE auctions SET last_examined=? WHERE auction_id=?", (int(datetime.now().timestamp()), auction_id))
    conn.commit()
    conn.close()

def clear():
    os.system('cls' if os.name == 'nt' else 'clear')

def show_dossier(item):
    update_status(item['auction_id'], examined=True)
    
    while True:
        clear()
        console.print(Panel(Align.center(f"[bold cyan]{item['title']}[/bold cyan]"), border_style="cyan"))
        
        grid = Table.grid(expand=True)
        grid.add_column()
        grid.add_column(justify="right")
        grid.add_row(f"[yellow]PRICE:[/yellow] [bold green]${item['current_bid']}[/bold green]", f"[yellow]ID:[/yellow] {item['auction_id']}")
        grid.add_row(f"[yellow]ENDS:[/yellow] {item['end_time']}", f"[yellow]LOC:[/yellow] {clean_location(item)}")
        grid.add_row(f"[yellow]CAT:[/yellow] {item['category']}", f"[yellow]AGENCY:[/yellow] {item['agency']}")
        
        console.print(Panel(grid, title="INTEL", border_style="green"))
        
        current_note = item['my_notes']
        if current_note:
            console.print(Panel(f"[italic]{current_note}[/italic]", title="📝 OPERATIONAL NOTES", border_style="gold1"))
            
        console.print(f"\n[bold]DIRECT LINK:[/bold] [blue underline]{item['link']}[/blue underline]\n")
        
        action = questionary.select(
            "ACTION:",
            choices=[
                "🔙 Back to Grid",
                "👍 Thumbs UP (Watch)",
                "👎 Thumbs DOWN (Trash)",
                "📝 Add/Edit Note",
                "🌐 Open Link in Browser"
            ]
        ).ask()
        
        if "Back" in action: break
        elif "Thumbs UP" in action:
            update_status(item['auction_id'], status="Watching")
            console.print("[green]Marked as Watchlist[/green]")
            import time; time.sleep(0.5)
        elif "Thumbs DOWN" in action:
            update_status(item['auction_id'], status="Trash")
            console.print("[red]Marked as Trash[/red]")
            import time; time.sleep(0.5)
            break
        elif "Note" in action:
            new_note = questionary.text("Enter Note:", default=current_note if current_note else "").ask()
            update_status(item['auction_id'], note=new_note, status="Watching") 
            item['my_notes'] = new_note 
        elif "Open Link" in action:
            webbrowser.open(item['link'])

def view_sector(df, category):
    show_trash = False
    show_graveyard = False 
    
    while True:
        clear()
        console.print(Panel(f"[bold magenta]SECTOR: {category.upper()}[/bold magenta]", border_style="magenta"))
        
        subset = df[df['category'] == category].sort_values('pacific_dt')
        
        if not show_trash:
            subset = subset[subset['triage_status'] != 'Trash']
        
        choices = []
        lookup = {}
        
        for _, row in subset.iterrows():
            t_minus = get_time_remaining(row['pacific_dt'])
            
            if not show_graveyard and t_minus == "CLOSED": continue 

            status = row['triage_status']
            has_note = pd.notna(row['my_notes']) and row['my_notes'] != ""
            is_examined = pd.notna(row['last_examined'])
            
            d_str = row['pacific_dt'].strftime("%m/%d %H:%M") if pd.notna(row['pacific_dt']) else "UNK"
            
            loc_str = clean_location(row)
            loc_str = (loc_str[:18] + '..') if len(loc_str) > 20 else loc_str
            
            base = f"{d_str} | ⏳ {t_minus:<6} | ${row['current_bid']:<4.0f} | {loc_str:<20} | {row['title'][:35]}"
            
            if t_minus == "CLOSED": label = f"👻 [DEAD]  {base}"
            elif status == 'Trash': label = f"🗑️ [TRASH] {base}"
            elif has_note: label = f"📝 [NOTE]  {base}" 
            elif status == 'Watching' or status == 'Bidding': label = f"👍 [LIKE]  {base}" 
            elif is_examined: label = f"👁️ [SEEN]  {base}" 
            else: label = f"🆕 [NEW]   {base}" 
                
            choices.append(label)
            lookup[label] = row

        if not choices:
            console.print("[yellow]No active targets. Try enabling Graveyard mode.[/yellow]")
            questionary.text("Press Enter...").ask()
            return

        control_choices = ["< BACK TO COMMAND"]
        if not show_graveyard: control_choices.insert(0, "👻 SHOW GRAVEYARD (Closed)")
        else: control_choices.insert(0, "👻 HIDE GRAVEYARD")
        if not show_trash: control_choices.insert(0, "🗑️ SHOW TRASH BIN")
        else: control_choices.insert(0, "🙈 HIDE TRASH BIN")
        
        sel = questionary.select(
            "SELECT TARGET:",
            choices=control_choices + choices,
            use_indicator=True,
            style=questionary.Style([
                ('answer', 'fg:#00ffff bold'),
                ('pointer', 'fg:#ff00ff bold'),
                ('selected', 'fg:#00ffff bold'),
            ])
        ).ask()
        
        if sel == "< BACK TO COMMAND": return
        elif "SHOW TRASH" in sel: show_trash = True
        elif "HIDE TRASH" in sel: show_trash = False
        elif "SHOW GRAVEYARD" in sel: show_graveyard = True
        elif "HIDE GRAVEYARD" in sel: show_graveyard = False
        elif sel:
            target_row = lookup[sel]
            show_dossier(target_row)
            df = load_data() 

def view_calendar(df):
    clear()
    console.print(Panel("[bold cyan]🗓️ 7-DAY BATTLE SCHEDULE[/bold cyan]", border_style="cyan"))
    now = datetime.now(pytz.timezone('US/Pacific'))
    active = df[ (df['pacific_dt'] > now) | (df['pacific_dt'].isna()) ].copy()
    active = active[active['triage_status'] != 'Trash']
    
    for i in range(7):
        target_date = now.date() + timedelta(days=i)
        day_items = active[active['pacific_dt'].dt.date == target_date]
        
        if not day_items.empty:
            table = Table(box=box.SIMPLE, show_header=False, expand=True)
            table.add_column("Time", width=12)
            table.add_column("Status", width=3)
            table.add_column("Location", width=20)
            table.add_column("Title")
            table.add_column("Price", justify="right")
            
            day_items = day_items.sort_values('pacific_dt')
            
            for _, row in day_items.iterrows():
                t_str = row['pacific_dt'].strftime("%I:%M %p")
                loc_str = clean_location(row)
                loc_str = (loc_str[:18] + '..') if len(loc_str) > 20 else loc_str

                style = "white"
                status_icon = " "
                if row['triage_status'] in ['Watching', 'Bidding']: 
                    style = "green"; status_icon = "👍"
                if row['my_notes']: 
                    style = "gold1"; status_icon = "📝"
                
                table.add_row(
                    f"[{style}]{t_str}[/{style}]", 
                    status_icon,
                    f"[{style}]{loc_str}[/{style}]",
                    f"[{style}]{row['title'][:40]}[/{style}]", 
                    f"[{style}]${row['current_bid']:.0f}[/{style}]"
                )
                if row['my_notes']:
                    table.add_row("", "", "", f"[italic grey50]  └── {row['my_notes']}[/italic grey50]", "")
            
            console.print(f"\n[bold underline]{target_date.strftime('%A %b %d')}[/bold underline]")
            console.print(table)
            
    print("\n")
    questionary.text("Press Enter to return...").ask()

def main_menu():
    while True:
        clear()
        df = load_data()
        
        now = datetime.now(pytz.timezone('US/Pacific'))
        active_df = df[(df['triage_status'] != 'Trash')]
        
        total = len(df)
        watched = len(df[df['triage_status'].isin(['Watching', 'Bidding'])])
        notes = len(df[df['my_notes'].notna() & (df['my_notes'] != "")])
        
        console.print(Panel(
            Align.center(
                f"[bold cyan]DEATH STAR WAR ROOM[/bold cyan]\n"
                f"[dim]Targets: {total} | 👍 Watched: {watched} | 📝 Notes: {notes}[/dim]"
            ), 
            border_style="cyan"
        ))

        cat_counts = active_df['category'].value_counts()
        
        opts = [
            "🗓️  BATTLE CALENDAR (Next 7 Days)",
            "---------------------------------"
        ]
        
        for cat in sorted(active_df['category'].unique()):
            count = cat_counts.get(cat, 0)
            if count > 0:
                opts.append(f"📦 {cat} ({count})")
            
        opts.append("---------------------------------")
        opts.append("🔄 REFRESH INTEL")
        opts.append("❌ EXIT")
        
        choice = questionary.select("COMMAND:", choices=opts).ask()
        
        if "BATTLE CALENDAR" in choice: view_calendar(df)
        elif "REFRESH" in choice: continue
        elif "EXIT" in choice: sys.exit()
        elif "📦" in choice:
            cat_name = choice.split("📦 ")[1].split(" (")[0]
            view_sector(df, cat_name)

if __name__ == "__main__":
    main_menu()

