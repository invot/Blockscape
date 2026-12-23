#!/usr/bin/env bash
# From the repo root:  bash agent-runs/build-mode/wave-3/BM3.3.evidence/run.sh <scratch dir> <WxH> <percent>
OUT="$1"; SIZE="$2"; PCT="$3"
G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-probe$PCT"; export APPDATA="$(cygpath -w "$OUT/appdata-probe$PCT")"
export BM_OUT="$OUT"
timeout 400 "$G" --path . --resolution "$SIZE" --position 40,40 -s "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd" -- "res://agent-runs/build-mode/wave-3/BM3.3.evidence/${PROBE:-scenario.gd}" "$PCT" > "$OUT/${PROBE:-scenario.gd}$PCT.log" 2>&1
echo "exit=$?"
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|Parse Error|^BOOT" "$OUT/${PROBE:-scenario.gd}$PCT.log"
