#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export VOLTRA_TEST_PORT="${VOLTRA_TEST_PORT:-18765}"
GODOT_BIN="${GODOT_BIN:-godot}"
python3 tests/server.py >fixture.log 2>&1 &
fixture_pid=$!
trap 'kill "$fixture_pid" 2>/dev/null || true' EXIT
for attempt in {1..50}; do
  if grep -q VOLTRA_FIXTURE_READY fixture.log; then break; fi
  kill -0 "$fixture_pid"
  sleep 0.1
done
grep -q VOLTRA_FIXTURE_READY fixture.log
run_check() {
  local script="$1" marker="$2" log="$3"
  timeout 120 "$GODOT_BIN" --headless --audio-driver Dummy --path . --script "$script" 2>&1 | tee "$log"
  grep -q "$marker" "$log"
  if grep -E 'SCRIPT ERROR:|Parse Error:|^ERROR:' "$log"; then
    echo "Unexpected Godot diagnostics in $log" >&2
    exit 1
  fi
}
run_check res://tests/build.gd VOLTRA_BUILD_OK build.log
run_check res://tests/integration.gd VOLTRA_INTEGRATION_OK integration.log
