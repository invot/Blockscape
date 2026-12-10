# BC1.5 — Shared warning and fit evaluation: fix report

- **Fix prompt:** `agent-runs/building-creator/wave-1/BC1.5.fix.prompt.txt`
- **Review:** `agent-runs/building-creator/wave-1/BC1.5.check.md` §7
- **Task:** `docs/building-creator/prompts/BC1.5.prompt.txt` (lane Z, wave 1)
- **Write grant used:** `systems/zoning/BuildingLotPolicy.gd`, `tests/test_bc15_policy.gd`, this report and `BC1.5.fix.done`. No other file was edited in this round.
- **Files edited:** `systems/zoning/BuildingLotPolicy.gd`, `tests/test_bc15_policy.gd`, `agent-runs/building-creator/wave-1/BC1.5.report.md` (stale claims only).
- **Tests:** 24 methods, 237 assertions (was 19 / 194; +5 regression methods, +43 assertions).
- **Contract requests:** none. No frozen signature changed. `docs/CONTRACT-REQUESTS.md` was not edited.
- **Visual check:** NOT RUN — the deliverable is a pure `RefCounted` evaluator with no node, mesh or scene. Same reason and exact integrator check as the original report.

## Item results

| Item | Verdict | Fix and regression test |
|---|---|---|
| **B1** — blocking issue carried numeric `severity`, HUD read a string | **FIXED** | `BuildingLotPolicy.gd:47-48`: `SEVERITY_ADVISORY := &"advisory"`, `SEVERITY_BLOCKING := &"blocking"`. `make_issue()` `:414` writes the token in `severity` and no longer writes a second `severity_name` field; the block split reads `StringName(issue.get("severity", SEVERITY_ADVISORY))` `:366`. Test `test_issue_severity_matches_the_hud_token` (`tests/test_bc15_policy.gd:655`): asserts `typeof == TYPE_STRING_NAME`, both tokens, the BC1.4 HUD's exact read `StringName(str(issue.get("severity", "advisory"))) == &"blocking"`, and one severity field. Before the fix `severity` was `2`, so the HUD read `"2"` and the test failed. |
| **B2** — site work and the driveway could cover the road body | **FIXED** | `BuildingLotPolicy.gd:166-177`: the physical proposal is now shells + valid site + valid driveway. The road check `:199-209` uses `_any_overlaps(physical, band)` instead of `shells`. A curb-line touch is zero area and stays legal. Test `test_site_and_driveway_cannot_cover_the_road_body` (`:684`): a site 2 m into the asphalt (the 4 m apron reach alone would pass it) blocks; a driveway on the asphalt blocks while still reaching the site and the road; a site ending exactly at the curb is `strict_eligible`; a driveway under a neighbouring building blocks. Before the fix the road-body cases raised no issue. |
| **B3** — the lot-fit loop `break` hid a second shell's issue | **FIXED** | `BuildingLotPolicy.gd:250-262`: the first `break` is now `continue`, and the second (the loop's last statement) is removed, so every shell is checked while each shell still reports at most one of `outside_parcel` / `setback_overhang`. Test `test_every_shell_reports_its_own_lot_fit_issue` (`:718`): one wing crosses the setback and one is outside the lot; both codes appear in both array orders. Before the fix only the first shell's code appeared. |
| **B4** — a malformed road row crashed on a typed assignment | **FIXED** | `BuildingLotPolicy.gd:608-620` (`_road_band`) and `:633-645` (`_distance_to_edges`) read `a`/`b` into a `Variant`, test `is Vector2`, and skip or return empty on a mismatch. Test `test_malformed_road_rows_are_skipped` (`:743`): null and text endpoints are skipped; an all-malformed snapshot degrades to the `no_site_access` advisory; a mixed valid + malformed snapshot still uses the valid row and is clean. The probe lambda turns the pre-fix runtime error into a recorded failed assertion (verified on the pinned engine: the error aborts the lambda, the caller continues with a null result). |
| **B5** — tests did not cover B2/B3/B4 | **FIXED** | The five new methods are `test_issue_severity_matches_the_hud_token` (`:655`), `test_site_and_driveway_cannot_cover_the_road_body` (`:684`), `test_every_shell_reports_its_own_lot_fit_issue` (`:731`), `test_malformed_road_rows_are_skipped` (`:756`) and `test_service_facade_registers_under_lot_policy` (`:794`). |
| **§7 item 5** — report corrections | **FIXED** | `BC1.5.report.md`: issue record is now `{code, severity token, reason, target, target_kind}`; the physical proposal includes the site and driveway and the road body; the check order puts driveway geometry last; the strict-growth citation is `:554` (was `:479`); the `make_issue(code, 2, …)` snippet is now the token form; §6 quotes the post-fix run (29,622 assertions; BC1.5 237, BC1.1 244, BC1.2 358, BC1.3 268, BC1.4 371); §9 records the integrator's decision. The review's 29,377 / BC1.4 308 was current when the review ran; sibling fix agents landed more tests before this run. |
| **§7 item 6** — cross-lane access | **FIXED (decision recorded, no out-of-grant edit)** | The creator reaches lot policy through `ServiceLocator.get_service(&"lot_policy")`. The object to register is one stateless `BuildingLotPolicy.LotPolicyService` instance (`BuildingLotPolicy.gd:442`), a thin facade that delegates every call to the pure static functions. The Zoning root registers it: `systems/zoning/ParcelRoot.tscn` (script `systems/zoning/ParcelRoot.gd`) in `_ready()`, and unregisters with the same instance in `_exit_tree()` so a newer registration cannot be erased. Test `test_service_facade_registers_under_lot_policy` (`:794`) registers, reads and unregisters the instance and exercises `evaluate`, `evaluate_for_growth`, `zone_allows_use` and `make_issue` through it. The integrator adds the key itself after this round; the policy statics stay directly callable. |

## Gate results (real output)

Run from `D:\projects\Blockscape` on the pinned `4.8.beta3.official.c51ff06e8`, after the fixes:

```
$ bash scripts/check.sh res://systems/zoning/BuildingLotPolicy.gd
check: 1 script, 0 parse failures
check.sh: OK (res://systems/zoning/BuildingLotPolicy.gd)          exit 0

$ bash scripts/check.sh res://tests/test_bc15_policy.gd
check: 1 script, 0 parse failures
check.sh: OK (res://tests/test_bc15_policy.gd)                    exit 0

$ bash scripts/test.sh bc15_policy
test_bc15_policy.gd             237 assertions, 0 failures
tests: 237 assertions, 0 failures
test.sh: OK                                                       exit 0

$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)                                      exit 0

$ bash scripts/test.sh
tests: 29622 assertions, 0 failures
test.sh: OK                                                       exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK                                                       exit 0
```

No failure was attributable to a sibling lane in the final run. The suite's stderr holds only the
warnings the existing tests expect (negative-path tests in BC1.2, BC1.4, building math, scenarios
and zoning).

## Remaining notes for the integrator

1. **Key registration (decided).** Add `&"lot_policy"` to contract §9 and register
   `BuildingLotPolicy.LotPolicyService.new()` from `systems/zoning/ParcelRoot.tscn`
   (`ParcelRoot.gd`). Unregister with the instance in `_exit_tree()`. No autoload and no
   `project.godot` edit are needed.
2. **Target key names still differ.** Lot policy emits `target` + `target_kind`; BC1.1's kernel
   emits `target_id`. Only `severity` was in the integrator decision, so this fix did not rename
   `target`. BC2.1 must map `target` → `target_id` when it merges both issue lists (or the
   integrator can settle it in the same serial pass).
3. **`outside_parcel` vs `setback_overhang` per shell.** One shell reports one of the two, so a
   shell outside the lot is not also reported against the setback. Every shell is now checked.
4. **Windowed check still NOT RUN.** Same pure-data reason; the original report's exact
   integrator command remains valid.
