#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder.
# KEEP=name reuses that user folder; TREE=dir runs another checkout.
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1
TAG="${BODY%.gd}_${1:-run}${NOTE}"; mkdir -p "$OUT/ad-${KEEP:-$TAG}"
export APPDATA="$(cygpath -w "$OUT/ad-${KEEP:-$TAG}")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-400}" "$G" --path "${TREE:-.}" --resolution "${SIZE:-1600x900}" --position 40,40 --audio-driver Dummy -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://agent-runs/build-mode/wave-10/BM10.5.evidence/probe/$BODY" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--"; echo "exit=$code"
