#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder.
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-gate"; export APPDATA="$(cygpath -w "$OUT/appdata-gate")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-280}" "$G" --path . --resolution "${SIZE:-1600x900}" --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://agent-runs/build-mode/wave-3/BM3.5.evidence/probe/$BODY" "$@" > "$OUT/${BODY%.gd}_${1:-run}.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|Parse Error|^BOOT" -A1 "$OUT/${BODY%.gd}_${1:-run}.log" | grep -v "^--"; echo "exit=$code"
