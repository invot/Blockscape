## BM6.3 - Fences, matching gates and the scoped eraser: report (PASS after repair round 1; the full suite runs at the gate)

- Revision: `cae99c1` plus the wave's files in flight. No commit.
- Tested with the real path contacts (BM6.2) and `LinkedEdit` (BM6.5), not the fixture.

### Repair round 1 (gate defects 1, 4, 7 and 8)
Files: `FenceField.gd`, `FenceCommand.gd`, `DemolishTool.gd`, `InteractionController.gd`, `tests/test_bm6_3_i.gd`, `BM6.3.evidence/probe/near.gd`.
1. **Fences are checked only beside a real change.** `FenceField` listens to `ProtectionMap.planting_changed`, which names the places where streets and houses changed, and finds the fences there in a grid of 24 m cells. The plants and gardens already bring that map up to date after a change; the fence field does it only when nobody else has.
2. **The eraser looks along the whole way between two mouse events**, every 5 pixels or 0.6 m, for everything it can remove, still one undo step. It does not when the camera moved or the pointer crossed a panel meanwhile.
3. An empty `links` list is not kept or saved. Loading drops link rows that hold "not a number" and fences whose line does; a height that is none becomes the usual one.

Own share of the fences after a change, 300 houses, 223 fences, window, commit, undo and redo, three runs (`near.gd 300 why`; other Godot processes were running part of the time):

| Change | Before, median | Median | p95 | Largest |
|---|---|---|---|---|
| path on a lot away from fences | not measured | 0.10 ms | 0.12 to 0.16 | 0.20 |
| path beside a fence | 1140 ms | 1.1 ms | 1.6 to 1.9 | 2.3 |
| path through a fence, gate made and fence drawn again | not measured | 4.5 to 4.9 ms | 12.3 to 13.9 | 19.7 (once; 12.4 and 13.5 in the other runs) |

- `crowded.gd 300 why`: the check of all 223 fences 1.7 to 1.9 s -> 0.0 ms. Worst frame after a release, median of 6: 71 ms with the fences, 67.5 ms with them switched off. One of the 6 took 174 ms with them; cause not looked into.
- `ui.gd 100`: 28 of 28 m erased in 1, 2, 4, 8 and 30 mouse moves, one undo step each.
- A quick eraser move costs 2 ms of looking for 60 pixels and 16 ms for 600 (Everything: 5 and 35 ms) in the full district.
- `links.gd 81 60`: 0 faults.

New tests, each seen to fail with its fix taken out in a scratch copy: `test_partial_check_equals_full_check` (110 random steps, streets, houses, paths, undo and redo, also compares the drawn meshes), `test_a_change_elsewhere_looks_at_no_fence`, `test_quick_eraser_takes_everything_on_its_way`, `test_damaged_and_empty_rows`.

| Command | Exit |
|---|---|
| `scripts/check.sh` | 0 |
| `scripts/test.sh bm6_3_i` | 0 (303 assertions) |
| `scripts/test.sh architecture`, `interaction`, `bm3_2_i`, `ux1` | 0 failures each |
| full suite | NOT RUN in this round, it runs at the gate |

The sections below are the first report; its numbers are from then.

### Files
- New: `systems/interaction/build_mode/bm6_3_i/` (`FenceCatalog`, `FenceShape`, `FenceMesh`, `FenceCommand`, `FenceHandle`, `FenceField`, `FenceTool`), `tests/test_bm6_3_i.gd`, `wave-6/BM6.3.interface.md`, evidence.
- Lane I: `systems/interaction/InteractionController.gd` (fence field and tool, picking, Delete guard; `InteractionRoot.gd` was not needed), `DemolishTool.gd`, `ToolOptionsBar.gd`, `props/PlacePropCommand.gd`.
- Granted: `ui/flyout/flyout_content.gd` (one category, Fences), `tests/test_hv21_catalog.gd` (its two category lists), `systems/zoning/LotGardens.gd` (no automatic fence where the player drew one).
- Outside my scope, small: `ui/build_mode/bm5_4_h/path_choices.gd` and one line of `ui/block_builder/block_builder_hud.gd` (the repeated notice; BM6.4 told); `tests/test_ux12_input.gd`, one expected sentence, because the refusal now names fences.

### What it does
- Draw by drag (smoothed) or corner by corner; snaps to fence posts, lot corners, houses and the grid, Shift releases. Five styles, height set apart from the style or dragged in Restyle.
- A path opens a gate, in a wall an arch, as part of the same undo step and at no cost. The drawn line is never rewritten, so the original section is back when the path goes. Own gates, gaps and locked gates stay.
- Bulldoze has the option Remove: Everything, Plants, Props, Fences, Paths, Roads, Buildings, Lots. Other kinds are looked through. A fence loses one section at a time. It picks the wall under the pointer, not the ground behind it.
- Delete does not bulldoze the selection while a line is open or the eraser is limited.
- 150 %: the refusal on the Options button is shown whole. "Kept as a draft" is a notice once per session and stays in the palette.
- `PlacePropCommand` shows cents where the whole amounts are equal. `RoadCommand` already has the same from BM6.2.

### Acceptance
| Item | Result |
|---|---|
| curved fence crossed twice, path moved | pass, `test_curved_fence_crossed_twice_and_path_moved` |
| erase a single span, undo gives the identical fence | pass, `test_erase_one_span_and_undo_identity` |
| manual gates and gaps survive source changes | pass, `test_own_gates_and_gaps_survive` |
| flowers beside a wall: wall, path and lot unharmed | pass, `test_flowers_beside_a_wall`. Undo restores ids and values; the props may be listed in another order in the save, as before |
| losing the window rolls a bulldoze drag back | pass, `test_focus_loss_rolls_a_bulldoze_drag_back` |

### Commands
| Command | Exit |
|---|---|
| `scripts/check.sh` | 0 |
| `scripts/test.sh bm6_3_i` | 0 (146 assertions) |
| `scripts/test.sh` (all) | 1, twice |
| `probe/run.sh <scratch> fence.gd walk 100` / `walk 150` | 0 / 0, 30 checks each, all pass |

Full suite, both allowed runs used, neither green:
1. The first stopped without a message or a total after `test_cp32_street_edit`. The next file, `cp33`, passes with the filter `cp3`. Cause not found.
2. The second ran to the end: 85986 assertions, 198 failures, none in files of this task. One is `test_architecture` (`bm6_2_r/PathContacts.gd` reads a private member of `PathRibbons`; still there in the last run, now `PathShape`). The other 197 are in `test_bridge_styles` and `test_building_math`: `test_bm6_2_r.gd` was being edited by BM6.2 and broke off with a script error before it cleaned up. Repeated afterwards in the same order (`bm6_2_r, bm6_3_i, bm6_4_h, bridge_styles, building_math`): 14158 assertions, 0 failures.

The gate needs a full run once BM6.2 is done.

### Window
Scripted mouse and keys, own user folder. Tile, refused drag, drag, path from the sidewalk to the door, wider, entrance locked, path moved, four times Ctrl+Z with fences, roads, buildings and money compared, one section erased, fence selected. Pictures and check lists in `BM6.3.evidence/`.
- The path was drawn with the mouse. Widening and moving it went through its real command (`PathPlan`, `LinkedEdit`), not by dragging its points; the lock through `link_action`, not the button. By hand: NOT RUN.
- One of the runs at 150 % failed: the first Ctrl+Z did nothing and every later comparison was one step off. The window did not have the focus. Two later runs at 150 % passed, and all runs at 100 % since the building revision counter is left out of the comparison. I did not find the cause.
- In an earlier 150 % run the first drag was dropped, probably by the same loss of focus.

### Open risks
- The automatic entrance path of a lot (BM5.1) is no path of the network, so a fence drawn across it stays closed. The player adds a gate.
- An erased section stays open: the automatic garden fence comes back only when the whole fence is gone.
- A pitched roof is still not part of the pick shape: `DistrictPick.building` ends at the top floor.
- "Build your own" is cut off in the Build drawer at 100 %. The column width is not mine.

### Contract requests
None.
