## BC5.1 — Lane B: atomic district apply and exact quote

- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, Wave 4 checkpoint.
  No commits, tags, pushes or resets; `D:/projects/Blockscape` was never written.
- Status: implementation complete. All four headless gates exit 0 and the windowed check passed
  (screenshot below).

### 1. Files

Created (inside the grant, UID sidecars included):

| File | Lines | What it is |
|---|---|---|
| `systems/building_editor/LiveLotQuote.gd` | 578 | The one pure integer-cent quote for a lot edit |
| `systems/building_editor/ApplyLotEditCommand.gd` | 660 | The composite city command (new / revision / relocate / boundary) |
| `tests/test_bc51_transactions.gd` | 760 | 16 tests, 192 assertions |

Edited:

| File | Diff | What changed |
|---|---|---|
| `data/BuildingInstance.gd` | +14 | `parcel_id`, `revision`; both additive in `to_dict`/`from_dict` |
| `systems/building_editor/BuildingRegistry.gd` | +45 | `detach()` (silent removal), `replace_blueprint()`, `move()` bumps `revision` |
| `systems/building_editor/BuildingPlacer.gd` | +286 | `sample()`, public `local_footprint()` / `world_polygon()`, `gate_footprint()` (the policy pass), optional `lot` on `compute()` |
| `systems/building_editor/BuildingSitePrep.gd` | +63 | `site_costs()`: grading + demolition + the optional road/site delta seam |
| `systems/building_editor/PlaceBuildingCommand.gd` | +97 | Lot gate, acknowledgements, lot association and protection, live re-check |
| `systems/building_editor/RelocateBuildingCommand.gd` | +112 | Same gate; the association follows the shell and undo restores it |

Not touched: `systems/zoning/**`, `ui/**`, `project.godot`, `core/`, `docs/CONTRACT-REQUESTS.md`,
the BC5.2 sibling files (`tests/test_bc52_curb.gd` is still uncommitted from that lane).

### 2. What the transaction does

**One quote, three callers.** `LiveLotQuote.compute(request)` prices new construction, a revision
and a relocation. The district preview, the cost row and `ApplyLotEditCommand` call it; nothing
else prices a lot edit.

| Kind | Construction | Site work |
|---|---|---|
| new | `blueprint.calculate_base_cost()` | grading + demolition of anything replaced + optional delta |
| revision | `max(0, new - old)` | newly required grading on the **new** outline (a level pad bills 0) + delta |
| relocate | 0 (the shell is already owned) | destination grading + demolition + delta |

A revision is proposed at the instance's own transform, so a resize is gated, priced and graded
on the outline the new shell will actually occupy: the old base is kept only when the outline is
unchanged vertex for vertex, otherwise the pad target is the sampled mean of the new outline, so
the billed volume and the levelled height are the same number.

`estimated_cents` is the full value of the finished proposal, `retained_cents` the value the
existing shell keeps, `charge_cents` what Apply takes. Trimming pays no refund. Every amount is an
`int` cent, and the quote is pure: no treasury, registry, parcel, terrain or history write
(`test_quoting_the_same_proposal_three_times_writes_nothing`).

**Revision tokens.** `issue_revision` covers the proposal and the issue set; `revision` adds the
price, the acknowledgements and the site delta. An acknowledgement is honoured only while its
`acknowledged_revision` still equals `issue_revision`, so changed geometry, rules or issues clear
the override (DESIGN.md "Each acknowledgment applies to the current proposal").

**Policy.** The approved lot policy is read through `BuildingPlacer.gate_footprint()`, which
builds the live snapshot (parcel revision, CR-010 road edges, parcel and building neighbours,
driveway) and calls the `&"lot_policy"` facade, falling back to the pure statics. Charge is
advisory; overlap, road body, neighbour parcel/building, district and stale target block.

**The composite.** `ApplyLotEditCommand.prepare(request)` stages: the quote, an optional
`ParcelBoundaryEdit`, an optional road/site delta plan and the new building object. Nothing is
mutated and a preview never burns an id. `execute()` re-quotes the live world and refuses, before
any mutation, on: stale lot or building, changed price or issue set (`revision` mismatch), a new
blocking issue, an unaffordable charge, or a no-op. Then it applies, in order: deduct → site delta
→ grading → detach replaced shells (silent) → insert / swap the shell / move → lot association and
protection → boundary plan. Any failure reverts in reverse order (terrain token, registry/display,
replaced shells, parcel ids/protection/lock, cents, site delta) and returns `false`, so
`CommandStack` pushes nothing. Undo reverses the same steps once; redo re-applies the saved
transaction after a live stale guard and never re-prices. Final `building_placed` /
`building_removed` / `parcel_changed` notifications are published after the last substep.

**Stable ids.** A new building gets `Ids.next(&"bld")` at first execute; a revision and a relocate
keep their id. The lot keeps its id. `BuildingInstance.parcel_id` and `revision` persist, and a
Wave 4 row without them loads with `""` / `0` (`test_an_old_building_save_loads_without_the_new_keys`).

**Override through the ordinary path.** `BuildingPlacer.compute(..., lot)` publishes `policy`,
`can_apply`, `parcel_id` and `acknowledged`; `PlaceBuildingCommand`/`RelocateBuildingCommand`
accept that gate (optional 4th argument), re-check it live at execute, commit the acknowledged
proposal and associate + protect the lot. `BuildingLotPolicy.evaluate_for_growth()` refuses the
same proposal, which the test asserts.

### 3. Interface handoffs (for BC6.1 and BC5.2)

```gdscript
# Quote — pure, safe to call per pointer move.
static func LiveLotQuote.compute(request: Dictionary) -> Dictionary
# request: kind("new"|"revision"|"relocate"), blueprint, anchor, rotation, snap,
#          transform, building_id, parcel_id, from_parcel_id, replace_existing,
#          acknowledged, acknowledged_revision, expected_parcel_revision,
#          expected_building_revision, rules, roads, driveway, site_plan,
#          boundary_plan, road_service, registry, parcels, terrain
# result:  ok, can_apply, is_noop, stale, affordable, reason, reason_id, codes,
#          issues, blocking, advisory, unacknowledged, items[{id,label,cents}],
#          construction_cents, site_cents, grading_cents, demolition_cents,
#          site_delta_cents, charge_cents, total_cents, estimated_cents,
#          retained_cents, revision, issue_revision, building_id, parcel_id,
#          footprint, transform, target_y, replaced, boundary, policy

# Composite — stage, show get_quote(), then CommandStack.commit().
static func ApplyLotEditCommand.prepare(request: Dictionary) -> ApplyLotEditCommand
func get_quote() -> Dictionary          # the staged quote
func get_quote_revision() -> int
func get_building_id() -> StringName    # "" until the first execute for a new shell
func is_noop() -> bool
func get_reason() -> String

# Optional boundary change: request["boundary"] = {polygon, kind, acknowledged[]}
# Optional road/site delta seam: request["site_plan"] =
#   is_stale() -> bool; get_quote() -> {items, total_cents, revision};
#   apply() -> bool; revert() -> bool
```

`BuildingPlacer` additions: `sample()`, `gate_footprint()`, `local_footprint()`,
`world_polygon()`. `BuildingRegistry` additions: `detach()`, `replace_blueprint()`.
`BuildingSitePrep.site_costs()`. All additive; `compute(blueprint, anchor, rotation, snap,
replace_existing, ignore_id)` keeps its old result and behaviour, so `PlaceBuildingTool`,
`BuildingGhost` and `test_building_math` are unchanged.

### 4. Gates (real output)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 322 scripts, 0 parse failures` | **0** |
| `bash scripts/test.sh bc51_transactions` | `test_bc51_transactions.gd 192 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh` | `tests: 35212 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 582 assertions, 0 failures` · `test.sh: OK` | **0** |

Also run and green during the work: `test.sh building_math` (403 assertions) and
`test.sh bc44_boundaries` (387 assertions), the two suites this change touches indirectly.

### 5. Windowed check — PASS

Harness: a temporary `Node` scene started as the main scene, which loaded `res://scenes/Main.tscn`,
waited for the layered `_ready`, then used the live `&"buildings"`, `&"parcels"` and
`TerrainService`: it made one residential lot at `(-60, -60)`, committed one `ApplyLotEditCommand`
for the stock blueprint, undid it, redid it and framed the shell.

```
BC51W: quote charge=10425116 ok=true can_apply=true reason=
BC51W: ok  the live quote can apply
BC51W: ok  the live apply commits
BC51W: ok  the building is in the live registry
BC51W: ok  the live treasury moved by the quote
BC51W: ok  the live lot is locked and owns the building
BC51W: ok  one undo reverses the apply
BC51W: ok  the live treasury is whole after undo
BC51W: ok  the live registry is clean after undo
BC51W: ok  redo re-applies the saved transaction
BC51W: ok  redo keeps the same building id
BC51W: building bld_1 at (-60.0, 3.75, -60.0)
BC51W: RESULT PASS   (exit 0)
```

Command: `"$(bash scripts/godot.sh)" --path . --resolution 1600x900 <temp scene>`.

Visual evidence: `shots/bc51_window.png` (gitignored) shows the placed shell standing on the
zoned lot overlay at the south-west of the district, treasury `§ 145,748.84` after the
§104,251.16 charge, Parcels `1`. That is the first time a BC5.1 transaction has been seen in the
running game. The harness files were deleted after the run.

Not exercised in-window: the live-lot HUD (BC6.1 owns it), a pointer-driven relocate and the Lot
tool's boundary drag through the composite. The headless suite drives the same command and plan
functions directly.

### 6. Contract requests

None. No frozen name, parameter or return type changed. Two notes for the integrator:

- **CR-056 is honoured.** The composite calls `ParcelBoundaryEdit.prepare()/apply()/revert()` and
  the `&"lot_policy"` facade directly, stages before quoting, and re-stages the plan after its own
  lot association so the plan's revision guard compares against the live lot. No nested
  `CommandStack` call and no group.
- **Additive surface only:** `BuildingPlacer.compute` gained a trailing optional `lot` argument and
  `PlaceBuildingCommand`/`RelocateBuildingCommand` a trailing optional gate argument. Every old
  call site compiles and behaves as before. If the integrator prefers those to be recorded as a
  v4 contract note, the exact signatures are in §3.

`skills/01 §11` exceptions: none.

### 7. Audit response (independent review after the first green run)

The auditor rejected the first revision path: it priced, gated and graded the **old** footprint, so
only a roof or finish edit was correct and a resize (DESIGN scenario 3) was not. Fixed and pinned
by `test_a_resize_is_priced_gated_and_graded_on_the_new_footprint` (14 × 8 shell on a 10 × 8 lot
base: quote width 14, grading > 0, charge = value difference + new site work, undo restores the
10 m outline and the cents). The same pass:

- excludes the shells a `replace_existing` proposal demolishes from its own neighbour snapshot,
  so replacement + demolition is now reachable through a live lot
  (`test_a_plain_overlap_blocks_and_a_replacement_is_quoted_and_applied`);
- makes the ordinary relocation remember whether the shell was protected on the lot it leaves, so
  undo cannot grant a lock the player never had;
- returns a copy from `get_quote()` and asks `ParcelManager.touch()` to announce the lot instead of
  emitting `parcel_changed` from the command (contract §3);
- adds `test_insufficient_funds_are_detected_before_any_mutation`.

### 8. Known gaps

- The lot manager still emits its own `parcel_changed` from `assign_building`/`release_building`
  during the apply (it owns that signal). The composite publishes its placement/removal
  notifications only after the last substep; a rollback leaves the final lot state correct.
- The quote's `unacknowledged` list covers the building policy only; boundary advisories are
  acknowledged through the staged plan's own `acknowledge()` (its `can_apply` gates the composite).
- `is_stale()`/`get_quote()` on the road/site delta are called on every preview, so BC5.2's real
  adapter must keep them side-effect free; only `apply()`/`revert()` mutate.
- `RelocateBuildingCommand`'s association follow assumes a manual move claims the destination lot.
  A scripted move that must not protect the lot needs the composite's `lot_id` left empty.
- No per-vertex cost table on the quote: `items` carries construction, grading, demolition and the
  delta lines, which is what the cost row and the receipt need.
- `can_apply` describes the lot policy, not the treasury; `affordable` is a separate key and the
  command refuses a short charge before any mutation (BC6.1 should grey the action on either).

### 9. Remaining work (other lanes)

- **BC6.1**: route `edit_live_lot` and render `LiveLotQuote` (`items`, `charge_cents`,
  `estimated_cents`, `unacknowledged`, `revision`) through the HUD; submit `acknowledge_advisories`
  with the current `issue_revision`; call `ApplyLotEditCommand.prepare()` per draft change and
  commit the same object.
- **BC5.2**: implement the delta plan protocol in §3 on the road adapter and pass it as
  `site_plan`.
- **BC5.3**: use `evaluate_for_growth()` for automatic growth; it already ignores manual overrides.
- **Integrator**: repeat the windowed check through the real UI once BC6.1 lands.
