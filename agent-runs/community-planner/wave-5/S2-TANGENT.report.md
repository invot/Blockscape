# S2-TANGENT — the end join is measured on the line's own segment

- **Status:** DONE. Change confined to `AlleyCarver.gd` (plus the cp34 regression). No
  `PlanEvaluator`, `LotTiler` or `BlockExtractor` edit.
- **Tree:** `AlleyCarver.gd` 11:44:16, `tests/test_cp34_gaps_alleys.gd` 11:43:50,
  `BlockExtractor.gd` 11:43:25, `LotTiler.gd` 11:36:28, `PlanEvaluator.gd` 11:36:34
  (2026-12-11). Geometry owner is repairing road-loop extraction in parallel.

## 1. The change

`AlleyCarver.validate_alley_line()` measured both joins with the chord `(b - a)`, where `a`
and `b` are the line's first and last point. For a curated spine that is not the junction the
spine actually makes. It now measures each end on the line's **own end segment**:

```gdscript
var dir_a := (line[1] - line[0]).normalized()
var dir_b := (line[line.size() - 1] - line[line.size() - 2]).normalized()
var join_a := _join_deg(dir_a, FrontageLoop.tangent_at(loop, s_a))
var join_b := _join_deg(-dir_b, FrontageLoop.tangent_at(loop, s_b))
```

`carve()` now hands `validate_alley_line()` the **whole spine** instead of only its two
endpoints, so the validator has the adjacent points it needs:

```gdscript
var ends := validate_alley_line(block, spine, params)
```

- **Drawn straight alleys are unchanged.** A drawn alley is a two-point line; with two points
  `line[1] - line[0] == (b - a)`, so both joins are measured exactly as before. The public
  signature and all refusal codes are unchanged.
- **Depth and endpoint rules are untouched.** The 4 m endpoint tolerance, the
  `endpoint_off_frontage` / `endpoint_not_a_street` checks and the 45° floor are the same
  code; `_line_clearance()` still uses the chord `direction`, so the depth verdict cannot
  move.
- No new code string, no new public seam.

## 2. The counterexample that motivated it

A 120 × 70 m block whose top street is an arc 90 m high: the medial spine bends 20.6° and its
two ends approach the left/right streets at 44.9°, while the chord across the spine makes 90°.

| measure | value |
|---|---|
| spine points / max bend | 28 / 20.6° |
| chord vs end segment at each end | 45.1° |
| join measured on the chord (old) | 90.0° / 90.0° |
| join measured on the end segment (real) | **44.9° / 44.9°** |
| gate before the change | **ok** (accepted a 44.9° junction) |
| gate after the change | **refused `alley_join_too_sharp`** |

That is the exact failure the review predicted: the chord can be up to the bend angle away
from the real junction, and at apex 90 the difference crosses the floor.

## 3. Regression (cp34)

`test_a_curved_spine_is_judged_on_its_own_end_tangent` (+ `_curved_polygon()`,
`_curved_graph()`, `_curved_edge()`):

- the curved block extracts (1 block);
- `AlleyCarver.carve()` refuses it, `ok = false`;
- the refusal code is `alley_join_too_sharp`, not a split/depth/endpoint code;
- a straight **drawn** two-point alley across the four-street fixture still validates
  (`validate_alley_line(...).ok == true`), which pins the unchanged public behaviour.

Before the change the two `carve` assertions fail (the probe measured `gate_ok=true` at apex
90); after it, cp34 passes.

## 4. Results

| Check | Result | Exit |
|---|---|---|
| `tests/run_tests.gd -- cp34_gaps_alleys` | **201 assertions, 0 failures** (197 + 4 new) | 0 |
| `tests/run_tests.gd -- cp14_lot_tiling` | **130 assertions, 0 failures** | 0 |
| `tests/run_tests.gd -- cp45_presets` | **895 assertions, 0 failures** | 0 |
| `scripts/check.sh` | `500 scripts, 0 parse failures` | 0 |

cp14 and cp45 stay green: no preset or lot-tiling block is a curved spine whose end join was
passing on the chord.

## 5. Notes

- The S2-PLAYABLE fixture (straight spines, joins 90°) is unaffected and stays green with two
  alleys; see `S2-PLAYABLE.report.md`.
- The curved **drawn** alley is a two-point line by construction, so drawing a curve needs no
  change here; a future multi-point drawn alley would now be judged on its real ends, which
  is the intended behaviour.
