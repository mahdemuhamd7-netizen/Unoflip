#!/usr/bin/env bash
# Relay mode (no dedicated server) tests. Default: local test broker.
#   tests/net/run_relay_tests.sh godot                      # local broker
#   tests/net/run_relay_tests.sh godot wss://broker.hivemq.com:8884/mqtt   # real public broker
set -euo pipefail
GODOT="${1:-godot}"; BROKER="${2:-}"
cd "$(dirname "$0")/../.."
LOG="$(mktemp -d)"
ARGS=(--relay-test)
if [ -z "$BROKER" ]; then
  "$GODOT" --headless --path . res://tests/net/mini_broker.tscn -- --port=18830 > "$LOG/broker.log" 2>&1 &
  BPID=$!; trap 'kill $BPID 2>/dev/null || true' EXIT
  sleep 2
else
  ARGS+=(--broker="$BROKER")
fi
set +e
"$GODOT" --headless --path . res://tests/net/relay_scenarios.tscn -- "${ARGS[@]}" ${EXTRA_ARGS:-} 2>&1 | tee "$LOG/relay.log"
STATUS=${PIPESTATUS[0]}
set -e
if grep -q "SCRIPT ERROR" "$LOG/relay.log"; then echo "script errors found"; STATUS=1; fi
exit $STATUS
