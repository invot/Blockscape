#!/usr/bin/env bash
# Headless test suite. Exit code 0 = all pass, 1 = at least one failure
# (see skills/08-testing-and-verification.md §2).
#
#   scripts/test.sh                 # run everything
#   scripts/test.sh road_math       # run only tests whose file name contains the filter
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

if [ ! -f project.godot ]; then
  echo "test.sh: no project.godot in $(pwd) — the project has not been scaffolded yet (P0.1)." >&2
  exit 1
fi

GODOT="$(bash scripts/godot.sh)" || exit 1
FILTER="${1:-}"

# See check.sh: the class cache must exist before any `class_name` reference resolves.
if [ ! -f .godot/global_script_class_cache.cfg ]; then
  echo "test.sh: bootstrapping the script class cache (first run only)…" >&2
  "$GODOT" --headless --path . --editor --quit >/dev/null 2>&1
fi

if [ ! -f .godot/global_script_class_cache.cfg ]; then
  echo "WARNING: the script class cache is still missing (read-only tree, or the editor pass failed)." >&2
  echo "         If you see 'Identifier ... not declared', run the editor once by hand." >&2
fi

mkdir -p shots
if [ -n "$FILTER" ]; then
  "$GODOT" --headless --path . -s res://tests/run_tests.gd -- "$FILTER"
else
  "$GODOT" --headless --path . -s res://tests/run_tests.gd
fi
status=$?

if [ $status -ne 0 ]; then
  echo "test.sh: FAILED (exit $status)" >&2
else
  echo "test.sh: OK"
fi
exit $status
