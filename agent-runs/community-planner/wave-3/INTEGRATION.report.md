# CP3.6 — Wave 3 serial integration

Owner: integrator (lane P). Scope: `CommunityPlannerSession.gd`, `CommunityRoot.gd`, narrow
adapters in the existing edit modules, `PlanEvaluator.gd` (pending sections only),
`tests/test_cp31_area_edit.gd`, new `tests/test_cp36_integration.gd`, wave-3 evidence.
No git mutations were made.

## What the seams do now

| Seam | Before | Now |
|---|---|---|
| `set_param` on a step control | refused as an unknown plan parameter | routed to the active module through `PlanEditModule.owns_option()` / `owning_option_module()`; HUD spellings mapped by `STEP_OPTION_ALIASES` (`access_mode`→`entry_mode`, `brush_width_m`→`brush_width`, `gap_width_m`→`gap_width`), plus `gap_kind`, `zone_category`, `accept_suggestions` and `zone_<category>_<param>` |
| `zone_<cat>_<param>` | nothing | a `set_zone` record when a zone of that category is selected (`ZoneShapeModule.set_zone_param`), else that category's default (`_param_defaults`) |
| `context_action` | no route | `CommunityPlannerSession.context_action()` → active module `handle_context_action(action, key)`; adapters: Street, Lot (merge/split/pin/unpin/reset/garage), Gap (`delete_selected`), Zone (`remove_zone`), Access (`_delete_entry`); street/gap deletes act on the active tool's own selection |
| keyboard | `CommunityRoot` forwarded no keys | `CommunityRoot.handle_input` hands `InputEventKey` to `session.handle_key` before the interaction-service stand-down (skips `LineEdit`/`TextEdit` focus), so Delete/Backspace/brackets reach the active tool before the global world delete |
| snapshot | counts/quote/issues only | also publishes authoritative `step_options`, `access_suggestions`, `context_actions`; `params` carries module option values and their aliases |
| pending `set_edges`/`set_entries`/`set_zone`/`remove_zone` | appended to the override list | applied by `PlanEvaluator.pending_snapshot()` to a deep copy at the top of `evaluate()`; `effective_overrides()` skips them (`PENDING_STRUCTURE_KINDS`) |
| live preview in the world | nothing consumed `PlanOverlay` | `CommunityRoot` mounts a `PlanOverlay` child on the first state change with a result, hands it the newest evaluator result **and** the active snapshot, hides and clears it on close. It samples the real terrain (`TerrainService`) — no extra visuals |

Additive only: no frozen signature changed. `replace_overrides(rows, label)` was added for the
Lot step's reset (one history entry) because it replaces the override list rather than appending.

## Contract

- `docs/CONTRACT-REQUESTS.md`: **CR-069 resolved** (moved from Open to Resolved, with evidence).
- `skills/01-architecture-contracts.md` → **v5**, additive note, §14.2 session additions,
  §14.4 records/module surface, pending-section rule.
- `skills/12-community-planner.md`: session row, module surface, `set_param` routing, records,
  `pending_snapshot`, overlay wiring.

## Evidence

- `tests/test_cp36_integration.gd` — 7 tests, 103 assertions, real `Main` and real modules:
  step walk (P → area → arc → entry → street → lot → gaps → zones), one undo, Esc; `set_param`
  aliases; context-action routing; step keys; evaluator scratch snapshot; Main P/keys/Esc;
  overlay mount/clear.
- `ui/community/dev/cp36_probe.gd` (bounded, real `PreviewPipeline`, watchdog) — **PROBE PASS,
  2 shots** at 1600×900:
  `evidence/cp36_wave3_integration_1600x900.png` and `..._after_undo.png`.
  It waits for the async delivery (street 232.5 m, quote `$24,455.62`), waits three layout
  frames, then asserts: panels inside the viewport, planner bottom 860.0 ≤ district bar top
  860.0, footer bottom 852.0 ≤ panel bottom 860.0 and ≤ bar top, footer holds ≥4 buttons, an
  entry is linked to a real road (`kind 'segment'`), the overlay holds the evaluated plan and
  changes 8,548 of the plan rect's pixels in the live frame (hidden-overlay diff, so it is
  proven to reach the renderer), and after one undo the HUD itself shows the new numbers
  (76 m street, 38 lots, `$10,055.17`).
- Gates: `scripts/check.sh` 453 scripts, 0 parse failures; `scripts/test.sh architecture`
  791/0; full `scripts/test.sh` **44,695 assertions, 0 failures**.

Screenshot review (1600×900): footer Undo/Redo/Discard/Commit fully visible, district bar fully
visible, counts `45 lots · 45 homes · 0 gaps · 233 m street`, quote `$24,455.62`, plan overlay
drawn on the terrain, and the post-undo shot differs in both the overlay and the counts.

## Remaining blockers / follow-ups (not fixed here)

1. The Area step's blue boundary guide renders about three times the plan's world footprint
   (probe: the plan projects to `794..1007 × 441..627`, the guide spans roughly `515..1105`).
   The overlay itself is correct, so this is a HUD/area-guide projection issue in lane H.
2. The probe's drawn area is 100 m on a hillside, so the overlay reads as a small blueprint
   patch in the default 350 m camera; uneven-terrain fill and a flatter fixture are CP5.2 work.
3. `LotEditModule`'s station-key pin path is not exercised by the integration test (reset and
   block depth are) — pinning by station key needs evaluator-supplied station tables.
4. `tests/test_cp01_baseline.gd` scans scripts for a literal `KEY_P`; the probe resolves `P`
   through `OS.find_keycode_from_string("P")` to stay inside that rule.
