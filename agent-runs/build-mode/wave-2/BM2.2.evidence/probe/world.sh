#!/usr/bin/env bash
# From the repo root: bash <this> <scratch dir> [creator]. Throwaway user folder, real window.
OUT="$1"; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-world"; export APPDATA="$(cygpath -w "$OUT/appdata-world")"; export BM_OUT="$OUT"
timeout 280 "$G" --path . --resolution 1280x720 --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- res://agent-runs/build-mode/wave-2/BM2.2.evidence/probe/world.gd "${@:2}" > "$OUT/world.log" 2>&1
code=$?
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/world.log"; echo "exit=$code"
