# Contract Requests

The inbox for changes to frozen signatures in `skills/01-architecture-contracts.md`.

**An agent never edits a frozen file to satisfy its own lane.** It appends an entry here, implements a
local workaround, and continues. The integrator resolves open requests at the end of the wave, in one
serial commit, then bumps the contract version.

Status values: `open` · `accepted` · `rejected` · `superseded`.

---

## Format

```markdown
### CR-000 — <one-line title>
- **Requested by:** lane <key> (<prompt id>)
- **Status:** open
- **Why:** <the concrete problem, not "it would be nicer">
- **Proposed signature:** `func foo(bar: Baz) -> Qux`
- **Fallback used meanwhile:** <what the lane does today>
- **Blocks:** <nothing | prompt id | which feature>
- **Blast radius:** <which lanes must change call sites>
```

Rules for the integrator:

1. Resolve **all** open CRs in one commit; never let two half-applied signature changes coexist.
2. Update the contract skill (signature + version), every call site, and the CR status together.
3. A CR that would change more than two lanes is a design smell — prefer a new method over a changed
   one, and prefer a local workaround over both.
4. Rejected CRs stay in the file with a one-line reason. Deleted rejections get re-proposed.
5. Ids are unique and never reused: `CR-000` is the format example, not a request. Code that cites
   a request must use the id this file gives it — `tests/test_contract_requests.gd` fails the suite
   when an id is filed twice or a cited id has no entry.

---

## Open

### CR-001 — One cents formatter in `core` for P0.1
- **Requested by:** lane C (P0.1)
- **Status:** open
- **Why:** P0.1 must test the cents formatting contract, but `ui/format.gd` is a P0.3 file and
  `core/` may not import `ui/`. The formatter has to live in the spine so the HUD delegates to it
  instead of inventing a second grouping rule (docs/04 C11).
- **Proposed signature:** `static func format_cents(cents: int) -> String` on `EconomyManager`
- **Fallback used meanwhile:** implemented as specified; P0.3's `ui/format.gd` should call it.
- **Blocks:** nothing
- **Blast radius:** lane H (P0.3) delegates; no existing call sites.

### CR-002 — `RoadService` stub cannot name `RoadSegment`/`RoadNode` before P1.2
- **Requested by:** lane C (P0.1)
- **Status:** open
- **Why:** the frozen facade returns `Array[RoadSegment]` and `RoadSegment`, but those data classes
  are created by lane R in P1.2. P0.1 may not write `data/`, and a typed reference to a class that
  does not exist is a parse error on a clean checkout.
- **Proposed signature:** keep every name; the stub returns untyped `Array` and `Resource` until
  P1.2 lands the data classes and tightens the element/return types. No caller exists in Wave 0.
- **Fallback used meanwhile:** `get_segments() -> Array`, `get_nodes() -> Array`,
  `get_segment(id) -> Resource`, with a comment at the stub.
- **Blocks:** nothing
- **Blast radius:** lane R (P1.2) only.

### CR-003 — Additive helper methods used by later skills
- **Requested by:** lane C (P0.1)
- **Status:** open
- **Why:** several later prompts/skills call helpers the frozen contract does not list
  (`GridManager.snap_position()`, `GridManager.grid_snap_increment`, `ToolBase.is_armed()`,
  `CommandStack.clear()` for load, counts for tests/HUD). P0.1 implements them additively so Wave 1
  does not need five separate CRs.
- **Proposed signature:** `CommandStack.can_undo/can_redo/get_undo_count/get_redo_count/clear`;
  `ToolBase.is_armed`; `GridManager.get_bounds/is_in_bounds/clamp_to_bounds/snap_position/snap_xz/`
  `snap_angle/set_snap_increment/set_angle_snap/toggle_grid/grid_snap_increment/reset` plus the
  local `grid_changed(enabled, increment, angle_snap_deg)` signal;
  `EconomyManager.get_balance_cents/get_hourly_cashflow_cents/set_balance_cents/`
  `set_hourly_cashflow/reset`; `GameClock.get_tick/get_total_hours/get_hour/get_minute/get_day/`
  `get_month/get_year/get_day_index/get_speed_index/is_paused/set_speed/toggle_pause/cycle_speed/`
  `advance/reset`; `GameState.set_mode/cycle_mode/get_mode_name/set_population/set_district_name/`
  `set_scenario`; `SelectionService.set_hover/set_selection/get_hovered/get_selected/`
  `has_selection/clear_hover/clear_selection`; `Ids.reset/observe`;
  `OverlayService.has_provider/get_provider/get_group`;
  `SaveService.has_provider/get_provider/get_provider_ids`; `Geom2D.upward_indices`;
  `ServiceLocator.unregister(key, service = null)` (the optional second argument guards against a
  stale `_exit_tree()` removing a newer service; one-argument calls stay valid).
- **Fallback used meanwhile:** all implemented in P0.1 and covered by tests; no frozen signature is
  renamed or re-signed (the ServiceLocator argument is optional and source-compatible).
- **Blocks:** nothing
- **Blast radius:** none (additive).

### CR-004 — `Geom2D.ensure_upward()` cannot mutate a by-value index array
- **Requested by:** lane C (P0.1)
- **Status:** open
- **Why:** the frozen signature is `ensure_upward(mesh_arrays: Array, indices: PackedInt32Array) -> void`,
  but GDScript passes packed arrays by value, so a correction made to `indices` cannot be seen by
  the caller. P1.3 needs to know which triplets to draw.
- **Proposed signature:** keep the void form; it writes the corrected indices back to
  `mesh_arrays[Mesh.ARRAY_INDEX]`. Add `static func upward_indices(vertices: PackedVector3Array,
  indices: PackedInt32Array) -> PackedInt32Array` for callers without a mesh-array container.
- **Fallback used meanwhile:** both are implemented and tested in P0.1.
- **Blocks:** nothing
- **Blast radius:** lane Z (P1.3) uses the documented write-back or the helper.

### CR-005 — `SaveService.SAVE_VERSION` lives on the facade in P0.1
- **Requested by:** lane C (P0.1)
- **Status:** open
- **Why:** P0.1 needs one version constant now; P2.2 introduces `data/SaveGame.gd`, which is the
  natural owner of the save-format version.
- **Proposed signature:** move the constant to `SaveGame` and have `SaveService` read it.
- **Fallback used meanwhile:** `SaveService.SAVE_VERSION = 1`, unused by the stubs.
- **Blocks:** nothing
- **Blast radius:** lane C (P2.2) only.

### CR-006 — World shell needs a stable accessor, optional-root seam and camera control surface
- **Requested by:** lane C/I (P0.2)
- **Status:** open
- **Why:** contract §10 names the scene tree but not how a lane reaches it. Walking
  `Main/ViewportHost/WorldViewport/...` from five lanes would break on every rename. The camera also
  has no headless control surface, and the scene test cannot drive real mouse input.
- **Proposed signature:** `scenes/WorldRefs.gd` (`class_name WorldRefs`, `static var current`,
  `world_viewport`, `world`, `camera`, `layer_roots`, `terrain_canvas`, `blur_chain`,
  `get_layer_root(key: StringName) -> Node3D`); `Main.install_lane_root(path: String) -> bool`;
  on `RTSCamera3D`: `set_view`, `snap_to_target`,
  `frame`, `frame_position`, `step_yaw`, `zoom_by`, `get_focus`, `get_yaw_degrees`,
  `get_pitch_degrees`, `get_elevation`, `clamp_focus`, `clamp_elevation`, `clamp_height`.
  `clamp_focus` is the controlled XZ clamp; the derived eye position is height-clamped only.
- **Fallback used meanwhile:** implemented in P0.2 and covered by `tests/test_scene.gd`.
- **Blocks:** nothing
- **Blast radius:** none (additive). Wave 1 lane roots read `WorldRefs.current`.
- **Startup note:** P0.2 has no late-bound services, so Main intentionally has no ServiceLocator
  call; Wave 1 lane roots self-register in `_ready()`. The prompt's "register services" step lands
  with the first real service.

### CR-007 — Camera XZ clamp applies to the pan target, not the derived eye
- **Requested by:** lane C/I (P0.2)
- **Status:** open
- **Why:** skills/11 §2 says "clamp the camera's XZ to the district bounds + 40 m". Enforcing that on
  the derived eye at 25° pitch / 350 m elevation would have to collapse a ~750 m offset into 240 m,
  forcing a near-top-down view whenever the player pans to the district edge and breaking the
  specified pitch range. The player-facing intent — never lose the block — is met by clamping the
  pan target (focus).
- **Proposed signature:** no signature change; clarify the skill/contract to say the pan target is
  clamped to ±240 m and the derived eye is only height-clamped to terrain + 3 m. It may sit outside
  the district at shallow pitch while still looking at a point inside it.
- **Fallback used meanwhile:** `RTSCamera3D.clamp_focus()` + `clamp_height()`; `tests/test_scene.gd`
  asserts the focus bounds, the 10..350 m elevation band, the 25..80° pitch band and terrain
  clearance. The shallow max-zoom case is asserted explicitly.
- **Blocks:** nothing
- **Blast radius:** camera only.

### CR-008 — `GameState` has no vitals fields for the P0.4 pip meters
- **Requested by:** lane H (P0.4)
- **Status:** open
- **Why:** P0.4 item 4 binds five `PipMeter`s to "GameState stub values", but `core/GameState.gd`
  owns no vitals (happiness, safety, education, environment, water). `core/` belongs to the
  integrator and the HUD must not invent state there.
- **Proposed signature:** `GameState.vitals: Dictionary` (id -> float 0..1),
  `set_vital(id: StringName, value: float) -> void`, `get_vital(id: StringName) -> float`, plus a
  `vitals_changed` signal on EventBus. Keys: `happiness`, `safety`, `education`, `environment`,
  `water`.
- **Fallback used meanwhile:** `ui/chrome/vitals_module.gd` owns the five stub values and exposes
  `set_vitals(values: Array)`; treasury and date/time are real (`EconomyManager` / `GameClock`).
- **Blocks:** nothing; P4.3's parcel rollups will replace the stubs.
- **Blast radius:** lane H (VitalsModule read path) when accepted; no other lane today.

### CR-009 — "Faces up" was the right-hand normal; Godot's front face is the opposite
- **Requested by:** integrator (Wave 0 audit)
- **Status:** open
- **Why:** skills 02/03/04 and `Geom2D` defined "faces up" as `(b-a).cross(c-a).y > 0`. Godot draws
  the front face when vertices run clockwise as seen by the viewer (face normal
  `Plane(a, b, c).normal == (c-a).cross(b-a)`), so every surface built to that rule was culled from
  above. Verified on 4.8-beta3: `PlaneMesh` has right-hand `cross.y = -4`; `Geom2D.triangulate()` fed
  to `SurfaceTool.generate_normals()` produced `(0, -1, 0)`. The P0.1 tests asserted the wrong sign.
- **Proposed signature:** no frozen signature changes; `triangulate`/`ensure_upward`/`upward_indices`
  now produce Godot-up triangles. Additive: `static func faces_up(a: Vector3, b: Vector3, c: Vector3)
  -> bool` and `static func face_normal_y(a: Vector3, b: Vector3, c: Vector3) -> float` on `Geom2D`,
  the single winding test every lane's first-triangle assert must use.
- **Fallback used meanwhile:** fixed in core with an engine cross-check test (`SurfaceTool`
  normals) so the sign can never silently flip again; skills 02 §2, 03, 04 §2, 10 updated.
- **Blocks:** nothing (fixed before Wave 1)
- **Blast radius:** none today; lanes T, R, Z, B use `faces_up()` from Wave 1 on.

### CR-010 — Frontage needs the road edge's half-width and sidewalk width
- **Requested by:** lane Z (P1.3)
- **Status:** open
- **Why:** `ParcelTool` builds a frontage lot from `RoadService.query_edges_in_rect()`, whose frozen
  edge dict is `{segment_id, a, b, side}`. Two numbers are missing: the curb→centreline width, which
  the tool needs to subtract the asphalt from a marquee (skills/04 §3: "a parcel must not sit on the
  asphalt"), and the profile's sidewalk width, which skills/04 §3 makes the source of the frontage
  setback. The Wave 0 stub returns no edges at all, so the frozen dict is currently the only shape
  lane Z can see.
- **Proposed signature:** additive keys on the same dictionary — `"half_width": float`
  (curb→centreline, metres) and `"sidewalk_width": float`. No existing key changes or is removed;
  a caller that ignores the new keys behaves exactly as today. `side` keeps its frozen meaning and
  is now pinned in writing: `+1` means the edge runs on the left of `a → b`, so the asphalt is the
  half-section on the `-n` side; `-1` is the mirror.
- **Fallback used meanwhile:** `ZoneGeom.road_band(a, b, width, side)` cuts the half-section on the
  road side of the edge when `half_width` is present (or the segment resource exposes
  `get_total_width()`). Without a width nothing is cut, and the frontage setback is the tool's slider
  alone. Both paths are tested with a fake road service.
- **Blocks:** nothing.
- **Blast radius:** lane R publishes two extra keys; lane Z reads them. No signature change, no other
  lane's call site moves.
- **Update (lane Z, P1.3 follow-up):** the frontage setback is now the published `sidewalk_width`
  when the edge carries one, otherwise the slider — replacement, not addition. `skills/04 §3`'s
  "plus the tool's extra setback slider" describes the old rule and wants a doc touch.

### CR-011 — `ToolOption` has no `enabled` flag, so a dependent option cannot be disabled
- **Requested by:** lane R (P1.2)
- **Status:** open
- **Why:** skills/03 §7 says `median_width` is "disabled unless a median is selected", but
  `data/ToolOption.gd` (lane C) has no field a bar can use to grey an option out. The tool clamps
  the value instead, so the number is inert rather than visually disabled — the player sees an
  editable width that does nothing while the median is `None`.
- **Proposed signature:** additive `@export var enabled: bool = true` on `ToolOption`; the bar
  renders a disabled control when false and refuses `set_option` for it.
- **Fallback used meanwhile:** `RoadTool.set_option(&"median_width", …)` clamps to 0 when
  `median_type == None`, and `Median` selections raise `median_width` to the type's floor (0.4 / 1.5 /
  2.5 m) so the value shown is always the value used.
- **Blocks:** nothing; a cosmetic gap in the options bar.
- **Blast radius:** lane I/H (P2.1's `ToolOptionsBar`) when accepted; every existing `ToolOption`
  keeps working because the field defaults to true.
- **Not CR-010:** the road-edge keys (`half_width`, `sidewalk_width` from
  `query_edges_in_rect()`) are CR-010. A code comment that says "CR-011" about `sidewalk_width` is
  a stale id; this entry is the tool-option flag only.

### CR-013 — `RoadService` cannot name the profile library the HUD must offer
- **Requested by:** lane H (P1.5)
- **Status:** open
- **Why:** the road-profile sheet must offer every profile the tool can draw — the six
  built-ins plus anything saved under `user://profiles/` — labelled with the library's own
  `display_name`. The frozen facade exposes segments only, so the HUD reaches the library by
  walking from `RoadService.get_network()` up to the road lane root and reading its `library`
  member. That works, but it is a scene-tree assumption in `ui/`: re-parent the network or
  rename the member and the sheet silently loses its chips. It also means the HUD cannot be
  given a library by anything other than RoadRoot.
- **Proposed signature:** `func get_profiles() -> Array[RoadProfile]` — the list
  `RoadProfileLibrary.get_profiles()` returns, `[]` when no road root is set (the facade's
  existing empty-answer rule). Alternative if the facade should stay a thin graph reader:
  `func get_profile_library() -> RoadProfileLibrary`, `null` with no root.
- **Fallback used meanwhile:** `ui/world_read.gd` asks `RoadService.get_profiles()` /
  `get_profile_library()` first (duck-typed, so it starts working the day either lands),
  then walks the network's ancestors for a `library` member, depth-bounded. `ConfigSchemas`
  keeps no id or label list at all: chips are the catalogue, or nothing when there is no
  library.
- **Blocks:** nothing; the fallback is live and tested against the real `RoadRoot`.
- **Blast radius:** lane R adds one method; no existing call site moves.

### CR-014 — `query_edges_in_rect()` publishes one sidewalk width for both curbs
- **Requested by:** lane Z (P1.3)
- **Status:** open
- **Why:** CR-010 publishes `sidewalk_width` on every edge, but the producer computes it once per
  segment (`profile.get_sidewalk_width()` = `max(sidewalk_l, sidewalk_r)`) and puts the same number
  on the `+1` and `-1` curb edges. Now that the frontage setback *is* the published width (P1.3
  follow-up), an asymmetric street — 6 m sidewalk on one side, 0 on the other — sets every lot back
  6 m on the no-sidewalk side too: a dead strip where the lot should abut the curb. A lane-less
  path is the same bug from the other end: its "sidewalk width" is half the ribbon, so the setback
  lands on the path's centreline instead of its edge.
- **Proposed signature:** unchanged dictionary; only the value becomes per-edge —
  `sidewalk_width` is the sidewalk width on *that* curb (`sidewalk_r` for `side +1`,
  `sidewalk_l` for `side -1`, 0 where the profile has no sidewalk on that side). For lane-less
  ribbons (WALKWAY/BIKE) publish 0 for setback purposes, or the half-width of that side's band if
  the curb is meant to be the ribbon edge.
- **Fallback used meanwhile:** lane Z uses whatever the edge publishes, then the segment's
  `get_sidewalk_width()`, then the tool's setback slider when neither answers. It cannot correct a
  value that is published but wrong for the side.
- **Blocks:** nothing; the setback is correct on symmetric streets, which is every default profile.
- **Blast radius:** lane Z reads the number; no signature change, and any other consumer of the key
  gets a more accurate value.

---

## Resolved

### CR-012 — `TerrainService` has no grading hooks for placed buildings
- **Requested by:** lane B (P1.4)
- **Status:** accepted
- **Why:** skills/05 §6 has building placement level the pad and undo that levelling through
  `TerrainService.apply_grading`/`undo_grading`, but the frozen facade (§5) has no such methods.
  `TerrainCanvas.set_height_region` exists, yet lane B may not write in `systems/terrain/` and the
  facade is the only sanctioned seam. Without the hooks a shell on a slope is priced for earthworks
  but never levelled, and its undo cannot restore the pre-placement heightmap.
- **Proposed signature:** `func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant`
  returning an opaque token (a byte snapshot of the touched region), and
  `func undo_grading(token: Variant) -> void` on `TerrainService`. Sampling stays on
  `SitePrepCalculator`'s 0.5 m cell-centre lattice so the billed volume and the moved volume agree.
- **Fallback used meanwhile:** `PlaceBuildingCommand` guards both calls with `has_method`, so a facade
  without them still places on flat ground; `BuildingSitePrep` keeps quoting grading and demolition.
- **Blocks:** nothing; lane T landed the hooks.
- **Blast radius:** lane T adds two methods; lane B's call sites are already written and need no
  change when they appear.
- **Resolution:** Accepted and shipped (lane T, 2026-12-08): `TerrainService.apply_grading()`/
  `undo_grading()` now ship with an exact byte-snapshot undo. `PlaceBuildingCommand` levels the pad on execute and restores it on undo with
  no call-site change; `test_place_command_levels_and_restores_the_pad` asserts both facade calls.
  The windowed acceptance ran with the hooks live: three two-storey gable shells on a sculpted slope
  quoted 22,338 / 18,474 / 14,439 cents of grading, and undoing the third refunded exactly its
  charge. Grading now levels every heightmap pixel that feeds each billed 0.5 m sample, and
  `BuildingSitePrep` narrows the target to the heightmap's float32 storage, so the billed and
  moved volumes are identical on the billed lattice (`test_grading_billed_and_moved_volumes_agree`).
  The sampling step is single-owner in `SitePrepCalculator.grading_step`, used by both
  `BuildingSitePrep` and `apply_grading`; an oversized site scales both together. The placer
  refuses a pad inside the halo's one-pixel band, so a neighbour's grading cannot move it.

### CR-015 — The HUD had no way to activate a lane tool (Lots was reachable only by a raw key)
- **Requested by:** lane Z (P1.3)
- **Status:** accepted — the Build sheet has a Lots entry (see Resolution below); P2.1's tool rail
  will supersede it.
- **Why:** `ToolService.activate_tool()` exists, but nothing under `ui/` calls it and there is no
  tool rail: `TerrainRoot` arms its brush at startup, `RoadRoot` only under `--demo-roads`, and the
  Build flyout's "Lot tools" tile opens a config sheet rather than a tool. P1.3 made the Lots tool
  fully pointer- and selection-capable, but until P2.1's toolbar exists the only way in is `L`: a raw
  key that is not in the input map and that nothing on screen advertises.
- **Proposed signature:** none (UI work). A "Lots" entry in P2.1's tool rail, or on the Build sheet,
  that calls `ToolService.activate_tool(<ParcelTool>)`. `ParcelTool` already exposes the metadata
  such a tile needs (`display_name` "Lots", `icon_name` "ti-square").
- **Fallback used meanwhile:** `ParcelRoot._select_lot_tool()` on `L`, gated to Build mode and to a
  missing `&"interaction"` service, documented in `ParcelRoot` as P2.1's to replace.
- **Blocks:** nothing; discoverability only. Keyboard use is complete today.
- **Blast radius:** none; no signature change, no existing behaviour altered.
- **Resolution (lane Z, Build sheet):** `FlyoutContent` gained a `Lots` tile whose row carries
  `action: &"tool:parcel"` (`TOOL_ACTION_PREFIX` + `tool_action_id(tool.tool_id)`, so the id is
  derivable from any `ToolBase`); `FlyoutDrawer._on_tile_pressed` emits a tile's `action` when it
  has no schema; `HUDRoot._on_flyout_action` forwards any `tool:` id to
  `EventBus.action_requested` and closes the sheet; `ParcelRoot` listens for `&"tool:parcel"`
  (`ParcelRoot.TOOL_ACTION`) and arms its tool through `_arm_lot_tool()`, the same function the `L`
  key uses, so the Build-mode gate is one place. No new signal, no frozen signature touched, and
  neither lane imports the other: the id is a string on the bus.
- **Still open for P2.1:** the tile is a Build-sheet entry, not a persistent tool rail; when the rail
  lands it should reuse `tool_action_id()` and `EventBus.action_requested` rather than a new channel.
