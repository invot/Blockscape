#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <script> [args...]   Windowed, throwaway user folder.
OUT="$1"; BODY="$2"; shift 2
G="$(bash scripts/godot.sh)" || exit 1
P=agent-runs/build-mode/wave-4/BM4.1.evidence/probe
mkdir -p "$OUT/appdata"; export APPDATA="$(cygpath -w "$OUT/appdata")"; export BM_OUT="$OUT"
timeout "${LIMIT:-300}" "$G" --path . --resolution 1600x900 --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://$P/$BODY" "$@" > "$OUT/${BODY%.gd}_${1:-run}.log" 2>&1
echo "exit=$?"
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|^ERROR|^BOOT" -A2 "$OUT/${BODY%.gd}_${1:-run}.log" | head -${LINES_MAX:-60}
