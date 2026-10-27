#!/usr/bin/env bash
# Locates the Godot 4 binary. Override with GODOT=/path/to/godot.
if [[ -n "${GODOT:-}" ]]; then echo "$GODOT"; exit 0; fi
for c in godot godot4 /Applications/Godot.app/Contents/MacOS/Godot; do
  if command -v "$c" >/dev/null 2>&1 || [[ -x "$c" ]]; then echo "$c"; exit 0; fi
done
echo "Godot 4 not found. Install it (macOS: brew install --cask godot) or set GODOT=/path/to/godot" >&2
exit 1
