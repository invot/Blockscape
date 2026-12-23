#!/usr/bin/env bash
# From the repo root:  bash <this> <scratch dir> make|reload|roofs. Real window, throwaway user folder.
OUT="$1"; G="$(bash scripts/godot.sh)" || exit 1
mkdir -p "$OUT/appdata-scenario"; export APPDATA="$(cygpath -w "$OUT/appdata-scenario")"; export BM_OUT="$(cygpath -m "$OUT")"
timeout "${LIMIT:-280}" "$G" --path . --resolution 1600x900 --position 40,40 -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- res://agent-runs/build-mode/wave-3/BM3.1.evidence/probe/scenario.gd "${@:2}" > "$OUT/scenario_$2.log" 2>&1
code=$?; grep -aE "^(RESULT|INFO|CHECK)|SCRIPT ERROR|^BOOT" -A1 "$OUT/scenario_$2.log" | grep -v "^--"; echo "exit=$code"
