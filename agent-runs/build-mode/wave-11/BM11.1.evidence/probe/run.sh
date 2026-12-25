#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <res://path/probe.gd> [args...]
# A probe given by its disk path (D:/...) also runs in a TREE that does not have it.
# Real window, silent, throwaway user folder. TREE=dir runs another checkout, KEEP=name reuses a user folder.
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1; mkdir -p "$OUT"
[[ "$BODY" == res://* || "$BODY" == [A-Z]:/* ]] || BODY="res://agent-runs/build-mode/wave-11/BM11.1.evidence/probe/$BODY"
B="$(basename "$BODY" .gd)"; T="${1:-run}"; TAG="${B}_${T##*/}${NOTE}"; mkdir -p "$OUT/ad-${KEEP:-$TAG}"
export APPDATA="$(cygpath -w "$OUT/ad-${KEEP:-$TAG}")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-400}" "$G" --path "${TREE:-.}" --resolution "${SIZE:-1600x900}" --position 40,40 --audio-driver Dummy -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "$BODY" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--"; echo "exit=$code"
