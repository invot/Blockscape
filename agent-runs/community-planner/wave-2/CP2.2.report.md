# CP2.2 — Preview pipeline, blueprint overlay and live quote: report

- **Outcome:** PASS. Implementation complete; targeted suite, architecture gate, whole-project
  parse gate and the full suite are green. Windowed evidence captured through CP2.1's session.
- **Checkout:** `D:/projects/Blockscape`, branch `main`, shared with the other Wave 2 agents.
  No branch, worktree, commit, tag, stash or other git mutation. Uncommitted edits outside the
  grant (roads, zoning, `ui/HUDRoot.gd`, `data/ZoneParcel.gd`, other tests) were left untouched.
- **Model routing:** Tier 1 local throughout; no escalation.

## Files created (all inside the grant)

| File | Role |
|---|---|
| `systems/community/pipeline/PlanEvaluator.gd` (+`.uid`) | Pure `evaluate(snapshot, previous)`; boundary → entries → `StreetSynth` → `StreetOverrides` → `BlockExtractor` → `AlleyCarver` → `LotTiler`/`LotReflow` → paths → counts → issues → quote; per-block reuse by geometry hash; CP2.5 modules loaded by path |
| `systems/community/pipeline/StreetOverrides.gd` (+`.uid`) | `apply(graph, overrides)`: move_node, delete_edge, add_edge, set_edge_profile, set_edge_curve; orphaned records kept and reported; blocking `streets_disconnected` |
| `systems/community/pipeline/QuoteEstimator.gd` (+`.uid`) | Integer-cent quote: roads, paths, junctions, lot survey, trenching, grading from the snapshot's `terrain_grid`; existing streets cost 0 |
| `systems/community/pipeline/PreviewPipeline.gd` (+`.uid`) | `submit`/`poll`/`evaluate_now`/`get_latest`, revision token, stale discard, one job per frame, `result_ready` via `call_deferred` |
| `systems/community/preview/OverlayLayers.gd` (+`.uid`) | Pure layer geometry: boundary, streets, lots, lines, handles, issues, guides; hatched gaps, alley ribbons, entry markers by mode, pin glyphs, garage ticks, issue rings |
| `systems/community/preview/PlanOverlay.gd` (+`.uid`) | `Node3D`, one `ArrayMesh` per layer (surfaces merged: Godot caps a mesh at 8), terrain + 0.08 m, hover/selection highlight |
| `systems/community/preview/dev/planner_overlay_probe.gd` (+`.uid`) | Windowed evidence probe; loads the overlay and CP2.1's session by path |
| `tests/test_cp22_preview.gd` (+`.uid`) | 15 tests, 88 assertions |
| `agent-runs/community-planner/wave-2/evidence/cp22_overlay_top.png`, `cp22_overlay_30deg.png` | Windowed evidence, 1600 × 900 |

Files edited: **none**. `data/community/CommunityCosts.gd` was already correct from CP1.1 and
needed no change.

## Commands run (real output, real exit codes)

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 431 scripts, 0 parse failures` (re-run after the last probe edit) |
| `bash scripts/test.sh cp22_preview` | 0 | `test_cp22_preview.gd 88 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | 0 | `tests: 759 assertions, 0 failures` |
| `bash scripts/test.sh` (run 1) | 1 | `43,420 assertions, 14 failures`, all in `test_bc43_templates.gd` and `test_bc61_workflows.gd` (Building Creator lane files, in flight) |
| `bash scripts/test.sh` (retry) | 1 | `43,482 assertions, 3 failures`, all in `test_cp25_zones.gd` (CP2.5, the parallel lane-P task) |
| `bash scripts/test.sh` (run 3) | 0 | `43,549 assertions, 0 failures` |
| windowed probe | 0 | `PROBE OK`; two 1600 × 900 PNGs, `err=0` |

The shared gate was red twice on **other tasks'** files and green on the third run once those
tasks settled; no CP2.2 file appears in any failure.

### Budget (advisory, skills/08 §7)

`PERF cp22_150_plan: 133.31 ms, 122 lots, 4 blocks, 331.7 m street`

Stages: `generate 7.68 ms, overrides 0.09 ms, blocks 36.68 ms, lots 88.19 ms, quote 0.25 ms`.
The 33 ms advisory budget is **missed by ~4×**. The cost is in CP1.4's block extraction and
per-lot strip/clip, not in the pipeline wrapper (overrides + quote are 0.34 ms). A second
evaluation of the same snapshot reuses every unchanged block by hash (`reused_blocks > 0`,
asserted), so a lot-only edit pays only the edited block. See follow-up 3.

## Interface handoffs (exact)

```gdscript
# systems/community/pipeline/PlanEvaluator.gd
static func evaluate(snapshot: Dictionary, previous: Dictionary = {}) -> Dictionary
static func worker_params(snapshot: Dictionary) -> Dictionary      # profile_table -> profile_half_widths
static func zone_modules() -> Dictionary                            # {carver, layouts}; null when CP2.5 absent

# systems/community/pipeline/StreetOverrides.gd
static func apply(graph: Dictionary, overrides: Array) -> Dictionary
#   adds graph["orphaned_overrides"]: [{kind, key, record, reason}]

# systems/community/pipeline/QuoteEstimator.gd
static func quote(result: Dictionary, snapshot: Dictionary = {}) -> Dictionary
static func profile_table(snapshot: Dictionary) -> Dictionary

# systems/community/pipeline/PreviewPipeline.gd
signal result_ready(revision: int, result: Dictionary)
func submit(snapshot: Dictionary) -> int
func evaluate_now(snapshot: Dictionary) -> Dictionary
func poll() -> void                       # one frame's work; tests step it directly
func deliver_pending() -> void            # drains the deferred delivery
func get_latest() -> Dictionary
func get_latest_revision() -> int
func has_pending() -> bool
func get_delivery_log() -> Array[int]
func get_stats() -> Dictionary            # jobs_started, stale_discarded, requested/latest revision
func shutdown() -> void

# systems/community/preview/OverlayLayers.gd
static func build(result: Dictionary, highlights: Dictionary, height_at: Callable) -> Dictionary
const LAYER_ORDER: Array[StringName]      # boundary, streets, lots, lines, handles, issues, guides

# systems/community/preview/PlanOverlay.gd
func set_result(result: Dictionary, session_snapshot: Dictionary = {}) -> void
func set_highlights(session_snapshot: Dictionary) -> void
func clear() -> void
func get_layer_names() -> Array[StringName]
func get_layer_mesh(layer_name: StringName) -> ArrayMesh
const LIFT_M := 0.08
```

Result keys (DESIGN §10 plus additive): `ok`, `version`, `revision`, `boundary`, `edge_rows`,
`entries`, `street_graph`, `blocks`, `lots`, `zones`, `paths`, `counts`, `issues`,
`orphaned_overrides`, `reused_blocks`, `quote`, `timings_usec`, `_block_cache`.
`counts`: `lots, homes, gaps, commons, blocks, alley_m, street_m, path_m, area_m2, junctions`.
`quote`: `items [{label, cents}], total_cents, revision, new_street_m, new_path_m, lots, junctions`.
Snapshot context read: `profile_table`, `terrain_grid {rect, step, heights}`, `existing` (or
`world.existing_roads` / `world.roads`), `revision`, `overrides`.

## Windowed evidence (integrated, CP2.1 session)

`"$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/planner_overlay_probe.gd --quit-after 1200`

The probe loads the fixture through `CommunityPlannerSession.load_plan()`, calls
`set_active(true)` (the pipeline is created on activation, not in `setup()`), and evaluates
through `evaluate_preview_now()`. Observed: `revision=2`, `profile_table=true`,
`terrain_grid=true`, `world=true`, **81 lots, 4 blocks, 250.4 m street, 2,648,112 c, 18 issues**.

- `cp22_overlay_top.png` (orthographic, straight down): boundary outline, street ribbons,
  darker alley ribbons, per-lot fills and lot lines, hatched gaps, orange garage ticks, entry
  markers (road triangle, bike diamond), issue rings, guide ticks, selection highlight.
- `cp22_overlay_30deg.png` (perspective, 30°): same plan readable over the ground; the dark
  existing-road strip at y = 0.002 shows **no z-fighting** with the overlay at terrain + 0.08 m;
  the green zone fill reads under the lots.

Not exercised visually: real terrain relief (the probe's terrain is flat), hover picking
(session-owned), and a committed plan (CP4.1).

## Contract requests

**None.** No frozen name, parameter or return type was changed; `docs/CONTRACT-REQUESTS.md` was
not touched. Notes for the integrator, none blocking:

1. **Existing roads.** The evaluator reads `snapshot["existing"]`, falling back to
   `world.existing_roads` / `world.roads`. CP2.1's `WorldSnapshot` does not publish road rows
   yet; the planner therefore adopts no existing streets until it does (they would cost 0).
2. **Engine caveat (measured).** On 4.8-beta3 `WorkerThreadPool.wait_for_task_completion()`
   returns `0`, not the Callable's value. `PreviewPipeline` has the worker write into a
   by-reference dictionary (`_task_output`) instead. Any later worker code must do the same.
3. **`-s` scripts cannot name autoload-dependent classes.** The probe loads `PlanOverlay` and
   `CommunityPlannerSession` by path after the first frame, like CP1.5's probe.
4. **`PlanRecords` ↔ `LotTiler` payload mismatch.** `merge_lots` / `split_lot` are validated
   with `lot_a`/`lot_b` and `parts: Array`, but `LotTiler._apply_overrides` reads
   `station_index` / `lot_index` / `parts: int`. Those two records validate and are then not
   applied. CP1.4/CP3.1 own the fix; the evaluator passes records through unchanged.
5. **`set_block_alley`** is validated but not consulted by the evaluator: it honours
   `params.rear_alleys` and the block's `alley` flag from `BlockExtractor`. Follow-up 2.
6. **Coverage is skipped in the preview.** `LotTiler.check_coverage` is O(lots²) polygon
   intersections; running it per block pushed the 150 m plan past 150 ms. Gate 4 at commit owns
   it (DESIGN §9). The preview still surfaces the tiler's per-lot advisories.

## Known gaps (honest)

1. Budget miss: 133 ms vs the 33 ms advisory, dominated by `BlockExtractor` (36.7 ms) and
   `LotTiler` (88.2 ms) on 122 lots. The pipeline adds 0.34 ms.
2. Issue rings resolve a target key to a node/lot/block position; an issue targeting a boundary
   edge key falls back to the boundary centroid.
3. Zone-layout lots from CP2.5 are appended without a coverage check (Gate 4's job).
4. Overlay hover/selection is a bright outline only; there is no per-item picking (the session
   owns hover) and no dimension labels.
5. `PlanOverlay` sorts translucent layers by material `render_priority`, not by depth.
6. Terrain relief is untested visually: headless and the probe both run on flat ground; the
   0.08 m lift is verified against a road strip, not a slope.

## Prioritised follow-ups

1. **CP2.1 (session):** publish existing road rows (`world.existing_roads`), call
   `set_active(true)` before the first `evaluate_preview_now()` (the pipeline is created on
   activation), and wire `result_ready` → `PlanOverlay.set_result`.
2. **CP1.4 / CP3.1:** align `merge_lots` / `split_lot` payloads with `PlanRecords`, and make
   `set_block_alley` reach the alley carver.
3. **Performance (P1):** bring `BlockExtractor` + `LotTiler` under the 33 ms advisory for 122
   lots; or add an additive `snapshot["lots"] = false` fast path so the overlay can paint
   boundary + streets immediately and lots one frame later.
4. **CP4.1 (commit):** run `LotTiler.check_coverage` and Gate 4 on the evaluated result; the
   preview deliberately skips it.
5. **Overlay polish (P2):** per-item hover picking, dimension labels, and issue-ring shapes that
   stay distinct at 7 px/m.
6. **Integrator:** re-run `scripts/check.sh`, `scripts/test.sh`, `scripts/test.sh architecture`
   once the wave settles; the shared gate was red on other lanes' files twice during this run.
