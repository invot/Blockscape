# Wave 6 handoff (BM6.5)

Baseline: tag `build-mode-wave-6-start`; the manager's opening gates passed. Earlier decisions stand. Contract v13 (CR-100, CR-101).

## Interfaces
| Provider | File | Consumer |
|---|---|---|
| BM6.5 | [BM6.5.interface.md](BM6.5.interface.md) (settled; **section 0 says who adapts**), `core/build_mode/bm6_5_c/LinkedEdit.gd`, `LinkRules.gd` | all |
| BM6.2 | [BM6.2.interface.md](BM6.2.interface.md): contacts, crossings, the path being drawn | BM6.1, BM6.3, BM6.4 |
| BM6.1 | [BM6.1.interface.md](BM6.1.interface.md): door kinds, window sets, builder actions | BM6.4 |
| BM6.3 | [BM6.3.interface.md](BM6.3.interface.md): fences, gates, scoped eraser | BM6.4 |

Until a provider has published, use the fixture in BM6.5.interface.md section 9 (revision 1). Test against the real provider before you finish.

## Decisions
1. A path is the only cause. Doors and gates are links, a layer over the original.
2. `custom` and `locked` are never changed by a path. A path that moves on gets a new gate, but only the **offer** of a new door.
3. One stroke = one command (`LinkedEdit.wrap`), one charge, one undo. Without links it stays a plain `RoadCommand`.
4. A locked door never refuses a path. Refusing a change to a locked link names the place and the remedy.
5. Links are never worked out on load or from a signal. Older saves open unchanged.
6. `CommandStack` now also refuses commit, undo and redo from a listener of its own signals.

## Extra paths (this wave only)
As in [MANAGER-NOTES.md](MANAGER-NOTES.md), plus:

| Task | Added path | Limit |
|---|---|---|
| BM6.2 | `systems/roads/RoadRoot.gd` | only the `CommandStack.commit(RemoveRoadCommand...)` line; the file has the user's lines |
| BM6.2 | `systems/roads/build_mode/bm5_1_r/` | `PathTool` commit and quote, `PathRibbons` calls of section 3 |
| BM6.1 | `systems/building_editor/BuildingRoot.gd` | registering `&"building_links"` |
| BM6.3 | `systems/interaction/InteractionRoot.gd` | registering the fence field and its tool |
| all | older tests of your own files | only where this wave changes what they assert; list them in your report |

## Gate status
**PASS** (2026-12-23, gate round 2). Round 1 failed because every edit checked all fences again. That and the seven smaller faults are repaired and tested again; details in [BM6.5.report.md](BM6.5.report.md). CR-100 and CR-101 are resolved, the contract is v13.

## For Wave 7
Contract is v13: `LinkedEdit`, `LinkRules`, keys `&"building_links"`, `&"fence_links"`, `&"fences"`, save section `fences`, key `links` in `blocks`.

Rules to keep:
- A path edit goes to the stack as `LinkedEdit.wrap(command)`. A new thing that follows a path becomes a provider like `&"building_links"`, not a listener.
- Nothing may commit, undo or redo from a listener of `command_committed`, `command_undone`, `command_redone` or `stack_changed`; the stack refuses it. No listener in the project does today.
- What an automatic link makes is a layer. Never write it into the plan or over the player's own part.
- For BM7.1: a porch, deck or stair in front of a linked door has to keep the door's row (`links` in the plan) and its steps or ramp (`BlockPlan.access_at()`). `LinkRules.is_usable()` refuses damaged rows; every key ending in `_m` in `value` must be a number.
- A listener of `stack_changed` runs after every command. Look only at what changed; `FenceField` shows how, with `ProtectionMap.planting_changed`.
- After any change to paths, fences or links run `BM6.5.evidence/probe/links.gd <seed> <steps>` and `life.gd 100`; both compare the whole world after every undo. `check()` prints `CHECK FAIL` but does not count: search the log for it. Then `recheck.gd <seed> <steps>` for fences and `preview.gd 1200` for the builder.
- `BlockBuilder` holds its last 8 preview meshes until it closes. They only keep the driver from freeing memory in a drag; never show one again.
- One windowed probe at a time. `TREE=<export of the last wave>` runs the same probe on the older game.

| Open item | Owner | Path to grant |
|---|---|---|
| **Visible people do not walk on paths**; they move in straight lines | the follow-up of BM6.2 (lane R), as planned in `wave-7/MANAGER-NOTES.md` | `systems/sim/tier_b/CrowdProjection.gd`, `CrowdRenderer.gd` for drawing |
| **Paving tears on a cliff** dug with River or Lake: one height for each piece | BM7.2 (lane A) | `assets/build-mode/paths/path_kit.gd` |
| A sidewalk raised after the path was laid still gets a steep ramp; only drawing refuses | next R task | `PathRibbons.gd` |
| A footpath from before Wave 5 gets several path ids when it is crossed, so its gates and doors are counted apart | next R task | `RoadCommand.gd` |
| A fence across a lot's automatic entrance path stays closed: that path is garden decoration, not a path | next I task, needs a decision | `LotGardens.gd`, `FenceField.gd` |
| "Add dormer" is not shown while a part has no style; the builder has no "Show" for a link | BM7.3 (lane H) | `ui/block_builder/block_builder_hud.gd` |
| Fence strokes and old footpaths show no tags for the gates they get | BM7.3 (lane H) | `ui/build_mode/bm6_4_h/` |
| Loading 300 houses takes 13 to 14 s, 200 took 10 to 13.5 s before; not from this wave | BM11.2 | `core/SaveService.gd` providers |
| Releasing a path in a district of 300 houses takes 34 ms, then one frame of 56 to 69 ms. The first path after the district is made takes 119 to 159 ms once; Wave 5 did the same (`first.gd`) | BM11.2 | `PathRibbons`, `RoadRefresh` |
| A fence row whose `line` is a list with text in it stops loading the fences after it. Only a file changed by hand has that | next I task | `FenceField.gd` line 773 |
| The player's own `autosave.res` (checked as a copy) is refused, "Lot parcel_1 needs a single enclosing community."; the same in Waves 0 and 5 | user or manager to decide | `core/SaveService.gd` |

**The user's own files, not part of the wave:** the list in [MANAGER-NOTES.md](MANAGER-NOTES.md). All added lines of the three backup patches (198, 104, 124) are in the tree, and the seven whole files equal the backup copy. `docs/road-building/` is new and was still being edited during this gate; no task of the wave owns it. Leave it out of the wave's commit.
