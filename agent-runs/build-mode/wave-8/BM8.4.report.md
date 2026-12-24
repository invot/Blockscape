# BM8.4 report (lane H): gardening, growth and pruning controls

Revision: working tree on `304048b` (main), nothing committed, siblings' files in flight.

## Files
- New: `ui/build_mode/bm8_4_h/` `menu_fit.gd`, `side_card.gd`, `garden_panel.gd`, `climber_card.gd`, `trellis_planting.gd`, `lost_climber_rows.gd` (+uid); `tests/test_bm8_4_h.gd` (+uid)
- Added by the manager's grants: `tests/test_bm7_3_h.gd` (the 15-preset count is now "every preset of both catalogues is offered"), `systems/interaction/ToolOptionsBar.gd`
- Changed: `ui/block_builder/block_builder_hud.gd`, `ui/flyout/flyout_content.gd`, `ui/build_mode/bm7_3_h/attach_panel.gd`, `ui/build_mode/bm3_3_h/gesture_readout.gd`
- `BM8.4.evidence/` (probes `probe.gd`, `district.gd`, `trellis.gd`, `options.gd`; `run.sh <scratch> <100|150> [name]`)

## What the player gets
- Builder, Garden tool (G): card with tabs Climbers / Trellises / Pruning (brush size, Prune or Grow back), planted and lost plants listed, "Mixed planting" (keeps the design as a draft, arms the district brush).
- A selected trellis offers "Plant on it"; the new plant is then selected.
- Plant card: species replacement, bloom colour (hover previews), coverage, height, spread, age, density, direction, "Show fully grown" (preview only, writes nothing), Prune, Regrow, Reset (this plant's growth and colour; cuts stay), Remove, close (back to the wall). Lost support: reason, free of charge, Move.
- Terrain > Plants: six climber tiles, "Wildflowers" renamed "Mixed planting". While fence plants are lost, "Show N lost" and "Remove N lost" come first (one free undo step).
- A drop-down that would cover its own button opens above it.
- A trellis's drag readout says Height and Gap below, not Depth and Floor.
- The drawer's Options button shows all its text: a long line wraps inside the slot (seen at 100 and 150 %: brush radius line, plant hint, climber, hills).

## Interfaces used
BM8.5 section 6 session names; snapshot `climber_species`, `climber_tool`, `prune`, `climbers`, `climber`. District: `prop_pick:climber_pick:<species>`, `brush:Mixed planting`, service `climber_view.lost_plants()/remove_lost()`.
Lost-row example: `{"kind": "tile", "id": "climber_lost_remove", "label": "Remove 2 lost", "action": "prop_pick:climber_lost_remove"}`.

## Commands (scratch APPDATA)
| command | result |
|---|---|
| `scripts/check.sh` | exit 0 |
| `scripts/test.sh` (full, once, final code) | exit 0, 114239 assertions, 0 failures; the only SCRIPT ERROR is the known "Static variable does not exist anymore" at exit |
| `scripts/test.sh bm8_4_h` | 105 assertions, 0 failures |
| `scripts/test.sh architecture` | 1202 assertions, 0 failures |
| `run.sh <scratch> 100` / `150` (builder) | 46 CHECK pass, 0 FAIL; see the flake below |
| `run.sh <scratch> 100` / `150 district` | 15 pass, 0 FAIL |
| `run.sh <scratch> 100` / `150 trellis` | 8 pass, 0 FAIL |
| `run.sh <scratch> 100` / `150 options` | exit 0, no CHECK FAIL |

One builder run at 150 % failed from the "Wall trellis" click on (tool not armed, 4 FAIL); two reruns right after passed 46/0. Cause not found; a real pointer or focus change over the probe window is a guess, not observed.

## Observed (real mouse and key events, pictures looked at at 100 and 150 %)
- Wall trellis placed by a click and a garden trellis drawn by dragging; its height pulled by its dot; rose planted from the trellis card, clematis by the Climbers button and a click on the lattice.
- Age by slider, full-growth preview leaves the plan unchanged, bloom colour, pruning stroke cuts only the plant, one Ctrl+Z, Regrow, ivy on a bare wall, Reset leaves the rose alone, wall selectable again, trellis removed (rose listed as lost), undo, lattice resized with one undo, Apply, save, load, same plants.
- District: fence drawn, rose planted, fence erased, count, Show, Remove, row gone, undo, Mixed planting arms the brush.

## Open
- Looks, for BM8.2: a rose at the default coverage and density is very sparse on a trellis.
- At 150 % in 1280x720 the drawer shows two tiles; other plant tiles need the pager.
- Not done: a "Show" for links in the builder (no session action frames a district point on the builder's stage).
- Contract requests: none.

## NOT RUN
The wave's combined check with porch extension and window move (BM8.5); hover preview of a bloom colour in a window (unit test only); changing settings in the climber tool's options panel; the drop-down fix looked at in a window (unit test of the placement only); computer-use play.
