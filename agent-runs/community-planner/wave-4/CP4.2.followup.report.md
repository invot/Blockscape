## CP4.2 follow-up — real road normalisation, CP4.5 P0 grid connectivity, deep-lot fixture

Lane **P** · Wave 4 · branch `main` · no git mutations (read-only `git status` / `git diff`).
Scope stayed inside the CP4.2 grant: `systems/community/site/**`,
`systems/community/generation/StreetSynth.gd`,
`systems/community/generation/street_patterns/**`, `systems/community/WorldSnapshot.gd`,
`tests/test_cp42_site.gd`, this report. `StreetGraph.gd` is still unedited; CP4.1's session/commit
files were not touched during the parallel wave.

### 1. Existing-road normalisation (the main ask)

`ExistingRoadAdoption.centrelines()` no longer produces one row per segment. It now returns
**one row per continuous piece** and each row carries `part_index`, so the three things a road owns
survive adoption:

| Property | Before | Now |
|---|---|---|
| Source id | kept, but one row could span a gap | kept on every piece (`segment_id`, and `g:existing:<seg>` keys) |
| Width | `max()` of every published row for the segment, one width for the whole segment | each piece takes the width of the rows that produced **it**; the two-roads fixture keeps 9 m and 3 m side by side |
| Centreline | broke at the first gap in the published curb spans and **dropped everything after it** (30 m of a 70 m road silently lost) | a gap starts a new piece; 40 m + 40 m stays 80 m, no chord over the hole |

`collect()` now numbers spans with one cursor per segment, so `:1`, `:2` … stay continuous across
pieces (the CP1.3 suffix convention). Curb inversion is still exact
(`centre = a - right * half * side`) and the **published** half width is what is adopted — an
avenue stays an avenue where it is wide.

Covered by `test_adopted_road_keeps_id_width_and_centreline_across_a_gap` (2 spans, id, 7.5 m,
y = 75 at both ends, 80 m total) and `test_every_adopted_road_keeps_its_own_width` (9 m + 3 m).

### 2. CP4.5 P0 — canonical grid disconnected at `lot_depth_m >= 24`

**Root cause.** `StreetGraph.split_crossings()` decides overlap with `Rect2.intersects`. An
axis-aligned grid row only spans y and an axis-aligned column only spans x, so both AABBs are
zero-height / zero-width and `intersects` is `false` for every row×column pair. With a shallow lot
depth the collector happened to touch both, hiding it; with deep lots the row and column stayed two
components (`2@(-48,0)` + `9@(29,18)`), which the block gate published as 5 blocking
`street_disconnected`.

**Fix (inside the grant).** `GridPattern` now splits its own crossings: it groups the ring/row/column
keys per pattern line, computes the true segment crossings per key pair, reuses an existing node
within 0.05 m or adds a junction node, and re-adds each half with `add_edge`, so row and column meet
at a real 4-way junction regardless of AABB degeneracy. `StreetGraph`'s behaviour is unchanged and
its 30 m spacing / 45° rules still apply afterwards.

`test_canonical_grid_with_deep_lots_is_connected` runs depths **24 and 30** × seeds **1, 2, 4, 7**
with `rear_alleys: true` and asserts one component, no blocking issue, and every junction ≥ 45°.
CP4.5's own suite is green: `test_cp45_presets.gd 916 assertions, 0 failures`.

### 3. A road is never moved by cleanup

Adopted roads already joined after `_finalise`; a plain `existing` row did not, and CP1.3's own
fixture proved why that is fragile: cleanup re-anchored the road's split node onto a collector
junction, `split_edge` then re-sampled the road's halves from the moved node, and the road became a
diagonal 10.2° to itself.

Now **every** road row (adopted or plain) joins the finished plan last:

- `_enforce_spacing_around_roads()` — `enforce_spacing` only ever merges two junctions 30 m apart by
  moving the loser's edges. Here the survivor is always the road node and the generated junction is
  folded into it (`_merge_generated_into`), re-sampling the generated edges from the road position.
  Two roads within 30 m are left alone; a road is never folded into another.
- `_straighten_shallow_arms()` — a curved approach can leave a road at 40.9° although its chord is
  legal (and vice versa); it flattens the generated arm to the chord only when the junction measure
  (2.5 m tangent **and** node chord, the stricter of the two) actually improves, restoring the
  curve otherwise.
- `_clear_resolved_acute_issues()` — a `street_acute_junction` blocking issue raised by an earlier
  pass is dropped when the finished graph has no acute junction left, so a repaired junction is not
  published as broken.
- The pattern guard (`clear_of_existing`) now applies to every road, not only adopted ones: a grid
  row is no longer laid 4 m down the middle of an existing street. Routing keeps its Wave 1 field
  for non-adopted rows so a road that was not adopted cannot move a collector route.

`test_deep_lot_grid_never_overlaps_or_moves_an_adopted_road` asserts, on the deep-lot fixture, that
no generated edge overlaps the protected right-of-way (`street_overlap_ratio` ≤ 0.5 everywhere), that
every adopted road keeps its id and exact node positions/count, and that the accepted edge set is
unchanged. `test_legacy_existing_road_fixture_stays_legal` pins CP1.3's raw-road fixture: connected,
every junction ≥ 45°, no blocking issue.

### 4. Smallest live neighbour / external-link handoff

Nothing in this wave wires the site layer into the session, because CP4.1 owned
`CommunityPlannerSession` during the parallel wave. The handoff is two static calls and plain data,
in this order:

```gdscript
# 1. Snap the drawn boundary to the neighbours that already exist (exact vertices, no overlap).
var snap := NeighbourSnap.snap(boundary, WorldSnapshot.communities)
#    -> {boundary, welded_count, sliver_count, clipped, shared_edges, welds, slivers,
#        overlap_before_m2, overlap_after_m2, ok, issues}

# 2. Resolve each entry against the world's roads (join / T / 4-way / curb + preview).
var links := ExternalLinker.resolve(entries, WorldSnapshot.road_edges)
#    -> {links, edges, junctions, preview, issues, unlinked}

# 3. Adopt the roads the area touches, then build the streets.
var adoption := ExistingRoadAdoption.collect(snap["boundary"], WorldSnapshot.road_edges)
var plan := StreetSynth.generate(snap["boundary"], entries, {
    "adopted_edges": adoption["rows"],
    "pattern": "grid",
}, [])
```

Publish `snap["boundary"]` back into the community row (that is the snap), keep
`adoption["rows"]` in the snapshot (`road_nodes` / `community_entries` are already published by
`WorldSnapshot`), and the site layer needs nothing else. `NeighbourSnap.pair_entries()` is the
optional piece for two communities sharing a border: it returns entry pairs whose through street
should be one street, and `StreetSynth` turns a pair into `g:pair:<id>`.

### 5. What was run

| Command | Result |
|---|---|
| `bash scripts/check.sh` | **469 scripts, 0 parse failures**, exit 0 |
| `bash scripts/test.sh cp42_site` | **148 assertions, 0 failures**, exit 0 (15 tests) |
| `bash scripts/test.sh cp13_street_synth` | **2340 assertions, 0 failures**, exit 0 |
| `bash scripts/test.sh architecture` | **813 assertions, 0 failures**, exit 0 |
| `bash scripts/test.sh cp` | **7175 assertions, 0 failures**, exit 0 (cp21 1161, cp36 124, cp41 320, cp42 148, cp43 102, cp44 101, cp45 916 …) |

`cp13_street_synth` is the CP1.3 gate that the new grid splits and the road-joins-last ordering put
most at risk; it is green with a higher assertion count than before (2340 vs 2331), because the grid
now has real junctions to check.

### 6. Not run / boundaries

- Windowed visual check: not run. CP4.2 has no probe in the grant (the CP4.1 and CP4.4 probes are
  other lanes'), so the exact integrator steps are the four calls in §4 — build the site, look at the
  grid with `lot_depth_m = 24`, confirm the row/column junction and that the adopted road is untouched.
- No CP4.1 session/commit edits, no `StreetGraph.gd` edits, no git mutations.
- Behaviour change worth knowing: a plain (non-adopted) `existing` row is now also laid after
  cleanup and also keeps patterns clear of its band. Plans that publish such rows will differ from
  Wave 1 by exactly that much; the routes themselves are unchanged.
