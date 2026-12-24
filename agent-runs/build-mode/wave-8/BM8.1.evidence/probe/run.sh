#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder.
# KEEP=name reuses that user folder; TREE=dir runs another checkout.
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1
TAG="${BODY%.gd}_${1:-run}${2:+_$2}"; mkdir -p "$OUT/ad-${KEEP:-$TAG}"
export APPDATA="$(cygpath -w "$OUT/ad-${KEEP:-$TAG}")"; export BM_OUT="$(cygpath -m "$OUT")"
case "$BODY" in */*) B="res://$BODY";; *) B="res://agent-runs/build-mode/wave-8/BM8.1.evidence/probe/$BODY";; esac
TAG="$(basename "$TAG")${NOTE}"
timeout "${LIMIT:-400}" "$G" --path "${TREE:-.}" --resolution "${SIZE:-1600x900}" --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "$B" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK|BURY)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--"; echo "exit=$code"
