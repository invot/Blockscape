# S2-ALLEY-CHECK — S2-R2 under the endpoint gate (read-only)

- **Scope:** read-only follow-up to `ALLEY-ENDS` and the wave-6 `RELEASE-FIXTURES` S2-R2 fixture.
  No production or test file was edited. Only this report, its `.done`, `S2-ALLEY-CHECK.probe.gd`
  and `S2-ALLEY-CHECK.probe.log` were written.
- **Tree measured:** `AlleyCarver.gd` 11:12:52 (endpoint gate), `BlockExtractor.gd` 11:08:36,
  `LotTiler.gd` 11:08:48, `PlanEvaluator.gd` 09:33:18 (2026-12-11). Every number below is from this
  snapshot; the kernel has moved since the wave-6 measurement.
- **Fixture reproduced exactly:** 180 × 120 m rectangle, entries edge 0 and edge 2 at
  t = 0.2 / 0.5 / 0.8 (ROAD), `pattern grid`, `seed 9`, `rear_alleys true`, `greenway true`.
  Identical results on this snapshot; the wave-6 verify re-run on the same snapshot now also prints
  `alley_edges=[]` for seeds 1 / 9 / 42.

## 1. Verdict: S2-R2 no longer has two clean connected cuts — it has **zero**

| Claim | wave-6 (older kernel, pre-gate) | now (this tree, with gate) |
|---|---|---|
| blocks / lots | 9 / 101 | **9 / 99** |
| alley edges | 2 — `a:block_20e0e4c3`, `a:block_79e5eeda` | **0** |
| alley-access lots | 17 (11 `garage = front`) | **0** |
| carve ok | 2 | **0 of 9** |
| land: coverage bad / overlaps / outside | 0 / 0 / 0.00 m² | **1 / 0 / 0.00 m²** |

The two former "cuts" are exactly the two blocks the gate now refuses, and both were
**dead-end lanes**: split and depth passed, but the spine's ends stopped on the plan boundary.

```
block_20e0e4c3 kinds=[street 0.1, boundary 33.9, street 28.8, street 20.8, street 18.1, street 48.8]
  pair=2/5  gate=endpoint_not_a_street  join=87.5°/24.5°  pre_gate_split_depth=true
block_79e5eeda kinds=[street 20.2, street 26.4, boundary 32.9, street 40.8]
  pair=1/3  gate=endpoint_not_a_street  join=68.9°/74.3°  pre_gate_split_depth=true
```

`pre_gate_split_depth=true` is a re-run of `carve()`'s split + depth steps without the gate: both
blocks would carve, so **the gate is the change that removed the two alley edges** — and it is
right to: each spine runs between two vertical street strips and ends on the boundary, so both
lanes would be dead ends (DESIGN §6.4 step 2, and the same rule the fixture's own Gate 3 uses).

The other seven refusals are **not** gate-caused (`pre_gate_split_depth=false`):
`no_opposing_frontages` 2, `split_not_clean` 2, `endpoint_off_frontage` 2, `too_short` 1. The
gate's codes appear only where the pair split cleanly and the ends failed.

`cover_bad = 1` is new on this snapshot and is a kernel result (one block has no lot covering it);
it is independent of the gate, which only reduces lots. Worth the kernel owner's attention.

## 2. The garage question is moot on this tree (and the earlier 11/17 was a mis-specified check)

With zero alley edges there are no alley-access lots, so the "11 of 17 report `garage = front`"
red cannot be reproduced now. The mechanism that produced it is still worth recording for when
cuts return, because the wave-6 acceptance was stricter than the code's rule:

- `LotTiler._make_lot()` sets `access_edge := frontage_edge` first, so a lot whose **frontage** is
  the alley already has `access_edge` starting `a:`; its garage stays `p.garage` (`front`).
- `garage` becomes `rear_alley` only when `_nearest_alley()` finds an alley at the lot's **rear
  point** (`LotTiler.gd:576-583`).
- Counting "lots whose `access_edge` starts `a:`" therefore mixes lots that **front** the lane with
  lots whose **rear** reaches it. Only the second group owes `rear_alley`.
- Handoff line for the `LotTiler` owner if they want the distinction enforced at the source:
  `LotTiler.gd:576-583` (`_make_lot`, `access_edge`/`garage` decision) — no change requested by
  this read-only check.

## 3. Chord vs real end tangents in the gate (asked)

`validate_alley_line()` measures the join with `direction := (b - a).normalized()`, i.e. the
**chord** from the first to the last point. The gate passes exactly the two spine ends, so the
join is chord-based, not local-end-segment-based. Measured on this fixture:

| spine | bend (max segment-to-segment) | chord vs end segment | join chord | join local |
|---|---|---|---|---|
| `block_20e0e4c3` | 0.0° | 0.0° / 0.0° | 87.5 / 24.5 | 87.5 / 24.5 |
| `block_79e5eeda` | 0.1° | 0.0° / 0.0° | 68.9 / 74.3 | 68.9 / 74.3 |
| `block_b9fb6fb8` (split_not_clean) | 7.7° | 1.5° / 6.3° | 60.1 / 60.2 | 61.6 / **53.9** |
| `remnant_7c047f43` (split_not_clean) | 1.6° | 1.9° / 2.1° | 68.0 / 67.0 | 69.9 / 64.9 |

- On S2-R2 the two gate refusals are **position** codes (`endpoint_not_a_street`), not angle codes,
  so the chord measurement did not decide them.
- On a curved spine the chord can differ from the end tangent by 6.3° here (53.9° vs 60.2° at the
  same end) — enough to cross the 45° floor on a sharper bend. This is a real seam, not a
  regression: the gate is stricter/looser than the physical junction by up to the bend angle.
  Suggested (not applied, read-only): measure each end from its own segment
  (`line[1] - line[0]` and `line[last] - line[last-1]`) in `validate_alley_line()`. For the drawn
  two-point alley the two are identical, so it only changes generated curved spines.

## 4. Normal-player candidate (measured alternatives)

Six entry-only layouts were tried on this tree, all with `rear_alleys true`, `pattern grid`,
`seed 9`, and the endpoints recorded (8-12 entries, 120 × 90 up to 240 × 160, greenway on and off):

| Candidate | blocks | lots | alley edges | blocks whose pair passes split+depth (`pre_gate`) |
|---|---|---|---|---|
| C1 180×120, 2 entries per side | 11 | 98 | **0** | 0 |
| C2 180×120, 2 bottom/top + 1 left/right (cross) | 6 | 91 | **0** | 1 (ends off-frontage) |
| C3 160×120, 2 per side | 9 | 96 | **0** | 0 |
| C4 240×160, 3 per side | 19 | 195 | **0** | 1 (ends on boundary) |
| C5 180×120, 2 per side, greenway off | 11 | 98 | **0** | 0 |
| C6 120×90, 2 per side, greenway off | 6 | 63 | **0** | 0 |

So the blocker is **not** the gate for these layouts: most blocks fail `split_not_clean`
(`pre_gate = 0`). Example: the interior cell of C1 (`block_5bb42e83`) has five street stretches and
no boundary, but the alley band does not split it cleanly. On this snapshot, entry-only rectangles
produce blocks that are too irregular for a medial spine.

**Suggested candidate that preserves DESIGN and the gate:** use the **four-street city block**
shape as the alley fixture — a block with a street on all four sides, which is exactly the shape
cp34 proves carves and joins at 90°. For a player that means drawing a road grid through the area
(not only entry stubs on the boundary) so an interior block is genuinely bounded by four streets;
the cp34 120 × 70 four-street block is the reference geometry. If the release fixture must stay
entry-only, then the S2-R2 claim should be "no rear alley is carved through a dead end" (0 alley
edges today), not "two alleys"; the 180 × 120 entry grid cannot honestly produce two connected
alleys on this kernel.

## 5. Reproduction

```
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/S2-ALLEY-CHECK.probe.gd
```

Probe (read-only; `SceneTree`, loads the pipeline scripts, no autoloads) writes
`S2-ALLEY-CHECK.probe.log`: the S2-R2 block table, the gate/end results per block, the lot split
(frontage-on-alley vs rear-on-alley) and the six candidate summaries.
