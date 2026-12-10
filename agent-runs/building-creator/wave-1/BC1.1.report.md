# BC1.1 — Exterior footprint compiler: report

- **Lane:** B · shell geometry
- **Prompt:** `docs/building-creator/prompts/BC1.1.prompt.txt`
- **Date:** 2026-12-09
- **Routing:** Tier 1 local (this checkout). No frontier call was made.
- **Requires:** the accepted Wave 6 baseline. Preflight on the pre-wave tree in this checkout:
  `scripts/check.sh` exited 0 (242 scripts) and `scripts/test.sh` exited 0 (28,281 assertions).

## 1. Files

| Action | Path |
|---|---|
| created | `systems/building_editor/ExteriorShapeKernel.gd` (1,351 lines after the review fixes) |
| created | `systems/building_editor/ExteriorShapeKernel.gd.uid` (engine-generated sidecar) |
| created | `tests/test_bc11_shape.gd` (684 lines, 29 test methods, 244 assertions after the review fixes) |
| created | `tests/test_bc11_shape.gd.uid` (engine-generated sidecar) |
| edited | none |

Nothing outside the grant was written. `docs/CONTRACT-REQUESTS.md` was not touched.

## 2. What the kernel does

`ExteriorShapeKernel.compile(sources)` is a pure XZ plan compiler for **one story**. It reads
value dictionaries, never mutates the caller's array, and returns one value dictionary. Two
calls with the same geometry return the same whole result in any input order, including the
issue list, which is sorted canonically (code, target id, reason).

Mechanics, in order:

1. **Normalise** every source: finite numbers, positive rectangle size (a negative `Rect2` is
   normalised), minimum length. A rejected source gets a **blocking** issue and is dropped; the
   remaining sources still compile. Duplicate ids keep the first in canonical order.
2. **Canonical sort** by `(kind rank, id, geometry)`, so input order cannot change the result.
3. **Planar graph**: four counter-clockwise sides per block plus one straight edge per full wall.
   Every edge is split at proper intersections and at every other edge's endpoint that lies on it
   (T-junctions). Points closer than 1 mm share one node (a true neighbour search, snapped to the
   cluster's smallest point), and coincident pieces are **merged into one span**. Half walls
   and fences never enter this graph.
4. **Face classification** with the face on the left (the same rotation rule `FloorData` uses):
   - a bounded face whose sample point is inside a block is solid, and the sample must reach the
     point without crossing a span, so a millimetre gap cannot move it into a neighbour;
   - a bounded face outside the blocks is solid only when a **full wall** on its boundary is used
     once and the face is not inside a courtyard. A stub used twice (down one side, back the
     other) never closes;
   - courtyards are computed from a **block-only** pass, so no wall can ever fill one
     (DESIGN: "An enclosed courtyard remains open to the sky unless a roof piece is explicitly
     placed over it").
5. **Boundary loops**: spans with solid on one side only, oriented solid-on-the-left. Outward
   loops are counter-clockwise, courtyard loops clockwise. Each loop is emitted twice: a clean
   corner-only render polygon, and a detail chain that is split at every source junction.
6. **Attribution**: every exterior span lists every source edge that covers it, with the block
   side index and the parametric range along that source. Interior and buried spans never appear,
   so a coincident edge cannot become a second wall. `source_summary` gives the exterior, buried
   and open length of every source.
7. **Issues** use the DESIGN shape: stable `code`, `severity` (`blocking` / `advisory`),
   player-readable `reason`, `target_id`.

### Public API

```gdscript
class_name ExteriorShapeKernel
extends RefCounted

static func compile(sources: Array) -> Dictionary
static func block_source(id: StringName, rect: Rect2) -> Dictionary
static func wall_source(id: StringName, start_pt: Vector2, end_pt: Vector2,
        kind: StringName = &"wall") -> Dictionary      # &"wall" | &"half_wall" | &"fence"
static func closes_envelope(kind: StringName) -> bool   # block or full wall only

const SOURCE_BLOCK := &"block"
const SOURCE_WALL := &"wall"
const SOURCE_HALF_WALL := &"half_wall"
const SOURCE_FENCE := &"fence"
const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const STRUCTURAL_GRID := 0.25                           # published, callers snap; the kernel does not
const WELD_TOLERANCE := 0.001
const MIN_SPAN := 0.001
const SAMPLE_OFFSET := 0.01                              # first face-sample step
const SAMPLE_STEPS: Array[float] = [0.01, 0.005, 0.0025, 0.0005]
```

Result keys:

| Key | Type | Meaning |
|---|---|---|
| `compiled` | `bool` | at least one source was accepted |
| `has_envelope` | `bool` | at least one exterior loop exists |
| `is_closed` | `bool` | envelope exists, no blocking issue, no open full wall |
| `area` | `float` | outer areas minus courtyard areas, m² |
| `bounds` | `Rect2` | bounds of the exterior loops, XZ |
| `exterior_loops` | `Array[PackedVector2Array]` | CCW, canonical start, corner-only |
| `courtyard_loops` | `Array[PackedVector2Array]` | CW, canonical start, corner-only |
| `components` | `Array[Dictionary]` | `index`, `outer_loop`, `area`, `courtyard_loops`, `spans`, `courtyard_spans`, `source_ids`, `has_walls` |
| `spans` | `Array[Dictionary]` | one record per detail edge: `start`, `end`, `length`, `direction`, `outward`, `component`, `loop_kind`, `loop_index`, `sources`, `coincident`, `wall` |
| `source_summary` | `Dictionary` | per source id, including half walls and fences: `kind`, `exterior_length`, `buried_length`, `open_length`, `on_envelope`, `decoration` |
| `open_spans` | `Array[Dictionary]` | full-wall drafts: `id`, `start`, `end`, `length`, `reason` |
| `decorations` | `Array[Dictionary]` | half walls and fences: `id`, `kind`, `start`, `end`, `length`, `thickness`, `height`, `closes_envelope = false` |
| `issues` | `Array[Dictionary]` | `code`, `severity`, `reason`, `target_id` |
| `orphan_courtyards` | `int` | defensive canary; a hole that found no component (expected 0) |

A `spans[].sources` entry is `{id, kind, side, t0, t1}`: `side` is 0= south, 1= east, 2= north,
3= west of the block (counter-clockwise) and `-1` for a drawn segment; `t0..t1` is the covered
range measured along that source's own direction.

Issue codes: `bad_source`, `missing_source_id`, `duplicate_source_id`, `unknown_source_kind`,
`zero_area_block`, `zero_length_wall`, `no_sources` are blocking per source; `point_contact`,
`open_wall`, `unattributed_span`, `no_envelope` are advisory.

## 3. Input / output examples

### 3.1 L shape — two blocks sharing part of an edge

```gdscript
var result := ExteriorShapeKernel.compile([
    ExteriorShapeKernel.block_source(&"blk_a", Rect2(0, 0, 10, 4)),
    ExteriorShapeKernel.block_source(&"blk_b", Rect2(0, 4, 4, 4)),
])
# is_closed = true, components = 1, courtyard_loops = [], area = 56.0
# exterior_loops[0] = [(0,0), (10,0), (10,4), (4,4), (4,8), (0,8)]   (CCW)
# spans = 7: six corners plus (0,4), where the two blocks' west sides meet.
#             The shared edge y = 4, x = 0..4 is interior and is not a span.
# source_summary[&"blk_b"].buried_length = 4.0
```

### 3.2 Block plus a manually closed wing

```gdscript
ExteriorShapeKernel.compile([
    ExteriorShapeKernel.block_source(&"house", Rect2(0, 0, 6, 4)),
    ExteriorShapeKernel.wall_source(&"wing_s", Vector2(6, 0), Vector2(10, 0)),
    ExteriorShapeKernel.wall_source(&"wing_e", Vector2(10, 0), Vector2(10, 4)),
    ExteriorShapeKernel.wall_source(&"wing_n", Vector2(10, 4), Vector2(6, 4)),
])
# is_closed = true, area = 40.0 (24 m² block + 16 m² wing), components = 1
# exterior_loops[0] = [(0,0), (10,0), (10,4), (0,4)]
# source_summary[&"house"].buried_length = 4.0      # the east side is hidden by the wing
# components[0].source_ids = [&"house", &"wing_e", &"wing_n", &"wing_s"]
```

### 3.3 Courtyard — a ring of four blocks

```gdscript
ExteriorShapeKernel.compile([
    ExteriorShapeKernel.block_source(&"blk_s", Rect2(0, 0, 10, 2)),
    ExteriorShapeKernel.block_source(&"blk_n", Rect2(0, 8, 10, 2)),
    ExteriorShapeKernel.block_source(&"blk_w", Rect2(0, 2, 2, 6)),
    ExteriorShapeKernel.block_source(&"blk_e", Rect2(8, 2, 2, 6)),
])
# is_closed = true, components = 1, area = 64.0 (100 - 36)
# exterior_loops[0] = [(0,0), (10,0), (10,10), (0,10)]        CCW, area +100
# courtyard_loops[0] = [(2,2), (2,8), (8,8), (8,2)]           CW,  area  -36
```

### 3.4 Refusals and open work

- A zero-size block or a zero-length segment: blocking issue, source dropped, the rest compiles.
- Two blocks touching at one corner: two components, each loop simple, advisory `point_contact`.
- Two walls on the same side or the same block side twice: one coincident span, one wall.
- A full wall with a free end in open air: `open_spans`, `is_closed = false`.
- A full wall joined at both ends that closes nothing (for example a chord across a courtyard):
  not an open draft and never filled; the courtyard stays a hole.
- A half wall or fence that geometrically closes a wing: still a decoration, no floor added.

## 4. Acceptance checks

| Prompt acceptance | Test |
|---|---|
| L shape | `test_l_shape_unions_two_blocks_into_one_loop` |
| two touching blocks | `test_two_touching_blocks_lose_the_shared_wall` |
| block plus manually closed wing | `test_block_plus_manually_closed_wing_builds_one_outline` |
| open corner | `test_open_corner_reports_open_walls_and_keeps_the_block` |
| courtyard | `test_courtyard_is_a_clockwise_hole_loop`, `test_a_wall_chord_never_fills_a_courtyard`, `test_a_free_ended_wall_in_a_courtyard_is_an_open_draft` |
| two structures | `test_two_structures_are_separate_canonical_components` |
| full / half / fence combinations | `test_full_walls_close_the_wing_and_half_walls_and_fences_never_do` |
| reordered inputs keep canonical loop order | `test_reordered_inputs_keep_the_canonical_result` (whole-result comparison of forward, reversed and rotated input) |
| repeated calls | `test_repeated_calls_match_and_input_is_untouched` |
| zero area / intersections / point contacts / open drafts | `test_zero_area_and_degenerate_sources_are_refused`, `test_overlapping_blocks_share_one_outline`, `test_wall_through_a_block_is_buried_inside_it`, `test_point_contact_keeps_two_components_and_warns`, `test_a_wall_inside_a_block_is_buried_and_still_closed` |
| stable winding | `test_every_loop_has_canonical_winding_and_start` |
| coincident edges | `test_two_walls_on_one_side_become_one_coincident_span`, `test_a_wall_drawn_on_a_block_side_does_not_double_the_wall` |

## 5. Commands and real results

Final run on the post-review tree (2026-12-09):

| Command | Exit | Observed |
|---|---:|---|
| `bash scripts/check.sh` | 0 | `check: 257 scripts, 0 parse failures` · `check.sh: OK (project parse)` |
| `bash scripts/check.sh res://systems/building_editor/ExteriorShapeKernel.gd` | 0 | `check: 1 script, 0 parse failures` |
| `bash scripts/test.sh bc11_shape` | 0 | `test_bc11_shape.gd 244 assertions, 0 failures` · `tests: 244 assertions, 0 failures` |
| `bash scripts/test.sh` | 0 | `test_bc11_shape.gd 244 assertions, 0 failures` · `tests: 29561 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd 478 assertions, 0 failures` · `tests: 478 assertions, 0 failures` |

A test that would fail if the feature were removed: every loop assertion compares the exact
expected polygon vertex by vertex, and the refusal tests assert both the issue code and the
surviving geometry. The 244 assertions come from 29 test methods, and nine of them compare exact
loop polygons.

### Parallel-lane failures seen during the run (not from this lane)

- One run had `check: 254 scripts, 2 parse failures`: one was mine (`ExteriorShapeKernel.gd:510`,
  a type-inference error, fixed before any test passed), the other was BC1.4's
  `ui/building_creator/building_creator_hud_host.gd` (missing `BuildingCreatorHud`, fixed by its
  owner). Final parse gate is clean.
- One run had one `test_bc15_policy.gd` failure while that file was still being edited (file mtime
  one minute before the run). Its owner fixed it; the final full run is green.
- One run had three `test_scenarios.gd` save/load failures. That suite uses a fixed `user://`
  save slot and five sibling Godot suites were running at the same time (`tasklist` showed five
  `Godot_v4.8-beta3_win64_console.exe` processes); one run's `_begin()` deleted another's save.
  This is the documented parallel-run hazard that `TestCase.session_slot()` exists for. The retry
  on a quiet tree is green. Nothing in this lane touches `user://`.

## 6. Windowed check

- **Boot smoke: PASS.** Command:
  `GODOT_BIN="$(bash scripts/godot.sh)" && "$GODOT_BIN" --path . --quit-after 120`
  Observed: exit 0, `Vulkan 1.4.359 - Forward+ - Using Device #0: AMD Radeon RX 9060 XT`, empty
  stderr. The game boots with the new class registered.
- **Studio entry: NOT RUN.** BC1.1 is a headless geometry kernel: it has no scene, no HUD and no
  Studio wiring, so there is no new visual to see. Exact check for the integrator at the wave
  gate: open the game, enter the existing Build/Studio entry, open a stock shell, orbit the
  camera, and confirm the shell still renders and can be cancelled without a script error. The
  kernel is consumed by BC2.1, not by the current Studio.

## 7. Exact interface handoffs

- **BC2.1 / BC4.2 (Studio and Assembly):** call `ExteriorShapeKernel.compile(sources)` once per
  story with the story's blocks and drawn segments. Use `exterior_loops` for the slab triangulation
  (`Geom2D.triangulate()` accepts them as they are: CCW, simple), `courtyard_loops` as holes, and
  `spans` (or `components[i].spans`) to emit exterior wall boxes. `source_summary[id]` says which
  standalone walls are buried and must not be rendered separately, and which are exterior.
  `open_spans` and `issues` are the reasons to show while a shell is unfinished; `is_closed` is the
  commit gate for one story.
- **Legacy adapter:** `WallSegment.polyline()` already returns chords for an arc; tessellate an arc
  into straight `wall_source()` entries before calling the kernel. Half walls and fences go in with
  `kind = &"half_wall"` or `&"fence"` and come back in `decorations`; they never close the envelope.
- **BC1.2:** independent, as required. The kernel takes value data and does not read the draft.
- **No ServiceLocator key, no autoload, no `data/` Resource** was introduced.

## 8. Contract requests

**None.** The kernel is a new file; no frozen signature, autoload, `data/` type or `project.godot`
key was changed. There is no proposed exception to record under skills/01 §11. The existing
`FloorData.compute_slab_polygon()` remains the legacy path and is untouched.

## 9. Known gaps and remaining work (honest)

1. **One story only.** No elevation, story heights or roof. The caller compiles each story.
2. **Axis-aligned blocks only.** A block is a `Rect2`; oriented blocks are not accepted, and an
   arc wall must be tessellated by the caller. Curves and rotated massing belong to BC3.5.
3. **A wall-only square standing inside a courtyard is not filled.** Courtyards are derived from
   the blocks alone and can never be wall-filled, which is what protects DESIGN's courtyard rule.
   A free-standing wall shell in open ground (outside the blocks) is filled and is a valid
   component; the same shell inside a courtyard stays air. Documented, not accidental.
4. **Detail spans keep source junctions.** The L shape has 7 detail spans for 6 corners; the loop
   polygons are corner-only. A renderer that wants exactly one wall per loop edge can walk the
   loop polygons, or merge consecutive collinear spans with the same source set.
5. **Face sampling checks the path, not only the distance.** The sample walks out from a face
   edge in steps from 1 cm down to 0.5 mm and is accepted only when the move crosses no other
   span, so two shells 10 mm apart stay two shells and a free wall 9 mm from a block stays open.
   A bounded pocket thinner than 0.5 mm is kept as air, which is the conservative answer. The
   weld is a true 1 mm neighbour search: endpoints closer than 1 mm share one node and the node
   snaps to the cluster's smallest point, so a 0.6 mm wall gap closes with no coordinate drift.
6. **`compile()` is one long function.** The face walk and the boundary walk share a rotation rule
   but are implemented twice; a shared tracer would be a readability refactor, not a behaviour
   change. The 242 assertions pin the current behaviour, so it is safe to defer.
7. **`orphan_courtyards` is always 0 today.** It is kept as a canary: a nonzero value means a hole
   lost its component (a real bug), and the wave report would show it.
8. **The shared full-suite gate can go red under parallel runs** through the fixed `user://` save
   slot in `test_scenarios.gd` (section 5). The integrator should run the wave gate on a quiet
   checkout.
9. **Wave completion still needs the integrated windowed check** at the Studio entry (section 6),
   which BC1.1 cannot perform by itself.

## 10. Review fixes (2026-12-09, after `BC1.1.check.md`)

`agent-runs/building-creator/wave-1/BC1.1.fix.report.md` lists each finding, its verdict and its
regression test. In short:

- the 1 cm face sample now validates that the step reaches its own face, and the unbounded and
  degenerate faces are air, so two shells 10 mm apart stay two shells;
- the weld is a true 1 mm neighbour search snapped to the cluster's smallest point;
- `issues` sort canonically by code, target id and reason;
- `source_summary` includes half walls and fences with `decoration = true`, and `open_wall` is
  one issue per source;
- the determinism test compares the whole result, not only the drawing.

The gate lines in §5 are from the settled post-fix run: 244 assertions in this suite and 29,561
in the full suite, all exit 0.
