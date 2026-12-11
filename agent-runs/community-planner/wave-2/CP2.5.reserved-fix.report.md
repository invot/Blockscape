# CP2.5 reserved-fix — enclosed reserved holes stay reserved land: report

- **Outcome:** PASS. Absorption is removed; an enclosed reserved hole now forces a conservative
  unbuffered fallback, so the hole stays a block hole and coverage holds across re-carve. Targeted
  suite, parse and architecture green. No git mutation.
- **Scope:** `systems/community/generation/ZoneCarver.gd`, `tests/test_cp25_zones.gd`, this report and
  its `.done`. No schema key was added or removed.
- **Windowed check:** **NOT APPLICABLE** — headless geometry.

## What was wrong

The previous review-fix absorbed a reserved hole that the exterior buffer fully enclosed: the hole
was removed from `block["holes"]` and its area folded into the zone record. Coverage stayed exact,
but the reserved land no longer existed as reserved land, and a re-carve could not restore it — the
requirement is the opposite: **a reserved hole must remain a hole, including across re-carve.**

## The fix

All in `ZoneCarver._carved_polygon()`; `carve(blocks, zones)` is unchanged.

1. **Enclosure detection before subtraction.** If a reserved hole is ≥ 99 % inside the buffered
   silhouette (`clipped`), the carve does **not** try to subtract it (which would leave an interior
   ring that cannot be stored as one zone hole).
2. **Conservative fallback.** The carve instead uses the **unbuffered zone body** (`fallback = true`).
   The caller has already refused a zone body that overlaps reserved land, so the zone hole and the
   reserved hole are disjoint by construction: no duplicate area, no absorption, one polygon per
   zone hole.
3. **Honest record, same key.** `_commit_carve()` takes the effective buffer and writes it into the
   existing `buffer_m` key — `0.0` on the fallback, the requested value otherwise. No schema
   expansion; the old `absorbed` parameter and its hole-dropping path are gone.
4. **Reserved holes are never touched.** `block["holes"]` keeps every reserved ring; only the zone's
   own hole (matched through `zone_holes`) is replaced on a re-carve, so repeated carves are stable.

Behaviour matrix (unchanged where it was already right):

| Situation | Result |
|---|---|
| Zone body over a reserved hole | blocking `zone_reserved_overlap`, nothing carved |
| Buffer partially overlaps a reserved hole | carved `(zone+buffer) − hole`; disjoint holes; coverage exact |
| Buffer fully encloses a reserved hole | **unbuffered zone** carved; reserved hole preserved; `buffer_m = 0`; coverage exact |
| Re-carve, enclosed hole present | reserved hole still present, same zone area, same keys, coverage exact |

## Tests (`tests/test_cp25_zones.gd`, 255 → 265 assertions)

`test_enclosed_reserved_hole_forces_the_unbuffered_zone_and_survives_recarve` replaces the old
absorption test:

- a 16 × 16 m reserved hole inside a 40 m exterior buffer (so it is enclosed, while being wider than
  the 15 m station spacing — see the limitation below);
- zone accepted, no `zone_reserved_overlap`;
- `buffer_m` is `0.0`: the fallback is used and reported;
- the carved zone has **0 m²** overlap with the reserved hole and its area equals the unbuffered zone
  body;
- **the reserved hole is still a block hole** (`holes.size() == 2`, `_contains_ring()` finds it);
- `ZoneCarver.check_coverage()` is `ok` with `< 0.5 %` error;
- after a **re-carve**: the block key is the same, both holes are present, the reserved land is still
  there, `buffer_m` is still 0, the carved area is unchanged, and coverage is still `ok`.

The partial-buffer test (`test_buffer_over_a_reserved_hole_is_subtracted_once`) is unchanged and
still proves the buffered clip, disjoint holes and stable re-carve.

## Evidence (real runs, real exit codes)

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/test.sh cp25_zones` | **0** | `test_cp25_zones.gd 265 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/check.sh` | **0** | `check: 431 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 759 assertions, 0 failures` |

**Absence check** (fallback branch disabled with `if false and …` for one run, file restored from a
temp copy outside the repo): `251 assertions, 1 failures`, exit 1 — `the park is carved: got 0, want 1`
(the buffered carve cannot be represented without the fallback), plus the downstream
`buffer_m` read on the missing record. Restored: `265 assertions, 0 failures`, exit 0; no `if false`
remains. The test depends on the fallback, not on a stubbed absence.

Whole-suite status is unchanged from the CP2.5 report (CP2.3's 7th `alley` profile breaks
`test_hud_binding` / `test_p61_geometry` profile counts). Targeted round requested, so the full suite
was not re-run.

## Handoffs and limits

- **CP1.4 hole-twin limit (blocks the tiny-hole fixture, not this fix):** `LotTiler` returns a wedge's
  outer ring and drops a hole ring the wedge fully encloses (`_largest()` picks the bigger ring), so a
  lot can report `in_hole` for a hole smaller than the station spacing. The fixture therefore uses a
  hole wider than the spacing. Fixing the tiler (`_largest` plus hole-aware wedge splitting) belongs
  to CP1.4/CP2.2, not this lane; coverage is exact wherever the tiler produces a split.
- **Buffer loss is intentional:** when a reserved hole would be enclosed, the whole exterior buffer
  is dropped for that zone rather than clipped per hole. Per-hole clipping would need multi-ring zone
  holes (a schema expansion), which this fix explicitly avoids.
- **CP2.2 Review:** `zone_reserved_overlap` remains blocking; `buffer_m == 0` on a zone that asked for
  a buffer is the visible signal that the fallback applied.
- **#3 / #5 / #6** remain deferred exactly as recorded in `CP2.5.followup.report.md`.
