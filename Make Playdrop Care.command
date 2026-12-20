#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
echo "On the recipient’s phone, open Playdrop → Settings → Set up Playdrop Care → Shortcut identifiers."
echo "Enter only the two identifiers shown there. Never enter a password or pairing file."
read -r -p "Signing team (10 characters): " team
read -r -p "Playdrop bundle ID: " app
[[ -n "$team" && -n "$app" ]] || exit 1
read -r -p "SideStore bundle ID (press Return for com.SideStore.SideStore.$team): " store
python3 Scripts/shortcut.py --team "$team" --playdrop "$app" --sidestore "$store"
echo "Send the resulting file privately to this phone. Check the actions on import."
open -R "$PWD/dist/Personal/Playdrop Care.shortcut"
