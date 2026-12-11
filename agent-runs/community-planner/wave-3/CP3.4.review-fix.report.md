# CP3.4 review-fix — a walk gap now builds a real walkway

Lane: CP3.4 (community planner, gaps/walk-throughs). Files touched: `systems/community/editing/GapAlleyModule.gd`,
`systems/community/pipeline/PlanEvaluator.gd`, `tests/test_cp34_gaps_alleys.gd`. No git mutations.

## 1. Finding

A `walk` gap was geometry only in the lots: `GapAlleyModule.walk_path()` produced a hover guide
(`kind: &"walk_path"`) that the overlay drew, and the tiler produced the corridor as a `path` lot
item. Nothing in the evaluated plan described the walk *as a path*: `result["paths"]`, `counts.path_m`
and `QuoteEstimator` all read `street_graph.edges` filtered on `class == &"bike"/&"walk"`, so a
walk gap contributed 0 m of path, 0 cents, and vanished from the plan on commit while its lot band
stayed carved. The guide could also disagree with what a walk "through" means (it stopped at the
spine for a plain block).

## 2. Change

**`GapAlleyModule.walk_span(block, params, s_center)`** — the span a walk is *built* over, pure and
static:

- `FrontageLoop.inward_ray()` at the gap's centre, `ray_exit_distance()` to the opposite side: one
  straight frontage-to-frontage crossing, so the band is a rectangle, not an L.
- Refused when the crossing exceeds `WALK_THROUGH_LIMIT_M` (120 m, unchanged constant),
  is degenerate (`no_chord`), or either end is not on ground. `_ground_kind()` resolves an end
  against the graph: an edge's band (`half_width` + `GROUND_TOLERANCE_M` 0.5 m) yields
  `KIND_STREET`, or `KIND_ALLEY` for an alley edge; a verge, block spine or the plan boundary
  yields `&""` and the walk is refused (`no_frontage` / `no_far_ground`). This is geometric on
  purpose: the stretch tag under a mid-block point reads `street` (same `s` as the frontage it
  projects to), so a tag lookup would have accepted walks that stop inside the block.
- Returns `{ok, reason, points, length_m, start_kind, far_kind, s_center}`.

**`GapAlleyModule.walk_path()`** now returns the span when `walk_span()` accepts it, and only falls
back to the old rear/spine guide otherwise. Hover preview and built geometry are therefore the same
line, and `through`/`target_kind` are computed from `far_kind`.

**`PlanEvaluator._append_walk_gaps()`** — called after block extraction and lot tiling, immediately
before `_collect_paths()`:

- For each `add_gap` record with `gap_kind == &"walk"`, resolve the block by key or by
  `source_block_key` (a carve may have replaced it with halves), resolve its effective params
  (`set_block_depth`), take the gap centre from the record's `s0`/`s1` span (falling back to
  `edge_key`+`t0`/`t1`), and call `walk_span()`.
- On `ok`, append one edge `{class: &"walk", profile_id: &"walkway", points, half_width: 1.5,
  source: &"walk_gap", gap_block_key, gap_far_kind}` plus its two degree-1 end nodes
  (`<key>:a`, `<key>:b`) to the graph. Key is `w:<block_key>:<stable_hash("walk:%.3f" % s_center)>`,
  so it is deterministic across passes and independent of override order; keys already present are
  skipped, so a repeated record cannot add a second walkway.
- Because the walk is added *after* `_build_blocks()` and the lot stage, `BlockExtractor` never
  sees it: the tiler's `path` item stays the corridor's only footprint in the lots and the block
  is not carved twice.

Nothing else reads the graph to build lots, so the walkway shows up exactly once, in:
`result["paths"]` (via `_collect_paths`, `class == &"walk"`), `counts.path_m` (summed from
`paths`), `QuoteEstimator` (class `walk` → `LABEL_PATHS` at the `walkway` rate, and
`quote.new_path_m`), and the overlay. `_junction_count` is unaffected: the two new nodes have
degree 1.

**Omission and removal** need no bookkeeping: the path list is derived from the `add_gap` records on
every pass, so deleting the gap record (or the block it sits in, or making the walk invalid)
produces no edge. There is no stale-path cache.

## 3. Tests

`tests/test_cp34_gaps_alleys.gd` gained five methods, all through the real `PlanEvaluator`:

| Test | What it pins |
|---|---|
| `test_a_walk_gap_becomes_a_real_walkway` | one `walk` path, deterministic `w:` key, 40 m < length < 80 m, both ends within 0.5 m of the block ring, `counts.path_m` == length, the quote's `Paths` line > 0 with `new_path_m` == length, and a second pass on the same snapshot reproduces key and length |
| `test_a_walk_gap_does_not_carve_the_block_twice` | exactly one walk edge, the tiler still types the corridor as `path` items with real width, and the block polygon's area is unchanged |
| `test_a_green_gap_adds_no_path` | a `green` gap produces no path, no path metres, no `Paths` charge |
| `test_removing_the_walk_gap_removes_the_path` | re-evaluating with the record removed drops the path, `path_m` and restores the base lot count |
| `test_a_walk_that_stops_inside_the_block_is_not_built` | a block whose far edge is the plan boundary (fixture `fenced`) is refused: no path, no metres |

The fixture gained `_frame_edges(size, fenced)` / `_plan_snapshot(..., fenced)` and `_bottom_s()`
(the `s` at the middle of the block's bottom ring edge, geometry-picked so a split street edge
cannot move it).

## 4. Verification

| Command | Exit | Result |
|---|---|---|
| `bash scripts/check.sh` | 0 | 450 scripts, 0 parse failures |
| `bash scripts/test.sh cp34_gaps_alleys` | 0 | 175 assertions, 0 failures |
| `bash scripts/test.sh cp22_preview` | 0 | 151 assertions, 0 failures |
| `bash scripts/test.sh cp25_zones` | 0 | 265 assertions, 0 failures |
| `bash scripts/test.sh cp14` | 0 | 130 assertions, 0 failures |
| `bash scripts/test.sh cp33_lot_edit` | 0 | 168 assertions, 0 failures |
| `bash scripts/test.sh architecture` | 0 | 787 assertions, 0 failures |
| `bash scripts/test.sh` (full) | 0 | 44 575 assertions, 0 failures |

Windowed check: **NOT RUN** — needs the integrator's windowed harness (same as CP3.4 and its
follow-up).

## 5. Seams and handoffs

- **CP3.3 / `LotTiler` (unchanged, still their file).** `_apply_overrides`'s `add_gap` still
  inserts the record's stations instead of dropping the stations inside the span, so a 6 m walk
  replays as 23.00 m of `path` items (measured; the carve-twice test asserts the band's width is
  real, not 6.0, so it does not go red until CP3.3 lands). Fixing it changes the corridor's width
  inside the block, not the walkway line the evaluator emits.
- **Commit / CP4.** Walkways are now real graph edges with `source == &"walk_gap"`. If commit
  should only build streets and their paths, filter on that source; no frozen signature changed and
  no consumer needs a new field, so this is a note rather than a contract request.
- **Overlay.** No change needed: `kind: &"walk_path"` guides come from `walk_path()`, which now shows
  the built line, and built walkways arrive as ordinary `walk` paths.
- **CP3.3 gap span.** The walk's frontage position comes from the record's `s0`/`s1`; if CP3.3 pins
  gap edges by record, the centre is unaffected.

## 6. Commit handoff (integrator)

Files in this change:

- `systems/community/editing/GapAlleyModule.gd` — `walk_span()`, `_ground_kind()`, `_edge_points()`,
  `GROUND_TOLERANCE_M`, `walk_path()` delegation.
- `systems/community/pipeline/PlanEvaluator.gd` — `_append_walk_gaps()`, `_walk_gap_rows()`,
  `_gap_center()`, `WALK_GAP_PROFILE`/`WALK_GAP_HALF_WIDTH_M`; the per-block alley work from the
  previous follow-up is in the same file and not yet committed.
- `tests/test_cp34_gaps_alleys.gd` — five new methods (the file is untracked).

Suggested message: `CP3.4 review-fix: build walk gaps as real walk paths` — body: a walk gap now
emits one deterministic `walk` edge (walkway profile, `source: walk_gap`) after the lot stage, so it
reaches `paths`, `path_m`, counts and the quote without carving the block twice; refused when the
crossing is not ground to ground or exceeds 120 m, and removed with its record.
