#!/usr/bin/env bash
# Windowed BC2.1 pointer acceptance: real mouse events through the Studio view
# draw two blocks and a wall, move and resize a block, then add a fence and a
# half wall, and write shots/bc21/pointer_studio.png.
# NOT part of scripts/test.sh: that runner is headless. scripts/check.sh still
# parse-checks the driver.
#
#   bash tests/acceptance/studio_pointer_acceptance.sh
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

if [ ! -f project.godot ]; then
  echo "pointer acceptance: no project.godot in $(pwd)." >&2
  exit 1
fi

GODOT="$(bash scripts/godot.sh)" || exit 1
. scripts/class_cache.sh
refresh_class_cache "pointer acceptance"
mkdir -p shots/bc21

"$GODOT" --path . --resolution 1600x900 res://tests/acceptance/studio_pointer_acceptance.tscn
status=$?

if [ $status -ne 0 ]; then
  echo "pointer acceptance: FAILED (exit $status)" >&2
else
  echo "pointer acceptance: OK"
fi
exit $status
