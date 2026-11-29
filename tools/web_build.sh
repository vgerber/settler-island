#!/usr/bin/env bash
# Exports the Godot client to .build/web/ (Web preset, no threads, so no COOP/COEP headers are needed) and serves it.
# tools/web_build.sh [--no-serve]   the page is served on WEB_PORT (default 8260); the game server is SETTLER_SERVER
# (default http://127.0.0.1:8253) and must list the page origin in SETTLER_ALLOWED_ORIGINS.
# Needs the Godot 4.7.2 Web export templates in ~/.local/share/godot/export_templates/4.7.2.stable/.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
godot="${SETTLER_GODOT:-$HOME/Software/godot/godot}"
port="${WEB_PORT:-8260}"
server="${SETTLER_SERVER:-http://127.0.0.1:8253}"
out="$root/.build/web"
mkdir -p "$out"
cd "$root/client/godot"
# The import may rewrite project.godot; the tracked file is the truth.
"$godot" --headless --import >/dev/null 2>&1 || true
git checkout -- project.godot
"$godot" --headless --export-release Web "$out/index.html" 2>&1 | tail -5
git checkout -- project.godot
[ -f "$out/index.wasm" ] || { echo "export failed: no index.wasm" >&2; exit 1; }
echo "exported to $out"
[ "${1:-}" = "--no-serve" ] && exit 0
echo "open http://127.0.0.1:$port/index.html?server=$server"
exec python3 -m http.server "$port" --bind 127.0.0.1 --directory "$out"
