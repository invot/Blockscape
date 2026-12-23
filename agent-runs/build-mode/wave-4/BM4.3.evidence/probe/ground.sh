#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> look|stage|drag. Real window, throwaway user folder.
OUT="$1"; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-$2"; export APPDATA="$(cygpath -w "$OUT/appdata-$2")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-280}" "$G" --path . --resolution 1600x900 --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- res://agent-runs/build-mode/wave-4/BM4.3.evidence/probe/ground.gd "${@:2}" > "$OUT/ground_$2.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|^BOOT" -A1 "$OUT/ground_$2.log" | grep -v "^--"; echo "exit=$code"
