#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder.
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/ad-${BODY%.gd}"; export APPDATA="$(cygpath -w "$OUT/ad-${BODY%.gd}")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-400}" "$G" --path . --resolution "${SIZE:-1600x900}" --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://agent-runs/build-mode/wave-10/BM10.1.evidence/probe/$BODY" "$@" > "$OUT/${BODY%.gd}.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/${BODY%.gd}.log" | grep -v "^--"; echo "exit=$code"
