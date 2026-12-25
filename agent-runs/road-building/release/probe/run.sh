#!/usr/bin/env bash
# Run one road-building release probe in a real window with a throwaway user folder.
#   bash <this> <evidence dir> <probe.gd> [tag] [probe args...]
# TREE=other checkout runs another tree. SIZE=1280x720 sets the window. LIMIT=400 timeout.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd -W)"
OUT="$1"; BODY="$2"; shift 2
T="${1:-run}"; shift || true
G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT"
OUT_ABS="$(cygpath -m "$(cd "$OUT" && pwd)")"
case "$BODY" in
  res://*|[A-Za-z]:/*) ;;
  *) BODY="$HERE/$BODY" ;;
esac
B="$(basename "$BODY" .gd)"
TAG="${B}_${T}"
SCRATCH="${TMPDIR:-/tmp}/blockscape-release/$TAG"
rm -rf "$SCRATCH"; mkdir -p "$SCRATCH"
export APPDATA="$(cygpath -w "$SCRATCH")"
export BM_OUT="$OUT_ABS"
LOG="$OUT/$TAG.log"
timeout "${LIMIT:-400}" "$G" --path "$(cygpath -w "${TREE:-.}")" --resolution "${SIZE:-1600x900}" --position 40,40 --audio-driver Dummy -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- "$BODY" "$T" "$@" > "$LOG" 2>&1
code=$?
grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|SHADER ERROR|Parse Error|^BOOT" -A1 "$LOG" | grep -v "^--"
echo "exit=$code"
