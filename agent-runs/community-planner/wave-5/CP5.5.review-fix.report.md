## CP5.5 review-fix — stricter yardstick, true reload maps, one observer assertion (lane QA)

Tests only. No production file edited, no git operation, no new long suite: the existing
2,400-case suite keeps its case count and the small file stays seconds.

- Files edited: `tests/test_cp55_invariants.gd`, `tests/test_cp55_repro.gd` (+ `.uid`).
- Commands: table at the bottom; full `scripts/test.sh` NOT RUN (you run the wave gate).
- Visual: NOT APPLICABLE (headless).
- Verdict: **FAIL** — known reds below, each with its owner.

### What the yardstick now says (and why it is stricter, not looser)

| Claim | Oracle now | Result |
|---|---|---|
| Blocks must not cross | **net** area of each block (outer ring **minus its holes**) intersected pairwise; any positive-area overlap, no tolerance | **RED 639 / 2,400** |
| Coverage | shipped `LotTiler.check_coverage()` | **RED 215** |
| Item overlap inside a block | `check_coverage().overlaps` | **RED** (part of 8,904 lot pairs) |
| Outside / **reserved** land | `check_coverage().outside` — `in_hole` (reserved) and `outside_block` | **RED 20** |
| Every lot has street or alley access | access/frontage edge **or any frontage stretch with a real edge key** (the same authority `LotTiler._has_legal_access()` uses) | **GREEN 0 / 2,400** |
| Garage on alley lots | per-lot alley access, not per-block | **GREEN 0** |
| Determinism | two evaluations per case | **GREEN 0** |
| Junctions ≥ 45° | departures away from each node | **GREEN 0** |
| Quote == charge, save → reload → regenerate | 20 random plans | **GREEN** |
| Committed **road/parcel maps** survive the reload | the maps the COMMIT wrote, compared as sets (sorted keys, sorted id lists, scalar read as one id) and each id checked live under its lot key | **GREEN 20 / 20** |
| Two-save provider round trip | sections byte-identical twice | **GREEN** |
| Stale redo | refused, state untouched, **first observer sees nothing**: `parcel_changed` / `road_network_changed` / `funds_changed` watchers record the first view | **GREEN, 0 signals** |
| Old saves (no communities, no CP2.4 fields) | apply cleanly | **GREEN** |
| Scenarios 1 and 3 | commit/undo/redo, save/reload | **GREEN** |

Two oracle corrections that REMOVE false reds, both documented in code:

- **Access uses the stretches.** A corner lot can lose the frontage tie-break and still
  front `g:link:1`; CP5.3's `_demote_unserved()` reads the stretches for exactly that
  reason. Bug 3 from the previous report is **retracted**: those two lots have street
  access. What remains is a cosmetic `frontage_edge == ""` on a served lot (below).
- **Block crossing is holes-aware.** A ring block around a carved block is legitimate; only
  the net area is compared. All seven blocks in the control have `holes = 0`, so the 639
  crossings are real, not an artefact of ring blocks.

### Known reds, with owners

**R1 — blocks cross each other (owner CP2.2 `BlockExtractor`; CP5.3 is editing this file now).**
- Fuzz: 639 block pairs over 2,400 cases; 8,904 overlapping lot pairs.
- Canonical preset `garden_suburb`: **7 crossing block pairs**, coverage/outside clean.
- Plain 150 × 150, two entries, `perimeter_street = true`: **6 crossings** — one block
  covers six others of 200–309 m² each, every block `holes = 0`, while each block's own
  coverage is clean. Same land tiled twice.
- Variants: greenway on/off make no difference (6 crossings each); `perimeter_street`
  removes the coverage/outside reds but not the crossings; without it the plan also shows
  2 coverage reds and two `commons` **in a hole** of 111.25 m² each (the same 111.25 m² that
  scenario 2 reports as "outside its buildable area").
- Exact fixture: `tests/test_cp55_repro.gd` case 0 → `block_7d8a17b9 × block_f0d8e74e =
  216.24 m²`, 17 lot pairs (max 52.92 m²), and the alley split nests a block in its parent.

**R2 — a block's own items overlap / leave reserved land (owner CP2.2 `LotTiler`; enforcer CP1.4).**
- Fuzz: 215 coverage reds, 20 outside/reserved reds (all `in_hole`).
- Repro case 3 (`mixed`, alleys): block off by 0.06 %, items 6 × 17 overlapping by 1.00 m².
- Scenario 2 (140 × 100, grid, alleys) still refused, naming `block_2ba21e98` ("lots
  overlapping by 3.5 m²", 10 lots, streets `g:bulb:5`, `g:bulb:7`, `g:bulb:trunk:0`) and
  `block_a4a86021` (34 lots, 111.2 m² outside the buildable area). Gate 4 has no tolerance.

**R3 — cosmetic: `frontage_edge` empty on a served corner lot (owner CP2.2).**
`block_4142765b/lot_4` and `block_91664718/lot_4` carry two equal 15.2 m stretches, boundary
first; the strict `>` tie-break keeps the empty key. Access is real (`g:link:1`), so this is
a display/record nit, not the Bug 3 it was reported as.

### Supported positive controls

- **Two-provider save: GREEN.** `CommunityRegistry` + `ParcelManager`, one plan + one
  parcel, `collect_save()` → `apply_save()` → both sections identical
  (`test_positive_control_two_provider_save`).
- **Clean block: RED, and reported as such** (`test_known_red_clean_block_still_crosses_its_own_blocks`).
  The check you asked for was run against three shapes (plain two-entry rectangle with a
  perimeter street, the same with greenway on/off, the shipped `garden_suburb` preset); none
  is clean on the measured tree. This is R1, not a yardstick error — the save control and
  every other positive case pass, so the suite is not uniformly red.

### Repro files keep their inputs

Every fixture in `tests/test_cp55_repro.gd` snapshots `var_to_str(_snapshot(plan))` **before**
evaluating and asserts it is unchanged afterwards, so a result is always compared against the
exact inputs the evaluation saw (three such assertions, all green).

### Commands

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 500 scripts, 0 parse failures` |
| `bash scripts/test.sh cp55_repro` | **1** | `tests: 27 assertions, 7 failures` — all four known-red claims, save control green |
| `bash scripts/test.sh cp55_invariants` | **1** | `tests: 454 assertions, 9 failures`; tree hash stable for the whole run |
| `bash scripts/test.sh` | **NOT RUN** | you run the full wave gate |
| windowed check | **NOT APPLICABLE** | headless |

### Remaining work

1. CP2.2: stop emitting crossing blocks (R1) — the preset and the plain rectangle both show
   it, so it is not a curved-boundary edge case.
2. CP2.2/CP1.4: the per-block overlap/outside reds and the Gate 4 tolerance (R2); then
   scenario 2 should commit.
3. CP2.2: the frontage tie-break nit (R3).
4. Integrator: `cp55_repro` is the fast gate (seconds) while R1–R2 are open; the 2,400-case
   suite should then be re-run once, since the tree moved four times during this review.
