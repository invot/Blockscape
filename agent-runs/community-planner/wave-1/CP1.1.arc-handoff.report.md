# CP1.1 — Arc handoff: stored bulges must survive a reload

- **Outcome:** PASS. Targeted suite green (383 assertions, 0 failures); four touched scripts
  parse clean. No git mutation; no file outside the CP1.1 grant touched.

## Regression (confirmed)

CP1.2's exact split (`ArcEdgeMath.insert_vertex` → `_symmetric_edge`) deliberately does **not**
call `snap_bulge()`: each sub-arc stores its true sagitta, and a sub-arc of a bi-arc can be
shallower than the 0.25 m straight threshold. That is correct — the snap belongs to a newly
authored handle, not to derived geometry.

CP1.1 put the snap in two places that also run on *stored* data:

- `CommunityEdge.from_dict()` ended with `out.sanitise()`;
- `CommunityPlan.sanitise()` and `CustomZonePlan.sanitise()` called `edge.sanitise()` on every
  edge they held, and both `from_snapshot()` and `from_save_dict()` end with `plan.sanitise()`.

So a plan saved after a split reloaded with every sub-arc below 0.25 m flattened to `0.0`: the
shape the split preserved was lost on the first save/load, silently undoing CP1.2's fix.

## Fix (additive, no schema or signature change)

| File | Change |
|---|---|
| `data/community/CommunityEdge.gd` | `sanitise()` is unchanged — clamp `curve_t`, snap `|bulge_h| < 0.25` to `0.0` — and its doc now states it is the **handle/authoring** path. New `sanitise_stored()` clamps `curve_t` and resets only a non-finite bulge; every finite bulge is kept, however shallow. `from_dict()` calls `sanitise_stored()`. |
| `data/community/CommunityPlan.gd` | `sanitise()` normalises stored edges through `sanitise_stored()`; counters, params, entries and zones are unchanged. |
| `data/community/CustomZonePlan.gd` | `sanitise()` uses `sanitise_stored()` for zone boundary edges; `from_dict()` keeps going through `CommunityEdge.from_dict()`. |

Stored data still cannot carry an illegal value: `curve_t` clamps to `[0.15, 0.85]` and a
non-finite (`NAN`/`INF`) bulge resets to straight on both paths. Nothing was removed from the
public API and no snapshot/save key, field or record shape changed.

## Tests (`tests/test_cp11_plan_data.gd`, +19 assertions)

- `test_handle_sanitise_snaps_while_stored_edges_keep_shallow_bulges` — `sanitise()` still snaps
  0.2 m and 0.2499 m to `0.0` and keeps 0.25 m; `sanitise_stored()` keeps +0.2 m and −0.05 m,
  still resets `NAN` and still clamps `curve_t = 9.0` to 0.85; `CommunityPlan.sanitise()` and
  zone sanitisation keep a stored 0.1 m / −0.07 m bulge.
- `test_small_derived_bulge_survives_snapshot_save_and_load` — a plan edge at 0.08 m and a zone
  edge at −0.12 m reach `to_snapshot()` intact, survive `from_snapshot()` (round-trip still
  identity), survive `to_save_dict()` → `from_save_dict()` both as floats and byte-stable, and
  `CommunityEdge.from_dict()` keeps a 0.05 m bulge while still resetting a `NAN` bulge and
  clamping a stored `curve_t = 0.02`.

## Evidence

| Command | Result |
|---|---|
| `bash scripts/test.sh cp11_plan_data` | `383 assertions, 0 failures`, exit 0 (364 before this round) |
| `bash scripts/check.sh res://data/community/CommunityEdge.gd` | exit 0, 0 parse failures |
| `bash scripts/check.sh res://data/community/CommunityPlan.gd` | exit 0, 0 parse failures |
| `bash scripts/check.sh res://data/community/CustomZonePlan.gd` | exit 0, 0 parse failures |
| `bash scripts/check.sh res://tests/test_cp11_plan_data.gd` | exit 0, 0 parse failures |
| Whole-project `check.sh` / `test.sh` | NOT RUN — targeted round by instruction; sibling lanes still in flight |
| Windowed | NOT APPLICABLE (headless data task) |

## Handoff notes

1. **CP2.1 (`ctx.apply_edit`, session):** apply a record's authored bulge through
   `CommunityEdge.sanitise()` (snap applies). Never call `sanitise()` on an edge that came back
   from `ArcEdgeMath.insert_vertex()`; route reloads and copies through `sanitise_stored()`
   (already the default for `from_dict()` / plan and zone `sanitise()`).
2. **CP3.1 (vertex insert):** the CP1.2 handoff stands — two or three edges back, remap by world
   position, and do not feed a returned sub-arc through `snap_bulge()`.
3. **CP4.x validation:** a stored bulge may now legitimately be as small as the split produces;
   area/simplicity checks should not assume stored bulges are either `0.0` or `>= 0.25`.
4. **DESIGN §5.1 wording:** still worth one clarifying line that the 0.25 m snap applies to the
   authored handle, not to derived sub-arcs — this report and CP1.2's follow-up both record it.

## Sibling failures (unchanged, not touched)

CP1.4 `LotTiler.gd`, CP1.2 `test_cp12_arc_edges.gd` and CP1.5 `community_planner_hud.gd` all test
green on their own targeted suites as of their follow-ups; whole-project gates remain the
integrator's post-wave run.
