#!/usr/bin/env bash
# Plays an automated visual tour (needs a display) and saves screenshots.
# Usage: scripts/tour.sh [output_dir]   (default: build/tour)
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="$(scripts/_godot.sh)"
mkdir -p "${1:-build/tour}"
OUT="$(cd "${1:-build/tour}" && pwd)"
"$GODOT" --path . -- --tour="$OUT"
echo "Screenshots in $OUT"
