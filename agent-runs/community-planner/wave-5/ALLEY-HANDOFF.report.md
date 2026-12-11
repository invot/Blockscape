# ALLEY-HANDOFF — Wave 5 release scenario 2, CP3.4 owner handoff

> **Superseded in part:** the approved fixes and the post-fix measurements are in
> `ALLEY-FIX.report.md`. The geometry lane changed `BlockExtractor`/the street graph at 09:21, so
> scenario 2's block is no longer `block_a4a86021`; §2/§7 here describe the pre-fix tree and the
> refusal analysis that motivated Patch A.

- **Status:** FINDING + proposed patch. **Production read-only** — no production file was written,
  no branch/worktree, no git command of any kind.
- **Checkout:** `D:/projects/Blockscape`, `main`, shared with other lanes (see §7: `LotTiler.gd` was
  edited by another lane at 09:01 while this was being measured).
- **Grant used:** read `systems/community/**`, `tests/test_cp55_repro.gd`, `docs/community-planner/DESIGN.md`;
  one temporary probe under `systems/community/generation/dev/`, **removed after use** (the `.uid`
  too; the directory no longer exists). The probe + raw log now live in this wave folder as evidence.
- **One-line answer:** the carve refuses with **`alley_too_shallow`**, but the pair it chose is
  bogus — a 28.16 m entry-trunk stub against the **460 m community boundary**. The shallow half is
  12.91 m against the 15.0 m minimum. The minimal correct fix is to stop treating a `boundary`
  stretch as a rear-alley frontage (`AlleyCarver._opposing_pair`). With that rule the block has no
  valid pair at all and refuses honestly (`no_opposing_frontages`). **No alley fix can make scenario 2
  commit**: Gate 4 refuses it on `in_hole` lot area, not on the alley.

## 1. What the handoff asked

> "It commits 3 lots and zero rear_alley, block_a4a86021 alley=true but no alley edges. Find exact
> carve refusal, geometry and minimal correct fix."

All three parts are measured below: the refusal is §2, the geometry §2–§3, the proposed fix §4
(with the stale-flag defect in §5 and the scenario-level conclusion in §6).

## 2. Exact carve refusal (measured, one Godot process, scenario 2 fixture)

Fixture: `tests/test_cp55_repro.gd::_scenario_two_plan()` — 140 × 100 m, `grid`, seed 9,
`rear_alleys = true`, `greenway = true`, one road entry at edge 0 / t = 0.5, `perimeter_street = false`.

`AlleyCarver.carve(block_a4a86021, params)` returns:

```
ok=false  reason="alley_too_shallow"
issue={code: &"alley_too_shallow", severity: &"advisory",
       reason: "Rear alley refused: alley too shallow.",
       target_key: &"block_a4a86021"}
```

The same refusal is produced with `rear_alleys = false` — the carve itself never reads that flag, only
the evaluator's decision to call it does.

### 2.1 The block

| Fact | Value |
|---|---|
| key | `block_a4a86021` |
| area | **13 845.49 m²** (the 14 000 m² boundary minus 154.5 m² of band) |
| holes | **23** (the greenway paths) |
| outer ring | 15 vertices, **491.29 m** |
| blocks in the plan | **1** |
| lots/items in the plan | **52** (49 `commons`, **3** `lot`) |
| alley edges in the graph | **0** |

### 2.2 The frontage loop (the carve's only input)

| # | length | kind | edge_key | class |
|---|---|---|---|---|
| 0 | **28.16 m** | `street` | `g:bulb:trunk:0` | `collector` |
| 1 | **460.00 m** | `boundary` | *(empty)* | `boundary` |
| 2 | **3.13 m** | `street` | `g:bulb:trunk:0` | `collector` |

Total street-tagged frontage: **31.29 m of 491.29 m (6.4 %)**. The 460 m boundary stretch is the whole
rectangle perimeter; the 31.29 m are the notch the entry trunk cuts into it. The bulb ring itself is a
**hole**, and `FrontageLoop.build()` parameterises the outer ring only, so the block has no interior
street frontage to pair.

### 2.3 Every pair the carve could choose

`_opposing_pair()` scores `min(len_a, len_b) * (-n_a · n_b)` and accepts `-n_a · n_b >= 0.2`:

| pair | lengths | opposing | score | accepted |
|---|---|---|---|---|
| 0 × 1 | 28.16 m street × 460.00 m **boundary** | 0.988 | **27.81** | **yes** |
| 0 × 2 | 28.16 m × 3.13 m, both `g:bulb:trunk:0` | −0.000 | 0.00 | no |
| 1 × 2 | 460.00 m boundary × 3.13 m street | 0.156 | 0.49 | no |

There is exactly one accepted pair, and one half of it is the plan boundary.

### 2.4 What that pair produces

| Fact | Value |
|---|---|
| spine | 9 points, **224.16 m**, from ≈(1.55, −40.24) to (0, 50) — a diagonal across the block |
| alley band | 18 vertices, 1 187.21 m², half width 3.00 m |
| split | **2 pieces** |
| piece A | 9 542.44 m², measured frontage depth **60.51 m** |
| piece B | **3 179.52 m²**, measured frontage depth **12.91 m** |
| threshold | `AlleyCarver.DEFAULT_MIN_LOT_DEPTH_M = 15.0` (the plan carries no `min_lot_depth_m`) |
| verdict | `12.91 < 15.0` → `alley_too_shallow` |

So the refusal is arithmetically correct **for the pair it picked**, and the pair is wrong.

### 2.5 What the commit reports

`CommunityTransaction.prepare()` on the repro fixture (the 08:50 `cp55_repro` run, before the 09:01 `LotTiler` edit):

```
stage=prepare ok=false counts={lots: 3, roads: 10, street_m: 172.3}
reason="Block 'block_a4a86021' has 27.6 m² of lots outside its buildable area."
blocking[0] code=coverage_incomplete gate=parcels target=block_a4a86021
```

"Commits 3 lots" is exactly this `counts.lots = 3`: the three sellable lots, all three fronting
`g:bulb:trunk:0`; the other 49 items are `commons`, demoted by `LotTiler._demote_unserved()` because
they front the boundary with an empty edge key. `rear_alley = 0` because no lot fronts an alley —
there is no alley.

## 3. Why the pair is wrong (code + contract)

`AlleyCarver._opposing_pair()` filters with `_buildable()` (lines 122/129), and `_buildable()`
(line 193) is:

```gdscript
static func _buildable(kind: StringName) -> bool:
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY or kind == FrontageLoop.KIND_BOUNDARY
```

`KIND_BOUNDARY` is right for *lot* frontage (`LotTiler._buildable`, same list, keeps perimeter lots
typed) but wrong for an *alley*: DESIGN §6.4 step 2 says the alley spine is "the medial line between
opposing frontages" and "the alley ends connect to **streets** at 45 degrees or more". The module's
own drawn-alley validator already encodes the correct rule — `AlleyCarver.validate_alley_line()`
accepts only `KIND_STREET`/`KIND_ALLEY` at each end (`_frontage_kind`), and Gate 3 refuses a join
below 45°. A `boundary` stretch carries an **empty edge key** by construction (`FrontageLoop._classify`),
so no alley end can ever join it.

The 224.16 m diagonal spine and the 9 542/3 180 m² split are the direct consequence: pairing a 28 m
stub with a 460 m side produces a "medial line" that is not between two frontages at all.

## 4. Proposed minimal fix — Patch A (AlleyCarver.gd, CP3.4)

Two lines of behaviour, one predicate:

```gdscript
static func _buildable(kind: StringName) -> bool:
	# An alley ENDS on a street or another alley (DESIGN §6.4 step 2, Gate 3), so a
	# `boundary` stretch — no edge key, no junction — is never one half of the pair.
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY
```

`_buildable()` is used **only** by `_opposing_pair()` (verified: three references in the file, two
calls there, one definition), so nothing else moves. If the name reads too broadly after this, rename
it `_alley_frontage()`; the behaviour is the same.

Measured effect on scenario 2: the accepted-pair table becomes empty → `carve()` returns
`no_opposing_frontages` before any band/spine work, and the misleading `alley_too_shallow` (and the
1 187.21 m² diagonal band) disappear. No alley edge is produced either way; the difference is a
truthful diagnosis and no bogus geometry.

Expected effect on existing fixtures (reasoned, **not run here** — see §8): every fixture that
currently carves has two real opposing streets (`s_bottom`/`s_top` in the CP1.4 fixture, the 150 × 150
two-entry control), and those pairs outscore any boundary pairing because the boundary sides are
perpendicular (`opposing < 0.2`). The 120 × 24 shallow fixture still pairs its two streets and still
refuses `alley_too_shallow`, which is what its test asserts. Run after applying:

```bash
bash scripts/test.sh cp14_lot_tiling
bash scripts/test.sh cp34_gaps_alleys
bash scripts/test.sh cp55_repro     # still red for the reason in §6, not for this
```

## 5. Secondary defect — a refused carve leaves `alley = true` on the block

`PlanEvaluator._carve_alleys()` stamps the decision **before** carving and never resets it:

```gdscript
var wanted := AlleyCarver.alley_enabled(block_key, params, overrides)
if wanted != bool(block.get("alley", false)):
	block["alley"] = wanted                    # stamped even if the carve below refuses
...
var carve := AlleyCarver.carve(block, params)
if bool(carve.get("ok", false)):
	... halves ...
else:
	out.append(block)                          # parent keeps alley = true, no alley edge
```

Two readers trust that flag:

- `LotTiler.tile_with_stations()` → `p["full_depth"] = bool(block.get("alley", false))`, i.e. a block
  with **no** alley is tiled with wedges reaching the full chord instead of half of it.
- `GapAlleyModule._rear_depth()` (`alley|boundary|zone` → chord, otherwise half), i.e. the hover guide
  draws the rear line at the far edge of a block that has no alley.

Measured on scenario 2 (09:02 tree, same block, same params, only the flag flipped):

| `block.alley` | items | lot / commons | coverage error | outside (`in_hole`) | overlaps |
|---|---|---|---|---|---|
| `true` (today) | **52** | 3 / 49 | 0.00071 | **8.51 m²** (2 rows) | 0.00 m² |
| `false` (what the block is) | **37** | 3 / 49 | 0.00073 | 8.51 m² (2 rows) | 0.00 m² |

So the stale flag adds **15 spurious full-depth items** but does not create the `in_hole` land. It also
makes `result["blocks"][i]["alley"] = true` while `alley_edges = 0` — which is exactly why the repro's
`alley_blocks >= 1` assertion passes on a plan that has no alley.

**Proposed Patch B (one line, `PlanEvaluator._carve_alleys`, CP2.2/CP3.4-followup file):**

```gdscript
else:
	block["alley"] = false        # no alley edge exists; full_depth and the rear-line guide read this
	out.append(block)
```

The `alley_refused` advisory still tells the player the toggle was refused. Prefer this over a
`LotTiler` guard (`full_depth` gated on `alley_edge_key`) because the HUD rear-line guide reads the
same flag; the `LotTiler` guard would fix the geometry but leave the guide wrong. A guard in
`LotTiler` is still worth adding as hardening, because `AlleyCarver.alley_lots()` has its own refusal
path that re-tiles the parent with the flag still on.

## 6. Why scenario 2 still will not commit (the real blocker is not the alley)

Gate 4 refuses on **`outside` land**, not on coverage ratio:

- coverage error 0.00071 (0.071 %) is **inside** DESIGN §6.4's 0.5 % slack;
- the two blocking rows are `commons_50` and `commons_51`, each **4.26 m² `in_hole`**, totalling
  **8.51 m²** on the 09:01 tree (27.65 m² over 9 rows on the 08:55 tree — see §7);
- the same rows exist with `rear_alleys = false`, and with `block.alley = false`, so they are not an
  alley artifact: lots/commons straddle the 23 greenway holes.

And the fixture cannot produce a rear alley even with Patch A applied:

- the plan graph has **10 edges, 114.50 m of centreline** (9 `collector`, 1 `local`) for a
  14 000 m² boundary — a single road entry runs a trunk to a bulb (`StreetSynth`, area < 15 000 m²),
  and the bulb is a **hole** in the one block;
- that block is **98.9 % of the plan** and 93.6 % of its frontage loop is `boundary`;
- `perimeter_street = true` does **not** change the block or the refusal (measured: same 13 845.5 m²,
  same 23 holes, same `alley_too_shallow`; only lot geometry moves — 47 items, 5.92 m² outside).

Consequences for the release test, which no alley change addresses:

1. `tests/test_cp55_repro.gd::test_scenario_two_rear_alley_commit` asserts `alley_blocks >= 1` and
   `alley_lots > 0`. This fixture has **one block with no two street frontages**, so the assertion is
   unsatisfiable by construction. The scenario needs a plan whose streets split the area (two road
   entries, or the 150 × 150 two-entry control that already carves), or the assertion must move to
   such a fixture. That is a scenario/QA decision plus a CP1.3 question (why a one-entry `grid` leaves
   a single boundary-frontage block), not an `AlleyCarver` bug.
2. 49 of the 52 items are `commons`: `_demote_unserved()` is doing exactly what it was built to do —
   those bands front the boundary. Making them lots is a street-generation/frontage question
   (CP1.3), not an alley one.

Bottom line: **Patch A stops the lie; Patch B stops the stale flag. Neither makes scenario 2 commit.**
The commit blocker is the `in_hole` land, and the missing alleys are a symptom of a plan with no
interior street frontage.

## 7. Measurement drift (important for whoever reads the numbers)

The tree is shared and moved while measuring:

- `LotTiler.gd` mtime **2026-12-11 09:01:17** — another lane's edit landed between this task's two
  probe runs. `AlleyCarver.gd` (07:49), `BlockExtractor.gd` (07:25), `FrontageLoop.gd` (01:09) and
  `PlanEvaluator.gd` (06:26) did not move.
- The **carve facts are identical in both readings** (block area, 23 holes, 3 stretches, chosen pair,
  spine 224.16 m, 9 542.44/3 179.52 m², depth 12.91 m) because none of those files changed.
- The **coverage facts moved** with `LotTiler`:

| reading | tree | items | error | outside | overlaps |
|---|---|---|---|---|---|
| 08:50 repro run | before 09:01 | 52 | 0.00236 | 9 rows / 27.65 m² | 3 / 8.46 m² |
| 09:02 probe run | after 09:01 | 52 | 0.00071 | 2 rows / 8.51 m² | 0 / 0.00 m² |

The 09:02 numbers were re-measured three times in a row with identical results, so they are stable
for the tree at that mtime. Treat the `LotTiler` numbers as "as of 09:01"; re-run the probe after the
next kernel edit instead of reusing them.

## 8. Reproduction

```bash
# the release repro (slow, whole file)
bash scripts/test.sh cp55_repro

# this handoff (one process, no class-cache refresh)
"$(bash scripts/godot.sh)" --headless --path . -s \
  res://agent-runs/community-planner/wave-5/ALLEY-HANDOFF.probe.gd
```

- Probe: `agent-runs/community-planner/wave-5/ALLEY-HANDOFF.probe.gd` (read-only; it never writes).
- Raw output: `agent-runs/community-planner/wave-5/ALLEY-HANDOFF.probe.log`.
- The probe prints, per block: area/holes/ring/stretches, the full pair table, the spine/band/split,
  the carve verdict, the flag-on/flag-off tiling comparison, and the Gate 4 verdict for
  `perimeter_street` off/on.
- The `-s` run still logs the pre-existing `SCRIPT ERROR: Compile Error: Identifier not found: EventBus`
  (a `GapAlleyModule` dependency outside the probe's path) and `Convex decomposing failed!` from
  `LotTiler._convex_parts`; both pre-date this task and the probe exits 0.

## 9. Ownership / what was touched

| Path | Owner | This task |
|---|---|---|
| `systems/community/generation/AlleyCarver.gd` | CP3.4 | read; **Patch A proposed only** |
| `systems/community/pipeline/PlanEvaluator.gd` | CP2.2 / CP3.4 follow-up | read; **Patch B proposed only** |
| `systems/community/generation/LotTiler.gd` | kernel (CP1.4) | read only; not edited (another lane edited it at 09:01) |
| `systems/community/generation/dev/ALLEY-HANDOFF.probe.gd` | temporary | **created and removed** (`.uid` too) |
| `agent-runs/community-planner/wave-5/ALLEY-HANDOFF.*` | this handoff | created |
| everything else | — | untouched |

No git command was run. `git status` shows the lane's pre-existing modified/untracked files plus this
report, the probe and its log; no production file carries a change from this task.

## 10. Recommended order

1. Confirm ownership of `AlleyCarver.gd` (CP3.4) and `PlanEvaluator.gd` (CP2.2) — both are dirty in the
   working tree from other work.
2. Apply Patch A, then run `cp14_lot_tiling`, `cp34_gaps_alleys` and the two-entry alley fixtures.
   Expect scenario 2 to report `no_opposing_frontages` and no alley.
3. Apply Patch B (or the `LotTiler` guard) so a refused block reports `alley = false` and tiles at the
   correct depth; re-run `cp55_repro` and confirm the 15 extra items are gone.
4. Take the scenario-2 fixture question to the release owner: a rear-alley acceptance test needs a
   plan with two opposing street frontages. Then the `in_hole` land (8.51 m² now, 27.65 m² before the
   kernel edit) needs a `LotTiler`/hole clipping owner; it is the actual commit refusal.
