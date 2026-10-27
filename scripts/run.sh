#!/usr/bin/env bash
# Launches the game.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="$(scripts/_godot.sh)"
"$GODOT" --path . --import >/dev/null 2>&1 || true
exec "$GODOT" --path . "$@"
