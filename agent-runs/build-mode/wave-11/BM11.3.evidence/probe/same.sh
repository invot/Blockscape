#!/usr/bin/env bash
# bash same.sh <scratch> <tree>...: the hash of every plant in each tree, headless.
S="$1"; shift; P="$(cd "$(dirname "$0")" && pwd)"; G="$(bash /d/projects/Blockscape/scripts/godot.sh)"
for t in "$@"; do mkdir -p "$S/ad-same"; cp "$P/same_plants.gd" "$t/"; (export APPDATA="$(cygpath -w "$S/ad-same")"; timeout 170 "$G" --headless --path "$(cygpath -m "$t")" -s res://same_plants.gd 2>&1 | grep -aE "RESULT|ERROR" | head -5); rm -f "$t/same_plants.gd" "$t/same_plants.gd.uid"; done
