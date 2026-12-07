#!/usr/bin/env bash
# Parse-only gate. Cheap, fast, and the first thing any agent runs.
#
# Verified on 4.8-beta3: `--check-only` prints `SCRIPT ERROR: Parse Error: ...` and exits 1 on bad
# code, exits 0 and stays silent on good code. It does NOT execute the script, so it cannot catch
# runtime errors — that is `scripts/test.sh`'s job.
#
# Note: 4.8-beta3 has no `--import` flag (an unknown flag makes the engine try to open the editor and
# hang). Do not add one.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

if [ ! -f project.godot ]; then
  echo "check.sh: no project.godot in $(pwd) — the project has not been scaffolded yet (P0.1)." >&2
  exit 1
fi

GODOT="$(bash scripts/godot.sh)" || exit 1

# Clean-checkout bootstrap. Without .godot/global_script_class_cache.cfg, every `class_name`
# cross-reference fails to resolve and valid code reports:
#   Parse Error: Identifier "Foo" not declared in the current scope.
# Verified on 4.8-beta3: one headless editor pass writes the cache and the same file then parses.
if [ ! -f .godot/global_script_class_cache.cfg ]; then
  echo "check.sh: bootstrapping the script class cache (first run only)…" >&2
  "$GODOT" --headless --path . --editor --quit >/dev/null 2>&1
fi

if [ ! -f .godot/global_script_class_cache.cfg ]; then
  echo "WARNING: the script class cache is still missing (read-only tree, or the editor pass failed)." >&2
  echo "         If you see 'Identifier ... not declared', run the editor once by hand." >&2
fi

TARGET="${1:-res://tests/run_tests.gd}"
LOCAL_TARGET="${TARGET#res://}"
if [ ! -f "$LOCAL_TARGET" ]; then
  echo "check.sh: $TARGET does not exist" >&2
  exit 1
fi

"$GODOT" --headless --path . --check-only -s "$TARGET"
status=$?

if [ $status -ne 0 ]; then
  echo "check.sh: parse errors in $TARGET" >&2
else
  echo "check.sh: OK ($TARGET)"
fi
exit $status
