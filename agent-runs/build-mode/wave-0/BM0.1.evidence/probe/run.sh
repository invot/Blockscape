#!/usr/bin/env bash
# From the repo root in Git Bash:  bash agent-runs/build-mode/wave-0/BM0.1.evidence/probe/run.sh <scratch dir> <script> [args...]
# Windowed, on a throwaway user:// folder, so the player's saves and settings are never touched.
# Example: run.sh C:/tmp/bm scenes.gd cottage
OUT="$1"; BODY="$2"; shift 2
G="$(bash scripts/godot.sh)" || exit 1
P=agent-runs/build-mode/wave-0/BM0.1.evidence/probe
mkdir -p "$OUT/appdata"; export APPDATA="$(cygpath -w "$OUT/appdata" 2>/dev/null || echo "$OUT/appdata")"
export BM_OUT="$OUT"
timeout "${LIMIT:-400}" "$G" --path . --resolution 1600x900 --position 40,40 -s "res://$P/boot.gd" -- "res://$P/$BODY" "$@" > "$OUT/${BODY%.gd}_${1:-run}.log" 2>&1
code=$?
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/${BODY%.gd}_${1:-run}.log"
echo "exit=$code"
