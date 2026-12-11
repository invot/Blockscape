# ALLEY-FIX — CP3.4 Patches A and B, applied and measured

- **Status:** PASS on the approved scope. `AlleyCarver.gd` and `PlanEvaluator.gd` are patched,
  `tests/test_cp34_gaps_alleys.gd` has the two regressions, no other file was written.
- **Read-only elsewhere:** `LotTiler.gd`, `BlockExtractor.gd`, `FrontageLoop.gd`, release scenarios,
  gate tolerances and the CONTRACT files are untouched. No branch, worktree or git write.
- **Tree state for every number below:** `AlleyCarver.gd` / `PlanEvaluator.gd` 09:33, `LotTiler.gd`
  09:12, `BlockExtractor.gd` 09:21, `FrontageLoop.gd` 01:09, `StreetSynth.gd` 04:14
  (2026-12-11). Another lane is editing the kernel at the same time; see §6.

## 1. DESIGN eligibility review (Patch A)

DESIGN §6.4 step 2: "A block with `rear_alley` is split along its spine, **the medial line between
opposing frontages**, by an alley band. **The alley ends connect to streets at 45 degrees or more.**"

The loop only tags five kinds: `street`, `alley`, `boundary`, `zone`, `gap`
(`FrontageLoop._classify`). Of those:

| kind | eligible? | why |
|---|---|---|
| `street` | **yes** | carries a street-graph edge key; a real junction is possible |
| `alley` | **yes** | alley-to-alley joins are legal (`validate_alley_line` `_frontage_kind`) |
| `boundary` | **no** | empty `edge_key` by construction; no street to join at 45° |
| `zone` | **no** | no edge key |
| `gap` | **no** | no edge key |

`AlleyCarver.validate_alley_line()` already enforced exactly this for a drawn alley
(`_frontage_kind` accepts `KIND_STREET`/`KIND_ALLEY` only). `_opposing_pair()` was the outlier. The
old list also let a 28 m street stub pair with a 460 m boundary on the release scenario 2 block,
producing a 224 m diagonal spine and a false `alley_too_shallow`.

## 2. What changed

**`systems/community/generation/AlleyCarver.gd`** (+16/−3)

```gdscript
static func _buildable(kind: StringName) -> bool:
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY
```

with the DESIGN citation on `_opposing_pair()`'s doc comment. `_buildable()` has one caller
(`_opposing_pair`, two calls), so nothing else moves.

Both fallbacks in `alley_lots()` now tile a flag-cleared copy:

```gdscript
static func _not_an_alley_block(block: Dictionary) -> Dictionary:
	var out := block.duplicate()
	out["alley"] = false
	return out
```

- alley disabled by a `set_block_alley(off)` record, and
- carve refused (`ok == false`),

both call `LotTiler.tile(_not_an_alley_block(block), …)`. The caller's block is not mutated.

**`systems/community/pipeline/PlanEvaluator.gd`** (+6/−0), in `_carve_alleys()`'s refusal branch:

```gdscript
else:
	block["alley"] = false     # no alley edge exists; full_depth and the rear-line guide read this
	out.append(block)
	issues.append(_issue(&"alley_refused", &"advisory", …))
```

The refusal is still reported as the same advisory on the same block key.

**`tests/test_cp34_gaps_alleys.gd`** (+2 tests, +1 helper, +20 assertions): see §4.

## 3. Why both halves of Patch B are needed

`LotTiler.tile_with_stations()` does `p["full_depth"] = bool(block.get("alley", false))` and
`GapAlleyModule._rear_depth()` does the same check for its hover guide. A refused carve used to leave
`alley = true`, so the block tiled wedges to the far frontage and the HUD drew a rear line at the far
edge of a lane that does not exist. The flag now reflects the refusal; the fallback tiles at the
ordinary half-depth, and the advisory carries the player-facing reason.

## 4. Regressions added (cp34 only, as instructed)

1. `test_an_alley_needs_two_street_frontages_not_a_boundary`
   - A 120 × 70 block with **one** street (`_one_street_graph()`) and three boundary sides:
     `carve()` refuses `no_opposing_frontages`, zero halves. Before Patch A this fixture carved a
     35 m deep alley against the boundary — the release defect in miniature.
   - Control: the four-street fixture still carves, two halves, a real `class = alley` edge.
2. `test_a_refused_alley_clears_the_flag_and_tiles_at_ordinary_depth`
   - `rear_alleys = true`, `min_lot_depth_m = 60` forces `alley_too_shallow` on the framed block.
   - Asserts: no alley edge; `blocks[0].alley == false`; one `alley_refused` **advisory**; the
     fallback's lot keys are **exactly** those of the same plan with no alley at all; same lot count;
     coverage still `ok`.
   - This is the assertion that fails if the stale flag returns (full-depth tiling changes the keys).

## 5. Exact test results

| Suite | Patched | Baseline (same tree, only my 3 hunks reverted) |
|---|---|---|
| `scripts/check.sh` | **exit 0**, `500 scripts, 0 parse failures` | — |
| `scripts/test.sh cp34_gaps_alleys` | **191 assertions, 0 failures, exit 0** | — |
| `scripts/test.sh cp45_presets` | **887 assertions, 0 failures, exit 0** | 867 assertions, **2 failures**, exit 1 |
| `scripts/test.sh cp14_lot_tiling` | 131 assertions, **3 failures**, exit 1 | 131 assertions, **3 failures**, exit 1 |

- **cp45:** the two baseline failures are `alley_grid covers block_db7e1e4a (err 0.1942, untyped 0,
  overlaps 3, outside 0)` and `alley_grid area error on block_db7e1e4a is inside the invariant`. They
  are the boundary-paired alley this patch removes; with the patch both rows pass and the suite goes
  green. No preset lost a legitimate split.
- **cp14:** the 3 failures are identical in both columns and are a pre-existing `BlockExtractor`
  regression from another lane (its mtime is 09:21:26, after my last edit):
  `test_l_block_and_zone_hole` ("the zone is an explicit hole: got 0, want 1", and the lot covering
  it) and `test_coverage_rejects_a_lot_inside_a_zone_hole`. Those tests never call `AlleyCarver` or
  `PlanEvaluator`, and the failure set does not move when my hunks are reverted. Earlier in the
  session, before that kernel edit, the same suite was **130 assertions, 0 failures**.
- Earlier cp45 pair on the pre-09:21 tree (kept for the timeline): patched 831/2 vs baseline 819/2,
  same two rows. Superseded by the table above.

Baseline was measured by copying the two patched files aside, reverting only the three behavioural
hunks (`KIND_BOUNDARY` back in `_buildable`, the flag reset removed, `alley_lots` fallbacks tiling the
raw block), running the suites, then restoring the patched bytes and verifying `md5sum -c`.

## 6. Post-fix scenario 2 (evidence, current tree)

Probe: `agent-runs/community-planner/wave-5/ALLEY-HANDOFF.probe.gd`, log `ALLEY-FIX.probe.log`.

The geometry lane changed the street graph and block extraction while this task ran; the release
fixture no longer produces the `block_a4a86021` measured in `ALLEY-HANDOFF.report.md`. As of this
tree:

| Fact | Value |
|---|---|
| block | `block_5fa3faa2`, **11 616.90 m²**, **0 holes**, 66 ring vertices, 685.21 m loop |
| frontage | 300 m `boundary` + 384.78 m of `street` across 13 stretches (bulb ring, trunk, `g:grid:r0:r0`) |
| alley flag / edges | **false / 0** (Patch B) |
| items | 49 = **16 lots + 33 commons** |
| coverage | err **0.00000**, outside **0.00 m²**, overlaps **0.00 m²** |
| Gate 4 | **0 blocking issues** (the plan now commits) |
| carve | **`split_not_clean`** |

The carve's chosen pair is now `(4, 9)` — both **34.69 m `g:grid:r0:r0`** stretches, street × street,
opposing 0.988, score 34.69; spine 12.00 m, band 72.00 m², and the split does not return 2 pieces.
This refusal is **independent of Patch A**: boundary pairs top out at 30.72 on this block, so the
street × street pair wins under either rule.

Two things for the scenario/alley owner, not fixed here:

1. The winning pair is the **same edge key on both sides** (`g:grid:r0:r0`), which DESIGN's "opposing
   frontages" arguably should reject; with a distinct-edge rule the next pairs are (3,8) 15.29 and
   (4,12) 30.34. That rule is not in the approved patch.
2. `split_not_clean` from a 12 m spine on a 11 616 m² block: the band cut produces a piece count other
   than 2. Worth a diagnostic (the carve could report the piece count) before anyone calls the
   fixture an alley plan.

Flag control on the same block: `alley = true` tiles **50** items (15 lots / 35 commons), `alley =
false` **49** (16 / 33); both coverage-clean. The one-item difference is the stale full-depth wedge,
now gone from the production result (49).

## 7. Not run / not mine

- `scripts/test.sh cp55_repro` and `cp55_invariants` (release scenarios, out of scope). **Expected
  consequence:** scenario 2's `alley_blocks >= 1` assertion was passing only because the refused block
  kept `alley = true`; with Patch B it now observes 0 and will go red, which is the truthful state.
  The release owner should assert alleys on a fixture whose block has two real opposing street
  frontages.
- Do not reuse `ALLEY-HANDOFF.report.md` §2/§7 numbers: they describe the pre-09:21 block
  (`block_a4a86021`) and are superseded by §6 here.

## 8. Suggestions

1. Review scenario 2's acceptance: it needs a plan with two **distinct** street frontages, or an
   explicit "no alley on this block" expectation. The current block's best pair is the same edge on
   both sides and the split is not clean.
2. Consider a distinct-edge rule in `_opposing_pair` (same one-line place as Patch A). Not applied —
   outside the approval.
3. Give the owner of `BlockExtractor` the cp14 zone-hole red (three assertions, reproduced with my
   patch reverted). It is the only red in the targeted set and it blocks a clean cp14.
4. Re-run `cp14`, `cp34`, `cp45` after the geometry lane settles; the kernel is still moving.
