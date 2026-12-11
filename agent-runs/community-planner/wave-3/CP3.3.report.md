# CP3.3 — Lot brush, lot lines, merge, split and freeform lots: report

Lane P (Planner), Wave 3. Working directory `D:\projects\Blockscape`, branch `main`.
No git mutation: the integrator commits and tags. Only this prompt's grant was written.

## P3.3 — Result

- **Files created**
  - `systems/community/editing/LotEditModule.gd` (+ `.uid`) — the Lots step module:
    selection (click / Shift-add), lot-line hover with two width labels, divider drag in
    0.5 m steps clamped at `min_width`, brush placement, freeform rectangle lots, and the
    `context_action` surface (merge, split, pin, unpin, reset, reset_all_lots, set_garage,
    set_block_depth).
  - `systems/community/editing/LotBrush.gd` (+ `.uid`) — pure brush geometry: width clamp
    and `[`/`]` stepping, 0.5 m frontage snap, ghost lot, refuse-with-reason, neighbour list.
  - `tests/test_cp33_lot_edit.gd` (+ `.uid`) — 20 methods / 109 assertions.
- **Files edited** (both in the prompt grant, both CP1.4's kernel)
  - `systems/community/generation/LotTiler.gd` — `applied_stations()` (replay-accurate
    station set), `block_params()` (`set_block_depth` support), `reflow_stations()` moved
    into the tiler so `tile()` runs DESIGN §6.4 step 6 after overrides, `_record_s()`
    resolves `s_center`/`t_center` before the bare anchor (a `place_lot` record with
    `edge_key`+`t` used to replay the lot half a width off-centre), `place_lot` now drops
    the stations inside the placed span (a 20 m lot used to be split by an interior
    station), `merge_lots`/`split_lot` accept `station_index` and Array cuts, `move_station`
    freezes the rest of the ring, `_pin_at()` reuses a station within 0.1 m.
  - `systems/community/generation/LotReflow.gd` — added `place_lot_preview`,
    `divider_at`, `move_divider`, `pin_lot`/`unpin_lot`, `garage_allowed`,
    `lot_backs_onto_alley`, `lot_at`, `set_block_depth`, `reset_lots_overrides`,
    `plain_block`, an optional trailing `overrides` on the edit helpers, and the
    `PlanRecords` field spelling the session validates: `place_lot.t_center`,
    `move_station.edge_key`+`t`, `add_gap.gap_kind`, `split_lot.parts` as cuts in (0, 1).
    `set_garage` now refuses `rear_alley` without an alley and `side_turn` off a corner.
- **Unchanged, as required:** `project.godot`, `core/`, `data/` (no new keys, no
  `PlanRecords` edit — every record kind used already existed), `docs/CONTRACT-REQUESTS.md`,
  every `ui/` file, and the other lot files in the grant were left as CP3.4 needs them.

## Tests added (all passing)

| Test | What it proves |
|---|---|
| `test_placing_a_20m_lot_between_two_automatic_lots` | exactly 20.00 m, pinned, one more lot, neighbours re-flowed, coverage `ok` |
| `test_brush_preview_equals_the_committed_result` | `LotBrush.ghost().lots` is byte-equal to `LotTiler.tile(block, params, [record])` |
| `test_brush_width_is_clamped_to_the_frontage` | clamp to `min_width`/`2 × lot_width`, `[` never under `min_width`, `too_narrow` refusal |
| `test_a_lot_line_drag_changes_only_its_two_lots` | at most the two neighbouring lots change, pair keeps its total width |
| `test_the_divider_stops_at_min_width` | a +1000 m drag clamps to ≥ `min_width`, reports `clamped`, coverage holds |
| `test_merge_then_split_restores_the_count` | committed `merge_lots` −1, then `split_lot` restores the count, coverage holds |
| `test_merge_refuses_non_adjacent_lots` | `not_adjacent` refusal |
| `test_a_freeform_rectangle_snaps_to_stations` | CCW record, 0.5 m station bounds, stable `/freeform_` key, coverage |
| `test_freeform_identity_survives_a_moved_station` | same ring → same identity via `freeform_identity` |
| `test_set_garage_rear_alley_is_refused_without_an_alley` | `garage_not_allowed`; `front` accepted and stored |
| `test_set_garage_side_turn_needs_a_corner` | `side_turn` refused on a plain lot, allowed on a corner lot |
| `test_set_block_depth_reaches_the_tiler` | `set_block_depth` → no lot deeper than the request, coverage |
| `test_reset_all_of_lots_removes_only_lot_records` | street/depth records survive reset_all of lots; per-lot reset keeps others |
| `test_every_record_the_module_emits_validates` | `PlanRecords.validate()` returns `""` for all eight kinds |
| `test_fifty_seeded_random_edits_keep_coverage` | 50 seeds × 6 mixed edits, coverage `ok` every time |
| `test_module_hover_carries_both_width_labels` | hover `kind = lot_line`, `handle = divider`, two `width_label` guides with position + `"nn.n m"` |
| `test_module_divider_drag_is_one_history_entry` | press→drag→release = exactly one `move_station` entry, previews are history-free |
| `test_module_click_selects_and_shift_adds` | click selects, Shift appends |
| `test_module_brush_click_commits_one_record` | one `place_lot` entry, preview == commit at module level |
| `test_module_width_steps_and_context_actions` | `[`/`]` step 0.5 m; pin and `set_garage` go through `apply_edit`; `rear_alley` refusal reason |

## Commands run (real output, real exit codes)

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 439 scripts, 0 parse failures` |
| `bash scripts/test.sh cp33_lot_edit` | 0 | `109 assertions, 0 failures` |
| `bash scripts/test.sh cp14_lot_tiling` | 0 | `130 assertions, 0 failures` (kernel regression) |
| `bash scripts/test.sh architecture` | 0 | `787 assertions, 0 failures` |
| `bash scripts/test.sh community` | 1 | `no test files matched filter 'community'` (skills/12 suggests a filter no file carries; not a code failure) |
| `bash scripts/test.sh` (run 1) | 1 | 2 failures, both another lane's in-flight files: `test_cp01_baseline.gd :: only the road tool and CommunityRoot read KEY_P: res://ui/community/dev/cp35_probe_body.gd` (CP3.5) and `test_cp32_street_edit.gd :: the node moved exactly 10 m: got , want n4` (CP3.2) |
| `bash scripts/test.sh` (retry) | 1 | 1 failure: `test_cp01_baseline.gd` again, same CP3.5 probe file; CP3.2 cleared. `44,211 assertions, 1 failure`. No CP3.3 file appears in any failure. |

## Interface handoffs (names/signatures created)

```gdscript
# systems/community/editing/LotEditModule.gd  (PlanEditModule, get_step() == &"lots")
func get_module_id() -> StringName                                  # &"lot_edit"
func get_hover() -> Dictionary        # {key, kind, handle, cursor_hint, guides, ...}
func request_context_action(action: StringName, payload: Dictionary = {}) -> bool
func get_selection() -> Array[StringName]
func get_ghost() -> Dictionary
func get_last_refusal() -> String
func reset_all_lots_overrides() -> Array
static func rect_polygon(a: Vector2, b: Vector2) -> PackedVector2Array
# options: &"mode" (select|brush|freeform), &"brush_width" (9.1..2x lot_width, step 0.5),
#          &"split_parts" (2..6)
# context_action ids: merge, split, pin, unpin, reset, reset_all_lots, set_garage,
#          set_block_depth. Refusal strings: garage_needs_alley, garage_needs_corner,
#          select_two_lots, no_selection, unknown_lot, not_adjacent, no_room,
#          reset_needs_set_overrides, unknown_action.

# systems/community/editing/LotBrush.gd
static func clamp_width(width: float, min_width: float, max_width: float) -> float
static func step_width(width: float, direction: int, min_width: float, max_width: float) -> float
static func max_width_for(block: Dictionary, params: Dictionary) -> float
static func nearest_s(block: Dictionary, point: Vector2) -> float
static func frontage_kind(block: Dictionary, s: float) -> StringName
static func ghost(block, overrides: Array, cursor_xz: Vector2, width: float) -> Dictionary
    # {ok, reason, s_center, width, record, lots, placed, polygon, neighbours, coverage}
static func neighbours(block: Dictionary, lots: Array, placed: Dictionary) -> Array[Dictionary]

# systems/community/generation/LotReflow.gd (additions; CP1.4 signatures kept)
static func place_lot_preview(block, overrides: Array, s_center: float, width: float) -> Dictionary
static func divider_at(block, lots: Array, point: Vector2, tolerance_m := 1.5) -> Dictionary
    # {ok, block_key, lot_key, s, position, distance, station_index,
    #  width_a, width_b, lot_a, lot_b}
static func move_divider(block, station_s: float, new_s: float, overrides: Array = []) -> Dictionary
    # + {width_a, width_b, clamped, min_s, max_s}
static func pin_lot(block, lot_key: StringName) / unpin_lot(...) -> Dictionary
static func garage_allowed(lot: Dictionary, block: Dictionary, garage: StringName) -> bool
static func lot_backs_onto_alley(block: Dictionary, lot: Dictionary) -> bool
static func lot_at(block: Dictionary, lots: Array, point: Vector2) -> Dictionary
static func set_block_depth(block, depth_m: float, overrides: Array = []) -> Dictionary
static func reset_lots_overrides(overrides: Array, lot_key: StringName = &"") -> Array
static func plain_block(block: Dictionary) -> Dictionary
const LOT_OVERRIDE_KINDS: Array[StringName]

# systems/community/generation/LotTiler.gd (additions)
static func applied_stations(block, params, overrides = []) -> Array[Dictionary]
static func block_params(block: Dictionary, params: Dictionary, overrides = []) -> Dictionary
static func reflow_stations(stations, loop, params) -> Array[Dictionary]
```

**Hover overlay contract (additive):** `get_hover()["guides"]` entries are
`{kind: &"width_label", position: Vector2, text: "12.5 m", width_m: float, target: StringName}`.
`hover["handle"] == &"divider"`, `hover["kind"]` is `&"lot"`, `&"lot_line"`, `&"brush"` or
`&"freeform"`, and `hover["ghost"]` / `hover["divider"]` carry the plain-data preview.

## Proposed contract requests (not written to `docs/CONTRACT-REQUESTS.md`)

1. **CR — session intent `replace_overrides(overrides: Array, label: String) -> bool`.**
   - Requested by lane P (CP3.3). Callers: `LotEditModule.request_context_action(&"reset")`
     and `&"reset_all_lots"`; `reset_all_lots_overrides()` already computes the exact array.
   - Why: "reset to automatic" and "reset_all of lots removes every lot override and
     nothing else" are removals, and `apply_edit(record, label)` can only append. The
     current session `reset_all` clears overrides **and** zones **and** resets params, which
     is too broad for a lots-only reset.
   - Fallback used meanwhile: the module returns `false` with
     `get_last_refusal() == "reset_needs_set_overrides"` when the ctx lacks the method; the
     pure helper is tested headless.
   - Blocks: the reset button in CP3.5's selection card, nothing else.
2. **Session routing (no signature change).** `CommunityPlannerSession.request_planner_action(&"context_action")`
   currently returns `"Context actions arrive with the editing modules."`. It should forward
   to `get_active_module().request_context_action(action, payload)` when that method exists.
   Caller: CP3.5's selection card (`{action, key}` payload, DESIGN §11).
3. **Additive record field `station_index: int`** on `merge_lots` and `split_lot` records — a
   replay hint so a lot key resolves to its station without deriving from position or list
   index. `PlanRecords.validate()` ignores extra fields, so no schema edit is required; flag
   it to the integrator so DESIGN §6.6 documents it.

## Visual check

**NOT RUN.** Reason: this grant names no windowed probe script and no display-driven input
harness; the module was driven instead with synthetic `InputEventMouseMotion` /
`InputEventMouseButton` / `InputEventKey` through a fake session context (headless). The
brush ghost and the lot-line drag were verified as data, not pixels.

Exact windowed check for the integrator: open the planner with `P` on a fixture plan, choose
Lots → Brush, hover a frontage and confirm the ghost lot plus the neighbour re-flow is drawn
before the click; click twice at 20 m; then hover a lot line and drag it, confirming both
width labels follow and stop at the minimum. Also verify `[` / `]` reach the module:
`CommunityRoot` currently forwards only mouse events to the tool, so the width keys need
either key routing in the root or the HUD sending `set_option(&"brush_width", …)`.

## Known gaps / limits

- `reset` and `reset_all_lots` need CR #1 before the UI can call them.
- `[` / `]` are handled in `LotEditModule.handle_pointer` for `InputEventKey`, but
  `CommunityRoot._forward_pointer` only passes mouse events, so a windowed build will not
  reach them until routing or the HUD option path is wired (handoff above).
- A divider drag snaps to the absolute 0.5 m grid; on a frontage whose previous station is
  off-grid the clamp therefore lands within one 0.5 m step above `min_width` (observed
  9.5 m for `min_width` 9.1), never below it.
- `freeform_to_stations` snaps the station bounds, not every polygon vertex; a freehand
  ring keeps its authored vertices (the lot clips to the block and is keyed by identity).
- The seeded fuzz proves **coverage**, not visual fidelity: it does not compare rendering.
- `scripts/test.sh community` matches no test file (skills/12 §6 lists that filter); the
  planner suites are `cp*`-prefixed.
- The shared suite is red on `test_cp01_baseline.gd` because of
  `ui/community/dev/cp35_probe_body.gd` (CP3.5's file), outside this grant and outside this
  lane. CP3.2's failure was transient and cleared on retry.
