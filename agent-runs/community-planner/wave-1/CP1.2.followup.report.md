# CP1.2 follow-up — exact bi-arc splits: report

- **Outcome:** PASS. The reported 0.48 m sharp bi-arc drift is gone: measured ≤ 0.0006 m.
- **Tree:** `main`, shared checkout, no branch/worktree/commit/tag/stash. Edits stayed in the CP1.2 grant
  (`systems/community/geometry/ArcEdgeMath.gd`, `tests/test_cp12_arc_edges.gd`).

## The fix

`ArcEdgeMath.insert_vertex()` no longer refits a whole half of a bi-arc as one symmetric arc. A bi-arc is two
circles meeting at its apex, so the split now also lands on the apex and the edge becomes three:

| Edge | Returns | Circles |
|---|---|---|
| straight, or `curve_t == 0.5` | 2 edges, 1 new vertex | the single source circle, exactly |
| bi-arc, split off the apex | 3 edges: `[start→apex]`, `[apex→picked]`, `[picked→end]` (or apex/picked swapped) | both source circles, exactly |
| bi-arc, split on the apex | 2 edges | both source circles, exactly |

Every piece is a sub-arc of exactly one circle, and `_sub_edge()` fits it through the sub-arc's midpoint, which for
a circular sub-arc is the same circle (DESIGN §5.1). The picked point is always a vertex, at
`param_to_point(edges, index, t)` exactly. New helper `_stops_within()` drops a stop that would leave an edge
shorter than `SPLIT_MIN_LENGTH = 0.05 m`, so a split next to the apex merges to the 2-edge form instead of
leaving a sliver.

One second defect surfaced while verifying: the 0.25 m "straight" snap was applied inside `sample_edge()`, `apex()`,
`departure_angles()` and `_symmetric_edge()`, so a derived sub-arc gentler than 0.25 m (the long tail of a sharp
bi-arc's second circle) was silently flattened back into a chord — that alone accounted for the residual
0.13–0.23 m. `snap_bulge()` is now the **handle** rule only (called by `clamp_bulge()` and by the interaction
layer), and the samplers honour any non-zero stored value. Player-visible behaviour is unchanged: a 0.2 m handle
request still stores 0 (`clamp_bulge(…, 0.2)` → `h: 0`, `limited: false`), which the test asserts.

## Measured drift, before → after (worst point-to-curve distance, 0.1 m outlines, L = 20 m)

| Case | Before | After |
|---|---|---|
| `t=0.15, h=1.5`, split 0.5 (the reported case) | 0.4762 m | **0.0006 m** |
| `t=0.25, h=2.0`, split 0.5 | 0.2325 m | **0.0000 m** |
| `t=0.35, h=3.0`, split 0.6 | 0.2113 m | **0.0003 m** |
| `t=0.40, h=2.0`, split 0.7 | 0.1297 m | **0.0001 m** |
| `t=0.50, h=4.0`, split 0.37 (symmetric) | 0.0001 m | **0.0001 m**, one vertex only |
| split exactly on the apex (`t=0.30, h=2`) | — | **< 0.001 m**, two edges |

The test asserts < 0.005 m for the bi-arc shapes (bar in the prompt: 0.05 m) and < 0.001 m for symmetric and
apex splits, plus: 2 edges for straight/symmetric, 3 edges for a bi-arc, the picked vertex present exactly, the
source apex still present as a vertex, and the resulting outline simple.

## Commands run (real output)

| Command | Result |
|---|---|
| `bash scripts/test.sh cp12_arc_edges` | `test_cp12_arc_edges.gd 530 assertions, 0 failures` — **exit 0** |
| `bash scripts/check.sh res://systems/community/geometry/ArcEdgeMath.gd` | **exit 0** |
| `bash scripts/check.sh res://systems/community/geometry/BoundarySnap.gd` | **exit 0** |
| `bash scripts/check.sh res://tests/test_cp12_arc_edges.gd` | **exit 0** |
| `bash scripts/test.sh architecture` | `714 assertions, 0 failures` — **exit 0** |
| `bash scripts/check.sh` (whole project, twice) | **exit 1** — `check: 404 scripts, 1 parse failure` in `res://ui/community/dev/planner_hud_probe_body.gd`, which is CP1.5 (HUD lane) still being written in this checkout. Retried once, same file. No CP1.2 file fails. |

Visual check: NOT APPLICABLE (headless maths; no scene).

## Handoff to CP3.1 (new, required)

`insert_vertex()` returns **two or three** edges. Two only for a straight edge or a symmetric arc; three for a
bi-arc, because the original apex comes back as an extra vertex. CP3.1 must:

- treat the picked point as `ArcEdgeMath.param_to_point(edges, index, t)`, which is exactly a vertex in the result;
- remap entries, zone anchors and selection by **world position**, not by edge index, after any insert (an extra
  apex vertex shifts every later index);
- tolerate a returned edge whose `bulge_h` is below 0.25 m (a derived sub-arc keeps its true sagitta) — do not feed
  it back through `snap_bulge()`, or the split will be flattened again.

## Recorded only — not implemented in this follow-up

- **Handoff #2 (CP2.1, session):** `point_to_param()` samples each edge's polyline at 0.1 m for accuracy; fine for
  hover, cache it per drag if a profile shows cost. `insert_vertex()` calls it ~9 times per split.
- **Handoff #3 (CP4.1, validation gates):** map `validate_boundary()`'s codes (`not_simple`, `area_too_small`,
  `out_of_bounds`, `overlap`) onto Gate 1 and add DESIGN §9's thin-area advisory there; read `MIN_AREA` /
  `SHARED_TOLERANCE` rather than copying them. Both remain open and unchanged.

## Remaining gaps

1. The 0.25 m snap now lives at the handle, not in sampling. This is a deliberate reading of DESIGN §5.1, required
   to hit the ≤ 0.05 m split bar; `test_straight_below_threshold` asserts both halves of the behaviour. If the
   integrator wants the literal "sampling flattens anything under 0.25 m", the cost is the old 0.13–0.48 m drift.
   Flag it for a one-line DESIGN §5.1 clarification in the wave commit.
2. `validate_boundary()` still has no thin-area advisory (handoff #3 above).
3. Whole-project `check.sh` and `test.sh` stay red on other lanes' in-flight files (CP1.5 now; CP1.3/CP1.4
   earlier); the integrator's post-wave run is the authority.
