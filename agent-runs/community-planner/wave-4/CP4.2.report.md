## CP4.2 — Existing roads, external links and neighbouring communities: report

Lane **P** · Wave 4 · branch `main` · no git mutations run (read-only `git status` / `git diff` only).
Read first, as the prompt asks: CP1.3's re-entry clipping review-fix (spans stay separate; exact
clip at the boundary) and the Wave 3 guide gap (CP3.1.followup §"remaining work": `get_hover()`
guides are published but nothing in the HUD consumes them). Both shaped this work: adoption reuses
the exact span clipper instead of a second one, and the link preview is plain data because no
renderer may be touched from lane P.

### Files created

| Path | What it is |
|---|---|
| `systems/community/site/ExistingRoadAdoption.gd` (+`.uid`) | Turns world road rows into protected `existing` edges at their **true** half width |
| `systems/community/site/ExternalLinker.gd` (+`.uid`) | Resolves each entry to join / T / 4-way crossing / curb, with preview data and road_batch descriptors |
| `systems/community/site/NeighbourSnap.gd` (+`.uid`) | Exact vertex welding, sub-0.5 m sliver closure, zero-overlap guarantee, entry pairing |
| `tests/test_cp42_site.gd` (+`.uid`) | 10 tests, 63 assertions |

### Files edited (all inside the grant)

| Path | Change |
|---|---|
| `systems/community/generation/StreetSynth.gd` | Accepts `params.adopted_edges`, preclipped rows (`preclipped`, `span_index`), entry `pair_id`; band cost + terminal clearing for fixed roads; duplicate-of-existing removal; adopted roads join **after** cleanup |
| `systems/community/generation/street_patterns/GridPattern.gd` | Skips a line that would run along an adopted road |
| `systems/community/generation/street_patterns/CourtsPattern.gd` | Skips a court that would branch along an adopted road |
| `systems/community/WorldSnapshot.gd` | Adds `road_nodes` (`RoadService.get_nodes`) and `community_entries` (`{community_id, id, mode, pos, inward}`) |

Outside the grant: nothing. I briefly edited `StreetGraph.gd`, detected it was out of grant, reverted
it, and confirmed `git diff --stat -- systems/community/generation/StreetGraph.gd` prints nothing.
Other uncommitted files in the checkout (CP4.1's `systems/community/commit/`, CP4.3's zoning/building
files, CP4.4's `ui/community`, CP4.5's presets) were left untouched.

### Behaviour

**Existing roads (adoption).** `ExistingRoadAdoption.collect()` normalises `road_edges` rows. A curb
row (`a`/`b`/`side`/`half_width`/`sidewalk_width`, exactly what `RoadNetwork.query_edges_in_rect`
publishes) is inverted to its centreline at the **published** half width — a 9 m avenue is adopted at
9 m, not at the 6 m `DEFAULT_PROFILE_HALF_WIDTHS` value, and the sidewalk width is carried. A road
qualifies when its right-of-way corridor (`half + sidewalk + 0.25 m`) touches the area: inside spans
are cut exactly at the boundary, spans that only touch from outside are adopted as `along` and keep
their real centreline. Rows are `preclipped: true`, `protected: true`, numbered by `span_index`, so
`StreetSynth` uses the same structural keys as CP1.3 (`g:existing:<seg>`, `g:existing:<seg>:1`, …)
and does not re-clip a road that runs along the boundary from outside.

**Ordering:** adopted roads join the graph **after** `_finalise`. Cleanup merges nodes within 8 m
and enforces 30 m intersection spacing; either pass would move a road's own node and produce a bogus
junction angle (observed: 23.2° at a node at `(132.1, 100.5)` for a road at `y = 75`). Joining last,
then `split_crossings` → `connect_components` → `prune_acute_junctions`, means a crossing is a real
junction, an isolated road gets one connector that obeys the 45° rule, and a branch that would meet
the road under 45° is pruned while the road stays put. A plain (non-adopted) `existing` row keeps
Wave 1's ordering, which is why CP1.3's plan is unchanged to the metre.

**Routing.** For adopted roads only, A* cells inside the right-of-way band cost `+12`, and the MST's
centroid terminal is moved clear of the band (`_clear_terminal`). Without this the centroid sat on
the adopted road (the centre of a 200 × 150 m rectangle is exactly on a road at `y = 75`) and left it
at 31°.

**Duplicate streets.** `street_overlap_ratio()` measures the fraction of a centreline that runs
*within* the wider right-of-way **and parallel** (< 45°) to a road. A crossing contributes a few
metres; a street laid on the road contributes nearly all of it. `_remove_existing_duplicates()` drops
anything over 0.5, patterns skip such lines up front, and no entry connector is ever dropped.

**External links.** `ExternalLinker.resolve()` classifies, in order: `join` (entry within 1.5 m of a
segment end), `curb` (bike/walk: a ramp to `half + max(sidewalk/2, 0.5 m)`, class `bike`/`walk`),
`crossing` (road entry on the centreline of a segment that continues on both sides: 4 arms, weld, no
new geometry), else `t` (connector to the perpendicular foot of the segment). The connector angle is
measured against the road tangent; under 45° is `ok = false` with a blocking `entry_link_acute`.
`edges` are `road_batch` rows (`key`, `a`, `b`, `a_pos`, `b_pos`, `points`, `class`, `profile_id`,
`is_curve`, `bulge`, `source`, `a_external_node_id`, `b_external_node_id`, `road_segment_id`,
`link_kind`), `junctions` say what to weld/insert (`arms`, `weld`, `external_node_id`), `preview`
is plain overlay data.

**Neighbours.** `NeighbourSnap.snap()` welds a boundary vertex within 1.5 m onto a neighbour's vertex
exactly, projects a vertex 0–0.5 m off a neighbour edge onto it, then clips away any remaining shared
area, so `overlap_after_m2` is 0. `pair_entries()` pairs one own entry with one neighbour entry
within 5 m (same mode, nearest wins, ties on id), stamping a shared `pair_id` on both rows;
`StreetSynth` turns a pair into one `local` through street `g:pair:<pair_id>` and gives the collector
one terminal per pair, so the far entry never gets a second trunk.

### Tests added — `tests/test_cp42_site.gd` (10 tests, 63 assertions, all passing)

| Test | Acceptance it proves |
|---|---|
| `test_existing_road_is_adopted_at_its_true_half_width` | 9 m avenue kept as 9 m, sidewalk 3 m, protected, clipped to exactly 200 m |
| `test_road_along_the_boundary_is_adopted` | a road whose sidewalk touches the boundary is adopted, `position = along`, true 3 m width |
| `test_existing_road_crossing_the_area_is_kept_joined_and_free` | crossing road kept, every junction ≥ 45°, quote's `new_street_m` equals non-existing metres (charged 0), worst overlap 0, byte-identical rerun |
| `test_short_adopted_road_is_never_pruned` | an 8 m adopted road (shorter than a lot width) survives cleanup |
| `test_entry_three_metres_off_a_segment_t_links` | kind `t`, 90°, one connector landing on the centreline, 3-arm junction, preview present |
| `test_straight_through_road_produces_a_crossing` | kind `crossing`, no new geometry, 4 arms, weld |
| `test_bike_entry_gets_a_curb_transition` | kind `curb`, edge class `bike`, ramp lands at 6 m + half of 2 m |
| `test_second_community_snaps_to_exact_shared_vertices_with_no_overlap` | 30 m² overlap before, 0 after, vertices equal `(100,0)`/`(100,100)` exactly, shared edge reported |
| `test_sliver_under_half_a_metre_snaps_shut` | 18 m², 0.3 × 60 m sliver projected onto the shared line, overlap 0 |
| `test_paired_entries_make_one_through_street` | one `g:pair:*` edge between both entry nodes, far entry has exactly one incident edge |

### Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` (project parse) | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/check.sh <each of the 8 touched scripts>` | **0** | `1 script, 0 parse failures` per file |
| `bash scripts/test.sh cp42_site` | **0** | `test_cp42_site.gd 63 assertions, 0 failures` |
| `bash scripts/test.sh cp13_street_synth` | **0** | `2331 assertions, 0 failures`, `PERF cp13_400_grid: 25.6 ms` |
| `bash scripts/test.sh architecture` | **0** | `813 assertions, 0 failures` |
| `bash scripts/test.sh cp` (whole planner family) | **1** | 6919 assertions, **1** failure — see below |
| `bash scripts/test.sh cp21_session` (retry) | **1** | 228 assertions, same single failure |

**The one failure is another task's file, not CP4.2's:**
`test_cp21_session.gd :: test_unknown_or_malformed_intents_return_false :: the commit refusal names
the arrival wave` asserts `get_last_refusal().contains("CP4.1")`. CP4.1 has landed
`systems/community/commit/**` in this shared checkout and modified `CommunityPlannerSession.gd`, so
the session no longer refuses with "CP4.1". Retried once (`test.sh cp21_session`) with the identical
result. Every other `cp*` suite (cp01, cp13, cp21's other 227 assertions, cp31–cp36, cp41, cp43,
cp44, cp45) passes. Integrator action: update that assertion in `tests/test_cp21_session.gd`, which
belongs to CP2.1/CP4.1, not this grant.

### Interface handoffs (names and signatures created for later prompts)

```gdscript
# systems/community/site/ExistingRoadAdoption.gd
static func collect(boundary: PackedVector2Array, road_rows: Array, options: Dictionary = {}) -> Dictionary
	# {version, rows, inside_count, along_count, segment_ids, issues}
	# rows: {segment_id, points, half_width, sidewalk_width, profile_id,
	#        adopted, protected, preclipped, span_index, position: &"inside"|&"along"}
static func centrelines(road_rows: Array) -> Array[Dictionary]
	# {segment_id, points, half_width, sidewalk_width, profile_id}
static func protected_segment_ids(rows: Array) -> Array[StringName]
static func total_length(rows: Array) -> float
static func all_protected(rows: Array) -> bool

# systems/community/site/ExternalLinker.gd
static func resolve(entries: Array, road_rows: Array, options: Dictionary = {}) -> Dictionary
	# {links, edges, junctions, preview, issues, unlinked}
static func classify(entry: Dictionary, road_rows: Array, options: Dictionary = {}) -> StringName
static func normalize_mode(value: Variant) -> StringName   # EntryNode.Mode index or &"road"/&"bike"/&"walk"
const KIND_JOIN := &"join"; const KIND_T := &"t"; const KIND_CROSSING := &"crossing"; const KIND_CURB := &"curb"

# systems/community/site/NeighbourSnap.gd
static func snap(boundary: PackedVector2Array, neighbours: Array, options: Dictionary = {}) -> Dictionary
	# {boundary, welded_count, sliver_count, clipped, shared_edges, welds, slivers,
	#  overlap_before_m2, overlap_after_m2, ok, issues}
static func pair_entries(own_entries: Array, other_entries: Array, options: Dictionary = {}) -> Dictionary
	# {pairs, entries, other_entries} — rows gain pair_id
static func overlap_area(poly: PackedVector2Array, neighbours: Array) -> float
static func shared_edges(boundary: PackedVector2Array, neighbours: Array) -> Array[Dictionary]

# systems/community/generation/StreetSynth.gd (additive; generate() signature unchanged)
#   params.adopted_edges  — adoption rows; wins over the `existing` argument
#   existing row keys     — preclipped: bool, span_index: int, protected: bool
#   entry row key         — pair_id: StringName
static func clip_spans(points: PackedVector2Array, poly: PackedVector2Array) -> Array[PackedVector2Array]
static func existing_bands(rows: Array) -> Array[Dictionary]          # {key, points, half_width}
static func street_overlap_ratio(points: PackedVector2Array, existing_rows: Array, half_width: float) -> float
static func clear_of_existing(ctx: Dictionary, points: PackedVector2Array, half_width: float, max_ratio: float = 0.5) -> bool

# systems/community/WorldSnapshot.gd — two additive keys (no key renamed or removed)
#   road_nodes         Array[Dictionary] {node_id, pos}
#   community_entries  Array[Dictionary] {community_id, id, mode, pos, inward}
```

**Wiring still needed outside this grant (priority order for the integrator):**

1. `CommunityPlannerSession` (CP2.1's file, not mine) should build
   `existing = ExistingRoadAdoption.collect(...)["rows"]` (or set `params.adopted_edges`) instead of
   handing `PlanEvaluator` raw `road_edges`; without it, plans adopt roads at the default half width
   and cleanup may re-anchor a road node.
2. `ExternalLinker.resolve()` needs a caller for Gate 2 / the access step: `unlinked` is the "connects
   when a road reaches it" advisory, `junctions`/`edges` are what CP4.1's commit must weld/apply.
3. `NeighbourSnap.snap()` / `pair_entries()` need a session caller on boundary edits and on entry
   edits; the pairing is inert until the entry rows carry `pair_id`.
4. Preview: link/crossing/curb preview rows are plain data; `systems/community/preview/**` and
   `ui/community/**` do not draw them (the Wave 3 guide gap is still open).

### Visual check

**NOT RUN — headless only.** There is no windowed probe for CP4.2 and `ui/community/dev/**` is lane
H, outside this grant. Exact check for the integrator (release scenario 4, second community): open
the planner, draw community A, press P again and draw B snapped to A's edge — B's corner handles must
sit exactly on A's vertices with no visible gap or overlap ribbon; place one road entry on each side
of the shared edge within 5 m and confirm a single through street (no cul-de-sac pair); draw an area
across an existing road and confirm the road appears once (existing ribbon, `source existing`) with
the new streets meeting it at right angles, and that committing charges no metres for it.

### Contract requests

None. No frozen name, parameter or return type changed. All additions are additive and optional:
`StreetSynth.generate(boundary, entries, params, existing)` keeps its signature and a record without
the new keys means exactly what it meant before (verified by CP1.3 staying byte-identical).
`WorldSnapshot.build()` keeps every existing key.

One **proposed (non-blocking) CR** for the integrator to file, not applied here:

```markdown
### CR-XXX — RoadService needs `get_plan_centrelines(rect) -> Array[Dictionary]`
- Requested by: lane P (CP4.2)
- Why: `query_edges_in_rect()` publishes per-side 2 m curb spans, so the planner has to invert
  `centre = a - right * half * side` to recover a centreline. That inversion is exact on a straight
  run and approximate at a curve joint, which can shift an adopted road by up to ~half a width there.
- Proposed signature: `func get_plan_centrelines(rect: Rect2) -> Array[Dictionary]`
  `# -> [{segment_id, points, half_width, sidewalk_width, profile_id}]`
- Fallback used meanwhile: `ExistingRoadAdoption.centrelines()` reconstructs from curb rows
  (tests assert the true half width, not the reconstruction error).
- Blocks: nothing.
```

### Known gaps / remaining work

1. **Wiring** (above) — the three site modules are library code until the session calls them.
2. **Spacing versus fixed roads.** Because adopted roads join after cleanup, a crossing that lands
   within 30 m of another junction is not merged (merging would move the road). Gate 3 does not test
   spacing, so this is an advisory-shaped gap: suggest a Gate 3/4 advisory
   `intersection_spacing_near_existing` in CP4.1 rather than a generator change.
3. **Along-boundary frontage.** When a road's corridor only touches the boundary, the adopted
   centreline stays outside and the strip carved inside is thinner than the block minimum; lots then
   front the boundary line itself rather than a carved band. Correct geometry, weaker frontage
   semantics — a CP5.2/CP5.3 refinement.
4. **Curving/Mixed rings** are cleared by the generic duplicate removal rather than a pre-check, so a
   ring that grazes an adopted road loses whole edges (nodes are cleaned up) instead of being split.
5. **Curb ramps** are straight connectors with a preview polygon; the road lane's real curb cut
   (`RoadService.prepare_driveway_connection`, CR-057) is not invoked — CP4.1/CP4.3 territory.
6. **Determinism** is proven for adopted roads (same input, `var_to_str` identical) and unchanged for
   CP1.3's fixtures, but the pair edge and link descriptors have no save/reload test yet because
   neither is persisted by this task.
