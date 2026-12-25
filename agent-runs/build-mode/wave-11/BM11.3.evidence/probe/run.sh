#!/usr/bin/env bash
# bash run.sh <tree> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder; copies my probes into the tree first.
T="$1"; OUT="$2"; BODY="$3"; shift 3; R=/d/projects/Blockscape; H=agent-runs/build-mode/wave-11/BM11.3.evidence/probe
G="$(bash $R/scripts/godot.sh)" || exit 1; mkdir -p "$T/$H"; cp "$R/$H/"*.gd "$T/$H/"
TAG="$(basename "$T")_${BODY%.gd}_$(echo "$*" | tr ' ' '_')${NOTE}"; rm -rf "$OUT/ad-$TAG"; mkdir -p "$OUT/ad-$TAG" "$OUT/$TAG"
export APPDATA="$(cygpath -w "$OUT/ad-$TAG")"; export BM_OUT="$(cygpath -m "$OUT/$TAG")"
timeout "${LIMIT:-500}" "$G" --path "$(cygpath -m "$T")" --resolution "${SIZE:-1600x900}" --position 40,40 --audio-driver Dummy -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://$H/$BODY" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--"; echo "exit=$code"
