# BM6.4 report (lane H): preview automatic changes and overrides

Baseline `cae99c1` / tag `build-mode-wave-6-start`, contract v12 (v13 at the gate). No commits.

## Done
- **Tags while a path is drawn:** "New door", "New gate", "Entrance moves here", "Gate goes", "Suggested entrance". An advisory shows its sentence; a blocking issue shows "Blocked: here" (the path tool says the sentence beside the pointer). Source: `PathTool.get_link_preview()`.
- **District card** (house, lot, gate, fence): why each link is there, where, and Accept, Customize, Change variant, Lock/Unlock, Disable automatic, Restore automatic, Show. A lone variant is one button. It lists 3 links at most, suggestions and problems first, and re-reads after undo/redo. A picked gate does not repeat the card's title.
- **Builder:** the draft's links in the part panel (own small card when no part is selected), plus the window-set and dormer buttons BM6.1 offers for the selected wall bay. "Lower to a door" stays visible with its reason when there is nothing to step out onto.
- Only the provider's real issues are shown as warnings; a locked link with nothing wrong shows "Locked" and Unlock.

## Files
- `ui/build_mode/bm6_4_h/`: `link_text.gd`, `link_list.gd`, `link_preview.gd`, `opening_panel.gd` (and UIDs)
- `ui/inspector/inspector_card.gd`, `ui/block_builder/block_builder_hud.gd` (BM6.3 also changed one line there, `say_draft_kept`; kept)
- `tests/test_bm6_4_h.gd`
- `BM6.4.evidence/`: `probe.gd`, `run.sh`, two logs, six pictures

## Interface examples
- Reads: `building_links.get_links(building_id)`, `fence_links.get_links(fence_id)`, snapshot `links` and `opening`, `PathTool.get_link_preview()`.
- Writes: `link_action(row.target, row.id, verb, value)`; in the builder `request_action(&"link", {link_id, verb, value})`, `join_windows {count}`, `split_windows`, `lower_opening`, `raise_opening`, `add_dormer`, `remove_dormer`. `accept` passes the offer row.

## Checks
Each run with a scratch `APPDATA`. Results are in "Gates" below.

Window (real providers, sandbox, scripted input), `bash agent-runs/build-mode/wave-6/BM6.4.evidence/run.sh <scratch> 100|150`, exit 0 at both scales, every CHECK pass: path drawn through a picket fence to a house tags "New door" and "New gate"; gate card locks, a locked gate refuses a variant change with a notice, undo restores the Lock button. Pictures looked at.

## NOT RUN
- Widen the path, lock the entrance, move the path, undo; join three windows and lower them: not driven through my controls. The combined check is BM6.5's.
- "Accept", "Disable automatic", "Restore automatic" and a blocking tag in the window: covered by the test fixtures only.

## Gates
| Command | Exit | Result |
|---|---|---|
| `bash scripts/check.sh` | 0 | |
| `bash scripts/test.sh bm6_4_h` | 0 | 38 assertions, 0 failures |
| `bash scripts/test.sh hud`, `bm5_4` | 0 | green |
| `bash scripts/test.sh` | 1 | 86532 assertions, 1 failure: `bm6_2_r/PathContacts.gd` read private `PathRibbons._w`, fixed by BM6.2 afterwards. Only the known static-variable SCRIPT ERROR. An earlier try stopped without a summary after `test_bm2_4_h` while siblings were writing; `bm3_` alone was green |
| `bash scripts/test.sh architecture` (after that fix) | 0 | 1124 assertions, 0 failures; the full suite was not run again (two per session) |
| `scripts/godot.sh --path . -- --dev` | | NOT RUN; the scripted window probe covers the window |

## Contract requests
None.

## Open risks
- "Show" is left out in the builder (the district framing would not match the builder's stage); the line names wall, floor and metres instead.
- Tags cover path strokes made with the path tool. An old footpath from the Roads menu and fence strokes have no tags from here.
- "Add dormer" is hidden while its reason is "Choose a style for this part first.".

## Follow-up: four fixes and the remaining window checks

1. Each link is now one line with name, place and state: "Front door, follows the path",
   "Left side door, locked", "Gate, turned off", "Front door, suggested for the path".
   Two links with the same name also say how far along they are. A picked gate card (already
   titled) reads "Your choice, ..., 8.7 m along the fence". The builder's window buttons are led
   by "Front wall, floor 1: one window".
2. Drawer category columns are now as wide as their longest label (`ui/flyout/catalog_column.gd`).
   "Build your own" is whole in `drawer_wide_100.jpg`. At 1280x720 and at 150 % the drawer uses
   the dropdown picker instead of columns.
3. The five fence styles each have a picture, drawn from the built fences' materials
   (new `ui/build_mode/bm6_4_h/fence_swatch.gd`, hooked into `ui/widgets/tool_tile.gd`).
   Gate, Restyle and Erase keep their glyphs. `flyout_content.gd` needed no change.
4. In the builder the window buttons stay above the tab content; link rows sit below it, so at
   150 % the style tiles are first (`wall_150.jpg`, `builder_150.jpg`).

In the window at 100 % and 150 % with the real providers: Accept (offer becomes custom),
Disable automatic and Restore automatic on a house and on a gate, all clicked with the mouse;
all pass. The blocking tag was shown by wrapping the real fence provider to add a blocking
issue, because no real provider refused this stroke; the stroke charged nothing.

Checks: check.sh exit 0; bm6_4_h 51/0, hud 3621/0, catalog 8345/0, architecture 1126/0.
The full suite was not run again (both runs used).

Also touched beyond the original scope: `ui/flyout/catalog_column.gd`, `ui/widgets/tool_tile.gd`.

## Gate repair (BM6.5 defect 5)

`fence_swatch.gd` drew a joint under the lowest course of the stone and brick walls with a
negative height, which the engine logs as an error. The joint is now drawn only above the
ground. In the window at 100 % and 150 % the Fences drawer opens with no error, and all five
tiles carry their picture (`drawer_wide_100.jpg`, `drawer_page0..2_150.jpg`). The two ERROR
lines left in the probe logs are printed at engine exit. One 100 % run also logged a
`print_of` script error in `bm6_1_b/SessionLinks.gd` (not mine); the rerun did not.

Checks: check.sh exit 0; bm6_4_h 51/0; architecture 1126/0.
