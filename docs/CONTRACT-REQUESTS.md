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

---

## Resolved

_None yet._
