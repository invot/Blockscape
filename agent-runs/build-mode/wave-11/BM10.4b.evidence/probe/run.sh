#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <percent> <tag> [probe]
OUT="$1"; PCT="$2"; TAG="$3"; P="${4:-repairs}"
G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-$P$PCT$TAG" "$OUT/$TAG"; export APPDATA="$(cygpath -w "$OUT/appdata-$P$PCT$TAG")"
export BM_OUT="$(cygpath -m "$OUT/$TAG")"
timeout 300 "$G" --path . --audio-driver Dummy --resolution 1280x720 --position 40,40 -s "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd" -- "res://agent-runs/build-mode/wave-11/BM10.4b.evidence/probe/$P.gd" "$PCT" > "$OUT/$P$PCT$TAG.log" 2>&1
echo "exit=$?"
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|Parse Error|^BOOT" "$OUT/$P$PCT$TAG.log" | grep -v 'INFO shot' | cut -c1-400
