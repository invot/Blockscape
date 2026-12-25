#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <script.gd> [args...]. Real window, throwaway user folder.
# TREE=dir runs another checkout; the script itself always comes from this one.
# A window waits for TIMING.lock and holds it itself; LOCKED=1 when the caller holds it already.
LOCK=agent-runs/build-mode/wave-11/TIMING.lock
if [ -z "$HEAD" ] && [ -z "$LOCKED" ]; then
	sleep ${GAP:-12} # Whoever waits gets a turn between two of my runs.
	until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
	echo BM11.2 > "$LOCK/owner"
	trap 'rm -f "$LOCK/owner"; rmdir "$LOCK"' EXIT
fi
OUT="$1"; BODY="$2"; shift 2; G="$(bash scripts/godot.sh)" || exit 1
TAG="${BODY%.gd}${1:+_$(basename "$1")}${NOTE}"; mkdir -p "$OUT/ad-$TAG"
export APPDATA="$(cygpath -w "$OUT/ad-$TAG")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-400}" "$G" ${HEAD:+--headless} --audio-driver Dummy --path "${TREE:-.}" --resolution "${SIZE:-1600x900}" --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "res://agent-runs/build-mode/wave-11/BM11.2.evidence/probe/$BODY" "$@" > "$OUT/$TAG.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$OUT/$TAG.log" | grep -v "^--" | head -${SHOW:-60}; echo "exit=$code"
