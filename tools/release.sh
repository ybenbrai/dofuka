#!/bin/bash
# Make an update for the launcher.
# Usage: tools/release.sh <version> <download base url> "<what changed>"
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -eq 3 ] || { sed -n '2,3p' "$0"; exit 1; }
[[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 0.2.0"; exit 1; }
perl -pi -e "s/^const VERSION := .*/const VERSION := \"$1\"/" game/data.gd
perl -pi -e "s/^config\/version=.*/config\/version=\"$1\"/" project.godot
mkdir -p build
godot --headless --path . --export-pack "Linux" "build/game-$1.pck"
[ -s "build/game-$1.pck" ] || { echo "Export failed"; exit 1; }
python3 - "$1" "$2" "$3" <<'P'
import hashlib, json, sys
v, base, notes = sys.argv[1:]
h = hashlib.sha256(open(f'build/game-{v}.pck', 'rb').read()).hexdigest()
json.dump({'version': v, 'url': f'{base.rstrip("/")}/game-{v}.pck', 'sha256': h, 'notes': notes}, open('build/manifest.json', 'w'), indent=2)
P
echo "Upload build/game-$1.pck and build/manifest.json"
