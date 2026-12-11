# CP3.2 — Drag, draw and reshape streets: report

- **Outcome:** PASS on the headless gates. Implementation complete inside the grant; the targeted
  suite, the whole-project parse gate, the architecture gate and every planner suite are green.
- **Checkout:** `D:/projects/Blockscape`, branch `main`, shared with the four other Wave 3 tasks.
  No branch, worktree, commit, tag, stash or any other git mutation. Files outside the grant
  (`ui/community/**`, `systems/community/generation/{AlleyCarver,LotTiler,LotReflow}.gd`, CP3.3 /
  CP3.4 / CP3.5 files) were left exactly as found.
- **Model routing:** Tier 1 local throughout; no escalation.

## Files

| File | Change |
|---|---|
| `systems/community/editing/AngleGuard.gd` (+`.uid`) | New. `project()` ring search + bisect, `project_direction()`, every-pair check, class-radius/bulge maths |
| `systems/community/editing/StreetEditModule.gd` (+`.uid`) | New. Pick/drag/draw pointer module for the Streets step, curve handles, context actions, hover/amber |
| `systems/community/pipeline/StreetOverrides.gd` | Edited, additive only (+316 / −20). `reset: true`, node creation (`a_pos`/`b_pos`/`via_pos`), `split_edges`, `via` crossings, `bulb`, `move_node.pinned`; orphan/connectivity behaviour unchanged |
| `tests/test_cp32_street_edit.gd` (+`.uid`) | New, 13 tests / 149 assertions |

Nothing else was written, including UID/import sidecars other than those four files'.

## Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 444 scripts, 0 parse failures` |
| `bash scripts/test.sh cp32_street_edit` | 0 | `test_cp32_street_edit.gd 149 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd 777 assertions, 0 failures` |
| `bash scripts/test.sh cp` (all planner suites) | 1 | `5308 assertions, 1 failures` — **not a CP3.2 file**: `test_cp01_baseline.gd :: test_p_is_not_bound_to_anything_else :: only the road tool and CommunityRoot read KEY_P: res://ui/community/dev/cp35_probe_body.gd` (CP3.5, in flight). Every `test_cp2*`/`test_cp3*` suite, including `test_cp22_preview.gd` (the consumer of the edited `StreetOverrides`), is 0 failures. |
| `bash scripts/test.sh community` | 1 | `no test files matched filter 'community'` — the repository has no file of that name (`skills/12 §6`'s command is stale); `test.sh cp` is the planner-wide filter. |
| `bash scripts/test.sh` (full) | NOT RUN | Left to the integrator's wave gate, per the brief. |

## What was built

- **Pick priority** nodes → edge mid handles → edges (`pick_at`), with node 3 m, handle 4 m,
  edge 2 m in plan space. A click selects; a drag on a node moves it; a drag on a mid handle
  curves; a drag on the edge body (or on ground within the 12 m anchor radius) draws.
- **Node drag:** `AngleGuard.project()` every frame through `ctx.preview_edit(move_node)`; the
  release calls `ctx.apply_edit(...)` once, so the session's `_gesture_before` snapshot yields
  exactly one history entry. Amber is `get_hover()["amber"]` with an `angle_warning` guide while
  any incident pair is under 45°.
- **Angle guard:** rings at 0.5/1/2/4/8/16/32/64/128 m × 24 samples, then 12-step bisect; falls
  back to the drag origin when no ring is valid. `project_direction()` scans 5° steps alternating
  sides for drawn headings.
- **Curve drag:** sagitta → `RoadDraftMath.bulge_for_sagitta`, clamped by
  `min(0.6 × chord, class-radius sagitta)`; measured with `radius_for_bulge` (circle through the
  chord with the cubic's 0.75 × bulge sagitta).
- **Drawing:** one `add_edge` record with a manual key (`m:edge:N`) per gesture. Start/end on an
  edge split it (`<parent>` keeps its key, `<parent>:b` is the sibling, exactly like
  `StreetGraph.split_edge`); a crossing puts a `via` node on the crossed street, giving a 4-way
  junction; open ground creates an `end` node, or a real 8-segment `bulb` ring past 60 m.
- **Context actions:** `apply_profile`, `apply_delete` (dry-runs `StreetOverrides.apply` first and
  refuses with the blocking `streets_disconnected` reason), `apply_reset`, `apply_pin`.
- **Options:** `street_class` and `street_profile` selects; with an edge selected they emit
  `set_edge_profile` immediately.

## Interface handoffs (exact)

```gdscript
# systems/community/editing/AngleGuard.gd
static func project(node_pos: Vector2, neighbours: Array, proposed: Vector2,
        limit_deg: float = 45.0) -> Dictionary              # {pos: Vector2, clamped: bool}
static func project_direction(incident_dirs: Array, proposed_dir: Vector2,
        limit_deg: float = 45.0) -> Dictionary              # {dir: Vector2, clamped: bool}
static func incident_angle(pos: Vector2, neighbours: Array) -> float
static func departures(pos: Vector2, neighbours: Array) -> Array[Vector2]
static func is_valid(pos: Vector2, neighbours: Array, limit_deg: float = 45.0) -> bool
static func direction_ok(incident_dirs: Array, direction: Vector2, limit_deg: float = 45.0) -> bool
static func radius_for_bulge(chord: float, bulge: float) -> float
static func max_bulge_for_radius(chord: float, radius: float) -> float
static func meets_class_radius(chord: float, bulge: float, radius: float) -> bool

# systems/community/editing/StreetEditModule.gd   (PlanEditModule subclass)
const MODULE_ID := &"street_edit"
const STEP := &"streets"
func press_at(point: Vector2) -> bool
func move_to(point: Vector2) -> bool
func release_at(point: Vector2) -> bool
func build_draw(from_point: Vector2, to_point: Vector2) -> Dictionary   # record, not applied
func pick_at(point: Vector2) -> Dictionary        # {kind, key, handle, distance[, point]}
func apply_profile(key: StringName, edge_class: StringName, profile_id: StringName) -> bool
func apply_delete(key: StringName) -> bool
func apply_reset(key: StringName) -> bool
func apply_pin(key: StringName, pinned: bool = true) -> bool
func request_context_action(action: StringName, key: StringName) -> bool
func get_context_actions(key: StringName) -> Array[Dictionary]
func get_selection() -> Dictionary
func get_last_refusal() -> String
static func plan_point(ground_hit: Dictionary) -> Vector2
# get_hover() adds "angle_deg", "amber" and "selection" to the frozen {key, kind, handle,
# cursor_hint, guides} shape.

# systems/community/pipeline/StreetOverrides.gd — additive record extras (all optional)
#   any handled kind: reset: bool          -> restore the generated baseline for that key
#   move_node:        pinned: bool         -> mark the node pinned
#   add_edge:         a_pos/b_pos/via_pos: Vector2, a_kind/b_kind/via_kind: StringName,
#                     via: StringName, split_edges: [{key, point, node}],
#                     bulb: bool, bulb_radius: float
```

## Contract requests

**None blocking, and no frozen name/signature changed.** The extras ride on existing record
shapes; `PlanRecords.validate()` checks required fields and ignores extras, so `data/community`
needs no edit. Two documentation/intent gaps for the integrator:

1. **DESIGN.md §6.6** should list the optional `add_edge` fields (`a_pos`, `b_pos`, `via_pos`,
   `via`, `split_edges`, `bulb`, `bulb_radius`), `move_node.pinned` and the `reset: true` flag.
   Fallback today: `StreetOverrides` documents them in its header. Blocks: nothing.
2. **No `remove_override` intent.** `CommunityPlannerSession.apply_edit()` is append-only, so
   "Reset to automatic" is recorded as a cancelling record (`reset: true`) instead of deleting the
   original. The *applied graph* is automatic again (proved in
   `test_reset_restores_the_automatic_geometry`), but `plan.overrides` keeps both rows. Proposed
   for a later session prompt: `request_planner_action(&"context_action", {action: &"reset",
   key: ...})` routed to the active module, or an explicit `remove_override(key)` intent that
   drops the records and pushes one history entry. Fallback: the cancelling record. Blocks:
   nothing functional.

## Gaps and limits (honest)

1. **Live re-slice does not happen yet, and it is not a CP3.2 file.** `ctx.preview_edit()` puts the
   pending record in `snapshot["preview_edit"]`, but CP2.2's `PlanEvaluator.evaluate()` never reads
   that key (grep: no `preview_edit` reference in `PlanEvaluator.gd`), so a drag currently changes
   nothing on screen until the release. Exact fix (one edit, outside this grant):
   in `PlanEvaluator.evaluate()`, build the effective override list as
   `_rows(snapshot.get("overrides", []))` plus `snapshot["preview_edit"]` when it is a non-empty
   Dictionary, before `StreetOverrides.apply(...)` (and use the same list for the lot pass).
   `test_node_drag_through_the_session_...` asserts the snapshot carries the record; it cannot
   assert the evaluator applies it while that file is another lane's.
2. **Interactive rate is unproven.** With `preview_edit` wired, the cost is a full
   `PlanEvaluator` pass. Measured on the CP2.2 150 m fixture in this run:
   `PERF cp22_150_plan: 146.73 ms` (`lots` 99.9 ms, `blocks` 38.2 ms) ≈ 7 Hz — not interactive.
   The block cache helps only unchanged blocks; a node move invalidates the blocks it touches.
3. **Context actions are not HUD-reachable.** The session's `context_action` intent still returns
   "Context actions arrive with the editing modules"; the module exposes
   `request_context_action()`/`get_context_actions()` for that wiring (CP3.5 / a session prompt).
   No `selection` writer exists on `ctx` either, so the module keeps its own `_selection`.
4. A node press *moves* the node; drawing from a node starts from ground within 12 m of it (or
   from the edge body). That follows the prompt's pick priority, but it is a deliberate UX choice
   worth confirming with the HUD task.
5. A split inside a *bulged* edge keeps the parent bulge on both halves (mirrors
   `StreetGraph.split_edge`), so splitting a curved street re-shapes it slightly.
6. Deleting a manual street removes the edge but leaves the nodes its record created (they are
   harmless zero-degree nodes until CP1.3's cleanup runs at commit).
7. `apply_reset` restores geometry from the *generated* baseline, which is correct for generated
   keys; a manual key is deleted, matching "reset removes the override" for drawn streets.

## Windowed check — NOT RUN

Reason: the visual path needs a probe script, and the grant covers only the four files above (the
existing `cp35_probe` belongs to CP3.5 and is still being written). Nothing was observed visually.

Exact check for the integrator, once `PlanEvaluator` reads `preview_edit` and CP3.5 binds the HUD:

1. Community mode → `P` → draw/close a ~150 × 150 m area → two road entries → Streets step.
2. Drag a junction: the lot polygons must re-slice while the pointer moves (not only on release),
   and the frame rate must stay interactive (target ≤ 33 ms per preview pass; today ≈ 147 ms).
3. Drag that junction close to a neighbour so a junction falls under 45°: the node/guides turn
   amber, and on release the node snaps to the nearest ≥ 45° position (compare with
   `AngleGuard.project()`).
4. Drag an edge mid handle: the street bulges and stops at the class radius.
5. Drag from an edge body into the plan: a T appears and the parent street keeps its id.
6. Right-click / context action on a street: delete a spur (allowed, lots re-front), then try to
   delete a street that bridges the network (refused with the `streets_disconnected` reason).

## Prioritised follow-ups

1. **CP2.2 owner / integrator (P0):** fold `snapshot["preview_edit"]` into the override list in
   `PlanEvaluator.evaluate()`. Without it the headline promise — "the lots follow it live" — is
   only true after release.
2. **Session (P1):** route `context_action` (`delete`, `reset`, `pin`, `change_profile`) to the
   active `PlanEditModule`, and let a module set the session selection, so the HUD's context menu
   and the selection card work without touching `ui/community/**`.
3. **Performance (P1):** make a one-node edit reuse the untouched blocks (`PlanEvaluator` already
   hashes blocks; a node move currently invalidates all incident blocks) or evaluate only the
   dirty block pair so a drag can run at interactive rate.
4. **Commit (P2):** have Gate 3 verify `StreetGraph.min_junction_angle()` on the committed graph
   and Gate 4 run `LotTiler.check_coverage`; the editor's guard is a construction rule, not the
   final check.
5. **Cleanup (P2):** drop zero-degree manual nodes after a manual edge deletion, and document the
   optional record fields in DESIGN.md §6.6.
6. **Integrator:** re-run `scripts/check.sh`, `scripts/test.sh cp32_street_edit`,
   `scripts/test.sh architecture`, then the full `scripts/test.sh`. The only red in this run was
   `test_cp01_baseline` naming CP3.5's `ui/community/dev/cp35_probe_body.gd`.
