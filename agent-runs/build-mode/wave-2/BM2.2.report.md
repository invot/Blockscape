# BM2.2 - Building (lane B): report

Revision: `main` at `86f7980` plus uncommitted wave work. Status: PASS, with the open points below.

## Files
- Created: `systems/building_editor/build_mode/bm2_2_b/` (`BlockStyles`, `StyledMesher`, `StyledEntrances`, `StyledRoofs`, `BlockChoices`, `BlockElements`, `ShellImport`, `ShellSync`, `PartSplitter`), `tests/test_bm2_2_b.gd`, `BM2.2.interface.md`, `BM2.2.evidence/`.
- Edited in scope: `blocks/` (`BlockPlan`, `BlockMass`, `BlockMeshBuilder`, `BlockSink`, `BlockSession`, `BlockBuilder`, `BlockTemplates`), `BuildingMaterials.gd`, `data/BuildingBlueprint.gd`.
- Edited by wave grant: `BuildingStudio.gd`, `BlueprintLibrary.gd`, `BuildingRoot.gd`, `build_mode/bm1_2_b/BlockDraftBook.gd`.
- **Older test changed:** `tests/test_block_masses.gd`, `test_resizing_and_raising_keeps_the_building_sound`. The expected volume uses the storey heights of the plan, because a new building now takes its family's heights.
- Not changed: `ExteriorAssembly.gd`, `assets/blueprints/creator/*.tres` (block versions of the three designs come from code; the authored records are untouched).

## What a player gets
- The first dragged box is a finished building in all ten families: base, walls, roof, eaves, door with steps, windows, trim, gutters and lights. Narrow fronts lose secondary details first.
- Every generated element has a stable anchor. Lock, choose, match, restore and shuffle act on building, part or surface. Manual choices survive resize, shuffle, undo and reload.
- Old designs, drafts and standing buildings keep look and price until Shuffle or a family choice.

## Assigned items
| Item | Result |
|---|---|
| R2 openings lost on import | exact position and size kept |
| R4 Studio and blocks disagree | roof, facade, name and use changes in the Studio reach the blocks |
| R5, R6, R8, R9 | anchors, reshuffle, ids and unknown keys follow BM2.1's rules |
| R7 cell tools destroy parts | the part is split, the rest keeps its choices |
| "Roof Flat" on a gabled design | label fixed (see gap 5) |
| Three creator designs | reshapeable; undo gives the detailed record back; Apply and Fine-tune keep `authoring` |
| `at_baseline` | in the snapshot; an untouched edit leaves no draft |
| Parts 0.25 m apart | one shared grid line |
| Wave 1 draft and `WAVE1_PLAN` | open, round-trip and draw as before |
| BM2.4 finding (coordinator) | in surface scope, a click on a resize dot picks the wall or roof behind it; a drag still resizes. Test: `test_a_click_through_a_handle_picks_the_wall_behind_it` |

## Repair round after the final gate
| Defect | Cause fixed | Test |
|---|---|---|
| 1. Door lost | Only a door that is drawn, wide enough and reachable counts. Otherwise the best bay becomes the entrance: free bays first, then hand-made, then locked ones (their choice waits). Tight bays and slim round towers get a door that fits | `test_every_building_keeps_a_door`, `test_a_door_that_lost_its_room_is_replaced`, `test_the_door_leads_outside` |
| 2. Build refused | An imported size applies only with its own opening and is removed with it. A door always stands on the floor. The refusal names the wall and floor, or the missing name | `test_an_imported_size_goes_with_its_opening`, `test_a_refusal_names_the_cause` |
| 3. Windows jump | Every part's old hand-set windows are fixed in metres before any edit. A family for one part leaves the automatic details of the others as they were | `test_hand_set_windows_of_every_part_stay_when_the_rules_change`, `test_a_family_for_one_part_leaves_the_others_as_they_were` |
| 4. 21 floors | One limit, applied to every edit | `test_no_edit_goes_past_twenty_storeys` |

Found on the way and fixed: a door under an overhang was missing from the shell, and the ground floor could be removed from under a floating upper part (now refused with a message). Test: `test_a_door_under_an_overhang_reaches_the_shell`.

- Each fix was taken out in a scratch copy: its test then failed.
- Fuzz, 300 runs, 4,200 edits (`probe/fuzz.sh`): ten families, old and imported designs, multi-part, narrow, all shopfronts. Every building had a door, was valid, reloaded unchanged and undid exactly.
- Looks of the ten families: the pictures differ only by BM2.3's new texture mipmaps. `10_doors.jpg` shows the repaired cases.
- If a player replaces the last possible door, the door stays and a message says why.

## Commands (final code)
| Command | Exit |
|---|---|
| `scripts/check.sh` | 0 |
| `scripts/test.sh`, full suite | 0: 73,729 assertions, 0 failures; no code changed after it started |
| filters `bm2_`, `bc6`, `bc21`, `building_`, `architecture`, `block_`, `bm1_` | all 0 |
| BM2.1's `run.sh <dir> defects` | 0, 18 of 18 pass |
| `probe/world.sh <dir> creator` | 0, 7 of 7 pass |

## Visual check (scripted window, synthetic input)
- Seen: all ten families at close distance in six sizes from minimum to tall, L, step, tower and stacked shapes, three seeds, and in a district.
- Ten of ten families dragged and built on lots. The window probe compares vertex counts per surface; the unit test compares exact vertices of preview and placed mesh.
- Surface clicks with BM2.4's panel at the opening camera: 4 of 4 dots picked the surface behind and changed nothing.
- Creator designs: porch, storefront and tower reshaped, applied and undone in the window. Storefront and tower stood on residential lots, so the game showed "This parcel does not allow ..." and still applied the edit. Not seen on a lot with the right zoning.
- Evidence: `1_ten_families` to `10_doors` (.jpg), logs, and `probe/` with `run.sh` and `world.sh`.

Drag cost, 9 x 8 m house, input to visible, ms, measured again after the repairs:
| Family | 2 floors p50 / p95 | 6 floors p50 / p95 |
|---|---|---|
| Cottage | 16.7 / 18.5 | 20.4 / 28.7 |
| Victorian | 16.7 / 16.8 | 28.0 / 36.8 |
| Modern urban | 16.7 / 16.8 | 23.7 / 33.8 |

One slow frame of 37 to 63 ms occurs per drag. No budget is set in the pack. Taller buildings fall below 60 fps while dragging, and this gets worse with height.

Contract requests: none. New optional part key `gen: 0` (interface section 7) for BM2.1 to note under CR-093.

## Known gaps
1. Rooms, inner walls and wall thickness of an imported shell have no block form.
2. Imported openings that touch share one bay.
3. The other 24 stock templates keep the old look until a family is chosen.
4. Creator copies with a changed template or colourway still count as authored.
5. `BuildingCosts.gd` line 144 still names the old roof type in its line item; the price is right. Out of scope.
6. The panel counts details of an imported design as "your choice" (14 on the porch).
7. A dragged tower costs more per frame than a house (table above). The whole mesh is rebuilt on each step.
8. At exit the engine logs one "Static variable" error from `PreviewPipeline.gd:244` in the full suite. Not my file; not checked whether it predates this wave.
9. Old buildings (`gen` 0) keep the Wave 1 rule, where a shopfront counts as the entrance, so one of them may still have no drawn door until Shuffle or a family choice.
