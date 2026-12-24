# BM7.3 report (lane H): exterior tools and component colours

Revision: working tree on `1778ae2` (main), nothing committed. **PASS**, with the items under Open and NOT RUN.

## Files
- `ui/build_mode/bm7_3_h/attach_entries.gd`, `attach_panel.gd`, `finish_rows.gd` (+uid)
- `ui/block_builder/block_builder_hud.gd`; `ui/build_mode/bm3_3_h/gesture_readout.gd` (attach headings, floor height)
- `ui/build_mode/bm6_4_h/opening_panel.gd`: "Add dormer" stays, greyed with its reason, on a part without a style
- `tests/test_bm7_3_h.gd`; `BM7.3.evidence/`

## What the player gets
Exterior tab: Deck, Porch, Balcony, their presets (hover previews), and what is built. A selected one has a card: kind and size, preset menu, price and area, problems, tabs Shape / Frame / Access / Finish, Reset, Remove. Finish: one row per part with materials, tint, grain, Automatic; hover previews that part; Copy finish, Paste finish, Apply to all of the kind, Reset finish. Lost ones are listed with Move and Remove.
Only chosen finishes are copied, so an automatic part never overwrites a choice.

Fixed after looking at the window: the preset name was shown twice (title and menu); wall window buttons sat above the Exterior tab's own content (now below it, so a selected wall's buttons need a scroll); the top bar clipped "not applied" at 150 % (now wraps).

Also fixed: deferred panel refit logged "freed lambda" errors when the panel was freed first (tests pass, none logged now).

## Interface used
`set_attachment_tool {preset}`, `set_attachment {key,value}`, `set_attachment_preset {value}`, `set_attachment_finish {slot,value}` / `{finishes}` / `{finishes,ids}`, `reset_attachment {}` / `{what:"all"}`, `remove_attachment`, `move_attachment {id,rehost:true}`, `select_attachment {value}`; `preview_action` for add and finish. Snapshot keys as in BM7.1.interface.md section 3.

## Commands (scratch APPDATA)
| command | result |
|---|---|
| `bash scripts/check.sh` | exit 0 |
| `bash scripts/test.sh bm7_3_h` | exit 0, 447 assertions, 0 failures |
| `bash scripts/test.sh bm6_4_h` / `hud` / `architecture` | exit 0: 51 / 3636 / 1149, 0 failures |
| `bash scripts/test.sh bm1_4_h` / `bm2_4_h` / `bm3_3_h` | exit 0: 78 / 80 / 106, 0 failures |
| `bash scripts/test.sh` (full) | NOT RUN (left to the wave manager) |
| `bash BM7.3.evidence/run.sh <scratch> 100 mouse` and `150 mouse` | exit 0, 101 CHECK pass, 0 FAIL at both |

## Observed with mouse and key events (`mouse.gd`, pictures looked at)
- Porch drawn by dragging; Esc cancels the drag and leaves the tool. Painted blue posts, painted-metal rails, cedar floor; other parts unchanged.
- Balcony placed by a click upstairs; glass infill from the Frame menu, concrete floor.
- Depth, both ends, move and lift handles pulled on porch and balcony, access handle once there are steps; Ctrl+Z / Ctrl+Y each.
- Past the lot line: "Blocked: The covered porch reaches 4.0 m past the lot line.", Apply changes nothing and charges nothing, Ctrl+Z returns. A floor raised above the door sill is explained on the card and in the status panel.
- Copy, paste, Ctrl+Z, Ctrl+Shift+Z, Reset finish, Apply to all porches, Remove.
- Apply, save, load, reopen: same house and finishes.
- Close up: posts blue, rails brick-red metal, floor cedar, balcony floor grey concrete, glass transparent (door visible through it), board scale sensible.

## Open
- After the window run, BM7.1 reports both fixed (standing boards on posts; an over-the-lot reason in the pointer readout). Not re-checked in the window by me.
- At 150 % in a 1280x720 window a drop-down near the bottom of the card opens over its own button (engine clamping); a quick click there takes the row under the pointer. Press-drag-release works.
- Not done: a "Show" button for links in the builder; gate tags on fence strokes (`FenceTool` offers no link preview, lane I).
- Contract requests: none.

## NOT RUN
The wave's integrated check (wraparound porch, stairs on a slope, resize the house, move an opening); no computer-use play.
