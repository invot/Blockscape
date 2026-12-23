#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> <runs> [tell]. No window, throwaway user folder.
OUT="$1"; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-fuzzp"; export APPDATA="$(cygpath -w "$OUT/appdata-fuzz")"; export BM_OUT="$(cygpath -m "$OUT")"
P=res://agent-runs/build-mode/wave-3/BM3.1.evidence/probe
timeout "${LIMIT:-110}" "$G" --headless --path . -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- $P/fuzz_property.gd "${@:2}" > "$OUT/fuzz_property.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" "$OUT/fuzz_property.log" | sort | uniq -c | head -60; echo "exit=$code"
