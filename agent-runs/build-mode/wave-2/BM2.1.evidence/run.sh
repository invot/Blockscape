#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <mode>. Real window, throwaway user folder.
OUT="$1"; BODY=gate.gd; [ -f "$(dirname "$0")/$2.gd" ] && BODY="$2.gd"
G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-$2"; export APPDATA="$(cygpath -w "$OUT/appdata-$2")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-420}" "$G" --path . --resolution 1280x720 --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- res://agent-runs/build-mode/wave-2/BM2.1.evidence/$BODY "$2" > "$OUT/$2.log" 2>&1
code=$?
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/$2.log"; echo "exit=$code"
