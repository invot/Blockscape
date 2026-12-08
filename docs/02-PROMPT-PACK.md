# Blockscape — Prompt Pack

23 prompts, 7 waves. Copy the **preamble** (§2) plus one prompt body per agent. Nothing else.

---

## 1. How to use this

1. **Wave 0 is serial.** Run P0.1 → P0.2 → P0.3 → P0.4, one at a time, in order. It is the wave that
   makes every later wave parallel; compressing it costs more than it saves.
2. **Wave 1 is the only wave that uses five agents.** Paste all five prompts in one message and say
   "run these as five parallel agents, one lane each". They touch disjoint directories by design.
3. **Every later wave: three agents.** Fewer is fine; more is merge debt.
4. **After every wave,** run the gate yourself:
   ```bash
   scripts/check.sh && scripts/test.sh
   ```
   Then look at the windowed build for 60 seconds. Then commit and tag `wave-<n>-end`.
5. **A failing prompt is re-run alone.** Paste its report plus the failure output. The lane system
   means one lane can be repaired without touching the other four.

If a prompt asks for something that contradicts a skill, **the skill wins** and the agent should say
so in its report. If a skill contradicts `docs/01-ARCHITECTURE.md`, the architecture doc wins and the
skill gets a fix.

---

## 2. The preamble (prepend to every prompt)

```text
Project: Blockscape — a 400 m x 400 m district builder in Godot 4.8-beta3, strongly-typed GDScript.
Working directory: D:\projects\Blockscape

Read these before editing, in this order:
  1. skills/10-agent-lanes-and-handoffs.md      (lane discipline, wave protocol, report template)
  2. skills/01-architecture-contracts.md        (frozen API — do not change it)
  3. the skills named by this prompt
  4. docs/04-DECISIONS-AND-RISKS.md §4          (what the design doc gets wrong; do not re-litigate)

Engine: `bash scripts/godot.sh` resolves the binary. Never hardcode an engine path.
Gates, both must exit 0 before you report:
  scripts/check.sh
  scripts/test.sh

Rules:
- Write ONLY inside the paths your prompt lists. Everything else is read-only, including
  project.godot, core/, and every other lane's directory.
- Need a frozen signature changed? Do not edit it. Append an entry to docs/CONTRACT-REQUESTS.md
  (format in skills/01 §11) and use a local workaround.
- No C#. No GDExtension. No CSG for runtime geometry. No float money. No JSON save games.
- Every public function typed. Every file has class_name unless it is an autoload.
- If something you need does not exist yet, use the documented stub and write a test for the
  degraded path. Do not create another lane's file.
- Finish by filling in the report template (skills/10 §4) with the REAL command output. If you did
  not run a check, write "NOT RUN" and why. An honest gap is acceptable; a false "done" is not.
```

---

## 3. Wave map

| Wave | Version | Prompts | Agents | Gate |
|---|---|---|---|---|
| 0 | spine | P0.1 · P0.2 · P0.3 · P0.4 | 1 serial | greybox + full HUD chrome on screen, suite green, undo/redo correctly disabled on an empty stack |
| 1 | 0.1 | P1.1 … P1.5 | **5** | terrain, roads, parcels, a placed building coexist; all lane tests green |
| 2 | 0.1 | P2.1 · P2.2 · P2.3 | 3 | **V0.1 exit test** (docs/00 §2) passes end to end |
| 3 | 0.2 | P3.1 · P3.2 · P3.3 | 3 | a parcel can be unpowered and the overlay says so |
| 4 | 0.3 | P4.1, then P4.2 · P4.3 | 1, then 2 | 1 200 agents at 60 fps; a citizen card explains its opinion |
| 5 | 0.4 | P5.1 · P5.2 · P5.3 | 3 | 3 scenarios playable to an objective |
| 6 | harden | P6.1 · P6.2 | 2 | save/load across a version bump; export runs |

---

# 4. Wave 0 — Spine (serial)

## P0.1 — Project, services, command pattern, facade stubs, harness

**Lane** C · **Agents** 1 · **Depends on** nothing · **Unblocks** everything

**Writes** `project.godot`, `core/**`, `data/ToolOption.gd`, `systems/terrain/TerrainService.gd`
(stub only), `systems/roads/RoadService.gd` (stub only), `tests/run_tests.gd`, `tests/TestCase.gd`,
`tests/test_command_stack.gd`, `tests/test_economy.gd`, `tests/test_contract.gd`

*Integration fixes made while running P0.1 (not lane files; preserve on a re-run): `scripts/check.sh`
parses the whole project through the autoload-aware runner, `skills/08` starts the harness in
`_initialize()`, and `docs/01 §3` / `skills/06 §3` state that speed scales game time per fixed step.*

```text
Build the spine of Blockscape exactly as specified in skills/01-architecture-contracts.md.
This prompt defines the API five other agents will code against in Wave 1; a signature you change
later costs five lanes a day.

Deliver:
1. project.godot — config_version 5, name "Blockscape", features "4.8", rendering_method
   forward_plus, window 1600x900 resizable, stretch mode canvas_items, physics 60 Hz,
   and the 13 autoloads in EXACTLY the order in contract §2. Add the input actions from
   skills/11-tools-and-input.md §8 (actions only, no behaviour). Do not set a main scene yet.
2. core/EditorCommand.gd and core/CommandStack.gd — the command pattern exactly as in contract §4.
   max_depth 100, reentrancy guard, signals emitted by the stack after success, refused commands
   leave no trace, drag strokes merge via can_merge_with/merge_with.
3. core/EconomyManager.gd — treasury in INT CENTS (start 25_000_000 = $250,000), hourly cashflow
   delta, is_infinite_funds, can_afford/deduct/credit, emits funds_changed/transaction_posted/
   insufficient_funds. Infinite funds still post the transaction but do not move the balance.
4. core/GameClock.gd — fixed 20 Hz sim accumulator in _process (no Timer nodes), speed 0/1/2/3
   multipliers that scale game time per step (18 s × speed; the step rate stays 20 Hz, docs/01 §3),
   1x = one in-game hour per 10 real seconds, day/month/year (30-day months, 12 months, start
   1 Jan Year 1), emits sim_tick(tick) and hour_changed(...) once per game hour.
5. core/GridManager.gd, core/GameState.gd, core/EventBus.gd (signals only, zero state,
   including action_requested), core/SelectionService.gd, core/ToolService.gd,
   core/OverlayService.gd (COMPLETE, not a stub: provider registry, exclusive groups, heatmap
   access, per contract §5c — five later prompts depend on it), core/ServiceLocator.gd,
   core/SaveService.gd (save_to/load_from return ERR_UNAVAILABLE, but register_provider /
   unregister_provider work from day one, contract §5b), core/ids.gd,
   core/Geom2D.gd, core/ToolBase.gd, data/ToolOption.gd.
   - Geom2D must provide signed_area, to_ccw, is_simple, triangulate, ensure_upward, point_in_polygon,
     rect_inset, resample_polyline, interior_angle_deg. Pure static functions, no tree access.
   - ids.gd: base36 counter per prefix, "parcel_1f" style, stable across a session.
   - ServiceLocator: register/get_service/has_service/unregister; get_service returns null when
     absent (callers must degrade, see contract §1).
   - SelectionService validates has_method("get_inspect_rows") before storing a target.
   - ToolService holds one active ToolBase, deactivates the previous, forwards get_option_specs()
     and set_option(), emits tool_activated/tool_deactivated/tool_options_changed.
6. systems/terrain/TerrainService.gd — STUB with the real signatures (contract §5): height 0.0,
   analytic ray/plane intersection, sample_height_grid returns zeros of the right length,
   is_ready() false, get_revision() 0.
7. systems/roads/RoadService.gd — STUB: empty arrays, {} from nearest_segment, is_ready() false.
8. tests/run_tests.gd + tests/TestCase.gd per skills/08 §2-3 (discovery, filter via
   OS.get_cmdline_user_args(), exit 0/1, free what you create).
9. Tests: command stack (commit/undo/redo/depth limit/refusal/merge), economy (cents formatting
   contract, afford/deduct/refund/insufficient), contract (all 13 autoloads present, every
   EventBus signal exists with the documented arity, stubs answer their documented defaults).

Constraints:
- No scene, no UI, no terrain or road implementation. This prompt is API + tests only.
- Every public function typed, every file class_name (except autoloads).
- Money never leaves EconomyManager as a float.

Acceptance:
  bash scripts/check.sh          -> exit 0
  bash scripts/test.sh           -> exit 0, "0 failures", > 25 assertions
Report every signature you had to add that is not in the contract, as a CONTRACT-REQUESTS entry.
```

## P0.2 — World scene, RTS camera, scene test

**Lane** C/I · **Depends on** P0.1 · **Writes** `scenes/Main.tscn`, `scenes/Main.gd`,
`scenes/WorldRefs.gd`, `systems/interaction/RTSCamera3D.gd`, `tests/test_architecture.gd`,
`tests/test_scene.gd` (`project.godot`: `run/main_scene` only)

*Integration fixes while running P0.2 (not lane files; preserve on a re-run): `scripts/class_cache.sh`
is shared by `scripts/check.sh` and `scripts/test.sh` and refreshes the script-class cache when a `.gd`
is newer, so a new `class_name` does not fail the gate with a phantom "Identifier not declared";
`tests/run_tests.gd` waits one frame before the suite because nodes added during `_initialize()` are
not inside the tree; `tests/test_contract.gd` now expects `Main.tscn` as the main scene; docs/01 §6
says lane roots self-register. CR-006 records `WorldRefs` and the camera control surface; CR-007
records that the XZ clamp applies to the pan target, not the derived eye.*

```text
Build the world shell so every later lane has somewhere to put geometry.

1. scenes/Main.tscn exactly per contract §10: Root(Control) > ViewportHost(SubViewportContainer,
   stretch, mouse_filter STOP) > WorldViewport(SubViewport, own_world_3d, update ALWAYS) > World,
   plus a HUD CanvasLayer sibling. Set project.godot main_scene to this scene.
2. Inside World: Sun (DirectionalLight3D, shadows on, 2 cascades), WorldEnvironment with SSAO on,
   SSIL on, glow subtle, SDFGI OFF (see ADR-011), a 400x400 greybox ground MeshInstance3D at y=0
   with a neutral material, and the LayerRoots node with RoadRoot/ParcelRoot/BuildingRoot/PropRoot/
   AgentRoot children. Add a 400 m wireframe boundary so the district edges are visible.
3. systems/interaction/RTSCamera3D.gd — the camera from skills/11 §2: damped WASD/edge pan, Q/E yaw,
   middle-drag orbit with pitch clamp 25..80 deg, wheel zoom clamped 10..350 m, right-drag pan,
   F to frame a target. Clamp XZ to the district + 40 m and never go below terrain + 3 m (use
   TerrainService.get_height_at, which is flat 0 for now).
4. Main.gd — startup order from docs/01 §6: register services in ServiceLocator, then instantiate
   ui/HUDRoot.tscn ONLY IF res://ui/HUDRoot.tscn exists (ResourceLoader.exists guard) so P0.4 can
   add the HUD without touching this file. Store WorldViewport access in a small WorldRefs node or
   a static accessor the interaction lane can use; do not let anyone call get_node with a long path.
4b. WorldInstaller — Main.gd iterates a FIXED list of optional lane roots and instantiates each
   one if the file exists: res://systems/terrain/TerrainRoot.tscn, systems/roads/RoadRoot.tscn,
   systems/zoning/ParcelRoot.tscn, systems/building_editor/BuildingRoot.tscn,
   systems/interaction/InteractionRoot.tscn, systems/sim/AgentRoot.tscn. Wave 1's five lanes then
   attach themselves without anyone editing Main.tscn — otherwise that file is the one place all
   five agents collide, which is the most likely way this wave breaks.

5. tests/test_architecture.gd — the layer rules from skills/08 §5 (ui -> systems forbidden,
   systems -> ui forbidden, data -> systems/ui forbidden, autoload files exist, autoload list
   matches the contract). Walk the real tree with DirAccess.
6. tests/test_scene.gd — the scene loads, has exactly one Camera3D, the viewport is a SubViewport,
   WorldRefs resolves, the camera clamps at the district edge (call its clamp function directly).

Constraints: no HUD widgets (that is P0.4), no terrain mesh (P1.1), no input tools (P2.1).
Acceptance:
  bash scripts/check.sh && bash scripts/test.sh
  Windowed: the window opens on a grey 400 m plane, WASD/zoom/orbit work, the boundary is visible.
```

## P0.3 — Theme, tokens, glass shader, widgets, icons

**Lane** H · **Depends on** P0.2 · **Writes** `ui/theme/**`, `ui/widgets/**`, `ui/icons.gd`,
`ui/format.gd`, `assets/icons/tabler/**`, `assets/fonts/**`, `tests/test_hud.gd`

`ui/format.gd` is the single money formatter required by skill 07 §6; the shader fixture
`ui/theme/glass_preview.tscn` is a dev scene, not the P0.4 HUD root.

```text
Build the pearl-glass design system. skills/07-hud-pearl-glass.md is the spec; the tokens in §1 are
transcribed from the attached mock and must not be re-invented.

1. ui/theme/tokens.gd — every colour, radius, shadow and size constant from skill 07 §1.
2. ui/theme/theme_builder.gd — builds a Theme in code from the tokens (ADR-013): font sizes 9.5 to 16,
   StyleBoxFlat for panel/card/tile/pill/button, focus and hover variants, disabled variants.
   Fredoka for display, Inter for numerals. If a font file is missing, log once and use
   ThemeDB.fallback_font — never crash, never block.
3. assets/icons/tabler/ — extract the 68 ti-* icons from suburbia-game.html's ICONS object into
   individual 24x24 SVG files (skill 09 §4: stroke #000000, stroke-width 2, round caps). Also
   ui/icons.gd with get_icon(name) -> Texture2D and a circle-dot fallback.
4. ui/theme/shaders/glass_panel.gdshader — the shader from skill 07 §4 verbatim as a starting point,
   plus ui/widgets/glass_panel.gd: a PanelContainer whose StyleBoxFlat carries ONLY the drop shadow,
   with one ColorRect child running the shader. rect_size pushed on NOTIFICATION_RESIZED.
   Implement the BlurChain in ui/theme/blur_chain.tscn (two 1/4-res SubViewports, separable 9-tap).
   Main.gd already instantiates that path under BlurChain and calls setup(viewport) with
   WorldViewport, so expose `func setup(viewport: SubViewport) -> void` on the scene root.
   MANDATORY: when blur_tex is null or the chain is unavailable, output the flat pearl gradient —
   the HUD must be correct, just unblurred. Prove it with a test.
5. ui/widgets/ — PipMeter (8 segments, _draw, no child nodes), ToolTile, SettingCard, ChipGroup,
   SearchField (120 ms debounce), ScrollRow. Contracts in skill 07 §5.
6. tests/test_hud.gd — money formatting, delta formatting, PipMeter floor semantics, SearchField
   debounce, GlassPanel fallback path, and the ui->system import ban.

SPIKE (record the numbers in your report): measure the blur chain cost at 1600x900 and 2560x1440 with
`--write-movie` captured frames and Time.get_ticks_usec around the blur passes. Budget: < 0.4 ms per
frame at 1440p. If it exceeds the budget, keep the fallback and say so — do not spend the wave
optimising a shader.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh hud
  Windowed: a single glass panel over the greybox world reads as frosted, the sheen is visible on the
  top edge, and the shadow is visible outside the rounded corners.
```

## P0.4 — HUD chrome: chip, utility bar, bottom bar, flyout, modal, toasts

**Lane** H · **Depends on** P0.3 · **Writes** `ui/*.tscn`, `ui/*.gd` (chrome only),
`tests/test_hud_chrome.gd`

```text
Build the HUD skeleton from the mock. No game data yet — bind to EconomyManager/GameClock, which
already have real (if empty) state.

1. ui/HUDRoot.tscn — the tree from skill 07 §3. HUDRoot mouse_filter IGNORE; panels STOP on their
   own backgrounds only.
2. DistrictStatusChip — top-left 22/24, green dot, district name, "Pop. 0", "Founded 2026".
   Clicking toggles a DistrictOverview modal (stub content for now).
3. UtilityBar — top-right: overlay toggles (disabled placeholders until Wave 3), world-grid snap
   toggle (wired to GridManager), Undo/Redo buttons (wired to CommandStack, enabled state from
   stack_changed), and the grid-increment popover (0.25/0.5/1/2/5 m).
4. BottomBar — the three modules at the mock's exact sizes: MiniMapModule (76x76 placeholder grid +
   2x2 view buttons + play/pause/speed cycle wired to GameClock), ModeSwitcherModule (Community,
   Build, Data, Settings — four, per ADR-012), VitalsModule (5 PipMeters bound to GameState stub
   values, treasury + delta from EconomyManager, date/time from GameClock).
5. FlyoutDrawer — generic, data-driven renderer (skill 07 §6): tabs of ToolTile / SettingCard /
   ConfigSheet rows, search field, empty state. Ship with placeholder content for each mode; no
   system imports.
6. ModalHost + ToastStack — one modal at a time; toasts stack top-centre, 3 max, auto-dismiss 4 s,
   tones from EventBus.toast severity.
7. Bind: funds_changed, hour_changed, speed_changed, stack_changed, ui_mode_changed, toast.
8. tests/test_hud_chrome.gd — mode switching leaves exactly one flyout open, the chip's overview
   modal opens and closes, the undo/redo buttons enable from stack_changed, toasts cap at 3 and
   expire, and every glass panel still draws with a null blur texture. This prompt may NOT pass on
   P0.3's test file alone.

Constraints: no tool logic, no parcel/road/building imports (they do not exist yet). Every panel must
be reachable by scene-unique name (%Name), no long get_node paths.
Acceptance:
  bash scripts/check.sh && bash scripts/test.sh hud
  Windowed at 1280x720 and 2560x1440: the bar is min(1320, vw-40) wide and 20 px off the bottom, the
  chip does not overlap the flyout, mode switching opens/closes the drawer, clicking between panels
  still orbits the camera, Ctrl+Z is a no-op visibly (empty stack).
```

---

# 5. Wave 1 — Five verticals (5 agents, parallel)

Every lane: implement your tool as a `ToolBase` subclass with `get_option_specs()` and
`get_cost_preview()`, implement the **persistence hooks** (`save_state()`, `load_state(state)`,
`get_save_version()`) for state you own, and add `tests/test_<lane>.gd`. Do not edit another lane.

Each lane also ships a scene root at the exact path P0.2's WorldInstaller looks for —
`systems/terrain/TerrainRoot.tscn`, `systems/roads/RoadRoot.tscn`, `systems/zoning/ParcelRoot.tscn`,
`systems/building_editor/BuildingRoot.tscn`, `systems/interaction/InteractionRoot.tscn`,
`systems/sim/AgentRoot.tscn` — and registers its service there. A missing file means the installer
silently skips the lane, so creating it is part of the prompt, not an optional nicety.

## P1.1 — Terrain: heightmap canvas, brushes, water, site prep

**Lane** T · **Writes** `systems/terrain/**` (incl. replacing the `TerrainService` stub body),
`data/TerrainConfig.gd`, `tests/test_terrain_math.gd` · **Read** skills 00, 01, 02, 08

```text
Implement the terrain system per skills/02-terrain.md. The facade signatures in contract §5 are
frozen; replace the stub bodies, keep the signatures.

1. data/TerrainConfig.gd — resolution (257/513/1025), mesh grid (128/256/512), height range -8..80,
   grading/demolition rates, chunk count.
2. TerrainCanvas.gd — FORMAT_RF heightmap Image, world<->pixel mapping, bilinear get_height_at,
   central-difference normals, get_span_height, dirty-chunk tracking, flush_dirty() budget of 4
   chunks per frame, 8x8 chunks of 32x32 quads, skirt ring to prevent seam cracks.
3. TerrainMeshBuilder.gd — ArrayMesh per chunk: positions, normals, UV (world/8), UV2 splat weights,
   tangents, and the +Y winding assert from skill 02 §2.
4. TerrainBrush.gd — RAISE/LOWER/FLATTEN/SMOOTH/WATER with a 64-entry falloff LUT, clamped output,
   deterministic (no RNG).
5. TerrainCommand.gd — stores rect + before/after PackedByteArray; undo restores bytes exactly and
   refunds the exact recorded cents. One command per stroke.
6. TerrainTool.gd (ToolBase) — mode, radius 2..40, strength 0..1; cost preview from
   SitePrepCalculator; Esc cancels the stroke and restores the pre-stroke bytes.
7. WaterPlane.gd + shaders (water depth-fade per skill 02 §5, terrain_surface.gdshader triplanar
   blend by slope).
8. SitePrepCalculator.gd — grading_volume / grading_fee_cents / demolition_surcharge_cents as
   static functions, 0.5 m lattice sampling inside the footprint.
9. TerrainService — real delegation to the canvas, get_revision() bumping on every edit, and a
   correct analytic fallback when no canvas is in the tree (tests rely on it).

Tests: pixel round-trip, clamp, cone height, byte-identical stroke replay, undo byte equality,
grading analytics (flat = 0, box cut within 2 %), chunk winding, chunk-border height agreement.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh terrain
  Windowed: raise a hill, orbit to a grazing angle (no cracks, no flipped faces), Ctrl+Z restores it.
```

## P1.2 — Roads: profiles, splines, mesh, junctions, tool

**Lane** R · **Writes** `systems/roads/**` (incl. the `RoadService` body), `data/RoadProfile.gd`,
`data/RoadNode.gd`, `data/RoadSegment.gd`, `tests/test_road_math.gd` · **Read** skills 00, 01, 03, 08

```text
Implement the road system per skills/03-roads-geometry.md.

1. Resources: RoadProfile (lane counts, width, median, parking, sidewalks, cost_per_meter,
   get_total_width()), RoadNode, RoadSegment (control points, sample_point/sample_tangent/
   get_length via a cached Curve3D).
2. RoadNetwork.gd — graph add/remove/split, uniform 20 m cell index, 2D segment intersection for
   auto-split, node snapping within 3 m, revision counter.
3. RoadMeshBuilder.gd — arc-length sampling with Curve3D.sample_baked (NOT uniform t), lateral
   offset cross-section, 3 material surfaces (asphalt, sidewalk, markings), continuous v UV across
   joints, explicit curb-riser normals, +Y winding assert.
4. RoadIntersectionBuilder.gd — the 2D union + morphological closing recipe (skill 03 §4), disc
   fallback when triangulate_polygon returns empty, sidewalk ring via offset/clip, refuse junctions
   with > 0.5 m incident elevation mismatch.
5. RoadTool.gd — Straight/Curve modes, snap toggle, angle step 45/90/free, profile select, live
   dashed preview, cost preview = length * cost_per_meter, acute-angle refusal with a visible
   reason, Esc cancels.
5b. Cross-section authoring, without any UI work (ADR-014): emit ToolOptions for lane count per
   direction (1-3), lane width (2.8-4.0 m), sidewalk width left/right (0-6 m), parking left/right
   (none/parallel/angled), median type (none/painted/raised/planted) and median width. Editing them
   rebuilds the draft profile live and updates the cost preview. Add a "Save as profile" BUTTON
   option that stores the current draft as a RoadProfile under user://profiles/.
5c. Path profiles: a `WALKWAY` and a `BIKE` profile kind that produce lane-less ribbons
   (sidewalk-width, no markings, no parking) on the same network, so the mock's Pedestrian Path and
   Bike Path tiles are real. Crosswalks, signals and stop signs are 0.2 — say so in the report.
6. RoadCommand.gd (+ SplitSegmentCommand) — network mutation and cost inside execute/undo.
7. RoadService — real delegation, plus get_revision() and the query methods in contract §5.
8. road_surface.gdshader — asphalt with lane markings from UV2 (no per-lane geometry).

Tests: the full acute-angle matrix (180/150/90/45/30/0), arc-length uniformity ±2 % on a 90° curve,
width sums for 6 profiles, first-quad +Y for every mesh, 3-way and 5-way junction build,
split length conservation, rebuild idempotence.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh road
  Windowed: a 90° corner and a 135° fork have clean curbs and no z-fighting at the junction; a 30°
  sliver refuses with a visible message.
```

## P1.3 — Zoning: parcels, frontage fill, overlays, tool

**Lane** Z · **Writes** `systems/zoning/**`, `data/ZoneParcel.gd`, `tests/test_zoning.gd`
· **Read** skills 00, 01, 04, 08

```text
Implement parcels and zoning per skills/04-zoning-parcels.md.

1. data/ZoneParcel.gd — polygon (x,z), zone enum, subdivision_id, density, cached area, get_area,
   get_centroid, distance_to_boundary. Polygon never mutated in place.
2. ParcelManager.gd — registry, 10 m uniform index, parcel_at, parcels_in_rect,
   parcels_intersecting_polygon, add/remove, zone_at. Register as ServiceLocator &"parcels" in
   _ready and unregister in _exit_tree. MUST work with zero roads.
3. ParcelTool.gd — Marquee / Polygon / Frontage / Erase modes; vertex snapping and dedupe;
   min area 20 m²; live validity tint; the frontage algorithm from skill 04 §3 (side detection,
   setback from the curb, clip to bounds, subtract existing parcels and road cross-sections,
   keep the largest piece).
4. ZoneOverlayMesh.gd — one ArrayMesh for all parcels at terrain + 0.06, vertex-colour zones,
   zone_fill.gdshader (unshaded, alpha blend, hatch, depth_draw_never), selected-parcel 2 px
   outline as a second PRIMITIVE_LINES surface. Debounced 150 ms rebuild.
5. ZoneCommand / RezoneCommand — fees per m², snapshot the whole parcel for exact undo, restore ids
   on undo so building references survive.

Tests: signed_area/CCW idempotence, bow-tie rejection, concave L triangulation with upward
normals, frontage area within 3 %, frontage side correctness, zero-road degradation, overlap
clipping union, parcel_at vs is_point_in_polygon on 200 random points, undo refund exactness.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh zoning
  Windowed: draw an L-shaped parcel, hover (highlight), undo, redo, reload the scene (parcel gone).
```

## P1.4 — Buildings: walls, roofs, costs, blueprints, placement, studio

**Lane** B · **Writes** `systems/building_editor/**`, `data/WallSegment.gd`, `data/FloorData.gd`,
`data/BuildingBlueprint.gd`, `data/BuildingInstance.gd`, `tests/test_building_math.gd`
· **Read** skills 00, 01, 05, 08

```text
Implement the exterior building pipeline per skills/05-building-editor.md.

1. Resources: WallSegment (0.25 m grid, STRAIGHT/DIAGONAL/ARC with arc_bulge, thickness, material,
   parametric openings), FloorData (slab polygon derivation from the wall graph outer boundary),
   BuildingBlueprint (floors, roof type, facade, props, calculate_base_cost()), BuildingInstance
   (blueprint ref, transform, id, seed).
2. data/BuildingCosts.gd — the constant table, and calculate_base_cost() as a PURE function of the
   blueprint (no terrain, no economy, no tree). Round once at the end.
3. WallMeshBuilder.gd — box walls with 3x3 quad splitting around openings (no CSG), explicit
   normals on axis faces, one surface per material, optimize_indices_for_cache.
4. RoofGenerator.gd — flat/parapet for any polygon; gable/hip/mansard only for convex footprints,
   falling back to flat with exactly one toast on concave ones (ADR: documented scope cut).
5. BlueprintLibrary.gd — user://blueprints/*.tres, stock library in assets/blueprints read-only,
   JSON export/import with int() casting and validation on every field.
6. BuildingRegistry.gd — ServiceLocator &"buildings", AABB index, overlap queries.
7. BuildingPlacer.gd + PlaceBuildingTool.gd — the 6-step pipeline from skill 05 §6 (raycast, snap,
   rotate, validity, cost = base + grading + demolition, ghost tint), ghost_preview.gdshader,
   PlaceBuildingCommand applying cost inside execute and refunding the recorded amount on undo.
8. BuildingStudio.tscn + BuildingStudio.gd — minimal isolated viewport: orbit camera, 20x20 grid,
   three-point light, cost counter, floor navigator, wall/roof/material drawers, Save to Library,
   Save & Place. Cutaway via camera near plane.

Tests: hand-computed 15x10 brick box cost to the cent, cost purity, opening quad counts, wall
welding within 0.12 m, gable ridge axis and area on 10x20, concave fallback with one toast, JSON
round-trip preserving ints and refusing corruption, PlaceBuildingCommand undo restoring treasury.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh building
  Windowed: two-storey box with a gable roof, save, place three copies on a slope, different grading
  surcharges, undo removes the last cleanly.
```

## P1.5 — HUD binding: flyout content, vitals, minimap, inspector skeleton

**Lane** H · **Writes** `ui/flyout/**`, `ui/minimap/**`, `ui/inspector/**`, `ui/vitals/**`,
`ui/config/**`, `tests/test_hud_binding.gd` · **Read** skills 00, 01, 07, 08, 11 (§1-2)

```text
Bind the HUD chrome to live systems. You may READ systems through services; you may not import
systems scripts into ui/ — build the flyout from data, not from types.

1. Flyout content per mode, described as data:
   - Build: Roads (from RoadService.get_segments/profile ids), Buildings (from BuildingRegistry),
     Lot Tools, Detailing — tiles as in the mock.
   - Community: parcel-derived groupings (counts and areas by zone) plus Terraform tools, and the
     mock's policy cards (Finances, Local Laws, HOA Rules — values may be stubs). **No entity
     layer:** the mock's Subdivisions/Shopping Centres/Amenities are not in the GDD's model and are
     dropped (ADR-018, docs/04 C17).
   - Data: overlay toggles (disabled until Wave 3).
   - Settings: Graphics/Sound/Difficulty/Game cards incl. Save/Load/Quit actions wired to
     SaveService (which returns ERR_UNAVAILABLE until P2.2 — show a "not yet" toast, do not crash).
2. VitalsModule — real EconomyManager balance/delta and GameClock date/time, 10 Hz refresh plus
   signals. Five meters animate to their values over 220 ms.
3. MiniMapModule — a Control._draw at 12 Hz drawing parcels (from ServiceLocator &"parcels"),
   road centrelines, 5 m terrain contours and the camera frustum quad on the Y=0 plane. Click-drag
   moves the camera. Null services draw an empty grid, never an error.
4. InspectorCard skeleton — renders get_inspect_rows()/get_inspect_actions() generically with tone
   colours; routes actions to EventBus.action_requested; positioned near the selection, clamped to
   the screen. Test it against a fake inspectable object, not a real parcel.
5. ConfigSheet — ONE modal that renders a schema: chip selectors (single and multi), single
   sliders, and a DualRangeControl (the mock's stepped `range-dual-squares` and the GDD's
   dual-knob sheets). Tools, inspector actions and policy cards all open this same sheet; no
   per-feature modal is allowed.

Tests: flyout builds from a data array with no system preload, minimap with null services draws and
logs nothing, inspector renders 3 row tones and 2 actions, ConfigSheet renders all four control
kinds from a schema, DualRangeControl never lets lo > hi, meters animate without snapping,
Settings Save shows the "not yet" toast, and again: no ui/ -> systems/ imports.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh hud
  Windowed: switch all four modes, search filters the tabs, the bar shows live time and money,
  the minimap updates as you pan.
```

---

# 6. Wave 2 — Interaction & persistence (3 agents)

## P2.1 — Interaction, tool framework, cursors, ghosts

**Lane** I · **Writes** `systems/interaction/**` (incl. `systems/interaction/props/**`),
`data/PropCatalog.gd`, `ui/ToolOptionsBar.tscn`, `ui/CursorToolbar.tscn`,
`tests/test_interaction.gd` · **Read** skills 00, 01, 07, 11

```text
Wire authoring tools to the pointer per skills/11-tools-and-input.md.

1. InteractionController (child of World, inside WorldViewport) — the 5-step pointer pipeline,
   30 Hz hover pick throttle, pick priority building > parcel > road > terrain, marquee world
   polygon from 4 corner rays, drag state machine IDLE/ARMED/DRAGGING/COMMITTED/CANCELLED.
2. GhostPreview — one shared MeshInstance3D, ghost_preview.gdshader (valid #3d72c4, invalid #d1495b,
   fresnel rim, depth test on, depth write off), footprint line surface 0.06 m above ground.
3. ToolOptionsBar — renders ToolService.get_option_specs() generically (toggle/slider/select/
   stepper/button), pushes changes back through ToolService.set_option, shows the cost preview rows
   and total, tints the total red when unaffordable. Adding a tool must require ZERO edits here.
4. CursorToolbar — Select, Eyedropper, Demolish, Paint (paint disabled until 0.4), following the
   pointer with screen-edge clamping.
5. EyedropperTool (clone profile/material/blueprint from the pick), DemolishTool (click or marquee,
   refund preview, one command per gesture), SelectTool (hover + click -> SelectionService).
6. Keyboard per skill 11 §8, including Ctrl+Z disabled while a stroke is armed.
7. PropTool + PlacePropCommand — place props (bench, bin, streetlamp, tree) from a data catalogue
   into PropRoot, one command per placement, a per-parcel count cap, and a live count in the tool
   options. This is what fills the mock's Detailing tab; without it PropRoot stays empty forever.

Tests: drag state machine transitions, Ctrl+Z no-op mid-drag, marquee corner behind camera dropped,
pick priority, tooltip total equals the command charge for one configuration.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh interaction
  Windowed: place a road, a parcel, a building; click each for the right inspector; Esc mid-drag
  leaves nothing; three Ctrl+Z remove exactly three things.
```

## P2.2 — Persistence: save/load, versioning, migration

**Lane** C · **Writes** `core/SaveService.gd`, `core/save/**`, `data/SaveGame.gd`,
`tests/test_save.gd` · **Read** skills 00, 01, 08, 10

```text
Implement save/load per contract §5b (persistence hooks) using .res Resources, not JSON (ADR-009).

1. data/SaveGame.gd — Resource: save_version int, created_at, district meta, and a sections
   Dictionary keyed by service id.
2. SaveService — the provider registry (register_provider/unregister_provider) already exists from
   P0.1; you wire the providers. save_to(path) gathers sections from every registered provider
   (TerrainCanvas, RoadNetwork, ParcelManager, BuildingRegistry, GameState, EconomyManager,
   GameClock), ResourceSaver.save to user://saves/<slot>.res; load_from reverses it and calls each
   provider's load_state. Emits save_completed(ok). Refuse to load a newer save_version than the
   build supports; migrate older versions through a chain of small functions. After restoring
   terrain, roads, parcels and buildings, call `Ids.observe(id)` for every loaded entity; otherwise
   the next new parcel reuses a loaded id.
3. Providers that do not exist yet must be skipped, not faked: use ServiceLocator presence checks
   and record which sections were absent in the save (so a later wave can tell "no data" from
   "feature existed and was empty").
4. Undo history is NOT saved (document why in the report). Dirty flag set by command_committed.
5. Wire the Settings > Game cards (Save/Load/Quit to Menu/Quit to Desktop) in ui/flyout to
   SaveService through a signal, never by importing SaveService into a widget.

Tests: round-trip equality of a synthetic city (2 parcels, 3 segments, 1 building), save_version
refusal, migration chain from v1 to v2, absent-provider skip, save file size sanity, and that a
load leaves the CommandStack empty.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh save
  Windowed: build a small block, save, quit to menu, load, confirm geometry, treasury and time match.
```

## P2.3 — Inspector, overlays, minimap upgrade, selection

**Lane** H · **Writes** `ui/inspector/**`, `ui/overlays/**`, `tests/test_inspector.gd`
· **Read** skills 00, 01, 07, 11

```text
Finish the inspection and overlay surface.

1. InspectorCard final: title, kind badge, rows with tone colours, action buttons wired to
   EventBus.action_requested, "Edit Shell in Builder" and "Relocate" for buildings, follow-cam
   toggle placeholder for citizens (0.3). Fade in/out 120 ms, clamp to the viewport, hide on empty
   selection.
2. Overlay UI: the picker, the legend chip and the visible exclusivity behaviour. `OverlayService`
   itself is already complete from P0.1 (contract §5c) and the providers live in their feature
   lanes — do not re-implement the service here. In 0.1 the only registered provider is zoning; the
   rest arrive in Wave 3 and must render as "no data" rather than an error.
3. UtilityBar overlay toggles wired to the real OverlayService (Noise/Traffic/Safety/Education/
   Land Value/Grids appear disabled with a "coming in 0.2" tooltip until Wave 3).
4. Minimap upgrade: parcel hover sync with SelectionService, road/parcel layer toggles, and a
   legend chip that reflects the active overlay.

Tests: inspector renders 0/1/3 rows without layout collapse, action ids round-trip, overlay
exclusivity, minimap with one parcel and zero roads draws exactly 2 layers.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh inspector
  Windowed: select a parcel and a building in turn, cards swap cleanly, overlays toggle, minimap
  hover highlights the same parcel in 3D.
```

---

# 7. Wave 3 — 0.2 Utilities, metrics, mobility (3 agents)

## P3.1 — Utilities: power, water, sewage, interconnects

**Lane** U · **Writes** `systems/utilities/**`, `data/UtilityConfig.gd`,
`tests/test_utilities.gd` · **Read** skills 00, 01, 08

```text
Build the utility layer per the design doc's V0.2 and the on-site vs import model in §3.

1. UtilityNode/UtilityEdge data + UtilityNetwork per service (power, water, sewage): capacity,
   load, reachability from a source, per-parcel service status.
2. Sources: substation, water tower, waste compactor (on-site), plus perimeter interconnect nodes
   that purchase capacity for an hourly fee (EconomyManager transaction per in-game hour).
3. UtilityService — is_served(parcel_id, service), get_load(service), get_capacity(service),
   get_outages(), and a per-parcel status dictionary the overlay and inspector can read. Registered
   in ServiceLocator as &"utilities".
4. Overlay provider for the utility grids (coloured edges: green ok, amber at 90 % load, red
   unserved) using the OverlayService API from P0.1 (contract §5c).
5. Hourly tick: consume, bill imports, emit toast on a new outage (once, not per hour).

Tests: a parcel far from any source is unserved; connecting it flips to served; capacity overflow
marks amber then red; import billing charges exactly the tariff per hour; unregistering the service
does not crash the HUD.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh utilities
  Windowed: place a substation, connect two parcels, watch the grid overlay change and the hourly
  cash flow drop by the import fee.
```

## P3.2 — Metrics: noise, pollution, safety, education, land value

**Lane** M · **Writes** `systems/metrics/**`, `data/MetricConfig.gd`,
`tests/test_metrics.gd` · **Read** skills 00, 01, 08

```text
Build the civic metric fields that drive overlays, sentiment and land value.

1. A 4 m cell field over the district (100x100 cells) per metric: PackedFloat32Array + a dirty-rect
   recompute, 5 Hz max, off-thread when the dirty area is large.
2. Models: noise (road class + traffic volume + industrial falloff, dB(A)), pollution (industry +
   congestion, AQI), safety (lighting density, sightlines, response time proxy), education (school
   catchment + library coverage), land value (weighted blend readable by buildings).
3. MetricsService registered as &"metrics": sample_noise(xz), sample_pollution(xz), sample_safety,
   sample_education, sample_land_value, get_field(id) -> PackedFloat32Array, get_cell_size(),
   get_revision(), recompute_dirty() — exactly contract §5c, no extras. Heatmaps are NOT a
   MetricsService method: register one OverlayService provider per metric (get_overlay_group() ->
   &"info", get_heatmap() -> ImageTexture with a LUT) — P2.3 built the UI that consumes them.
4. Overlay providers for all five, matching the UtilityBar toggles that are currently disabled.
5. Recompute triggers: parcel_changed, building_placed/removed, road_network_changed (debounced
   250 ms).

Tests: a highway next to a house raises noise above a park-side house; industry raises pollution;
a school catchment covers the expected parcels; heatmap dimensions match the field; a null
MetricsService makes the overlay show "no data" instead of erroring.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh metrics
  Windowed: all five overlays toggle, colours are legible over the greybox, panning does not stall.
```

## P3.3 — Mobility: sidewalk graph, lane graph, traffic flow

**Lane** V · **Writes** `systems/mobility/**`, `tests/test_mobility.gd`
· **Read** skills 00, 01, 03, 06 (routing section), 08

```text
Build the routing substrate that 0.3's agents and 0.2's traffic read.

1. SidewalkGraph — AStar3D built from road cross-sections (both sides, connected at crossings),
   rebuilt on road_network_changed, with a node id -> world position map.
2. LaneGraph — directed graphs per profile with turn restrictions at junctions (no U-turn at a
   3-way), used by the traffic model.
3. TrafficSim — a 10 Hz macroscopic flow model: per-edge volume, capacity from profile, BPR-style
   delay, queues at junctions; produces per-edge speed and intersection delay. No individual
   vehicles in 0.2.
4. MobilityService registered as &"mobility": get_sidewalk_path(from, to), get_route_length,
   get_edge_speed(segment_id), get_intersection_delay(node_id), get_commute_index(a: Vector2,
   b: Vector2) — plan positions, not parcel ids. Null-safe everywhere.
5. Feed metrics: publish congestion into MetricsService (P3.2) through the service locator, never by
   importing it.

Tests: a disconnected sidewalk graph returns an empty path instead of an error; a 2-lane road has
double the capacity of a 1-lane; delay rises monotonically with volume/capacity; path length equals
the sum of edge lengths; rebuilding on a road change preserves node ids for unchanged segments.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh mobility
  Windowed: lay a grid of roads, watch the traffic overlay's edge speeds change as you add load
  (or as the sim runs), and confirm no rebuild hitch above 16 ms.
```

---

# 8. Wave 4 — 0.3 Citizens (1, then 2 agents)

P4.1 runs alone first: it defines `AgentTable` and `SimService`, which the other two consume. Then
P4.2 and P4.3 run together. Pretending all three are independent is how a wave deadlocks.

> **Draft scope.** Waves 4–6 were specified before Wave 1 landed, so their APIs are the *expected*
> shape, not the frozen one. Re-read each prompt against the tree when you reach it and file a CR for
> anything that moved — a stale signature is never permission to edit another lane.

## P4.1 — Tier A: agents, households, schedules

**Lane** S1 · **Writes** `systems/sim/tier_a/**`, `systems/sim/SimService.gd`,
`data/AgentProfile.gd`, `data/Household.gd`, `data/ScheduleTable.gd`, `tests/test_sim_tier_a.gd`
· **Read** skills 00, 01, 06, 08

```text
Build the statistical tier per skills/06-simulation-agents.md §2-4.

1. AgentTable — struct-of-arrays, index-stable, tombstones + free list, 6 000 capacity configurable
   by ScenarioDef.target_agents (ADR-007: 200 visible / 800 statistical for a quiet suburb,
   1 200 / 6 000 for the dense core).
2. Households — home parcel, members, income tier, monthly income cents, vehicle count.
3. Schedules — data/ScheduleTable.gd blocks, per-agent jitter from the seeded RNG, deterministic
   across reloads. Resolve(agent, hour) -> state.
4. Simulation on a 2 Hz accumulator on WorkerThreadPool; results published into the table before
   the main thread reads it (double-buffer, no locks in _process).
5. Demand: move-in pressure from land value + utilities + sentiment, capped by parcel capacity;
   move-out when sentiment < 25 for a game-week. All integer/float maths, all seeded.
6. SimService registered as &"sim" with read-only accessors the HUD and Tier B need.

Tests: index stability over 1 000 add/remove, schedule resolution at 08/12/23, jitter stability
across two runs, deterministic 30-minute replay (histogram + total distance identical), demand
respects parcel capacity.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh sim
  Headless only — this prompt has no visible output yet. Say so in the report.
```

## P4.2 — Tier B: visible crowds via MultiMesh

**Lane** S2 · **Writes** `systems/sim/tier_b/**`, `tests/test_sim_tier_b.gd`
· **Read** skills 00, 01, 06, 08, 09

```text
Render the visible tier per skills/06 §6.

1. CrowdRenderer — one MultiMeshInstance3D per (variant x LOD), transform_format TRANSFORM_3D,
   use_colors for shirt tint, instance_count driven by active count, unused instances parked at
   y = -1000 (never zero scale). Agent bodies are a placeholder CapsuleMesh + BoxMesh built in
   code until art lands in P5.3 — this lane does not write into `assets/`.
2. Bind to Tier A: each visible agent is a projection; on exit from the 250 m radius it is recycled.
3. LOD by camera distance (60 / 140 / 250 m), shadows off for LOD1/2, visibility_range per LOD.
4. Animation without per-instance AnimationPlayer: atlas UV offset driven by INSTANCE_CUSTOM in a
   shader, 4-frame walk cycle, speed from the agent's actual velocity.
5. Camera-facing billboard for the farthest LOD.
6. Interpolation: positions updated at 20 Hz, rendered frame interpolated in _physics_process.

Tests: parking semantics (instance_count == active count, parked at -1000), LOD swap does not
change the agent's world position, recycling does not leak instances over 5 000 swaps, crowd draw
budget under 2 ms for 1 200 agents (advisory warn).

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh tier_b
  Windowed: 1 200 agents walking a road grid at 60 fps, no popping at the LOD boundary, no flicker.
```

## P4.3 — Sentiment, citizen card, rollups

**Lane** S3/H · **Writes** `systems/sim/sentiment/**`, `data/SentimentCurves.gd`,
`ui/CitizenCard.tscn`, `tests/test_sentiment.gd` · **Read** skills 00, 01, 06, 07, 08

```text
Implement the subjective layer and its surface.

1. SentimentCurves — clamped piecewise-linear curves for noise, grocery distance, canopy, commute
   delay, utility reliability, pollution. Breakpoints are data; tests assert exact values at them.
2. Traits per agent (noise_tolerance, green_affinity, errand_patience, commute_patience) drawn from
   the agent seed.
3. Score 0..100 recomputed on state/route change only, spread across ticks (1/10 of agents per tick).
   Ship the top-2 contributing causes with every score; a score without causes is a bug.
4. Parcel rollups at 1 Hz: mean + count per parcel, published to MetricsService; never average
   agents in _draw.
5. CitizenCard — inspectable contract () == &"citizen"), name, age group, household, home, work/
   school, current activity, opinion chips from causes, follow-cam action.

Tests: exact scores at curve breakpoints, top-2 causes match a hand-computed noise+delay case,
determinism replay, rollup mean equals a brute-force mean over the same agents, card renders with
zero causes (neutral state) without collapsing.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh sentiment
  Windowed: click a walking citizen, the camera orbits to them, the card lists a plausible
  complaint, and the parcel's happiness meter moves when 20 noisy citizens are added.
```

---

# 9. Wave 5 — 0.4 Scenarios, economy, polish (3 agents)

## P5.1 — Scenarios and objectives

**Lane** C/S · **Writes** `data/scenarios/**`, `systems/scenarios/**`, `ui/scenario/**`,
`tests/test_scenarios.gd` · **Read** skills 00, 01, 08

```text
Turn the design doc's six scenarios into playable content (3 tuned, 3 stubs — see docs/00 §10).

1. ScenarioDef Resource + JSON content files: id, name, brief, seed, terrain preset, starting
   layouts (roads/parcels/buildings as data), constraints, objectives, target_agents, budget mode.
2. Objectives: metric >= threshold for N game-days, budget >= X, count of buildings of a zone,
   preserve-heritage (a specific parcel unchanged). Objective tracker emits
   EventBus.objective_updated; completion -> a modal, not a silent flag.
3. Sandbox mode: no objectives, infinite or fixed funds toggle, empty or generated terrain.
4. District chip + District Overview modal show the active scenario and objective progress.
5. Terrain preset generation must be seeded and reproducible (FastNoiseLite with a fixed seed).

Tests: each objective's completion predicate at boundary values, progress monotonicity, save/load
of objective state mid-scenario, seeded terrain reproducibility, a scenario with zero roads loads.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh scenarios
  Windowed: load "Quiet Residential Haven", place the required park, watch the objective tick over.
```

## P5.2 — Economy: taxes, maintenance, tariffs, insolvency, reports

**Lane** C · **Writes** `core/EconomyManager.gd` (additions only), `systems/economy/**`,
`ui/economy/**`, `tests/test_economy_balance.gd` · **Read** skills 00, 01, 08

```text
Close the municipal budget loop.

1. Hourly accrual: property tax per building by zone and land value, sales tax per commercial
   worker, maintenance per metre of road and per utility node, import tariffs, milestone grants.
2. Monthly rollup -> a report object (revenue lines, expense lines, net) that the mock's
   "Monthly Financial Report" card renders verbatim in shape.
3. Insolvency: balance < 0 for 30 game-days -> a soft fail state (services degrade, modal offers
   loans), never a hard crash or a silent game over.
4. Balance pass: a reference block (60 parcels, 200 buildings, 1 km of road) must be profitable at
   default tax rates but not trivially so — record the numbers in the report.

Tests: tax arithmetic to the cent for a known block, monthly rollup equals the sum of hourly
transactions, insolvency triggers at exactly 30 days, report lines sum to the net.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh economy_balance
  Windowed: run 3 game-months at 3x on the reference block and read the report card.
```

## P5.3 — Performance, settings, audio hooks, export

**Lane** A/I · **Writes** `project.godot` (display/audio settings keys ONLY — autoloads and input
maps are frozen), `ui/settings/**`, `assets/audio/**` (hooks only), `export_presets.cfg`,
`tests/test_perf.gd`
· **Read** skills 00, 07, 09

```text
Ship-quality pass, no new features.

1. Settings that actually apply: UI scale 80-150 %, shadow quality, AA, draw distance, master/music/
   SFX volume, V-sync. Persisted to user://settings.cfg, applied on load.
2. Perf pass with a measurement, not a vibe: record fps and frame time for the reference block at
   1080p and 1440p, before and after. Fix only regressions you can measure (draw calls, chunk
   rebuilds, glass blur, multimesh counts). Report the numbers.
3. Audio hooks: UI click/hover/confirm/cancel, build place/undo, ambience loop — wired to existing
   signals, files under assets/audio with credits. Placeholder silence is acceptable; silent
   crashes are not.
4. Export presets for Windows Desktop; `--export-release` succeeds and the binary runs from a clean
   folder. Linux preset added but not tested if time-boxed.
5. UI scale audit at 80 %, 100 %, 150 %: no clipped text, no overlapping panels.

Tests: settings round-trip, perf harness prints a table (advisory), export artifact exists and is
> 50 MB.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh perf
  bash scripts/godot.sh --headless --path . --export-release "Windows Desktop" build/blockscape.exe
  Windowed: the exported binary launches, the HUD scales, audio cues fire.
```

---

# 10. Wave 6 — Hardening (2 agents)

## P6.1 — QA sweep

**Lane** all (tests only) · **Writes** `tests/**` · **Read** skills 08, 10

```text
Find what the waves skipped. Do not add features; add tests and fix only what they expose.

1. Coverage sweep per system: for each lane, list public functions with no test and add the cheapest
   meaningful test for the risky ones (geometry, money, determinism, save).
2. Replay determinism across systems: one 30-minute scripted session, run twice, compare a hash of
   every save section.
3. Save migration: v1 -> v2 -> v3 fixtures that must load.
4. Fuzz the parsers: random/truncated blueprint JSON, save .res, scenario JSON — none may crash,
   all must refuse with a message.
5. Report a table: system, tests added, gaps left, reason.

Acceptance:
  bash scripts/check.sh && bash scripts/test.sh
  A 20 %+ increase in assertions over the Wave 5 number, zero failures.
```

## P6.2 — Release hygiene

**Lane** A · **Writes** `README.md`, `CONTROLS.md`, `assets/CREDITS.md`, `CHANGELOG.md`,
`tests/test_assets_credits.gd`

```text
Make the repo legible to a human who was not in the room.

1. README: what the game is, how to run it (scripts/godot.sh), how to run tests, the wave history,
   known limitations (honest list from the reports).
2. CONTROLS: the key map from skills/11 §8, formatted for a player.
3. CREDITS: every asset with source and license, generated, not hand-waved.
4. `tests/test_assets_credits.gd`: walk `assets/`, and for every file (excluding `.gitkeep` and
   `CREDITS.md` itself) require a row in `assets/CREDITS.md` naming that file or its containing pack.
   Missing row = failing test. This is the gate that makes the ledger real.
5. CHANGELOG: one entry per wave, from the wave reports.
6. Verify the docs do not lie: every command in the README actually runs.

Acceptance:
  bash scripts/test.sh assets_credits
  Every command in README.md executed verbatim, exit 0.
```

---

## 11. Prompt index

| Prompt | Lane | Wave | Depends on | Gate filter |
|---|---|---|---|---|
| P0.1 | C | 0 | — | all |
| P0.2 | C/I | 0 | P0.1 | `scene` |
| P0.3 | H | 0 | P0.2 | `hud` |
| P0.4 | H | 0 | P0.3 | `hud` |
| P1.1 | T | 1 | P0.2 | `terrain` |
| P1.2 | R | 1 | P0.2 | `road` |
| P1.3 | Z | 1 | P0.1, P0.2 | `zoning` |
| P1.4 | B | 1 | P0.1, P0.2 | `building` |
| P1.5 | H | 1 | P0.4 | `hud` |
| P2.1 | I | 2 | P1.1–P1.5 | `interaction` |
| P2.2 | C | 2 | P1.1–P1.5 | `save` |
| P2.3 | H | 2 | P1.3, P1.5 | `inspector` |
| P3.1 | U | 3 | P1.3, P1.4 | `utilities` |
| P3.2 | M | 3 | P1.2, P1.3 (degrades to "no data" without mobility) | `metrics` |
| P3.3 | V | 3 | P1.2 | `mobility` |
| P4.1 | S1 | 4a | P3.1–P3.3 | `sim` |
| P4.2 | S2 | 4b | P4.1 (4a) | `tier_b` |
| P4.3 | S3/H | 4b | P4.1 (4a), P3.2 | `sentiment` |
| P5.1 | C/S | 5 | P2.2, P4.1 | `scenarios` |
| P5.2 | C | 5 | P3.1, P4.1 | `economy_balance` |
| P5.3 | A/I | 5 | all | `perf` |
| P6.1 | all | 6 | all | `test` |
| P6.2 | A | 6 | all | `assets_credits` |

**Model routing** (per the project's `AGENTS.md`): every prompt above is Tier 1 local work by
default. Escalate to Tier 3 only for a lane that has failed twice locally on the *same* error, and
name the error. Wave 1's four geometry lanes are the only plausible Tier 3 candidates — and only
after a real local failure, because the skills already contain the algorithms.

## 12. When a prompt goes wrong

| Symptom | Do this |
|---|---|
| parse gate fails after 3 fix attempts | re-run the prompt with the error text; if it repeats, the prompt's file list is wrong — fix the prompt, not the code |
| agent edited another lane | revert that file (`git checkout -- <path>`), re-run the prompt with "you violated lane ownership" |
| two lanes both need a new autoload | that is a CONTRACT-REQUEST; the integrator adds it in one serial commit, both lanes then proceed |
| a lane's tests pass but the wave gate fails | the failure is in integration: run `scripts/test.sh architecture` first, it finds most of these |
| a lane needs an asset that is not imported | it must not block: use primitives, note it in the report, import in P5.3 |
| the agent wants to "improve" the contract | refuse; file a CR; the integrator decides after the wave |
