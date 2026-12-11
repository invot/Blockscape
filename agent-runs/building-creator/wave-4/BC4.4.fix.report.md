# BC4.4 fix — parcel transactions (review D3–D5)

Lane Z · boundaries · wave 4. Workspace `D:/projects/Blockscape-creator`, branch
`codex/building-creator`, baseline `1750f08` plus the uncommitted Wave 4 tree.
No commit, no tag, no nested agent, no shared-contract edit, no touch of
`D:/projects/Blockscape`. `systems/zoning/ParcelRoot.gd` is unchanged.

Input: `agent-runs/building-creator/wave-4/BC4.templates-lots.review.md` §3 D3, D4, D5.
Write grant: `systems/zoning/BuildingLotPolicy.gd`, `ParcelBoundaryEdit.gd`, `ParcelManager.gd`,
`ParcelTool.gd`, `data/ZoneParcel.gd`, `tests/test_bc44_boundaries.gd`, plus this report and its
marker as the task's explicit exception.

---

## 1. Result

| Review defect | Reproduced before | Now |
|---|---|---|
| **D3** a clockwise (or sliver-vertex) proposal commits, then undo refuses | `revert()` compared the caller's raw array with the stored CCW/deduped one | The plan stages the canonical array the manager stores. Commit, undo and redo use identical vertices. |
| **D4** a building moved after staging slips onto a neighbour lot | `apply()` only checked the exact `before` polygon and the revision; a building move bumps neither | `apply()` re-runs the policy on live building/road/neighbour data before the write. A new blocker refuses; a new advisory for a target that was not acknowledged still needs its own acknowledgement. |
| **D5** a refused `ParcelManager.apply_boundary_polygon()` still replaced the outline | the polygon was assigned, then the area floor was checked | The candidate is canonicalised and area-checked before any write. A refusal changes no polygon, revision, index entry or signal. |

`test_bc44_boundaries.gd`: **23 test functions, 387 assertions, 0 failures** (was 15 / 230).
Eight new tests; `bash scripts/test.sh` is green end to end.

An independent audit of the first pass found one remaining exactness hole — acknowledgements were
keyed by code only, so a second building leaving the same lot inherited the first building's
acknowledgement. That is fixed (§3), and the composite-group seam the fix exists for now has pinned
tests (§3, tests 7 and 8).

---

## 2. Files

| File | Change |
|---|---|
| `data/ZoneParcel.gd` | + `static func canonical_outline(points, snap_increment = 0.0)`; `assign_polygon()` delegates to it; `_clean()` is static. One cleaning rule (snap, 0.05 m dedupe, closing duplicate, CCW) for every writer. 266 lines. |
| `systems/zoning/ParcelManager.gd` | `apply_boundary_polygon()` canonicalises and validates before the write; a false return is a no-op. 446 lines. |
| `systems/zoning/ParcelBoundaryEdit.gd` | `prepare()` stages the canonical outline and keeps the options; new `refresh_fit()`; `apply()` refreshes live fit behind a fixed staged gate; target-aware acknowledgements; `_mark_stale()`; `_build_request()` takes `expected` + `live` revisions. 563 lines. |
| `tests/test_bc44_boundaries.gd` | +8 tests (157 new assertions). 1270 lines. |

No other file changed. The earlier lane's `ParcelTool.gd` and `BuildingLotPolicy.gd` edits are
untouched by this fix; `ParcelRoot.gd` is still clean.

---

## 3. What changed and why

### D3 — stage the array the manager will store

`ZoneParcel.canonical_outline()` is the one rule: optional snap, drop vertices closer than
`MIN_VERTEX_SPACING` (0.05 m), drop an explicit closing duplicate, normalise to CCW, reject
non-simple input with an empty array. `assign_polygon()` now calls it, so `ParcelManager` and the
plan cannot disagree.

`ParcelBoundaryEdit.prepare()` sets `after_polygon = ZoneParcel.canonical_outline(proposal)`. A
proposal the manager would reject keeps the raw array so `evaluate_boundary()` still reports
`invalid_geometry` with the real shape in the message. Consequences:

- a clockwise square stages CCW and `revert()`'s exact-array test holds;
- a vertex inside the keep-out is cleaned before staging, so commit, undo and redo compare the
  stored vertices;
- `ParcelTool._commit_edit()` records the stored outline as its next `_edit_before`, so the next
  stroke starts from the true vertices (it did not before, for a proposal the manager cleaned).

### D4 — re-evaluate the live fit on apply

A `BuildingRegistry` move does not bump `ParcelManager.get_revision()`, so a plan staged before a
composite moved its buildings held a stale footprint snapshot. `apply()` now runs, in order:

1. prepared, staged gate clear, not already applied;
2. the live lot exists;
3. the live polygon equals `before_polygon` (an exact-array stale check);
4. on the first apply only, the manager revision equals the staged one;
5. `refresh_fit()` — one policy call with live `buildings`, `neighbors`, `roads` and rules;
6. `manager.apply_boundary_polygon(after_polygon)`.

`refresh_fit()` is public so BC5.1 can call it before a quote. It rebuilds the request from the
staged options, passes the live revision for both revision keys (apply's guards already ran, and a
redo must not fail on the revision bump undo itself caused), and re-splits `issues` into
`blocking` / `advisory` / `unacknowledged`.

### Acknowledgements are exact per target

An acknowledgement used to be a bare code, so acknowledging `outside_parcel` for one building
covered the same warning for a second building pushed out after staging. `_acknowledged` is now a
`code -> [target]` map (`acknowledge()` records the targets currently raised for the codes it is
given; a code that was not raised records nothing). `_split()` marks an advisory unacknowledged
unless its own `(code, target)` pair was acknowledged. A new target for an old code therefore asks
again, and `get_acknowledged()` still lists the codes for callers that only report.

The staged gate is frozen by `_capture_gate()` in `prepare()` and `acknowledge()` and is never
loosened by a refresh. That keeps two things true: a caller can never bypass an issue it was shown
at staging, and a plan refused because a dependency moved away can apply again once the dependency
is legal (the tool's `CommandStack` redo and a retrying composite both need that).

Refusal writes nothing, so `CommandStack`'s group rollback (`_abort_group()` undoes earlier members
newest first) and BC5.1's own reverse-order rollback stay valid: the boundary member either wrote
one outline or none. That is now pinned in the suite rather than assumed.

### D5 — a refused manager write is a no-op

`apply_boundary_polygon()` now validates first:

```gdscript
var clean := ZoneParcel.canonical_outline(polygon)
if clean.is_empty() or ZoneGeom.area(clean) <= MIN_AREA_EPSILON:
	return false
if not parcel.assign_polygon(clean, 0.0):
	return false
```

Only then does it set `_index_dirty`, bump `_revision` and emit `EventBus.parcel_changed`. The
review's 0.005 m² triangle returns false with the old outline, the old revision, the same index
entry and no signal. A legal direct call still lands and is stored CCW. The comment states the
manager floor (`MIN_AREA_EPSILON`); the policy's 20 m² lot floor stays in `BuildingLotPolicy`, so a
plan enforces it and a direct BC5.1 caller must.

### Tests added

| # | Test | Covers |
|---|---|---|
| 1 | `test_clockwise_and_cleaned_proposals_commit_and_undo` | clockwise square stages CCW, commit stores the staged array, undo restores exactly, redo re-applies; a 0.01 m sliver vertex is cleaned before staging and its undo restores the previous outline |
| 2 | `test_refused_manager_apply_changes_nothing` | 0.005 m² and bow-tie refusals: polygon, revision, index, `parcel_changed`, lock and association unchanged; a legal clockwise write lands and is stored CCW |
| 3 | `test_a_building_moved_after_staging_invalidates_the_edit` | staged plan applies while the building is inside; the building moves onto `lot_b` with no revision change; a fresh plan blocks; the stale plan refuses with no write, no revision, no building move; the transform is untouched; moving the building back lets the same plan apply and revert |
| 4 | `test_strict_acknowledgement_is_exact_after_a_live_refresh` | strict plan stages clean; the building leaves the outline after staging; apply refuses the new `outside_parcel`; acknowledging that code applies; revert restores |
| 5 | `test_an_acknowledgement_covers_its_target_not_the_whole_code` | two buildings leave the same outline after staging; acknowledging the first does not cover the second; the second acknowledgement opens the gate |
| 6 | `test_tool_move_and_reshape_keep_building_identity_and_transforms` | real `ParcelTool` MOVE then RESHAPE drags; id, zone, density, subdivision, provenance, association, protection, building transform and index survive; two undo entries restore both outlines |
| 7 | `test_tool_release_refuses_a_building_moved_onto_a_neighbour` | press, move, move the building onto `lot_b` before release; the release commits no undo entry, writes no outline, bumps no revision and toasts the neighbour reason |
| 8 | `test_composite_group_rolls_back_around_the_boundary_command` | `begin_group` / `end_group` both ways: an earlier building member rolls back when the boundary member refuses its stale fit; a failing later member makes the group undo the boundary member and restores the exact outline |

---

## 4. Commands, exit codes, observed output

All runs from `D:/projects/Blockscape-creator`. Headless runs that can touch `user://` used a
fresh `APPDATA` temp directory, because sibling lanes share the checkout.

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 317 scripts, 0 parse failures` |
| `bash scripts/test.sh bc44_boundaries` | **0** | `test_bc44_boundaries.gd 387 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `576 assertions, 0 failures` |
| `bash scripts/test.sh test_zoning` | **0** | `312 assertions, 0 failures` |
| `bash scripts/test.sh p61_migration` | **0** | `132 assertions, 0 failures` |
| `bash scripts/test.sh` (full) | **0** | `34 395 assertions, 0 failures` |

`test_bc44_boundaries` also ran inside the full suite: `387 assertions, 0 failures`.

Earlier full runs during this task were red (15 failures, then 1) on sibling lanes'
in-progress `test_bc14_hud`, `test_bc21_studio`, `test_bc41_tools`, `test_bc42_assembly` and
`test_bc45_catalog` work. Those lanes landed their fixes; the final run above is clean.

---

## 5. Windowed evidence — PASS

Harness: a throwaway `Node` scene started as the main scene (autoloads present). It loaded
`res://scenes/Main.tscn`, waited for the layered `_ready`, set `GameState.set_mode(BUILD)`, emitted
the ordinary Lots action `EventBus.action_requested.emit(&"tool:parcel", null)`, then drove the real
`ParcelTool` with `Input.parse_input_event` (left press, motion, release) at the screen position of
the lot under a focused `RTSCamera3D`. It read the manager and took two screenshots, then deleted
itself.

Command:

```bash
APPDATA=<isolated temp> "$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  res://.bc44fix-tmp/windowed_check.tscn
```

Exit 0. Final run output:

```
BC44F: active tool id=parcel
BC44F: tool mode=4
BC44F: screen start=(769.7169, 365.1648) finish=(792.4292, 365.1648)
BC44F: polygon before=[(6,6), (26,6), (26,26), (6,26)]
BC44F: polygon after=[(9,9), (29,9), (29,29), (9,29)]
BC44F: PASS the real windowed drag commits a new outline
BC44F: PASS the drag is one undo entry
BC44F: PASS the lot keeps its id
BC44F: PASS the lot keeps its zone
BC44F: PASS the lot keeps its provenance
BC44F: PASS the lot keeps its protection
BC44F: PASS the lot keeps its building
BC44F: PASS one undo restores the dragged outline in-window
BC44F: RESULT PASS
```

Screenshots (`shots/` is gitignored): `shots/bc44fix_windowed_before.png` (Build sheet, Lots bar,
lot selected) and `shots/bc44fix_windowed_after.png` (Mode = Move, hint "Drag the lot, a corner, or
an edge to reshape it", moved 400 m² outline, inspector: Commercial lot · Buildings 1 · Protection
Protected · Origin Frontage). The harness directory was deleted after the run.

Not exercised: a clockwise proposal from the mouse (the tool always feeds its own CCW outline) and
an OS-level physical mouse. The canonical-staging path is a caller contract, proven headlessly; the
pointer path in-window is the real `Input` → `InteractionController` → `ParcelTool` chain.

---

## 6. Remaining failures

None. `bash scripts/test.sh` with an isolated `APPDATA` ends `34 395 assertions, 0 failures`,
exit 0.

---

## 7. Handoff to BC5.1 (composite lot transaction)

- Stage building/relocation steps first, then `ParcelBoundaryEdit.prepare()` last, then
  `begin_group()` → move buildings → `plan.apply()` → `end_group()`.
- `apply()` refuses if the live lot is not exactly `before_polygon`, if the first apply's revision
  moved, if the staged gate fails, or if the live fit blocks. It writes at most one outline. A
  false return means nothing was written, so the group rollback stays consistent (test 8).
- `can_apply()` reports the latest evaluation (staged, or the last `refresh_fit()`); it is a
  snapshot. `apply()` re-checks live data, so call `refresh_fit()` before a quote to show the reason
  the player would hit.
- Acknowledgements are per `(code, target)`: acknowledge the codes the player saw, and acknowledge
  again when a new target raises the same code. Leave `allow_advisories` off for the composite.
- The freshness guarantee needs `ServiceLocator &"buildings"` to stay registered. With no registry
  the plan skips footprint checks (the Wave 1 zoning-only allowance), so a composite must not run
  after that service is unregistered.
- `locked` still only stops automatic replacement; a manual Move/Reshape of a protected lot is
  allowed. BC5.1 owns the confirmation wording.
- `to_dict()` still stores the two outlines and the revision only. A saved/replayed composite must
  store its own building snapshot or re-prepare from live data.

---

## 8. Known gaps

- No physical OS mouse was used; the windowed drag injected real `InputEvent`s through the normal
  pipeline.
- `revert()` bumps the parcel revision (it writes through the manager). The revision is a change
  counter, not a state hash; the plan's exact-array check is what makes redo safe.
- `refresh_fit()` costs one extra policy evaluation per apply; it was not measured, and the policy
  is a handful of polygon overlaps.
- D1/D2 (template identity) are BC4.3's and were not touched.
