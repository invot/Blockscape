# STREET-REVIEW — CP3.2 test-only follow-up (final)

Scope: `tests/test_cp32_street_edit.gd` only, plus two probes and this report/done under
`agent-runs/`. **No production file edited** — not `StreetEditModule.gd`, not
`BlockExtractor.gd`, not `LotTiler.gd`, not the session. No git writes.

Result on the settled geometry: **`scripts/test.sh cp32` → 249 assertions, 0 failures, exit 0**
(5.5 s; was 212 / 6). `check.sh` on the test file: OK, 0 parse failures.

---

## 1. Review finding and what changed

The first cut defined `reserved = boundary − Σ block area`, which makes both area equations
reduce to "Σ lot area == Σ block area" — i.e. a second copy of per-block coverage. It could not
see dropped block land at all, because removing a block moves the reserve to meet it. That has
been replaced with a reserve built **from the street graph**, and the numbers now come from
sampled membership, not from the blocks.

### 1.1 Shift and snap checks (kept strict, unchanged from the previous cut)

* Raw geometry: both drag tests drive the gesture through `handle_pointer` with real
  `InputEventMouseButton` / `InputEventMouseMotion` events whose `shift_pressed` is `true`
  (`_pointer_button`, `_pointer_motion`, `_ground_hit`), so magnetism is suspended by the real
  pointer path and `AngleGuard.project(origin, neighbours, target)` remains the exact 0.01 m
  expectation.
* Magnetism: `test_an_unsuspended_drag_commits_at_the_magnetic_aim_the_guides_project` builds the
  aim with `AlignmentGuides.context()` + `AlignmentGuides.build()` from the evaluated result — not
  via the module helper — asserts the aim moved (`0.01 < offset ≤ 1.5 m`, `suspend == false`), and
  asserts the live preview and the commit both equal `AngleGuard.project(origin, neighbours, aim)`
  but not the raw target. Shift test and magnetic test are opposite expectations on the same
  drag (0.3577 m apart here), so neither can pass vacuously.
* One-history-entry, lots-follow, live==saved and undo-restores assertions are unchanged.

### 1.2 Gate 4 per surviving block (kept, made explicit)

`_block_gates(result)` runs `LotTiler.check_coverage(block, its_lots)` for **each** block that
holds lots, and each one is asserted `ok == true` on its own, with `area_error_ratio`, `outside`
and `overlaps` in the failure message. No block count is compared anywhere: the fixture's
10.38 m² `remnant_72b7be26` legitimately merges into its neighbour after a road edit, so 3 blocks
becoming 2 passes **only** because the surviving blocks each pass Gate 4 and the independent
membership check below still closes.

### 1.3 Independent reserve and usable membership from the graph

`_road_reserve(street_graph)` rebuilds the reserve the extractor is supposed to carve, using only
the graph:

* one band per car-class edge (`class` not `bike`/`walk`, `half_width > 0`) around the edge's own
  `points` polyline;
* one disc per junction whose radius is the widest incident `half_width`, centred on the graph
  node position.

Membership is decided by distance to those centrelines/discs (`_distance_to_polyline` over the
segments, `Geometry2D.get_closest_point_to_segment`), never by the extractor's polygons and never
by the returned blocks. `_check_extraction_conservation(result, label)` samples the boundary on a
2 m grid (2 448 points for the 150 x 150 fixture) and asserts, per state:

| Assertion | What it catches |
|---|---|
| every usable sample sits in a block | **dropped block land**: land the graph says is not road but no block covers (the case the old identity could not see) |
| no block covers a road sample | a block that keeps land the graph reserves as right-of-way |
| the grid found usable land | a degenerate fixture silently making the check empty |

Block membership respects holes (`LotTiler.block_holes`), so a zone/junction hole under a block is
not counted as covered land.

Boundaries of the oracle: band edges are polygons offset at the vertices (averaged tangent), up to
a few centimetres narrower than the constant-radius capsule used here. Samples within a 0.10 m
ring of a band/disc edge are therefore counted `ambiguous` and skipped (their count is in the
failure message). The ring was measured, not guessed: with 0.05 m the check reported exactly one
block-on-road sample per after-state at **0.057 m and 0.060 m** depth — two orders of magnitude
below a real overlap — and nothing else. Exact area conservation (0.00 m²) is left to the geometry
audit; this is a bounded membership check, not a re-derivation of Clipper.

### 1.4 Negative control (`CP32-CONSERVATION.probe.gd`)

```
PROBE intact new_failures=0 (expect 0)
PROBE dropped block area=10.38 new_failures=1 (expect > 0)
PROBE failure: control-dropped: every usable sample sits in a block, so no block land was dropped
               (3 bad of 4481): got 3, want 0
```

The intact evaluated result passes; removing the 10.38 m² remnant block from the same result makes
the check fail with 3 uncovered usable samples. So the assertion pair is not vacuous and does
detect the failure mode the review named.

## 2. Commands and results

| Command | Result |
|---|---|
| `bash scripts/check.sh res://tests/test_cp32_street_edit.gd` | **OK**, 1 script, 0 parse failures |
| `bash scripts/test.sh cp32` | **exit 0** — `tests: 249 assertions, 0 failures` (5.5 s) |
| `CP32-CONSERVATION.probe.gd` (`-s`, headless) | intact 0 failures; dropped remnant 1 failure — control passes |
| `CP32-DELTA.probe.gd` (kept from STREET-HANDOFF) | still the diagnosis record: magnetic aim 0.3577 m, Shift 0.000000 m |

No other suite was run: test-only change in one file, no production behaviour moved. The full
suite remains the integrator's gate.

## 3. Not done, deliberately

* No production edit; magnetism and the remnant merge are unchanged.
* No tolerance weakened on geometry: Gate 4 is the tiler's own `ok`, positions stay at 0.01 m.
  The only new tolerance is the explicit, measured 0.10 m ambiguity ring in the sampled oracle.
* No block-count, golden, gate or `PLAN_SHAPE` assertion.

## 4. Contract requests

**None.** Test-only change; no signature altered.
