# CP4.3 follow-up — growth orientation seeding + honest erase preview

**Verdict: PASS (lane scoped).** Two follow-ups from the CP4.3 report are done: automatic growth now
offers its existing candidates the lot-facing rotation before refusing a garage-access lot, and the
Lots tool's erase preview no longer advertises a refund for a community lot the commit will refuse.

- Lane: **Z + B** (the CP4.3 dual grant) · Wave 4 · no git write, no worker agent.
- Growth code lives only in the authorized BC6.2 staging file (`systems/zoning/DistrictBuildingGrowth.gd`);
  `BuildingLotPolicy`, `DistrictBuildingGrowthPolicy`, `LiveLotQuote` and `ApplyLotEditCommand` are untouched.

## 1. Files

| Path | Lane | Change |
|---|---|---|
| `systems/zoning/DistrictBuildingGrowth.gd` | Z | edited — `_seed_plan_rotations()`, `_oriented_step()`, `_refused_by_orientation()`, `_required_rotations()`; called once after `plan_for_district` |
| `systems/zoning/ParcelTool.gd` | Z | edited — `get_cost_preview()` filters community lots out of the erase refund and adds a zero-cent note |
| `systems/building_editor/LotAccessOrientation.gd` | B | edited — `garage_info()` reads the canonical BC3.4 `features.site` plan form (`[SitePlan.to_dict(plan)]`) as well as bare item rows |
| `tests/test_cp43_lot_access.gd` | — | edited — 4 new tests, 91 assertions in total |
| `agent-runs/community-planner/wave-4/CP4.3.followup.report.md`, `CP4.3.followup.done` | — | this report and marker |

No other file was written. Sibling edits in `systems/community/**`, `ui/**`, `data/community/presets/`
and the other `tests/test_cp4*` files belong to CP4.1/CP4.2/CP4.4/CP4.5 and were not touched.

## 2. Growth seeding (report follow-up #2)

`DistrictBuildingGrowth._run_cycle()` now post-processes the district plan:

```gdscript
var plan := DistrictBuildingGrowthPolicy.plan_for_district(_manager, context)
plan = _seed_plan_rotations(plan, pool, context)
```

- **Only a garage-access refusal is re-seeded.** A step qualifies when its reason is `no_fit` **and**
  its `strict.codes` contain `garage_access`. Every other step — occupied/protected/stale lots, any
  other fit refusal, and every step already `chosen` — is copied through unchanged, so non-planner
  lots and ordinary refusals keep their exact reason and order.
- **Only the required angles are offered.** The refused lot is planned alone with
  `rotations_deg = _required_rotations(parcel)`, which is derived from the lot's frontage/access and
  the two BC3.4 garage mounts: for `rear_alley`/`side_turn` both the front-load (+Z) and side-load
  (+X) mounts, and for `front` only the building's front. A lot with `garage == ""` seeds nothing.
- **Authored orientations are preserved, not rewritten.** The blueprint is never modified; the seed
  only chooses the angle the design is placed at. A side-load garage gets its own angle, and the
  policy's own `garage_access` rule remains the filter for whatever the design's door actually does.
- **The policy stays the only filter.** The re-plan is the policy's public `plan(pool, [parcel],
  lot_context)` with the same library, seed, revisions and rules; a seeded lot that still fits no
  candidate at the required angle keeps its original refusal.
- **The per-cycle cap is respected.** Seeding stops once `chosen` reaches `context.limit`
  (`MAX_PLACEMENTS_PER_CYCLE`, 4). A promoted lot increments `chosen`, and `status` becomes
  `planned` when the seeded plan has at least one chosen step. The untouched plan is returned by
  reference when nothing was seeded, so a district with no garage intent behaves exactly as before
  (`test_bc62_growth` stays green).

The later `_orientation_problem()` guard (CP4.3) is unchanged and still runs immediately before the
facade call, so a facade can never see a wrong-facing request.

**Fixture note found while writing the test:** the BC3.4 site bucket holds `[SitePlan.to_dict(plan)]`,
whose garage items are nested under `items`, while the looser bare-item array is also accepted by
`SitePlan`. `LotAccessOrientation.garage_info()` now normalises both forms through `SitePlan` and adds
the plan's own rotation to the item's, so a real authored garage is found (and its door direction is
correct when the whole site plan is turned).

## 3. Erase preview (report follow-up #5)

`ParcelTool.get_cost_preview()` in `ERASE` mode now:

- skips every lot with a `community_id` when summing the refund and the area, because the commit
  refuses those lots (all-or-nothing);
- still reports the editable lots' refund, so an ordinary selection is unchanged;
- adds a zero-cent line, `"<n> community lot(s) stay with the planner"`, when the marquee covers any,
  so the preview explains the difference instead of silently dropping money.

`total_cents` therefore equals what `commit()` can actually pay back.

## 4. Tests added

| Test | What it proves |
|---|---|
| `test_the_erase_preview_never_refunds_a_community_lot` | A marquee over a community lot quotes 0 and names the planner; a drawn lot still quotes a positive refund |
| `test_the_required_rotation_seeds_growth_candidates` | Both BC3.4 mounts are seeded with the lot-facing angle (alley at +Z → 0°/90°; alley to the west → 90°/180°), a lot with no intent seeds nothing, and only a `garage_access` refusal is recognised |
| `test_growth_reseeds_a_garage_refusal_at_the_required_rotation` | A fabricated `no_fit` + `garage_access` step becomes `chosen` at `rotation_deg 0` through the real policy, pool and library; the plan becomes `planned` with `chosen == 1`; the fixture really has a garage and a quarter turn really is a mismatch; a setback refusal is returned untouched |
| `test_garage_info_reads_the_canonical_site_plan` | The canonical `[plan]` bucket is read (plan rotation turns the door to −X) and the bare-row form still works |

## 5. Commands and exit codes

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 469 scripts, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh cp43_lot_access` | `test_cp43_lot_access.gd 91 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh zoning` | `test_zoning.gd 312 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh bc53_growth_policy` | `test_bc53_growth_policy.gd 280 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh bc62_growth` | `test_bc62_growth.gd 142 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 813 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 46157 assertions, 10 failures` · `FAILED` — sibling tasks only (§6) | **1** |
| windowed boot, 1280×720, `--quit-after 600` | Vulkan 1.4.359 Forward+ on the RX 9060 XT, no `SCRIPT ERROR`/`ERROR` line | **0** |

## 6. Full-suite reds (not this follow-up)

`bash scripts/test.sh` is red on ten assertions, all in other Wave 4 tasks:

- `test_cp13_street_synth.gd :: test_existing_road_is_kept` and three
  `test_cp42_site.gd` assertions — adopted existing-road junctions below 45° and a gap split into
  two spans (**CP4.2**).
- `test_cp45_presets.gd :: test_lots_tile_every_block_they_claim` ×6 — `alley_grid`, `row_streets`
  and `garden_suburb` coverage (**CP4.5**).

The CP4.1/CP4.4/HUD failures present at the CP4.3 gate are gone; the failing set moved between runs,
so those lanes are still editing. Every CP4.3 suite, `test_zoning`, both Building Creator growth
suites and the architecture gate pass in the same tree.

## 7. Visual check

Windowed boot observed (exit 0, no script errors). The interactive check — an alley lot in a
committed plan, hovering it and watching growth fill it with the garage to the alley — is **NOT RUN**
here: no probe is in this grant and no fixture alley district ships. Exact check for the integrator:

1. Commit a plan with a rear-alley block and a non-empty building pool whose pinned design has a
   garage.
2. Advance to 06:00 (or force a cycle) and observe the alley lots build rather than stay vacant with
   a `garage_access` refusal.
3. Confirm each new house's garage faces the alley, the treasury and undo count are unchanged, and a
   frontage lot still builds with its garage to the street.
4. Erase-marquee one community lot: the quote must show no refund and the "stay with the planner"
   note, and the release must refuse.

## 8. Known gaps

- **One extra policy pass per seeded lot.** Only lots the policy already refused for orientation are
  re-planned (at most the per-cycle cap), not the whole district.
- **The seeded lot is planned alone**, so it re-picks a design for itself; the district's variation
  penalty still sees the earlier choices, but a seeded lot may land on a different design than the
  one the first pass favoured. That is intended: the candidate set is the same, the angle is right.
- **Only the two BC3.4 garage mounts are seeded.** A hand-authored garage rotated to an unusual angle
  that is not front-load or side-load could still be refused; the `garage_dir` policy key remains the
  precise escape hatch.
- **A `front` lot never accepts a side-loaded design**, by design: the seed turns the front to the
  street and the policy reports the door mismatch, which growth refuses.
- **Erase preview counts lots, not edges**: a marquee that clips a community lot by a sliver still
  excludes it entirely, which matches the all-or-nothing commit.
- **Windowed check not run** (§7).

## 9. Lane discipline

Only the three granted files, the granted test file, this report and `CP4.3.followup.done` were
written. No git operation was run; the integrator commits and tags.
