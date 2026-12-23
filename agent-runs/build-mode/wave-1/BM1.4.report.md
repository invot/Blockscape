# BM1.4 report (lane H): contextual toolbar and feedback

## Revision
`69cb682` plus this wave's uncommitted files.

## Files
- `ui/block_builder/block_builder_hud.gd`: rail (Select, STRUCTURE shapes, Garden, Shuffle/Center/New, pivot toggles); top bar (name, editing scope, draft state, Discard draft, pending cost, Fine-tune, primary); contextual panel with Roof / Exterior / Finish tabs; status panel (recovery, lot fit, refusal reason, messages, dimensions and snapping, hint); refusal chip at the pointer; panels under a held drag fade to 0.18.
- `ui/build_mode/bm1_4_h/build_feedback.gd`, `pivot_preferences.gd` (new).
- `ui/HUDRoot.gd`: popover takes Esc after held gesture and tool; district and planner undo/redo repeat while held; `is_stroke_armed()` also counts a held map button; pivots published at start.
- `ui/minimap/mini_map_view.gd`: focus loss, modal, hide or a motion without the button ends the drag and restores the view.
- `tests/test_bm1_4_h.gd` (new). `tests/test_hud_binding.gd`, `tests/test_ux24_minimap.gd`: one `button_mask` line each, no assertion changed.

## Commands
| Command (APPDATA in scratch) | Exit |
|---|---|
| `bash scripts/check.sh` (605 scripts) | 0 (one earlier exit 1: `BlockBuilder.gd` was mid-edit by BM1.2) |
| `bash scripts/test.sh bm1_4_h` (72 assertions) | 0 |
| `bash scripts/test.sh hud_binding` (682), `ux24_minimap` (48) | 0 |
| `bash scripts/test.sh architecture` (962) | 0 |
| `bash scripts/test.sh` (67190 assertions, 0 failures) | 0 |

## Observed (scripted windowed runs, synthetic input; not a human at the mouse)
Evidence in `BM1.4.evidence/`: `windowed_checks.txt`, six screenshots, `hud_probe.gd`, `extra_probe.gd`, `run.sh`.
- 1280x720, 1920x1080, 2560x1415 (the screen clamps 1440): panels inside the view and clear of each other; refused drag shows its reason; panel under the drag fades and returns; undo, redo, Esc cancel; one Apply, one charge, one district undo refunds.
- Restart: second process restored the 4-storey draft and said so.
- Interface scale 150 % (canvas 1067x600): no panel overlap.
- Esc: popover first, game menu on the next press.
- Screenshots viewed: 720 and 1080 layouts and the 150 % one read without clipping.
- NOT RUN: real OS focus loss and a real held Ctrl+Z (headless/synthetic only); `-- --dev` hand play; title-screen builder window check.

## Interface examples
```gdscript
BlockBuilderHud.show_tab(&"roof" / &"exterior" / &"finish")
PivotPreferences.write(&"controls/orbit_cursor", true)  # settings.cfg + EventBus.setting_changed
```
Consumes BM1.2 snapshot keys, `gesture_changed`, `message_level`; BM1.3 `has_held_gesture()` and the two pivot keys.

## Contract requests
None.

## Open risks / not done
- `ui/settings/game_settings.gd` holds no bindings text, so it is unchanged. The Controls page rows are in `ui/flyout/flyout_content.gd` (not granted): no `Home` row, and the builder keys are not listed. Owner: BM1.1 at the gate, or a later H task.
- Pivot toggles exist only in the builder toolbar (they apply to the district too). A Settings row also needs `flyout_content.gd`.
- `config_schemas.gd` / `config_sheet.gd` needed no change.
- Categories Paths is absent until path tools exist; Roof, Exterior and Finish are panel tabs, since they act on a selection.
- A fading panel only uncovers a handle during a drag; at rest a handle orbited under a panel stays hidden until the view moves.
- Follow-up (grant: `ui/flyout/flyout_content.gd`): Controls > Camera now reads "Zoom at the cursor" and adds `Home`; its middle-drag, right-drag and `F` rows cover the builder too (same bindings, no repeated group). This closes the Controls-page open item above.
- Follow-up checks: `check.sh` 0; `ux22_catalog_settings` 0 (6101), `hv21_catalog` 0 (428), `hud_binding` 0 (682), `bm1_4_h` 0 (72). Full suite not rerun after this text change.
