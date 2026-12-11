# ALLEY-ENDS — the connected-end invariant is now enforced in `carve()`

- **Status:** DONE. Small change inside `AlleyCarver.gd` using the **existing** public
  `AlleyCarver.validate_alley_line()`; no new code string, no new seam, no `PlanEvaluator.gd`
  change. The original four-street fixture still carves; the boundary-ended lane is refused.
- **Regression:** one new cp34 test (`test_an_alley_whose_spine_ends_on_the_boundary_is_refused`,
  with a four-street control) plus a `_two_street_graph()` fixture.
- **Tree:** `AlleyCarver.gd` and `tests/test_cp34_gaps_alleys.gd` 11:12:52; `BlockExtractor.gd`
  11:08:36, `LotTiler.gd` 11:08:48, `PlanEvaluator.gd` 09:33:18 (2026-12-11). Every run below is on
  that tree; no transient reverts.

## 1. The change

`carve()` built the spine from two opposing frontages and then only checked split and depth. The
spine's ends are the alley's real junctions, but nothing looked at them, so a block with two
opposing streets and boundary on the other two sides produced a lane whose both ends open onto
country. After the spine check, `carve()` now runs the same rule a drawn alley uses:

```gdscript
var ends := validate_alley_line(block, PackedVector2Array([spine[0], spine[spine.size() - 1]]), params)
var ends_code := StringName(str(ends.get("code", &"")))
if not bool(ends.get("ok", false)) and ends_code != &"alley_sliver":
	return _refused(String(ends_code), block)
```

- The refusal code is the validator's own code (`endpoint_not_a_street`, `endpoint_off_frontage`,
  `alley_join_too_sharp`, `too_short`, `not_across_the_block`) — nothing new is invented, and the
  issue row keeps the existing `alley_refused` advisory shape.
- `alley_sliver` is deliberately left to the existing half-based depth check: `_line_clearance()`
  measures perpendicular to the chord, which can disagree with `_frontage_depth()` on a curved
  spine, and depth is already validated two lines later. This keeps the gate about **connectivity
  and join angle only**.
- `validate_alley_line` was already public for the editing tools, so no new seam is added.

## 2. What it changes in practice (measured)

| Block | before the gate | after the gate |
|---|---|---|
| two opposing streets, boundary sides (120 × 70) | carve ok — split 2, depths 35/35, ends `endpoint_not_a_street` | **refused `endpoint_not_a_street`**, no halves |
| four streets (cp34 fixture) | carve ok | **carve ok**, 2 halves, alley edge `class = alley` |
| one ring street on all four sides (same edge key) | carve ok | **carve ok**, both pairs still valid; same-edge pairs are not banned |
| one street, three boundary sides | refused | refused (unchanged, `no_opposing_frontages`) |

Probe (`ALLEY-ENDS.probe.log`): `synthetic_2street carve_ok=false reason=endpoint_not_a_street`;
`synthetic_4street` 2 valid candidates, `carve_ok=true`; `synthetic_ring_street` 2 valid
same-edge candidates, `carve_ok=true`.

No valid four-street or ring geometry is lost; the only behaviour removed is the dead-end lane.

## 3. Exact test outcomes

| Suite | Result | Exit |
|---|---|---|
| `tests/run_tests.gd -- cp34_gaps_alleys` | **197 assertions, 0 failures** (191 before + 6 new) | 0 |
| `tests/run_tests.gd -- cp14_lot_tiling` | **130 assertions, 0 failures** | 0 |
| `tests/run_tests.gd -- cp45_presets` | **898 assertions, 0 failures** | 0 |
| `scripts/check.sh` | `500 scripts, 0 parse failures` | 0 |

- cp34's 6 new assertions: refusal ok=false, reason `endpoint_not_a_street`, no halves, plus the
  four-street control carving ok into 2 halves.
- cp14 is green: no preset or lot-tiling block carves an alley whose ends leave the street network,
  which is the expected real-world result (the gate only refuses boundary-ended spines).
- cp45 is green now (898/0). The `courts / block_23f3465c outside 2` failure recorded in
  `ALLEY-REVIEW.report.md` is gone with the geometry lane's 11:08 `LotTiler`; `courts` has
  `rear_alleys = false`, so the ends gate is not on that path either way.

## 4. Not done / deferred

- **Ranked pair fallback:** still not added. `ALLEY-REVIEW.report.md` showed 0 valid candidates at
  any rank in every fixture and preset; with the ends gate, `carve()` can now only ever accept a
  pair whose ends connect, so the fallback still has no case that needs it.
- **Curved spines and `alley_sliver`:** the perpendicular-vs-half depth disagreement is documented
  in the comment; if a curved alley ever needs its own depth verdict, that is a separate change to
  `_line_clearance`/`_frontage_depth`, not this gate.

## 5. Files

- `systems/community/generation/AlleyCarver.gd` — ends gate in `carve()`.
- `tests/test_cp34_gaps_alleys.gd` — `_two_street_graph()`, the new regression and its control.
- `agent-runs/community-planner/wave-5/ALLEY-ENDS.probe.log` — probe output.
