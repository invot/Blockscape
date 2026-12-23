#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <runs> [tell]. No window, throwaway user folder.
OUT="$1"; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-fuzz"; export APPDATA="$(cygpath -w "$OUT/appdata-fuzz")"; export BM_OUT="$(cygpath -m "$OUT")"
P=res://agent-runs/build-mode/wave-2/BM2.2.evidence/probe
timeout "${LIMIT:-110}" "$G" --headless --path . -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- $P/fuzz.gd "${@:2}" > "$OUT/fuzz.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/fuzz.log" | sort | uniq -c | head -60; echo "exit=$code"
