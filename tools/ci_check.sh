#!/usr/bin/env bash
# Import once, then run gameplay, pointer and real audio-mixer regressions.
# Usage: tools/ci_check.sh [path-to-godot]   (defaults to "godot" on PATH)
set -euo pipefail

GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
log_dir=$(mktemp -d "${TMPDIR:-/tmp}/talkon-check.XXXXXX")
trap 'rm -rf "$log_dir"' EXIT

check_errors() {
  if grep -E "SCRIPT ERROR|Parse Error|^ERROR:" "$1"; then
    echo "Engine reported errors."
    exit 1
  fi
}

echo "== Importing project =="
"$GODOT" --headless --path . --import 2>&1 | tee "$log_dir/import.log"
check_errors "$log_dir/import.log"

for suite in campaign post_environment menu smoke procedure concurrent_radio mouse mechanical_radio card_drag radio_card workshop roof tutorial effects log_notes radio_log_timing instruments audio voice_audio voice_provider voice_ui manual; do
  echo "== Running $suite test =="
  set +e
  "$GODOT" --headless --max-fps 100 --quit-after 6000 --path . "res://tests/${suite}_test.tscn" 2>&1 | tee "$log_dir/$suite.log"
  status=${PIPESTATUS[0]}
  set -e
  check_errors "$log_dir/$suite.log"
  marker=$(echo "$suite" | tr '[:lower:]_' '[:upper:] ')
  if ! grep -q "$marker TEST PASSED" "$log_dir/$suite.log"; then
    echo "$suite test did not pass."
    exit 1
  fi
  if [ "$status" -ne 0 ]; then
    exit "$status"
  fi
done

echo "== Checking browser voice primitives =="
node --test tests/voice_browser_test.mjs
