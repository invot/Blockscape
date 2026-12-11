# CP1.2 review-fix — concave overlap detection and the snapping key doc: report

- **Outcome:** PASS. Both review findings fixed inside the CP1.2 grant; split behaviour untouched.
- **Tree:** `main`, shared checkout, no branch/worktree/commit/tag/stash. No edits outside the grant.

## Files edited (all in grant)

| File | Change |
|---|---|
| `systems/community/geometry/ArcEdgeMath.gd` | `_polygons_overlap` now probes *interiors*, not just outlines (`_interior_probes`, `OVERLAP_PROBE_DEPTH = 0.1`, `OVERLAP_PROBE_STEP = 2.0`) |
| `systems/community/geometry/BoundarySnap.gd` | doc only: `disabled` is **Shift**; **Ctrl** calls `constrain_angle()` |
| `tests/test_cp12_arc_edges.gd` | new `test_identical_concave_plans_overlap` (+ `_u_shape`, `_sample_mean` helpers) |

## Finding 1 — identical concave plans were not an overlap

Root cause: every check in `_polygons_overlap` was outline-based. With two identical U-shaped plans no
vertex is *strictly* inside (every vertex is shared, distance 0), coincident edges give no proper crossing,
and the arithmetic centroid of the boundary samples falls **in the notch**, i.e. outside the polygon — so all
four checks miss and Gate 1's blocking `overlap` issue never fires.

Fix: probe the interior itself. `_interior_probes()` walks each edge of the outline, and at 2 m spacing places a
point `OVERLAP_PROBE_DEPTH = 0.1 m` (= 2 × `SHARED_TOLERANCE`) inside, using the CCW interior normal (left of
travel). A probe counts only when it is inside the other plan *and* more than `SHARED_TOLERANCE` from that plan's
boundary, which is exactly the rule the vertex and centroid checks already use. Legal geometry is unaffected:

| Case | Result |
|---|---|
| identical U-shaped plans (centroid in the notch) | **overlap** (was: none) |
| U shifted 30 m onto its twin | overlap |
| U with a 5 m gap | no overlap |
| square pair sharing an edge exactly | no overlap |
| square pair sharing one corner only | no overlap |
| 60 m square vs 20 m square in the same place | overlap (unchanged) |

The regression was proved to catch the old behaviour: with `OVERLAP_PROBE_DEPTH` temporarily set to −9000 (probes
neutralised) the targeted run reported `536 assertions, 1 failures`, and the single failure was
`test_identical_concave_plans_overlap :: an identical U-shaped plan overlaps itself`. Every other assertion in the
test still passed, so the new test isolates the finding rather than re-testing the old paths. Restored to 0.1 m,
the run is green.

Cost: probes are O(perimeter / 2 m) points per plan, each an O(boundary points) inside + distance test, so a
pair costs roughly n² like the existing vertex checks. It runs only from `validate_boundary()` and
`clamp_bulge()`'s simplicity/overlap gate, never per frame.

## Finding 2 — snapping key documentation

`BoundarySnap`'s context key said `disabled: bool (Ctrl; every snap off)`, which is wrong: **Shift** suspends
snapping, **Ctrl** constrains the angle through `constrain_angle()`. Doc now reads:

```
##   disabled:   bool (Shift; every snap off. Ctrl constrains the angle instead, via
##               constrain_angle() — the two are different keys)
```

Documentation only, no behaviour change; it was the only Ctrl/Shift mix-up in the geometry folder, and
`constrain_angle()`'s own comment already said Ctrl. (CONTROLS.md is outside this grant — the integrator may want
the same wording there when the HUD binds the keys.)

## Deliberately unchanged

- The exact split (`insert_vertex`, `_sub_edge`, `_stops_within`, the apex vertex for bi-arcs) is untouched.
- `snap_bulge()` stays a handle-only rule, samplers keep honouring every stored value.
- Saved derived bulges (sub-0.25 m sagittas written by a split) belong to CP1.1's grant, as agreed; nothing here
  changes what it will read. `data/community/CommunityEdge.gd` only mentions this kernel in a doc comment, so no
  call site changes.

## Commands run (real output)

| Command | Result |
|---|---|
| `bash scripts/test.sh cp12_arc_edges` (probes neutralised, evidence run) | `536 assertions, 1 failures` — **exit 1**, the identical-U overlap assertion only |
| `bash scripts/test.sh cp12_arc_edges` | `536 assertions, 0 failures` — **exit 0** |
| `bash scripts/check.sh res://systems/community/geometry/ArcEdgeMath.gd` | **exit 0** |
| `bash scripts/check.sh res://systems/community/geometry/BoundarySnap.gd` | **exit 0** |
| `bash scripts/check.sh res://tests/test_cp12_arc_edges.gd` | **exit 0** |
| `bash scripts/test.sh architecture` | `714 assertions, 0 failures` — **exit 0** |
| `bash scripts/check.sh` | `check: 404 scripts, 0 parse failures` — **exit 0** (CP1.5's file now parses) |
| `bash scripts/test.sh` | `tests: 41802 assertions, 0 failures` — **exit 0**; CP1.1 383/0, CP1.2 536/0, CP1.3 1716/0, CP1.4 106/0, CP1.5 255/0 |

The wave's shared gates are green as of this run, so the integrator has a clean baseline to commit against.

Visual check: NOT APPLICABLE (headless maths; no scene).

## Contract requests

None. No frozen signature changed; `OVERLAP_PROBE_DEPTH` / `OVERLAP_PROBE_STEP` are new constants in a file this
lane owns.

## Remaining gaps

1. Probes are a sampling test: an overlap thinner than `OVERLAP_PROBE_DEPTH` (0.1 m) and narrower than the 2 m
   probe spacing could still slip through, though the vertex, centroid and proper-crossing checks cover the
   usual cases. A Clipper-based exact intersection would close it if Gate 1 ever needs to be exhaustive.
2. The probe depth is `2 * SHARED_TOLERANCE` by construction; changing the tolerance without changing the depth
   would either false-positive (depth too small) or blind the check (depth too large).
3. `CONTROLS.md` may still describe Shift/Ctrl loosely; outside this grant, integrator's call.
