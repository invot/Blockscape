# CP2.5 follow-up — Residential zones tile through the LotTiler seam: report

- **Outcome:** PASS. Targeted suite, project parse and architecture gates green; result shape and
  layout guarantees preserved. No git mutation. Only `systems/community/generation/zone_layouts/
  ResidentialZoneLayout.gd` and `tests/test_cp25_zones.gd` changed, plus this report and its `.done`.
- **Scope:** CP2.5 report item #4 (residential in-zone tiling). #3 / #5 / #6 are recorded as deferred
  handoffs at the end; nothing outside the CP2.5 grant was touched.
- **Windowed check:** **NOT APPLICABLE** — headless geometry; no windowed run or visual claim.

## What changed

`ResidentialZoneLayout.build()` no longer lays clipped rows by hand. It builds one **synthetic
in-zone block** and hands it to the existing `LotTiler.tile()` seam:

```gdscript
static func synthetic_block(zone: Dictionary, street_graph: Dictionary,
        frame: Dictionary = {}) -> Dictionary
```

- `polygon` = the zone polygon (CCW), `holes` = `[]`, `params` = `lot_params(zone)` plus
  `zone = ZoneLayoutCommon.zone_value(zone)`.
- `street_graph` = exactly one `local` street whose `points` run along the zone's street-facing line
  (`origin + u * min_x … max_x + n * min_y`), half-width 0.5 m so it only tags and never carves.
  Its `key` is the **real** street-graph edge key from the plan-relative frame, so the lots that come
  back name the street they front; a zone with no street uses `&"zone_edge"` from the frame.
- `tag_tolerance_m` is set explicitly (1.5 m) so classification is deterministic.

`LotTiler.tile()` then produces the partition under its own invariant. The layout maps every item it
returns, and drops none:

| Tiler kind | ZoneLayouts bucket | Extras |
|---|---|---|
| `lot` | `lots` | `role = "residential"`, `source = "zone_block"`, `frontage_dir`/`access_dir` from the plan frame, `zone_key`, `zone` |
| `path` | `paths` | `zone_key`, `zone` |
| `gap` | `pads` | `role = "remainder"`, `zone_key`, `zone` |
| `commons` | `pads` | `role = "commons"`, `zone_key`, `zone` |

The result keeps `{lots, paths, pads, parking, issues}` and adds two keys:
`lot_params` (unchanged, still the DESIGN §6.7 overrides) and `coverage` (the
`LotTiler.check_coverage()` result for the in-zone block, so callers and Review can read it without
re-deriving the block). `ZoneLayouts._normalise_result()` still enforces CCW polygons, unique keys
and the zone stamp on every item.

## Guarantees preserved

- Every emitted polygon is CCW via `Geom2D.to_ccw` (Layouts normalisation pass still applies).
- Lots carry `ZoneParcel.Zone` (0 for residential) — asserted on lots **and** on the gap/commons
  remainder.
- No typed area is dropped: `lots + paths + pads` now tiles the zone exactly (tested to 0.5 %).
- `lot_params(zone)` is unchanged, still residential-only, still plain data for `block["params"]`.
- Determinism: two calls return byte-identical `str(result)` (the tiler is deterministic).

## Tests

`tests/test_cp25_zones.gd`, 220 → **226 assertions**:

- New `test_residential_zone_tiles_through_lot_tiler_with_typed_remainder`: ≥ 4 lots, the synthetic
  block passes `LotTiler.check_coverage()` with `area_error_ratio < 0.005`, the layout's own
  `coverage.ok` is true, every square metre is typed (sum of item areas = 90 × 70 within 0.5 %), the
  remainder is only `gap`/`commons` and carries zone value 0, an explicit `commons` exists, every
  lot's `frontage_edge` is the real `s_bottom` street, every lot stays inside the zone, deterministic.
- `test_residential_layout_uses_plan_relative_frontage` updated for the tiler's lot count (the old
  hand-rolled row count of 12 is no longer the mechanism); frontage direction/inward, zone stamps,
  `lot_params` and the north-street plan-relative check are unchanged.
- The remaining 9 tests are untouched and still pass; the determinism test now also covers the
  `coverage` key.

## Evidence (real runs, real exit codes)

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/test.sh cp25_zones` | **0** | `test_cp25_zones.gd 226 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/check.sh` | **0** | `check: 430 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 757 assertions, 0 failures` |

Whole-suite status is unchanged from `CP2.5.report.md`: the only red assertions are CP2.3's 7th
`&"alley"` road profile breaking `test_hud_binding` / `test_p61_geometry` counts. Not re-run here
(targeted round); no CP2.5 file is involved.

## Deferred handoffs (from `CP2.5.report.md`, not implemented here)

1. **#3 — a zone across a street.** `ZoneCarver.carve()` still refuses a zone that leaves one block
   (`zone_outside`). Handoff: CP2.1/CP2.2 session + a CR for a multi-block zone record
   (`zone_areas` already is per block; the missing piece is one accepted zone → N records with a
   shared `key` and per-block `polygon`/`area_m2`). Blocker: block schema carries one outer ring and
   `zone_holes` is keyed per zone, not per block-span.
2. **#5 — stall-level parking quads.** `CommercialZoneLayout` emits the parking court rectangle plus
   the DESIGN formula (`stalls`, `stalls_per_row`, `module_depth_m`). Handoff: the CP2.2 overlay and
   CP4.1 commit can subdivide that rectangle with 2.7 × 5.5 m stalls and 7.3 m aisles using the
   same numbers; `CommercialZoneLayout.stall_capacity(width, depth)` is the shared arithmetic.
3. **#6 — detailing handoff.** `ParkZoneLayout` emits closed trail polylines and `canopy_pct` but
   does not trim trails under amenity pads. Handoff: CP4.x detailing consumes `paths` (kind
   `trail_loop`, `closed`, `width_m`) and `canopy_pct`; trimming is a visual/module concern, not a
   plan-geometry one.

## Known limits of the new tiling

- The synthetic block has a street on one edge only. The other three faces are deliberately typed
  `gap` (not `lot`): a zone inside a block has no real street there, and inventing lots on an
  unbuilt edge would claim frontage the plan cannot commit. Corner lots therefore exist only at the
  two front corners.
- `LotTiler`'s `commons` carries its own advisory `block_too_deep` (CP1.4 behaviour); the layout
  passes that through on the remainder item rather than rewriting the tiler's issue.
- The synthetic block key is `<zone_key>/zone_block`, so tiled keys are
  `<zone_key>/zone_block/lot_<i>` and `<zone_key>/zone_block/commons_<i>`; stable across
  regeneration of the same zone.
