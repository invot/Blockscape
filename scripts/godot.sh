#!/usr/bin/env bash
# Resolve the pinned Godot binary for this machine.
#
# Precedence: $GODOT_BIN  ->  pinned 4.8-beta3 (installed here)  ->  4.7-stable  ->  PATH
# Nothing in this project depends on a .NET/Mono build: there is none installed,
# and the whole codebase is strongly-typed GDScript (see docs/04-DECISIONS-AND-RISKS.md, ADR-002).
set -uo pipefail

candidates=(
  "${GODOT_BIN:-}"
  "/c/Program Files/Godot/Godot_v4.8-beta3_win64_console.exe"
  "/c/Program Files/Godot/Godot_v4.8-beta3_win64.exe"
  "/c/Program Files/Godot/Godot_v4.7-stable_win64.exe"
)

for c in "${candidates[@]}"; do
  if [ -n "$c" ] && [ -x "$c" ]; then
    printf '%s\n' "$c"
    exit 0
  fi
done

if command -v godot >/dev/null 2>&1; then
  command -v godot
  exit 0
fi

echo "godot.sh: no Godot binary found. Set GODOT_BIN to the editor/console executable." >&2
exit 1
