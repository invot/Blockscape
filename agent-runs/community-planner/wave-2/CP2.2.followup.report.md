# CP2.2 follow-up — CP2.1 handoff keys and a bounded performance pass

- **Outcome:** PASS. Handoff verified by exact keys (one real mismatch found and fixed), block
  stage reuse added, warm evaluation 4.5× faster and a lot-only edit 1.56× faster, with the
  incremental result byte-identical to a fresh one. Heavier work handed to CP5.3.
- **Checkout:** shared Wave 2 checkout, no git mutation. CP2.1 files untouched.
- **Model routing:** Tier 1 local.

## 1. CP2.1 handoff, verified by exact keys

New test `test_session_snapshot_handoff_keys` drives the real `CommunityPlannerSession` (loaded
by path), not a stub:

| Key | Publisher | Consumer | Result |
|---|---|---|---|
| `edges, entries, params, zones, overrides, revision` | `plan.to_snapshot()` | `PlanEvaluator.evaluate` | present |
| `profile_table` | `_profile_table()` (RoadBatchPlanner or default) | `worker_params` → `profile_half_widths`; `QuoteEstimator` | rows carry `half_width` and `cost_cents_per_100m` |
| `terrain_grid` | `_terrain_grid()` | `QuoteEstimator` grading | `rect`, `step`, `heights` present |
| `world` | `WorldSnapshot.build` | `PlanEvaluator._existing_rows` | `road_edges` present |
| `selection` | `get_planner_snapshot()` (`focus_item` sets `{kind, key, label}`) | `PlanOverlay._highlight_keys` | `selection.key` equals the lot key |
| `quote` | `get_quote()` (copies the pipeline quote) | HUD | equals the pipeline `quote.total_cents` |
| `counts, issues, params, step` | `get_planner_snapshot()` | HUD | present |

**Mismatch found and fixed:** `WorldSnapshot.build` publishes existing roads as
`world.road_edges` (RoadService rows `{segment_id, a, b, half_width, ...}`), but the evaluator
only looked for `existing`, `world.existing_roads` and `world.roads`, so existing streets were
never adopted. `_existing_rows` now also converts `road_edges` to
`{segment_id, points, half_width, profile_id}`; a row with `points` is used as-is, otherwise the
`a`–`b` chord is adopted (RoadService's `a`/`b` are curb endpoints, so the adopted centreline is
off by up to one half-width — documented, and CP2.3 can publish `points` to remove it).
`test_world_road_edges_are_adopted` asserts the adopted edge carries `existing_segment_id`.

The session's `evaluate_preview_now()` works once the session is active: `setup()` does not
create the pipeline, `set_active(true)` does (CP2.1 behaviour, unchanged). The windowed probe
already does this and still reports `lots=81 blocks=4 street_m=250.4 quote_cents=2648112
issues=18`.

## 2. Performance pass

Fixture: 150 × 150 m, `lot_width_m 9.1`, `block_length_m 90`, two road entries (122 lots,
4 blocks, 331.7 m street). Same process, same fixture, before and after the change.

| Scenario | Before total | Before blocks | Before lots | After total | After blocks | After lots |
|---|---|---|---|---|---|---|
| cold (no previous) | 140.9 ms | 40.0 ms | 92.7 ms | 136.3 ms | 39.6 ms | 88.5 ms |
| warm (same snapshot) | 46.9 ms | 38.3 ms | 0.34 ms | **10.3 ms** | **0.04 ms** | 0.61 ms |
| lot-only edit | 134.1 ms | 38.2 ms | 87.6 ms | **86.2 ms** | **0.03 ms** | 78.1 ms |
| fresh (edit, no previous) | 136.2 ms | 38.4 ms | 89.5 ms | 145.2 ms | 42.1 ms | 94.9 ms |

Cold and fresh are unchanged within run-to-run noise (±10%); the wins are on the paths the
planner actually uses while dragging (warm 4.5×, edit 1.56×). Quote total is **3,785,010 c** in
all four scenarios.

### What changed (all in `systems/community/pipeline/PlanEvaluator.gd`)

1. **Block stage reuse.** `_build_blocks` caches `{blocks, alley_edges, zone_lots, paths,
   stage issues, boundary issues}` under a key of boundary + graph nodes/edges + zones + the
   four params `BlockExtractor`/`FrontageLoop` read (`tag_tolerance_m`, `min_block_area_m2`,
   `rear_alleys`, zones). On a hit it re-appends the cached alley edges to the fresh graph, so
   the reused result is complete. `hash()` (recursive, stable within a run) replaces
   `var_to_str` for the key: the string form cost ~14 ms per evaluation.
2. **Boundary validation cached.** `ArcEdgeMath.validate_boundary` (~13 ms) is part of the block
   stage and is now cached under `hash(edges)`; it is recomputed only when the plan's edges
   change.
3. **Per-block lot hash scoped to lot overrides.** Previously every override invalidated every
   block's cached lots. The hash now includes only lot-affecting kinds
   (`pin_station, unpin_station, move_station, place_lot, freeform_lot, merge_lots, split_lot,
   add_gap, remove_gap, set_lot_garage`) that apply to that block, matched by `block_key` or by
   the lot key's `<block_key>/lot_<n>` prefix. A garage edit on one lot now re-tiles one block.
4. **Bug fixed: reuse dropped per-lot issues.** The cached-lot branch `continue`d before the
   issue-collection loop, so a warm result had 7 issues where a cold one had 11. The branch now
   falls through to the shared append, and `test_reuse_unchanged_stages` asserts
   `warm == cold` and `incremental == fresh` (lots, blocks, issues, quote) byte-for-byte.

New additive result keys: `reused_block_stage` (bool) and `_blocks_cache` (internal, like
`_block_cache`). No frozen signature changed; architecture gate green.

## 3. Commands and evidence

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 431 scripts, 0 parse failures` |
| `bash scripts/test.sh cp22_preview` | 0 | `131 assertions, 0 failures` (was 88; +43 for reuse and handoff) |
| `bash scripts/test.sh architecture` | 0 | `759 assertions, 0 failures` |
| `bash scripts/test.sh cp25` | 0 | `265 assertions, 0 failures` |
| windowed probe | 0 | `PROBE OK`, both 1600 × 900 PNGs regenerated, same plan numbers as before |

`bash scripts/test.sh cp21` is **red in the shared checkout**: 6 failures, all in
`test_escape_runs_the_cascade_through_real_scene_tree_events` (Escape does not step back). That
file runs with `FakePipeline` and never calls `PlanEvaluator`, and the checkout has other lanes'
in-flight edits to `ui/HUDRoot.gd` and untracked `CommunityPlannerTool.gd`; the same suite was
green in the CP2.2 run earlier today. Not caused by this change, but the integrator should
re-run it once the wave settles.

## 4. Handoff to CP5.3 (heavier work, not attempted here)

The cold path is still 127–145 ms against the 33 ms advisory:

- `lots` 84–95 ms — `LotTiler` per-lot strip building and clipping on 122 lots. Needs a real
  profile (strip reuse per frontage, cheaper clipping), not a cache.
- `blocks` 35–42 ms — `BlockExtractor` loop extraction. Could be cached across param-only edits
  (lot width, setbacks) if the loop build is separated from the tiling params.
- `generate` 7.4 ms — `StreetSynth`, already small.
- `validate_boundary` 13 ms is now cached, but any edge edit pays it once; incremental
  validation is CP5.3's call.
- A two-phase preview (boundary + streets first, lots one frame later) would make the first
  paint ~8 ms; it needs an additive `snapshot["lots"] = false` flag and is a design decision,
  so it is left to CP5.3/CP2.1 rather than smuggled in here.

## 5. Files touched

- `systems/community/pipeline/PlanEvaluator.gd` — block-stage cache, boundary-issue cache,
  scoped lot-override hash, per-lot issue fix, `world.road_edges` adoption.
- `tests/test_cp22_preview.gd` — `test_reuse_unchanged_stages`,
  `test_world_road_edges_are_adopted`, `test_session_snapshot_handoff_keys`; `_comparable`
  ignores the new cache/reuse keys.
- `agent-runs/community-planner/wave-2/evidence/*.png` — regenerated by the probe.
- No CP2.1 file, no `docs/CONTRACT-REQUESTS.md`, no git mutation.
