# BC6 transaction lane — live-lot quote and failed-apply rollback repair

- Date: 2026-12-10
- Workspace: `D:/projects/Blockscape-creator` (no commit, tag, push or reset)
- Engine: pinned `scripts/godot.sh`, `Godot 4.8.beta3.official.c51ff06e8`
- Replayed review: `agent-runs/building-creator/wave-6/BC6.growth-compatibility.review.md`
- Owned files: `LiveLotQuote.gd`, `BuildingPlacer.gd`, `BuildingRegistry.gd`,
  `ApplyLotEditCommand.gd`, `tests/test_bc64_creator_integration.gd`.
- Not touched: `StudioLotContext.gd`, `BuildingStudio.gd`, growth code, any UI file,
  any road file, the contract inbox.

## Verdict

F2 and G1 are fixed and covered by the BC6.4 regression. F5's authored hardscape now
joins the same world geometry and the same lot-policy rule growth uses, including
the lot line the edit will leave: the 24 × 24 stock storefront quote is refused, the
40 × 40 case still applies, a boundary shrink that would leave the hardscape outside
is refused, and the ordinary placer without a lot gate is unchanged. All scoped
gates pass and the full suite is green (37,631 assertions, 0 failures).

## F2 — a legal quote was stale in a multi-lot district

`BuildingPlacer.gate_footprint()` published and compared the **manager-wide**
revision while `StudioLotContext` stamps the **lot** revision. Any district with
more than one lot therefore made a legal quote stale.

Fix:

- `gate_footprint()` now publishes `parcels.get_parcel_revision(lot.id)` under
  `parcel_revision`, and the `expected_parcel_revision` comparison uses that same
  counter. `_parcel_revision(lot_id)` falls back to the manager counter only when
  the manager has no per-lot counter, so a simple test double keeps its old answer.
- `LiveLotQuote` already recorded the lot counter as `lot_revision`; the quote and
  the gate now describe one number. The class doc says which counter is which.

Proof, `test_a_legal_quote_uses_the_lots_own_revision_in_a_multi_lot_district`:
the fixture city has four lots, so `manager_revision > lot_revision`. A new build
stamped with the lot revision quotes `ok=true`, `stale=false`, `can_apply=true`, its
`policy.parcel_revision` equals the lot revision, and it commits and undoes. A real
`touch` on the lot then makes the same stamp stale and the commit is refused.

## G1 — a failed shell swap moved both edit counters

`_apply_building()` called `replace_blueprint()` and `_rollback()` called it again
with the previous shell. Content came back, but `BuildingInstance.revision` and the
registry counter each rose by 2, so the identical retry with its original
`expected_building_revision` was refused as stale.

Fix:

- `BuildingRegistry.get_revision()` is the public registry counter.
  `BuildingRegistry.restore_revision(value)` puts it back after a rollback restored
  the exact content in the same synchronous window. It is not a save or undo path.
- `ApplyLotEditCommand` records the live building revision in `_prepare_instance()`,
  records the registry counter at the start of `_apply_body()`, and rolls a failure
  back with `_revert_building(true)`: content, transform (the previous transform,
  not the proposal's) and the building revision are restored, then the registry
  counter is restored.
- If the first substep fails before the building moved, `_rollback()` also puts the
  live record back on `_previous_transform`. `_store_plan()` had written the
  destination transform into the record before the failure; the registry index
  still held the old shell, so this closes the last silent state hole.
- Undo still calls `_revert_building()` without `exact`, so a successful undo keeps
  its new counters and a pre-edit quote stays stale. Redo refreshes the rollback
  snapshot before it mutates, so a failed redo cannot hide the undo's bump.
- `_apply_first()` still refuses a stale target, a changed price, a new blocking
  issue, an overlap or a short treasury before any mutation.

Proof, `test_a_failed_apply_changes_no_observable_city_state` (extended):

- The staged request carries the original `expected_building_revision` and
  `expected_parcel_revision`; the quote is legal before the injected `FAULT_PARCEL`.
- After the failure the shell signature, transform, lot association, protection,
  treasury, history, terrain pads and curb are unchanged, **and** the building
  revision, the registry counter, `save_state()["revision"]` and the lot revision
  are exactly the pre-apply values.
- The clean retry is the **same request** with the original stamps: `stale=false`,
  `can_apply=true`, it commits, cuts the curb, and its undo refunds in whole.
- After that undo the original quote is stale and refused, so undo keeps the
  existing invalidation semantics.
- A real external lot edit (`_parcels.touch`) stays stale even when the building
  stamp is refreshed.

Proof, `test_an_early_substep_failure_restores_the_staged_transform`: a relocate
with a stub site plan fails at `FAULT_SITE` before the registry move. The live
record is back on its old transform, and the building, registry and lot counters
are exact.

## F5 — authored hardscape was invisible to the live quote

`LiveLotQuote` gated the shell polygon only. Growth also places the blueprint's
authored site work and refuses it when it leaves the lot, which is why the stock
corner storefront is `hardscape_fit` on a 24 × 24 lot but was accepted by the
ordinary UI.

Fix (shared geometry, shared product rule, no second site model):

- `BuildingPlacer.world_site_polygons(blueprint, xform)` maps the plan-space loops
  from `DistrictBuildingGrowthPolicy.site_polygons_from_blueprint()` into the same
  world space as `BuildingInstance` (floor-footprint centroid, instance basis,
  instance origin). One source of geometry for a plan, a quote and a rendered shell.
- `BuildingPlacer.combined_site_polygon()` produces the single loop the lot policy
  reads, with the same rule as the growth plan: the piece itself, a merged loop when
  pieces touch, or the largest piece when they stay apart (`SiteGeom.union`).
- `LiveLotQuote` passes that loop to the existing gate through the optional
  `site_polygon` option. `gate_footprint()` hands it to `BuildingLotPolicy.evaluate`
  as the site argument, so the policy's existing rules run: the site may not cover
  asphalt or a neighbour, and site work that leaves the lot is allowed only within
  the apron reach of a road. `BuildingPlacer.compute()` passes no site unless a
  caller supplies one, so the ordinary placer and every site-less shell are unchanged.
- The policy reports an escape beyond the apron reach as the advisory
  `site_outside_parcel`. Because authored hardscape is not a per-apply choice, the
  live quote promotes that issue to a blocking `hardscape_fit` with growth's words,
  "The hardscape does not fit inside the lot." An explicit curb apron is a separate
  plan, and a site point that reaches its own road is already allowed by the policy,
  so a valid connection is not blocked.
- A staged boundary is the site the edit will leave. When a boundary plan is present,
  `BuildingPlacer.site_inside_outline()` also checks every authored loop against the
  boundary's after polygon with the area-coverage test the policy uses. A shrink
  that would strand the driveway outside the final lot is refused in the same words.

Proof, `test_authored_hardscape_must_stay_inside_the_lot`:

- A real 24 × 24 Commercial lot, the real `tmpl_corner_storefront` /
  `var_store_render` / `cw_store_brick` blueprint. Its real authored lane leaves the
  lot on both sides (26 m lane on a 24 m lot); the shell alone would fit.
- The quote is `ok=false`, `can_apply=false`, `reason_id=hardscape_fit`, with the
  exact product reason. The command is refused: no cents, no registry entry, no
  history.
- The same storefront on a real 40 × 40 Commercial lot is legal, applies, and every
  authored hardscape vertex of the built shell is inside the lot.
- Two hand-computed lane corners ((47, -42) and (119, 30)) prove the mapping
  independently of the helper the quote uses.
- A 40 × 40 lot with a staged 24 × 24 boundary shrink is refused with
  `hardscape_fit`: the live lot held the lane, the final lot does not.
- `BuildingPlacer.compute()` without lot options still returns `valid=true` for the
  same storefront, so ordinary placement behavior is preserved.
- The existing curb delta tests still pass: the explicit apron applies, re-applies
  and reverts as before.

## Review pass

One independent auditor reviewed the change. This pass fixed the two gaps it named:
the boundary-after hole above and the early-fault transform leak, added the
independent lane-corner assertions, simplified the rollback-revision calls to the
typed API, and corrected this report's gate numbers and the stale `_city_state()`
comment. Its remaining notes are recorded as limits, not silent omissions.

## Gates (isolated `APPDATA`, local first)

| Gate | Result |
|---|---|
| `check.sh` | 352 scripts, 0 parse failures, OK |
| `test.sh bc64_creator_integration` | 326 assertions, 0 failures |
| `test.sh bc61_workflows` | 227 assertions, 0 failures |
| `test.sh bc51_transactions` | 333 assertions, 0 failures |
| `test.sh bc51_curb_delta` | 69 assertions, 0 failures |
| `test.sh bc52_curb` | 443 assertions, 0 failures |
| `test.sh bc62_growth` | 142 assertions, 0 failures |
| `test.sh bc53_growth_policy` | 280 assertions, 0 failures |
| `test.sh bc55_assets` | 572 assertions, 0 failures |
| `test.sh architecture` | 623 assertions, 0 failures |
| `test.sh` | 37,631 assertions, 0 failures |

Commands:

```bash
cd /d/projects/Blockscape-creator
mkdir -p 'C:/Users/invot/AppData/Local/Temp/bc6-fix-appdata'
export APPDATA='C:/Users/invot/AppData/Local/Temp/bc6-fix-appdata'
bash scripts/check.sh
bash scripts/test.sh bc64_creator_integration
bash scripts/test.sh
```

## Transient suite state seen during the work

Two full-run failures appeared in earlier passes and neither was in this lane:
`bc43_templates` failed only with an accumulated user-library state in a reused
`APPDATA` (it passes alone and in a fresh profile), and `test_contract_requests`
briefly read an in-progress edit of `docs/CONTRACT-REQUESTS.md` by another lane.
This lane did not edit either file. The final full run with a fresh profile is
green.

## Limits

- Authored hardscape is checked, not re-priced. It was not a separate charge line
  before this fix and growth does not price it separately either; the shell price
  carries it. No charge changes in this lane.
- The hardscape rule is applied to every live-lot kind (new, revision, relocate)
  because the blueprint always builds it. A loaded city whose old driveway already
  escapes now shows `hardscape_fit` on that lot, the same refusal growth gives.
- `BuildingLotPolicy` still reports an escaping site as an advisory and
  `quote["policy"]` keeps that raw verdict; the quote's top-level issues and
  `can_apply` carry the blocking `hardscape_fit`. The policy file is another lane's
  and was not changed.
- `BuildingPlacer.combined_site_polygon()` mirrors the growth plan's single-site
  field rule (the plan's `_combined_area()`); the growth file is frozen for this
  lane. Both use `SiteGeom.union`, so the merge geometry is not forked.
- A boundary shrink is judged against the after outline with strict containment.
  The explicit curb plan is not authored hardscape and still reaches its road; a
  boundary shrink that keeps an apron within the policy's apron reach of a road but
  outside the after outline is refused conservatively.
- The full suite is green in a fresh profile. A reused `APPDATA` can still fail
  `bc43_templates` because the user template library carries ids across runs; that
  is a profile-state effect, not this lane's code.
