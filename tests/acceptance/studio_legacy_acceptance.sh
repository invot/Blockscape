#!/usr/bin/env bash
# Windowed BC2.1 legacy-geometry acceptance: the 72 m² L-shaped legacy shell
# through the real Studio, a real mouse resize on another edge, undo/redo, save
# and reopen. Writes shots/bc21/legacy_geometry*.png.
# NOT part of scripts/test.sh: that runner is headless. scripts/check.sh still
# parse-checks the driver.
#
#   bash tests/acceptance/studio_legacy_acceptance.sh
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

if [ ! -f project.godot ]; then
  echo "legacy acceptance: no project.godot in $(pwd)." >&2
  exit 1
fi

GODOT="$(bash scripts/godot.sh)" || exit 1
. scripts/class_cache.sh
refresh_class_cache "legacy acceptance"
mkdir -p shots/bc21

"$GODOT" --path . --resolution 1600x900 res://tests/acceptance/studio_legacy_acceptance.tscn
status=$?

if [ $status -ne 0 ]; then
  echo "legacy acceptance: FAILED (exit $status)" >&2
else
  echo "legacy acceptance: OK"
fi
exit $status
