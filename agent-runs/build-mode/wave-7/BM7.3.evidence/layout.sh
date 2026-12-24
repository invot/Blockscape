#!/usr/bin/env bash
# From the repo root: bash agent-runs/build-mode/wave-7/BM7.3.evidence/layout.sh <scratch> <percent>
OUT="$1"; PCT="$2"; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-layout$PCT"; export APPDATA="$(cygpath -w "$OUT/appdata-layout$PCT")"
timeout 120 "$G" --path . --resolution 1280x720 --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- res://agent-runs/build-mode/wave-7/BM7.3.evidence/layout_probe.gd "$PCT" "$(cygpath -m "$OUT")" > "$OUT/layout$PCT.log" 2>&1
echo "exit=$?"; grep -aE "^SHOT|SCRIPT ERROR|Parse Error|^BOOT" "$OUT/layout$PCT.log"
