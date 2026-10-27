#!/usr/bin/env bash
# Regenerates every forged model (dinosaurs, people, props) and re-imports
# them into Godot. Needs python3 with numpy.
# Usage: scripts/forge.sh [dinos|people|props ...]   (default: all)
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="$(scripts/_godot.sh)"
parts=("$@")
[[ ${#parts[@]} -eq 0 ]] && parts=(dinos people props)
for p in "${parts[@]}"; do
  case "$p" in
    dinos) python3 tools/forge/forge.py ;;
    people) python3 tools/forge/people.py ;;
    props) python3 tools/forge/props.py ;;
    *) echo "unknown part: $p (dinos, people or props)" >&2; exit 1 ;;
  esac
done
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
echo "Forged and re-imported: ${parts[*]}"
