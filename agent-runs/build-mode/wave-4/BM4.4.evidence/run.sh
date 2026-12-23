#!/usr/bin/env bash
# From the repo root:  bash agent-runs/build-mode/wave-4/BM4.4.evidence/run.sh <script> <scratch dir> <WxH> <percent>
PROBE="$1"; OUT="$2"; SIZE="$3"; PCT="$4"
G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-$PROBE$PCT"; export APPDATA="$(cygpath -w "$OUT/appdata-$PROBE$PCT")"
export BM_OUT="$(cygpath -m "$OUT")"
timeout 400 "$G" --path . --resolution "$SIZE" --position 40,40 -s "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd" -- "res://agent-runs/build-mode/wave-4/BM4.4.evidence/$PROBE.gd" "$PCT" > "$OUT/$PROBE$PCT.log" 2>&1
echo "exit=$?"
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|Parse Error|^BOOT" "$OUT/$PROBE$PCT.log"
