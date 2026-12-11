# CP2.5 review-fix — reserved holes in owner selection and carving: report

- **Outcome:** PASS. The double-count is fixed, rejected or absorbed without duplicate area, and
  coverage/schema/keys are preserved. Targeted suite, parse and architecture green. No git mutation.
- **Scope:** `systems/community/generation/ZoneCarver.gd` and `tests/test_cp25_zones.gd` only, plus
  this report and its `.done`. No other lane's file was read-modified or copied into the tree.
- **Windowed check:** **NOT APPLICABLE** — headless geometry.

## The bug

`ZoneCarver._owner_block()` and `_carved_polygon()` intersected the zone with the block's **outer
ring** only. The block's holes (an explicit reserved hole, or another zone's hole) were ignored:

1. A zone whose body covered an existing reserved hole was accepted — the block's outer ring
   contained it, and no hole test ran.
2. The carved hole then covered the reserved hole, and the reserved hole **stayed in
   `block["holes"]`**. Two overlapping holes are summed by the coverage invariant, so the reserved
   area was subtracted twice while being counted once as zone area: coverage failed or, worse, passed
   with a silently inflated zone area.

Reproduced in the absence check below: with the guard stubbed out, the fixture over a hole produced
`holes = 2` (reserved + zone) overlapping by 17.56 m² and the coverage assertion failed.

## The fix

All in `ZoneCarver.gd`, no signature change to `carve(blocks, zones)`:

- **`_reserved_holes(block) -> Array[PackedVector2Array]`** — every block hole that this carve did
  not create, i.e. every hole that is not one of `block["zone_holes"]` (matched by
  `_same_ring`). A previous carve's own holes are therefore not treated as reserved on a re-carve.
- **Base-overlap refusal** — if the zone **body** intersects a reserved hole by more than
  `ZONE_RESERVED_TOLERANCE_M2` (0.05 m²), the zone is refused with a new **blocking** issue
  `zone_reserved_overlap` (same `{code, severity, reason, target_key}` shape). Nothing is carved and
  the reserved hole is untouched.
- **Buffer clipping** — `_carved_polygon(zone, block, reserved)` first clips the zone + exterior
  buffer to the outer ring, then subtracts every reserved hole. The reserved hole stays a separate
  block hole; the carved ring never overlaps it, so `holes` no longer double-counts.
- **Enclosed-hole absorption** — SUPERSEDED by `CP2.5.reserved-fix.report.md`: an enclosed reserved
  hole is no longer absorbed into zone land. It now forces a conservative unbuffered fallback and
  stays a block hole across re-carve. Everything else in this report still holds.
- **`_largest_positive()`** no longer round-trips a clockwise ring through `Geom2D.to_ccw()`; a hole
  ring is discarded, not promoted to an outer ring. (The old helper would have done exactly the
  harmful thing for an enclosed reserved hole.)

Schema is unchanged: same block keys (`zone_areas`, `zone_holes`, `zones`, `issues`), same zone
record keys, holes remain clockwise rings, zone keys stay `<key>` and the block key is never
touched. The only addition is the issue code `zone_reserved_overlap`.

| Situation | Result |
|---|---|
| Zone body overlaps a reserved hole | blocking `zone_reserved_overlap`; no zone area, hole untouched |
| Only the exterior buffer overlaps a reserved hole | carved `(zone+buffer) − hole`; two disjoint holes; coverage exact |
| Buffer fully encloses a reserved hole | hole absorbed into the zone area; one hole; coverage exact |
| Re-carve of the same zone | its own hole replaced, reserved holes untouched, keys and area stable |

## Tests (focused, `tests/test_cp25_zones.gd`, 226 → 255 assertions)

- `test_zone_over_a_reserved_hole_is_refused` — park body over a 20 × 20 m pre-existing hole:
  blocking `zone_reserved_overlap`, 0 zone areas, the reserved hole survives, coverage still `ok`
  after tiling.
- `test_buffer_over_a_reserved_hole_is_subtracted_once` — hole at 14–19 × 15–25 m, park body at
  20–50 × 18–38 m so only its 3 m buffer touches: zone accepted, carved ring has **0 m²** overlap
  with the reserved hole, two holes with **0 m²** mutual overlap, zone hole area equals the record's
  `area_m2`, the buffer still grows the zone, coverage `ok` with `< 0.5 %` error, and a repeat carve
  keeps the block key, zone key, carved area, hole count and coverage.
- `test_buffer_enclosing_a_reserved_hole_counts_it_once` — a 1 × 1 m hole inside the buffer band:
  absorbed (carved covers it), only one hole remains, coverage `ok` with `< 0.5 %` error.
- All 10 pre-existing CP2.5 tests still pass; key shapes and determinism are unchanged.

## Evidence (real runs, real exit codes)

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/test.sh cp25_zones` | **0** | `test_cp25_zones.gd 255 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/check.sh` | **0** | `check: 431 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 759 assertions, 0 failures` |

**Absence check** (guard stubbed: `_reserved_holes` returned `[]` for one run, then restored from a
temp copy outside the repo):

- Stubbed: `test_cp25_zones.gd 255 assertions, 8 failures`, exit 1 — including
  `a zone body over an existing hole is refused`, `nothing is carved over reserved area: got 1, want 0`,
  `the reserved hole is untouched: got 2, want 1`, `the carved zone is clipped around the reserved
  hole: got 17.5560, want 0.0000`, `reserved and zone holes do not overlap (no duplicate area): got
  17.5560, want 0.0000`, and `coverage holds after the refusal`.
- Restored: `255 assertions, 0 failures`, exit 0. No stub line remains in the file.

Whole-suite status is unchanged from the CP2.5 report: the only red assertions are CP2.3's new 7th
`&"alley"` road profile breaking `test_hud_binding` / `test_p61_geometry` profile counts. A targeted
round was requested, so the full suite was not re-run.

## Handoffs

- **CP2.2 Review / issue list:** treat `zone_reserved_overlap` as blocking, exactly like
  `zone_overlap` and `zone_outside`; it carries the zone's `target_key`.
- **CP2.1 session:** a blocked zone edit should keep the zone in the plan (the issue tells the player
  the zone sits on reserved area) and never shrink the block's holes to make it fit.
- **#3 cross-street zones (still deferred):** unchanged; a zone body leaving one block is
  `zone_outside`, now also when the part leaving the block lands on a reserved hole.
- **#5 stall-level parking quads / #6 detailing:** unchanged deferred handoffs from
  `CP2.5.followup.report.md`.

## Known limits

- An absorbed reserved hole becomes zone land (buffer covers it). That is the only way to keep one
  polygon per zone hole; coverage is exact and the reserved hole is no longer subtracted twice.
- If a reserved hole splits the buffer into several pieces, the largest carved piece is kept; the
  remaining buffer stays ordinary block area. Nothing is lost or double-counted; the zone simply
  loses part of its buffer.
- Owner selection still ranks candidates by outer-ring coverage, so a zone fully over a hole is
  reported as `zone_reserved_overlap` rather than moved to another block. Blocks do not overlap, so
  there is no second block that could hold it anyway.
