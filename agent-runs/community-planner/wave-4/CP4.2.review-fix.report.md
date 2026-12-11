## CP4.2 review-fix — triangular remainder, self-crossing guard, road geometry through the preview

Lane **P** · Wave 4 · branch `main` · no git mutations (read-only `git status` / `git diff`).
Files touched: `systems/community/site/NeighbourSnap.gd`, `tests/test_cp42_site.gd`. Nothing else —
`systems/community/generation/StreetGraph.gd` still has an empty diff, and CP4.1's session/commit
files were not touched.

### 1. A triangle is a valid remainder (the clip was too strict)

`snap()` rejected every clipped piece with `piece.size() < 4`, so a remainder of exactly three
vertices was treated as "the whole area lies inside the neighbour" — a blocking
`snap_overlap_unresolved`, with the pre-clip boundary published. That is wrong geometry: clipping
one corner off a square legitimately leaves a triangle, and it is the only correct answer.

The acceptance test is now `piece.size() < 3` (unchanged area test `> MIN_AREA_M2`), so a
three-vertex piece is clipped in like any other. The blocking message now only fires for an empty or
zero-area clip, which is what "the whole area lies inside" actually looks like.

Fixture (`test_triangular_remainder_is_a_valid_snap`): 100 × 100 m boundary, neighbour hexagon
`(-10,-10) (110,-10) (110,60) (60,110) (-10,110)` that covers everything but the corner triangle
`(70,100) (100,70) (100,100)`. Result: **3 vertices**, area **450.0 m²**, `clipped == 1`,
`ok == true`, no blocking issue, `overlap_after_m2 == 0`. Before the fix this fixture returned the
4-vertex square with a blocking issue.

### 2. A self-crossing ring is refused, not published

Welding or a sliver projection can fold the ring over itself (a vertex pulled past the edge it was
sliding along), and `snap()` had no simplicity check at all — it returned whatever
`Geometry2D.clip_polygons` left, marked `ok` when the overlap was zero.

Added `_self_intersection(poly)`: it tests each edge against every non-adjacent edge, treats a hit
within `SHARED_TOLERANCE_M` (0.01 m, the same tolerance `_collinear_edge` uses for shared edges) of
any endpoint as a shared vertex rather than a crossing, and returns the first crossing edge index.
It runs twice — once on the welded/sliver ring before clipping, once on the final ring after
clipping.

On a crossing, `_refused()` publishes **the drawn boundary untouched** (a self-crossing ring is
worse than an unsnapped one), keeps the real weld/sliver/clip counts, reports the true overlap of
the published boundary, sets `ok = false` and adds a blocking `snap_self_intersection` issue naming
the first crossing edge. Valid shapes are untouched by the guard: no reordering, no re-welding, and
they keep their `ok`.

Fixtures:
- `test_self_crossing_snap_is_refused`: bowtie boundary, no neighbours → blocking
  `snap_self_intersection`, `ok == false`, the four drawn vertices come back, overlap 0.
- `test_simple_boundary_is_left_alone`: 60 × 40 rect with a far neighbour → boundary returned
  **byte for byte**, `ok == true`, `welded_count == 0`, `clipped == 0`, `shared_edges` empty.

Existing behaviour is unchanged: the weld radius (1.5 m), sliver limit (0.5 m), pair radius (5 m)
and shared-edge tolerance (0.01 m) are the same constants, and
`test_second_community_snaps_to_exact_shared_vertices_with_no_overlap`,
`test_sliver_under_half_a_metre_snaps_shut` and `test_paired_entries_make_one_through_street` are
still green.

### 3. The normalised preview does not move the road

`test_normalized_preview_adoption_keeps_the_road_geometry` runs adoption and
`ExternalLinker.resolve()` over the same world rows (a bent road
`(10,75) (90,75) (190,77)`, half width 7 m) and checks that:

- the caller's rows are not rewritten — same row count, same `PackedVector2Array` polyline;
- the published length is unchanged (180.02 m, i.e. 80 m + the 100.02 m second leg);
- every adopted span keeps `seg_geom` and 7 m, and every adopted sample lies within 0.5 m of the
  world's own polyline (in practice on it: the pieces are the same line).

### 4. What was run

| Command | Result |
|---|---|
| `bash scripts/check.sh` | **469 scripts, 0 parse failures**, exit 0 |
| `bash scripts/test.sh cp42_site` | **171 assertions, 0 failures**, exit 0 (19 tests, was 148 / 15) |
| `bash scripts/test.sh cp13_street_synth` | **2340 assertions, 0 failures**, exit 0 |
| `bash scripts/test.sh architecture` | **813 assertions, 0 failures**, exit 0 |
| `bash scripts/test.sh cp` | **7198 assertions, 0 failures**, exit 0 (cp45 presets 916, cp42 171, …) |

### 5. Limits

- The self-crossing guard is O(n²) on the boundary's vertices with Godot's exact segment test. That
  is what a boundary of a few dozen vertices costs; no broad-phase was added because nothing here
  is a hot path.
- A collinear overlap between non-adjacent edges (a ring that runs back over itself along a shared
  line) still passes the endpoint tolerance by design: its intersection point lands on an endpoint.
  That shape arrives only from a caller drawing a degenerate boundary, and the weld/clip fixtures
  do not produce it.
- No windowed visual check: CP4.2 has no probe in this lane's grant.
