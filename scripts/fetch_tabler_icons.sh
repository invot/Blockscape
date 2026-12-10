#!/usr/bin/env bash
# Fetch the HUD's icons from the official Tabler Icons package (https://tabler.io/icons),
# pinned to one release, into assets/icons/tabler/ti-<name>.svg.
#
# Icons are NEVER drawn or hand-transcribed in this repo. The only edits are the two
# import-time rewrites skills/09 §4 requires, applied mechanically:
#   - stroke/fill "currentColor" -> "#000000" (Godot's SVG importer has no currentColor;
#     the HUD tints with ui/theme/shaders/icon_tint.gdshader)
#   - width/height 24 -> 48 so 24 px draws stay sharp at 150 % UI scale
# Path data, viewBox and stroke widths are byte-for-byte Tabler's.
#
# Usage: bash scripts/fetch_tabler_icons.sh        (needs network; re-run after editing ICONS)
set -euo pipefail

VERSION="3.56.0"
BASE="https://cdn.jsdelivr.net/npm/@tabler/icons@${VERSION}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${ROOT}/assets/icons/tabler"

# Tabler names. A "-filled" suffix selects icons/filled/<name>.svg.
ICONS=(
  armchair arrows-horizontal arrows-join arrows-split ball-tennis bike building-castle
  building-church building-community building-cottage building-skyscraper building-store building
  bulb bulldozer cash check circle-dot confetti corner-down-right crop crown device-desktop device-floppy
  droplet eraser flower gavel grid-dots hammer home-2 home horse-toy info-circle leaf map-pin
  mood-smile mountain parking pencil plant-2 player-play-filled plus resize road rotate school
  search settings shield-check shopping-cart sparkles square-rounded square swimming target-arrow
  trash tree trees trending-down trending-up users vector-bezier-2 volume walk wave-sine x
  zoom-in zoom-out
  # Building Creator: structure tools, history and view controls.
  wall layout-bottombar fence pointer arrow-back-up arrow-forward-up focus-centered layout-grid cube
  # Building Creator: Wave 3 opening, detail, site and massing descriptors.
  accessible arrows-right arrows-vertical door door-enter door-exit layout-align-middle
  layout-navbar layout-sidebar-right minus server-2 sign-right stack-2 stairs traffic-cone
  truck-delivery unlink window
)

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for name in "${ICONS[@]}"; do
  if [[ "$name" == *-filled ]]; then
    url="${BASE}/icons/filled/${name%-filled}.svg"
  else
    url="${BASE}/icons/outline/${name}.svg"
  fi
  out="${tmp}/ti-${name}.svg"
  if ! curl -fsS -o "$out" "$url"; then
    echo "fetch_tabler_icons: '${name}' is not in @tabler/icons@${VERSION} (${url})" >&2
    exit 1
  fi
  if grep -qiE '<script|onload=|href=' "$out"; then
    echo "fetch_tabler_icons: unexpected active content in ${name}; refusing" >&2
    exit 1
  fi
  sed -i -e 's/currentColor/#000000/g' -e 's/width="24"/width="48"/' -e 's/height="24"/height="48"/' "$out"
done

curl -fsS -o "${tmp}/LICENSE" "${BASE}/LICENSE"

# Replace the set: drop any ti-*.svg (and its .import) that is no longer listed.
mkdir -p "$DEST"
for old in "$DEST"/ti-*.svg; do
  [ -e "$old" ] || continue
  [ -e "${tmp}/$(basename "$old")" ] || rm -f "$old" "${old}.import"
done
cp "${tmp}"/ti-*.svg "$DEST"/
cp "${tmp}/LICENSE" "$DEST/LICENSE"
echo "fetch_tabler_icons: ${#ICONS[@]} icons from @tabler/icons@${VERSION} -> ${DEST#"$ROOT"/}"
