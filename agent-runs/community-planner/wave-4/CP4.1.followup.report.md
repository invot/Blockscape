## CP4.1 follow-up — stale CP2.1 assertion, live commit/undo/redo probe, Gate 4 zero-lot coverage

> **Followed by `CP4.1.review-fix.report.md`**: `prepare()` now allocates no ids, publication is
> atomic (deferred road/parcel staging, charge first-to-publish), adopted roads map without a
> rebuild, and the CP4.4/CP4.5 call-site handoffs are in. Read that file for current behaviour.

Lane **P** · Wave 4 · shared checkout `D:/projects/Blockscape` on `main`. No git mutation was run
(read-only `git status` only). Writes: `tests/test_cp21_session.gd` (the single granted assertion),
`systems/community/commit/ValidationGates.gd`, `tests/test_cp41_commit.gd`, and
`agent-runs/community-planner/wave-4/CP4.1.*`. `ui/community/community_planner_hud.gd` was **not**
touched.

### 1. The stale CP2.1 assertion (granted, one line)

`test_unknown_or_malformed_intents_return_false` asserted the refusal text named `"CP4.1"`, i.e. that
commit was unimplemented. Replaced with the boundary-refusal assertion that survives the arrival of
the real command (no confirm is published for a bare plan). `test_cp21_session`: **229 assertions,
0 failures**.

### 2. Gate 4 coverage (the ask), plus two corrections the measurement forced

`ValidationGates._parcels()` now:

1. **Reports a nonempty buildable block that holds no lot.** Net block area > `MIN_BLOCK_AREA_M2`
   (1.0 m²) and no lot polygon centroid inside it ⇒ blocking `coverage_incomplete`
   (`… holds no lots.`). Blocks that do have lots use `LotTiler.check_coverage` as before, so
   sub-metre slivers stay exempt (a plan corner shaved to < 1 m² is not a "block").
2. **Counts every tiled kind when checking coverage.** The first version filtered to `kind == "lot"`,
   which reported correctly tiled blocks as 1–7 % and 159–177 % off: the block's corner `commons`,
   gap and path strips are part of its cover, exactly as `LotTiler.check_coverage()` treats them.
3. **`lot_too_narrow` / `lot_too_small` are advisory, not blocking.** This is the one DESIGN §9
   severity change in the follow-up, and it is measured: every generated plan in this checkout carries
   remnant/corner lots under the floor, and blocking them makes a fresh plan uncommittable without a
   manual lot pass. Sweep of five live plans (live session, real `StreetSynth` / `LotTiler` /
   `QuoteEstimator`, blocking counts **after** the coverage fix):

   | area | block | lot | perimeter | lots | blocking |
   |---|---|---|---|---|---|
   | 180 × 120 | 60 | 20 × 30 | on | 69 | 40 (`lot_too_*` only) |
   | 160 × 120 | 60 | 20 × 30 | on | 69 | 40 |
   | **160 × 120** | **40** | **20 × 20** | **on** | **73** | **0 — chosen** |
   | 120 × 120 | 60 | 20 × 30 | on | 45 | 21 |
   | 180 × 120 | 60 | 20 × 20 | off | 83 | 28 (incl. two `coverage_incomplete`) |

   The findings remain in the snapshot (66 advisories on the chosen plan), so CP4.4 still lists and
   gates them behind acknowledgement; they just do not refuse the commit. A developer who wants the
   DESIGN severity back flips two constants in `ValidationGates.gd`.

### 3. Live scenario probe (windowed, normal Main, funded district)

`agent-runs/community-planner/wave-4/CP4.1.probe.gd`, run at 1600×900:

```
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  -s res://agent-runs/community-planner/wave-4/CP4.1.probe.gd
```

It boots the real `Main`, arms the real `&"community_planner"` session and
`&"community_planner_hud"` host on a real `ParcelManager`, resets the treasury to 200,000.00 and
loads the 160 × 120 plan above **through the session**, then presses the HUD's Commit button, ticks
CP4.4's advisory checkboxes, presses the modal's own Commit button, and walks undo/redo on the real
`CommandStack`.

**Result: `CP41P: RESULT PASS` — 40 ok, 0 FAIL, exit 0.** Log:
`CP4.1.probe.log`. Evidence images: `CP4.1.commit-confirm.png` (quote breakdown, balance after,
advisory list, enabled Commit) and `CP4.1.committed.png` (roads drawn, `Community built: 61 lots`
toast, `Parcels 61`, bank `$129,441.97`).

| Claim | Observed |
|---|---|
| gates clear through the live session | `can_commit=true issues=66 blocking=[]` |
| Commit enabled, modal opens | button `disabled == false`; `is_modal_open()` true |
| CP4.4 advisory gate | `is_modal_confirm_enabled()` **false** before ticking, **true** after all 66 |
| one int-cent quote | `confirm total=7055803`, revision `3`, `balance_after=12944197` |
| charge is exact | `20000000 -> 12944197` (= 20000000 − 7055803) |
| world built once | 34 segments (`seg_1`…`seg_y`), 54 nodes, 61 parcels, community id+plan stored |
| toast | `Community built: 61 lots` |
| undo | treasury back to `20000000`; 0 segments, 0 nodes, 0 community lots, registry empty |
| redo | exactly one undo entry; same quote; segment, node **and** parcel ids identical |

Parcel/segment id equality is asserted as set equality against the ids captured at commit, not just
by count — the redo path replays the stored after-states (`transaction.reapply()`), never a refetch.

### 4. Checks run (exact exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/test.sh cp41_commit` | **0** | 126 assertions, 0 failures |
| `bash scripts/test.sh cp21_session` | **0** | 229 assertions, 0 failures |
| `bash scripts/test.sh architecture` | **0** | 813 assertions, 0 failures |
| windowed probe (above) | **0** | `RESULT PASS` (40 ok) |

New/updated CP4.1 coverage: zero-lot block blocks; a < 1 m² sliver does not; a zone lot without a
`block_key` neither covers nor is reported; narrow/tiny lots are `advisory` (asserted). Fault
injection is unchanged and still runs in `cp41_commit`: refusing `register_batch()` restores the road
graph byte-for-byte (`var_to_str(_net.capture_state())`), emits 0 `parcel_changed`, leaves registry,
treasury and `CommandStack` untouched.

### 5. Findings, prioritised

1. **P1 — `ui/community/community_planner_hud.gd:2044` throws on every issue with a fix descriptor.**
   `_is_falsey()` does `value == null or value == false`; comparing a `Dictionary` with `false` is a
   runtime error in GDScript. 31 errors per windowed run, one per rendered issue row (CP4.1's gate
   issues carry `fix = {action, step, key}`). The commit path still works, but the review card's row
   layout aborts where it calls `_is_falsey(issue.fix)`. Fix for lane H: `if value is bool: return
   not (value as bool)` before the string branch. CP4.4 grant, so untouched here.
2. **P1 — design decision: remnant lots.** The generator emits 21–40 sub-floor lots per plan; DESIGN
   §9 calls them blocking, reality says advisory (see §2). Either the tiler (`LotTiler._append_core`
   / corner absorb) must not emit fragments, or DESIGN §9 should state the advisory. Until then the
   advisory path is the only way a fresh plan reaches commit.
3. **P1 — shipped presets vs. Gate 3 radii.** `garden_suburb` applied through the session yields 82
   gate issues, mostly `street_radius_tight` (its avenue is authored with 7–9 m arcs against
   `RADIUS_LIMITS_M[avenue] = 60`) and narrow lots. Either the presets are authored with radii DESIGN
   never specified, or the local radius table is wrong. This is why the probe uses a generated grid
   plan; a preset-based scenario cannot commit today.
4. **P2 — duplicate coverage key.** On the non-perimeter candidate one block reports 177 % coverage,
   i.e. two lot sets carry the same `block_key`. Only that candidate shows it, so it is a
   `LotTiler`/station edge case rather than a gate defect, but it deserves a `cp13`-lane repro.
5. **P2 — 66 advisory rows is a lot of ticking.** The modal renders one checkbox per advisory; on the
   chosen plan that is 66 rows in a scroll column. A select-all ("acknowledge all remnants") or an
   aggregate row per code is worth a CP4.4 follow-up.
6. **P3 — snapshot issue duplication.** Preview issues and gate issues are concatenated; codes do not
   collide today, but `fix_issue` should stay the only router to avoid two cards for one finding.

### Contract requests

None. No frozen signature changed; the session and gate APIs stayed additive, and the follow-up's
only cross-file write is the granted assertion in `tests/test_cp21_session.gd`.
