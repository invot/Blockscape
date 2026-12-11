#!/usr/bin/env bash
# Windowed BC7.1 release acceptance: the four DESIGN.md release scenarios, from the
# title screen's Sandbox button through the real district. Writes
# shots/bc71_release/*.png and RELEASE METRIC lines.
# NOT part of scripts/test.sh: that runner is headless. scripts/check.sh still
# parse-checks the driver. Runs with a throwaway APPDATA so the player's own
# library and saves are never read or written.
#
#   bash tests/acceptance/creator_release_acceptance.sh            # 1280x720
#   bash tests/acceptance/creator_release_acceptance.sh 1920x1080
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

if [ ! -f project.godot ]; then
  echo "release acceptance: no project.godot in $(pwd)." >&2
  exit 1
fi

RESOLUTION="${1:-1280x720}"
GODOT="$(bash scripts/godot.sh)" || exit 1
. scripts/class_cache.sh
refresh_class_cache "release acceptance"
mkdir -p shots/bc71_release

ISOLATED="$(mktemp -d)"
export APPDATA="$(cygpath -w "$ISOLATED" 2>/dev/null || echo "$ISOLATED")"
"$GODOT" --path . --resolution "$RESOLUTION" res://tests/acceptance/creator_release_acceptance.tscn
status=$?
rm -rf "$ISOLATED"

if [ $status -ne 0 ]; then
  echo "release acceptance: FAILED (exit $status)" >&2
else
  echo "release acceptance: OK"
fi
exit $status
