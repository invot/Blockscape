# UX2.4 — A useful minimap: report

Lane: H · minimap. Branch `main`, single worktree `D:/projects/Blockscape`. No commits. `ui/HUDRoot.gd`, `ui/HUDRoot.tscn` and `ui/flyout/flyout_content.gd` were not edited.

## Files created
- `tests/test_ux24_minimap.gd` (+ `tests/test_ux24_minimap.gd.uid`) — 4 required tests, 48 assertions, all passing.
- Screenshots in `agent-runs/usability/wave-2/`:
  - `UX2.4.before.png` — new sandbox: district outline and border road on the minimap.
  - `UX2.4.after.png` — after a community is committed and the camera zoomed in: streets, 8 lots in zone colours, community outline, gold camera view rectangle.
  - `UX2.4.palette_deuteranopia.png` — palette switched to deuteranopia (map popover open): the same 8 lots repainted in the deuteranopia colours.
- `agent-runs/usability/wave-2/UX2.4.report.md` (this file), `UX2.4.done`.
- Temporary windowed probe script and scene (`UX2.4.probe.gd`, `UX2.4.probe.tscn`) were removed after the run; only the screenshots remain.

## Files edited (all inside the UX2.4 grant)
- `ui/minimap/mini_map_snapshot.gd` — snapshot now carries palette id and zone colours, communities, buildings, and road spans tagged with a width class. `gather()` reads live communities (`ServiceLocator &"parcels"` → `get_communities()`) and buildings (`ServiceLocator &"buildings"` → `get_all()`/`get_instances()`). Palette colours come from `GameSettings.palette_colors(get_value(&"access/palette"))`; zones residential/commercial/civic/park map to palette keys, `green` falls back to the park key, other zones use `WorldRead.zone_color`. Road width classes use thresholds 6 m / 12 m (0 narrow path/alley, 1 lane/street, 2 avenue/boulevard). Snapshot/render-model split kept.
- `ui/minimap/mini_map_render_model.gd` — render model now carries `district_bounds` (four inner corners, chrome not a layer), mapped `communities`, mapped `buildings` centres and `building_footprints`, road `road_classes` parallel to `roads`, plus layers `LAYER_COMMUNITIES` and `LAYER_BUILDINGS`. Layer order: grid, parcels, communities, roads, buildings, contours, frustum. `road_class_count()` and `road_width_px()` added (`ROAD_WIDTH_PX = [1.0, 1.75, 2.75]`).
- `ui/minimap/mini_map_view.gd` — draws all required kinds in order (background, grid, contours, parcel fills, community outlines, roads by width class, building footprints or dots, camera view footprint fill+outline, district bounds outline, hover/selection outlines, ring). District outline `INK_700` 1.5 px; road colours `[PEARL_300, TEXT_400, TEXT_500]` with widths `[1.0, 1.75, 2.75]`. Listens to `EventBus.setting_changed` for `&"access/palette"` and refreshes colours. Redraw is signature-gated (`_state_signature()` covers bounds, palette, snapshot world data, hover/selection, contours, frustum, camera transform/getters and last camera target), so `queue_redraw()` is not called per frame; the 12 Hz `advance()` refresh stays. Left click centres the camera; dragging keeps moving it. Camera is found duck-typed: `WorldRefs.current.camera` → `WorldRefs.current.world_viewport.get_camera_3d()` → `get_viewport().get_camera_3d()`; movement uses `set_view(...)` when the camera exposes yaw/pitch/elevation getters, else `frame_position(point)`, else `set_view(point, 0, 60, 350)`. `_gui_input` ignores any event outside `Rect2(Vector2.ZERO, size)`. Tooltip `TOOLTIP_TEXT := "Map: click to move the view"` is set in `_ready`.
- `ui/minimap/mini_map_module.gd` — module, holder and view expand-fill; `holder.resized` → `_sync_view_size()` makes the view fill the holder (`position = ZERO`, `size = holder.size`). Minimum map size `Tokens.MAP_SIZE` (140); standalone 68 px tests still pass because `MiniMapView` keeps its `Tokens.MINIMAP_SIZE` minimum. Tooltip set on module and view. Popover copy now includes the `communities` and `buildings` layers.
- Existing minimap tests needed no edits; they still pass unchanged.

## Tests added
`tests/test_ux24_minimap.gd` (4 tests, 48 assertions, passing):
- `test_render_model_contains_each_district_kind_with_palette_colours` — fake snapshot of roads (all 3 width classes), two communities and lots; render model contains district bounds, communities, roads with classes, lots with active-palette zone colours, buildings dots/footprints, frustum and layers.
- `test_a_palette_change_updates_the_map_colours` — changes `access/palette` through `EventBus.setting_changed` with a temporary settings file; view palette and lot colours change; snapshot rebuild picks up the new colours.
- `test_click_moves_the_camera_and_outside_events_are_ignored` — fake Camera3D whose only movement method is `frame_position` (it has no `set_view`); click at a map point calls the camera with the world point matching `world_point_at`; dragging moves it again; clicks outside the view rect are ignored and do not move the camera.
- `test_no_redraw_is_requested_when_nothing_changed` — repeated `advance()`/`refresh_world()` with no world or camera change leaves `get_redraw_count()` unchanged; a camera move then requests one redraw.

## Commands run (from `cd /d/projects/Blockscape`)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` (final run after last edit) | 0 |
| `bash scripts/test.sh ux24_minimap` | `test_ux24_minimap.gd 48 assertions, 0 failures` / `test.sh: OK` (final run after last edit) | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh` (full suite) | 63 test files reported through `test_cp54_hud_polish.gd`, all `0 failures`, no `FAIL` lines; the run then entered `test_cp55_invariants.gd` (300-boundary seeded fuzz, about 80 min in wave 1). It printed `cp55 fuzz: 0/300 boundaries, 8207 ms` and `cp55 fuzz: 25/300 boundaries, 498450 ms` (projected ~100 min) and was stopped there. Not a full-suite pass; the remaining files (including `test_ux24_minimap.gd` and `test_ux2*.gd`) were not reached by this run and were covered by the focused runs above. | stopped |
| `bash scripts/test.sh hud_binding` | `669 assertions, 1 failures` — `test_flyout_refreshes_when_the_world_changes :: terrain drawer: got Terrain, want Terraform` | 1 |
| `bash scripts/test.sh hud_chrome` | `576 assertions, 2 failures` — `paused shows the play glyph: got Play (Space), want Play`; `playing shows pause: got Pause (Space), want Pause` | 1 |
| `bash scripts/test.sh review_fixes` | `147 assertions, 3 failures` — `Happy · 72%` tooltip now has a why sentence; `Terrain (1)` vs `""` and vs `Terraform` (stale UX2.1 expectations) | 1 |
| `bash scripts/test.sh inspector` | `283 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv11_regions` | `146 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh perf` | `test_cp53_perf.gd 131 assertions, 0 failures`; `test_perf.gd 223 assertions, 0 failures` (`tests: 354 assertions, 0 failures`) / `test.sh: OK` | 0 |

Transient/concurrent gate notes (retried once, same result):
- `hud_binding`, `hud_chrome` and `review_fixes` fail only on stale expectations created by **UX2.1** (`ui/chrome/mode_switcher_module.gd`, `ui/chrome/flyout_drawer.gd`, `ui/chrome/money_panel.gd`, `ui/vitals/vitals_module.gd`) and **UX2.2** (`ui/flyout/flyout_content.gd` title `Terrain`). UX2.1's report lists the exact test edits in its integrator handoff. None of these failures is in minimap code; I did not edit those tests (outside grant).
- Earlier in the wave, `scripts/check.sh` failed on mid-edit **UX2.3** files (`tests/test_hv31_planner_columns.gd` type inference, `ui/community/planner_review_card.gd`); that cleared once UX2.3 finished and the final `check.sh` passed with 0 parse failures.
- `ERROR: Convex decomposing failed!` lines in windowed/test logs during community planning come from `systems/community/generation/LotTiler.gd` (`_convex_parts`), not from the minimap; the same lines appear in `test_cp53_perf.gd`.

## Windowed check (observed)
Probe run through `scripts/godot.sh` with a real window (Vulkan, 1280x720, isolated `APPDATA`/`LOCALAPPDATA`), temporary scene removed after the run. Result: `UX24 PASSES=21 FAILURES=0`, exit 0.
- **New sandbox:** map view mounted in the bottom panel, tooltip `Map: click to move the view`; map view size `(140.0, 148.0)` — it fills the space the bottom panel gives the module (no HUDRoot size request needed). Empty world shows the district outline (navy border around the map inner rect) and the border road (thick dark line along the bottom edge inside the outline). Screenshot `UX2.4.before.png`.
- **Community committed:** committed a rectangular community through the live planner session (`confirm_commit=true`): communities 1, parcels 8, roads 797 → 1138. Minimap layers `[grid, parcels, communities, roads, frustum]`; streets and 8 lots appear, lots match standard palette colours 8/8, blue community outline shown. After zooming the camera in (`set_view(focus, 0°, 70°, 60m)`), the gold camera view rectangle is clearly visible inside the map (frustum world quad clipped to the map). Screenshot `UX2.4.after.png`.
- **Navigation:** click moved camera focus `(40, 0, 0)` → `(109.375, 0, -43.53)` matching `world_point_at`; drag moved focus to `(-109.375, 0, 87.06)` matching the dragged map point.
- **Palette:** switching `access/palette` to `deuteranopia` updated `view.get_palette()` and repainted the 8 residential lots (8/8 changed to the deuteranopia colour). Screenshot `UX2.4.palette_deuteranopia.png` (map popover open).
- Buildings were not present in the committed probe world (building registry empty after this commit). Building dots/footprints are covered by `test_render_model_contains_each_district_kind_with_palette_colours`, which builds the render model from a snapshot that carries the building entries directly (the test file's `FakeBuildingRegistry` helper class is declared but unused).

## Interface handoffs (names and signatures for later prompts)
- `ui/minimap/mini_map_snapshot.gd` (`MiniMapSnapshot`):
  - constants `PALETTE_ZONE_KEYS: Array[StringName] = [&"residential", &"commercial", &"civic", &"park"]`, `ROAD_WIDTH_CLASSES := 3`, `ROAD_CLASS_THRESHOLDS: Array[float] = [6.0, 12.0]`.
  - `static func gather(bounds_rect: Rect2, cached_contours: PackedVector2Array = PackedVector2Array(), palette_id: StringName = &"") -> MiniMapSnapshot` (new optional third arg; live reads communities/buildings and active palette).
  - `static func build(bounds_rect: Rect2, parcel_list: Array, segments: Array, contour_segments: PackedVector2Array = PackedVector2Array(), extra: Dictionary = {}) -> MiniMapSnapshot`; `extra` optional keys `"palette": StringName`, `"communities": Array`, `"buildings": Array`.
  - `static func active_palette() -> StringName`, `static func palette_color_for(zone: StringName, palette_id: StringName = &"") -> Color`, `static func road_width_class(segment: Variant) -> int`, `static func class_for_width(width: float) -> int`.
  - fields added: `palette: StringName`, `communities: Array` (`{"polygon": PackedVector2Array, "id": StringName}`), `buildings: Array` (`{"center": Vector2, "footprint": PackedVector2Array, "id": StringName}`); road entries are now `{"a": Vector2, "b": Vector2, "width_class": int}` (still read `a`/`b` by the view; old code reading only `a`/`b` still works).
  - getters `get_community_count() -> int`, `get_building_count() -> int`.
- `ui/minimap/mini_map_render_model.gd` (`MiniMapRenderModel`):
  - constants `LAYER_COMMUNITIES := &"communities"`, `LAYER_BUILDINGS := &"buildings"`, `ROAD_WIDTH_PX: Array[float] = [1.0, 1.75, 2.75]`.
  - `static func road_width_px(width_class: int) -> float`, `func road_class_count(width_class: int) -> int`.
  - fields added: `district_bounds: PackedVector2Array`, `communities: Array` (`{"polygon", "outline"}`), `buildings: Array` (`{"center", "radius"}`), `building_footprints: Array` (`{"polygon"}`), `road_classes: PackedInt32Array` (parallel to `roads`). `static func build(...)` signature unchanged.
- `ui/minimap/mini_map_view.gd` (`MiniMapView`):
  - `const TOOLTIP_TEXT := "Map: click to move the view"`, `const ROAD_COLORS: Array[Color] = [Tokens.PEARL_300, Tokens.TEXT_400, Tokens.TEXT_500]`.
  - `func get_redraw_count() -> int`, `func get_palette() -> StringName`. `refresh_world()`, `advance(delta)`, `get_refresh_count()`, `world_point_at(local)`, `build_render_model(control_size)`, `get_frustum()`, `set_layer_visible/is_layer_visible` unchanged in name/signature.
- `ui/minimap/mini_map_module.gd` (`MiniMapModule`): `get_view()`, `open_map_popover()`, `close_map_popover()`, `is_map_popover_open()`, `get_popover_view()`, `set_layer_visible()`, `is_layer_visible()` unchanged; module now expands vertically and keeps the view sized to its holder (`_sync_view_size()`). No public API removed.

## PLAN.md §1 findings
- Closed: **F17 (minimap part)** — the minimap now shows the district, roads, communities, lots in active-palette zone colours, buildings and the camera view footprint, and click/drag moves the camera. The clock part of F17 is closed by UX2.1.
- Not closed here: none (no other F-number belongs to UX2.4). F17 is fully closed once UX2.1 and UX2.4 are integrated.

## Proposed contract requests
None. No PLAN.md §3 name, signature, key or action id was changed. All edits are inside `ui/minimap/**` and `tests/test_ux24_minimap.gd`. `ui/` still reaches services only through `ServiceLocator`/`WorldRead` (no `systems/` import).

## Known gaps / integrator handoff
- **Full suite not completed:** stopped in `test_cp55_invariants.gd` seeded fuzz after 25/300 boundaries (498 s; ~100 min projected, matches wave 1's ~80 min note). All 63 files before it passed with 0 failures. Run `bash scripts/test.sh` to completion at integration time; the remaining UX2.x test files were not reached by that run.
- **No HUDRoot size request:** the map fills the module space it is given — measured view size `(140.0, 148.0)` in the 1280x720 windowed run (bottom panel holder height 148 px). If UX2.1 later gives the module a smaller or larger holder, `_sync_view_size()` follows it; minimum map width is 140 px and 68 px for standalone views.
- **Stale tests outside grant:** `tests/test_hud_binding.gd`, `tests/test_hud_chrome.gd`, `tests/test_review_fixes.gd` need the edits listed in UX2.1's integrator handoff (Terrain/Play/Pause/tooltip expectations).
- Buildings were only exercised in the render-model unit test from snapshot entries (the test file's `FakeBuildingRegistry` helper is declared but unused); the windowed probe commit had no buildings yet.
- Popover map and tooltip: popover copy includes communities/buildings layers; layer toggle UI in `ui/chrome/view_panel.gd` still exposes only parcels/roads (owned by UX2.1/H, not changed here).
