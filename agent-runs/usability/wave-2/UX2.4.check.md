# UX2.4 — Review check (round 1)

- **Reviewer:** Buffy (Freebuff), read-only review of the working tree
- **Date:** 2026-12-19
- **Task:** `docs/usability/prompts/UX2.4.prompt.txt` (lane H · minimap, closes F17)
- **Agent report:** `agent-runs/usability/wave-2/UX2.4.report.md`; `UX2.4.done` = `PASS`
- **Contract:** `docs/usability/PLAN.md` (§3 frozen, §2 rules), `skills/07-hud-pearl-glass.md` §7, `skills/11-tools-and-input.md`, `skills/10-agent-lanes-and-handoffs.md`, `skills/01-architecture-contracts.md`
- **Verdict:** **OK.** All four task items, the four required tests, and the windowed checks pass on the current tree (real `Main.tscn`). No blocking bug was found. There are two inaccurate sentences in the report and three minor product/contract notes; none blocks UX2.4.

No project file was edited and the git state was not changed. Only this file and `UX2.4.check.done` were written in the project. Reviewer probes and logs live in the system temp folder (`/tmp/ux24_windowed_probe.gd`, `/tmp/ux24_full_test.log`, `/tmp/ux24_remaining_test.log`, temp screenshots) and are not deliverables. The untracked `agent-runs/usability/wave-2/.ux23_full_test.log` belongs to another lane's running full suite, not to this review or UX2.4.

Sources read: the five docs above, `agent-runs/usability/wave-2/UX2.4.report.md`, `UX2.4.done`, `UX2.4.before.png`, `UX2.4.after.png`, `UX2.4.palette_deuteranopia.png`, `ui/minimap/mini_map_snapshot.gd`, `ui/minimap/mini_map_render_model.gd`, `ui/minimap/mini_map_view.gd`, `ui/minimap/mini_map_module.gd`, `tests/test_ux24_minimap.gd`, `tests/run_tests.gd`, `ui/settings/game_settings.gd` (`DEFAULT_PALETTE` :52, `palette_colors`), `ui/theme/tokens.gd` (:73 `MINIMAP_SIZE`, :158 `MAP_SIZE`), `ui/world_read.gd`, `systems/interaction/RTSCamera3D.gd` (`set_view` :288, getters :327-341), `systems/zoning/ParcelManager.gd` (`get_communities`), `systems/building_editor/BuildingRegistry.gd`, `scenes/Main.tscn`/`Main.gd`/`WorldRefs.gd`/`LaunchOptions.gd`, plus `git status`, `git diff` and other lanes' reports for attribution.

---

## 1. Deliverables and acceptance checks

| # | Task item | Status | Evidence |
|---|---|---|---|
| 1a | Draw the district bounds | **DONE** | `ui/minimap/mini_map_render_model.gd:36,69-74` (`district_bounds` = four inner corners, chrome not a layer); drawn last as `INK_700` 1.5 px `ui/minimap/mini_map_view.gd:379`. Windowed real Main: navy outline 1044 px before/after; visible in `UX2.4.before.png`. |
| 1b | Roads by width class | **DONE** | `mini_map_snapshot.gd:18-19` (`ROAD_WIDTH_CLASSES = 3`, thresholds 6 m / 12 m), `:200-205` (`road_width_class`), `:208-215` (`class_for_width`); chords carry `width_class` (`:76-83`). `mini_map_render_model.gd:29` (`ROAD_WIDTH_PX = [1.0, 1.75, 2.75]`), `:44-45,102-112` (`road_classes` parallel to `roads`), `:152-156,160-161`. Drawn at 1.0/1.75/2.75 px with `[PEARL_300, TEXT_400, TEXT_500]` `mini_map_view.gd:23,353-363`. Real Main: 797 road chords (class 2 border avenue) drawn; windowed road pixels 260 before. Note O2 on class thresholds. |
| 1c | Community outlines | **DONE** | Snapshot live read via `ServiceLocator &"parcels"` → `get_communities()` `mini_map_snapshot.gd:255-262`, entry `:279-306`; mapped polygons `mini_map_render_model.gd:92-101`; drawn `BLUE_600` 1.5 px `mini_map_view.gd:348-350`. Real Main seeded via `ParcelManager.add_community` → `community_1`, snapshot communities = 1, blue outline 228 px; report's planner-committed screenshot `UX2.4.after.png` shows the blue community rectangle with toast "Community built: 8 lots". |
| 1d | Lots filled with zone colour from `GameSettings.palette_colors(get_value(&"access/palette"))` | **DONE** | `mini_map_snapshot.gd:16` (`PALETTE_ZONE_KEYS = [residential, commercial, civic, park]`), `:159-172` (`active_palette()` reads `GameSettings.current.get_value(&"access/palette")`, fallback `DEFAULT_PALETTE`), `:182-198` (`palette_color_for`: key match, `green` → park, alpha 0.7 in `build` :77-84). `GameSettings.palette_colors` keys match PLAN §3.3 exactly. Windowed: standard lots 64/70/70/271 px (res/com/park/civic, under the pre-existing 8 % gold frustum fill); deuteranopia repaint 64/64 px residential, old colour 0 px. Palette covers only the four §3.3 zone keys; industrial/mixed/utility use `WorldRead.zone_color` (note O3). |
| 1e | Buildings as dots or footprints | **DONE** | Live read via `WorldRead.buildings()` → `get_all`/`get_instances`/`get_buildings`/`instances` `mini_map_snapshot.gd:265-277`, entry `:308-340` (`get_footprint_world` :331 + centre fallback); mapped `mini_map_render_model.gd:46,114-123`; drawn as `INK_800` 0.9 footprint when ≥3 points else circle r 1.6 `mini_map_view.gd:366-374`. Windowed real Main with a real `BuildingInstance` added to the real `BuildingRegistry`: `blueprint_valid=true`, `added=true`, seeded snapshot buildings=1, model buildings=1, footprints=1, layers include `buildings`. Unit test covers both footprint and dot rows (`tests/test_ux24_minimap.gd:72-113`). |
| 1f | Camera view footprint as an outline | **DONE** | Frustum from four viewport corners on Y=0 `mini_map_view.gd:489-521`; mapped and clipped to the inner rect `mini_map_render_model.gd:127-141`; drawn as 8 % gold fill + `GOLD_500` 1.5 px outline `mini_map_view.gd:376-378`. Windowed zoom to focus (0,0,0), pitch 70°, elevation 60 m → frustum 4 points, 1 polygon, gold outline 288 px; visible in `UX2.4.after.png` and `UX2.4.palette_deuteranopia.png`. |
| 1g | Keep the snapshot/render-model split | **DONE** | `MiniMapSnapshot` (450 lines) holds world metres only; `MiniMapRenderModel.build` (231 lines) maps to pixels; `MiniMapView._draw` only walks the model (`mini_map_view.gd:331-384`). Existing snapshot/render-model tests pass unchanged. |
| 1h | Redraw only when the world or camera changes, never per frame | **DONE** | `_process` → `advance` (12 Hz) → `refresh_world` → `_commit_state` signature gate `mini_map_view.gd:96-100,119-130,132-150,284-327`; `_request_redraw` is the only `queue_redraw` caller (`:324-326`). Unit test `:273-311` (4 steps still refresh, redraw count unchanged; palette change requests a redraw). Windowed idle 1 s: refreshes +12, redraws **+0**. |
| 1i | Respond to `setting_changed` for `access/palette` | **DONE** | Connected in `_ready` `mini_map_view.gd:76-77`, disconnected in `_exit_tree` :88-89; handler filters `&"access/palette"` and accepts StringName/String `:215-230`. Unit test `:141-204` uses the real `GameSettings.set_value(&"access/palette", &"deuteranopia")` (save + signal) and a raw signal with no GameSettings; windowed real `GameSettings` child: set true, view palette `deuteranopia`, redraws +1, repaint verified, standard restored. |
| 2a | Left click centres the camera there | **DONE** | `_gui_input` left press → `_move_camera` `mini_map_view.gd:402-435`; `world_point_at` → `Vector3(x, 0, y)` → `set_view`/`frame_position` `:432-466`. Unit test `:206-271`. Windowed real input (`root.push_input`, real `Main.tscn` + `RTSCamera3D`): click local (103.6, 41.44) expected world (105.00, −95.76); camera focus (0,0) → exactly (105.00, −95.76). Report's planner-run click matched `world_point_at` too. |
| 2b | Dragging on the map keeps moving the camera | **DONE** | Left press sets `_dragging`; motion while dragging moves the camera and consumes the event `mini_map_view.gd:402-426`; release inside resets on press-state false, release outside is caught globally in `_input` `:103-111` without consuming. Windowed drag expected (−87.50, 52.24) → focus exact; release outside ended the drag (later motion moved nothing). Unit test drag + release. |
| 2c | Find the camera duck-typed (`get_viewport().get_camera_3d()` with `frame_position` or `set_view`) | **DONE** | `_camera()` `mini_map_view.gd:470-486`: `WorldRefs.current.camera` → `world_viewport.get_camera_3d()` → `get_viewport().get_camera_3d()`. `_move_camera` prefers `set_view(point, yaw, pitch, elevation)` when the camera exposes `get_focus/get_yaw_degrees/get_pitch_degrees/get_elevation` (real `RTSCamera3D` — signature verified at `systems/interaction/RTSCamera3D.gd:288`, getters :327-341), else `frame_position(point)`, else `set_view(point, 0, 60, 350)` `:437-466`. Windowed real Main used the `set_view` branch with exact focus results. Unit test uses the `frame_position` branch only (see §5 O4). |
| 2d | The map consumes only events inside its own rect | **DONE** | `_has_local_point` `Rect2(Vector2.ZERO, size)` `mini_map_view.gd:398-399`; `_gui_input` returns before any handling/`accept_event` for outside events and for non-left buttons `:402-426`; global `_input` only observes release while dragging and does not consume `:103-111`. Unit test: outside press and right click move nothing. Windowed: right click and press 6 px left of the view (bar margin) moved nothing. |
| 3 | Size: fill the space the bottom panel already gives the module; no HUDRoot edit; size request in report if needed | **DONE** | `ui/minimap/mini_map_module.gd:29` module `SIZE_EXPAND_FILL`; holder/view expand-fill `:165-176`; `holder.resized` → `_sync_view_size()` `:176,182-189`; view `mini_map_view.gd:59-63` expands and clips. `ui/HUDRoot.gd` is modified by UX2.1 only (not UX2.4; §3). Windowed view size **140 × 148** at 1280×720, 1600×900, 1920×1080 and 2560×1440, equal to its holder, inside the bottom bar with no overlap. Report states no HUDRoot size request needed. Cosmetic note O1 (non-square 140 × 148). |
| 4 | Tooltip "Map: click to move the view" | **DONE** | `mini_map_view.gd:19` `TOOLTIP_TEXT`, set in `_ready` `:68`; also on the module `mini_map_module.gd:30`. Unit test `:221` exact string; windowed `view.tooltip_text` exact. |
| 5a | Test: fake world snapshot of roads, two communities and lots → render model contains each kind with active-palette zone colours | **DONE** | `tests/test_ux24_minimap.gd:72-139`: 2 lots (residential, commercial), 2 roads (classes 2 and 0), 2 communities, 2 buildings (footprint and dot), frustum; asserts counts, width classes, distinct widths, layers, bounds, alpha 0.7, residential/commercial equal `GameSettings.palette_colors(&"standard")`. |
| 5b | Test: palette change updates the colours | **DONE** | `tests/test_ux24_minimap.gd:141-204`: real `GameSettings.set_value` → `setting_changed` updates view palette and lot colour to deuteranopia (and != standard); cleans up settings file; raw signal protanopia path; restores standard. |
| 5c | Test: click at a map point calls the camera with the matching world point (fake camera) | **DONE** | `tests/test_ux24_minimap.gd:206-271`: click, drag, release, outside press, right click with `FakeCamera.frame_position`; drag and outside behaviour checked. Minor strength notes in O4/O5. |
| 5d | Test: no redraw requested on a frame where nothing changed | **DONE** | `tests/test_ux24_minimap.gd:273-311`: 4 × `advance` + 2 × `refresh_world`: refresh count +4, redraw count unchanged; then palette change requests a redraw. |
| 6 | Windowed check on the real game: new sandbox shows district outline and border road; after community commit shows streets, lots in zone colours, camera view rectangle; click and drag move the camera; palette switch changes colours; screenshots before/after under `agent-runs/usability/wave-2/` as `UX2.4.<what>.png` | **DONE** | Report has `UX2.4.before.png`, `UX2.4.after.png`, `UX2.4.palette_deuteranopia.png`; all three viewed: before = grid, navy district outline, dark border road along the bottom; after = planner toast "Community built: 8 lots", community outline, coloured lots, gold camera rectangle; palette = popover open, lots repainted, community outline, gold rectangle. Independent windowed probe on real `scenes/Main.tscn` (not the standalone view): **83 checks, 0 failures** (§2). |
| 7 | Report contents (files, real results/exit codes, interface handoffs, F17, visual evidence, contract requests, remaining work) + `UX2.4.done` = `PASS` | **DONE (with two false test sentences)** | Report covers every section; handoff names/signatures match code (`gather` :40-44, `build` :56-62, `active_palette` :159, `palette_color_for` :182, `road_width_class` :200, `class_for_width` :208, `MiniMapRenderModel` layers/fields/`road_width_px`, `MiniMapView.get_redraw_count`/`get_palette` :160/:164, module `_sync_view_size` :182). Two inaccurate sentences in "Tests added" (§8). `UX2.4.done` is `PASS`. |

---

## 2. Independent windowed check (real `Main.tscn`)

Temporary probe `/tmp/ux24_windowed_probe.gd` (outside the project, dynamic `load()` only), run windowed with isolated app data:

`APPDATA="$(cygpath -w /tmp/ux24_appdata)" LOCALAPPDATA="$(cygpath -w /tmp/ux24_localappdata)" timeout 150 "$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s /tmp/ux24_windowed_probe.gd`

Result: **`PROBE_EXIT=0`**, **`UX24 WINDOWED PASSES=83 FAILURES=0`**, 0 `SCRIPT ERROR`/`ERROR` lines in the probe log. The probe loaded `res://scenes/Main.tscn` with `LaunchOptions.request(1)` (sandbox), used the real HUD, `WorldRefs`, `RTSCamera3D`, HUD `GameSettings`, real `ParcelManager`, real `BuildingRegistry`/`BuildingInstance`, and pushed real `InputEvent`s with `root.push_input(event, true)`.

| Check | Real observed result |
|---|---|
| Window | size (1600, 900), logical (1600, 900), `content_scale_size` (1600, 900) |
| Default layout (1600×900) | view `[P:(8,748) S:(140,148)]`, holder same; bar `[P:(0,744) S:(286,156)]`; status `[P:(1354,744) S:(246,156)]`; view panel `[P:(0,0) S:(538,38)]`; money `[P:(1208,0) S:(392,42)]`; tool strip `[P:(582,0) S:(437,38)]`; aspect 140/148 = 0.946 |
| Empty sandbox | snapshot parcels=0 roads=797 communities=0 buildings=0 contours=0; model layers `[grid, roads, frustum]`; road classes 0/0/797 (border avenue class 2); bounds 4 points; frustum 1 polygon; pixels: district outline 1044, border road 260, gold 0; screenshot matched "before" |
| Idle 1 s | refreshes +12, redraws **+0** |
| Live services + seeded world | `ServiceLocator` parcels/buildings and HUD `GameSettings` all real; `ParcelManager.add_community` → `community_1`; 4 lots added (res/com/park/civic); real `BuildingInstance` added to `BuildingRegistry` (`blueprint_valid=true`, footprint 4, `added=true`); snapshot parcels=4 roads=797 communities=1 buildings=1; model layers `[grid, parcels, communities, roads, buildings, frustum]`, footprints=1 |
| Zoomed camera | `set_view((0,0,0), 0, 70, 60)` → frustum 4 points, 1 polygon, `has_camera=true`; pixels: lots res=64, com=70, park=70, civic=271 (expected colours with the pre-existing 8 % gold frustum fill), blue community outline 228, gold frustum outline 288, ink outline 1044 |
| Click (real input) | map-local (103.6, 41.44) → expected world (105.00, −95.76); camera focus before (0,0), after exactly (105.00, −95.76) |
| Drag / release (real input) | drag expected (−87.50, 52.24) → focus exactly (−87.50, 52.24); release outside the map ended the drag; later motion moved nothing |
| Non-left / outside | right click on the map and left press 6 px left of the map rect moved nothing |
| Palette via real `GameSettings.set_value` | `access/palette = deuteranopia` returned true; view palette `deuteranopia`; redraws +1; lot pixels: deuteranopia residential 64, old standard residential 0; protanopia/tritanopia/standard round-trip and standard-restored pixels passed |
| Layout 1280×720 | view (8,568,140,148); bar (0,564,286,156); status (1034,564,246,156); strip (546,0,298,38) — no overlaps |
| Layout 1920×1080 | view (8,928,140,148); bar (0,924,286,156); status (1674,924,246,156); strip (742,0,437,38) — no overlaps |
| Layout 2560×1440 | view (8,1288,140,148); bar (0,1284,286,156); status (2314,1284,246,156); strip (1062,0,437,38) — no overlaps |

Temp screenshots from this probe (not deliverables) were viewed: before, after (seeded community/lots/building, blue community outline, gold camera rectangle), deuteranopia, standard-restored, layout 1280×720. All matched the model state. The probe was corrected once because its first colour expectations omitted the pre-existing 8 % gold frustum fill over lots (probe-only artefact; top colour before was (235,236,234) = gold tint over `PEARL_100`; grid lines are (215,222,231)); no product defect.

---

## 3. Lane discipline

In-grant UX2.4 changes (working tree diff):

- Modified: `ui/minimap/mini_map_snapshot.gd`, `ui/minimap/mini_map_render_model.gd`, `ui/minimap/mini_map_view.gd`, `ui/minimap/mini_map_module.gd` (4 files, +567/−62).
- New: `tests/test_ux24_minimap.gd` + `tests/test_ux24_minimap.gd.uid`.
- Deliverables: `agent-runs/usability/wave-2/UX2.4.report.md`, `UX2.4.done`, `UX2.4.before.png`, `UX2.4.after.png`, `UX2.4.palette_deuteranopia.png` (all exist; the three screenshots were viewed).
- `ui/HUDRoot.gd`, `ui/HUDRoot.tscn`, `ui/chrome/view_panel.gd`, `ui/flyout/flyout_content.gd` were **not** edited by UX2.4 (they carry UX2.1/UX2.2 diffs).

Files changed outside the UX2.4 grant, attributed from the other lanes' reports and their write grants:

- **UX2.1 (`ui/HUDRoot.gd`, `ui/chrome/**` minus utility_bar/flyout_drawer as listed, `ui/vitals/**`, `tests/test_hv11_regions.gd`, `tests/test_ux21_chrome.gd`):** `ui/HUDRoot.gd`; `ui/chrome/icon_button.gd`, `tool_strip.gd`, `view_panel.gd`, `money_panel.gd`, `mode_button.gd`, `mode_switcher_module.gd`, `flyout_drawer.gd`; new `ui/chrome/shortcut_text.gd` (+ `.uid`); `ui/vitals/vitals_module.gd`; `tests/test_hv11_regions.gd`; new `tests/test_ux21_chrome.gd` (+ `.uid`).
- **UX2.2 (`ui/flyout/**`, `ui/config/config_schemas.gd`, `tests/test_hv21_catalog.gd`, `tests/test_ux22_catalog_settings.gd`):** `ui/flyout/flyout_content.gd`, `ui/flyout/catalog_column.gd`, `ui/config/config_schemas.gd`, `tests/test_hv21_catalog.gd`; new `tests/test_ux22_catalog_settings.gd` (+ `.uid`).
- **UX2.3 (`ui/community/**`, planner tests):** `ui/community/community_planner_hud.gd`, `planner_review_card.gd`, `planner_selection_card.gd`, `planner_step_panel.gd`, `planner_tips.gd`; `tests/test_hv31_planner_columns.gd`, `test_cp15_hud.gd`, `test_cp35_hud_panels.gd`, `test_cp44_hud_review.gd`, `test_cp54_hud_polish.gd`; new `tests/test_ux23_planner_review.gd` (+ `.uid`).
- **UX2.5 (`ui/inspector/**`, `ui/overlays/**`, `ui/building_creator/**`, `ui/building_pool/**`, `ui/chrome/utility_bar.gd`, `tests/test_inspector.gd`, `tests/test_utilities.gd`, `tests/test_bc14_hud.gd`, `tests/test_bc63_hud_workflows.gd`, `tests/test_finish_swatch.gd`, `tests/test_ux25_unfinished.gd`):** `ui/inspector/inspector_card.gd`; `ui/overlays/overlay_catalog.gd`, `overlay_legend_chip.gd`, `overlay_picker.gd`; new `ui/overlays/overlay_ramp_bar.gd` (+ `.uid`); `ui/chrome/utility_bar.gd`; `ui/building_creator/creator_catalog.gd`, `creator_tool_tile.gd`; `ui/building_pool/building_pool_panel.gd`; `tests/test_inspector.gd`, `test_utilities.gd`, `test_bc14_hud.gd`, `test_bc63_hud_workflows.gd`, `test_finish_swatch.gd`; new `tests/test_ux25_unfinished.gd` (+ `.uid`).
- **Integrator edits to stale expectations** (user message; caused by UX2.1/UX2.2/UX2.3 copy/label changes): `tests/test_hud_binding.gd`, `tests/test_hud_chrome.gd`, `tests/test_review_fixes.gd`. No minimap assertion was changed in those files (`git diff` has no ± `minimap`/`MiniMap`/`MAP_SIZE` line there); only context mentions the minimap. All three pass on the current tree (§4). `tests/` diff outside `test_ux24_minimap.gd` has no minimap assertion edits.
- Untracked `agent-runs/usability/wave-2/.ux23_full_test.log` is another lane's live full-suite log (process started 17:24:20), not UX2.4.

No file outside all wave-2 grants and no test change touching minimap assertions exists in the current tree. UX2.4 respected its grant.

---

## 4. Commands run (from `cd /d/projects/Blockscape`)

| Command | Summary lines | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux24_minimap` | `test_ux24_minimap.gd 48 assertions, 0 failures` / `tests: 48 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `tests: 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh` (full) | **Not completed.** 63 files through `test_cp54_hud_polish.gd`: 20,054 assertions, 0 failures, 0 `FAIL` lines (includes `test_architecture.gd 903 assertions, 0 failures`, `test_cp53_perf.gd 131/0`, `test_cp54_hud_polish.gd 394/0`). Then entered `test_cp55_invariants.gd`: printed `cp55 fuzz: 0/300 boundaries, 10558 ms` and `cp55 fuzz: 25/300 boundaries, 592519 ms`. Stopped by the reviewer at ~17:48 after ~24 min (5 other concurrent `bash scripts/test.sh` processes from parallel lanes were running the same baseline fuzz since 16:41–17:24; projected >100 min). Last progress line: `25/300 boundaries, 592519 ms`. **No final summary and no exit code — not a full-suite pass.** | stopped (no exit) |
| Remaining 55 files after `test_cp55_invariants.gd` (incl. `test_cp55_repro.gd`), one headless process with the `tests/run_tests.gd` logic, isolated `APPDATA`/`LOCALAPPDATA` | `tests: 41175 assertions, 1 failures (55 files after cp55_invariants)`. Only failure: `test_ux21_chrome.gd: test_regions_and_clock_hold_at_three_resolutions :: strip centred at (1280.0, 720.0): got 669.0000, want 640.0000 ± 1.0000` (UX2.1, order-dependent; the UX2.2 check saw the same one). Every other file 0 failures, including `test_hud_binding.gd 669/0`, `test_hud_chrome.gd 576/0`, `test_review_fixes.gd 147/0` (integrator's stale-expectation fixes verified), `test_inspector.gd 283/0`, `test_hv11_regions.gd 146/0`, `test_hv21_catalog.gd 378/0`, `test_hv31_planner_columns.gd 2317/0`, `test_hv41_release.gd 1291/0`, `test_hud.gd 539/0`, `test_ux22_catalog_settings.gd 5353/0`, `test_ux23_planner_review.gd 193/0`, `test_ux24_minimap.gd 48/0`, `test_ux25_unfinished.gd 79/0`, `test_perf.gd 223/0`, `test_ux01_seams.gd 356/0`, `test_utilities.gd 325/0`, `test_save.gd 170/0`. | 1 (one unrelated failure) |
| `bash scripts/test.sh ux21_chrome` (alone, isolated app data) | `test_ux21_chrome.gd 655 assertions, 0 failures` / `tests: 655 assertions, 0 failures` / `test.sh: OK` | 0 |
| Windowed probe on real `Main.tscn` (§2) | `UX24 WINDOWED PASSES=83 FAILURES=0` | 0 |

Totals reported by tests: 63 files (20,054 assertions) + 55 files (41,175 assertions) = 118 of 119 files with result lines, 61,229 assertions, 1 failure outside UX2.4; `test_cp55_invariants.gd` (the 119th) did not finish its seeded fuzz (known ~80–100 min baseline). The full run and the remaining-files run were done on the current tree; UX2.4's own report had stopped at 25/300 (498 s) and did not reach `test_ux24_minimap.gd` or the other post-cp55 files.

---

## 5. Real bugs and review checks

No blocking bug found in UX2.4's files. Checked the listed bug classes:

- **Work lost / prompt cannot be cancelled / prompt fires when clean / clock left paused / Esc or right-click cascade / Undo when cannot undo / notices expire or pile up:** not applicable — UX2.4 adds no command, modal, prompt, notice, undo path or clock logic.
- **Input consumed over empty HUD space, or world stealing input from a modal:** none. The view is `MOUSE_FILTER_STOP` only inside its own rect and ignores outside points (`mini_map_view.gd:398-426`); it does not consume non-left clicks or outside events; the global release trap does not consume (`:103-111`). Windowed outside click and right click did not move the camera.
- **Settings that do not round-trip or do not emit `setting_changed`:** UX2.4 defines no setting; it only reads `access/palette` through `GameSettings.get_value` and follows `setting_changed`; the real `GameSettings.set_value` round-trip was exercised in the windowed probe and in `test_ux22_catalog_settings` (5353/0).
- **Player-visible strings:** only the tooltip (§7); no codes, ids, "not ready", "registry", "coming in", "Terraform", "Landscape" or cents.
- **Colour used as the only signal:** the minimap's lot colours are the required content and follow the accessible palette; no new interactive state is signalled by colour alone; existing hover/selection outlines are unchanged.
- **HUD single-child level / repeated label:** the minimap draws no labels; the existing `MiniMapModule → MiniMapHolder → MiniMapView` wrapper is pre-existing and UX2.4 added no level or label.
- **Overlapping HUD regions at 1280×720, 1920×1080, 2560×1440:** none; the view is 140 × 148 inside the bottom bar and clear of the view panel, money panel, tool strip and status panel at all four tested sizes (1600×900, 1280×720, 1920×1080, 2560×1440; coordinates in §2). The palette change also does not change layout.
- **`ui/` importing `systems/`, float money, unseeded RNG:** `ui/minimap` has no `res://systems` reference (0 matches) and no money or RNG; `architecture` 903/0 passes.
- **Frozen-signature changes:** none (§6).
- **Tests that assert nothing / only re-assert implementation:** 48 real assertions, none vacuous; see O4/O5 for two test-strength notes.

Minor non-blocking observations (next steps for a later pass, not blockers):

- **O1 — Map aspect 140 × 148 (≈6 % vertical stretch).** ✓/note: `mini_map_view` fills its holder, which the bottom bar gives 148 px high, while the map is 140 px wide. `MiniMapRenderModel.map_point`/`unmap_point` scale x and y independently (`mini_map_render_model.gd:217-231`), so the square district maps to a 128 × 136 inner rect (vertical scale ~6.25 % larger). `skills/07` line 54 describes the HUD v2 minimap as 140 × 140. Clicks and colours stay consistent (same inverse), and the task explicitly asked to fill the given space. Next step (optional): letterbox a square map inside the holder, or accept the slight stretch.
- **O2 — Road width-class thresholds vs built-in profiles.** `ROAD_CLASS_THRESHOLDS = [6.0, 12.0]` (`mini_map_snapshot.gd:19,208-215`) puts the built-in Street (15.6 m), Avenue (16.2 m) and Boulevard (16 m) all in class 2; compact street (11.4 m) and rural lane (8.4 m) in class 1; alley/walkway/bike in class 0. Three widths do render (`[1.0, 1.75, 2.75]` px, windowed 797 class-2 chords), so "roads by width class" is met, but the comment/report label "1 lane/street, 2 avenue/boulevard" overstates the separation (no class-2/1 split between built-in Street and Avenue). Next step if Street-vs-Avenue thickness is wanted: tune the thresholds (and update the comment/report).
- **O3 — Palette keys cover four zones only.** `PALETTE_ZONE_KEYS = [residential, commercial, civic, park]` (`mini_map_snapshot.gd:16,182-198`); industrial, mixed and utility lots fall back to `WorldRead.zone_color` and keep standard colours under colour-blind palettes. This matches the frozen PLAN §3.3 `palette_colors` key set (no colour exists for those zones), and the report states it. Next step if required: extend the palette contract first.
- **O4 — Unit test hits only the `frame_position` branch of `_move_camera`, not `set_view`.** `FakeCamera` (`tests/test_ux24_minimap.gd:35-40`) declares only `frame_position`; it has no `set_view`/getters, so the real `RTSCamera3D` branch (`mini_map_view.gd:437-455`) is not unit-tested. The windowed probe exercised the real branch with exact results. Next step: add a `set_view` + getter fake (or a small test) and fix the report sentence (§8).
- **O5 — Click test pixel derived from the same model.** `test_click_moves_the_camera_and_outside_events_are_ignored` computes the click pixel with `MiniMapRenderModel.map_point` (`tests/test_ux24_minimap.gd:220-222`) rather than a literal; it verifies the inverse/camera call, not the world→pixel mapping itself. My windowed probe checked an independent literal pixel → world point exactly. Next step (optional): add one literal-pixel assertion.
- **O6 — Full suite not completed in this session.** Known baseline `test_cp55_invariants.gd` fuzz (~80–100 min) was stopped at 25/300 boundaries because five parallel lanes were running the same fuzz; the remaining 55 files passed except the order-dependent UX2.1 `test_ux21_chrome` strip-centring failure, which passes alone (655/0). Integrator should run `bash scripts/test.sh` to completion at wave close (not a UX2.4 defect).

---

## 6. PLAN.md §3 seam match

| Seam | PLAN §3 | UX2.4 use | Match |
|---|---|---|---|
| `EventBus.setting_changed(key: StringName, value: Variant)` | §3.1 line 62 | connected in `mini_map_view.gd:76-77`; handler signature exact `_on_setting_changed(key: StringName, value: Variant)` `:215`; filters `&"access/palette"` | exact; no change to the signal |
| `access/palette` | StringName, default `&"standard"`, values `standard`, `deuteranopia`, `protanopia`, `tritanopia` (line 118) | read via `GameSettings.get_value(&"access/palette")` / `active_palette()` `mini_map_snapshot.gd:159-172`; fallback `GameSettings.DEFAULT_PALETTE` (`game_settings.gd:52` = `&"standard"`); handler accepts StringName/String `mini_map_view.gd:215-230` | exact; no new key, no value-set change |
| `GameSettings.get_value` / `set_value` | line 122 | read-only via `get_value`; test uses `set_value` (`test_ux24_minimap.gd:165`) | exact |
| `GameSettings.palette_colors(palette: StringName) -> Dictionary`, keys `residential, commercial, civic, park, ramp_low, ramp_mid, ramp_high` | lines 125-128 | `PALETTE_ZONE_KEYS = [&"residential", &"commercial", &"civic", &"park"]` `mini_map_snapshot.gd:16`; `palette_color_for` `:182-198`; no ramp keys consumed | exact (zone keys only; `green` falls back to `park`; other zones fall back to `WorldRead.zone_color`, report §7) |
| Action ids on `EventBus.action_requested` | §3.4 | none added, consumed or changed by the minimap | untouched |
| Shared APIs outside §3 | prompt: stay frozen; record exceptions | `MiniMapSnapshot.gather` added optional third arg `palette_id: StringName = &""` (`:40-44`); `MiniMapSnapshot.build` added optional fifth arg `extra: Dictionary = {}` (`:56-62`); `MiniMapRenderModel.build` signature unchanged (`:56-62`); `MiniMapView`/`MiniMapModule` public methods unchanged; existing callers and tests pass unchanged | no breaking mismatch; additive optional args, documented in report interface handoffs |

---

## 7. Player-facing strings added or changed

| String | Where | Check |
|---|---|---|
| `Map: click to move the view` | `ui/minimap/mini_map_view.gd:19` (set `:68`); also module tooltip `mini_map_module.gd:30` | Only player-facing string added or changed by UX2.4. Plain words, says what a click does; no code, id, class name, "not ready", "Terraform", "Landscape" or cents. Unit test `:221`, windowed exact. No other text is drawn by the minimap (community `name` is carried in snapshot data but never rendered as a label). |

---

## 8. Verdict and report claims vs reality

**Verdict: OK.** Every task deliverable and acceptance check is DONE on the current tree (§1); all four required tests exist and pass (48 assertions); check (549 scripts, 0 parse failures), architecture (903/0) and ux24_minimap (48/0) pass; the real `Main.tscn` windowed run passes 83 checks with 0 failures at 1600×900, with layout verified at 1280×720, 1920×1080 and 2560×1440; the report's before/after/palette screenshots match; no blocking bug or seam mismatch was found. The stale `hud_binding`, `hud_chrome`, `review_fixes` expectations from the report were fixed by the integrator and now pass (669/0, 576/0, 147/0).

Report claims verified true:

- Files created/edited lists: UX2.4's four `ui/minimap/*.gd` files, `tests/test_ux24_minimap.gd` (+ `.uid`), report, `UX2.4.done`, three screenshots; all inside the grant. `ui/HUDRoot.gd`, `ui/HUDRoot.tscn`, `ui/flyout/flyout_content.gd` untouched by UX2.4.
- `ux24_minimap` 48 assertions / 0 failures; `check.sh` 549 scripts / 0 parse failures; `architecture` 903 / 0; existing minimap tests needed no edits (hud_binding 669/0, hud_chrome 576/0, review_fixes 147/0, inspector 283/0, perf 223/0, cp53_perf 131/0 on the current tree).
- Windowed map size (140.0, 148.0), fills the module, no HUDRoot size request; before/after/palette screenshots exist and show what the report says (district outline + border road; planner toast "Community built: 8 lots", community outline, coloured lots, gold camera rectangle; popover palette repaint); `UX2.4.done` = PASS; F17 minimap item closed; no contract requests; handoff names/signatures match the code.
- The report's body about stale test failures (hud_binding/hud_chrome/review_fixes) and full-suite stop inside cp55 is consistent with the implementer's run notes; the current tree has the tests updated by the integrator and passing.
- Report's windowed probe result `UX24 PASSES=21 FAILURES=0` cannot be re-run (temporary probe deleted), but its screenshots and claims are consistent with my independent windowed run (83/0).

False / inaccurate claims in `UX2.4.report.md`:

1. **Fake camera has `set_view`.** The "Tests added" bullet for `test_click_moves_the_camera_and_outside_events_are_ignored` says "fake Camera3D with `frame_position` and `set_view`". `FakeCamera` (`tests/test_ux24_minimap.gd:35-40`) declares only `frame_position`; no test covers the real `set_view` branch (windowed probe covered it; see O4).
2. **Fake building registry.** The "Windowed check" bullet for buildings says "building dots/footprints are covered by the unit test with a fake building registry". `FakeBuildingRegistry` is declared at `tests/test_ux24_minimap.gd:42-47` but never instantiated; the unit test passes building rows straight into `MiniMapSnapshot.build(..., extra)` (`:72-113`), so the live `_live_buildings()` registry read is not unit-tested (windowed probe exercised the real registry and real `BuildingInstance`; see §1e).

Both are documentation/coverage gaps; neither hides a product failure. Next step: correct those two report sentences; optionally add a `set_view` fake and a live building-registry test.
