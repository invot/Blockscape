#!/usr/bin/env bash
# One-command windowed P1.4 acceptance: studio -> save -> three placements -> undo.
# NOT part of scripts/test.sh: that runner is headless and only discovers
# tests/test_*.gd. scripts/check.sh still parse-checks the driver.
#
#   bash tests/acceptance/studio_placement_acceptance.sh
#
# Exit 0 means all 43 checks passed; the driver writes three screenshots to shots/.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

if [ ! -f project.godot ]; then
  echo "studio acceptance: no project.godot in $(pwd)." >&2
  exit 1
fi

GODOT="$(bash scripts/godot.sh)" || exit 1
. scripts/class_cache.sh
refresh_class_cache "studio acceptance"
mkdir -p shots

"$GODOT" --path . res://tests/acceptance/studio_placement_acceptance.tscn
status=$?

if [ $status -ne 0 ]; then
  echo "studio acceptance: FAILED (exit $status)" >&2
else
  echo "studio acceptance: OK"
fi
exit $status
