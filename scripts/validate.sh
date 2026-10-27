#!/usr/bin/env bash
# Imports assets, then checks that every script, scene, shader and JSON file loads.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="$(scripts/_godot.sh)"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . -s res://tests/validate_project.gd
