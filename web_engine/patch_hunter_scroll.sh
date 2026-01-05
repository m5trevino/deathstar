#!/bin/bash

BASE_DIR="$HOME/deathstar/web_engine"

echo -e "\033[1;33m[NEXUS] UNLOCKING HUNTER VIEWPORT...\033[0m"

# 1. ADD SCROLL UTILITY TO CSS
cat << 'CSS_EOF' >> "$BASE_DIR/static/css/style.css"

/* FORCE SCROLL OVERRIDE */
body.scroll-mode {
    overflow-y: auto !important;
    height: auto !important;
    display: block !important;
}

body.scroll-mode .container {
    height: auto !important;
    overflow: visible !important;
    display: block !important;
    padding-bottom: 100px;
}
CSS_EOF

# 2. INJECT CLASS INTO HUNT.HTML
# This replaces <body> with <body class="scroll-mode"> only in hunt.html
sed -i 's/<body>/<body class="scroll-mode">/' "$BASE_DIR/templates/hunt.html"

echo -e "\033[1;32m[NEXUS] SCROLL LOCK DISENGAGED.\033[0m"
echo "Refresh the Hunter page."
