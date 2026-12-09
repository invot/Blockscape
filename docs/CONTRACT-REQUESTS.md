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
  `SaveService.has_provider/get_provider/get_provider_ids/get_last_migrations`;
  `Ids.snapshot/restore` (put the process-wide counters back, for test isolation);
  `Geom2D.upward_indices`;
  `ServiceLocator.unregister(key, service = null)` (the optional second argument guards against a
  stale `_exit_tree()` removing a newer service; one-argument calls stay valid).
- **Fallback used meanwhile:** all implemented in P0.1 and covered by tests; no frozen signature is
  renamed or re-signed (the ServiceLocator argument is optional and source-compatible).
  **P2.2 fix adds two more, both additive:** `SaveService.get_last_migrations()` is the observable
  side of the per-provider version check (which section went from which version to which), and
  `Ids.snapshot()`/`Ids.restore()` let a test file put the static counters back exactly as it found
  them. No call site changes. The check's upgrade seam is duck-typed on the provider
  (`migrate_state(from_version: int, section: Dictionary) -> Dictionary`), so a lane that bumps a
  provider's version owns its step in its own file and the facade never reads a section's keys. No
  provider implements it today, so an older section passes through identity plus a warning.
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
- **Status:** accepted
- **Why:** P0.1 needs one version constant now; P2.2 introduces `data/SaveGame.gd`, which is the
  natural owner of the save-format version.
- **Proposed signature:** move the constant to `SaveGame` and have `SaveService` read it.
- **Fallback used meanwhile:** `SaveService.SAVE_VERSION = 1`, unused by the stubs.
- **Blocks:** nothing
- **Blast radius:** lane C (P2.2) only
- **Resolution (lane C, P2.2):** `data/SaveGame.gd` now owns `CURRENT_SAVE_VERSION = 2`, and
  `SaveService.SAVE_VERSION` is `const SAVE_VERSION := SaveGame.CURRENT_SAVE_VERSION` — the facade
  reads the data class, so the two cannot drift. v1 is the P0.1 shape (sections only); v2 adds the
  district header, `absent` and `provider_versions`, and `core/save/SaveMigration.gd` upgrades a v1
  file in memory on load.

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

### CR-016 — Settings > Game cards should reach SaveService by signal, not by autoload call
- **Requested by:** lane C (P2.2)
- **Status:** open
- **Why:** P2.2 item 5 says the four Settings > Game cards are wired "through a signal, never by
  importing SaveService into a widget", but `ui/HUDRoot.gd::_on_flyout_action()` calls
  `SaveService.save_to()` / `load_from()` directly and answers the quit cards with a local toast.
  Lane C may not edit `ui/`, so the card behaviour and the widget that triggers it live in two
  places: a second save button added anywhere under `ui/` would have to copy the toasts and the
  error mapping.
- **Proposed signature:** no frozen signature change. `HUDRoot._on_flyout_action()` forwards
  `&"save"`, `&"load"`, `&"quit_menu"` and `&"quit_desktop"` to `EventBus.action_requested`
  (as it already does for `tool:` and `launch:` ids) and shows the toast from
  `EventBus.save_completed`; SaveService's bus handler and `request_game_action()` already exist
  and answer `false` for the two quit ids until the P5.x menu scene lands.
- **Fallback used meanwhile:** SaveService handles all four ids on `EventBus.action_requested`
  through `request_game_action()`, so a forwarding HUD needs no service change. The current HUD
  path calls the same methods, so saving and loading already work from the cards.
- **Blocks:** nothing functional; the quit cards still show "Quitting is not available yet".
- **Blast radius:** lane H (`ui/HUDRoot.gd` only). `tests/test_hud_binding.gd` was updated by P2.2 to
  expect the real save/load toasts.
- **HUD follow-up after the P2.2 fix (lane C):** `GameState.load_state()` now emits
  `ui_mode_changed` only when the mode really changes, so a Load in the mode the save was written in
  no longer rebuilds the drawer. A load that restores parcels, roads or buildings still emits
  `parcel_changed` / `road_network_changed`, and `HUDRoot._refresh_flyout()` rebuilds the open drawer
  synchronously, which frees the pressed Settings card. Deferring that refresh (`call_deferred`)
  while a flyout control's signal is on the stack is the remaining HUD half; lane C may not edit
  `ui/`, so it belongs to lane H.

### CR-019 — `OverlayService` cannot list its registered providers
- **Requested by:** lane H (P2.3)
- **Status:** open
- **Why:** the Data picker and the map legend must show every provider the service holds. The
  registry is private and `get_active()` names only what is switched on, so a provider registered
  under an id the HUD does not know cannot be shown or toggled — the picker would silently omit it
  and no test could tell "no provider" from "provider the HUD cannot see". `SaveService` already
  exposes `get_provider_ids()` (CR-003) for exactly this reason.
- **Proposed signature:** `func get_provider_ids() -> Array[StringName]` — every currently valid
  provider id, sorted by id; `[]` when none are registered.
- **Fallback used meanwhile:** `ui/overlays/overlay_catalog.gd` holds the seven ids 0.1/0.2 knows
  (the six metric fields plus zoning) and probes each with `has_provider()`. A Wave-3 lane that
  registers a new id adds one catalogue row; the picker and the UtilityBar then see it with no other
  code change.
- **Blocks:** nothing; every overlay id in the 0.2 plan has a row.
- **Blast radius:** none (additive). When it lands, `OverlayCatalog.picker_ids()` becomes
  `get_provider_ids()` plus the six mock labels, and the 2 Hz signature poll can go.
- **Update (lane H, P2.3 fix):** the HUD also depends on three `OverlayService` methods that
  contract §5c does not freeze: `has_provider(id)`, `get_provider(id)` and `get_group(id)`, called
  from `ui/overlays/overlay_catalog.gd`, `ui/chrome/utility_bar.gd` and
  `ui/overlays/overlay_legend_chip.gd`. They ship today (P0.1) and nothing is broken, but a lane-C
  trim to the documented §5c surface would break the picker, the strip and the legend at their call
  sites. Freeze all three in §5c next to `get_provider_ids()`. No call site moves; the blast radius
  is the docs plus lane C's existing implementation.

### CR-020 — `RoadSegment` does not implement the inspectable contract
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** skills/11 §3 makes a road the third tier of the one pick pipeline, and the HUD inspector renders whatever `SelectionService` stores. `SelectionService` stores only objects that answer `get_inspect_rows()` (contract §7), but lane R's `data/RoadSegment.gd` implements none of the four inspect methods, so a clicked road is rejected and no road inspector can ever open. Lane I may not edit `data/RoadSegment.gd`.
- **Proposed signature:** add `get_inspect_kind() -> StringName` (`&"road"`), `get_inspect_title() -> String`, `get_inspect_rows() -> Array[Dictionary]`, `get_inspect_actions() -> Array[Dictionary]` to `RoadSegment` (or to `RoadService` as a per-id card factory). No frozen name changes.
- **Fallback used meanwhile:** lane I's `systems/interaction/RoadInspectTarget.gd` wraps the segment in a read-only Resource that implements the four methods from the segment's own profile and length, and `InteractionController.pick()` returns the wrapper. Actions are empty, so no dead bulldoze button appears.
- **Blocks:** nothing; the road inspector works through the wrapper today.
- **Blast radius:** lane R adds four methods; lane I can drop the wrapper afterwards. No call site moves.

### CR-021 — No lane-neutral quote for a lot's erase refund
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** skills/11 §7 wants a refund preview from `get_cost_preview()` that matches what the command charges or refunds. `ParcelRoot` erases lots with `ZoneCommand.erase()`, whose refund comes from lane Z's fee table (`ZoneCommand.quote_fee_cents`). Lane I's Demolish tool may not import lane Z's command, and `ParcelManager`/`ZoneParcel` publish no quote, so the tool cannot show the number the erase will refund.
- **Proposed signature:** `func quote_erase_refund_cents(parcel: ZoneParcel) -> int` on `ParcelManager` (owner: lane Z), returning exactly `ZoneCommand.quote_fee_cents(zone, area)`. Read-only, additive.
- **Fallback used meanwhile:** the Demolish preview shows the lot's title and area and the row "Lot fee refunded by the lot tool" with `cents = 0`; the real refund still happens inside `ZoneCommand.erase()` and its undo is exact. Tested as the degraded path.
- **Blocks:** nothing; only the number on the preview row is missing.
- **Blast radius:** lane Z adds one method; lane I's `DemolishTool.get_cost_preview()` reads it duck-typed once it exists.

### CR-022 — An eyedropper clip cannot arm another lane's tool
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** skills/11 §9 asks the Eyedropper to clone a profile/material/blueprint from the pick. The clone is produced by the owner's own copy API (`BuildingBlueprint.duplicate_blueprint()`, `RoadProfile.copy()`), but *using* it means arming `PlaceBuildingTool` with that blueprint or `RoadTool` with that profile, and lane I may not import or construct another lane's tool. There is no bus action that carries a copied profile or blueprint into a lane's tool.
- **Proposed signature:** an `EventBus` intent that already exists can carry it: each owner handles `EventBus.action_requested(&"adopt_clip", clip)` where `clip` is `{kind, clone}` — lane B arms `PlaceBuildingTool` with a cloned blueprint, lane R sets `RoadTool.draft` to a cloned profile. No frozen signal changes; both lanes already listen on `action_requested`.
- **Fallback used meanwhile:** `EyedropperTool` stores the clone, exposes it through `get_clip()`, emits `action_requested(&"eyedropper_copy", target)` for a future owner, and adopts a prop clip straight into lane I's `PropTool`. Building, road and lot clips are copied but not armed.
- **Blocks:** nothing; the clone and the copy are complete, only the hand-off to another lane's tool is missing.
- **Blast radius:** lanes B and R add one action each; lane I's emit already exists.

### CR-024 — One Bulldoze gesture is one undo entry only for props
- **Requested by:** lane I (P2.1 fix)
- **Status:** open
- **Why:** skills/11 §5 and P2.1 item 5 want one command per gesture, so one Ctrl+Z reverses a whole Bulldoze drag or marquee. Props are lane I's own `RemovePropCommand`, and `DemolishGestureCommand` now commits every prop a gesture removes as one composite. A road, building or lot is removed by its owner's command (`RemoveRoadCommand`, `DemolishBuildingCommand`, `ZoneCommand.erase`), which lane I may neither import nor construct. A composite cannot commit them either: `CommandStack` rejects a re-entrant `commit()` from inside `execute()` (`push_error`, contract §4 rule 4). Those targets therefore still leave one undo entry each.
- **Proposed signature:** one of two additive changes — (a) `CommandStack.begin_group(label: StringName) -> void` / `end_group() -> void` (lane C), so an owner-side command commits into the open group; or (b) `EventBus.action_requested(&"demolish_batch", targets)`, answered by each owner with a single composite of its own commands. Neither changes a frozen name.
- **Fallback used meanwhile:** props are grouped inside lane I and tested (a drag over three props is one undo entry). Roads, buildings and lots keep the per-object behaviour, stated in `DemolishTool`'s header and in the P2.1 fix report.
- **Blocks:** nothing; only the undo granularity of a multi-target road/building/lot bulldoze.
- **Blast radius:** (a) core only, plus any lane that opens a group; (b) lanes R, B and Z add one action handler each; lane I's emit site is one line.

### CR-027 — `ToolBase.get_cost_preview()` does not define `valid` / `reason`
- **Renumbered by:** lane U (P3.1), from a duplicate `CR-026`; the id `CR-026` is the
  Wave 3 lane-root request that `Main.gd`, `skills/01` and the Wave 3 roots cite.
- **Requested by:** lane I (P2.1 fix)
- **Status:** open
- **Why:** the options bar now tints a total red when the active tool reports `"valid": false` and prints `"reason"` under the rows, so a refused-looking spot is visible before the click. Both keys are a lane-I de-facto convention: contract §6's `get_cost_preview()` names only `items` and `total_cents`, so a tool that omits `valid` (RoadTool, ParcelTool and PlaceBuildingTool today) is treated as valid and can show a green total at a spot its own `commit()` will refuse — the exact bug this round removed for Detailing.
- **Proposed signature:** document two optional keys on the frozen `get_cost_preview()`: `"valid": bool` (default true when absent) and `"reason": String` (empty when valid). No name change; a tool that sets neither behaves exactly as today.
- **Fallback used meanwhile:** the bar defaults `valid` to true and `reason` to empty; `PropTool` and `DemolishTool` set both.
- **Blocks:** nothing; only the honesty of other lanes' totals at an invalid spot.
- **Blast radius:** lane C documents the keys in contract §6 and `ToolBase`; lanes R, Z and B set them where their own preview can be invalid (road off the ground, lot overlap, building collision).

### CR-023 — The Detailing tile opens a config sheet, not the Detailing tool
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** P2.1's product outcome is that the Detailing tab fills `PropRoot` with benches, bins, lamps and trees. The tool exists and arms from `EventBus.action_requested(&"tool:prop")`, but the only Detailing entry in the live UI is `_tile(&"detailing", ..., ConfigSchemas.detailing())` in `ui/flyout/flyout_content.gd:116` — it opens the shared config sheet whose `props`/`density`/`spacing` fields are not wired to any tool, so a player can never place a prop. Lane I may not edit the HUD lane's flyout.
- **Proposed change:** one line in lane H: replace that `_tile(&"detailing", "Detailing", &"ti-plant-2", ConfigSchemas.detailing())` with `_tool_tile(&"detailing", "Detailing", &"ti-plant-2", &"prop", "Place street furniture and planting")`, which the flyout already supports for Lots and Bulldoze. No frozen signature changes.
- **Fallback used meanwhile:** the prop tool is fully implemented and reachable through the bus (tested), and the Detailing sheet still opens. `ConfigSchemas.detailing()`'s chips use `lamp` where the catalogue uses `streetlamp`; a follow-up could map them.
- **Blocks:** the playable path to requirement 7; everything else about props is done.
- **Blast radius:** lane H edits one tile; lane I needs no change.

---

### CR-025 — `ToolService.get_active_tool()` raises when its slot holds a freed tool
- **Requested by:** lane B (P2.4 fix)
- **Status:** open
- **Why:** a test (or any caller) that frees an armed `ToolBase` without deactivating it leaves a
  freed object in `ToolService._active`. A freed object compares equal to `null` in GDScript, so both
  existing guards skip the slot: `deactivate()` returns early on `_active == null`, and
  `get_active_tool()` skips `_active != null and not is_instance_valid(_active)`. Returning the stale
  object through the typed `-> ToolBase` then raises "Trying to cast a freed object" at the caller,
  nothing clears the slot, and every later `get_active_tool()` in the same process fails. In the
  suite this aborted two test methods before any assertion ran, so the file stayed green with the
  behaviour it checks removed.
- **Proposed signature:** no signature change. Make both guards use `is_instance_valid()` alone
  (`if not is_instance_valid(_active): _active = null`), so `deactivate()` also clears a stale slot.
  Additive and source-compatible.
- **Fallback used meanwhile:** `tests/test_building_math.gd::_armed_placement_tool()` reads
  `ToolService._active` as a `Variant` and checks `is_instance_valid()` before the cast, so the
  relocate tests report a failed assertion instead of aborting the method.
- **Blocks:** nothing in 0.1; the trap is in the shared test process, not in play.
- **Blast radius:** core only (one guard in one function); no call site moves.

### CR-028 — `MetricsService` has no way to receive traffic congestion
- **Requested by:** lane V (P3.3)
- **Status:** open
- **Why:** P3.3 item 5 must feed congestion into `MetricsService` (P3.2) through
  `ServiceLocator`, and P3.2's prompt keeps that surface to contract §5c exactly: `sample_*`,
  `get_field`, `get_cell_size`, `get_revision`, `recompute_dirty`, `set_sentiment`,
  `get_sentiment`. None of them accepts a congestion input, yet the pollution model is
  specified to read "industry + congestion", so its traffic term has no producer. Importing
  the metrics lane is forbidden, and an overlay is not a model input.
- **Proposed signature:** `func set_congestion(segment_id: StringName, saturation: float) -> void`
  — vehicles per hour divided by capacity for one road segment, 0..∞. Called at 1 Hz and on
  every road rebuild; the service folds it into the pollution field before the next
  `recompute_dirty()`.
- **Fallback used meanwhile:** `MobilityRoot._publish_metrics()` looks the service up by key
  and calls `set_congestion` only when `has_method()` answers true. With no such method the
  feed is skipped silently and the traffic data stays in `TrafficSim`, where
  `MobilityService.get_edge_speed()` and the `&"traffic"` overlay already read it. No import
  of the metrics lane, no edit to it.
- **Blocks:** nothing; the pollution model loses one input until both halves meet.
- **Blast radius:** lane M adds one method and reads one number per segment; no existing call
  site moves.
- **Update (lane M, P3.2 fix, 2026-12-09):** the receiver side now ships —
  `MetricsService.set_congestion()` stores a segment's saturation, marks that segment's
  neighbourhood dirty and skips a republish within 0.002; `MetricModels` uses the live value for
  the pollution road term when it has one, and the static class + lane + km/h + building proxy
  when it does not. Lane V's `MobilityRoot._publish_metrics()` already calls it when present, so
  the feed is live. The integrator can mark this accepted and add the signature to contract §5c
  at the version bump.

### CR-033 — `EconomyManager` can only overwrite the hourly cash-flow figure
- **Requested by:** lane U (P3.1 fix)
- **Status:** open
- **Why:** the HUD's monthly figure (`ui/vitals/vitals_module.gd:87`) reads
  `EconomyManager.get_hourly_cashflow_cents()`, and P3.1's acceptance requires the utility import
  fee to show up there. `EconomyManager` exposes only `set_hourly_cashflow(cents)` — a whole-value
  setter with one owner by construction. The utility lane publishes its own contribution
  (`-get_import_cost_per_hour()`) every in-game hour, so any later producer (P5.2 upkeep, income,
  taxes) overwrites it, and two producers can never add up.
- **Proposed signature:** `func add_hourly_cashflow(delta_cents: int) -> void` on `EconomyManager`,
  plus a way to reset one producer's contribution on its own (`set_hourly_cashflow_source(id:
  StringName, cents: int)`), so each system owns a named term and the published figure is their sum.
  No frozen name changes; `set_hourly_cashflow()` stays as the whole-value override for a load.
- **Also (P5.2 fix, same autoload):** freeze the municipal accrual entry point
  `func apply_budget_delta(delta_cents: int, reason: String = "") -> void`. The delta is signed:
  a negative value may take the balance below zero, because a deficit is a modelled soft-fail
  state, not a refusal. **One transaction per call:** every call posts exactly one
  `EventBus.transaction_posted` and emits one `EventBus.funds_changed` (with a zero applied delta
  while `is_infinite_funds`), so the monthly report can rely on one treasury movement per accrued
  hour. It is implemented additively in P5.2; no existing call site moves.
- **Fallback used meanwhile:** `UtilityService._publish_hourly_cashflow()` writes the whole figure
  as minus the active tie-in tariffs on every `hour_changed`, and recomputes it, so a bought or cut
  tie-in corrects the number at the next hour. With one producer the value is right; a second
  producer would clobber it.
- **Blocks:** nothing in 0.1; correctness of the figure once a second lane produces hourly cash flow.
- **Blast radius:** lane C only (one additive method); lane U's publish site changes from
  `set_hourly_cashflow` to the additive call after the CR is resolved.
- **Update (lane C, P5.2, 2026-12-09):** the additive half shipped in `core/EconomyManager.gd`:
  `add_hourly_cashflow(delta)`, `set_hourly_cashflow_source(id, cents)`,
  `get_hourly_cashflow_source(s)` and `clear_hourly_cashflow_sources()`. The published
  `hourly_cashflow_cents` is now the sum of the named sources plus one unattributed term that
  `set_hourly_cashflow()`/`add_hourly_cashflow()` write into; `set_hourly_cashflow()` keeps its exact
  old behaviour when no source exists. Two additive save keys (`cashflow_unattributed_cents`,
  `cashflow_sources`) keep a v1 section loading as one unattributed term. `EconomyService` publishes
  `&"economy"` every hour, so it and lane U's whole-value write now add up instead of clobbering each
  other, and lane U needs no edit. The integrator can mark this accepted and add the signatures to
  contract §2 at the version bump.

### CR-032 — Two owners register the `&"traffic"` overlay id
- **Requested by:** lane V (P3.3 fix, B4)
- **Status:** open
- **Why:** `systems/metrics/MetricsRoot.gd` registers `MetricConfig.TRAFFIC` (`&"traffic"`) from
  `MetricConfig.overlay_specs()`, and `systems/mobility/MobilityRoot.gd` registers
  `TrafficOverlayProvider` under the same id. `OverlayService` keeps one provider per id, so the
  winner is whichever root's `_ready()` runs last: today `scenes/Main.gd` installs metrics before
  mobility, but one reorder of that list silently swaps the Data -> Traffic chip from the mobility
  speed map to lane M's congestion field. Two registrations for one id is the bug, not the order.
- **Proposed signature:** none (registration ownership). Lane M drops `MetricConfig.TRAFFIC` from
  `overlay_specs()` or renames its overlay id (e.g. `&"congestion"`); the metric field itself and
  `MetricsService.get_field(&"traffic")` stay as they are.
- **Fallback used meanwhile:** mobility claims the id explicitly. `MobilityRoot._claim_overlay_id()`
  unregisters any provider already holding `&"traffic"`, then registers
  `TrafficOverlayProvider`, so the outcome does not depend on install order; the displaced provider
  is handed back when the root leaves. Covered by
  `tests/test_mobility.gd::test_mobility_root_registers_and_unregisters_the_service`.
- **Blocks:** nothing; the collision mislabels one overlay chip.
- **Blast radius:** lane M (one `overlay_specs()` entry); any HUD catalogue that lists `&"traffic"`
  from the metric specs follows that change.
- **Update (lane M, P3.2 fix, 2026-12-09):** the lane M half has landed — `MetricConfig.overlay_specs()`
  no longer lists `traffic` (five specs: noise, pollution, safety, education, land value), and the
  metric field plus `get_field(&"traffic")` stay as this request proposed. Only lane V registers the
  id now, so `MobilityRoot._claim_overlay_id()` is redundant but harmless. `tests/test_mobility.gd:501`
  still cites the pre-renumber `CR-031`; see that entry under Resolved.

### CR-041 — `EconomyService` needs the `&"economy"` key and a frozen report shape
- **Requested by:** lane C (P5.2)
- **Status:** open
- **Why:** P5.2 registers the municipal budget service as ServiceLocator `&"economy"`, which §9's
  reserved table does not name, and publishes the report object the HUD renders. Neither the key nor
  the object's keys are frozen, so a later lane would write against them by guesswork. The budget's
  save section is a different id (`&"budget"`) on purpose: `&"economy"` is the core treasury's
  section id in `SaveService.CORE_PROVIDER_PATHS`, and a lane provider under it would replace it.
- **Proposed signature:** ServiceLocator key `&"economy"` (`EconomyService`) with
  `report_ready(report)`, `insolvency_started(report)`, `get_last_report() -> Dictionary`,
  `get_current_report() -> Dictionary`, `is_insolvent() -> bool`, `get_deficit_days() -> int`,
  `get_service_level() -> float`, `take_loan(index: int) -> bool`, `get_loan_options() -> Array`.
  Report keys: `title`, `month`, `year`, `label`, `revenue_lines`, `expense_lines`,
  `revenue_cents`, `expense_cents`, `net_cents`, `opening_balance_cents`, `closing_balance_cents`,
  `deficit_days`, `insolvent`, `partial`, `hours`, `service_level`; one line is
  `{"id": StringName, "label": String, "cents": int}`.
- **Fallback used meanwhile:** shipped exactly as above; `ui/economy/MonthlyReportCard.gd` reads it
  duck-typed through ServiceLocator, and `tests/test_economy_balance.gd` pins the shape.
- **Blocks:** nothing.
- **Blast radius:** none (new names; no existing call site moves).

### CR-042 — Nothing under `ui/` mounts `ui/economy/MonthlyReportCard.tscn`
- **Requested by:** lane C (P5.2)
- **Status:** resolved (lane H, P5.4)
- **Why:** P5.2 owns `ui/economy/**` and may not edit any other `ui/` file. `HUDRoot` builds its
  optional panels itself (`InspectorCard`, `OverlayPicker`), so the report card is never added to the
  tree in the shipped game: it renders correctly and answers `EventBus.action_requested(&"economy_report")`,
  but only a harness can mount it. That leaves the monthly report and the insolvency loan offer
  unreachable for a player.
- **Proposed change (P5.2 fix):** lane H **mounts the card only** in `HUDRoot._ready()`, below the
  modal shade (`MonthlyReportCard.new()`, or the `.tscn` if the HUD prefers a scene). No
  `layout_centred()` call or loan wiring is required (the shipped HUD also re-centres on the
  visibility signal; either is harmless): the card re-centres on the HUD's rect on every open
  and after a loan refresh, connects to
  `EconomyService.insolvency_started` and opens itself with the loan offers when the soft fail
  starts, and still answers `EventBus.action_requested(&"economy_report")` for the manual report.
  The Community > Finances card can emit that id instead of only opening the stub sheet. No frozen
  signature changes.
- **Fallback used meanwhile:** `tests/test_economy_balance.gd` and the P5.2 windowed harness mount
  the scene directly, which now proves the auto-open as well; the budget loop, the report and the
  loan path are complete and headless-verified.
- **Blocks:** the playable path to the monthly report and to the 30-day soft-fail loan offer.
- **Blast radius:** lane H, one file.
- **Resolution:** lane H mounts `res://ui/economy/MonthlyReportCard.tscn` in
  `HUDRoot._build_economy_card()`, behind a `ResourceLoader.exists()` guard and below the modal
  shade. That is the whole hook, as this request asks: the card opens and centres itself on the
  HUD's rect, so both the manual `economy_report` action and the economy lane's insolvency
  auto-open land on screen with no HUD call. The player path is Data > Budget > Monthly report
  (`FlyoutContent.budget_rows()`), which sends `launch:economy_report`; the HUD strips the prefix
  and emits `EventBus.action_requested(&"economy_report")`. Pinned by
  `tests/test_hud_binding.gd::test_economy_report_is_reachable_from_the_data_sheet` and
  `::test_wave_five_lane_surfaces_mount_and_missing_scenes_fall_back`.

### CR-047 — Lane H accepts ownership of the P5.3 HUD hooks
- **Requested by:** lane H (P5.4 fix), reviewing lane C/A (P5.3)
- **Status:** resolved (lane H, P5.4)
- **Why:** P5.3 needed the HUD to own `GameSettings`/`AudioHooks` and to turn the two placeholder
  Settings cards into `config` rows, but its write list was `ui/settings/` only. It edited
  `ui/HUDRoot.gd` (+49) and `ui/flyout/flyout_content.gd` (+32/−12) directly and filed no request
  (`agent-runs/wave5/P5.3.check.md` §3). The hooks themselves are correct and stay: a node built
  in `_ready()` with a `get_*()` accessor is this root's existing pattern (the inspector, the
  overlay picker and the music player do the same), and the drawer still renders data, never a
  domain.
- **Proposed change:** no signature change. Lane H now owns `HUDRoot._build_settings()`,
  `_build_audio()`, `get_settings()`, `get_audio_hooks()` and `_on_config_applied()`, plus the
  `display` key of `FlyoutContent.current_context()` and the `config` rows in `_game_rows()`.
- **Fallback used meanwhile:** none needed; the code is in place.
- **Blocks:** nothing.
- **Blast radius:** `ui/HUDRoot.gd` and `ui/flyout/flyout_content.gd` only; `tests/test_perf.gd`
  keeps exercising the hooks through the public accessors.

### CR-043 — Nothing consumes `EconomyService.get_service_level()`
- **Requested by:** lane C (P5.2 fix)
- **Status:** open
- **Why:** the soft fail publishes 1.0 normally and 0.6 while insolvent (requested in CR-041), but no
  system multiplies its output by it. The card used to tell the player "services degrade", which
  was false: the district runs exactly as before. The P5.2 fix removed that claim from the card and
  from the insolvency toast; the number stays published for the consumer this request assigns.
- **Proposed change:** while insolvent, `UtilityService` capacity/output, `MetricsService` field
  samples and `SimService` throughput multiply by
  `ServiceLocator.get_service(&"economy").get_service_level()` (read duck-typed, `1.0` with no
  economy service). No frozen signature changes.
- **Fallback used meanwhile:** nothing consumes the number and no surface claims that it does;
  `get_service_level()` and the report's `service_level` key stay for the consumer.
- **Blocks:** the behaviour half of deliverable 3 (the soft fail is currently a message plus a loan
  offer, not a change in service output).
- **Blast radius:** lanes U, M and S1 read one number each; the economy lane needs no edit.

### CR-048 — `UtilityService.get_nodes()` is not in contract §5c
- **Requested by:** lane C (P5.2 fix)
- **Status:** open
- **Why:** `EconomyService._utility_node_count()` prices utility upkeep (5 cents per node per hour)
  from `UtilityService.get_nodes(service_id)`, which §5c does not name (`is_served`, `get_load`,
  `get_capacity`, `get_outages`, `get_parcel_status` only). The duck-typed guard is right for a
  missing service, but a rename in lane U would silently return 0 and delete §20,880 a month from
  the report while every test stayed green. P5.2 adds a fixture test with a non-empty node set, so
  the economy side of that path is now pinned; this entry pins the producer side.
- **Proposed signature:** `func get_nodes(service_id: StringName) -> Array[UtilityNode]` — insertion
  order, `[]` for an unknown service. It is already implemented in lane U; this freezes the name.
- **Fallback used meanwhile:** duck-typed `has_method("get_nodes")` + `call`; `0` nodes and no upkeep
  when the method is absent.
- **Blocks:** nothing.
- **Blast radius:** docs only; no call site moves.

### CR-049 — Freeze the reason of the hourly import-bill transaction
- **Requested by:** lane C (P5.2 fix)
- **Status:** open
- **Why:** the municipal report now books an import tariff only when the utility lane's own hourly
  transaction is observed — a refused bill is cut, not paid, so it is neither charged again nor
  reported, and report net equals the treasury movement. The economy identifies that transaction by
  `UtilityService.IMPORT_REASON` ("Utility imports"), read from the service's script constants
  without importing the lane. A rename in lane U would silently stop the tariff line.
- **Proposed signature:** `IMPORT_REASON` as a public constant on `UtilityService`, frozen next to
  the `&"utilities"` entry in §5c with the value `"Utility imports"`; the hourly bill stays one
  `EconomyManager.deduct()` per in-game hour, as P3.1 item 5 specifies.
- **Fallback used meanwhile:** `EconomyService._tariff_reason()` reads the constant off the
  registered service; the literal `"Utility imports"` is the last resort.
- **Blocks:** nothing.
- **Blast radius:** docs only; lane U already ships the constant.

## Resolved

### CR-040 — Wave 5 lanes had no lane root in `Main.LANE_ROOTS`

- **Raised by:** integrator, before Wave 5
- **Status:** resolved (integrator)
- **Change:** `scenes/Main.gd` `LANE_ROOTS` gains `res://systems/scenarios/ScenarioRoot.tscn` and
  `res://systems/economy/EconomyRoot.tscn`; `tests/test_scene.gd` and skills/01 §10 list them. P5.1 and
  P5.2 ship their roots at those paths and register their services from them.


### CR-031 — id retired in the lane U / lane V renumber
- **Requested by:** nobody; this id was claimed twice during the P3.1/P3.3 fix pass
- **Status:** superseded
- **Why:** two parallel fix passes reached for `CR-031` at the same moment — lane U's hourly
  cash-flow request and lane V's traffic-overlay ownership request. They took `CR-033` and `CR-032`
  respectively and the shared id was left without an entry, while a comment in
  `tests/test_mobility.gd:501` still cites it. `tests/test_contract_requests.gd` fails a citation
  with no entry, which is how this tombstone was found.
- **Resolution:** the id is retired, never reused. The citation is stale: lane V should drop it (or
  point it at `CR-032`) on its next pass. This entry exists so the citation resolves meanwhile, and
  so a future lane cannot take `CR-031` for a third request.

### CR-030 — `SaveService.unregister_provider()` could erase a newer provider's section

- **Requested by:** lane C (P3.4 fix), from the P3.1 check §5 B4
- **Status:** resolved (lane C)
- **Why:** `unregister_provider(id)` had no ownership check, so an old node's `_exit_tree()`
  could erase the section a newer provider had registered under the same id. The utilities
  service hit this shape: it unregistered its key unconditionally while a replacement could
  already be live. `ServiceLocator.unregister(key, service)` already guards this; the save
  registry did not.
- **Proposed signature:** additive optional owner —
  `func unregister_provider(id: StringName, owner: Node = null) -> void`. With `owner`, the id
  is erased only while it still points at that provider; without it, the id is erased as before.
- **Fallback used meanwhile:** none needed; every one-argument caller keeps its behaviour.
- **Blocks:** nothing
- **Blast radius:** core only. A lane that registers a provider may pass `self` from
  `_exit_tree()` to get the guard; no call site has to change.
- **Resolution:** shipped in `core/SaveService.gd`. Both forms are covered by
  `tests/test_save.gd::test_unregister_provider_only_removes_its_own_registration`.
- **Still to adopt:** `systems/utilities/UtilityService.gd:44` calls the one-argument form; lane U
  must pass `self` from `_exit_tree()` to get the guard. Not lane C's file; no call site breaks
  either way. `skills/01` §5b should show the optional `owner` at the wave's contract bump.

### CR-026 — Wave 3 lanes had no lane root in `Main.LANE_ROOTS`

- **Raised by:** integrator, before Wave 3
- **Status:** resolved (integrator)
- **Change:** `scenes/Main.gd` `LANE_ROOTS` gains `res://systems/utilities/UtilityRoot.tscn`,
  `res://systems/metrics/MetricsRoot.tscn` and `res://systems/mobility/MobilityRoot.tscn`;
  `tests/test_scene.gd` and skills/01 §10 list them. Each Wave 3 lane ships its root at that path and
  registers its service from it (`&"utilities"`, `&"metrics"`, `&"mobility"`).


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
- **Status:** accepted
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
  P2.1's rail supersedes this entry.

### CR-029 — The Build sheet has no Utilities tile, so the utility tool has no pointer entry
- **Requested by:** lane U (P3.1)
- **Status:** open
- **Why:** P3.1's windowed acceptance is "place a substation, connect two parcels". The tool is
  complete and arms from `EventBus.action_requested(&"tool:utility")`
  (`UtilityRoot.TOOL_ACTION`), and the generic options bar renders its modes. But nothing under
  `ui/` emits that id: the `tools_rows` array in `ui/flyout/flyout_content.gd` lists Roads,
  Buildings, Studio, Lots, Bulldoze, Lot rules and Detailing with no Utilities row, and
  `CursorToolbar.TOOLS` is a fixed Select/Sample/Demolish/Paint rail. `UtilityRoot`'s `U` fallback
  key deliberately stands down when the `&"interaction"` service exists (the same P2.1 hand-off as
  `ParcelRoot`), so in the shipped build the only way to see the layer is `--demo-utilities`.
- **Proposed signature:** none (UI work). One row in `tools_rows`:
  `_tool_tile(&"utilities", "Utilities", &"ti-bulb", &"utility", "Place sources and tie-ins, and connect lots to the grids"),`
  `_tool_tile` derives `tool:utility` from `UtilityTool.tool_id` (`&"utility"`), `FlyoutDrawer` emits
  a tile's action when it has no schema, and `HUDRoot` already forwards `tool:` ids to
  `EventBus.action_requested`. No new channel, no frozen signature, and lane U needs no edit — it
  already listens for `UtilityRoot.TOOL_ACTION`.
- **Fallback used meanwhile:** `--demo-utilities` builds a source and chained lots per service and
  arms the tool when no interaction service is installed; the bus path is covered by
  `test_tool_places_a_substation_and_connects_two_lots`.
- **Blocks:** the playable path to P3.1's windowed acceptance; nothing else.
- **Blast radius:** lane H only, one entry in one array; no behaviour outside the Build sheet.

### CR-034 — `ScenarioDef` does not exist yet, so the agent budget has no owner
- **Requested by:** lane S1 (P4.1)
- **Status:** open
- **Why:** P4.1 item 1 takes the 6 000-agent capacity from `ScenarioDef.target_agents` (ADR-007).
  `ScenarioDef` is the P5.1 scenario Resource; nothing in the tree owns that field today, and lane S1
  may not create another lane's Resource. Without a seam, the budget would be a hard-coded constant
  with no path for a scenario to override it.
- **Proposed signature:** `ScenarioDef.target_agents` as a Dictionary
  `{"visible": int, "statistical": int}` (a `Vector2i` or a plain `int` also reads), consumed by
  `SimService.configure_from_scenario(scenario: Object) -> bool`.
- **Fallback used meanwhile:** the duck-typed read; an object with no usable value returns false and
  the ADR-007 suburb defaults (800 statistical / 200 visible) stay. `SimService.configure()` is the
  direct setter, and `test_configure_from_scenario_stub` proves both the degraded and the override
  paths.
- **Blocks:** nothing. P5.1 only has to hand its scenario object to `configure_from_scenario()`.
- **Blast radius:** none; new method, no frozen signature touched.

### CR-035 — `SimService.get_table()` publishes the mutable `AgentTable` to Tier B
- **Requested by:** lane S1 (P4.1)
- **Status:** open
- **Why:** contract §5c describes SimService as "read-only accessors only", but Tier B (P4.2) drives
  up to 1 200 instances at 20 Hz from per-agent state and plan position. Copying 6 000 rows per frame
  is not viable, and one getter per field per agent would be a script call per agent per field; the
  crowd renderer projects the table the same way it would project any flat array.
- **Proposed signature:** keep `func get_table() -> AgentTable` as the system-to-system seam, and
  freeze the rule that only a system reached through `ServiceLocator` may call it; the HUD keeps
  using `get_agent_row()`, `get_inspectable()` and the per-parcel aggregates.
- **Fallback used meanwhile:** implemented as described, with the rule documented on the method. No
  widget under `ui/` was checked in that calls it (none exists yet).
- **Blocks:** nothing; P4.2 consumes it.
- **Blast radius:** none; new method, no frozen signature touched.

### CR-036 — `ServiceLocator` needs a `&"sentiment"` key for the subjective layer
- **Requested by:** lane S3 (P4.3)
- **Status:** open
- **Why:** the Citizen Card must read a citizen's top-2 causes and display name by stable
  `StringName` id, and the follow-cam action must resolve an id to a live agent. `SimService` (S1)
  owns the agent table and the score bytes but not the causes, and contract §9 reserves keys per
  service; `&"sentiment"` is not in the list. Without a key the card would have to hold an
  `AgentTable` index — exactly what contract §7 forbids.
- **Proposed signature:** add `&"sentiment"` to contract §9, owned by
  `systems/sim/sentiment/SentimentService.gd`, with the read surface
  `get_causes_for_agent(id) -> Array[Dictionary]`, `get_citizen_name(id) -> String`,
  `index_of_agent(id) -> int`, `get_parcel_rollup(index) -> Dictionary`, `start_follow(id) -> bool`,
  `stop_follow()`, `is_following()`, `get_followed_id()`, `mark_all_dirty()`.
- **Fallback used meanwhile:** `SentimentService` registers the key itself in `_ready()` and
  unregisters it in `_exit_tree()`, and every caller tolerates `null` (a missing service means
  "neutral", never an error). `tests/test_sentiment.gd` registers a fake under the same key.
- **Blocks:** nothing; the card degrades to the inspectable rows and the target title.
- **Blast radius:** contract §9 only; no existing key changes.

### CR-037 — The HUD mounts `ui/CitizenCard.tscn` for a `&"citizen"` selection
- **Requested by:** lane S3 (P4.3)
- **Status:** accepted
- **Why:** P4.3 ships the citizen surface (`ui/CitizenCard.tscn`, the only `ui/` file lane S3
  owns) with rows, opinion chips and the follow action. `HUDRoot._on_selection_changed()` always
  builds the generic `InspectorCard`, and lane S3 may not edit `ui/HUDRoot.gd`. So the dedicated
  card exists, loads and is tested, but nothing in the shipped HUD shows it. The generic card's own
  `&"follow"` action already reaches the follow cam (the id matches `AgentInspector`), so the card
  is an upgrade of the surface, not a missing feature.
- **Proposed signature:** none (lane H work). In `HUDRoot._on_selection_changed()`, when
  `target.get_inspect_kind() == &"citizen"`, instantiate `res://ui/CitizenCard.tscn` (cached once)
  instead of `InspectorCard`, call `show_target(target)` and `layout_near(...)`; keep the generic
  card for every other kind. `CitizenCard` is a self-contained `PanelContainer` with
  `show_target`, `hide_card`, `get_title_text`, `get_chip_texts`, `get_follow_button`.
- **Fallback used meanwhile:** the generic `InspectorCard` renders the same citizen rows (P4.1's
  `AgentInspector`) and its `&"follow"` action already starts the follow cam, so a player who can
  select a citizen sees the mood row and can follow them today.
- **Blocks:** only the dedicated citizen skin; no data or behaviour.
- **Blast radius:** one branch in `HUDRoot._on_selection_changed()` (lane H); the scene is already
  listed in `tests/test_architecture.gd`'s `UI_SCENE_EXCEPTIONS`.
- **Resolution (lane H, P4.4 fix):** `HUDRoot._on_selection_changed()` mounts the scene on the
  first `&"citizen"` selection, caches the one instance and hides the generic `InspectorCard`; it
  drives the card duck-typed (`show_target` / `hide_card` / `layout_near`), so `ui/` still imports
  no systems script. Every other kind keeps `InspectorCard`, and a missing or broken scene falls
  back to it (`ResourceLoader.exists` guard, `citizen_card_path` overridable for the test). Covered
  by `tests/test_inspector.gd`: mount, building keeps the generic card, both swap directions,
  missing-scene fallback, and a resize. The mounted card's action surface is narrower than the
  generic card's (it renders Follow only); CR-039 files the rest for lane S3.

### CR-038 — two writers publish the 1 Hz parcel sentiment rollup
- **Requested by:** lane S3 (P4.3)
- **Status:** resolved (lane S1, P4.1 fix, 2026-12-09; the S3 half landed in the P4.3 fix)
- **Why:** P4.1's `SimService._publish_rollups()` already writes `MetricsService.set_sentiment()` at
  1 Hz from the `sentiment` bytes. P4.3 item 4 assigns the same publish to the sentiment lane, and
  lane S3 may not edit `systems/sim/SimService.gd`. Both compute the same mean over the same
  column, so the second write is idempotent — but one key with two writers is a review smell and
  one pass over the table per second is wasted.
- **Proposed signature:** keep one writer: `SentimentService.publish_rollups()` (the lane that owns
  the score), and delete `SimService._publish_rollups()` and its `_ticks_since_rollup` counter in
  the integrator's serial pass; `SentimentService` already publishes the identical
  `{mean, count}` per parcel index from the same front buffer.
- **Fallback used meanwhile:** both publish; the values are equal by construction and
  `test_rollup_mean_equals_a_brute_force_mean` pins `MetricsService.get_sentiment(parcel)` to a
  brute-force mean over the live table.
- **Blocks:** nothing.
- **Blast radius:** one private function and one counter in lane S1, and the matching assertion in
  `tests/test_sim_tier_a.gd` (it must keep passing through the S3 publish).
- **Resolution:** shipped in lane S1's P4.1 fix. `SimService._publish_rollups()`, its
  `_ticks_since_rollup` counter and the `TICKS_PER_ROLLUP` constant are gone, so
  `SentimentService.publish_rollups()` is the only writer. `tests/test_sim_tier_a.gd::
  test_live_parcel_path_feeds_demand_and_metrics` now pins the single writer: two rollup intervals of
  `sim_tick` leave `MetricsService` untouched, while `tests/test_sentiment.gd` keeps pinning the mean
  and the count that lane S3 publishes. Lane S3's half also clears a lot that was published and then
  emptied, with one `set_sentiment(parcel, 0.0, 0)` (P4.3 check A3), so no stale mean stays on the
  metrics meter.

### CR-039 — `CitizenCard` drops the citizen's declared inspect actions
- **Requested by:** lane H (P4.4 fix)
- **Status:** open
- **Why:** CR-037 now mounts `ui/CitizenCard.tscn` for a `&"citizen"` selection, so the dedicated
  card is the surface a player gets. It renders its own Follow button and nothing else, while
  `systems/sim/tier_a/AgentInspector.get_inspect_actions()` declares `follow`, `locate_home` and
  `inspect_workplace` (skills/06 §145). Before the mount the generic card rendered all three ids;
  `locate_home` and `inspect_workplace` have no handler anywhere yet, so no working capability is
  lost today — but the P5 wiring skills/06 §145 promises would land on a card that cannot show two
  of the three. The card's script is lane S3's file, so lane H may not add the rows.
- **Proposed change:** in `CitizenCard.show_target()`, render the target's `get_inspect_actions()`
  (deduplicated by id, Follow's existing behaviour kept) instead of the hard-coded Follow only.
  Additive; no frozen signature changes.
- **Fallback used meanwhile:** the card offers Follow; every other inspectable kind keeps the
  generic `InspectorCard`, which still renders the declared ids.
- **Blocks:** nothing; both missing ids have no handler today.
- **Blast radius:** lane S3 only (`systems/sim/sentiment/CitizenCard.gd` and the card's scene).

### CR-044 — The HUD does not mount the scenario panel or add scenario lines to the overview
- **Requested by:** lane C/S (P5.1)
- **Status:** resolved (lane H, P5.4)
- **Why:** the district chip and the District Overview modal are lane H chrome (`ui/HUDRoot.gd`),
  and P5.1 may write only `ui/scenario/**`. The scenario panel, the picker and the completion modal
  therefore exist, load and are covered by `tests/test_scenarios.gd`, but the shipped HUD never shows
  them. The prompt explicitly allows one CR for this chrome hook.
- **Proposed change:** in `HUDRoot._ready()`, after `_build_music()`, instantiate
  `res://ui/scenario/ScenarioHud.tscn` when `ResourceLoader.exists()` is true and add it to the root
  (the scene is full-rect with `mouse_filter = IGNORE`, so it does not take input from the world);
  in `_on_overview_requested()`, append
  `ScenarioHud.build_overview_lines(ServiceLocator.get_service(&"scenarios"))` to the body array
  before `_modal.open()`. Two statements, no new state.
- **Fallback used meanwhile:** the service emits progress on the frozen `EventBus.objective_updated`,
  toasts each completion, loads a scenario from `--scenario=<id>` without a picker, and the scene is
  driven directly by the tests. The objective meter is therefore not visible in the shipped HUD yet.
- **Blocks:** the windowed "watch the objective tick over" proof only; no gameplay data or save.
- **Blast radius:** lane H, two small edits in `ui/HUDRoot.gd`; no other call site.
- **Resolution:** `HUDRoot._build_scenario_hud()` mounts `res://ui/scenario/ScenarioHud.tscn`
  behind the `ResourceLoader.exists()` guard, below the modal shade; the scene is full rect with
  `mouse_filter = IGNORE` and hides its panel while `&"scenarios"` is absent.
  `_on_overview_requested()` appends `ScenarioHud.build_overview_lines(ServiceLocator.get_service(&"scenarios"))`
  to its four district rows, and answers `Scenario: sandbox` when no service registers. Pinned by
  `tests/test_hud_chrome.gd::test_overview_names_the_scenario_and_its_objectives` (service present),
  `::test_chip_opens_and_closes_the_overview_modal` (sandbox) and
  `tests/test_hud_binding.gd::test_wave_five_lane_surfaces_mount_and_missing_scenes_fall_back`
  (the mount, the picker and the missing-scene guard).

### CR-045 — `TerrainService` has no heightmap write, so a scenario preset writes the canvas
- **Requested by:** lane C/S (P5.1)
- **Status:** open
- **Why:** `ScenarioDef.terrain_preset` must generate a reproducible district start (P5.1 item 5),
  but the frozen facade exposes height reads only. The service reaches the registered
  `TerrainCanvas` through the public `TerrainService.get_canvas()` and calls its documented
  `set_height_region()`, which is the same seam `TerrainService.apply_grading()` already uses. That
  works, but it is a facade bypass and the next lane that needs a preset would copy it.
- **Proposed signature:** `func apply_heightmap(values: PackedFloat32Array, resolution: int) -> bool`
  on `TerrainService`: validates the array size against the canvas resolution, writes one full-map
  region, and returns false when there is no canvas. Additive; no other frozen signature changes.
- **Fallback used meanwhile:** `apply_terrain_preset()` returns false with no canvas and writes the
  full region through `set_height_region()` when one is registered; a headless test pins the
  generator's determinism and the degraded path.
- **Blocks:** nothing; the preset already applies in a windowed build.
- **Blast radius:** lane T only (`systems/terrain/TerrainService.gd`); no call site changes.

### CR-046 — `ServiceLocator` needs a `&"scenarios"` key for the scenario service
- **Requested by:** lane C/S (P5.1)
- **Status:** open
- **Why:** the HUD panel and any chrome hook must read the active scenario and its objective rows
  without importing a systems script, and `ServiceLocator` keys are reserved in contract §9.
  `&"scenarios"` is not in that table today.
- **Proposed signature:** add `&"scenarios"` -> `ScenarioService` (`systems/scenarios/ScenarioService.gd`,
  introduced Wave 5) to the §9 table. The read surface the UI may use is `get_active_def()`,
  `get_objective_rows()`, `get_objective_count()`, `get_completed_count()`, `is_scenario_complete()`,
  `get_catalog()`, `start_scenario()`, `start_sandbox()` and `get_summary_lines()`.
- **Fallback used meanwhile:** the service registers the key itself in `_ready()` and unregisters it
  in `_exit_tree()`; every UI read is duck-typed and tolerates null, and `tests/test_scenarios.gd`
  registers a fake under the same key.
- **Blocks:** nothing.
- **Blast radius:** contract §9 only; no existing key changes.
