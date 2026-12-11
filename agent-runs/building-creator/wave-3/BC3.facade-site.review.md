# BC3.2 / BC3.4 review — malformed anchors, parking and persistence

**Verdict: FAIL (defective).** Three defects reproduce from the shipped code and are not covered by
either suite: a reversed wall moves an opening to the mirrored position, flips its face and reports
`kept`; malformed anchor values raise script errors, and one malformed paint row makes
`FacadeModule.evaluate()` return `{}`; an angled parking row is tested on a bounding box, so a garage
1.5 m clear of the pavement gets a blocking `site_overlap`. A fourth, minor defect silently maps a
text `side` to a real wall.

- Repository: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Reviewed: `systems/building_editor/features/facade/**` (BC3.2),
  `systems/building_editor/features/site/**` (BC3.4), `tests/test_bc32_facade.gd`,
  `tests/test_bc34_site.gd`, `docs/building-creator/DESIGN.md`
- Method: read the frozen seams, ran the scoped gates, then ran read-only headless probes from the
  OS temp folder against the real `class_name` API. **No implementation or test file was edited.**
  No commit was made. The probes create no nodes and no project files; they were deleted after the
  run.
- This checkout already had many modified/untracked wave files. My only writes are the two review
  artifacts named in the prompt.

## 1. Gates (real output, run from the repo root)

| Command | Output | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 303 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc32_facade` | `test_bc32_facade.gd 354 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc34_site` | `test_bc34_site.gd 742 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 557 assertions, 0 failures` | 0 |

The suites are green because every defect below lies outside what they assert (§7).

## 2. Verification matrix

| Area | Result | Where |
|---|---|---|
| Malformed anchors | **FAIL** — D2, D4 | `t`, `side`, `witness`, `offset_m` garbage; cascade to `{}` |
| Wall reversal | **FAIL** — D1 | free wall and curve reversed; mirrored cut, `kept` |
| Wall split | pass | `split` on the surviving span; middle row `detached` + `anchor_split` |
| Opening at a seam | gap — G3 | 1.0 m window at a shared 3 m seam refused `opening_oversized` |
| Finish scopes | pass | story/perimeter/face precedence, inward-only face, courtyard skip, curve run, buried anchor |
| Spline corner cases | pass | 8 cases: fold, reversal, self-cross, bends, short legs |
| Parking overlap | **FAIL** — D3 | 45° row + garage 1.544 m clear → blocking `site_overlap` |
| Claimed accessible clearances | gap — G1 (aisle), G2 (turning radius) | fixture in the 1.5 m aisle → `ok=true`; 10 m claimed, 3.75 m drawn |
| Invalid / detached proposals | gap — G5 | `propose({})` → `preview.ok=true`, nothing placed |
| Detached rows / plans across serialization | pass | opening keeps `state`/`outcome`/code; site plan keeps ids, area, fingerprint |
| Quote cents under valid round trips | pass | BC3.2 345 232 → 345 232; BC3.4 13 005 460 → 13 005 460 |

## 3. Defects

### D1 — A reversed wall mirrors the opening, flips its face and reports `kept` (BC3.2, blocking)

Repro:

```gdscript
var forward := {"story_id": "s", "height": 3.0, "blocks": [], "components": [{
    "component_id": "comp_wall", "kind": "wall",
    "a": Vector2(0, 0), "b": Vector2(6, 0), "height": 3.0, "thickness": 0.2 }],
    "features": {"openings": []}}
var placed := FacadeOpenings.add(forward, {"kind": "window", "width": 1.0, "height": 1.2,
    "sill": 1.0, "anchor": {"source": "comp_wall", "source_kind": "wall", "side": -1,
    "t": 4.0 / 6.0, "face": "outward"}})
# reattach the same physical wall drawn the other way: a = (6,0), b = (0,0), same id
var re := FacadeOpenings.reattach(reversed_story)
```

Observed:

```
forward  cut=(4.000, 1.600, -0.100)  normal=(0.000, 0.000, -1.000)  outcome=kept
reattach changed=true  blocking=false
         outcomes=[{ "outcome": &"kept", "state": &"placed", "reason": "", "reason_code": &"" }]
reversed cut=(2.000, 1.600,  0.100)  normal=(0.000, 0.000,  1.000)  outcome=kept  status=placed
```

The opening moved 2 m along the wall and crossed to the other face. The reattachment says a change
happened, raises no issue, and reports `kept` with an empty reason. A curve behaves the same: a run
`(0,0)→(6,0), bulge 0.2` placed at 4 m gives `cut=(3.671, 1.6, 1.047) normal=(-0.158, 0, -0.987)`;
the reversed run `(6,0)→(0,0), bulge -0.2` gives `cut=(2.298, 1.6, 1.244) normal=(-0.158, 0, 0.987)`,
again `kept`/`placed`.

Analysis. The fraction-of-source anchor model is by design (`facade_runs.gd:38-44`): `t` is the
fraction of the source edge, so a reversed edge maps the same fraction from its new start. That part
is deterministic. The defect is the reported outcome and the face:

- `resolve_anchor()` (`facade_runs.gd:392-410`) returns the same `local_t` from the new start, so
  `offset_m` is unchanged. `_outcome_for()` (`facade_openings.gd:721-735`) compares only the run
  length and that offset, so it returns `kept`.
- `_rebound()` already recognises a flipped witness (`facade_runs.gd:564`) but runs only when the
  source id changed. A reverse in place keeps the id, so the guard never applies.
- `_cut_box()` (`facade_openings.gd:795-833`) uses `face_sign()` against the run normal; a reversed
  run's outward normal points the other way, so the cut moves to the opposite wall face.

DESIGN.md:22 requires an anchor to be remapped deterministically and never silently moved: "Retain
opening and attachment anchors when their source wall moves or splits… Never drop it silently." A
mirrored placement with an empty reason and `kept` is exactly that silent move. Expected: mirror
`offset_m` when the witness is flipped and report `moved` (or a named `reversed` outcome with a
reason), or report `kept` only when the physical point is unchanged.

### D2 — Malformed anchors raise script errors; one bad paint row returns `{}` (BC3.2, blocking)

Repro A, an opening row (`anchor.t = Vector2(0.5, 0.5)`, or `null`):

```
SCRIPT ERROR: Invalid call. Nonexistent 'float' constructor.
   at: FacadeRuns.resolve_anchor (res://.../facade_runs.gd:374)
row: blocking=true  status=detached  outcome=missing  code=""  issues=/blocking
```

The row detaches with an **empty reason code**, breaking the "named outcome, never a silent drop"
rule.

Repro B, `anchor.witness = 5` (or `null`):

```
SCRIPT ERROR: Trying to assign value of type 'int' to a variable of type 'Dictionary'.
   at: FacadeOpenings._outcome_for (res://.../facade_openings.gd:725)
row: blocking=false  status=placed  outcome=""   issues=<none>
```

A malformed witness is reported as a valid placement with an empty outcome and no issue.

Repro C, a **paint** row with `anchor.t = Vector2(0.5, 0.5)`, through the public module:

```
SCRIPT ERROR: Invalid call. Nonexistent 'float' constructor.   (facade_runs.gd:374)
SCRIPT ERROR: Invalid access to property or key 'ok' on a base object of type 'Dictionary'.
   at: FacadeFinishes.resolve (facade_finishes.gd:202)
SCRIPT ERROR: Invalid access to property or key 'issues' on a base object of type 'Dictionary'.
   at: FacadeModule.evaluate (facade_module.gd:69)
evaluate returned type=27 size=0
value={  }
```

One bad finish row wipes the whole facade evaluation: `FacadeFinishes.resolve()` returns `{}` after
`resolve_anchor()` errors, then `FacadeModule.evaluate()` reads `.issues` on it and aborts with `{}`.

Cause: `FacadeOpenings._sanitize_row()` (`facade_openings.gd:1200-1234`) copies `anchor` and checks
only `face`. It never checks `t`, `side`, `source`, `source_kind`, `offset_m` or `witness`.
`FacadeFinishes._sanitize_row()` (`facade_finishes.gd:451-470`) does not check `anchor` at all.
Consumers then use untyped `float()` and typed `Dictionary` reads:
`facade_runs.gd:374`, `facade_openings.gd:725,726,729,740`, `facade_finishes.gd:201-202`.

Expected: sanitize `t` to a finite 0..1 number, `side` to an int or `-1`, `offset_m` to a finite
non-negative number, `witness` to a Dictionary (or `{}`), and never index `.ok`/`.issues` on a
failed resolution. A malformed anchor must produce `anchor_empty`/`anchor_missing`, not a script
error.

### D3 — Angled parking overlap is tested on a bounding rectangle (BC3.4, blocking)

Repro: a 45° row (6 stalls, 1 accessible, 6 m aisle) at the origin, plus a detached 2-bay garage
with a 4 m apron at `(-15.5, 6.0)`:

```gdscript
var row := _parking(&"row45", Vector2.ZERO, 45, 6, 1)
var garage := _garage(&"g", Vector2(-15.5, 6.0))   # detached, 2 bays, apron 4 m
SitePlan.preview(_plan([row, garage]), {})
```

Observed: `site_overlap/blocking@row45` (plus advisory `apron_shallow@g`). From the same preview:
the true overlap between the garage's body + apron and **every** parking pad (6 stalls, the access
aisle, the drive aisle) is `0.0 m²`; the nearest gap is `1.544 m`. The scan reported `site_overlap`
for 1 753 garage positions; at least five sampled positions had a genuine gap and zero true overlap
— 0.13 m, 0.48 m, 0.84 m, 1.19 m and 1.54 m.

Cause: `SiteValidation._overlap_polygons()` (`site/SiteValidation.gd:299-315`) returns
`world.footprint` for every hard pad. For a parking row, `SiteLayout._parking()` sets
`footprint := SiteGeom.rect_polygon(SiteGeom.bounds(all_points))` (`site/SiteLayout.gd:417`) — the
axis-aligned bounding box of the angled stalls and aisle. The bbox includes the empty triangles
above/left of the 45° stall band, so a garage clear of the pavement is refused. `_check_overlaps()`
(`SiteValidation.gd:275-297`) never sees the true `pads` array.

Expected: test hard pads against their pad polygons (the parking `pads`), or publish a coverage
polygon per kind. A 1.5 m gap must not be a blocking `site_overlap`.

### D4 — A text `side` is silently mapped to a real wall (BC3.2, minor)

The same stored row with `anchor.side = "east"` gives
`blocking=false status=placed outcome=kept code=""`. `int("east")` is `0`, so the opening is placed
on block side 0 (south) and reported as a normal placement. `facade_runs.gd:373` converts without
validation. A malformed anchor is accepted by accident instead of being refused or detached.

## 4. Clearance gaps (reported, not counted as code defects)

### G1 — A published accessible access aisle is not protected (BC3.4)

A 90° row, 4 stalls, 1 accessible stall puts its access aisle at `(-2.7, 2.7)`, 1.5 × 5.4 m.
A bollard, a sign and a wheel stop at that centroid give:

```
bollard+sign in the access aisle at (-2.7, 2.7) -> blocking=false issues=<none> ok=true
wheel stop in the access aisle                  -> blocking=false issues=<none>
accessibility marking on the aisle              -> issues=<none>   (correct: paint, not a pad)
```

The row publishes `details.access_aisles[]` as a 1.5 m clear aisle (verified: perpendicular width
1.5 m at 45/60/90, area 8.1 m², no overlap with the stall or the drive aisle) and `SiteCost` bills
it (`access_aisle`, 4 200 ¢/m²), but `SiteValidation._check_obstacles()`
(`site/SiteValidation.gd:233-273`) tests fixtures only against garage/loading aprons and path
ribbons. DESIGN.md:27 asks for accessibility markings, not an aisle obstruction rule, so this is a
scope gap rather than a broken contract — but the preview does assert a usable accessible stall
while a fixture stands in it. A blocking issue (or at least an advisory) for an obstacle inside an
`access_aisles` polygon would close it.

### G2 — A garage publishes a turning radius it does not draw (BC3.4)

`turning_radius_m = 10.0`, `apron_depth_m = 7.5`:

```
details.turning_radius_m = 10.0
details.turn_template.radius_m = 3.75
validation issues = attachment_unverified/advisory only
```

`SiteLayout._garage()` (`site/SiteLayout.gd:134`) clamps the drawn template to
`min(turning_radius_m, apron_depth * 0.5)`, but the details keep the requested value and nothing
compares them. The test suite asserts the clamp (`test_garage_front_apron_and_turning_template`,
radius 3.0 on a 6 m apron) but does not reconcile the published number, so above 3.75 m the preview
claims a turning circle the geometry cannot hold. Publish the effective radius or raise an advisory
when the requested radius exceeds the apron.

## 5. Limitations and notes

- **G3 — an opening at a shared block seam is refused.** Two abutting blocks (3 × 4 each) form one
  continuous 6 m wall, but `add` at `block_a t=1.0` (the seam) or `block_b t=0.0` returns
  `opening_oversized`: "This wall face is 3.00 m long; a 1.00 m opening does not fit." The same
  window fits at `block_a t=0.25` (`x=0.75`, correct) and `block_b t=0.5` (`x=4.5`, correct). The
  resolver returns one run (`facade_runs.gd:392-410`) and never tries the collinear neighbour. A
  seam-specific refusal would be honest; today the message blames a 3 m wall.
- **G4 — an out-of-range curve bulge is accepted by a direct caller.** `MassingCurve` clamps to
  `±0.49` (`massing_geom.gd:17`, `massing_curve.gd:425-427`) with an issue, so BC3.5 cannot emit a
  larger value; only a direct `extra_runs` caller can. `FacadeRuns.collect()`
  (`facade_runs.gd:174-205`) accepts it: on a 4 m chord, bulge 1.0 yields radius 2.5 and length
  4.6365, identical to bulge 0.25 but mirrored, because `r = c(1 + 4b²)/(8b)` is invariant under
  `b → 1/(4b)`. Clamp like `WallSegment` or refuse with a named issue.
- **G5 — an invalid proposal is a successful no-op.** `SitePlan.propose(base, {})` and
  `propose(base, {kind: "helipad"})` give `item_id=""`, `item={}`, plan unchanged and
  `preview.ok=true`; `normalize` silently drops an unknown row (kept 2 of 3 items). The only signal
  is the empty id. `SitePlan.propose()` is at `site/SitePlan.gd:214-232`.
- **N1 — `place()`/`translate()` accept non-finite origins.** `site/SitePlan.gd:116,132` store the
  value unchecked. `preview` then re-normalizes and silently resets a non-finite origin to zero
  (`ok=true`, pre-place area); a 1e12 origin gives `ok=true` with an empty footprint (area 0,
  bounds `Rect2()`). The quote stays finite because it reads item-local geometry. Refuse at the
  seam (finite + world bounds).
- **N2 — a face paint whose anchor falls into a split gap becomes blocking
  `paint_face_missing`** and has no `detached` state to rebind, unlike an opening. This matches the
  current design but is worth a decision in BC4.1.

## 6. Verified clean

**Quote cents under valid round trips.**

- BC3.2: window at `t=0.3` + door at `t=0.7` + a story paint, through
  `ExteriorAssembly.authoring_from_snapshot` → `JSON.stringify` → `JSON.parse_string` →
  `snapshot_from_authoring`: `facade_cents` **345 232** before and after; 2 rows before and after;
  `blocking=false` both; no malformed anchor/witness after the trip.
- A **detached** opening (`no_fit`, 1.2 m window on a 1 m wall) survives the same path: 1 row
  before/after, `blocking=true` both, `opening_oversized`, `state=detached`, `outcome=no_fit`.
- BC3.4: a mixed plan (garage, driveway, three parking angles, accessibility marking, bollard,
  light) through `SitePlan.to_dict` → JSON → `from_dict`: total **13 005 460** both,
  `footprint_area_m2` **943.039608283597** both, the same 8 item ids, the same `fingerprint()`.
  Rotation 90° and translation keep the total **9 843 856** and the item-local pad area
  **633.569482966216**; the world footprint area is unchanged (**624.442074678431**).
- A `propose()` then `cancel()` leaves the base fingerprint unchanged and returns the 1-item base;
  the proposal still shows its 2-item preview.

**Finish scopes.** Story < perimeter < face precedence leaves exactly the requested slots (32 face
records, 0 mismatches on a 6 × 4 shell with a window); an `inward` face paint changes only the
inward face. A ring of four blocks compiles 12 runs, 4 of them courtyard, and a `perimeter` paint
produces 8 exterior `wall_field` faces and **0** courtyard faces (the courtyard branch is exercised
and correct). A curve supplied through `extra_runs` is painted on its outward face only
(`siding_lap`/perimeter, 13.242 m²) while the inward face stays `base`. A face paint with an empty
anchor is refused `paint_face_missing`; a buried anchor becomes blocking `paint_face_missing` and the
row is kept.

**Splines (BC3.4).**

```
two points            ok=true   len=10.0
duplicate knot        ok=false  path_folded
single point          ok=false  path_invalid
180 reversal          ok=false  path_folded + turn_too_tight
self crossing         ok=false  path_self_intersects + path_folded + 2x turn_too_tight
20 degree bend        ok=true
90 degree 6 m legs    ok=true
30 cm zigzag          ok=false  2x turn_too_tight
```

**Accessible aisle geometry.** Perpendicular width 1.5 m, area 8.1 m² at 45/60/90; no overlap with
the stall or the drive aisle. A parking stamp on a garage turning apron is correctly blocking
`site_overlap` (the true-overlap path works); the false positive in D3 is specific to the angled
row's bbox. Two 90° rows that do not touch are not flagged.

## 7. Why the suites miss these

- `test_bc32_facade.gd` uses one block per story (the split cases give each run a single source),
  so no reversed wall and no multi-block seam exists. Every anchor it builds is well-formed (`t` a
  float, `side` an int, `witness` a Dictionary). `test_openings_carry...` covers a resize, not a
  direction reversal.
- `test_bc34_site.gd` puts parking on a garage apron with real pavement overlap and tests the
  accessibility marking with no fixture inside the aisle. No test compares a parking `footprint`
  (bbox) with its `pads` (true polygons), so D3 cannot fail it.
- No test asserts that `details.turning_radius_m` equals the drawn template radius, and none passes
  an invalid item to `SitePlan.propose`.

## 8. The supplied windowed captures

- `BC3.2.preview.png` (1600 × 900): five openings on one wall — a curved storefront with mullions,
  two windows, a wide band and a door, each with a trim ring and a glass plane. It confirms
  trim/glass depth and arc faceting. It does **not** show a reversed or split wall, a seam, a
  detached row, or any finish colour (the wall is one grey), so it cannot verify D1/D2/G3 or the
  finish scope. It is an isolated probe scene, not the Studio.
- `BC3.4.preview.png` (1280 × 720): a side-load garage body with its side apron, an L-shaped
  driveway, a parking pad and scattered signs/lights on grass. It confirms the compound layout
  renders. It does **not** show a shell, lot boundary or curb, stall divisions or the validation
  state, so it cannot verify D3/G1/G2.
- `BC3.4.parking.png` (1280 × 720): 45°, 60° and 90° rows side by side, each with a grey aisle and
  one dark access-aisle stripe. It confirms the three angles and the aisle. It does **not** show
  stall division lines, wheel stops, a fixture in the aisle, or an issue overlay.

Coverage gap for the wave gate: no capture shows the Studio UI, a hover preview, an issue badge, a
detached row, or an undo. Every finding above is headless and value-level; none is contradicted by
a capture, and none can be confirmed from the three images.

## 9. Rerun

The probes were temporary and have been deleted. To reproduce, write the snippet in the finding to
a file outside the repo and run from the repo root:

```bash
"$(bash scripts/godot.sh)" --headless --path . -s "C:/Users/<you>/AppData/Local/Temp/probe.gd"
```

The probes are `extends SceneTree`, call `quit(0)` in `_initialize()`, create no nodes, and print
the quoted lines. `FacadeOpenings.add`, `FacadeRuns.collect`, `FacadeFinishes.resolve`,
`FacadeModule.evaluate`, `SitePlan.preview`, `SitePlan.propose` and `SiteCatalog.make_item` are the
only entry points used. A run with no `SCRIPT ERROR` lines and the numbers above is a pass for that
snippet.

## 10. Result

**FAIL.** D1, D2 and D3 are blocking defects: a silent mirrored relocation on wall reversal, two
malformed-anchor error paths (one returns `{}` from the module), and a false `site_overlap` on a
1.5 m gap. D4 is a minor silent misplacement. G1/G2 are clearances the preview claims but does not
enforce or draw; G3/G5 are limitations; N1/N2 are notes. Cent stability, finish scope (including
courtyard and curve), spline corner cases and row/plan persistence are clean and verified.
