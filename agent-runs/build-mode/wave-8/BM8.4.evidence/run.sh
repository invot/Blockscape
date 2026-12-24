#!/usr/bin/env bash
# From the repo root:  bash agent-runs/build-mode/wave-8/BM8.4.evidence/run.sh <scratch dir> <percent>
OUT="$1"; PCT="$2"
G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-probe$PCT"; export APPDATA="$(cygpath -w "$OUT/appdata-probe$PCT")"
export BM_OUT="$(cygpath -m "$OUT")"
timeout 400 "$G" --path . --resolution 1280x720 --position 40,40 -s "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd" -- "res://agent-runs/build-mode/wave-8/BM8.4.evidence/${3:-probe}.gd" "$PCT" > "$OUT/probe$PCT.log" 2>&1
echo "exit=$?"
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|Parse Error|^BOOT" "$OUT/probe$PCT.log" | cut -c1-400
