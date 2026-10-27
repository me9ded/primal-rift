#!/usr/bin/env bash
# Runs the full automated suite: validation, unit tests and headless scene smoke tests.
# Usage: scripts/test.sh [--unit-only] [filter]
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="$(scripts/_godot.sh)" || exit 1
status=0
run() { echo; echo "== $1"; shift; "$@" || status=1; }
run "Import" "$GODOT" --headless --path . --import
run "Validate project" "$GODOT" --headless --path . -s res://tests/validate_project.gd
filter=""
unit_only=0
for a in "$@"; do
  if [[ "$a" == "--unit-only" ]]; then unit_only=1; else filter="$a"; fi
done
if [[ -n "$filter" ]]; then
  run "Unit tests ($filter)" "$GODOT" --headless --path . -s res://tests/run_tests.gd -- --filter="$filter"
else
  run "Unit tests" "$GODOT" --headless --path . -s res://tests/run_tests.gd
fi
if [[ $unit_only -eq 0 ]]; then
  run "Battle scene smoke test" "$GODOT" --headless --path . -s res://tests/smoke_battle.gd
  run "Full game smoke test" "$GODOT" --headless --path . -s res://tests/smoke_game.gd
  run "Controller smoke test" "$GODOT" --headless --path . -s res://tests/smoke_pad.gd
fi
echo
if [[ $status -eq 0 ]]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; fi
exit $status
