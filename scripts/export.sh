#!/usr/bin/env bash
# Exports release builds. Requires Godot export templates for the same Godot version
# (Editor > Manage Export Templates, about 1 GB). Usage: scripts/export.sh [macos|windows|linux|all]
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="$(scripts/_godot.sh)"
target="${1:-macos}"
mkdir -p build/macos build/windows build/linux
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
export_one() {
  local preset="$1" out="$2"
  echo "Exporting $preset -> $out"
  "$GODOT" --headless --path . --export-release "$preset" "$out"
}
case "$target" in
  macos)   export_one "macOS" "build/macos/PrimalRift.zip" ;;
  windows) export_one "Windows Desktop" "build/windows/PrimalRift.exe" ;;
  linux)   export_one "Linux" "build/linux/PrimalRift.x86_64" ;;
  all)
    export_one "macOS" "build/macos/PrimalRift.zip"
    export_one "Windows Desktop" "build/windows/PrimalRift.exe"
    export_one "Linux" "build/linux/PrimalRift.x86_64" ;;
  *) echo "Unknown target: $target"; exit 1 ;;
esac
