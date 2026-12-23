## BM3.1 Building volumes, cut-outs and detached buildings: report

**Revision:** `007957d` plus the wave's uncommitted files. Nothing committed.

### Repair round 1 (after BM3.5's gate)
| Defect | Cause | Fix |
|---|---|---|
| 1. A short Shift drag from an unselected part moved the old selection | `select_mass()` repainted while the drag still named the old part, and that preview was then built | `BlockBuilder.gd`: the drag is put aside while the part is selected; the preview key also names the parts |
| 2. "As a twin" refused a side wing | The mirror line was the middle of house and wing together | `BlockSession.gd`: the middle of the parts that are not selected; the twin slides up to the wall |

With the twin in place, the gate's probe got further and failed four more checks. All three causes were mine:
- A copy let go behind the building, with its side in line with a wall, stopped at the corner and was refused (`BlockMass.gap_to`).
- A group slid for one member only, which could leave the others standing alone (`VolumeEdits.slide_home`).
- The dot of a wall sat inside a wing standing against it, so a drag there took the wing. It now sits beside the lowest free storey (`PartHandles.gd`).

Other gestures that select and drag in one press: only the Shift drag had the ordering fault. Tested: plain, Ctrl copy, groups, and with a cut-out selected before; pressing another building on the lot only selects it. Read only: the handles, move handle included, take no new selection.

Five new tests in `tests/test_bm3_1_b.gd`. Four failed before their fix. `test_a_press_on_another_building_only_selects_it` passed from the start; it guards the reviewed case.

| Command, after the repair | Exit | Result |
|---|---|---|
| Gate probe `builder.gd shapes` (windowed) | 0 | no `CHECK FAIL`, no `SCRIPT ERROR` |
| `scripts/check.sh` | 0 | 647 scripts, 0 parse failures |
| `bm3_1_b` / `block_` / `bm1_` / `architecture` | 0 / 0 / 0 / 0 | 819 / 329 / 603 / 1022, 0 failures |
| `bm2_` / `bm3_` / `building_` | 0 / 0 / 0 | 6476 / 1994 / 586, 0 failures |
| `probe/fuzz.sh` 400, `probe/fuzz_property.sh` 200 | 0 / 0 | 5600 and 5000 edits, no problem |

The first fuzz run hit its 110 s limit beside the gates; the result above is from the repeat with `LIMIT=560`. The full suite was **not** run after the repair (the gate runs it), and drag times were not measured again. The sections below describe the state before the repair.

Left as it is: moving a pair of wings on both sides of the house far behind it is refused with "The parts have to touch". Nothing changes then.

### Files
- **Created:** `systems/building_editor/build_mode/bm3_1_b/` (`VolumeCuts.gd`, `VolumeEdits.gd`, `PartHandles.gd`, `BuildingProperty.gd`, `LotRoster.gd`, `DetachedParts.gd`), `tests/test_bm3_1_b.gd`, `BM3.1.evidence/`, `BM3.1.interface.md`, `BM3.1.progress.md`.
- **Edited, own scope:** `blocks/` (`BlockPlan`, `BlockMeshBuilder`, `BlockSession`, `BlockBuilder`, `BlockLotSite`, `BlockSink`), `BuildingRoot.gd`, `ApplyLotEditCommand.gd`, `LiveLotQuote.gd`, `data/BuildingInstance.gd`.
- **Edited, granted:** `BuildingRegistry.gd`, `DemolishBuildingCommand.gd`, `RelocateBuildingCommand.gd`, `BuildingPlacer.gd`, `StudioLotContext.gd`, `features/runtime/` (`runtime_bake_district.gd`, `runtime_bake_cache.gd`), `bm1_2_b/BlockDraftBook.gd`, `bm2_2_b/` (`BlockChoices`, `BlockElements`, `BlockStyles`, `PartSplitter`, `StyledRoofs`).
- **Older test changed:** `tests/test_bc51_transactions.gd`, `test_a_touch_on_an_unrelated_lot_does_not_block_a_redo`. A lot that was only touched no longer blocks a redo; a real change of its buildings still does. This is the redo fix BM3.5 assigned.

### What works
- Dots for walls, corners, storeys, roof pitch, overhang and move. One undo step per gesture.
- Cut-outs as data on their part: recess, setback, courtyard. They stay editable and follow their wall. No CSG.
- Copies in a row, mirror, mirrored twin, groups, repeat placement.
- Detached garage, shed or studio with its own plan: one price, one Apply, one undo. Moving, copying or demolishing the house takes them along. Drafts hold all buildings, and older drafts open as before.
- Only the changed design is baked again in the district.

### Commands and exit codes
| Command | Exit | Result |
|---|---|---|
| `scripts/check.sh` | 0 | 645 scripts, 0 parse failures |
| `scripts/test.sh bm3_1_b` | 0 | 653 assertions, 0 failures |
| `bm3_` / `bm2_` / `bm1_` | 0 / 0 / 0 | 1736 / 6476 / 603, 0 failures |
| `block_` / `building_` | 0 / 0 | 329 / 586, 0 failures |
| `bc5` / `bc6` / `bc7` | 0 / 0 / 0 | 1901 / 1080 / 117, 0 failures |
| `scripts/test.sh architecture` | 0 | 1022 assertions, 0 failures |
| `scripts/test.sh` (full, run once, before the repair) | 0 | 75611 assertions, 0 failures |
| `probe/fuzz.sh`, 400 runs | 0 | 5600 edits, no problem |
| `probe/fuzz_property.sh`, 200 runs | 0 | 5000 edits on lots with several buildings, no problem |

No `SCRIPT ERROR` line in the logs of the focused filters. The full run has one, at exit, from `PreviewPipeline.gd`: the harmless one that RUN-RULES rule 22 names.

### Measurements (this PC, sibling agents working at the same time)
| BM0.1 probe | Before | After |
|---|---|---|
| Commit, building 32 | 86 ms | 79 ms |
| Commit, building 40 | 507 ms | 80 ms |
| Commit, building 64 | 792 ms | 83 ms |
| Open Build, 300 buildings | 4630 ms | 235 ms |

Drag preview, 9 x 8 m, 6 floors, input to visible, p95. The price in the preview had pushed it over the 50 ms limit; `BlockSink` now adds whole boxes at once with bit-identical output.
| Family | Before | After |
|---|---|---|
| Cottage | 51 ms | 31 ms |
| Victorian | 53 ms | 36 ms |
| Modern urban | 63 ms | 35 ms |

One slow frame of 55 to 61 ms still occurs per drag. In a district of 300 buildings the drag stays at 90 ms p95 (93 before): the district's own frame takes that long.

### Visual check: windowed, scripted with synthetic mouse and keys
Run with `probe/scenario.sh <scratch> make`, then `reload`, and `roofs`. All checks in the last runs passed (`scenario_*.txt`).
- Seen: house, joined wing, detached garage, recessed entry and rooftop setback, each drawn and then adjusted. Off the lot, only the garage is marked and Build is refused. Built at the shown price, undone and redone exactly, saved, loaded in a new process, garage reopened and changed, undone.
- Seen: steeper roof, wider overhang, courtyard, tower on a roof.
- Found and fixed this way: a setback started 0.3 m from the edge left a 1 m strip of storey in front; the cut tool reached through a building standing in front.

### Interface examples
```gdscript
session.request_action(&"add_accessory", {"value": &"garage"})
session.carve(Rect2(4, 4, 6, 6), 0, 2)                      # courtyard, two storeys
CommandStack.commit(BuildingProperty.command(request))      # house and garage, one undo
```
Everything else is in `BM3.1.interface.md`.

### Contract requests
None. CR-094 is used as BM3.5 published it.

### Not run
- `"$(bash scripts/godot.sh)" --path . -- --dev` by hand: nobody was at the PC. The scripted runs start the real `Main.tscn` instead.
- Windowed by me: moving or copying a property, demolition. Headless tests only. Copies, twin and groups are now covered by the gate's probe.
- Combined check with BM3.5: not done together. BM3.3 reported its own windowed run of the detached buildings.

### Known gaps
1. The floor of a closed courtyard still counts in the slab and the price.
2. There is no garage door detail; a new garage gets the family's normal door and windows.
3. While a detached building is drawn, the card shows no price.
4. Lot trees can stand inside the preview of a new part.
5. HUD (BM3.3): when a building is blocked, the reason shows twice, and the cross on an unselected building button is white on pale.
6. Fine-tuning a building on a lot with several asks to apply or undo changes first.
7. `BuildingProperty` repeats the placer's short road query, because my grant for `BuildingPlacer.gd` did not cover making it public.
