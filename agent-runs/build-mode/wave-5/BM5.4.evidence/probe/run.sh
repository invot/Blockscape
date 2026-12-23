#!/usr/bin/env bash
# From the repo root: bash <this> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder.
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1
TAG="${BODY%.gd}_${1:-run}${2:+_$2}"; mkdir -p "$OUT/ad-$TAG"
export APPDATA="$(cygpath -w "$OUT/ad-$TAG")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-400}" "$G" --path . --resolution "${SIZE:-1600x900}" --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://agent-runs/build-mode/wave-5/BM5.4.evidence/probe/$BODY" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--"; echo "exit=$code"
