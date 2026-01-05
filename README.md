# ⚡ DEATH STAR v14 (OMNI)
**Professional Flipper Command Center**

## 💀 THE MISSION
The Death Star is an automated Hunter-Killer system for Public Surplus auctions. It scans sectors (categories) within a defined radius, filters for profitability, and presents targets in a high-speed "Zebra Grid" dashboard.

## 🏗️ ARCHITECTURE
*   **Core Engine:** Python 3 + CloudScraper (Bypasses bot protection).
*   **Database:** SQLite3 (`seen.db`) for tracking bid history and triage status.
*   **Visualization:** Streamlit (`deathstar_pro.py`) for the dashboard.
*   **Scraper:** Surgical DOM traversal via `BeautifulSoup4`.

## 🚀 PROTOCOLS
### 1. The Hunter (Data Ingest)
Runs in the background to scrape new targets.
`python3 huntnow.py`

### 2. The Command Center (UI)
Launches the web dashboard to view, rate, and track assets.
`streamlit run deathstar_pro.py`

## 🛠️ FEATURES
*   **Time-Zone Awareness:** Auto-converts auction times to Pacific.
*   **Triage System:** Tag items as `BID`, `WATCH`, or `TRASH`.
*   **PDF Dossiers:** Generates one-click PDF reports for targets.
*   **Sector Scan:** Computers, Heavy Equipment, Vehicles, Industrial.
