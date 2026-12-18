#!/usr/bin/env bash
# Runs the UI smoke test against a local server. With a display (or xvfb-run)
# it also saves screenshots: tests/ui/run_ui_smoke.sh godot /tmp/shots
set -euo pipefail
GODOT="${1:-godot}"; SHOTS="${2:-}"; RES="${RES:-1920x1080}"
cd "$(dirname "$0")/../.."
DATA="$(mktemp -d)"
"$GODOT" --headless --path . res://server/server_main.tscn -- --port=8941 --data="$DATA" > "$DATA/server.log" 2>&1 &
PID=$!; trap 'kill $PID 2>/dev/null || true' EXIT
sleep 2
ARGS=(--path . res://tests/ui/ui_smoke.tscn -- --url=ws://127.0.0.1:8941)
LOG="$DATA/client.log"
if [ -n "$SHOTS" ]; then
  mkdir -p "$SHOTS"
  xvfb-run -a -s "-screen 0 ${RES}x24" "$GODOT" --rendering-driver opengl3 --resolution "$RES" "${ARGS[@]}" --shots="$SHOTS" 2>&1 | tee "$LOG"
else
  "$GODOT" --headless "${ARGS[@]}" 2>&1 | tee "$LOG"
fi
# Any script error anywhere fails the smoke test.
if grep -q "SCRIPT ERROR" "$LOG" "$DATA/server.log"; then echo "script errors found"; exit 1; fi
grep -q "UI smoke: OK" "$LOG"
