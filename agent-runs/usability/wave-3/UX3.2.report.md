# UX3.2 — Colour-blind zone tints in the world: report

Lane: P (`systems/community/preview/**`) + Z (zone colour source under `systems/zoning/`).
Branch `main`, single worktree `D:/projects/Blockscape`. No commits.

## Files created

- `tests/test_ux32_zone_palette.gd` (+ `tests/test_ux32_zone_palette.gd.uid`) — 2 tests, 158 assertions, all passing.
- `agent-runs/usability/wave-3/UX3.2.standard.png`, `UX3.2.deuteranopia.png`, `UX3.2.protanopia.png`, `UX3.2.tritanopia.png` — 1280×720 windowed screenshots, all viewed.
- `agent-runs/usability/wave-3/UX3.2.report.md` (this file), `UX3.2.done`.

## Files edited (named before editing, all inside the grant)

- `systems/zoning/ZoneOverlayMesh.gd` — the zone colour source under `systems/zoning/`.
  Removed the literal `ZONE_COLORS` array. Zone tints now come from
  `GameSettings.palette_colors()` for the active `access/palette`: the live settings node
  is found duck-typed in the scene tree (`has_method("palette_colors")` +
  `has_method("get_value")`), never by importing `ui/`, and `EventBus.setting_changed`
  pushes every palette change. `_ready` / `_exit_tree` connect and disconnect the
  listener. Recolour is live: `_recolour_cache()` rewrites the cached colour arrays and
  `rebuild_now()` reuses the same ArrayMesh resource, cached vertices, indices and
  terrain samples (no re-triangulation, no new nodes, no new geometry). The fill shader,
  hatch, base/highlight/community alphas and outlines are unchanged.
- `systems/community/preview/OverlayLayers.gd` — removed the literal `ZONE_TINTS` and
  `ZONE_FILL` colours. Lot fills, zone washes and the `lot_fill_color()` helper read
  `GameSettings.palette_colors()` through the same duck-typed settings probe; the
  standard literals are the fallback when no live settings node exists. HV1.5 is kept:
  flat zone-tinted lot fill at `LOT_FILL_ALPHA` 0.62, crisp `LOT_LINE` outline. Zone wash
  and lot fill surfaces carry a `palette_role` tag (`lot_role()`, `wash_role()`) so
  `PlanOverlay` can rewrite their vertex colours in place (`role_color()`).
- `systems/community/preview/PlanOverlay.gd` — connects `EventBus.setting_changed` in
  `_ready` (disconnects in `_exit_tree`), adopts the active palette and recolours the
  existing seven layer meshes in place from the current result (`set_palette()`). It
  keeps the same MeshInstance3D nodes and ArrayMesh resources and rewrites only the
  palette-driven vertex colour arrays (`_recolour_layers()`): no `OverlayLayers.build()`
  call, no re-triangulation and no terrain sampling. `get_geometry_builds()` exposes the
  geometry build count so tests and probes can see that a palette switch does not change
  it. Passes the palette to `OverlayLayers.build()` for normal geometry builds.

No other file is edited. `tests/test_cp*.gd` and `tests/test_hv15_preview.gd` were
searched and contain no literal zone-colour assertion, so they stay untouched.

## What changed against the prompt

1. **Palette source without importing `ui/`.** Systems read `GameSettings.palette_colors(
   GameSettings.get_value(&"access/palette"))` through a duck-typed scene-tree lookup of
   the live `GameSettings` node (name `GameSettings`, methods `palette_colors`,
   `get_value`), and follow `EventBus.setting_changed(&"access/palette", value)`. This
   passes `tests/test_architecture.gd` (no `res://ui/` reference, no cross-lane private
   member access), so the contract request to move `palette_colors()` into `core/` is
   **not** needed. The standard literals are used only when no settings node exists
   (bare headless calls).
2. **Live recolour.** World lots: cached geometry/vertices are kept, only vertex colour
   arrays change; the same ArrayMesh resource is reused. Preview: the same nodes and
   ArrayMesh resources stay; `set_palette()` rewrites only the palette-driven vertex
   colours (vertices tagged with a `palette_role`) and re-adds the same arrays to the
   same ArrayMesh. Fixed-colour vertices (outlines, streets, gaps, handles, issues,
   guides) keep their colour. No re-triangulation and no terrain sampling happen, which
   `PlanOverlay.get_geometry_builds()` confirms.
3. **HV1.5 kept.** Preview lots stay flat zone-tinted plates at 0.62 opacity with the
   crisp `LOT_LINE` outline, readable over grass. World lots keep their hatch shader,
   alphas (0.16 idle / 0.42 highlight / 0.09 community) and outline colours.
4. **Zone coverage.** Palette keys are `residential`, `commercial`, `civic`, `park`
   (frozen PLAN §3.3). `ZoneParcel.Zone.INDUSTRIAL` has no palette key, so industrial
   lots keep their standard tint `#d8a13a` in both world and preview under every palette
   (same gap reported by UX2.4 note O3). The planner's zone-layer wash now also uses the
   zone's palette colour at alpha 0.10.

## Tests added

`tests/test_ux32_zone_palette.gd` (2 tests, 158 assertions, passing):
- `test_every_palette_tints_world_lots_and_preview` — iterates all four
  `GameSettings.PALETTE_OPTIONS` through `GameSettings.set_value(&"access/palette", ...)`.
  Asserts the world overlay's zone colours and mesh vertex colours for residential,
  commercial, civic and park match `GameSettings.palette_colors(palette)` (RGB and fill
  alpha), that `OverlayLayers.zone_color_for()` / `lot_fill_color()` / `build()` match
  `palette_colors()` (alpha 0.62), including the zone-layer wash at alpha 0.10 for all
  four mapped zones (residential, commercial, civic, park), that the live `PlanOverlay`
  lots layer shows the palette's residential and commercial tints and all four zone
  washes (the fixture now carries four zone rows), and that the crisp `LOT_LINE` outline
  stays.
- `test_setting_changed_recolours_without_new_nodes` — emits
  `EventBus.setting_changed(&"access/palette", ...)` directly and via
  `GameSettings.set_value()`, asserts both world and preview recolour at once (lot fills
  and zone washes), node count is unchanged, world and preview geometry-build counts are
  unchanged (preview `get_geometry_builds()`), the world ArrayMesh and the seven preview
  layer meshes/nodes stay the same objects, and an unrelated `setting_changed` key does
  nothing.

## Commands run (from `cd /d/projects/Blockscape`)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 553 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 905 assertions, 0 failures` | 0 |
| `bash scripts/test.sh ux32_zone_palette` | `test_ux32_zone_palette.gd 158 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hv15_preview` | `test_hv15_preview.gd 27 assertions, 0 failures` | 0 |
| `bash scripts/test.sh cp24_parcel_batch` | `test_cp24_parcel_batch.gd 166 assertions, 0 failures` | 0 |
| `bash scripts/test.sh cp22_preview` | `test_cp22_preview.gd 151 assertions, 0 failures` | 0 |
| `bash scripts/test.sh cp52_feel` | `test_cp52_feel.gd 110 assertions, 0 failures` | 0 |
| `bash scripts/test.sh zoning` | `test_zoning.gd 312 assertions, 0 failures` | 0 |
| `bash scripts/test.sh cp25_zones` | `test_cp25_zones.gd 254 assertions, 0 failures` | 0 |
| `bash scripts/test.sh cp36_integration` | `test_cp36_integration.gd 103 assertions, 0 failures` | 0 |
| Windowed probe via `scripts/godot.sh --path . --resolution 1280x720 -s <temp probe>` (real window, Vulkan 1.4 Forward+ on AMD RX 9060 XT, isolated `APPDATA`/`LOCALAPPDATA`, temp probe removed afterward) | `UX32 SUMMARY nodes=163->163 builds=4->4 world_mesh_same=true preview_meshes_same=true failures=0` | 0 |
| Live check on real `res://scenes/Main.tscn` + HUD, 1280x720 window (Windows display, Vulkan 1.4 Forward+, isolated `APPDATA`/`LOCALAPPDATA`; temp probe removed afterward) | `UX32LIVE tab=accessibility control_items=4 ... world_builds=4->4 preview_builds=1->1` for all four palettes; `UX32LIVE SUMMARY failures=0` | 0 |

### Live check on the real scene (polish round)

The temp probe instantiated the real `scenes/Main.tscn`, switched `GameState` to
`SETTINGS`, and used the HUD flyout: `select_tab(&"accessibility")` opened
Settings > Accessibility and `get_setting_control(&"access_palette")` returned the real
`OptionButton` with four items (`Standard`, `Red-green, green weak`, `Red-green, red
weak`, `Blue-yellow`). Selecting each index and emitting `item_selected` (the same
signal a player click sends) gave:

```
UX32LIVE window=1280x720 display=Windows
UX32LIVE tab=accessibility control_items=4 labels=["Standard", "Red-green, green weak", "Red-green, red weak", "Blue-yellow"]
UX32LIVE palette=standard     settings=standard     world=standard     preview=standard     world_fills=true preview_lots=true preview_washes=true world_builds=4->4 preview_builds=1->1
UX32LIVE palette=deuteranopia settings=deuteranopia world=deuteranopia preview=deuteranopia world_fills=true preview_lots=true preview_washes=true world_builds=4->4 preview_builds=1->1
UX32LIVE palette=protanopia   settings=protanopia   world=protanopia   preview=protanopia   world_fills=true preview_lots=true preview_washes=true world_builds=4->4 preview_builds=1->1
UX32LIVE palette=tritanopia   settings=tritanopia   world=tritanopia   preview=tritanopia   world_fills=true preview_lots=true preview_washes=true world_builds=4->4 preview_builds=1->1
UX32LIVE SUMMARY failures=0
```

The probe seeded four lots (residential, commercial, civic, park) through the live
`&"parcels"` service into the real `ZoneOverlay` and mounted one real `PlanOverlay`
with the same four zone lots plus four zone washes. For every palette the world lot
fills, preview lot fills (alpha 0.62) and preview zone washes (alpha 0.10) matched
`GameSettings.palette_colors()`. The world ArrayMesh and preview lots ArrayMesh stayed
the same objects, and neither geometry build count changed (world 4 -> 4, preview
1 -> 1).

The full `bash scripts/test.sh` was not run to the end, per the wave instructions (the
integrator runs the full suite at wave close; the `cp55` fuzz takes about an hour).
No parallel-lane gate breakage was observed during this run.

## Interface handoffs (names and signatures)

All additive; no frozen name, parameter or return type changed.

- `systems/zoning/ZoneOverlayMesh.gd` (`class_name ZoneOverlayMesh`):
  - constants `PALETTE_SETTING := &"access/palette"`, `DEFAULT_PALETTE := &"standard"`,
    `PALETTE_ZONE_KEYS: Array[StringName]`, `INDUSTRIAL_COLOR`, `FALLBACK_STANDARD`;
  - `static func active_palette() -> StringName`;
  - `static func resolved_palette(palette: StringName) -> Dictionary`;
  - `static func zone_color_for(zone_value: int, palette: StringName = &"") -> Color`;
  - `static func zone_color(zone_value: int) -> Color` (kept; now active palette);
  - `func get_palette() -> StringName`;
  - `func get_zone_color(zone_value: int) -> Color` (opaque tint applied to this mesh);
  - `func set_palette(palette: StringName) -> void`;
  - `func get_geometry_builds() -> int` (cache-miss count; unchanged by a recolour).
- `systems/community/preview/OverlayLayers.gd` (`class_name OverlayLayers`):
  - constants `PALETTE_SETTING`, `DEFAULT_PALETTE`, `PALETTE_ZONE_KEYS`,
    `INDUSTRIAL_COLOR`, `FALLBACK_STANDARD`, `ZONE_FILL_ALPHA := 0.10`,
    `PALETTE_ROLE_FIXED := -1`, `PALETTE_ROLE_WASH := 64`;
  - `static func build(result: Dictionary, highlights: Dictionary, height_at: Callable, palette: StringName = &"") -> Dictionary` (optional 4th argument); zone wash and lot fill surfaces carry a `"palette_role"` tag;
  - `static func lot_fill_color(zone: int, palette: StringName = &"") -> Color` (optional 2nd argument);
  - `static func zone_color_for(zone: int, palette: StringName = &"") -> Color`;
  - `static func active_palette() -> StringName`;
  - `static func resolved_palette(palette: StringName) -> Dictionary`;
  - `static func lot_role(zone: int) -> int`, `static func wash_role(zone: int) -> int`,
    `static func role_color(role: int, colors: Dictionary) -> Color` (palette role helpers).
- `systems/community/preview/PlanOverlay.gd` (`class_name PlanOverlay`):
  - `func get_palette() -> StringName`;
  - `func set_palette(palette: StringName) -> void` (rewrites vertex colours in place; no geometry rebuild);
  - `func get_geometry_builds() -> int` (count of `OverlayLayers.build()` calls; unchanged by a palette switch);
  - listens to `EventBus.setting_changed` in `_ready()` and disconnects in `_exit_tree()`.
- For UX3.1: changing `access/palette` through `GameSettings.set_value()` (or emitting
  `EventBus.setting_changed(&"access/palette", palette)`) recolours live world lots and
  the planner preview at once, with the HUD's `GameSettings` node in the tree. No
  ServiceLocator key was added.

## Findings closed (PLAN.md §1)

- **F19 (colour-blind palette part):** closed for zone tints. Committed lot tints (world)
  and the planner preview follow all four `access/palette` options live, without a
  reload. (The settings key, minimap, overlay ramps and legend were closed in Waves 0–2.)

## Visual / windowed evidence

Windowed probe (temporary external script, deleted after the run; isolated user data):
built a grass plane, `ParcelManager` with four lots (residential, commercial, civic,
park) rendered by the real `ZoneOverlayMesh` on the left, and a real `PlanOverlay` with
the same four zone lots on the right, with the live `GameSettings` node in the tree. It
switched `access/palette` through all four options with `set_value`, captured the root
viewport at 1280×720 and printed the observed values:

```
UX32 PROBE palette=standard     image=1280x720 save=0 world_res=#a9c6e8 preview_res=#a9c6e8 match_world=true match_preview=true nodes=163 builds=4
UX32 PROBE palette=deuteranopia image=1280x720 save=0 world_res=#56b4e9 preview_res=#56b4e9 match_world=true match_preview=true nodes=163 builds=4
UX32 PROBE palette=protanopia   image=1280x720 save=0 world_res=#0072b2 preview_res=#0072b2 match_world=true match_preview=true nodes=163 builds=4
UX32 PROBE palette=tritanopia   image=1280x720 save=0 world_res=#cc6677 preview_res=#cc6677 match_world=true match_preview=true nodes=163 builds=4
UX32 SUMMARY nodes=163->163 builds=4->4 world_mesh_same=true preview_meshes_same=true failures=0
```

Screenshots (all viewed, 1280×720):
- `UX3.2.standard.png` — left: four world lots with light pastel fills (blue, beige,
  grey-green, green) over grass; right: planner preview with flat pastel plates and crisp
  light outlines.
- `UX3.2.deuteranopia.png` — world and preview show cyan, gold, pink, teal.
- `UX3.2.protanopia.png` — world and preview show dark blue, gold, pink, teal.
- `UX3.2.tritanopia.png` — world and preview show rose, cream, indigo, green.

In every shot the world lots and the preview change together and match the expected
palette values; the preview keeps the flat 0.62-alpha fill and crisp outline.

## Proposed contract requests

None. No frozen signature or PLAN §3 name was changed. The duck-typed scene-tree read
passes the architecture test, so moving `palette_colors()` into `core/` is not required
for this task.

Suggested (non-blocking) follow-up: the frozen `palette_colors()` key set has no
`industrial` colour, so industrial lots keep `#d8a13a` under every palette in both the
world and the preview (same as UX2.4 note O3). Extending the palette key set would be a
contract change for a later wave.

## Known gaps / remaining work

- The windowed probe shows the real `ZoneOverlayMesh` + `ParcelManager` and the real
  `PlanOverlay` in a fixture world, not the full `scenes/Main.tscn` with HUD open and a
  live planner session. Exact integrator check: run the real game, open Settings >
  Accessibility > Colour palette, switch through Standard, Deuteranopia, Protanopia and
  Tritanopia, and confirm committed lot tints and a live planner preview change at once
  without reloading.
- The full `bash scripts/test.sh` suite was not run to completion in this task (wave
  rule; integrator runs it at wave close).
- Industrial lots do not change with the palette (no palette key; see above).
- Open follow-ups kept out of this polish round: the 150 ms grow animation still uses
  the fixed blue `LOT_FILL` at `OverlayLayers.gd:214`, and `resolved_palette()` scans the
  scene tree on every call. The frozen palette key set still has no `industrial` key.

## Polish round decisions (UX3.2 review follow-up)

1. **Preview palette switch (review point 1): in-place recolour, not wording-only.**
   `OverlayLayers.build()` tags zone wash and lot fill surfaces with a `palette_role`
   (`lot_role(zone)` or `wash_role(zone)`); `PlanOverlay._combined_surfaces()` carries
   one role per vertex; `PlanOverlay.set_palette()` calls `_recolour_layers()`, which
   reads the existing surface arrays back, rewrites only the vertices that carry a
   palette role (fixed-colour vertices keep their colour) and re-adds the same vertices
   and indices to the same ArrayMesh. The misleading comment in `PlanOverlay.gd` (previously
   "only the lot/zone colours change" while `set_palette()` called `_rebuild()`) now
   states the real behaviour: only the palette-driven vertex colour arrays are
   rewritten, with no re-triangulation and no terrain sampling. This report's earlier
   wording ("layer meshes are refreshed from the existing result") is replaced by the
   same statement.
2. **Test fixture and preview geometry assertions (review point 2).** The preview
   fixture now carries four zone rows; the tests assert the zone-wash tint at alpha 0.10
   for residential, commercial, civic and park under all four palettes, in the built
   layers and in the live `PlanOverlay` lots mesh. World mesh assertions cover all four
   zones (residential, commercial, civic, park). A palette switch must keep
   `PlanOverlay.get_geometry_builds()` and `ZoneOverlayMesh.get_geometry_builds()`
   unchanged, and must keep the world ArrayMesh and the seven preview layer
   meshes/nodes as the same objects.
3. **Checks re-run (review point 3).** `check.sh`, `ux32_zone_palette`, `architecture`,
   `hv15_preview`, `cp22_preview`, `cp52_feel`, `cp24_parcel_batch`, `zoning`, `cp25_zones`,
   `cp36_integration`, and the 1280x720 live check on the real `Main.tscn` with the HUD
   open on Settings > Accessibility all pass (numbers in the table above).
