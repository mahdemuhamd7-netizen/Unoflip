#!/usr/bin/env bash
# Starts a real server process and runs the online scenarios against it
# over real WebSocket sockets. Usage: tests/net/run_net_tests.sh [godot-binary]
set -euo pipefail
GODOT="${1:-${GODOT:-godot}}"
cd "$(dirname "$0")/../.."
PORT=8931
DATA="$(mktemp -d)"

"$GODOT" --headless --path . res://server/server_main.tscn -- \
  --port=$PORT --data="$DATA" --grace=8 --turn=4 --quick-wait=1.5 \
  --round-pause=0.1 --bot-delay=0.05 --idle-timeout=20 --target-score=150 > "$DATA/server.log" 2>&1 &
SERVER_PID=$!
trap 'kill $SERVER_PID 2>/dev/null || true' EXIT
sleep 2

set +e
"$GODOT" --headless --path . -s res://tests/net/run_net_tests.gd -- --url=ws://127.0.0.1:$PORT
STATUS=$?
set -e
if grep -qE "SCRIPT ERROR|ERROR:" "$DATA/server.log"; then
  echo "--- server errors:"; grep -E -A3 "SCRIPT ERROR|ERROR:" "$DATA/server.log" | head -60
  STATUS=1
fi
exit $STATUS
