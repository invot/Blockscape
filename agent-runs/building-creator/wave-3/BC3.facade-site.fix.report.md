## BC3.facade-site — wave 3 fix pass: facade identity and real parking footprint

- Lane: B · facade + site · branch `codex/building-creator`
- Verdict: **PASS.** `check.sh` exit 0, `test_bc32_facade` 409 assertions 0 failures,
  `test_bc34_site` 769 assertions 0 failures, the whole suite 32 990 assertions 0 failures,
  `architecture` 561 assertions 0 failures.
- **Note on the starting point.** The first read missed `BC3.facade-site.review.md` because this
  checkout's `agent-runs/` folder is gitignored and the file tools skip ignored paths; the file is
  present (345 lines, `.done` = `FAIL`). The pass now covers its blocking findings D1 (wall **and**
  curve), D2, D3 and D4, plus the G1 access-aisle gap. G2 (published turning radius exceeds the
  drawn template), G3 (opening at a block seam), G5 and N1/N2 are review notes outside this
  pass's named scope and are unchanged.

### 1. What was wrong and what changed

#### 1.1 A wall drawn in reverse moved the window and turned it round

The resolver treated the stored source fraction `t` as if the wall were still drawn the same way,
and it took the face sign from the current drawing order. A wall redrawn end-for-end therefore
mirrored the opening and put "outward" on the other physical side. A split made it worse because
the kernel's source range flips with the wall.

Fix, in `facade_runs.gd`:

- every run source records the direction it is drawn in and whether the run travels it backwards
  (`aligned`), computed in `collect()` from the story's wall and curve rows;
- the witness now records `source_dir`, the source direction at placement;
- `resolve_anchor()` flips the stored `t` when the current source direction opposes the recorded one
  (the story row when there is one, else the run's own direction, so curves passed as extra runs
  are covered), and flips the run-local offset when the run travels the source backwards;
- the effective face is published on the result and used by the cut, the panels, the overlap
  grouping, a face paint and `repeat_openings()`, so a redrawn wall keeps the same physical side;
- a new `source_fraction()` is the exact inverse, so an anchor round-trips through a run;
- `_outcome_for()` now calls a window whose world point did not move `kept`, not `moved`;
- `_rebound()` mirrors the recorded offset when the rebuilt run starts at the old end, so a
  rebuilt wall drawn the other way does not mirror the opening.

Exact example — 6 × 4 block shell, wall component on the south edge, 1.2 m window at 1.5 m from
the first end, face outward:

A free-standing wall at y = 6, 1.2 m window with its centre 1.5 m from (0,6):

| | centre | normal |
|---|---|---|
| drawn (0,6) → (6,6) | (1.5, 5.9) | (0, 0, −1) |
| redrawn (6,6) → (0,6), old code | (4.5, 6.1) | (0, 0, +1) |
| redrawn (6,6) → (0,6), now | (1.5, 5.9) | (0, 0, −1) |

On a wall that lies on a block edge the whole-edge source range is `[0,1]` either way, so the old
code also keeps the window **before** a split; there the mirror appears only once a crossing block
cuts the span (the reversed story's surviving range becomes `[0.5,1]`, and the stored `t = 0.25`
falls outside it, so the old code reports `split` with no cut). After the fix both stories report
`split` and the reversed cut is the same world point and normal as the forward cut.

A free-standing wall rebuilt with a new id and the other endpoint order brings the window back to
the same point (`rebound`, offset 4.5 m mirrored to 1.5 m). The review's arc — an extra run
`(0,0) → (6,0), bulge 0.2` at `t = 4/6`, redrawn `(6,0) → (0,0), bulge −0.2` — used to mirror the
cut (review: `(3.671, 1.6, 1.047)` forward, `(2.298, 1.6, 1.244)` reversed, normal z sign flipped).
An extra run has no story row to read a direction from, so the resolver now falls back to the run's
own `source_dir`; the two cuts are equal within the 0.001 m assert and the normals agree. The
regression test asserts each case.

Second bug found by the same test: an **inward** face put the cut centre on the wrong side of the
wall by twice the half thickness (0.2 m for a 0.2 m wall). `_cut_box()` multiplied the already
signed normal by the face sign again. It now uses the signed normal once.

#### 1.2 Malformed anchor fields crashed the evaluation or silently became valid data

The old read passed the raw fields to `int()`/`float()`. A Dictionary in `side` is a hard cast
failure inside `evaluate()`, so one corrupt row lost the whole result, including the paint rows in
the same call. A String in `t` became `0.0`, so the opening jumped to the wall start; an unknown
`face` was rewritten to outward, so the opening changed physical side; a String in `witness` was
assigned to a typed Dictionary.

Fix, in `facade_runs.gd`:

- `normalize_anchor()` checks every field with tolerant readers and never casts blindly;
- side names `south`/`east`/`north`/`west` map to 0–3, `none`/`any`/`-1` to a free-standing run,
  and a numeric string is accepted;
- a block must have a side 0–3; a wall or curve must not have one;
- an unreadable witness is dropped with advisory `anchor_bad_witness`, never a block;
- `_sanitize_row()` keeps the stored anchor as it is, so the reason is classified on every read
  instead of being silently rewritten.

| stored field | old result | now |
|---|---|---|
| `side: "south"` | 0 by luck | placed on side 0 |
| `side: "up"` | 0, placed on the south wall | detached `anchor_bad_side` |
| `side: {"x": 1}` | cast error, evaluation aborted | detached `anchor_bad_side` |
| `t: "half"` | `0.0`, placed at the wall start | detached `anchor_bad_t` |
| `face: "sideways"` | rewritten to outward | detached `anchor_bad_face` |
| `source_kind: "tower"` | used as an unknown kind | detached `anchor_bad_kind` |
| `anchor: "nowhere"` | placeholder anchor | detached `anchor_empty` |
| `witness: "oops"` | typed-assignment error | placed, advisory `anchor_bad_witness` |

No-poisoning proof: a story with the valid window, a story-scope paint, two valid extra rows and
six malformed rows returns the same `cost_cents` and the same face-row count as the same story
with only the two valid extra rows.

#### 1.3 The angled parking row used a rectangular bounding proxy

`_parking()` published `SiteGeom.rect_polygon(SiteGeom.bounds(pads))` as its footprint, so an
angled row claimed the empty triangles at its corners. `_overlap_polygons()` then tested that box.

Fix:

- `SiteLayout._parking()` publishes `details.occupied`, the real stall, access-aisle and drive-aisle
  polygons, and sets `footprint` to their union (the largest merged loop, with the old bounds only
  as an unreachable fallback);
- `SiteValidation._overlap_polygons()` reads `occupied` when an item publishes it, and only falls
  back to the footprint (plus a garage/loading apron) otherwise.

Measured, 45° row with 4 stalls, 1 accessible stall, 6 m aisle: 6 occupied loops,
union **170.7889 m²**, bounding box **208.2792 m²** — the old proxy overstated the row by
**37.4903 m²**. The test puts a 0.4 × 0.4 m probe in that empty corner: it overlaps the old box by
0.16 m² and the real pavement by 0.0 m².

Validator before/after: a garage pad at x 12–20, y 0–6 against a row whose real pavement is
x 0–4, y 0–4 inside a 20 × 10 m box — old: `site_overlap` (48 m² of phantom overlap);
now: no overlap; move the occupied loop onto the garage and `site_overlap` returns.

#### 1.4 The accessible aisle was not checked

A sign, bollard, wheel stop or light could stand in the 1.5 m access aisle and the plan still
passed.

Fix, in `SiteValidation.gd`:

- `access_aisle_obstructed` (blocking): a fixture whose footprint overlaps a published access
  aisle by more than 0.01 m² is refused, naming both the fixture and the row;
- `access_aisle_missing` (blocking): a row that reports accessible stalls but publishes no access
  aisle is refused. The catalog cannot produce that row; the guard is for loaded data.

A bollard at the aisle centroid is refused; a bollard at the centre of the next stall is not.
Parking paint on the aisle stays legal (it is not an obstacle).

#### 1.5 Detached plan, stable cents

`normalize()` was already a deep copy; the new field work had to keep it that way, so the test now
locks it: mutating the source plan's controls, position and points leaves the normalised copy
untouched, and mutating the copy does not write back.

`SiteCost._cents()` snaps a quantity to 0.0001 m² before pricing, so float noise from a rotation or
translation cannot move a line by a cent. Measured quote for garage + 45° row + driveway:
**6 991 816 ¢**, identical on a repeat, after `to_dict()`/`from_dict()` (fingerprint equal), after
`translate(6, −4)` and after `rotate(TAU)`.

### 2. Files

Edited, all inside the grant:

| Path | Change |
|---|---|
| `systems/building_editor/features/facade/facade_runs.gd` | anchor hygiene, source orientation, effective face, witness `source_dir`, inverse mapping, outcome point |
| `systems/building_editor/features/facade/facade_openings.gd` | effective face through cut/panels/overlap/repeat, classified rows kept as stored, one-sign cut centre, world-point outcome |
| `systems/building_editor/features/facade/facade_finishes.gd` | face paint follows the effective face; anchor recorded by run offset |
| `systems/building_editor/features/site/SiteLayout.gd` | real occupied polygons, union footprint |
| `systems/building_editor/features/site/SiteValidation.gd` | occupied-loop overlaps, access-aisle obstruction and missing-aisle codes |
| `systems/building_editor/features/site/SiteCost.gd` | quantity snap before pricing |
| `tests/test_bc32_facade.gd` | 2 test methods, +55 assertions |
| `tests/test_bc34_site.gd` | 3 test methods, +27 assertions |

A temporary numeric probe (`SiteFixProbe.gd`) was used for the figures above and deleted; it is not
in the tree. `BC3.facade-site.fix.report.md` and `BC3.facade-site.fix.done` are the named artifacts.

No edit to `BuildingStudio`, `ExteriorAssembly`, `ExteriorDraft`, `project.godot`, `core/`, `ui/`,
`docs/CONTRACT-REQUESTS.md`, roads, zoning or any other lane. No git operation, no child agent.

### 3. Interfaces (additive only)

```gdscript
FacadeRuns.normalize_anchor(value) -> {ok, anchor, code, reason, advisory}
FacadeRuns.source_frame(run, source, side) -> {ok, t0, t1, aligned}
FacadeRuns.source_fraction(run, source, side, local) -> float
FacadeRuns.source_direction(story, source, side) -> Vector2
```

`resolve_anchor()` adds `face` and `advisory` to its result. `witness()` adds `source_dir`.
`SiteLayout` details add `occupied`. New codes: `anchor_bad_side`, `anchor_bad_t`,
`anchor_bad_face`, `anchor_bad_kind`, `anchor_bad_witness`, `access_aisle_obstructed`,
`access_aisle_missing`. No frozen signature changed, so no CR is needed.

### 4. Commands run

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 305 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc32_facade` | `test_bc32_facade.gd 409 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh bc34_site` | `test_bc34_site.gd 769 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `tests: 32990 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 561 assertions, 0 failures` · `test.sh: OK` | 0 |

### 5. Fixtures

**Not rerendered, deliberately.** Both parked images (`BC3.4.preview.png`, `BC3.4.parking.png`) come
from `SitePreview`, which draws the aisle, every stall and every access aisle from
`details`, and **never draws the parking footprint** (only driveways, loading and curb transitions
use `_pad_set`). The change is data, not pixels: no drawn triangle moved. What did change is
measured above with the numeric probe instead. The facade fixtures are data-only as well; the
descriptors changed for the reversed and inward cases and the tests assert them exactly.

### 6. Known gaps

- An anchor stored **before** this pass carries no `source_dir` in its witness, so the flip cannot
  be detected and the old mapping stands. No such row exists: wave 3 is uncommitted and every row
  is created by this module. Rows written from now on carry the field.
- A fully free-standing wall that a block covers loses the whole face (the kernel's envelope rule,
  `buried`), which is why the split case is exercised through a wall drawn on a block edge.
- The access-aisle check covers signs, bollards, wheel stops and lights. Another hard pad over the
  aisle is already caught by `site_overlap` on the occupied loops.
- `FacadeOpenings` is still the large file the BC3.2 report flagged; this pass did not split it.
