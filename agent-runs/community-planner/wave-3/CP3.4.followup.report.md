# CP3.4 follow-up — per-block `set_block_alley` in the real evaluator: report

- **Outcome:** PASS on the targeted gates. `PlanEvaluator` now honours per-block alleys, its
  cache invalidates, and garage pins (front and side-turn) replay onto the carved halves.
- **Checkout:** `D:/projects/Blockscape`, branch `main`, shared with four other Wave 3 tasks.
  No git operation of any kind.
- **Grant:** `systems/community/pipeline/PlanEvaluator.gd` (this follow-up), plus my own
  `tests/test_cp34_gaps_alleys.gd` (same prompt's test file; no other lane's file was written).
  Report paths `agent-runs/community-planner/wave-3/CP3.4.followup.{report.md,done}`.
- **Not written:** `LotTiler.gd`, `LotReflow.gd`, `AlleyCarver.gd`, `PlanRecords`, the session,
  `docs/CONTRACT-REQUESTS.md`, `AlleyCarver` (unchanged since CP3.4), every `ui/` file.

## 1. Per-block rear alley (CR-2 of `CP3.4.report.md`)

`_build_blocks()` now takes the plan's override list (new **trailing** parameter with a default,
so every existing caller and the frozen `evaluate(snapshot, previous)` seam are untouched) and
`_carve_alleys()` resolves the decision per block:

```gdscript
var wanted := AlleyCarver.alley_enabled(block_key, params, overrides)
if wanted != bool(block.get("alley", false)):
    block["alley"] = wanted
```

- `AlleyCarver.alley_enabled()` is `params.rear_alleys` with the block's own last
  `set_block_alley` record applied on top, so the "All blocks" toggle (`set_param rear_alleys`)
  never erases a per-block override — on or off.
- `block["alley"]` is stamped before the carve so `result["blocks"][i]["alley"]` (the overlay's
  alley ribbon input) reports the *effective* state, not the raw `BlockExtractor` default.
- A refused carve still appends the same `alley_refused` advisory with the block's key.

## 2. Cache invalidation

Two levels had to move, because an alley changes blocks **and** lots while the plan's boundary,
graph and params stay identical:

| Cache | Key | Change |
|---|---|---|
| block stage (`_blocks_cache`) | `_blocks_hash(boundary, graph, zones, params, overrides)` | new `_alley_override_rows(overrides)` term: only `set_block_alley` records, so a street or lot edit still does not throw the stage away |
| per-block lots (`_block_cache`) | `_lot_overrides(block_overrides, block_key)` | keyed on the block's own override list, which for a carved half includes its re-keyed garage pins |

`reused_block_stage` is `false` on the pass that adds the record and `true` on an identical
re-evaluation — proven in the tests below, both directions.

## 3. Garage pin replay onto carved halves

`set_lot_garage` is written against the lot the player clicked, i.e. a **parent-block** lot key
(`block_x/lot_3`). A carve renumbers lots into `block_x/alley_a/lot_2`, so before this change
every pinned garage (front or side-turn) silently reverted. The evaluator now carries them over
positionally, in `_rekey_garage_records()`:

1. collect `set_lot_garage` records whose `block_key` is the parent key (or empty);
2. tile the **parent** block once and find each record's lot;
3. take an *aim* point 1.5 m inside that lot from the middle of its frontage
   (`_lot_aim()` — a whole-polygon centroid is the wrong probe: a corner lot's centre can fall
   inside the alley band or the other half, which is what the first attempt did);
4. find the half lot containing the aim point and re-emit the record with the half's
   `block_key`/`lot_key` and the original garage value;
5. attach the list as `half["garage_records"]`, which the lot stage merges with
   `_block_override_rows()` before `LotTiler.tile()` and before hashing the lot cache.

Cost: one parent tiling plus one tiling per half, and only when the plan actually has garage pins.

## 4. Tests added (all through the real `PlanEvaluator.evaluate`)

The snapshot is the shape `CommunityPlannerSession.build_preview_snapshot()` publishes: a closed
120 x 70 m plan, four `add_edge` records with explicit `a_pos`/`b_pos` (CP3.2's node creation) so
the area is one block fronting a street on every side, and the records under test.

| Test | What it proves |
|---|---|
| `test_the_evaluator_carves_only_the_toggled_block` | off before; `set_block_alley(on)` → `reused_block_stage == false`, one class-`alley` edge in `street_graph`, ≥ 4 street-frontage lots with `access_edge == alley key` and `garage == rear_alley`, `counts.alley_m > 0`; lots that front the alley itself keep a front garage |
| `test_a_per_block_off_beats_the_all_blocks_flag_in_the_evaluator` | `params.rear_alleys = true` carves and charges alley length; adding `set_block_alley(block, false)` leaves the parameter untouched, removes the alley edge and the length, the block still tiles under its own key, and `blocks[0].alley == false` |
| `test_undoing_the_alley_toggle_returns_the_previous_plan` | re-evaluating without the record drops the alley edge, `alley_m == 0` and restores the lot count; a further pass reuses the block stage (`reused_block_stage == true`) and gives the same lots and zero alley — undo is exact through the cache |
| `test_a_pinned_garage_survives_the_alley_toggle_in_the_evaluator` | a `front` pin on a pre-carve lot keeps `front` and `pinned == true` on the half lot at the same position; without the pin the same position flips to `rear_alley`; a `side_turn` pin on a corner lot replays as `side_turn` |

## 5. Commands run (real exits)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 450 scripts, 0 parse failures` |
| `bash scripts/test.sh cp34_gaps_alleys` | 0 | `143 assertions, 0 failures` (111 before this follow-up) |
| `bash scripts/test.sh cp14` | 0 | `130 assertions, 0 failures` |
| `bash scripts/test.sh cp22_preview` | 0 | `151 assertions, 0 failures` (preview pipeline, the closest consumer) |
| `bash scripts/test.sh cp25_zones` | 0 | `265 assertions, 0 failures` |
| `bash scripts/test.sh cp33_lot_edit` | 0 | `133 assertions, 0 failures` (the kernel's lot module) |
| `bash scripts/test.sh architecture` | 0 | `787 assertions, 0 failures` |
| `bash scripts/test.sh` (full) | **1** | `44471 assertions, 13 failures` — all in other lanes, see below |

Shared gate, attributed: 8 in `test_bc43_templates.gd`, 2 in `test_bc61_workflows.gd`
(Building Creator lanes) and 3 in `test_cp31_area_edit.gd` (CP3.1, zone drag). None in
`cp34`, `cp22`, `cp14`, `cp33` or `architecture`. One earlier isolated run of
`test_cp21_session.gd` failed 2 assertions because CP3.1's `AreaEditModule` serves `&"area"`
and is picked before that test's `FakeModule`; the last full run shows it green, so it is
ordering-sensitive in CP2.1's test, not a CP3.4 regression.

## 6. `add_gap` span — coordination with CP3.3 (never written)

Re-checked `systems/community/generation/LotTiler.gd` at this checkout:
`_apply_overrides()` still does

```gdscript
elif kind == &"add_gap":
    working = _insert_pair(loop, working, gap_start, gap_end, kind_after, p)
```

with no drop of the stations inside the span, so a 6 m `add_gap` record replays as **23.00 m** of
gap items (measured in `test_the_gap_record_replays_through_the_lot_tiler`, which therefore
asserts the item count and coverage, not the width). `LotReflow.add_gap()` — the module's path —
drops them and is exact. This is CP3.3's file; the CR text is unchanged from `CP3.4.report.md`
(kernel item 1) and is carried here so the integrator resolves it in one place. Nothing in this
follow-up touches it.

## 7. Behaviour now visible in the preview

- Step **Gaps & Alleys** → `tool = alley`, hover a block: the alley ribbon preview (`carve()`).
- Click: `set_block_alley(on)` → the evaluator carves that block only, adds the class-`alley`
  edge, `counts.alley_m` follows, and every backing lot reports `access_edge = alley key` with
  `garage = rear_alley`; a pinned front/side garage survives.
- **All blocks** on/off writes `set_param rear_alleys`; a block's own record still wins.
- Undo: the planner history restores the previous snapshot and the evaluator returns the exact
  prior lots, edges and counts (no stale cache).
- Gaps still diverge from `open_gap()` until the `LotTiler` span fix lands (section 6).

## 8. Follow-ups, prioritized

1. **`LotTiler` `add_gap` span** (CP3.3 / integrator) — the last kernel item for CP3.4's windowed
   gap acceptance; mirror `LotReflow._drop_inside()` before `_insert_pair()`.
2. **Promote one garage re-key helper.** `_rekey_garage_records()` in the evaluator and
   `AlleyCarver._half_garage_records()` in CP3.4 are the same algorithm (the evaluator one now
   aims at the frontage, which is the more robust probe). One public
   `AlleyCarver.garage_pins_for_halves(parent, halves, params, overrides) -> Dictionary` would
   retire the second copy — a CP3.4-grant edit when it is next open.
3. **Hover cost.** A per-block alley hover calls `AlleyCarver.carve()` (~1 ms) and the evaluator
   calls `_rekey_garage_records()` only when pins exist; if a large plan ever shows a spike,
   cache the re-key on the block hash.
4. **Windowed check** (integrator): two blocks toggled on, one off with All blocks on, a pinned
   front garage, then Del on a gap once `handle_context_action` routing lands (CR-3).
