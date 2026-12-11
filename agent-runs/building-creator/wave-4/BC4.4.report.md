## BC4.4 — Lane Z (boundaries): move and reshape drawn parcel lines

- Workspace: `D:/projects/Blockscape-creator` (codex/building-creator), accepted baseline `1750f08`.
  No commits, tags, pushes or resets; `D:/projects/Blockscape` was never written.
- Status: implementation complete. Lane gates pass. The full gate has two failures in
  `test_building_math` hip/mansard geometry, owned by the in-flight BC4.2 roof work; see §6.
- `systems/zoning/ParcelRoot.gd` is untouched (`git status` clean). The mounted `&"lot_policy"`
  key, its ownership and its unregister guard still belong to ParcelRoot.

### 1. Files

Created (all inside the grant, including UID sidecars):

| File | Lines |
|---|---|
| `systems/zoning/ParcelBoundaryEdit.gd` | 458 |
| `systems/zoning/ParcelBoundaryEdit.gd.uid` | generated |
| `tests/test_bc44_boundaries.gd` | 819 |
| `tests/test_bc44_boundaries.gd.uid` | generated |

Edited:

| File | Diff |
|---|---|
| `data/ZoneParcel.gd` | +94 |
| `systems/zoning/BuildingLotPolicy.gd` | +149 |
| `systems/zoning/ParcelManager.gd` | +145 / −2 |
| `systems/zoning/ParcelTool.gd` | +306 / −2 |

### 2. What changed

- **Tool (`ParcelTool`).** `Mode` gains `MOVE` (4) and `RESHAPE` (5); the existing 0–3 values
  stay stable. `MODE_OPTIONS` becomes Marquee, Polygon, Frontage, Erase, Move, Reshape, so the
  generic options bar renders them with zero UI edits. A click selects a lot (emits
  `selection_requested`), a drag stages a translation (Move, clamped to district/lot size) or
  a corner/edge handle (Reshape). The outline redraws live with the policy colour; release
  commits exactly one `ParcelBoundaryEdit.Command`; cancel/Esc clears the stroke and leaves
  the polygon intact; Enter commits. A pointer-up within `CLICK_DRAG_PIXELS` (4 px) is a
  select, not a write: it resets the stroke and bumps no revision, so clicking a lot never
  adds an undo entry. Press refresh, preview validity and the cost row read the staged plan,
  so the bar always shows the plan that would commit. A whole-lot drag maps to
  `ParcelBoundaryEdit.KIND_MOVE`, so its undo row says "Move lot".
- **Plan (`ParcelBoundaryEdit`).** One `RefCounted` object per drag: `prepare` snapshots the
  before/after outlines, evaluates through the policy seam, splits blocking/advisory/
  unacknowledged. `apply()` and `revert()` never touch `CommandStack`; the inner
  `Command extends EditorCommand` is the only undo wrapper, so BC5.1 can compose it without
  nesting commits. Stale guard: the first apply checks the captured revision and the exact
  before polygon; after apply/revert the exact after/before comparison is the stale test, so
  redo works. A removed lot or an old `expected_revision` returns a plan with
  `stale_target`, never a crash.
- **Policy (`BuildingLotPolicy`).** `evaluate_boundary(proposed, parcel, request)` on the
  existing `LotPolicyService` façade and as a static, returning the same result shape as
  `evaluate()`: `{ok, can_apply, strict_eligible, issues, blocking, advisory, unacknowledged,
  codes, target}`. Blocking: invalid geometry, stale target/revision, area below
  `ZoneGeom.MIN_LOT_AREA`, outside the district, road body intersection, neighbour parcel or
  neighbour building overlap. Advisory: a building left outside the lot, lost frontage, and
  the rule-driven zone/height/setback concerns. Advisories are overridable: the direct drag
  passes `allow_advisories: true`; strict callers use `can_apply()` after `acknowledge()`.
- **Persistence (`ParcelManager`, `ZoneParcel`).** `ZoneParcel` carries `locked`, `provenance`
  (`drawn`/`frontage`/`auto`/`legacy`), `building_ids` and `protected_building_ids`, with
  `assign_building`, `release_building` (the lock releases only when the last protected
  building goes), `is_locked`, `set_locked`, `set_provenance` and duplicate/inspect support.
  `ParcelManager` adds a revision counter, `apply_boundary_polygon` (no snap, byte-exact
  restore), the association/lock API and a v2 section (`save_version: 2`). A v1 row loads with
  `locked=false`, `provenance=legacy`, empty ids; a stranded protected id is dropped. The
  provider contract stays at 1 because the step is additive (a v1 reader ignores the new keys,
  a v2 reader defaults the missing ones), so no `migrate_state` hook is needed and the shared
  P6.1 migration assertion still holds.
- **Save/load and undo invariants.** `save -> load -> save` is unchanged; a moved lot keeps
  its id, zone, index, associations and every building transform. Neighbour geometry is never
  rewritten. One gesture = one `command_committed` and one undo entry.

### 3. Interface handoffs

- **`ParcelBoundaryEdit.prepare(p_manager: ParcelManager, p_parcel_id: StringName,
  proposed_polygon: PackedVector2Array, options: Dictionary = {}) -> ParcelBoundaryEdit`**
  Returns `null` only for a null/invalid manager. An invalid proposal returns a plan with
  `is_valid() == false`, so callers have one shape to inspect. Options: `kind`
  (`KIND_MOVE`/`KIND_VERTEX`/`KIND_EDGE`/`KIND_SET`), `allow_advisories` (tool drag),
  `expected_revision` (strict callers), `road_service` (tests), `rules`, `acknowledged`.
  Queries: `is_valid`, `can_apply`, `get_reason`, `get_codes`, `has_code`,
  `get_before_polygon`, `get_after_polygon`, `get_after_area`, `get_area_delta`,
  `get_acknowledged`, `is_applied`, `get_description`, `to_dict`.
- **`apply() -> bool` / `revert() -> bool`** are the BC5.1 staging primitives. Neither
  commits; both refuse when the lot is stale. **`to_command() -> EditorCommand`** returns the
  inner `Command` (name `parcel_boundary`, cost 0, `to_dict()["kind"] == "parcel_boundary"`),
  which commits nothing itself.
- **Strict gate.** `can_apply()` is `blocking.is_empty() and unacknowledged.is_empty()`.
  `acknowledge(codes)` clears named advisories only; unknown codes change nothing.
- **Policy seam.** `ServiceLocator.get_service(&"lot_policy")` is called once per plan when it
  has `evaluate_boundary`; otherwise the static is used. Exact signature:
  `evaluate_boundary(proposed_polygon: PackedVector2Array, parcel: ZoneParcel,
  request: Dictionary = {}) -> Dictionary`. Request keys: `KEY_EXPECTED_REVISION`,
  `KEY_PARCEL_REVISION`, `KEY_ROADS` (list of `{segment_id, a, b, width, side}`),
  `KEY_NEIGHBORS` (list of `{id, polygon}`), `KEY_RULES`, `KEY_ACKNOWLEDGED`, and
  `"buildings"` (list of `{id, polygon}` for the lot's own association). Result keys:
  `ok`, `can_apply`, `strict_eligible`, `issues`, `blocking`, `advisory`,
  `unacknowledged`, `codes`, `target`.
- **Building lookup** is duck-typed: `ServiceLocator &"buildings"`, `get_instance(id)` then
  `get_footprint_world()`. A missing registry means no building checks, never a hard failure.
- **`ParcelManager`** additions: `get_revision()`, `apply_boundary_polygon(id, polygon) -> bool`
  (no snap; index and revision updated; exact undo restore), `assign_building(parcel_id,
  building_id, protect = false)`, `release_building`, `set_parcel_locked`,
  `set_parcel_provenance`, `is_parcel_locked`, `get_buildings_for`, `get_parcels_for_building`.
- **`ZoneParcel`** additions: `PROVENANCE_*` constants, `locked`, `provenance`, `building_ids`,
  `protected_building_ids`, `assign_building`, `release_building`, `has_building`, `is_locked`,
  `set_locked`, `set_provenance`, `get_building_ids`, `get_protected_building_ids`,
  `duplicate_parcel`; inspect rows add Protection and Origin after the existing rows.

### 4. Tests and real results

`tests/test_bc44_boundaries.gd` has 15 tests and 230 assertions: plan move keeps
id/zone/index; tool staged move + one undo + `edit == "move"`; click selects with no undo or
revision bump; cancel intact; corner and edge reshape; invalid topology, tiny area, district,
neighbour parcel and neighbour building; road body blocking + access advisory; strict
advisory gate; stale plan/command/removed lot; association, protection and building
transforms; save/load v1 and v2 plus repair; single commit/no nested commit; policy seam
(real façade, fake, absent); ordinary Lots entry and options. The independent auditor found
the earlier zero-delta click commit and the `whole`/`move` label; both are fixed and covered
by the click and command-capture assertions above.

| Command | Result |
|---|---|
| `bash scripts/check.sh` | **exit 0** — `check: 316 scripts, 0 parse failures` |
| `bash scripts/test.sh bc44_boundaries` | **exit 0** — `230 assertions, 0 failures` |
| `bash scripts/test.sh p61_migration` | **exit 0** — `132 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **exit 0** — `573 assertions, 0 failures` |
| `bash scripts/test.sh` (full) | **exit 1** — `33,934 assertions, 2 failures` (§6) |

`test_zoning.gd` (which pins click-select, the inspect rows and the save round trip) reports
`312 assertions, 0 failures` in the same full run.

### 5. Windowed check — PASS

Harness: a temporary `Node` scene started as the main scene (autoloads present), which loaded
`res://scenes/Main.tscn`, waited for the layered `_ready`, set `GameState.Mode.BUILD`, let the
HUD open its Build sheet, found the real `ToolTile` with id `lots_tool`, emitted its
`pressed(id)` signal, then read `ToolService`. Command:

`"$(bash scripts/godot.sh)" --path . --resolution 1600x900 <temp scene>`

Observed output (exit 0):

```
BC44W: Lots tile found, id=lots_tool visible=true
BC44W: pressing the ordinary Lots tile
BC44W: mode=build flyout_open=false
BC44W: active tool id=parcel label=Lots
BC44W: mode option=["Marquee", "Polygon", "Frontage", "Erase", "Move", "Reshape"]
BC44W: after Move mode=4
BC44W: after Reshape mode=5
BC44W: RESULT PASS
```

Screenshots (`shots/` is gitignored): `shots/bc44_lots_entry.png` shows the ordinary Build
sheet with the Lots tile; `shots/bc44_lots_modes.png` shows the Lots options bar with
Mode = Reshape and the "Select a lot" hint. The harness files were deleted after the run.

Not exercised in-window: a world-space drag. The drag path is covered headlessly through the
real `ParcelTool.handle_pointer` (press/move/release) and the captured outline, not by a
synthetic OS mouse. Integrator repeat: run the game, press Build, press Lots, pick Move or
Reshape, drag a drawn lot, release, press Ctrl+Z once.

### 6. Full gate: external failure

`bash scripts/test.sh` (clean, isolated `APPDATA`) ends with exactly two failures, both in
`test_building_math.gd :: test_hip_and_mansard_build_without_downward_faces`:

```
no hip triangle faces down: got 4, want 0
no mansard triangle faces down: got 14, want 0
```

`bash scripts/test.sh building_math` reproduces them alone (exit 1). They are roof-geometry
assertions in `systems/building_editor` (BC4.2's active `ExteriorAssembly.gd` work at 02:15),
outside this lane and absent from the baseline. Everything else in the full suite passes,
including `test_save`, `test_perf`, `test_contract`, `test_p61_migration` and all zoning tests.

Concurrency note: sibling lanes run their own `scripts/test.sh` in the same checkout. Runs
that overlapped them showed transient `test_perf`/`test_contract`/`test_save` settings-file
failures and parse errors in mid-write sibling files (`building_creator_hud.gd`,
`variant_resolver.gd`); those disappeared with an isolated `APPDATA` and a clean `check.sh`,
so they were environment, not code. The clean full run above is the last one and carries only
the two roof assertions.

### 7. Contract requests

None. No shared signature changed. `&"lot_policy"` is the mounted seam and is only read;
`ParcelRoot.gd` still registers and unregisters it. Save-contract note: the parcel **section**
is `save_version: 2`, but `get_save_version()` stays 1 because the change is additive (old
readers ignore the new keys; new readers default them), so no `migrate_state` hook is needed
and P6.1's "no provider hop" assertion still passes. Do not raise it to 2 without updating
`test_p61_migration`.

### 8. Known gaps

- No in-window drag was performed (see §5); the headless tool tests drive the same pointer
  functions.
- Reshape handles are detected by distance to corner/edge; there is no drawn gizmo. The tool's
  live outline is the feedback.
- Move clamps the translation to the district; it does not slide around a neighbour (a blocked
  overlap is a clean refusal).
- `ParcelManager` does not release building associations when a lot is erased; that belongs to
  BC5.1's composite transaction.
- `test_building_math` hip/mansard failures are external (§6).
- `scripts/check.sh`'s editor pass rewrote 93 `.import` timestamps in the working tree; they are
  not part of BC4.4 and should be left out of the lane commit.
