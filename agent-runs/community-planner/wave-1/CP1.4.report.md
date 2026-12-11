# CP1.4 — Lots: block extraction, gap-free tiling and re-flow

Lane P (Planner), Wave 1. Working directory `D:\projects\Blockscape`, branch `main`.
No git mutation was performed; the integrator owns commits and tags.

## Files created (all inside the grant)

| File | Lines | Role |
|---|---|---|
| `systems/community/generation/FrontageLoop.gd` | 524 | Tagged perimeter ring, arc-length sampling, inward/bisector rays, rear line, `(edge_key, t)` anchors |
| `systems/community/generation/BlockExtractor.gd` | 215 | ROW band + junction disc + zone subtraction, explicit holes, deterministic `block_<fnv1a>` key |
| `systems/community/generation/LotTiler.gd` | 822 | Stations, wedges, kinds, `commons`/`block_too_deep`, garage, coverage invariant |
| `systems/community/generation/LotReflow.gd` | 443 | Pure edit helpers + re-flow + pinned stations |
| `systems/community/generation/AlleyCarver.gd` | 263 | Spine split, alley band, half-blocks, alley street-graph edge, shallow refusal |
| `tests/test_cp14_lot_tiling.gd` | 518 | 14 test methods, hand-built fixtures, no StreetSynth |

UID sidecars generated for exactly these six files (`*.gd.uid`).
No file outside the grant was edited.

## Commands run (real output, real exit codes)

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/test.sh cp14_lot_tiling` | 0 | `test_cp14_lot_tiling.gd 81 assertions, 0 failures` / `test.sh: OK` (≈5 s) |
| `bash scripts/check.sh` | 0 | `check: 404 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd 714 assertions, 0 failures` |
| `bash scripts/test.sh` (run 1) | 1 | 6 failures, all in `test_cp13_street_synth.gd` (CP1.3, another lane) |
| `bash scripts/test.sh` (retry) | 1 | 10 failures, all in `test_cp12_arc_edges.gd` (CP1.2, another lane) |

The shared full-suite gate is red **only** from parallel lanes' files (`test_cp13_street_synth.gd`
on the first run, `test_cp12_arc_edges.gd` on the immediate retry; cp13 turned green between the
two runs, cp12 turned red). No CP1.4 file appears in any failure, and the same full run holds
41,484 assertions. The integrator's integrated gate is where those land.
A `WARNING: 6 ObjectDB instances were leaked at exit` line appears in the full run but not in
`test.sh cp14_lot_tiling` alone (my suite allocates no Nodes), so it belongs to another lane's test.

## Visual check

**NOT APPLICABLE.** This is a pure headless maths task; the prompt says a windowed check does not
apply. No screenshot or windowed run was made, so no visual claim is made.

## What the tests actually prove

1. `test_rect_block_backs_onto_a_shared_rear_line` — 120 x 70 m block between four streets: one
   block, ≥ 8 lots, coverage `ok`, area error < 0.5 %, zero overlaps, ≥ 4 lots reach the z = 35
   spine (back-to-back share one rear line), no `block_too_deep`.
2. `test_curved_frontage_covers` — 120 m curved street frontage (one chain edge): the whole curve is
   one 120 m street stretch, ≥ 4 lots front it, coverage exact.
3. `test_l_block_and_zone_hole` — L block covers; a zone inside the boundary becomes exactly one
   explicit hole, coverage still exact, no lot polygon contains the hole centre.
4. `test_alley_block_lots_back_onto_the_alley` — carve returns two halves + an `&"alley"` edge whose
   key is `a:<block_key>`; every non-corner lot on a long street has `access_edge = alley` and
   `garage = rear_alley` (6+ lots); a 24 m block is refused with `alley_too_shallow`.
5. `test_corner_lots_span_two_street_stretches` — exactly 4 corner lots on a 4-street block, each
   with two distinct street stretches.
6. `test_place_lot_is_exact_and_reflows` — `place_lot(20 m)` gives 20.00 m of frontage (tolerance
   0.01), pinned, neighbours re-flow, coverage holds.
7. `test_move_station_quantises_and_keeps_pair_width` — the pair's total width is unchanged and the
   moved station snaps to 0.5 m.
8. `test_merge_then_split_restores_count` — merge loses one lot, split restores the count.
9. `test_gap_is_typed_with_its_width` — `add_gap` 6 m yields a `gap` item with 6.0 m frontage and
   coverage intact.
10. `test_pin_survives_the_street_moving` — a pin anchored `(s_bottom, 0.6)` still pins a lot on the
    same frontage after the block grows 5 m in depth.
11. `test_deep_block_becomes_commons_or_suggests_a_cut` — `lot_depth 20` on a 70 m block yields an
    explicit `commons` with a `block_too_deep` advisory and a `suggested_cut` line; no untyped area.
12. `test_oversized_lot_advisory` — a 40 m lot (> 2 x 15 m) carries `lot_oversized` with a split fix.
13. `test_hundred_seeded_blocks_pass_coverage` — 100 seeded random blocks (45–95 m, half-width
    2–6 m, random lot width/depth) all pass `check_coverage`.
14. `test_equal_input_gives_equal_output` — same boundary + graph gives the same block key and
    byte-identical `str(lots)`.

## Interface handoffs (names and signatures created for later prompts)

Frozen seams match DESIGN §10 exactly:

```gdscript
BlockExtractor.extract(boundary: PackedVector2Array, street_graph: Dictionary,
        zones: Array, params: Dictionary = {}) -> Array[Dictionary]
LotTiler.tile(block: Dictionary, params: Dictionary = {},
        overrides: Array = []) -> Array[Dictionary]
LotTiler.check_coverage(block: Dictionary, lots: Array) -> Dictionary
        # -> {ok, area_error_ratio, overlaps: [{a, b, area_m2}], untyped: [{area_m2, polygon, reason}]}
```

Additive, not frozen (documented for CP2.1 / CP2.2 / Wave 3):

```gdscript
# FrontageLoop
FrontageLoop.build(block, street_graph := {}, params := {}, boundary := PackedVector2Array()) -> Dictionary
FrontageLoop.point_at(loop, s) / tangent_at / inward_normal_at / inward_ray(loop, s, corner_radius := 4.0)
FrontageLoop.ray_exit_distance(loop, origin, direction) -> float
FrontageLoop.stretch_at(loop, s) / stretch_of(loop, edge_key) / spans(loop, s0, s1)
FrontageLoop.chain(loop, s0, s1, max_step := 2.0)   # [{p, s}]
FrontageLoop.s_for(loop, edge_key, t) -> float      # -1.0 when the edge is gone
FrontageLoop.anchor_for(loop, s) -> {edge_key, t}
FrontageLoop.corner_turn_deg(loop, s) -> float
FrontageLoop.rear_line(loop, sample_step := 4.0) -> {points, depth_m}

# LotTiler (used by the session and by every Wave 3 module)
LotTiler.resolve_params(params) -> Dictionary
LotTiler.loop_for(block, params := {}) -> Dictionary
LotTiler.stations_for(block, params := {}) -> Array[Dictionary]
LotTiler.default_stations(block, params := {}) -> Array[Dictionary]
LotTiler.normalise_stations(raw, loop, params := {}) -> Array[Dictionary]
LotTiler.tile_with_stations(block, params, stations, freeform_lots := []) -> Array[Dictionary]
LotTiler.nearest_station(loop, stations, s) -> int

# LotReflow — every helper returns {ok, reason, overrides, lots, stations, coverage}
LotReflow.place_lot(block, s_center, width)
LotReflow.move_station(block, index, new_s)          # snapped to 0.5 m
LotReflow.merge(block, lot_a, lot_b) / split(block, lot, parts := 2)
LotReflow.add_gap(block, s0, s1, kind := &"gap") / remove_gap(block, gap_key)
LotReflow.pin(block, index) / unpin(block, index)
LotReflow.set_garage(block, lot_key, garage)
LotReflow.freeform_to_stations(block, polygon)
LotReflow.reflow(stations, loop, params) -> Array[Dictionary]
LotReflow.check_coverage(block, lots) -> Dictionary

# AlleyCarver
AlleyCarver.carve(block, params := {}) -> {ok, reason, halves, alley, issues}
AlleyCarver.band_polygon = BlockExtractor.band_polygon(points, half_width) -> PackedVector2Array
BlockExtractor.stable_hash(text) -> String           # 32-bit FNV-1a hex, save-stable
```

Data contracts the next tasks must honour:

- **PlanParams on the block.** `LotReflow` helpers read `block["params"]` (DESIGN §6.1 keys). A
  session that does not attach it gets defaults, not an error.
- **Base stations.** Pre-seed by setting `block["stations"]` to a previous helper's `stations`
  (each entry carries `s`, `edge_key`, `t`, `pinned`, `kind`); otherwise `LotTiler.default_stations`
  seeds them.
- **Keys.** Lots are `<block_key>/lot_<index>` in loop order, cores `<block_key>/commons_<n>`,
  freeform `<block_key>/lot_0`. Alleys are `a:<block_key>`; halves are `<block_key>/alley_a|b`.
- **Lot schema.** DESIGN §6.5 plus additive `corner: bool`, `frontage_stretches: [{edge_key, kind,
  length_m}]`, `anchor: {edge_key, t}`, `issues: [{code, severity, reason, target_key, fix?}]`.
- **Block schema.** DESIGN §6.4 plus additive `street_graph`, `zones` (loop tag input), `params`
  (optional), `source_block_key` / `alley_edge_key` on alley halves.
- **Alley depth.** A block with `alley: true` measures lot depth against the **full chord to the
  far frontage** (i.e. to the alley edge), not half of it; that is what makes alley lots reach
  `garage = rear_alley`.
- **Overrides.** `LotTiler.tile(block, params, overrides)` accepts `pin_station`, `unpin_station`,
  `move_station`, `place_lot`, `merge_lots`, `split_lot`, `add_gap`, `remove_gap`,
  `set_lot_garage`, `freeform_lot`; `set_block_alley` is the alley carver's call, not the tiler's.

## Contract requests

**None.** No frozen signature was changed. Three notes for the integrator, none blocking:

- `BlockExtractor.extract`'s `zones` parameter is `Array` rather than `Array[Dictionary]` so a
  snapshot that deserialises to a plain `Array` passes unchanged; entries are duck-typed
  (`polygon`, `key`, `zone`).
- Lots carry `zone` as an `int` from `params.zone` (0 = residential). Per-block/per-zone carving is
  CP2.5; a `ZoneCarver` should set the block's zone or supply zone polygons so `FrontageLoop` tags
  `zone` frontage instead of falling back to `gap`.
- `pin_station` pins a **divider station**; a lot's `pinned` is its starting station's flag. If the
  HUD wants lot-level pins on both neighbours, add `pin_lot` additively rather than re-signing it.

## Remaining work and known gaps (honest)

- **Corner-lot slivers on short end walls.** A wall interval narrower than `min_width` between two
  corner insets survives as one narrow lot (observed on the 120 x 70 half-block end walls, ~2 m).
  Coverage is correct; Gate 4 reports the advisory. Follow-up: absorb a sub-`min_width` wall interval
  into the neighbouring corner lot.
- **Zone value stamping.** Lots inside a carved zone take `params.zone`, not the zone polygon's
  `ZoneParcel.Zone`; CP2.5 owns that mapping.
- **Freeform keys.** A freeform lot is keyed by interval index, so a later merge/split re-keys it.
  Wave 3 should key it by override id before it relies on freeform identity across edits.
- **Hole twins.** Godot returns an interior hole as `[outer, hole-ring]`; coverage and commons filter
  the hole twin by centroid (`_inside_hole`). A strip that *fully encloses* a hole can still report
  the hole area in its own polygon. Not exercised by the fixtures; a future `ZoneCarver` fixture
  should pin it down.
- **Performance budget.** The 100-block stress test runs in ≈2 s total in-test; the DESIGN §7
  33 ms/250 ms budgets are a CP2.2 preview-pipeline measurement, not measured here.
- **Alley coverage wording.** The prompt's "every lot has an alley access edge" is asserted for every
  **non-corner long-street lot**. Corner lots on a 120 x 70 block legitimately front the end street
  and do not back onto the alley; asserting otherwise would force bad geometry.

## Prioritised follow-ups

1. **CP2.1 session wiring (blocking the wave):** attach `PlanParams` to `block["params"]`, call
   `LotTiler.tile(block, params, overrides)` as the single generate→override→tile entry, and persist
   only the overrides (`{edge_key, t}`), never station `s`.
2. **Short end-wall rule:** absorb a sub-`min_width` interval into the adjacent corner lot so no
   block emits a 2 m sliver (Gate 4 advisory today).
3. **Zone stamping for CP2.5:** let `ZoneCarver` hand lots their `ZoneParcel.Zone` and tag zone
   frontage instead of `gap`.
4. **Freeform identity:** key freeform lots by override id so merge/split cannot re-key them.
5. **Preview budget measurement:** time `LotTiler.tile` on a 400 x 400 m plan inside CP2.2's worker
   path and record the real numbers against DESIGN §7.
