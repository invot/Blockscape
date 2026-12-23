#!/usr/bin/env bash
# From the repo root in Git Bash:  bash <this> <scratch dir> <script> [args...]
# Windowed and off to the side, on a throwaway user:// folder.
OUT="$1"; BODY="$2"; shift 2
G="$(bash scripts/godot.sh)" || exit 1
P=agent-runs/build-mode/wave-2/BM2.2.evidence/probe
mkdir -p "$OUT/appdata"; export APPDATA="$(cygpath -w "$OUT/appdata")"
export BM_OUT="$OUT"
timeout "${LIMIT:-300}" "$G" --path . --resolution 640x360 --position 20,20 -s "res://$P/boot.gd" -- "res://$P/$BODY" "$@" > "$OUT/${BODY%.gd}.log" 2>&1
code=$?
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT|ERROR:" "$OUT/${BODY%.gd}.log" | head -80
echo "exit=$code"
