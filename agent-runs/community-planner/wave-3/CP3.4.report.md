# CP3.4 — Gaps, walk-throughs, rear alleys and garages: report

Lane P (Planner), Wave 3. Working directory `D:\projects\Blockscape`, branch `main`.
No git mutation (no commit, tag, stash, checkout, reset). Only this prompt's grant was written;
`LotTiler.gd`, `LotReflow.gd`, `StreetOverrides.gd` and every `ui/` file belong to CP3.2 / CP3.3 /
CP3.5 and were read, never edited.

## Result

- **Files created**
  - `systems/community/editing/GapAlleyModule.gd` (+ `.uid`) — the `gaps_alleys` step module:
    gap hover/click/drag-span/select/delete, the walk-through guide, the per-block alley
    toggle, the "All blocks" toggle and the drawn-alley validation. Records only through
    `ctx.apply_edit()`; geometry through the CP1.4/CP3.3 kernel.
  - `tests/test_cp34_gaps_alleys.gd` (+ `.uid`) — 9 methods, 111 assertions.
- **Files edited** (in the grant)
  - `systems/community/generation/AlleyCarver.gd` — `carve()` untouched; appended
    `alley_enabled`, `alley_lots`, `validate_alley_line`, `nearest_s`, the garage re-key
    helpers (+293 lines, CP3.4 only).
- **Not touched:** `project.godot`, `core/`, `data/`, `docs/`, `PlanRecords`, `LotTiler`,
  `LotReflow`, `StreetOverrides`, `PlanEvaluator`, the session, `docs/CONTRACT-REQUESTS.md`.

## Commands run (real output, no pipes hiding the status)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 447 scripts, 0 parse failures` → `check.sh: OK (project parse)` |
| `bash scripts/test.sh cp34_gaps_alleys` | 0 | `test_cp34_gaps_alleys.gd 111 assertions, 0 failures` |
| `bash scripts/test.sh cp14` | 0 | `test_cp14_lot_tiling.gd 130 assertions, 0 failures` (kernel regression: `AlleyCarver.carve` still green) |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd 781 assertions, 0 failures` |
| `bash scripts/test.sh` (full) | **1** | `tests: 44248 assertions, 3 failures` — none in CP3.4, see "Shared gate" |
| `bash scripts/test.sh cp21_session` | 1 | 2 failures, reproduced in isolation: CP3.1's `AreaEditModule.gd`, not CP3.4 |

### Shared gate (five tasks in one checkout)

Run 1 of the full suite: 7 failures — 6 in `test_cp32_street_edit.gd` (CP3.2, in flight) and
1 in `test_cp01_baseline.gd` from `ui/community/dev/cp35_probe_body.gd` (CP3.5).
Run 2 (retry, after CP3.2 landed): 3 failures —

- `test_cp01_baseline :: test_p_is_not_bound_to_anything_else` — `ui/community/dev/cp35_probe_body.gd`
  (CP3.5) reads `KEY_P`; CP3.5's file.
- `test_cp21_session :: test_inactive_session_consumes_no_pointer_events` (2 assertions) — CP3.1's
  new `systems/community/editing/AreaEditModule.gd` serves `&"area"`, so
  `_activate_module_for()` now picks it before the test's `FakeModule` (`step_id = &"area"`).
  CP3.1's file plus CP2.1's test assumption; **not** CP3.4 (`GapAlleyModule.get_step()` is
  `&"gaps_alleys"` and cannot shadow `area`/`access`).

## Tests added

| Test | What it proves |
|---|---|
| `test_green_gap_is_six_metres_and_reflows_neighbours` | lot line → 6 m `gap` item (±0.01), one item, coverage `ok`, no lot below 9.1 m, neighbour widths changed |
| `test_walk_gap_joins_the_street_to_the_opposite_street` | walk gap is a `path` item; the guide runs street → opposite street (70 m, `through = true`, both ends within 0.5 m of the ring) |
| `test_removing_a_gap_restores_the_lot_count` | `close_gap()` restores the exact lot count, leaves no gap item, emits a valid `remove_gap` |
| `test_gap_records_pass_the_plan_record_table` | `add_gap` for green/walk/easement passes `PlanRecords.validate()` and carries `gap_kind` + `s0`/`s1` |
| `test_click_at_a_lot_line_opens_one_gap_through_the_session` | pointer press/release through a session double → one `add_gap` of 6 m, gap selected, width option clamps 3–30 |
| `test_the_gap_record_replays_through_the_lot_tiler` | the record replays through `LotTiler.tile()` and coverage holds (the width divergence is the kernel item below) |
| `test_alley_toggle_gives_backing_lots_alley_access_and_rear_garage` | per-block on → class `alley` / profile `alley` edge, ≥ 6 street-frontage lots with `access_edge == alley key` and `garage == rear_alley`; off → every lot back to `front` |
| `test_a_pinned_front_garage_stays_front_when_the_alley_appears` | a `set_lot_garage(front)` pin keyed on the pre-carve lot is re-keyed into the correct half and stays `front`, `pinned = true` |
| `test_drawn_alley_refuses_sharp_joins_and_slivers` / `test_alley_tool_click_toggles_the_block_override` / `test_drawn_alley_is_validated_and_refuses_a_missing_record_kind` | 90° street→street accepted; 30° refused (`alley_join_too_sharp`, measured angle reported); 10 m sliver refused (`alley_sliver`, names 15.2 m); a legal draw emits one `add_edge` (class/profile `alley`, `a_pos`/`b_pos`); an alley click toggles `set_block_alley` on then off |
| `test_all_blocks_toggle_preserves_a_per_block_off_override` | `params.rear_alleys = true` + `set_block_alley(block, false)` → that block stays off, another block follows params; the module's All-blocks toggle writes `set_param rear_alleys` and the override still wins |

## Interface handoffs (names and signatures this prompt creates)

`GapAlleyModule` (`extends PlanEditModule`, so the session loads it from
`EDIT_MODULE_PATHS` with zero session edit — verified: the session already lists the path):

```gdscript
func get_module_id() -> StringName                  # &"gap_alley"
func get_step() -> StringName                       # &"gaps_alleys"
func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool
func get_hover() -> Dictionary                      # {key, kind, handle, cursor_hint, guides, ok, code, reason}
func get_option_specs() -> Array[ToolOption]        # ids: tool, gap_width, gap_kind, all_blocks
func set_option(id: StringName, value: Variant) -> void
func cancel() -> void
func get_selected_gap() -> StringName
func get_last_refusal() -> Dictionary               # {code, reason}
func get_gap_width() -> float / get_gap_kind() -> StringName / get_tool_mode() -> StringName
func delete_selected() -> bool                      # Del
func toggle_block_alley(block_key: StringName) -> bool
func set_all_blocks(on: bool) -> bool
func draw_alley(points: PackedVector2Array) -> Dictionary
func preview_gap_at(point: Vector2) -> Dictionary
func select_gap(gap_key: StringName) -> bool
func gap_rows(gap_key: StringName) -> Array[Dictionary]

static func gap_target(block, lots: Array, point: Vector2, width: float, params := {}) -> Dictionary
static func open_gap(block, params, s0: float, s1: float, gap_kind: StringName) -> Dictionary
static func close_gap(block, params, gap_key: StringName) -> Dictionary
static func gap_item_kind(gap_kind: StringName) -> StringName     # green/easement -> gap, walk -> path
static func walk_path(block, params, s_center: float) -> Dictionary
static func alley_edge_record(block_key: StringName, a: Vector2, b: Vector2) -> Dictionary
static func nearest_s(loop: Dictionary, point: Vector2) -> float
static func empty_hover() -> Dictionary
```

`AlleyCarver` (additive; `carve()` unchanged):

```gdscript
static func alley_enabled(block_key: StringName, params: Dictionary, overrides: Array = []) -> bool
static func alley_lots(block: Dictionary, params: Dictionary, overrides: Array = []) -> Dictionary
    # {ok, reason, enabled, lots, alley, halves, coverage, issues}
static func validate_alley_line(block, points: PackedVector2Array, params := {}) -> Dictionary
    # {ok, code, reason, points, length_m, join_deg_a, join_deg_b, depth_a, depth_b}
static func nearest_s(loop: Dictionary, point: Vector2) -> float
```

Option ids for CP3.5: `tool` (`gap`|`alley`), `gap_width` (slider 3–30, step 0.5, m, default 6),
`gap_kind` (`green`|`walk`|`easement`), `all_blocks` (toggle). Hover `guides` kinds:
`gap_preview` (polygon, width_m, gap_kind), `walk_path` (points, through, target_kind),
`alley_preview` (block_key, enabled, points, reason), `gap` (selected polygon).

Records emitted (all validated by `PlanRecords.validate()` in the tests): `add_gap`
(`gap_kind`, `edge_key`, `t0 < t1`, plus the kernel's `s0`/`s1`/`kind_after`), `remove_gap`,
`set_block_alley`, `set_param rear_alleys`, `add_edge` (class/profile `alley`, `a_pos`/`b_pos`,
`a_kind`/`b_kind` = `junction` — the node-creation fields CP3.2 added to `StreetOverrides`).
No new record kind is needed; `PlanRecords` was not edited.

## Kernel coordination with CP3.3 (read-only) — shared changes needed

Read CP3.3's tree at the time of writing: `LotTiler.tile()` now goes through
`applied_stations()` (overrides + `reflow_stations()`), `LotReflow.add_gap` normalises
`add_gap.gap_kind`, and `StreetOverrides._add_edge` creates nodes from `a_pos`/`b_pos`. My
tests run against that tree (all green), so the alley seam and the gap record spelling are
compatible. Two changes are still needed **in files I may not write**:

1. **`LotTiler._apply_overrides`, `add_gap` branch** (CP3.3 / integrator).
   It inserts the gap pair but leaves the stations inside the span, so the replay disagrees
   with `LotReflow.add_gap`. Observed: the module's `open_gap()` gives one 6.00 m gap item,
   `LotTiler.tile(block, params, [record])` gives 23.00 m of gap items on the same fixture
   (`test_the_gap_record_replays_through_the_lot_tiler`). Proposed: before `_insert_pair()`,
   drop the stations whose offset from `gap_start` is in `(0.1, span - 0.1)` — exactly what
   `LotReflow._drop_inside()` does — then let `reflow_stations()` place the rest.
   Callers: `PlanEvaluator.evaluate` → `LotTiler.tile` for every gap in the preview.
   Fallback used meanwhile: the module computes gap geometry with `LotReflow.add_gap()` and
   the overlay guide shows that polygon; the preview still widens gaps.
   Blocks: the wave's windowed acceptance "hatched gap with re-flowed neighbours".
2. **`PlanEvaluator._build_blocks` / `_carve_alleys`** (CP2.2 owner).
   `block["alley"]` is only ever set from `params.rear_alleys` by `BlockExtractor`, so
   `set_block_alley(block_key, on)` never reaches the preview. Proposed: in `_carve_alleys`
   resolve `AlleyCarver.alley_enabled(block_key, params, overrides)` per block (and add the
   `set_block_alley` records to `_blocks_hash` so the block-stage cache invalidates).
   Callers: my `toggle_block_alley()` and CP3.5's panel. Fallback: "All blocks" works
   end-to-end today through `params.rear_alleys`; the module's own `alley_lots()` proves the
   per-block result headlessly. Blocks: windowed per-block alley toggles.
3. **Del / `context_action` routing** (CP2.1 session + CP3.3's precedent).
   `request_planner_action(&"context_action")` still refuses ("Context actions arrive with the
   editing modules") and `CommunityRoot` forwards only mouse events, so `KEY_DELETE` cannot
   reach a module in a windowed build. Proposed: add
   `func handle_context_action(action: StringName, key: StringName) -> bool` to
   `PlanEditModule` (additive default `false`) and forward the ids from DESIGN §11
   (`make_gap`, `remove_gap`, `toggle_alley`, `set_garage`, `delete`), plus key events to
   `handle_pointer`. Callers: the HUD's selection card and the root. Fallback: `delete_selected()`
   is public and unit-tested; CP3.5 can call it once a channel exists.
   My module already answers `make_gap`/`remove_gap`/`toggle_alley` semantics through
   `preview_gap_at`/`delete_selected`/`toggle_block_alley`; only the routing is missing.

Contract-request text for the integrator (`docs/CONTRACT-REQUESTS.md` is theirs to write):

```markdown
### CR-0xx — LotTiler should drop the stations inside an add_gap span
- Requested by: lane P (CP3.4)  - Why: a 6 m gap replays as 23 m of gap items, so the preview
  disagrees with LotReflow.add_gap and the windowed gap check cannot pass
- Proposed: in `LotTiler._apply_overrides` (`add_gap`), drop stations whose offset from
  `gap_start` is in (0.1, span - 0.1) before `_insert_pair()`; `reflow_stations()` already runs
- Fallback used meanwhile: `GapAlleyModule.open_gap()` returns LotReflow's lots; report only
- Blocks: the wave windowed gap acceptance

### CR-0xx — PlanEvaluator should honour `set_block_alley`
- Requested by: lane P (CP3.4)  - Why: per-block alley toggles never reach the preview; only
  `params.rear_alleys` does. Proposed: `AlleyCarver.alley_enabled(key, params, overrides)` in
  `_carve_alleys`, and the records in `_blocks_hash`. Fallback: All-blocks only. Blocks: windowed
  per-block alley check.

### CR-0xx — `PlanEditModule.handle_context_action(action, key)` + key routing
- Requested by: lane P (CP3.4)  - Why: Del / make_gap / remove_gap / toggle_alley have no channel;
  `context_action` refuses and `CommunityRoot` forwards only mouse events. Proposed: the additive
  method above plus forwarding the DESIGN §11 ids. Fallback: `delete_selected()`. Blocks: Del in
  the windowed shell.
```

## Visual check

**NOT RUN — no windowed run by this agent.** Reasons: (a) the shared checkout is mid-wave, so the
windowed build is one of five agents' partial trees; (b) the preview gap width is wrong until
kernel item 1 lands, so a screenshot of a gap would document a defect, not the feature.
Exact check for the integrator, after items 1–3:

1. Community mode → `P` → close an area → step **Gaps & Alleys**.
2. Hover a lot line: a hatched 6 m preview centred on the line. Click: one gap item, the two
   neighbouring lots visibly narrower, no sliver, no un-covered strip.
3. Set kind **walk** and hover: the walk guide runs from the street through the block.
4. Click a gap, press **Del**: the gap disappears and the lot count returns.
5. Switch `tool` to **alley**, hover two blocks and click each: the alley ribbon appears and the
   garage ticks on the backing lots flip to the alley side; turn one block off and confirm only
   that block loses its ribbon.
6. Toggle **All blocks** on, then turn one block off: that block stays without an alley.

## Known gaps / limits

- Preview geometry for gaps is one kernel fix away (item 1); today `open_gap()` is exact and the
  pipeline replay is not.
- `gap_target()` refuses a gap that would straddle the loop seam or a corner (`t1 <= t0`); the
  reason is returned, not silently clamped.
- A walk gap's *item* is a `path` wedge to the block spine/alley; the through-block walk to the
  opposite street is the guide polyline (`walk_path()`), not a persisted `walk` edge. Emitting it
  as a graph edge would need either a node-creation `add_edge` on both frontages (shape exists,
  but the walk edge would carve the block) or a plan-side walk list — left out on purpose.
- A drawn alley is a straight chord (45°+ joins, min lot depth both sides). A multi-segment
  polyline is validated only on its two ends.
- `alley_lots()` tiles both halves on each call (≈2 tilings); fine for the module and tests, not
  for a per-frame hover of many blocks.
- `scripts/test.sh community` matches no file (skills/12 §6 create a stale filter name); planner
  suites are `cp*`.

## Prioritized follow-ups

1. **CR-1 (`LotTiler` add_gap span)** — unblocks the preview and the windowed gap acceptance.
   Highest value: the feature is currently exact only off the pipeline.
2. **CR-2 (`PlanEvaluator` `set_block_alley`)** — without it the per-block alley toggle is
   invisible in the window; All-blocks already works.
3. **CR-3 (`handle_context_action` + key routing)** — Del and the HUD context menu for gaps.
4. **Walk-through as a real `walk` edge** once a node-creation path for walkways that does not
   carve the block exists (or a plan-side `walks` list), so paths survive commit and are counted
   in `counts.path_m`.
5. **Garage pin stability**: the centroid re-key works, but a pin recorded before a *street*
   move shifts with the lot. Store the pin against `(edge_key, t)` like a station.
6. **HUD wiring** (CP3.5): `tool`, `gap_width`, `gap_kind`, `all_blocks` are already
   `ToolOption`s — the panel needs zero domain code, only the four ids.
