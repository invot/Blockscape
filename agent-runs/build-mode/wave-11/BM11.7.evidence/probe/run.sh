#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <probe.gd> [args...]    TREE=dir runs another checkout.
# Real window, silent, throwaway user folder.
OUT="$1"; HERE="$(cd "$(dirname "$0")" && pwd -W)"; BODY="$HERE/$2"; B="$(basename "$2" .gd)"; shift 2
G="$(bash scripts/godot.sh)" || exit 1; TAG="${B}_${1:-run}"; mkdir -p "$OUT/ad-$TAG"
export APPDATA="$(cygpath -w "$OUT/ad-$TAG")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-300}" "$G" --path "${TREE:-.}" --resolution "${SIZE:-1600x900}" --position 40,40 --audio-driver Dummy -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "$BODY" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--"; echo "exit=$code"
