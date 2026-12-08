#!/usr/bin/env bash
# Shared by check.sh and test.sh. Godot writes the global script-class cache when it
# scans the project; without it, every `class_name` cross-reference fails to resolve:
#   Parse Error: Identifier "Foo" not declared in the current scope.
# The cache also goes stale when a new class_name file appears, so refresh it when any
# .gd is newer. Verified on 4.8-beta3: one headless editor pass writes the cache.
#
# Requires: cwd = project root, $GODOT set to the resolved binary.
refresh_class_cache() {
  local label="${1:-gate}"
  local cache=.godot/global_script_class_cache.cfg
  local needs_scan=0
  if [ ! -f "$cache" ]; then
    needs_scan=1
  elif [ -n "$(find core data systems ui scenes tests -name '*.gd' -newer "$cache" -print -quit 2>/dev/null)" ]; then
    needs_scan=1
  fi
  if [ "$needs_scan" -eq 1 ]; then
    echo "$label: refreshing the script class cache…" >&2
    "$GODOT" --headless --path . --editor --quit >/dev/null 2>&1
  fi
  if [ ! -f "$cache" ]; then
    echo "$label: WARNING: the script class cache is still missing (read-only tree, or the editor pass failed)." >&2
    echo "         If you see 'Identifier ... not declared', run the editor once by hand." >&2
  fi
}
