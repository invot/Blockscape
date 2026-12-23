#!/usr/bin/env bash
# From the repo root:  bash agent-runs/build-mode/wave-2/BM2.4.evidence/run.sh <scratch dir> <WxH> <tag>
OUT="$1"; SIZE="$2"; TAG="$3" # optional: $4 shares a user folder, PROBE picks the script
G="$(bash scripts/godot.sh)" || exit 1
P=agent-runs/build-mode/wave-0/BM0.1.evidence/probe
mkdir -p "$OUT/appdata-${4:-$TAG}"; export APPDATA="$(cygpath -w "$OUT/appdata-${4:-$TAG}")"
export BM_OUT="$OUT"
timeout 200 "$G" --path . --resolution "$SIZE" --position 40,40 -s "res://$P/boot.gd" -- "res://agent-runs/build-mode/wave-2/BM2.4.evidence/${PROBE:-style_probe.gd}" "$TAG" > "$OUT/$TAG.log" 2>&1
echo "exit=$?"
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/$TAG.log" | grep -v "CHECK pass"
echo "pass=$(grep -c 'CHECK pass' "$OUT/$TAG.log")"
