## CP1.3 review-fix — existing-road clipping on a concave boundary: report

Lane **P** · Wave 1 review-fix · branch `main` · no git operations run.

### The defect

`StreetSynth._clip_polyline_inside()` walked the resampled polyline pairwise and appended both
endpoints of every pair whose *midpoint* was inside the boundary. On a concave boundary the road can
leave and re-enter, and the two inside stretches were concatenated into one array separated by a
gap — so the road was built as a single edge whose centreline ran straight across the outside. That
is a road the player never drew, and every consumer (block extraction, lot frontage, the road-lane
batch in CP2.3) inherited it. The midpoint test also placed the span ends up to 2 m away from the
real boundary crossing.

### The fix

| File | Change |
|---|---|
| `systems/community/generation/StreetSynth.gd` | `_clip_polyline_inside()` replaced by `_clip_polyline_spans(points, poly) -> Array[PackedVector2Array]`; `_add_existing()` builds one node pair and one edge per span |
| `systems/community/generation/StreetGraph.gd` | `clip_segment_to_polygon()` refuses only degenerate segments (see the second bug) |
| `tests/test_cp13_street_synth.gd` | concave re-entry regression + the one-span key assertion |

Behaviour now:

- **Exact clipping.** Each sampled pair is clipped with `StreetGraph.clip_segment_to_polygon()`, so
  a span starts and ends on the boundary line, not on the nearest 2 m sample. Contiguous inside
  pieces are stitched (`0.001 m` tolerance) into one span; a piece that starts somewhere else opens
  a new span.
- **Spans stay separate.** Spans are returned as a list; nothing concatenates them. Each span
  becomes its own pair of nodes and its own edge.
- **Keys.** Span 0 keeps the keys a road that never leaves the shape always had
  (`g:existing:<segment_id>`, `n:existing:<segment_id>:0/1`), so existing single-span plans do not
  change. Later spans get a stable structural suffix: `g:existing:<segment_id>:<index>`,
  `n:existing:<segment_id>:<index>:0/1`, with the same `:b` split convention as every other edge
  when a crossing splits them.
- **Segment id retained.** Every span carries `existing_segment_id = <segment_id>` (plus `source`
  and `class = &"existing"`), so CP2.3's `apply()` can map several edges back to one road.
- **Reported.** More than one span raises one advisory issue `existing_road_split`
  ("clipped into N pieces") against the segment id. Advisories never block.
- Spans shorter than `StreetGraph.MIN_EDGE_LENGTH_M` (2 m) are dropped; a road wholly outside still
  reports `existing_road_outside`.

### Second bug, found while fixing the first

`StreetGraph.clip_segment_to_polygon()` began with `if length < MIN_EDGE_LENGTH_M: return out` — a
2 m guard. Existing roads are resampled at exactly `DRAFT_SAMPLE_M` (2.0 m), so every other pair
lands a fraction *under* 2.0 and was silently dropped. The first working version of the span
clipper therefore produced five bogus spans for a straight road inside a plain rectangle, with
2 m and 18 m holes, which in turn broke junctions (33° at `n:existing:seg_test:3:1`) and left a
node unreachable. The guard now refuses only degenerate input (`< 0.001 m`); every caller clips
longer segments (grid lines, line-of-sight, existing roads), so nothing else changes.

### Regression test

`test_existing_road_reentering_a_concave_boundary_is_not_joined` — a 200 × 150 m rectangle with a
60 × 90 m notch cut from its top edge (CCW, concave, 8 vertices) and an existing road at
`y = 100` from `(0, 100)` to `(200, 100)`, which is inside for `x < 70`, outside across the notch,
and inside again for `x > 130`:

- exactly **two** distinct span base keys, `g:existing:seg_notch` and `g:existing:seg_notch:1`;
- the cut ends are within **1 m** of `(70, 100)` and `(130, 100)` — i.e. clipped exactly where the
  road leaves and comes back;
- no span's samples cross the notch (`x <= 70.5` or `x >= 129.5`), and every sample is inside the
  boundary;
- the two spans total **140 m**, not the 200 m chord the old code drew;
- every span keeps `existing_segment_id = &"seg_notch"`;
- the plan reports `existing_road_split`.

`test_existing_road_is_kept` gained the assertion that a road that never leaves the shape keeps the
plain span key `g:existing:seg_test`, which locks the "one-span keys unchanged" promise.

### Commands run (real exit codes)

| Command | Exit | Result |
|---|---|---|
| `bash scripts/check.sh res://systems/community/generation/StreetSynth.gd` | 0 | parses |
| `bash scripts/check.sh res://systems/community/generation/StreetGraph.gd` | 0 | parses |
| `bash scripts/check.sh res://tests/test_cp13_street_synth.gd` | 0 | parses |
| `bash scripts/test.sh cp13_street_synth` | 0 | `tests: 2331 assertions, 0 failures`, `PERF cp13_400_grid: 21.4 ms` |
| `bash scripts/test.sh` | 0 | `tests: 42488 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | 0 | `tests: 714 assertions, 0 failures` |
| `bash scripts/check.sh` | 0 | `check: 404 scripts, 0 parse failures` |
| windowed | NOT APPLICABLE | headless generation only |

No `print()`/`DEBUG` residue is left in the touched sources or the test.

### Contract requests

None. No frozen signature changed. `StreetSynth.generate()` is untouched; the span keys are the
existing structural convention (`<base>` plus `:<index>`), and `existing_segment_id` is used exactly
as DESIGN §6.3 defines it.

### Remaining work

- **P1** CP2.3: `apply()` must tolerate one `segment_id` mapping to several spans (the `:index`
  suffix is the map key), and `revert()` must restore all of them.
- **P2** A span that ends on the boundary currently becomes an `end` node and may be joined to the
  plan by `connect_components` (a new `local` edge). If the road lane would rather keep it as a
  stub, that is a CP2.3 decision, not a generation one.
- **P2** Terrain weighting is still deferred to CP2.2; Gate 3 remains in CP4.1. The RoadDraftMath
  parity handoff from `CP1.3.followup.report.md` is unchanged.
