# BC5 — district transaction and curb planner review (BC5.1 × BC5.2)

**Verdict: HOLD for the combined driveway transaction.**
BC5.1's composite is atomic in every path I drove. BC5.2's planner is correct in isolation.
The seam between them does not exist, so a live-lot driveway is not priced and not rendered.
14 failed probes group into 10 root-cause defects (§7).

- Worktree: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, Wave 5
  checkpoint. No production or test edit, no Git operation and no nested agent was used.
- All probe runs were in a scratch copy at `/tmp/bc5-review/project` (530 MB), never in the
  shared checkout. The only writes to the checkout are this report, its `.done` marker and
  `agent-runs/building-creator/wave-5/BC5.review-evidence/`.
- Engine: pinned `Godot_v4.8-beta3_win64_console.exe` (`4.8.beta3.official.c51ff06e8`),
  headless, `APPDATA=C:/Users/invot/AppData/Local/Temp/bc5-review/appdata`.
- Evidence: `BC5.review-evidence/probe-run4.log` (primary), `probe-run5.log` (re-run),
  `parse-final.log`, `run4-lines.txt`, `run5-lines.txt`. Two runs produced the same 181
  `BC5R` outcome lines (`diff` exit 0).

---

## 1. What the probe builds

The probe is `BC5.review-evidence/bc5_probe.gd`, loaded by `bc5_launcher.gd` one frame
after boot so the autoload globals exist. It builds:

| Piece | Detail |
|---|---|
| Terrain | real `TerrainCanvas` with the shipped landscape (`generate_landscape(LANDSCAPE_SEED)`, no chunk meshes), registered as `TerrainService`'s canvas |
| Lot A | 24 × 22 m residential lot at `(6, -2)`, relief **2.57 m** (height 1.77..4.34 m) |
| Lot B | 24 × 22 m residential lot at `(56, -2)` |
| Street | real `RoadNetwork`/`RoadSegment`, `street` profile, 140 m, z = 20.8 |
| Building | 10 × 8 flat brick shell, `residential`, price 5,164,900¢ |
| Services | real `ParcelManager`, `BuildingRegistry`, `CommandStack`, `EconomyManager` |
| Curb adapter | `CurbSitePlan` (probe code): `prepare_driveway_connection` + `apply_curb_plan` + `capture_curb_state`/`restore_curb_state`, priced at `SiteCost.CURB_CUT_EACH` = 120,000¢ |

The adapter exists only in the probe. No such adapter is in the repository (§6, D1).

The example request: a new 10 × 8 shell on lot A, a 3.5 m perpendicular driveway from the
shell to the curb, and a boundary change where the case needs one. The angled case uses a
4.0 m driveway at 35° on lot B. A lot boundary change (the lot enlarged by 1.5 m) is used for
the boundary-fault case.

---

## 2. Successful Apply, undo, redo (perpendicular)

Quote: **5,300,269¢** = 5,164,900 construction + 15,369 grading + 120,000 curb transition.
The 120,000 is supplied by the probe adapter, not by BC5.2.

| Step | Money | Terrain, lot A (bytes hash / pad probes) | Lot A | Curb | Registry | History |
|---|---|---|---|---|---|---|
| before | 25,000,000 | `c57fc31e…` / 2.5938..3.3335 | empty, unlocked | n=0 | none | 0 undo / 0 redo |
| applied | **19,699,731** | `46eeabd1…` / all 3.0000 | `bld_3`, protected, locked | n=1 | `bld_3` rev 0 | 1 / 0 |
| undone | 25,000,000 | `c57fc31e…` / slope restored | empty, unlocked | n=0 | none | 0 / 1 |
| redone | 19,699,731 | `46eeabd1…` / flat | `bld_3`, protected, locked | n=1 | `bld_3` rev 0 | 1 / 0 |
| undone again | 25,000,000 | `c57fc31e…` / slope restored | empty, unlocked | n=0 | none | 0 / 1 |

Every check passed:

- one charge, to the cent; one refund, to the cent; redo charges the saved amount (not a re-price);
- terrain is byte-exact on undo (whole lot region hash equal), and the pad is really graded
  (`_grading_token` non-null, 9 probe heights flat at 3.0000);
- the lot association, manual protection and lock exist after Apply and are gone after undo;
- the curb plan is stored by Apply and restored byte-for-byte (state hash + segment mesh hash);
- one undo entry, one redo entry, no empty entry;
- redo keeps `bld_3` and the same curb state, registry and terrain.

Notifications, in order (`probe-run4.log:45`, `:57`):

```
apply: ["tx:-5300269:Build on lot", "funds:19699731:-5300269", "curb_plans_changed",
        "curb_mesh_dirty:seg_1", "parcel:lot_review_a", "placed:bld_3",
        "parcel:lot_review_a", "committed:Build on lot"]
undo:  ["curb_plans_changed", "parcel:lot_review_a", "tx:5300269:Lot edit refund",
        "funds:25000000:5300269", "removed:bld_3", "parcel:lot_review_a",
        "undone:Build on lot"]
```

The lot manager announces the association **before** `building_placed`, and the command
announces the lot a second time through `touch()`. That is two `parcel_changed` per Apply and
two per undo, not one (§6, note N1).

---

## 3. Injected failures after money and terrain

Each fault is injected in `ApplyLotEditCommand.fault_injection`; `site` fails before grading,
`registry` after the curb and the pad, `parcel` after the building insert, `boundary` after the
lot association. Every case starts clean (`history=0/1`, lot A/b free).

| Fault | Commit | Money | Terrain | Parcel revision | Curb | History | Toast |
|---|---|---|---|---|---|---|---|
| site | false | 25,000,000 | unchanged | 20 → 20 | 0 | 0/1 | **none** |
| registry | false | 25,000,000 | unchanged | 20 → 20 | 0 | 0/1 | none |
| parcel | false | 25,000,000 | unchanged | 20 → 20 | 0 | 0/1 | none |
| boundary | false | 25,000,000 | unchanged | **20 → 22** | 0 | 0/1 | none |

The rollback is strong: cents, terrain bytes, registry, lot contents, curb plans and history all
return. The site fault posts exactly one charge and one refund (`tx -5300269` then
`tx +5300269`), so the ledger shows an attempt, which is expected.

Two problems appear in this table:

1. **The boundary failure leaves a parcel revision bump (+2) and two `parcel_changed` events.**
   The events are:
   ```
   fault-boundary(lot_review_a) ids=[&"bld_7"] prot=[&"bld_7"] locked=true
   fault-boundary(lot_review_a) ids=[]        prot=[]       locked=false
   ```
   A listener sees the building protected and the lot locked, then released. The final state is
   correct, but the transaction is observable while it is failing. The revision bump also
   changes `issue_revision`, so an outstanding quote or acknowledgement is invalidated by a
   failed Apply. This contradicts the BC6.4 acceptance sentence "a failed apply produces no
   observable city mutation".
2. **Late substeps fail without a message.** The site fault (the adapter fails) and the boundary
   re-stage failure return `false` with an empty toast list. Apply looks like a no-op after the
   quote was accepted. The pre-mutation refusals do toast, so the inconsistency is in
   `_apply_body()`.

`ApplyLotEditCommand` does not check the result of `site_plan.revert()` in `undo()` or
`_rollback()` (§4, D6).

---

## 4. Stale warnings, changed quote, stale road, undo conflict

| Case | Result | State | Toast |
|---|---|---|---|
| Lot redrawn after staging, `expected_parcel_revision` stamped | refused | money and terrain unchanged | "The lot or building changed. Review the quote and apply again." |
| Blueprint changed after staging | refused | no building, no charge | "The quote changed. Review it and apply again." |
| Street control point moved after the quote (adapter stale) | refused | money whole, no curb | **"The lot or building changed…"** — wrong subject |
| Prepared curb plan applied after the road moved | refused, `stale_target` | no plan stored | "The road changed since this curb plan was prepared." |
| Undo, then `parcels.touch()` on the **unrelated** lot A, then redo lot B | redo refused | nothing restored, redo kept | "The city changed since this edit…" |
| Undo, move the street, redo | redo refused | money whole, no curb | **none** |
| Undo with a site plan whose `revert()` fails | undo **reports success** | money refunded, curb plan stays, building/terrain restored | none |

Details:

- The stale road is caught only because the probe adapter implements `is_stale()` by
  re-preparing. The command itself has no road check. The refusal message names the lot or
  building, because that is the only stale text in the protocol.
- The redo guard is one global parcel revision. Touching lot A (unrelated) blocks the redo of
  lot B. The guard is safe but too coarse, and the message says the city changed when it did not.
- A stale road on redo is detected only inside `site_plan.apply()`; the command then rolls back
  and says nothing.
- `undo()` returns `true` when `site_plan.revert()` returns `false`; it refunds the full charge
  and leaves the curb plan. The probe shows `undo=true money=25000000 curb=1 toasts=[]`
  (`probe-run4.log:193`). The player keeps the cut for free and history says the edit is undone.

---

## 5. Road save/reload, perpendicular and angled connections, regrade

| Check | Observation |
|---|---|
| Perpendicular 3.5 m at arc 70 | cut 68.25..71.75, angle 0.0, stored plan and mesh; cut mesh has 0 sidewalk tops/risers in the interval |
| Angled 4.0 m at 35° | cut width **6.28 m** (4/cos35° + 2·tan35°), cut mesh has 0 sidewalk tops/risers; composed mesh adds the apron surface (3 → 4 surfaces) |
| Angled transaction | commits; money 25,000,000 → 19,704,196 (charge 5,295,804); lot B owns `bld_b`, protected and locked; one curb |
| `RoadService.save_state()` | `curbs` present, 1 plan, 740 bytes |
| Fresh `RoadService` + fresh `RoadNetwork` | `load_state` OK; save→load→save equal; plan count 1; segment mesh hash equal |
| `SaveService.collect_save()` | roads section present and `curbs=true` |
| RoadRoot regrade | mesh count 3 → 3, sidewalk triangles 1,164 → 1,164 after `_on_terrain_edited` + `_rebuild_deferred` |
| RoadRoot curb render | rendered mesh keeps **28** sidewalk triangles inside the cut; the cut-only mesh has **0** |

The last row is the visual gap. `RoadRoot._build_segment()` still calls
`RoadMeshBuilder.build()`, and `RoadRoot` connects neither `curb_plans_changed` nor
`curb_mesh_dirty`. The driveway is invisible in the district even though the service mesh is
correct. BC5.2 declared this an integrator handoff; at this gate it is still open.

`restore_curb_state()` emits `curb_plans_changed` but not `curb_mesh_dirty`. A renderer wired
only to the latter misses undo/rollback (note N2).

---

## 6. BC5.1 site-plan protocol vs the actual BC5.2 API

BC5.1's `site_plan` contract (`systems/building_editor/ApplyLotEditCommand.gd:24`,
`BuildingSitePrep.site_costs()`):

```
is_stale() -> bool
get_quote() -> {items: [{id,label,cents}], total_cents: int, revision: int}
apply() -> bool
revert() -> bool
```

BC5.2's real surface (`systems/roads/RoadService.gd`):

| BC5.1 expects | BC5.2 offers | Match |
|---|---|---|
| `is_stale()` | none (prepare/validate return a code) | **no** |
| `get_quote()` | none (no cents in the lane) | **no** |
| `apply()` | `apply_curb_plan(plan) -> Dictionary` | **no** |
| `revert()` | `restore_curb_state(state) -> Error` | **no** |
| — | `prepare_driveway_connection(request)` | not called by BC5.1 |
| — | `capture_curb_state()` | not called by BC5.1 |

The runtime check in the probe:

```
RoadService.is_stale=false  get_quote=false  apply=false  revert=false
prepare_driveway_connection=true apply_curb_plan=true capture_curb_state=true restore_curb_state=true
```

Passing the real service as `site_plan` is the natural reading of BC5.1's report §9. The result:
`site_delta=0`, `can_apply=true`, `commit=true`, `curb_plans=0`, `toasts=[]`. A new lot was built
with no driveway, no curb fee and no error (the charge is construction + grading only). The seam
silently skips a `site_plan` that has no `apply()`
(`ApplyLotEditCommand._apply_site_plan()` returns `true` when `has_method("apply")` is false).

BC5.1 §9 asks BC5.2 to "implement the delta plan protocol in §3 on the road adapter and pass it as
`site_plan`". BC5.2's handoff gives the steps for BC5.1 to call the service directly
(`prepare_driveway_connection` → keep `plan` and `capture_curb_state` → `apply_curb_plan` →
`restore_curb_state`), not a four-method object. Neither report contains the adapter code, and no
production file implements the four methods or passes a curb plan as `site_plan`.

BC5.1's report §7 says the command "asks `ParcelManager.touch()` to announce the lot instead of
emitting `parcel_changed` from the command". The probe confirms `touch()` is used, and also
confirms `assign_building`/`release_building` emit `parcel_changed` from inside the apply
(BC5.1 §8 known gap). That is why a failed boundary is observable (§3).

---

## 7. Actionable defects

Severity: **H** blocks the feature or charges money for no work; **M** wrong or silent behaviour
in a reachable path; **L** robustness or UX.

| # | Sev | Defect | Evidence | Fix |
|---|---|---|---|---|
| **D1** | **H** | No adapter between BC5.1 `site_plan` and BC5.2 curb API. Passing `RoadService` commits a lot with no curb and no curb fee; a site plan without `apply()` is silently accepted. | `probe-run4.log:17-23` | Add one `CurbSitePlanAdapter` (lane R or B) that implements `is_stale/get_quote/apply/revert` over `prepare/apply/capture/restore`. Refuse a `site_plan` that lacks the four methods. |
| **D2** | **H** | No production price for a curb cut or the driveway in a district quote. `RoadService` has no cents; only a probe adapter adds 120,000¢ (`SiteCost.CURB_CUT_EACH`). Driveway paving (`SiteCost.PAVING_PER_M2`) is never read by `LiveLotQuote`. | `probe-run4.log:32`, `:151`; `SiteCost.gd:23,13` | Let the adapter return `SiteCost` lines (curb cut + paving area) from `get_quote()`, or price the connection in BC5.2. Assert one charge in a test. |
| **D3** | **H** | The applied cut is not rendered. `RoadRoot._build_segment()` calls `RoadMeshBuilder.build()`, and `RoadRoot` does not listen to `curb_plans_changed`/`curb_mesh_dirty`. | `probe-run4.log:200-203` (28 triangles in the cut in the rendered mesh; 0 in the cut mesh) | Make the exact BC5.2 switch to `RoadService.build_segment_mesh()` and rebuild on both signals. |
| **D4** | **M** | A failed Apply after the association bumps the parcel revision by 2 and emits a transient `parcel_changed` showing the building protected and the lot locked. The final state is correct. The bump invalidates `issue_revision`/acknowledgements. | `probe-run4.log:122-126` | Make the association stage silent until the last substep, or restore the pre-apply parcel state without `touch()`; emit one `parcel_changed` after the final state. |
| **D5** | **M** | Late substep failures (site apply, registry, parcel, boundary re-stage) return `false` with no toast. Apply looks like a no-op after a successful quote. | `probe-run4.log:85` (`fault site … toasts=[]`), `:124` | Toast the substep's `code`/`reason` before rollback; add the site plan's refusal code to the quote. |
| **D6** | **M** | `undo()` and `_rollback()` ignore `site_plan.revert()`. A failed curb revert still returns success, refunds the full charge and leaves the curb plan active. | `probe-run4.log:193-196` (`undo=true money=25000000 curb=1`) | Check the result. Do not refund un-reverted work; fail the undo and restore the redo entry, or repair the curb state before refunding. |
| **D7** | **M** | Redo does not revalidate the road/curb. A road edit after undo makes the redo fail inside `apply()`, roll back, and say nothing. | `probe-run4.log:184` (`redo=false money=25000000 curb=0 toasts=[]`) | Guard `_apply_redo()` with `site_plan.is_stale()` and report the reason before any mutation. |
| **D8** | **M** | The live-lot path does not enforce the 25 % slope rule that the ordinary placer enforces. A 12 m, 4 m ramp (33 %) quotes 1,638,244¢; after acknowledging only `no_site_access` it reports `can_apply=true`, while `BuildingPlacer.compute()` refuses with "Site too steep to build on." | `probe-run4.log:5-6` | Apply `BuildingSitePrep.slope_ok()` in `LiveLotQuote`/the gate, or document the deliberate difference and test it. |
| **D9** | **L** | The redo guard is one global parcel revision. A `touch()` on an unrelated lot blocks a valid redo and reports "The city changed". | `probe-run4.log:174` | Record the transaction's own lots and compare per-lot state, or add per-parcel revisions. |
| **D10** | **L** | A canvas is accepted as the request's `terrain`. The quote bills 15,369¢ grading; `apply_grading()` is missing on the canvas, so the command commits and never levels the pad. | `probe-run4.log:27-29` (`grading=15369 token=false pad_moved=false`) | Validate the terrain capability (`apply_grading`/`undo_grading`) once, or type the request value as the facade; refuse a mismatch. |

Notes:

- **N1** Duplicate notifications: two `parcel_changed` per Apply and two per undo (manager
  `assign/release` plus the command's `touch`). Harmless if every listener is idempotent; HUD
  churn otherwise.
- **N2** `restore_curb_state()` emits only `curb_plans_changed`, not `curb_mesh_dirty`. The BC5.2
  handoff says rebuild on both, so this is safe only if the integrator follows it.
- **N3** The `site_plan` protocol has no issue/reason channel. A curb refusal (`junction_clearance`,
  `curb_overlap`, `driveway_too_narrow`, …) can only be reported as a generic "stale" message.
  Fix D1 and carry the code, or the HUD cannot explain the refusal.

---

## 8. What is solid

- The exact-cent charge, refund and saved-amount redo are real, not re-priced.
- Terrain grading is applied and byte-restored; the pad heights and the whole lot region hash
  return on undo.
- The registry, lot association, protection and lock restore exactly; history gets one entry.
- The curb plan is stored, removed, re-applied and restored exactly; redo matches state and mesh.
- The BC5.2 cut geometry is correct: 0 sidewalk tops/risers in a perpendicular and a 35° cut;
  the apron is appended as a `sidewalk` surface; the plan survives a fresh service and a fresh
  network; `SaveService` carries the section.
- The existing road regrade path is unchanged: 3 meshes, 1,164 sidewalk triangles before and after
  `_on_terrain_edited` + `_rebuild_deferred`.
- A stale lot, a changed quote and a direct stale curb plan are refused before any mutation.

---

## 9. Limits

- Headless only. No UI, no HUD, no frame capture. The cut render gap is measured on meshes, not
  seen in a window.
- The adapter is probe code. Its 120,000¢ price and its `is_stale()` re-prepare are not shipped.
- One landscape seed, one street profile, two rectangular lots, one 10 × 8 shell. No curved road,
  no junction-adjacent driveway, no lot boundary success + curb in one transaction (only the
  boundary fault).
- No full `SaveService` load of a district; the road section and a fresh `RoadService` were
  round-tripped. Undo history is cleared on load by design.
- The redo guard was tested with `ParcelManager.touch()` on an unrelated lot, not with a second
  real command.

---

## 10. Commands and exits (reproducible)

```bash
# 1. Scratch copy (original worktree untouched).
rm -rf /tmp/bc5-review && mkdir -p /tmp/bc5-review
cp -a /d/projects/Blockscape-creator /tmp/bc5-review/project
rm -rf /tmp/bc5-review/project/.git
mkdir -p /tmp/bc5-review/project/review_probe
cp agent-runs/building-creator/wave-5/BC5.review-evidence/bc5_probe.gd \
   agent-runs/building-creator/wave-5/BC5.review-evidence/bc5_launcher.gd \
   /tmp/bc5-review/project/review_probe/

# 2. Parse gate for the probe (autoload-aware runner).
export APPDATA='C:/Users/invot/AppData/Local/Temp/bc5-review/appdata'
mkdir -p "$APPDATA"
cd /tmp/bc5-review/project
"/c/Program Files/Godot/Godot_v4.8-beta3_win64_console.exe" --headless --path . \
  -s res://tests/run_tests.gd -- --parse-only res://review_probe/bc5_probe.gd
# check: 1 script, 0 parse failures                          exit 0

# 3. Probe run (twice).
"/c/Program Files/Godot/Godot_v4.8-beta3_win64_console.exe" --headless --path . \
  -s res://review_probe/bc5_launcher.gd
# BC5R SUMMARY checks=104 defects=14 errors=0
# BC5R RESULT  RUN-COMPLETE                                  exit 0
```

| Command | Observed | Exit |
|---|---|---|
| scratch copy | 530 MB copy, `.git` removed | 0 |
| parse gate | `check: 1 script, 0 parse failures` | 0 |
| probe run 4 | `checks=104 defects=14 errors=0` · `RESULT RUN-COMPLETE` | 0 |
| probe run 5 | same 181 outcome lines as run 4 (`diff` empty) | 0 |

`defects=14` is the count of desired-behaviour checks that failed. They are grouped into the
10 root causes in §7. The probe exits 0 when it ran to the end; it does not hide the failures.

Worktree check: `git status --porcelain -- agent-runs` reports only the untracked
`agent-runs/building-creator/wave-5/` directory. No tracked project file was changed by this
review. The pre-existing BC5.1/BC5.2 lane modifications in `systems/` and `data/` were left
untouched.

---

## 11. Evidence files

| File | What |
|---|---|
| `BC5.review-evidence/bc5_probe.gd` | the probe (read-only; no project file edits) |
| `BC5.review-evidence/bc5_launcher.gd` | one-frame launcher for autoload globals |
| `BC5.review-evidence/probe-run4.log` | primary run, full output |
| `BC5.review-evidence/probe-run5.log` | second run, full output |
| `BC5.review-evidence/run4-lines.txt`, `run5-lines.txt` | 181 outcome lines, identical |
| `BC5.review-evidence/parse-final.log` | parse gate output |
