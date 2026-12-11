# CP53-GOLDEN-AUDIT — `test_cp53_perf.gd` rebaseline audit against the current pins

Read-only. **No test edit, no production edit, no git write, no fuzz run, no full suite, and the
cp55 seeded run was not duplicated.** The only new files are the probe/logs under
`agent-runs/community-planner/wave-5/` and this report.

**Verdict.** On the current tree every one of the 11 red assertions is a stale pin, not a
behavioural failure: Gate 4 fails `0 of 3`, `0 of 27` and `0 of 4` blocks, every lot has access,
all land closes in usable + holes + reserve, and cold/cold/warm are byte-identical on all three
fixtures. The three current signatures are stable across two processes. The only open item is a
graph-topology observation about the single carved rear alley on `mixed_400` (§6), which does not
affect access or Gate 4.

---

## 1. What was measured

`CP53-GOLDEN-AUDIT.probe.gd` builds each fixture by calling `tests/test_cp53_perf.gd`'s own
`_snapshot(name)`, so the inputs are exactly the pinned test's inputs. It loads the pipeline by
path after the first frame (the `-s`/autoload pattern) and writes nothing.

| Fixture | Exact input used by the pin |
|---|---|
| `grid_150` | 150 x 150 m rectangle, `grid`, `lot_width_m 9.1`, `block_length_m 90`, 2 road entries (edges 0/1 at t 0.35/0.55), no zones. Boundary 22 500.00 m². |
| `mixed_400` | 400 x 400 m rectangle, `mixed`, `seed 7`, `lot_width_m 12`, `lot_depth_m 20`, `block_length_m 120`, `curviness 0.45`, `rear_alleys true`, 3 road entries (edges 0/1/2 at t 0.35/0.55/0.75), zones `zone_park` category 2 at (40,40) 70 x 60 = 4 200 m² and `zone_shops` category 1 at (250,280) 90 x 60 = 5 400 m². Boundary 160 000.00 m². |
| `courts` | `PresetLibrary.plan_snapshot(&"courts")`, revision 1: `courts`, `lot_width_m 24`, `curviness 0.2`, `garage side_turn`, 2 entries (`entry_1` edge 0 t 0.25, `entry_2` edge 2 t 0.35), no zones. Boundary 160 x 120 = 19 200.00 m². |

Commands:

```
bash scripts/check.sh res://agent-runs/community-planner/wave-5/CP53-GOLDEN-AUDIT.probe.gd
"$(bash scripts/godot.sh)" --headless --path . -s res://.../CP53-GOLDEN-AUDIT.probe.gd   # twice
bash scripts/test.sh cp53_perf
```

## 2. Old pin vs current, stable signature

`counts["lots"]` is the sellable `kind = "lot"` count (what `PLAN_SHAPE` pins); commons and gaps
are counted separately. `blocks` includes typed `remnant_*` blocks.

| Fixture | Old signature (pin) | Current signature | Stable? | Old lots / blocks | Current lots / blocks | Δ lots / Δ blocks |
|---|---|---|---|---|---|---|
| `grid_150` | `111826-bd3bcab8-79589cf2` | **`108040-97c735fd-b8f40aa1`** | yes | 53 / 4 | 48 / 3 | −5 / −1 |
| `mixed_400` | `1185655-95c76c02-a160d976` | **`909302-ec7c7183-6bdb9dab`** | yes | 754 / 54 | 535 / 27 | −219 / −27 |
| `courts` | `79787-47e3e95f-437d2a27` | **`99859-b75cc9be-2b75db52`** | yes | 27 / 2 | 30 / 4 | +3 / +2 |

Current counts, exact:

| Fixture | homes (`lots`) | gaps | commons | blocks | street m | alley m | junctions |
|---|---|---|---|---|---|---|---|
| `grid_150` | 48 | 0 | 70 | 3 | 303.98 | 0.00 | 2 |
| `mixed_400` | 535 | 41 | 327 | 27 | 4 766.66 | 58.14 | 27 |
| `courts` | 30 | 0 | 50 | 4 | 359.27 | 0.00 | 3 |

"Stable" is two independent cold evaluations in one process with `first_difference == ""`, and two
separate Godot processes whose full probe-row output diffed to empty (§5).

## 3. Why the rows moved — road/zone exclusion and typed remnants

The wave-5 `UNION-FIX` table is the direct record of the first move: it changed
`BlockExtractor.extract` to subtract the road network once as a union, with zones kept separate and
inner rings preserved. Its recorded cp53 shape was `grid 4 -> 2 blocks, 53 -> 48 lots`,
`mixed 54 -> 11 blocks, 754 -> 479 lots`, `courts 2 -> 2 blocks, 27 -> 30 lots`. Later wave-5
geometry (alley/street carve and completion) produced the current 25-frontage-block mixed state, and
the typed-remnant work added one remnant block per sub-200 m² leftover. That accounts for every
current block.

### 3.1 `grid_150`: 4 -> 3 blocks, 53 -> 48 lots

Current blocks are exactly **2 frontage blocks + 1 typed remnant**:

| Key | Remnant | Area m² | Homes | Commons items | Items | Gate 4 error |
|---|---|---:|---:|---:|---:|---:|
| `block_880207a0` | no | 12 679.61 | 26 | 46 | 72 | 0.00003 |
| `block_f77396ec` | no | 5 497.33 | 22 | 23 | 45 | 0.00007 |
| `remnant_34ee5efd` | yes | 17.84 | **0** | 1 | 1 | 0.00000 |

`UNION-FIX` merged the old four frontage blocks to two and took the fixture from 53 to 48 lots;
the typed remnant then added the third block. The 17.84 m² remnant carries one `commons` item and
**zero homes**, so the −5 lot delta is entirely in the frontage carve, not the remnant. Land:
usable 18 194.78 + reserve 4 305.22 = 22 500.00 m², no holes, no zones.

### 3.2 `mixed_400`: 54 -> 27 blocks, 754 -> 535 lots

Current blocks are **25 frontage blocks + 2 typed remnants**. The 25 are 23 unsplit blocks plus
one split pair (`block_9686861c/alley_a` and `/alley_b`), i.e. exactly one successful rear-alley
carve: `alley_m = 58.14` and 16 lots take alley access / `rear_alley` garage. The two remnants are:

| Key | Area m² | Homes | Commons items | Gate 4 error |
|---|---:|---:|---:|---:|
| `remnant_6c3e9b8e` | 118.03 | 0 | 1 | 0.00000 |
| `remnant_e4f7d0bc` | 1.27 | 0 | 1 | 0.00000 |

The pinned 54 is the pre-union carve; `UNION-FIX` recorded 54 -> 11 blocks / 754 -> 479 lots, and
the settled alley/street carve then reached 25 frontage blocks / 535 homes (the two typed remnants
add 2 blocks and 0 homes). So the −27 blocks and −219 homes are **road/alley-exclusion and
frontage changes**, not remnant typing. The land those lots used to occupy is still present and
typed: 327 `commons` items plus 41 `gaps` inside the 25 frontage blocks, and every home that
remains is served (§6).

Zones are excluded exactly: park 4 200 + shops 5 400 = **9 600.00 m²**. `block_a883e82f` carries
one 735.52 m² hole (zone reserve inside a block), which is why the exact identity is
`usable + holes + reserve = boundary` rather than `usable + reserve = boundary`.

Former Gate-4 offenders, all clean now:

| Key | Before (wave-5 reports) | Now |
|---|---|---|
| `block_19d8977d` | 0.07282 | **0.00087**, no outside / overlap / untyped |
| `block_31149304` | 0.14396, 192.03 m² untyped | **0.00001**, no untyped row |
| `block_94a3b180` | 0.04788, 159.88 m² untyped | **0.00000**, no untyped row |
| `block_b15f463f` (pinned) | 1 overlap, 12.13 m², err 0.0146 | **key no longer exists** |

### 3.3 `courts`: 2 -> 4 blocks, 27 -> 30 lots

Current blocks are **2 frontage blocks + 2 typed remnants**:

| Key | Remnant | Area m² | Homes | Commons items | Items | Gate 4 error |
|---|---|---:|---:|---:|---:|---:|
| `block_7270388b` | no | 7 879.27 | 18 | 23 | 41 | 0.00002 |
| `block_e87a6fe3` | no | 5 968.47 | 12 | 25 | 37 | 0.00008 |
| `remnant_95cb20d9` | yes | 97.63 | **0** | 1 | 1 | 0.00000 |
| `remnant_e295c727` | yes | 49.66 | **0** | 1 | 1 | 0.00000 |

`UNION-FIX` kept the two frontage blocks and moved the fixture from 27 to 30 lots; the typed
remnants then added the two extra blocks (147.29 m² of commons, zero homes). The +3 homes are in
the same two frontage blocks, so they are a street-carve change, not remnant land.

## 4. Exact usable / reserve audit

`usable = Σ(block outer − hole union clipped to outer)`; `reserve = boundary − Σ block outer`; the
reserve attribution is sampled at the centre of a 3 m cell (a point in a block hole counts as
reserve). This is the COVERAGE-DIAG method, run on the exact fixture inputs above.

| Fixture | Boundary | Block outer | Holes | Usable | Reserve (exact) | Usable+holes+reserve | Zone excluded |
|---|---:|---:|---:|---:|---:|---:|---:|
| `grid_150` | 22 500.00 | 18 194.78 | 0.00 | **18 194.78** | **4 305.22** | 22 500.00 | 0.00 |
| `mixed_400` | 160 000.00 | 98 123.57 | 735.52 | **97 388.05** | **61 876.43** | 160 000.00 | 9 600.00 |
| `courts` | 19 200.00 | 13 995.02 | 0.00 | **13 995.02** | **5 204.98** | 19 200.00 | 0.00 |

Sampled reserve split:

| Fixture | Reserve sampled | Zone | Road | Neither ("other") | Cells |
|---|---:|---:|---:|---:|---:|
| `grid_150` | 4 347.00 | 0.00 | 4 347.00 | **0.00** | 483 |
| `mixed_400` | 62 631.00 | 9 720.00 | 52 911.00 | **0.00** | 6 959 |
| `courts` | 5 157.00 | 0.00 | 5 157.00 | **0.00** | 573 |

Sampling error vs exact reserve: +0.97 % (`grid`), +1.22 % (`mixed`), −0.92 % (`courts`); the
zone sample is +1.25 % of the exact 9 600.00 m². **No reserve cell is outside a zone or road
cutter on any fixture**, so there is no unexplained land. The mixed road figure is the sampled
share, not a second exact subtraction (bands/discs overlap by design; the exact union is not
re-derived here).

## 5. Cold / warm equality and cross-process stability

| Fixture | Signature | Second cold equal | Stage diff | Warm equal | Warm `tile_calls` | Warm reused | Graph reused |
|---|---|---|---:|---:|---:|---:|:---:|
| `grid_150` | `108040-97c735fd-b8f40aa1` | yes | `""` | yes | 0 | 3 of 3 | yes |
| `mixed_400` | `909302-ec7c7183-6bdb9dab` | yes | `""` | yes | 0 | 27 of 27 | yes |
| `courts` | `99859-b75cc9be-2b75db52` | yes | `""` | yes | 0 | 4 of 4 | yes |

The second cold result is built from a fresh snapshot; the warm result is
`PlanEvaluator.evaluate(same snapshot, cold)`. Both are byte-identical by `PlanGolden.signature()`;
`first_difference` is empty on every stage. The two probe processes produced identical
`AUDIT/COUNTS/DELTA/INPUT/WARM/BLOCK/GATE4/AREA/CONNECT` rows (`diff -u` exit 0), so these are
process-stable values, not one lucky run.

**`mixed_400` signature caveat.** `CP53-DEPENDENCY-REVIEW` recorded `904774-c2b26964-c779a816`
(and an earlier `901416-…`); the current tree gives `909302-ec7c7183-6bdb9dab` in both probe
processes and in `test.sh cp53_perf`. The earlier values are not reproducible now, so the tree
moved after that review. Re-confirm `909302` once the cp55 seeded run has settled before writing
it into the test; do not reuse `904774`.

## 6. Connectivity and access

Graph components are built from the evaluated street graph's real edges; lots count as served when
they carry `access_edge`, `frontage_edge`, or a non-empty frontage stretch (the same rule as
`test_lots_without_street_access_are_typed_commons`).

| Fixture | Graph components | Isolated nodes | Entries (in main) | Homes served / unserved | Alley-access homes | Frontage / remnant blocks |
|---|---|---|---:|---|---:|---|
| `grid_150` | 1 (10 nodes) | 0 | 2 / 2 | 48 / 0 | 0 | 2 / 1 |
| `mixed_400` | **2 (113 + 2 nodes)** | 0 | 3 / 3 | 535 / 0 | 16 | 25 / 2 |
| `courts` | 1 (22 nodes) | 0 | 2 / 2 | 30 / 0 | 0 | 2 / 2 |

The only non-main component is the single carved rear alley on `mixed_400`:

```
nodes: a:block_9686861c:a, a:block_9686861c:b
edge : a:block_9686861c/alley  (class alley)
```

Its endpoints lie on the block frontage, but they are new alley nodes and are not topologically
joined to the 113-node street component. All 535 homes are still served (16 via that alley), and
Gate 4 is unaffected; this is a **graph-representation observation**, not a cp53 pin failure. If
the design requires the alley to be a connected route in the street graph (rather than only a
frontage/access edge), the geometry lane should decide whether to attach the alley nodes or accept
the separate edge; this audit makes no change.

## 7. Pinned failures on this tree — all stale pins

`bash scripts/test.sh cp53_perf` → **131 assertions, 11 failures, exit 1**. Exact set:

```
COVERAGE grid_150: 0 of 3 blocks fail, worst 0.0001, 0 overlap pairs
COVERAGE mixed_400: 0 of 27 blocks fail, worst 0.0009, 0 overlap pairs
COVERAGE courts: 0 of 4 blocks fail, worst 0.0001, 0 overlap pairs
FAIL mixed Gate 4 pin:        got [], want ["block_b15f463f"]
FAIL grid_150 golden:         got 108040-97c735fd-b8f40aa1, want 111826-bd3bcab8-79589cf2
FAIL mixed_400 golden:        got 909302-ec7c7183-6bdb9dab, want 1185655-95c76c02-a160d976
FAIL courts golden:           got 99859-b75cc9be-2b75db52, want 79787-47e3e95f-437d2a27
FAIL grid_150 lot count:      48, want 53
FAIL grid_150 block count:    3, want 4
FAIL mixed_400 lot count:     535, want 754
FAIL mixed_400 block count:   27, want 54
FAIL courts lot count:        30, want 27
FAIL courts block count:      4, want 2
FAIL courts golden (live job): 99859-…, want 79787-…
```

That is 4 golden assertion lines (3 constants, `courts` repeated by
`test_a_live_job_is_not_cancelled`), 6 `PLAN_SHAPE` lines and 1 Gate-4 pin = 11. **No behavioural
assertion fails:** warm/cold equality, lot-edit re-tile, drag re-tile, supersede/threading,
partition/coverage and budgets all pass; every block reports `outside=0`, `overlaps=0`,
`untyped=0`; every lot is served. The Gate-4 expectation is stale in the strongest sense: the
pinned key `block_b15f463f` is not in the current block set, and no block fails.

## 8. Rebaseline values (proposed, not applied)

> **Superseded by `CP53-REBASELINE-PREP.report.md`.** The tiler changed at 13:04 (frozen hash
> `a8a83b78…`); the hashes below are from the 12:10 tree and are stale. The refresh holds the
> pin edit because `mixed_400` now fails Gate 4 on `block_94a3b180`.

If the seeded gate is accepted, the pins would become:

```
GRID_150_SIGNATURE := "108040-97c735fd-b8f40aa1"
MIXED_400_SIGNATURE := "909302-ec7c7183-6bdb9dab"    # re-confirm after the cp55 run settles
COURTS_SIGNATURE   := "99859-b75cc9be-2b75db52"

PLAN_SHAPE := {
    "grid_150":  {"lots": 48,  "blocks": 3},
    "mixed_400": {"lots": 535, "blocks": 27},
    "courts":    {"lots": 30,  "blocks": 4},
}
```

The mixed Gate-4 pin should become an empty expected list (or be replaced by the per-block
clean assertion); there is no key left to pin. **Nothing here was edited** — the test changes wait
for approval after the seeded results.

## 9. Checks and artifacts

| Check | Result |
|---|---|
| `check.sh` on `CP53-GOLDEN-AUDIT.probe.gd` | **OK**, 1 script, 0 parse failures |
| probe run 1 | exit 0 |
| probe run 2 | exit 0 |
| `diff` of the two processes' full audit rows | **exit 0** (identical) |
| `test.sh cp53_perf` | exit 1 — 131 assertions, 11 failures, all pins above |
| cp55 seeded run | **not run** (not duplicated) |
| full suite / fuzz | not run (per scope) |

Artifacts under `agent-runs/community-planner/wave-5/`:

* `CP53-GOLDEN-AUDIT.probe.gd` — read-only probe.
* `cp53_golden_audit_probe.log` / `.2.log` — the two full runs.
* `cp53_golden_audit_probe.rows` / `.2.rows` — the compared audit rows.
* `cp53_golden_audit_test.log` — the exact 11-failure run.
* This report and `CP53-GOLDEN-AUDIT.done`.

`git status` confirms this audit added no change to `tests/test_cp53_perf.gd` or
`systems/community/**`; the production diff shown by git is the pre-existing wave-5 working tree.
No commit, reset or other git write was performed.

## 10. Contract requests

**None.** No signature, schema or production behaviour was touched; this is a read-only audit.
