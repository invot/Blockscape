#!/usr/bin/env bash
# Parse gate. Two forms:
#   scripts/check.sh                            # every .gd in the project
#   scripts/check.sh res://core/GameClock.gd    # one file (lane form)
#
# Both forms run tests/run_tests.gd, i.e. one SceneTree process where autoload
# globals exist. Per-file `--check-only -s` does NOT register them, so checking
# core/CommandStack.gd alone reports a false "Identifier not found: EventBus".
# The runner loads the target (or every .gd) and reports parse errors. Keeping
# one parser avoids a second discovery implementation; if the runner's CLI
# changes, this gate must change with it.
#
# 4.8-beta3 has no `--import` flag (an unknown flag makes the engine try to open
# the editor and hang). Do not add one.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

if [ ! -f project.godot ]; then
  echo "check.sh: no project.godot in $(pwd) — the project has not been scaffolded yet (P0.1)." >&2
  exit 1
fi

GODOT="$(bash scripts/godot.sh)" || exit 1

# Class-cache bootstrap, shared with test.sh.
. scripts/class_cache.sh
refresh_class_cache "check.sh"


# Lane form: one script, still inside the autoload-aware runner.
if [ "$#" -ge 1 ]; then
  TARGET="$1"
  LOCAL_TARGET="${TARGET#res://}"
  if [ ! -f "$LOCAL_TARGET" ]; then
    echo "check.sh: $TARGET does not exist" >&2
    exit 1
  fi
  "$GODOT" --headless --path . -s res://tests/run_tests.gd -- --parse-only "$TARGET"
  status=$?
  if [ $status -ne 0 ]; then
    echo "check.sh: parse errors in $TARGET" >&2
  else
    echo "check.sh: OK ($TARGET)"
  fi
  exit $status
fi

# Whole-project form: load every .gd with autoloads live.
"$GODOT" --headless --path . -s res://tests/run_tests.gd -- --parse-only
status=$?
if [ $status -ne 0 ]; then
  echo "check.sh: parse errors in the project" >&2
  exit 1
fi
echo "check.sh: OK (project parse)"
exit 0
