## CP5.5 — Cross-system invariants, fuzzing and save safety (lane QA)

Tests only: no production file was edited. The grant was `tests/test_cp55_invariants.gd`
(plus `tests/fixtures/community/**`, used for two throwaway probes that were deleted).

- Files created: `tests/test_cp55_invariants.gd` (+ generated `.uid`).
- Files edited: none.
- Commands run: see the table below.
- Visual check: **NOT APPLICABLE** (headless task).
- Contract requests: **none** (no shared signature needed a change).
- Verdict: **FAIL** — invariants break; the precise list, owner and one-case repro are below.

### What the suite proves

1. **Fuzz** — 300 seeded boundaries (3–9 vertices, radius 30–50 m, star-shaped so the
   ring is simple, up to a third of the edges curved with the bulge produced by
   `ArcEdgeMath.clamp_bulge()`), × 4 patterns (`grid`, `curving`, `courts`, `mixed`) ×
   alleys on/off = **2,400 cases**, each evaluated twice. Per case: block coverage,
   no lot overlaps, every junction ≥ 45°, every lot with street or alley access,
   `garage = rear_alley` on every non-pinned alley lot, determinism.
2. **Quote == charge + save safety** — 20 random committable plans: commit through
   `CommunityTransaction.prepare()` + `CommunityCommitCommand`, assert the treasury fell
   by exactly the quote, then save → wipe → `SaveService.apply_save()` → regenerate.
   Parcels (ids, polygons within 1e-3), roads (ids, counts) and the registry must match.
3. **Two-save provider round trip** — a load followed by a save must write identical
   `communities` / `parcels` / `roads` sections, twice over.
4. **Undo/redo** — a community, a road (`RoadCommand`), a parcel (`ZoneCommand`) and a
   building (`PlaceBuildingCommand`) interleaved; four undos and four redos must each
   land exactly; a redo after an external change is refused cleanly and changes nothing.
5. **Old saves** — a save with no `communities` section, and a save whose parcels lack
   every CP2.4 field and whose plan lacks the key maps, load cleanly.
6. **Release scenarios 1–3** (DESIGN §13) headless: five-point curved area → commit →
   undo/redo; alleys + garage; bike/walk entries + greenway + Gate 3 + save/reload.

Measured cost of the fuzz: **2,400 cases in ~250 s** (≈105 ms/case, two evaluations plus
the coverage check per case). The suite prints the number every 25 boundaries.

### Results (last full run, 343 assertions)

| Invariant | Result |
|---|---|
| Determinism (2 evaluations per case) | **PASS**, 0 / 2,400 |
| Junctions ≥ 45° | **PASS**, 0 / 2,400 (earlier chained-seed run showed 37.7–41.6°; not reproduced with per-case seeding) |
| `garage = rear_alley` on non-pinned alley lots | **PASS**, 0 / 2,400 under the correct access-based oracle |
| Quote == charge (20 plans) | **PASS** |
| Save → reload → regenerate identical | **PASS** (20 plans) |
| Two-save provider round trip | **PASS** |
| Undo/redo chain + redo-after-external-change | **PASS** |
| Old saves load | **PASS** |
| Scenario 1, scenario 3 | **PASS** |
| Lot overlaps | **FAIL**, 8,680 pairs |
| Block coverage | **FAIL**, 569 blocks |
| Every lot with access | **FAIL**, 2 lots (was 11,633 before CP5.2's in-flight edits) |
| Scenario 2 (alleys) commit | **FAIL** (refused by Gate 4) |

**The checkout was being edited by CP5.1–CP5.4 while this ran** (`LotTiler.gd` changed
inside the measurement run, from `db3d2ab4…` to `2402e176…`; `PlanEvaluator.gd` was
transiently unparsable earlier and recovered on retry). Aggregate counts therefore move
between runs (coverage 194 → 642 → 569; access 11,633 → 2). The **one-case repros below
are the stable evidence**; they use fixed geometry and failed in every run.

### Bug 1 — two block pieces overlap on a curved boundary (owner: CP2.2 `BlockExtractor`; CP5.2/CP5.3 are editing this file now)

- **Symptom:** lots of `block_7d8a17b9` and `block_89fb7b1c` overlap by up to **52.5 m²**
  (12 pairs in one case); the same two blocks each report a coverage gap (0.11 %, 0.38 %).
  An alley split of the same case produced a half-block **fully nested** inside its parent
  (209.28 m² of 209.28 m²).
- **Count:** 8,680 overlapping lot pairs over 2,400 cases (≈3.6/case).
- **Repro:** `_case_plan(0, &"curving", false)` — `PlanEvaluator.evaluate(_snapshot(plan))`
  then `_overlap_failures(result.lots)`. Boundary (exact):
  `(35.703, -9.184), (27.538, 21.427), (-10.625, 24.362), (-21.464, 18.508),
  (-25.168, -13.938), (-13.330, -33.217), (19.885, -30.125)` — seed `94723821`,
  grid angle auto, `rear_alleys = false`, one road entry on edge 0 at t = 0.5.
- **Why it matters:** overlapping lots mean double-registered parcels, double rent and a
  lot a building can straddle.

### Bug 2 — Gate 4 has no coverage tolerance, so a 0.1 % gap blocks the commit (owner: CP1.4 `ValidationGates`; the gap itself is CP2.2 `LotTiler`)

- **Symptom:** `LotTiler.check_coverage()` returns `ok = false` for gaps of **0.07–0.4 %**
  (≈1 m² on a 1,000 m² block) and the gate treats any `false` as **blocking**, so a plan
  the player just previewed cannot be committed.
- **Count:** 569 blocks over 2,400 cases; the smallest is 0.0007 (0.07 %).
- **Repro:** `_case_plan(3, &"mixed", true)` → `block_6d26b117` off by 0.0009.
- **A second face of it:** release scenario 2 (a plain 140 × 100 m grid with `rear_alleys`)
  is refused with *"The lots do not cover block 'block_2ba21e98' (2.1% off)"*. Alley plans
  that the planner generates itself are therefore uncommittable — and because they cannot
  commit, no alley lot ever reaches `rear_alley` in a saved district.

### Bug 3 — a lot with no street or alley access (owner: CP2.2 `LotTiler`, gate side CP1.4)

- **Symptom:** a lot whose only frontage stretch is the community **boundary**
  (`edge_key ""`, `kind "boundary"`) has `frontage_edge == ""` and `access_edge == ""`;
  nothing reports it. This was 11,633 lots before CP5.2's in-flight edits, 2 after
  (cases 113, 163).
- **Repro (still failing at the latest hash):** `_case_plan(113, &"curving", false)` →
  `block_0bef9074/lot_4`; `_case_plan(163, &"curving", false)` → `block_91664718/lot_4`.
- **Control that passes:** the same case with `perimeter_street = true` now gives every
  lot access, so the remaining two are boundary corners, not a systemic gap.

### Oracle corrections (so nobody re-reports them)

- **Garage is per LOT access, not per alley block.** DESIGN §8: `rear_alley` is forced when
  the lot's **access** is the alley. A street-fronting lot inside an alley block
  legitimately reports `front`; a lot that *fronts* the alley carries `a:` in both
  `frontage_edge` and `access_edge` and is not asserted. A per-block oracle reported
  16,112 false failures before this was fixed; the correct oracle reports **0**.
- **Commits are judged on the evaluated snapshot**, and every refusal here came from Gate 4
  (coverage), never from a world-context mismatch: the fuzz world has no existing roads or
  parcels, and `CommunityTransaction.prepare()` is fed the same evaluation the quote came
  from. A refused plan is reported as a bug only when Gate 4 names a block.
- **Touching polygons** satisfy `Geometry2D.intersect_polygons()` with a zero-area sliver;
  the overlap oracle ignores anything under 0.01 m².
- **One batch row is not one segment** (the batch splits at junctions and shares them), so
  the road check compares the **id set** stored in `plan.key_to_segment_ids`, not row count.

### Commands

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 494 scripts, 0 parse failures` |
| `bash scripts/test.sh cp55_invariants` | **1** | `tests: 343 assertions, 7 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 859 assertions, 0 failures` |
| `bash scripts/test.sh` | **NOT RUN** | the user runs the full wave gate; this file fails by design until bugs 1–3 are fixed |
| windowed check | **NOT APPLICABLE** | headless task |

Transient shared-gate failures during the run, none caused by this lane:
`systems/community/pipeline/PlanEvaluator.gd` was unparsable (a `##` comment merged into the
`const LOT_OVERRIDE_KINDS` line) and recovered ~2 min later on retry — CP5.3's in-flight
edit; `LotTiler.gd` changed hash twice while a measurement run was in progress — CP5.2.

### Known gaps / NOT RUN inside the scenarios

- Scenario 1: dragging a street node and placing two lots by hand are HUD gestures
  (`CP3.2`/`CP3.4` own the override records); the suite covers the five-point curved plan,
  Vary twice, Grid, commit, undo and redo.
- Scenario 2: merging/splitting lots is the Lots tool (`CP3.4`); covered: alleys, the
  garage promise, the commit.
- Scenario 3: carving a park and a commercial zone is the zone tool (`CP3.3`); covered:
  road + bike + walk entries, greenway, Gate 3, save/reload identity.
- No windowed check applies.

### Prioritised follow-up

1. **CP2.2:** fix the overlapping block pieces on curved/concave boundaries (Bug 1). This
   also removes the 101 % coverage readings (lots double-covering a nested block).
2. **CP1.4 + CP2.2:** decide the Gate 4 tolerance (a 0.07 % ≈ 1 m² gap should not block) and
   make alley blocks tile to their own polygon so scenario 2 commits (Bug 2).
3. **CP2.2:** close the two remaining access-less boundary lots (Bug 3).
4. **Integrator:** re-run `scripts/test.sh cp55_invariants` after CP5.1–CP5.4 land; the
   numbers above are from a tree that was being edited underneath the run.
5. Keep the fuzz at 300 × 4 × 2 (~250 s); it is the only place all five invariants are
   measured together.
