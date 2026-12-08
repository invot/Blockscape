# 06 — Simulation: Two-Tier Citizens & Sentiment

Owner lane: **S** (Wave 4+). Files: `systems/sim/**`, `data/AgentProfile.gd`, `data/Household.gd`.
Nothing here exists before Wave 4 — but Wave 3's metrics/utility services must expose the sampling
hooks this skill expects (`MetricsService.sample_*`, `UtilityService.is_served`).

## 1. Why two tiers

The design doc asks for 2 000–5 000 concurrent agents without frame drops. One `CharacterBody3D` per
citizen is ~5 000 physics bodies plus 5 000 `_process` calls: not viable, and none of it is visible
at a 350 m camera anyway.

| Tier | Count | Representation | Runs |
|---|---|---|---|
| **A — statistical** | 2 000–6 000 | plain structs in `PackedInt32Array`/`Array[Dictionary]`, no nodes | 2 Hz, on a worker thread |
| **B — visible** | 200–1 200 | `MultiMesh` instances, no nodes | 20 Hz transform update, interpolated |

Tier B agents are *projections* of Tier A agents that happen to be near the camera. When a Tier B
agent leaves the view radius, it is recycled — the Tier A record keeps the truth.

**Density is per scenario, not one global number.** `ScenarioDef.target_agents` sets both tiers'
budgets (see ADR-007): a quiet suburb runs 200 visible / 800 statistical; the high-density core runs
1 200 / 6 000.

## 2. Tier A data layout

Struct-of-arrays, index = `agent_index`. No `class`, no `Node`, no `Dictionary` per agent in the hot
loop (a 6 000-entry `Array[Dictionary]` is fine at 2 Hz; it is not fine at 20 Hz).

```gdscript
class_name AgentTable
extends RefCounted

var count: int = 0
var id: PackedStringArray              # stable, "<kind>_<n>", not per-frame
var household: PackedInt32Array
var home_parcel: PackedInt32Array      # index into ParcelManager's dense array
var work_parcel: PackedInt32Array      # -1 = none
var age_group: PackedByteArray         # 0 child, 1 teen, 2 adult, 3 elder
var income_tier: PackedByteArray       # 0..4
var state: PackedByteArray             # 0 home, 1 commuting, 2 working, 3 errand, 4 leisure
var route_node: PackedInt32Array       # current sidewalk-graph node
var route_progress: PackedFloat32Array # 0..1 along the current edge
var sentiment: PackedByteArray         # 0..100
var rng_state: PackedInt64Array
```

- Index-stable: an agent keeps its index for the life of the save; removal is a tombstone + free
  list, compacted only on load.
- A household is a small record (`home_parcel`, `member_indices`, `monthly_income_cents`,
  `vehicle_count`). Households drive demand; agents drive behaviour.

## 3. Time and schedules

`GameClock` ticks 20 Hz. Tier A updates on a **2 Hz accumulator** (every 10 ticks), Tier B on every
tick with interpolation. Those rates are real-time at every speed: a 2x step advances 2 × 18 game
seconds, so schedules accelerate while the 10-tick cadence stays 2 Hz.

`data/ScheduleTable.gd` (content, not code):

```gdscript
const BLOCKS := [
	{"id": &"sleep",   "start": 22, "end": 6},
	{"id": &"commute", "start": 7,  "end": 9},
	{"id": &"work",    "start": 9,  "end": 17},
	{"id": &"errand",  "start": 17, "end": 19},
	{"id": &"leisure", "start": 19, "end": 22},
]
```

A block resolves to an activity: `child` -> school, `adult` -> work, `elder` -> leisure/errand,
plus a per-agent ±40 min jitter so the whole city does not move on the same tick. Jitter is derived
from the agent's seeded RNG, so it is stable across reloads.

## 4. Routing

- One `AStar3D` over **sidewalk** graph nodes (built by the mobility lane from road cross-sections).
  Vehicles use a second `AStar3D` over lane graph nodes.
- `get_id_path()` is fine for Tier A; cache results in an LRU keyed by
  `(from_node << 32) | to_node` (cap 4 000 entries). A city with 300 nodes has few distinct pairs.
- **No physics.** Agents move along polylines by arc length: `pos = edge_sample(route_progress)`.
- Tier B agents walk at 1.35 m/s (±10 %); a 20 Hz update moves 6.75 cm. Interpolate position in
  `_physics_process` between the last two Tier A samples, do not run a per-agent state machine.

## 5. Sentiment engine

Score 0…100 per agent, recomputed when the agent changes state or its route changes (not per tick).

```
score = 50
      + f(commute_noise_db)        * (1 - noise_tolerance)
      + f(distance_to_grocery_m)   * (1 - errand_patience)
      + f(canopy_pct)              * green_affinity
      + f(commute_delay_min)       * (1 - commute_patience)
      + f(utility_reliability)
      - f(pollution_aqi)
```

- Each `f()` is a clamped, piecewise-linear curve in `data/SentimentCurves.gd` so designers can tune
  without touching the engine and tests can assert exact breakpoints.
- Traits (`noise_tolerance`, `green_affinity`, `errand_patience`, `commute_patience`) are per-agent
  `float` in `[0,1]`, drawn once from the agent's seed on creation.
- **Causes are first-class.** The score ships with the top 2 contributing terms as
  `[{"cause": &"commute_noise", "delta": -9}, …]`. The Citizen Card renders those as speech chips.
  A score with no cause is a bug: an opinion the player cannot act on is noise.
- Aggregation: `ParcelManager` and `VitalsModule` read parcel-level means from a 1 Hz rollup written
  by Tier A (`MetricsService.set_sentiment(parcel_idx, mean, count)`). Do not average 6 000 agents
  in `_draw`.

## 6. Rendering (Tier B)

- One `MultiMeshInstance3D` per (character variant × LOD). 4 variants × 3 LODs = 12 instances of a
  `MultiMesh` with `transform_format = TRANSFORM_3D`, `use_colors = true` (shirt tint).
- `instance_count` is set once per frame from the *active* count; instances beyond it are parked at
  `Vector3(0, -1000, 0)` (a zero-scale transform is degenerate and warns).
- LOD by camera distance: `< 60 m` full body, `60–140 m` low-poly, `140–250 m` billboard quad;
  `> 250 m` not rendered at all.
- Animation: one shared `AnimationPlayer` on a hidden prototype is **not** how a multimesh animates.
  Use either (a) a texture-atlas UV offset per instance driven by `INSTANCE_CUSTOM` in a shader, or
  (b) baked vertex animation. For 0.3, (a) with a 4-frame walk cycle is enough.
- `cast_shadow = SHADOW_CASTING_SETTING_OFF` for LOD1/2 — 1 200 shadow casters is not worth it.

## 7. Performance budget

| Operation | Budget |
|---|---|
| Tier A update, 6 000 agents | < 4 ms on a worker thread, 2 Hz |
| Tier B transform update, 1 200 agents | < 2 ms, 20 Hz |
| Route cache lookup + polyline sample | < 0.5 µs/agent |
| Sentiment recompute, 6 000 agents | < 25 ms when everyone changes state (spread it: 1/10 of agents per tick) |
| Save size, 6 000 agents | < 3 MB in `.res` (structs, not dictionaries) |

## 8. Determinism (needed for tests and replays)

- Per-agent `RandomNumberGenerator` seeded with `hash(agent_id) ^ day_index`; never the global
  `randf()`.
- Tier A runs on a worker thread. Iteration order is the index order, never `Dictionary` order.
- A "replay" test: build a fixed city, run 30 game-minutes twice, assert the sentiment histogram and
  the total distance walked are identical.

## 9. Citizen card

Implements the inspectable contract (contract §7) with `get_inspect_kind() == &"citizen"` and rows:
name, age group, household, home, workplace/school, current activity, and the top-2 opinion chips.
Actions: `follow` (camera lock), `locate_home`, `inspect_workplace`.

## 10. Tests (`tests/test_sim.gd`)

1. AgentTable alloc/free/tombstone keeps indices stable across 1 000 add/remove cycles.
2. Schedule resolution: an adult at 08:00 is commuting; at 12:00 working; at 23:00 home.
3. Jitter is stable across two runs with the same seed.
4. Route cache returns identical paths for identical pairs and never exceeds its cap.
5. Sentiment breakpoints: exact score at the curve breakpoints for a synthetic agent.
6. Top-2 causes match a hand-computed case (noise + delay).
7. Determinism replay as in §8.
8. Tier B parking: with 500 active agents and 1 200 instances, the parked instances are at
   `y = -1000` and `instance_count` equals the active count.

## 11. Verify

```bash
scripts/check.sh res://systems/sim/SimService.gd
scripts/test.sh sim
```

Windowed: run at 3× speed with the camera over the densest parcel — check that crowd motion is
smooth (no popping when agents cross the LOD boundary) and that the frame time does not step at the
2 Hz Tier A boundary.
