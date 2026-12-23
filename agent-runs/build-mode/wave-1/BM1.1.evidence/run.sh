#!/usr/bin/env bash
# From the repo root: bash <this> <scratch dir> <phase> [args]. Throwaway user folder.
OUT="$1"; shift
G="$(bash scripts/godot.sh)" || exit 1
P=agent-runs/build-mode/wave-0/BM0.1.evidence/probe
mkdir -p "$OUT/appdata"; export APPDATA="$(cygpath -w "$OUT/appdata")"; export BM_OUT="$OUT"
timeout 240 "$G" --path . --resolution 1600x900 --position 40,40 -s "res://$P/boot.gd" -- res://agent-runs/build-mode/wave-1/BM1.1.evidence/gate_probe.gd "$@" > "$OUT/$1${2:-}.log" 2>&1
code=$?
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/$1${2:-}.log"; echo "exit=$code"
