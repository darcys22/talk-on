#!/usr/bin/env bash
# Imports the project and runs the headless end-to-end and procedure tests.
# Fails on a non-zero exit code or on any script error in the output.
# Usage: tools/ci_check.sh [path-to-godot]   (defaults to "godot" on PATH)
set -euo pipefail

GODOT="${1:-godot}"
cd "$(dirname "$0")/.."

echo "== Importing project =="
"$GODOT" --headless --path . --import 2>&1 | tee /tmp/talkon_import.log
if grep -E "SCRIPT ERROR|Parse Error|^ERROR:" /tmp/talkon_import.log; then
  echo "Project import reported errors."
  exit 1
fi

echo "== Running smoke test =="
set +e
"$GODOT" --headless --path . res://tests/smoke_test.tscn 2>&1 | tee /tmp/talkon_test.log
status=${PIPESTATUS[0]}
set -e

if grep -E "SCRIPT ERROR|Parse Error|^ERROR:" /tmp/talkon_import.log /tmp/talkon_test.log; then
  echo "Engine reported errors."
  exit 1
fi
if ! grep -q "SMOKE TEST PASSED" /tmp/talkon_test.log; then
  echo "Smoke test did not pass."
  exit 1
fi
if [ "$status" -ne 0 ]; then
  exit "$status"
fi

echo "== Running procedure tests =="
set +e
"$GODOT" --headless --path . res://tests/procedure_test.tscn 2>&1 | tee /tmp/talkon_procedure.log
status=${PIPESTATUS[0]}
set -e
if grep -E "SCRIPT ERROR|Parse Error|^ERROR:" /tmp/talkon_procedure.log; then
  echo "Procedure test reported errors."
  exit 1
fi
if ! grep -q "PROCEDURE TEST PASSED" /tmp/talkon_procedure.log; then
  echo "Procedure test did not pass."
  exit 1
fi
if [ "$status" -ne 0 ]; then
  exit "$status"
fi

echo "== Running mouse interaction test =="
set +e
"$GODOT" --headless --path . res://tests/mouse_test.tscn 2>&1 | tee /tmp/talkon_mouse.log
status=${PIPESTATUS[0]}
set -e
if grep -E "SCRIPT ERROR|Parse Error|^ERROR:" /tmp/talkon_mouse.log; then
  echo "Mouse interaction test reported errors."
  exit 1
fi
if ! grep -q "MOUSE TEST PASSED" /tmp/talkon_mouse.log; then
  echo "Mouse interaction test did not pass."
  exit 1
fi
if [ "$status" -ne 0 ]; then
  exit "$status"
fi

echo "== Running mechanical radio test =="
set +e
"$GODOT" --headless --path . res://tests/mechanical_radio_test.tscn 2>&1 | tee /tmp/talkon_mechanical.log
status=${PIPESTATUS[0]}
set -e
if grep -E "SCRIPT ERROR|Parse Error|^ERROR:" /tmp/talkon_mechanical.log; then
  echo "Mechanical radio test reported errors."
  exit 1
fi
if ! grep -q "MECHANICAL RADIO TEST PASSED" /tmp/talkon_mechanical.log; then
  echo "Mechanical radio test did not pass."
  exit 1
fi
exit "$status"
