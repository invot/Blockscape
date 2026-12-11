# CP1.4 follow-up — short end walls (#2) and freeform identity (#4)

Lane P (Planner), Wave 1 follow-up. Working directory `D:\projects\Blockscape`, branch `main`.
No git mutation; the integrator commits and tags. No sibling file was touched: only
`systems/community/generation/LotTiler.gd`, `systems/community/generation/LotReflow.gd` and
`tests/test_cp14_lot_tiling.gd` changed.

## 1. Short end-wall sliver absorbed (#2)

**Where.** `LotTiler.default_stations` now runs `_absorb_short_walls(loop, seeds, min_width)`
between the seeded corner insets and the even-fill pass.

**Rule.** For two consecutive corner-inset seeds of *different* corners whose gap is shorter than
`min_width` and longer than zero, the earlier corner lot extends across the wall and the wall divider
disappears:

- `first.s = second.s` (the earlier corner's after-inset moves onto the later corner's
  before-inset), the later seed is dropped, `first["wall_join"] = true`, and the anchor is
  recomputed as `(edge_key, t)` for the new position.
- The fill pass skips any interval touching a `wall_join` seed, so neither side of the absorbed
  wall receives interior lots. Both corner lots keep their identity, their two street stretches and
  their `corner: true` flag.
- **No pin can be lost:** absorption only ever sees freshly generated seeds; when the caller supplies
  `block["stations"]` (an edited plan, a drag preview, a previous helper's `stations`) the tiler goes
  through `normalise_stations` and never reaches this function.
- **Coverage is preserved by construction:** the station set still partitions the perimeter — one
  divider fewer, no reordering, no gap opened.

Observed effect: the 120 x 70 m block carved into two alley halves used to emit two 2.0 m lots on
each end wall; it now emits none.

## 2. Freeform lots keyed by stable override identity (#4)

**Where.** `LotTiler.freeform_identity(polygon) -> String` and
`LotTiler.freeform_key(block_key, record) -> StringName`; `_make_lot` takes an optional
`key_override`; `LotReflow.freeform_to_stations` mints an `id` on its override record.

**Key form.** `<block_key>/freeform_<identity>`, where `identity` is `record["id"]` when the override
carries one, otherwise `"h" + FNV1a32` over the polygon's millimetre-rounded vertices
(`"%.3f,%.3f"` joined by `;`). The key therefore does not depend on the lot's index, so a merge,
split, pin or station edit elsewhere cannot re-key a freeform lot, and `set_lot_garage` can address it
across edits. `LotReflow._lot_index` returns `-1` for a freeform key, so `merge`/`split` refuse an
identity they cannot re-key instead of corrupting it.

**Schema.** DESIGN §6.4 block keys and §6.5 lot keys are unchanged. The only new key form is the
freeform one above; `wall_join` is an internal station flag that never reaches a lot or a save. No
frozen signature changed.

## 3. Evidence (real runs, real exit codes)

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/test.sh cp14_lot_tiling` | 0 | `106 assertions, 0 failures` (was 81; +2 methods) |
| `bash scripts/check.sh` | 0 | `check: 404 scripts, 0 parse failures` |
| `bash scripts/test.sh architecture` | 0 | `714 assertions, 0 failures` |
| `bash scripts/test.sh` | 0 | `41,802 assertions, 0 failures` (shared suite green at this run) |

**Absence checks** (each regression would pass vacuously otherwise):

- With `_absorb_short_walls` disabled, the new test fails exactly as intended:
  `no sub-min_width sliver remains in block_.../alley_a: got 2, want 0` (and `alley_b`), exit 1.
  The call was restored and re-verified at `LotTiler.gd:164`.
- With freeform keying removed, `_freeform_key_in()` finds no `/freeform_` key and the assertions
  `the freehand lot carries a freeform key` / `not by its position in the lot list` fail.

New tests: `test_short_end_wall_is_absorbed_without_a_sliver`,
`test_freeform_lot_key_is_a_stable_override_identity` (plus the `_freeform_key_in` fixture helper).

Windowed: **NOT APPLICABLE** (pure headless maths). No visual claim is made.

## 4. Handoff #1 — CP2.1 session wiring (exact)

The session owns the pipeline order **generate → apply overrides in order → tile → validate**. The
tiler is the only entry point; do not re-implement stations in the session.

```gdscript
# PlanEvaluator / session synchronous path (CP2.1, consumed again by CP2.2).
var params: Dictionary = plan.to_snapshot()["params"]                 # DESIGN §6.1 PlanParams
var graph: Dictionary = StreetSynth.generate(boundary, entries, params, existing)  # §6.3
var zones: Array = plan_zone_dicts()                                  # [{key, polygon, zone}]
var blocks: Array = BlockExtractor.extract(boundary, graph, zones, params)

var lots: Array = []
var block_issues: Array = []
for block in blocks:
    block["params"] = params                                          # LotReflow reads this dict
    if bool(block.get("alley", false)):
        var carved: Dictionary = AlleyCarver.carve(block, params)
        if not bool(carved["ok"]):
            block_issues.append_array(carved["issues"])               # alley_too_shallow etc.
            continue
        for half in carved["halves"]:
            half["params"] = params
            lots.append_array(LotTiler.tile(half, params, overrides_for(half["key"], plan)))
        continue
    lots.append_array(LotTiler.tile(block, params, overrides_for(block["key"], plan)))
```

- `overrides_for(block_key, plan)` returns the plan's stored override records **in storage order**,
  filtered by `block_key` (records with no `block_key` apply to every block, which is why
  `_matches_block` tolerates the missing key). Pass them unchanged; `tile` applies
  `pin_station`, `unpin_station`, `move_station`, `place_lot`, `merge_lots`, `split_lot`,
  `add_gap`, `remove_gap`, `set_lot_garage`, `freeform_lot` itself.
- **Persist overrides only.** Do not save `stations`: they are generated positions plus the
  internal `wall_join` flag. Keep them in memory per revision for drag previews and hand them back
  via `block["stations"]` (each entry `{s, edge_key, t, pinned, kind}`); `LotTiler.normalise_stations`
  re-resolves `(edge_key, t)` against the current loop.
- **Live edit path.** Wave 3 modules call `LotReflow.*`, which already returns
  `{ok, reason, overrides, lots, stations, coverage}`; record `overrides` as one history entry via
  `ctx.apply_edit(record_list, label)` and reuse the returned `lots` for the preview frame.
- **Gate 4.** `LotTiler.check_coverage(block, lots)` per block: `ok == false` → a **blocking**
  `parcels` issue; `untyped` non-empty should never fire (it is a tiler bug, surface it as blocking
  with the block key as `target_key`); `overlaps` is diagnostic.
- **Counts for the HUD.** `lots.size()` (homes are CP2.5's), gaps = `kind == &"gap"`, path =
  `&"path"`, area = Σ `area_m2`, alley length = the alley edge's `points` length. All money stays
  `int` cents; the tiler never quotes.
- **Keys to store.** `<block_key>/lot_<i>`, `<block_key>/commons_<n>`,
  `<block_key>/freeform_<id|h…>`, `<block_key>/alley_a|b`, alley street edge `a:<block_key>`.
  `block_key` is `block_<fnv1a of sorted frontage edge keys>` — keep it verbatim in overrides.

## 5. Handoff #3 — CP2.5 zone stamping (exact)

Today, by design:

- `FrontageLoop._classify` tags a ring segment `zone` only when the segment midpoint is inside a
  zone polygon supplied through `params["zones"]` (or `zones` handed to `BlockExtractor.extract`,
  which forwards it into the loop build).
- `LotTiler._kind_for_stretch` maps `zone` frontage to `gap`, so no lot fronts a zone edge.
- Every lot's `zone` is `int(params.get("zone", 0))` — a `ZoneParcel.Zone` value, never a StringName.

What CP2.5 must do:

1. Pass the zone dictionaries to extraction: `BlockExtractor.extract(boundary, graph, zones, params)`
   with each entry `{key: StringName, polygon: PackedVector2Array, zone: int}`; they are subtracted
   and become explicit `block["holes"]` (already tested).
2. If `ZoneCarver.carve(blocks, zones)` rebuilds a loop, build it with the zones in scope:
   `FrontageLoop.build(block, graph, {"zones": zones})` (the `zones` key is read by the classifier;
   `block["loop"]` otherwise wins).
3. Stamp the zone on the lots: either set `params["zone"] = int(zone_parcel.zone)` before
   `LotTiler.tile(block, params, …)` for a block wholly inside one zone, or post-stamp
   `lot["zone"] = int(zone_parcel.zone)` per lot for a mixed block. There is deliberately **no** new
   `tile` parameter; a per-lot zone argument would be a contract request.
4. Map `ZoneParcel.Zone` ints 0..4 (RESIDENTIAL, COMMERCIAL, CIVIC, INDUSTRIAL, PARK — `skills/04`
   §1) directly; the lot schema's `zone` is that int.
5. If a zone should own real lots instead of a `gap` band, that changes wedge kinds: write it as a
   follow-up CR naming `_kind_for_stretch` rather than editing it from CP2.5.

Also for CP2.4: `frontage_edge`/`access_edge` on each lot are street-graph edge keys, and
`anchor: {edge_key, t}` is the stable station reference — use them for `ZoneParcel.frontage_dir` /
`access_dir` instead of re-deriving from world positions.

## 6. Handoff #5 — CP2.2 preview budget measurement (exact)

Nothing about the timing budget is measured by this lane; only the stress test's wall time (≈5 s for
100 blocks including two engine startups) is known. Measure it inside the preview path:

```gdscript
# PlanEvaluator.evaluate(snapshot, previous) — inside the worker, around the whole generation:
var started := Time.get_ticks_usec()
var blocks := BlockExtractor.extract(boundary, graph, zones, params)
var extract_us := Time.get_ticks_usec() - started
var tile_started := Time.get_ticks_usec()
# ... the per-block tile loop from §4 ...
var tile_us := Time.get_ticks_usec() - tile_started
result["timings"] = {
    "blocks": blocks.size(), "lots": lots.size(),
    "extract_us": extract_us, "tile_us": tile_us,
    "total_us": Time.get_ticks_usec() - started,
}
```

- Gate: 150 x 150 m ≈ 120 lots completes synchronously in ≤ 33 ms; 400 x 400 m ≈ 600 lots in
  ≤ 250 ms off-thread (DESIGN §7). Report p50 and p95 over ≥50 runs, not one sample.
- The tiler is O(n²) within a block (each wedge is clipped against the lots already placed), and
  `check_coverage` is O(n²) pairwise with an AABB prefilter. Call `check_coverage` only in Gate 4 on
  the final plan, never per frame.
- Incremental reuse (DESIGN §7): cache per `block_key` with a geometry hash
  `hash(block_key + params + boundary vertices used by the block)` and skip `tile` when unchanged.
  A lot-only edit must re-tile only the affected block.
- Do not move generation onto the main thread to pass the 33 ms number: the worker path exists so
  the number can be missed without dropping frames.

## 7. Remaining limits

- Absorption needs a wall shorter than `min_width` between two **corner** lots. A sub-width interval
  between a corner lot and a plain boundary (no second corner) still survives as one narrow lot;
  there is no adjacent corner to absorb it into. Gate 4 reports it as advisory.
- The freeform identity hashes the polygon as given (rounded to 1 mm), so a caller that reorders the
  same ring's start vertex gets a different identity. `LotReflow.freeform_to_stations` normalises to
  CCW, so the helper path is stable; an external caller should pass a canonical ring.
- Zone ownership of lots is CP2.5's (§5); this lane only tags zone frontage as `gap` and stamps
  `params.zone`.
