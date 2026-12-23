## BM5.4 - Path palette, brush controls and the minimap: report (PASS)

- Revision: tag `build-mode-wave-5-start` plus the wave's files in flight.
- Bound to the live path tool (BM5.1) and checked in the window.

### Files
- Edited: `ui/minimap/mini_map_view.gd`, `mini_map_snapshot.gd`, `ui/community/planner_tips.gd`, `ui/block_builder/block_builder_hud.gd`, `ui/flyout/flyout_content.gd`, `ui/HUDRoot.gd`.
- New: `ui/build_mode/bm5_4_h/path_choices.gd` (class `BuilderPathChoices`), `path_palette.gd`, `tests/test_bm5_4_h.gd`, `wave-5/BM5.4.progress.md`, evidence.
- Older test changed: `tests/test_hv21_catalog.gd`, three expected category lists now include `&"paths"` (lane H, this wave adds the category).

### Minimap, 300-building district (370 lots, 36 roads), map cost per frame
| Case | Before p95 / max | After p95 / max | Frames over 4 ms (of 300) |
|---|---|---|---|
| camera moving | 64 / 76 ms | 2.0 / 2.1 ms | 60 -> 0 |
| at rest | 46 / 47 ms | 1.8 / 1.8 ms | 60 -> 0 |
| world changing | 63 / 69 ms | 2.0 / 2.9 ms | 60 -> 0 |
| terrain changing, with contours | not measured | 2.0 / 2.9 ms | 0 |

- Picture: the 1600x900 map crop before and after differs by 0 in every pixel (`minimap_before_after_diff.png`: before, after, difference). Flat district; contours are compared by test, not by picture.
- How: the district is read, compared and turned into one triangle list in 1.8 ms slices; camera, hover and selection are drawn on a child above it. A change shows a few frames later than before.
- Whole-frame times were not compared: they were taken while siblings shared the machine.

### Other items
- Tips follow Settings > Reduce motion, also while a tip is up.
- The drag readout stays above the status panel (checked at 100 % and 150 %).
- Paths category in Build and Terrain from one list: surfaces, names, widths and prices from `PathSurfaces`; thumbnails drawn from BM5.3's materials (BM5.3 ships no thumbnail images). Block builder rail has "Paths": it closes the design (kept as a draft), then sends the same action.
- Decisions: Paths in Build waits for a community and lots, like the other Build categories (its reason and button apply); Terrain never waits. Edit, Replace and Erase are greyed with "Draw a path first" until a path exists. There is no brush radius: BM5.1 makes `width` the brush.
- Width, edge, mode and shape controls, quote and refusals come from the tool through `ToolOptionsBar`.
- `HUDRoot` no longer rebuilds the drawer on a path pick: the rebuild scrolled the row back to the start.

### Commands
| Command | Exit | Seen |
|---|---|---|
| `scripts/check.sh` | 0 | 688 scripts, 0 parse failures |
| `scripts/test.sh bm5_4_h` | 0 | 104 assertions, 0 failures |
| `scripts/test.sh architecture` | 0 | 1082 assertions, 0 failures |
| `scripts/test.sh hud` / `catalog` | 0 | 3596 / 7749 assertions, 0 failures |
| `scripts/test.sh ux` | 0 | 10611 assertions, 0 failures |
| full suite | - | run once before the binding (2 failures in BM5.1's file, then in flight); the gate runs it now |

### Windowed (scripted, mouse and key events, throwaway user folder)
- `probe/paths.gd`: from Terrain, Build and the block builder, at 100 % and 150 %, 96 checks each, all pass. Draw, quote before release equal to the charge, crossing, point move, width, replace, path-only erase (streets and money untouched), Ctrl+Z and Ctrl+Y, Esc, too little money, a stroke across two lots refused before release.
- `probe/profiles.gd` (100 %, Terrain): all seven surfaces over lawn and a graded slope, own default widths, crossed, widened, switched, one erased, undo, redo, save, load with the same surfaces, widths and places. Greyed Erase says "Draw a path first".
- `probe/screens.gd` at 100 % and 150 %: drawers, builder palette, readout above the status panel.
- NOT RUN: connections to stairs, cross-sections close up, ground restoration near a tree by picture, gestures on touch.

### Defects found and fixed by BM5.1 (in `PathTool.gd`)
- Too little money: the reason did not appear before release.
- A dragged stroke's quote differed from the charge (preview end not snapped).

### Contract requests
None.

### Open risks
- `systems/interaction/ToolOptionsBar.gd` (not in my scope): at 150 % the collapsed "Options" button cuts the refusal sentence short ("This path would cross 2 lot"). Opening Options or releasing shows it.
- At 150 % the drawer shows two or three surfaces at a time and scrolls, like its other categories.
