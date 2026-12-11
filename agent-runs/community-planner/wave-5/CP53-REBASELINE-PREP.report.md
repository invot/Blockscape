# CP53-REBASELINE-PREP — refresh on the frozen kernel, and why the pin edit is held

Read-only refresh. **No test edit, no production edit, no git write, no full suite, no fuzz.**
This supersedes §8 of `CP53-GOLDEN-AUDIT.report.md`: that audit ran at 12:10, the tiler was
last written at 13:04, so its proposed hashes (`108040…`, `909302…`, `99859…`) are stale.

**Verdict: HOLD the `tests/test_cp53_perf.gd` edit.** The geometry owner's replay gate is green
(§1), but one cp53 representative now fails Gate 4, and the approved replacement is *strict*
all-block coverage. Writing the new hashes and that strict assertion in the same edit would
leave the test red on `mixed_400`; writing the failing key as a tolerated pin would be the
stale-pin pattern the instruction removes. Both are refused, so nothing was edited.

---

## 1. Replay gate (geometry owner)

`W5-CHECKPOINT.md`, written 13:07 against frozen `LotTiler.gd` md5
`a8a83b78fbe94ff2793f652604c40ed2` (re-verified now, identical):

| Representative set | Reported result |
|---|---|
| `CP55-LAND-MATRIX.fixtures` — 42 rows (21 base cases × alleys 0/1), stack-detected | **42 pass / 0 fail / 0 stack overflow** |
| `case=31 grid` alleys 0 and 1 (not in the fixture list) | clean, `stack=0`, `coverage=0 overlaps=0 outside=0 untyped=0` |
| spot replays `case=76` grid/mixed, `case=112` mixed, `case=129` grid | clean, `stack=0` |

The owner's own gates on the same hash: `cp55_repro` 266/0, `cp14_lot_tiling` 154/0,
`be_street_loops` 31/0, `check.sh` exit 0 (501 scripts). So the *gate condition* for editing
pins is met; the `mixed_400` measurement below is what stops it.

## 2. Refreshed values on the current tree

Two full probe processes (`CP53-GOLDEN-AUDIT.probe.gd`, unchanged, which loads the test's own
`_snapshot()`), `diff` of all `AUDIT/COUNTS/DELTA/INPUT/WARM/BLOCK/GATE4/AREA/CONNECT` rows =
**exit 0**. Signatures are therefore process-stable on this hash, not one lucky run.

| Fixture | Signature (current) | 12:10 audit value | Lots / blocks now | Old pin |
|---|---|---|---|---|
| `grid_150` | **`107977-b764fd76-201626ce`** | `108040-97c735fd-b8f40aa1` | 48 / 3 | `111826-bd3bcab8-79589cf2`, 53 / 4 |
| `mixed_400` | **`958244-e59834fe-0a65c4b4`** | `909302-ec7c7183-6bdb9dab` | 535 / 27 | `1185655-95c76c02-a160d976`, 754 / 54 |
| `courts` | **`99899-865755fe-813269ca`** | `99859-b75cc9be-2b75db52` | 30 / 4 | `79787-47e3e95f-437d2a27`, 27 / 2 |

Neither the 12:10 audit values nor `CP53-DEPENDENCY-REVIEW`'s `904774-…` may be written into the
test. Only the three values above are candidates, and only after §4 is clean.

## 3. Reason each fixture's row changed

**Common cause.** All three hashes moved again between 12:10 and 13:04 with **no change to any
boundary, area, lot count or block count**. `PlanGolden.signature()` hashes the full
`lots` and `blocks` arrays (only `_`-prefixed caches, timings, revision and reuse counters are
excluded), so item identity / ordering / access metadata inside the block stage moved even where
the printed per-block aggregates are identical. That is a hash movement, not a shape movement.

| Fixture | What changed since 12:10 | Shape / area |
|---|---|---|
| `grid_150` | hash only | identical rows: 3 blocks, 48 homes, 70 commons, block areas 12 679.61 / 5 497.33 / 17.84, Gate 4 0/3 |
| `courts` | hash only | identical rows: 4 blocks, 30 homes, 50 commons, areas 7 879.27 / 5 968.47 / 97.63 / 49.66, Gate 4 0/4 |
| `mixed_400` | hash **and membership**: commons items 327 → **372**; most frontage blocks gained 1–10 commons items (e.g. `block_20ad6960` 65 → 75 items, `block_c930c0e8` 149 → 156); `block_94a3b180` moved the other way, 19 → **16** items | 27 blocks, 535 homes, 41 gaps unchanged; boundary identity unchanged; **Gate 4 0/27 → 1/27** |

The single regression, exact:

```
block_94a3b180  area 814.31 m²  holes 0
  before (12:10): items 19 (10 homes, 9 commons)  item_m2 814.31  err 0.00000  gate=true
  now    (13:04): items 16 (10 homes, 6 commons)  item_m2 808.80  err 0.00676  gate=false
  outside=0  overlaps=0  untyped=0   shortfall 5.51 m² (0.68 % of the block)
```

Three commons items are gone and 5.51 m² of the block is no longer covered by any item. This is
not a stale key and not a tolerance question: it is the `_base_land` / `_residual_parts` /
`_buildable_region` change landed after the audit under-covering one block. The old tolerated key
`block_b15f463f` is absent (the pin is stale), but `block_94a3b180` is a *live* failure, so
"replace the stale key with strict all-block coverage" cannot pass as specified.

## 4. Area, membership and connectivity (unchanged from the audit)

Exact land identity still closes on every fixture; reserve attribution is still 0.00 m²
"neither zone nor road".

| Fixture | Boundary | Block outer | Holes | Usable | Reserve | Usable+holes+reserve | Zone excl. |
|---|---:|---:|---:|---:|---:|---:|---:|
| `grid_150` | 22 500.00 | 18 194.78 | 0.00 | 18 194.78 | 4 305.22 | 22 500.00 | 0.00 |
| `mixed_400` | 160 000.00 | 98 123.57 | 735.52 | 97 388.05 | 61 876.43 | 160 000.00 | 9 600.00 |
| `courts` | 19 200.00 | 13 995.02 | 0.00 | 13 995.02 | 5 204.98 | 19 200.00 | 0.00 |

Reserve sample (3 m cells): grid 4 347 road / 0 other; mixed 9 720 zone + 52 911 road / 0 other;
courts 5 157 road / 0 other.

| Fixture | Graph components | Entries in main | Homes served | Alley access | Frontage / remnant blocks |
|---|---|---|---:|---:|---|
| `grid_150` | 1 (10 nodes) | 2 / 2 | 48 / 48 | 0 | 2 / 1 |
| `mixed_400` | 2 (113 + 2) | 3 / 3 | 535 / 535 | 16 | 25 / 2 |
| `courts` | 1 (22 nodes) | 2 / 2 | 30 / 30 | 0 | 2 / 2 |

The second `mixed_400` component is still exactly the carved rear alley
(`a:block_9686861c:a` / `:b`, edge `a:block_9686861c/alley`); it serves 16 homes and does not
affect the failing block. Cold == second cold (`stage_diff ""`) and cold == warm on all three;
warm `tile_calls 0`, `reused 3 / 27 / 4`, `graph_reused true`.

## 5. Exact checks run

| Check | Command | Result |
|---|---|---|
| parse | `bash scripts/check.sh res://agent-runs/…/CP53-GOLDEN-AUDIT.probe.gd` | OK, 0 parse failures |
| probe run 1 | `godot --headless --path . -s res://…/CP53-GOLDEN-AUDIT.probe.gd` | exit 0 |
| probe run 2 | same | exit 0 |
| cross-process equality | `diff` of the two 9-row-set dumps | **exit 0** |
| cp53 test | `bash scripts/test.sh cp53_perf` | **exit 1 — 131 assertions, 11 failures** |
| cp55 seeded run | not run (owner's gate; not duplicated) | — |
| full suite / fuzz | not run (out of scope) | — |

The 11 failures are unchanged in kind: 4 golden lines (3 constants + the live-job `courts`
repeat), 6 `PLAN_SHAPE` lines, and the mixed Gate-4 pin. `COVERAGE mixed_400` now reads
`1 of 27 blocks fail, worst 0.0068`. No other assertion fails; warm/cold, lot edit, drag,
supersede, partition and budgets all pass. `PERF cp53_400_full` 2 012.6 ms and lot edit 29.43 ms
warn (advisory by design).

## 6. What is needed to unhold

1. Geometry lane: restore `block_94a3b180` to full coverage (5.51 m², 3 commons items), then
   re-run the 42-row replay plus this probe on the new hash.
2. Then the test edit is exactly the approved one: three new signature constants, the shape table
   `48/3`, `535/27`, `30/4`, and `mixed_400` strict `failures == []` — with
   `test_warm_pass_matches_the_cold_plan`, `test_golden_hashes…`, lot-edit and drag dirty-track
   checks untouched.

## 7. Artifacts

* `cp53_refresh_probe.log` / `.2.log` — the two 13:0x runs.
* `cp53_refresh_probe.rows` / `.2.rows` — the compared row sets.
* `cp53_refresh_test.log` — exact `test.sh cp53_perf` output (11 failures).
* This report and `CP53-REBASELINE-PREP.done` (`HOLD`).

`git status` shows no change to `tests/test_cp53_perf.gd` or to production files from this
refresh; only `agent-runs/` artifacts were added.

---

## 8. Unblocked and applied (supersedes the HOLD)

The geometry lane froze a new kernel, `W5-CHECKPOINT.md` §2 / `W5-KERNEL-FREEZE`:
`systems/community/generation/LotTiler.gd` md5 **`7fe128019767272d75a66bcb51718291`**,
re-verified on disk before measuring. The two edits in it are the `merged = false` retry in
`_residual_parts()` / `_cover_residue()` that repairs the self-touching union; no tolerance
constant moved.

`block_94a3b180` on that hash: **17 items, 10 homes + 7 commons, sum 814.3055 of 814.3056 m²,
`err=0.000000`, `overlaps=0 outside=0 untyped=0`, `ok=true`.** Gate 4 is `0 of 3`, `0 of 27`,
`0 of 4`; the old tolerated key `block_b15f463f` is absent from the block set.

Signatures re-measured **twice in separate processes** on the frozen hash (`CP53-GOLDEN-AUDIT.probe.gd`,
unchanged, loading the test's own `_snapshot()`): both runs exit 0 and the diff of every
`AUDIT/COUNTS/DELTA/INPUT/WARM/BLOCK/GATE4/AREA/CONNECT` row is empty (`diff` exit 0).

| Fixture | Signature written | Lots / blocks | Why it moved |
|---|---|---|---|
| `grid_150` | `107977-b764fd76-201626ce` | 48 / 3 | hash only — same blocks, lots, areas |
| `mixed_400` | `959278-2ad4489a-6a9a2cf4` | 535 / 27 | repaired `block_94a3b180` (17 items, exact) plus residual commons items on frontage blocks (commons 327 → 373); lots/blocks/gaps unchanged |
| `courts` | `99899-865755fe-813269ca` | 30 / 4 | hash only — same blocks, lots, areas |

### Exact edit to `tests/test_cp53_perf.gd`

1. The three `*_SIGNATURE` constants above, with a note recording the kernel hash and the reason
   each fixture moved.
2. `PLAN_SHAPE`: `grid_150` 48 / 3, `mixed_400` 535 / 27, `courts` 30 / 4.
3. `test_items_partition_each_blocks_buildable_area`: the `mixed_400` branch that pinned
   `["block_b15f463f"]` is replaced by the strict `failures == []` check the other fixtures use.
   Nothing else changed — cold/warm, golden-hash, lot-edit retile counts and the drag
   dirty-track assertions are byte-identical.

### Verification after the edit

| Check | Command | Result |
|---|---|---|
| cp53 suite | `bash scripts/test.sh cp53_perf` | **exit 0, 131 assertions, 0 failures** |
| coverage | same run | `0 of 3`, `0 of 27`, `0 of 4` blocks fail, 0 overlap pairs |
| budgets | same run | `PERF cp53_400_full: 2344.8 ms`, `lot_edit: 33.03 ms` — warnings only, advisory by design |
| logs | `cp53_final_probe.1.log` / `.2.log`, `.1.rows` / `.2.rows`, `cp53_final_test.log` | the two probe runs, their compared rows, and the passing suite |

No production file was edited, no git write was made, no full suite and no fuzz were run, and
the seeded integration run remains the user's to perform.
