# ALLEY-REVIEW — pair selection, end connections, and whether a fallback is justified

- **Status:** REVIEW COMPLETE. **No production change** — the focused measurement does not prove a
  valid lower-ranked candidate anywhere, so the ranked fallback is not added. Patch A, Patch B and
  the cp34 regressions from `ALLEY-FIX.report.md` are preserved untouched.
- **Files written:** this report, `ALLEY-REVIEW.done`, `ALLEY-REVIEW.probe.gd` and
  `ALLEY-REVIEW.probe.log` (read-only probe, no production path).
- **No transient reverts** of shared sources were used for this review.
- **Tree at the final runs:** `AlleyCarver.gd` / `PlanEvaluator.gd` 09:33, `BlockExtractor.gd`
  09:45:19, `LotTiler.gd` **09:56:22**, `tests/test_cp34_gaps_alleys.gd` 09:13:48 (2026-12-11).
  The geometry lane kept editing the kernel during the review; see §7.

## 1. The question and the rule applied

The earlier fix proposed validating `_opposing_pair()` candidates in ranked order, instead of
committing to the top-scoring pair blind. Per this task, that is added **only if a focused test proves
a valid next candidate is otherwise missed**.

A candidate is "valid" here only when all three hold:

1. **split** — the alley band cuts the block into exactly two pieces, each ≥ `MIN_HALF_AREA_M2` (40 m²);
2. **depth** — both halves reach `min_lot_depth_m` from the spine (`AlleyCarver`'s own measure);
3. **ends** — `AlleyCarver.validate_alley_line()` accepts the spine's two ends: each end on a
   street/alley frontage, joining at ≥ 45°, with the minimum depth clearance. This is the CP3.4
   requirement ("joins street to street or street to alley at 45 degrees or more") and DESIGN §6.4 step 2.

Every pair the current `_buildable()` allows (street/alley only, after Patch A) was ranked by the same
score `_opposing_pair()` uses, and each was run through spine → band → subtract → depth → end check.

## 2. Verdict: no valid lower-ranked candidate exists

| Fixture | candidates | split ok | depth ok | ends ok | **valid** | carve today |
|---|---|---|---|---|---|---|
| release scenario 2 (current block) | **0** | 0 | 0 | 0 | **0** | refuses `no_opposing_frontages` |
| synthetic 4-street (120 × 70) | 2 | 2 | 2 | 2 | **2** | carves, top pair valid |
| synthetic 1-street (120 × 70) | 0 | 0 | 0 | 0 | **0** | refuses `no_opposing_frontages` |
| synthetic 2-street (top+bottom only) | 1 | 1 | 1 | 0 | **0** | **carves** (see §4) |
| synthetic ring street (one key, 4 sides) | 2 | 2 | 2 | 2 | **2** | carves, both pairs valid |
| preset `alley_grid` (`rear_alleys = true`) | 66 | 5 | 2 | 4 | **0** | refuses `split_not_clean` |
| preset `courts` (`rear_alleys = false`) | 94 | 10 | 3 | 0 | **0** | refuses `split_not_clean` |
| preset `garden_suburb` (`rear_alleys = false`) | 11 | 4 | 0 | 0 | **0** | refuses `split_not_clean` |

**No fixture has a valid candidate at any rank.** A ranked fallback would therefore change no
outcome, and it is not added. The current behaviour (top pair, then one refusal reason) is adequate
for these shapes.

Scenario 2's current block is the boundary-frontage shape Patch A was written for: 13 845.5 m², ring
491.3 m, stretches `street 28.2 @ g:bulb:trunk:0`, `boundary 460.0`, `street 3.1 @ g:bulb:trunk:0` —
zero eligible pairs, refusal `no_opposing_frontages`.

## 3. Same-edge pairs must NOT be banned (checked, as asked)

The synthetic ring-street block gives a 120 × 70 block four street stretches that all carry **one**
edge key (`ring:0`). Both pairs are valid:

- rank 1: top × bottom, 120 m / 120 m, spine 120 m, 2 pieces, depths 35/35, ends OK;
- rank 2: left × right, 70 m / 70 m, spine 70 m, 2 pieces, depths 60/60, ends OK.

`_opposing_pair()` picks rank 1 and `carve()` succeeds. A categorical "same `edge_key` is invalid"
rule would wrongly refuse this legitimate ring-street geometry (and any curved street that fronts a
block on two sides). No such rule is added. This is exactly why the review checked the geometry
before banning anything.

## 4. Latent gap found: `carve()` does not validate the ends

> **Addendum:** fixed in `ALLEY-ENDS.report.md` — `carve()` now runs `validate_alley_line()` on the
> spine's two ends (refusal code `endpoint_not_a_street`); the four-street and ring fixtures stay
> green, cp34 197/0, cp45 898/0.


The 2-street block (top and bottom streets, boundary on the other two sides) has one candidate:

```
rank 1 score=120.00 pair=0/2 keys=s_top/s_bottom spine=120.00 pieces=2 depths=[35.0, 35.0]
ends=endpoint_not_a_street  split=true depth=true ends_ok=false VALID=false
-> carve_ok=true
```

`carve()` splits and measures depth, but never applies the end rule, so it accepts an alley whose two
ends land on the **plan boundary** — a dead-end lane, contrary to DESIGN §6.4 step 2. This is not a
pair-selection bug (there is no valid candidate to fall back to), and it is **not fixed here**: an
end gate would refuse alleys on blocks with boundary sides, which is a behaviour change outside this
task's conditional. Recommended follow-up, in `AlleyCarver.carve()` after `_spine()`:

```gdscript
var ends := validate_alley_line(block, PackedVector2Array([spine[0], spine[spine.size() - 1]]), params)
if not bool(ends.get("ok", false)):
    return _refused("ends_not_on_a_street", block)   # or the ends code
```

Measured risk of that change: in this review only the 2-street synthetic and the ring would be
affected (the ring already passes); the 4-street fixture, cp14, cp34 and all presets already fail or
pass on split/depth first, so it would not change their carve result today.

## 5. Presets — no legitimate split is lost

`alley_grid` declares `rear_alleys = true` and has 66 ranked street pairs. Five split cleanly, two
reach the depth, four join ends legally, but **none does all three**, so `carve()` refusing it is
correct. `courts` and `garden_suburb` do not ask for alleys (`rear_alleys = false`); their refusal is
irrelevant to the release. The cp34 suite still proves a real alley split end to end (below).

## 6. Exact test outcomes (targeted, current tree)

| Suite | Result | Exit |
|---|---|---|
| `scripts/test.sh cp14_lot_tiling` | **130 assertions, 0 failures** | 0 |
| `tests/run_tests.gd -- cp34_gaps_alleys` | **191 assertions, 0 failures** | 0 |
| `tests/run_tests.gd -- cp45_presets` | 830 assertions, **1 failure** | 1 |

- cp14 is green again: the geometry lane's `BlockExtractor` edit (09:45:19) fixed the zone-hole
  regression that was red earlier. No alley file is on that path.
- cp34 is green with the two regressions added in `ALLEY-FIX.report.md` (Patch A's one-street refusal
  and Patch B's flag/depth test); a real four-street alley still carves.
- cp45's single failure is `courts covers block_23f3465c (err 0.0008, untyped 0, overlaps 0,
  outside 2)` on `LotTiler.gd` 09:56:22. `courts` has `rear_alleys = false` (measured in §5), so
  `_carve_alleys` never carves there and neither Patch A nor Patch B is on that path; the same suite
  was 887/0 on `LotTiler` 09:12. It is a kernel (geometry-lane) regression, not this patch.
- `scripts/check.sh` last ran green with these patches (`500 scripts, 0 parse failures`, 09:20).

Note on commands: `scripts/test.sh` was used for cp14; the cp34/cp45 runs use the same
`tests/run_tests.gd` runner directly (`-- <filter>`), because the class-cache refresh plus three
sequential engine launches exceeded the 10-minute tool budget during the kernel churn. The filtered
runner is exactly what `test.sh` invokes inside.

## 7. Geometry-lane blocker (stopped here, as instructed)

`BlockExtractor.gd` and `LotTiler.gd` changed repeatedly while this review ran (09:21 → 09:36 →
09:38 → 09:42 → 09:45 → 09:56). Consequence: scenario 2's block alternated between
`block_5fa3faa2` (11 616.9 m², 0 holes, real grid row) at 09:24 and `block_a4a86021`
(13 845.5 m², 460 m boundary frontage) at 09:46, and cp45 moved from 887/0 to 830/1 on the 09:56
`LotTiler`. The alley verdict above does not depend on either variant:

- the boundary variant has **0** candidates (Patch A);
- the grid variant has 33 candidates, **0** valid (measured at 09:24, same probe);
- every preset has 0 valid candidates.

With the kernel still moving, further pair-selection work would be measuring a tree that no longer
exists, so this review stops at the attribution in §6 rather than chasing the `courts` row.

## 8. Suggestions

1. Decide on the ends gate in `carve()` (§4) as its own small CP3.4 change, with the 2-street
   regression and the `ends_not_on_a_street` code; it is the one real correctness gap this review
   found.
2. Give the `courts` outside-2 failure to the `LotTiler` owner (09:56), with `courts` /
   `block_23f3465c` as the repro.
3. If scenario 2 is meant to show rear alleys, its fixture still needs two real opposing street
   frontages and a clean band split; the current block has neither. Assert an alley only there.
4. Re-run cp14/cp34/cp45 once the kernel settles; the numbers above are pinned to the mtimes in the
   header.
