#!/usr/bin/env bash
# Runs every time the codespace starts: launches the game server in the
# background, makes port 8910 public and prints the address for the game.
set -uo pipefail
cd "$(dirname "$0")/../.."
mkdir -p "$HOME/flipside-data"
if ! pgrep -f "server_main.tscn" >/dev/null; then
  nohup godot --headless --path . res://server/server_main.tscn -- --port=8910 --data="$HOME/flipside-data" \
    > "$HOME/flipside-server.log" 2>&1 &
  sleep 3
fi
# Phones must reach the port without a GitHub login.
if [ -n "${CODESPACE_NAME:-}" ]; then
  gh codespace ports visibility 8910:public -c "$CODESPACE_NAME" >/dev/null 2>&1 \
    || echo "!! Could not make port 8910 public automatically: open the PORTS tab, right-click 8910 > Port Visibility > Public"
  URL="wss://${CODESPACE_NAME}-8910.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-app.github.dev}"
  echo "$URL" > "$HOME/flipside-url.txt"
  echo ""
  echo "================================================================"
  echo " FLIPSIDE server is running."
  echo " Server address for the game:  $URL"
  echo " Logs: tail -f ~/flipside-server.log"
  echo "================================================================"
fi
