# FX4 — cosmetic legibility: report

- Date: 2026-12-09
- Lane: **U** for `systems/utilities/**` (overlay drawing only) and **B** for
  `systems/building_editor/ghost_preview.gdshader` plus the ghost material setup. Only those
  paths and `tests/test_utilities.gd` were written.
- No git command that changes files was run. Other fix agents edited other lanes in this shared
  checkout during the run; the gate was re-run after their `test_perf.gd` / `game_settings.gd`
  edits settled.

## F4 — utility overlay legibility: **FIXED**

- `systems/utilities/utility_line.gdshader:10-17` — new shader. Service lines are triangle strips;
  the vertex stage widens each vertex by a fixed `pixel_width` in screen pixels at its own depth
  (`VIEWPORT_SIZE.y` + `PROJECTION_MATRIX[1][1]`), so the width is constant at any zoom instead of
  a 1-px `PRIMITIVE_LINES` hairline.
- `systems/utilities/UtilityOverlay.gd:39` — `LINE_PIXEL_WIDTH := 6.0`, applied to the line
  material (`:75`) and carried into the shader.
- `systems/utilities/UtilityOverlay.gd:294` — `_append_ribbon()` emits two triangles per step with
  the segment's sideways direction in `ARRAY_TEX_UV2`; the shader uses it for the expansion.
- `systems/utilities/UtilityOverlay.gd:41-44` — lot markers are 3.0 m half-diagonal diamonds,
  lifted 0.5 m so their own ribbon cannot cover them; markers use the line shader with
  `render_priority = 8` (`:80`), after the ribbons, so a line never paints over its marker.
- `systems/utilities/UtilityOverlay.gd:246-270` — one marker per parcel connection point; if the
  services meet at one centroid the **worst** status wins (red > amber > green), so a green water
  diamond cannot hide a red power diamond. Each marker is anchored at its line's lateral offset,
  so it sits at the end of the line whose colour it carries.
- `systems/utilities/UtilityOverlay.gd:272` — `marker_color()` keeps green / amber / red for lots
  and the service tint for sources and tie-ins. Three status colours preserved.

Tests (would fail if the feature were removed):

- `tests/test_utilities.gd:603` `test_the_overlay_serves_the_provider_api_and_colours_edges` —
  asserts the line surface is `PRIMITIVE_TRIANGLES`, every vertex has a unit UV2 sideways
  direction, the shader contains `VIEWPORT_SIZE`, and the material carries the tuned
  `pixel_width`; also asserts the lot gets a marker in the marker surface.
- `tests/test_utilities.gd:248` `test_lot_markers_use_the_three_status_colours` — green under
  90 %, amber at 90 %, red for an unserved/overloaded lot, checked against both
  `marker_color()` and the marker-surface vertices.
- `tests/test_utilities.gd:332` `test_a_shared_lot_marker_shows_the_worst_service_status` — power
  (red) and water (green) on one lot; the mesh has the red marker and no green marker at that
  point.

Windowed check (temporary files only, deleted): `--demo-utilities`, 1600×900, 60 frames. At the
default 350 m camera the three service ribbons are ~3 screen px thick after foreshortening
(measured on the frame; the old lines were 1 px), red / green / amber, and the diamond markers
sit on their own lines at the sources and lots. The demo's overloaded power line shows red
diamonds, water green, sewage amber.

## F7 — placement ghost rim and outline: **FIXED**

- `systems/building_editor/ghost_preview.gdshader:12-14,21` — `rim_power` 1.35 (was 2.5),
  `rim_strength` 2.8 (was 1.4), new `rim_alpha` 0.55; `ALPHA = base_alpha + rim * rim_alpha`, so
  the fresnel edge is a wide translucent glow, not a ~1-px emission line. Valid blue / invalid
  red unchanged.
- `systems/building_editor/BuildingGhost.gd:12-14` — the rim constants; `:45-47` sets the three
  shader parameters on the ghost material.
- `systems/building_editor/BuildingGhost.gd:60-61` — footprint material has
  `no_depth_test = true` and `render_priority = 10`, so the shell cannot hide the outline at a
  28° view. Outline colour still switches with validity (`:89`).

Test:

- `tests/test_utilities.gd:950` `test_the_ghost_rim_and_footprint_read_on_top` — the ghost shader
  loads and uses a rim alpha term, `rim_strength >= 2.5`, `rim_power < 2.0`,
  `rim_alpha > 0.0`; the footprint has `no_depth_test`, a positive `render_priority`, and keeps
  `INVALID_COLOR` / `VALID_COLOR` for invalid / valid.

Windowed check (temporary files only, deleted): the FU5 driver was copied to the system temp
folder, its output path changed there, and `--mode=ghost` was run at 1600×900. Both captures show
the bright rim; the footprint outline is visible over the shell, blue when valid and red when
invalid.

## Gates (real output)

```text
$ bash scripts/check.sh
check: 242 scripts, 0 parse failures
check.sh: OK (project parse)
exit 0

$ bash scripts/test.sh utilities
test_utilities.gd               326 assertions, 0 failures
tests: 326 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh
test_architecture.gd            457 assertions, 0 failures
...
test_utilities.gd               326 assertions, 0 failures
tests: 28063 assertions, 0 failures
test.sh: OK
exit 0
```

## Proposed CRs

None. No frozen signature, name or return type was changed.

## Known gaps

- The footprint outline itself is still a 1-px line (the frozen `build_footprint_lines()` surface);
  F7 asked for it to be drawn on top, which it now is, but it stays thin when zoomed far out.
- The F7 capture used a temporary copy of the FU5 driver, not `scripts/test.sh` (headless cannot
  render); the headless test covers the material and shader parameters.
- A ribbon is flat on the plan plane, so a very shallow grazing view foreshortens it; the width is
  tuned for the default 350 m camera (~3 visible px).
- A shared lot marker shows the worst service status by design; the per-service detail stays on
  the line colours.
