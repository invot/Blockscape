# CP3.3 follow-up — manual key identity, exact divider clamp, one-entry undo

Lane P (Planner), Wave 3 follow-up. Working directory `D:\projects\Blockscape`, branch `main`.
No git mutation. Files touched: `systems/community/generation/LotTiler.gd`,
`systems/community/generation/LotReflow.gd`, `tests/test_cp33_lot_edit.gd` — all in the
CP3.3 grant. No schema, `PlanRecords` or session change.

## 1. Two sequential placements keep a neighbour pin and exact manual keys

**What was wrong.** A station lot's key was `"<block>/lot_<lots.size()>"`, so inserting a
station *before* an already-placed 20 m lot shifted its index and silently re-keyed it.
Every later record that addresses a manual lot by key (`set_lot_garage`, `split_lot`,
`merge_lots`) would then hit a different lot after the next placement.

**Change.** `LotTiler.place_key_id(center_anchor) -> String` derives a manual lot's identity
from its centre anchor: `"<edge_key>_<int(round(t * 10000))>"`. `_insert_pair()` stamps it on
the placed lot's **start** station only (`_pin_at`'s optional `key_id`), `LotReflow.place_lot`
stamps the same value on its in-memory station, and `_make_lot()` prefers it:

```
manual lot key   ->  <block_key>/place_<edge_key>_<t×10⁴>     (this change)
generated lot    ->  <block_key>/lot_<i>                      (unchanged)
freeform lot     ->  <block_key>/freeform_<id|h…>             (unchanged)
```

`key_id` is an internal station field: it never reaches a lot's saved overrides and is
recomputed identically on replay from the record's `t_center`, so `generate → apply
overrides → tile` is still deterministic.

**Proof** (`test_two_sequential_placements_keep_pins_and_manual_keys`): pin an automatic lot
at `(s_bottom, 0.5)`, place 20 m lot A beginning exactly on the pinned lot's far line, then
place 20 m lot B **before** both. Asserts: A keeps its exact `/place_` key and byte-identical
polygon, is still pinned; the pinned neighbour's lot keeps its exact polygon and pinned flag;
coverage `ok`; and replaying `[pin, A, B]` gives byte-identical lots. Without the change B's
insertion re-numbers A from `lot_14` to `lot_15` and the key assertion fails.

**Limit (reported, not fixed here).** Generated, unpinned lots still key by list index, so an
insertion before them re-keys them. Only manual (`place_lot`) lots got the anchor identity —
changing the generated scheme would move every recorder's `<block>/lot_<i>` keys in one
wave, which belongs to the serial integration pass (CR candidate below).

## 2. Divider clamp no longer leaves a sliver

**What was wrong.** `move_divider` snapped the candidate to the **absolute** 0.5 m grid, so a
clamped drag stopped at the nearest grid line *inside* the window — observed 9.5 m for
`min_width` 9.1, a sub-minimal sliver of 0.4 m.

**Change.** The offset is now snapped **relative to the previous station** and clamped to
`[min_width, span − min_width]`, so the limit is hit exactly; every step is still 0.5 m. The
record carries the exact clamped `s`, and `LotTiler._apply_overrides` no longer re-snaps a
record that already has `s` (a `move_station` without `s` still snaps). `move_divider` now
also refreshes the moved station's `(edge_key, t)` anchor, which is what made the in-memory
preview and the committed re-tile agree.

**Proof.** `test_the_divider_stops_at_min_width` now asserts `width_b == min_width ± 0.01`
(was ≤ +0.5), `clamped == true`, and that the committed replay keeps every non-corner lot at
or above `min_width`. `test_a_lot_line_drag_changes_only_its_two_lots` still holds (pair width
conserved), and the seeded fuzz still passes.

## 3. Undo of a divider drag, through the real session

`test_divider_reflow_undoes_in_one_session_entry` builds a real `CommunityPlannerSession`
(fake preview pipeline, as CP2.2's tests inject), applies the clamped `move_station` record
through `apply_edit`, and asserts:

- one override / one history entry after the drag;
- the session's re-tile is byte-identical to the drag preview;
- `undo()` returns true, removes **exactly** that entry, `can_undo()` is false afterwards
  (nothing else was recorded), and re-tiling the restored plan reproduces the pre-drag lots;
- `redo()` re-applies the entry exactly once.

This proves one-gesture-one-entry and a single reversal at the session level, not just on the
record.

## Evidence (real runs, exit codes)

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 439 scripts, 0 parse failures` |
| `bash scripts/test.sh cp33_lot_edit` | 0 | `133 assertions, 0 failures` (was 109; +2 methods, 1 tightened) |
| `bash scripts/test.sh cp14_lot_tiling` | 0 | `130 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | 0 | `228 assertions, 0 failures` (retry; see below) |
| `bash scripts/test.sh cp22_preview` | 0 | `151 assertions, 0 failures` |
| `bash scripts/test.sh cp32_street_edit` | 0 | `212 assertions, 0 failures` |
| `bash scripts/test.sh cp34_gaps_alleys` | 0 | `143 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | 0 | `161 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | 0 | `787 assertions, 0 failures` |
| `bash scripts/test.sh` | 1 | `44,471 assertions, 3 failures`, all in `test_cp31_area_edit.gd` (CP3.1's in-flight file); no CP3.3 file in any failure |

The first combined run showed transient failures in cp21 (2), cp22 (16) and cp34 (6) while
CP3.1's agent was writing its own files; each passed on the immediate re-run. cp21's two
failures were `test_inactive_session_consumes_no_pointer_events` (the new
`AreaEditModule.gd` becomes the active `area` module, so CP2.1's fake never sees the event);
it cleared once CP3.1's test settled and is not caused by a Lot file.

## Exact handoffs

```gdscript
# LotTiler.gd (additive)
static func place_key_id(center_anchor: Dictionary) -> String
#   -> "<edge_key>_<int(round(t*10000))>", "" when the loop has no stretches
# Station dictionaries may carry an internal "key_id": String; reflow/replay preserve it and
# it is never stored in a lot, an override or a save.
# _insert_pair(..., start_key_id: String = "") sets it on the start station only.

# LotReflow.gd (behaviour)
#   move_divider(): 0.5 m steps measured from the previous station; result lands exactly on
#   min_width; result keys {ok, reason, overrides:[move_station], lots, stations, coverage,
#   width_a, width_b, clamped, min_s, max_s}. The stored record's "s" is the exact clamped
#   value and is replayed verbatim (no second snap).
#   place_lot()/place_lot_preview(): placed lot key is <block>/place_<edge_key>_<t>.
```

Manual keys are consumed by: `PlanEvaluator._block_of_lot_key` (parses only `/lot_`, so a
`/place_` key makes its override scope block-global — correct, slightly less cache-friendly);
`LotReflow._station_index_of_lot` (resolves geometrically, so merge/split/pin still work);
and CP2.4/CP4.1 should store the key verbatim on `ZoneParcel.lot_key`.

## Left for the serial integration pass (unchanged from the main report)

1. **CR — session `replace_overrides(overrides: Array, label: String) -> bool`** for per-lot
   and lots-only reset; the module still refuses with `reset_needs_set_overrides`.
2. **Session routing** of `context_action` to `get_active_module().request_context_action()`.
3. **`[` / `]` key routing**: `CommunityRoot` forwards only mouse events, so the brush width
   keys need root routing or the HUD's `set_option(&"brush_width", …)`.
4. **New CR candidate:** anchor-derived keys for *generated* lots (this follow-up did manual
   lots only), so an insertion before an automatic lot cannot re-key it either.

Remaining limits: a pin fixes only its own station, so a placement whose span crosses that
lot's other divider necessarily re-cuts it (physical, not a bug); a manual key re-anchors when
a street move changes its frontage `t`, exactly like a pinned station; undo was proven at the
session/record level, not through windowed input.

## Visual check

**NOT RUN**, same reason as the main report: no windowed probe in this grant, and the module
is driven with synthetic events through a fake context. Integrator check unchanged: two 20 m
lots by hand plus a lot-line drag, then `Ctrl+Z` once and confirm the plan, quote and counts
return to the pre-drag state.
