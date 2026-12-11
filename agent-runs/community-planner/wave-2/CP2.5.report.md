# CP2.5 — Custom zone carving and zone layouts: report

- **Outcome:** PASS for the task's own scope. Targeted suite, project parse and architecture gates are
  green. The whole-suite gate is red **only** on assertions owned by CP2.3's new `&"alley"` road
  profile (details below); no CP2.5 file appears in any failure.
- **Lane:** P (Planner), Wave 2. **Working directory** `D:\projects\Blockscape`, branch `main`,
  shared checkout. No git mutation (no commit, branch, tag, stash, reset). Uncommitted edits outside
  this grant belong to CP2.1/CP2.2/CP2.3/CP2.4 or the user and were left untouched.
- **Windowed check:** **NOT APPLICABLE** — pure headless geometry. No windowed run or claim.

## Files created (all inside the grant)

| File | Role |
|---|---|
| `systems/community/generation/ZoneCarver.gd` | Zone normalisation (CP1.1 defaults), ArcEdgeMath sampling, overlap/outside validation, hole carving, extended coverage invariant |
| `systems/community/generation/ZoneLayouts.gd` | `layout()` dispatcher, canonical result shape, CCW/zone stamping, residential `lot_params()` |
| `systems/community/generation/zone_layouts/ZoneLayoutCommon.gd` | Plan-relative frontage frame, rect/clip/fit, inset rings, issue records |
| `systems/community/generation/zone_layouts/ResidentialZoneLayout.gd` | Lot rows from the street, `lot_params` overrides for LotTiler |
| `systems/community/generation/zone_layouts/CommercialZoneLayout.gd` | Typology pads, anchor placement, parking court/perimeter with stall arithmetic, ≤ 2 drive-through markers, rear service alley, loading bays |
| `systems/community/generation/zone_layouts/ParkZoneLayout.gd` | 1/2/3 inward trail loops, 1.8 m perimeter sidewalk toggle, canopy pass-through, deterministic amenity pads |
| `systems/community/generation/zone_layouts/CivicZoneLayout.gd` | Institutional lot, 12.5 m drop-off loop, stalls from GFA ratio, 15–30 % expansion pad |
| `tests/test_cp25_zones.gd` | 10 test methods, 220 assertions |

Generated sidecars inside the grant: 8 × `.uid` (one per `.gd` above). No file outside the grant
was created or edited.

## Commands run (real summaries and exit codes)

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/check.sh` (run 1) | 1 | `425 scripts, 1 parse failures` — `systems/community/pipeline/PlanEvaluator.gd` (CP2.2, in progress): `Identifier "QuoteEstimator" not declared`. Retried after CP2.2 landed its file. |
| `bash scripts/check.sh` (retry) | **0** | `check: 427 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh cp25_zones` | **0** | `test_cp25_zones.gd 220 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 753 assertions, 0 failures` |
| `bash scripts/test.sh` (run 1) | 1 | `tests: 43214 assertions, 5 failures` — `test_bc42_assembly` (1), `test_bc43_templates` (1), `test_hud_binding` (1), `test_p61_geometry` (2). `test_cp25_zones.gd 220 assertions, 0 failures` inside the run. |
| `bash scripts/test.sh` (retry, required once) | 1 | `tests: 43253 assertions, 3 failures` — only `test_hud_binding.gd: ... twelve road thumbnails: got 13, want 12` and `test_p61_geometry.gd: ... six built-in profiles: got 7, want 6` (+1 label row). BC4.2/BC4.3 passed on the retry. |

**Attribution of the remaining shared-gate failures:** CP2.3 adds the `&"alley"` road profile. In the
shared tree `data/RoadProfile.gd`, `systems/roads/RoadProfileLibrary.gd` and
`systems/roads/RoadNetwork.gd` are modified by that lane, and `test_hud_binding` /
`test_p61_geometry` still assert the old 6-profile count. These are not CP2.5 files and not CP2.5
behaviour; CP2.3 or the integrator updates those two expectations.

## What the tests prove (not just "no failures")

1. `test_park_carve_keeps_coverage_within_half_percent` — a 30 × 20 m park inside a 120 × 70 m block
   becomes exactly one explicit hole; the hole equals the zone plus its 3 m exterior buffer; the rest
   of the block still tiles; `ZoneCarver.check_coverage()` is `ok` with `area_error_ratio < 0.005`;
   the carved zone is counted once; no lot centroid lands inside the park.
2. `test_overlapping_zones_are_refused` — two overlapping parks produce a **blocking** `zone_overlap`
   issue; only the first key is carved; coverage still holds after the refusal.
3. `test_zone_leaving_the_block_is_refused` — a zone running past the boundary produces blocking
   `zone_outside`, no zone area and no hole.
4. `test_explicit_holes_survive_and_recarve_replaces_only_its_own` — a manually supplied block hole
   survives carving; a second `carve()` with the same zone replaces its own hole (2 holes, not 3) and
   keeps the same carved area; coverage keeps the explicit hole out.
5. `test_zone_edges_are_sampled_with_arc_edge_math` — a zone given only arc `edges` (one with a 2 m
   bulge) samples to a CCW ring with more than four vertices and lays out.
6. `test_residential_layout_uses_plan_relative_frontage` — lots are CCW, inside the zone, carry the
   residential `ZoneParcel.Zone` value; the frontage names the south street with direction `+x` and
   inward `+z`; the **same zone** fronting a north street has inward `−z`, proving the frame is
   plan-relative, not fixed; `lot_params` carries width/depth/garage/setbacks and is empty for civic.
7. `test_commercial_layout_pads_parking_and_markers` — ≥ 3 strip pads, loading bays, stalls equal
   `CommercialZoneLayout.stall_capacity(width, depth)` (2.7 × 5.5 m stall, 7.3 m aisle, 18.3 m
   module), two markers at `drive_through_max = 2`, zero at 0, rear service alley for
   `parking = rear_alley`, big-box pad for `typology = big_box`.
8. `test_park_layout_density_amenities_and_canopy` — three inward loops at high density, one at low;
   1.8 m perimeter sidewalk and its toggle; `canopy_pct` passed through; all four amenity pads place
   on the 90 × 70 fixture, CCW, inside the zone, park zone value.
9. `test_civic_layout_drop_off_expansion_and_stalls` — one institutional lot (civic zone value),
   drop-off loop `radius_m >= 12.5`, stalls equal `CivicZoneLayout.stall_capacity(gfa, ratio)`,
   expansion pad `pct` in [0.15, 0.30], no drop-off when the parameter is `none`.
10. `test_layouts_are_deterministic_and_ccw` — every category returns byte-identical `str(result)` on
    a repeated call and every emitted polygon is CCW.

## Interface handoffs (exact, for CP2.1 / CP2.2 and Wave 3)

```gdscript
# systems/community/generation/ZoneCarver.gd
static func carve(blocks: Array, zones: Array) -> Array[Dictionary]
static func check_coverage(block: Dictionary, lots: Array) -> Dictionary
static func normalise_zone(zone: Variant) -> Dictionary
static func zone_polygon(zone: Variant) -> PackedVector2Array
static func zone_area_for(block: Dictionary, key: StringName) -> Dictionary
static func total_zone_area(blocks: Array) -> float
static func exterior_buffer(category_value: int, params: Dictionary) -> float

# systems/community/generation/ZoneLayouts.gd
static func layout(zone: Dictionary, street_graph: Dictionary = {}) -> Dictionary
static func lot_params(zone: Dictionary) -> Dictionary       # residential overrides, else {}
static func category_id(zone: Dictionary) -> int
static func supports(category_value: int) -> bool
static func layout_name(category_value: int) -> StringName

# zone_layouts/**
ResidentialZoneLayout.lot_params(zone: Dictionary) -> Dictionary
CommercialZoneLayout.stall_capacity(width_m: float, depth_m: float) -> int
CivicZoneLayout.stall_capacity(gfa_m2: float, ratio: float) -> int
```

Block keys added by `carve()` (the input block is copied, never mutated): `zone_areas`
(`Array[Dictionary]`), `zone_holes` (`Array[Dictionary] {key, polygon}` — the cw rings this carve
added), `zones` (same records for `ZoneLayouts.layout()`), `issues` (`{code, severity, reason,
target_key}`). A zone record is `{key, zone_key, block_key, category, zone, polygon,
carved_polygon, params, buffer_m, area_m2, zone_area_m2}`.

`layout()` result keys: `{lots, paths, pads, parking, issues, zone_key, category, zone_value,
area_m2}` plus `lot_params` (residential), `markers` (commercial), `canopy_pct` (park). Items are
`{key, zone_key, kind, polygon?, polyline?, area_m2, zone}`; lots add `frontage_edge`,
`frontage_dir`, `access_dir`, `garage`, `setbacks_m`, `frontage_m`, `depth_m`; parking adds
`stalls`, `width_m`, `depth_m`, `module_depth_m`, `stalls_per_row` (civic also `gfa_m2`, `ratio`).

Wiring notes for CP2.1/CP2.2: pass the same zone list to `BlockExtractor.extract()` (it carves holes),
then `ZoneCarver.carve(blocks, zones)`; tile with `LotTiler.tile()`; sum zone `lots`/`paths`/`pads`
into counts, overlay and quote. Apply `ZoneLayouts.lot_params()` when a block lies wholly inside one
residential zone. Both files are pure and worker-safe (no service, node or Resource access).

## Contract requests

**None.** No frozen signature was changed. `ZoneCarver`/`ZoneLayouts` match DESIGN §10 exactly; all
other names are additive.

## Known gaps (honest)

- A zone must stay inside **one** block. A zone crossing a street or the boundary is refused as
  blocking `zone_outside`; the block schema carries one outer ring, so splitting is a follow-up CR.
- Removing a zone from the list does not un-carve it: `carve()` adds/replaces zones, and the caller
  must regenerate blocks when a zone is deleted (the session already regenerates on a ZONES edit).
- The exterior buffer is explicit (`exterior_buffer_m`) for every category and defaults to a park's
  `boundary_buffer_m`; residential/commercial/civic default to 0, because CP1.1's defaults expose no
  other buffer value.
- Zone layouts produce **counts and areas**, not individual stall quads; the parking entry's stall
  number is the DESIGN formula applied to the court rectangle.
- Residential zone lots are clipped rows; the rear remainder stays part of the zone rather than
  becoming a typed commons. Park has no `lots` (amenities are pads, trails/sidewalk are paths).
- Park amenity pads do not avoid trail polylines (a detailing/overlay concern; pads and trails are
  different layers).
- Determinism is asserted through `str(result)` equality; it catches value drift but not dictionary
  insertion-order drift between separate constructions (same code path, so this is acceptable).

## Remaining work / prioritised follow-ups

1. **CP2.3 + integrator:** update `test_hud_binding` and `test_p61_geometry` for the 7th `&"alley"`
   road profile. These are the only red whole-suite assertions and are not CP2.5's to change.
2. **CP2.1/CP2.2:** wire `ZoneCarver.carve()` and `ZoneLayouts.layout()` into `PlanEvaluator` and the
   session (DESIGN §7/§10), and apply `lot_params()` per block; CP2.2 already loads both by path.
3. **Zone across a street (CR candidate):** allow a zone split across adjacent blocks, with one
   `zone_areas` record per block and a shared zone key, so land use can cross a right-of-way.
4. **Residential in-zone tiling:** ~~call `LotTiler.tile()` on a synthetic block per residential zone~~
   — **DONE** in `CP2.5.followup.report.md` (synthetic in-zone block, typed gap/commons remainder).
5. **Stall-level parking quads:** emit individual 2.7 × 5.5 m stalls and 7.3 m aisles for the overlay
   and the parcel commit, using the counts proven here.
6. **Detailing handoff:** trim trail loops under amenity pads and consume `canopy_pct` in CP4.x.
