# Wave 2 handoff (BM2.1)

Baseline: tag `build-mode-wave-2-start`; the manager's opening gates passed.
Decisions of the Wave 0 and Wave 1 handoffs stand. Only additions are listed here.

## Interfaces
| Provider | File | Consumer |
|---|---|---|
| BM2.1 | [BM2.1.interface.md](BM2.1.interface.md): versions, seeds, `overrides`, `next_id` (settled) | BM2.2 |
| BM2.3 | `BM2.3.interface.md`: style and material ids | BM2.2, BM2.4 |
| BM2.2 | `BM2.2.interface.md`: style snapshot, actions | BM2.4 |

## Decisions
1. Old designs, drafts and standing buildings keep their look. New architecture appears on new plans, or after the player's Shuffle or choice of a family.
2. The ten families are a new optional key `family`. The five old `style` ids stay valid.
3. **Old saves without a community stay refused and untouched.** No repair is offered: the game cannot know the community the player would draw. BM2.1 makes sure a later autosave or save cannot overwrite such a file.
4. Contract requests go in your report; BM2.1 enters them at the final gate.

## Extra paths (this wave only)
| Task | Added path | Limit |
|---|---|---|
| BM2.2 | `systems/building_editor/BuildingStudio.gd` | R2, R4 |
| BM2.2 | `systems/building_editor/BlueprintLibrary.gd`, `StockBlueprints.gd`, `StockArchitecture.gd`, `BuildingShellBuilder.gd`, `BuildingRoot.gd` (same folder) | the three creator designs; draft state; drawing |
| BM2.2 | `systems/building_editor/build_mode/bm1_2_b/` | draft state when the work equals what stands |
| BM2.2 | `assets/blueprints/creator/` | block versions of the three designs only; keep the old files' authored records |
| BM2.2, BM2.4 | older tests of your own files | only where this wave's decisions change what they assert; list each in your report |

## Gate status
**PASS, 2026-12-22**, second round. Evidence: [BM2.1.report.md](BM2.1.report.md).

## For Wave 3
Contract is v9 (CR-093 done). Interfaces: the three `BM2.*.interface.md` files.

Decisions to keep:
- Old buildings (`gen` 0) keep the Wave 1 look and rules until Shuffle or a choice of family. That includes a shopfront-only one without a drawn door.
- A `gen` 1 building with a ground floor always has a door. Read it from the compiled floor, not from `faces`.
- A ground floor cannot be removed from under upper parts. Detached buildings (CR-094) need their own rule.
- Unknown plan keys are kept, so new optional keys need no version change.

| Open item | Owner | Path to grant |
|---|---|---|
| `Shift` does not release the snap in the lot, prop, road and building tools | BM3.2 | those tool files |
| Focus loss during a Bulldoze drag keeps what was removed | BM3.2 (tracker: BM6.3) | `DemolishTool.gd` |
| Cancelling a placement keeps the turned angle | BM3.2 (tracker: BM3.1) | `PlaceBuildingTool.gd` |
| CR-094, detached buildings of a lot | BM3.1 | `BuildingRegistry.gd`, `DemolishBuildingCommand.gd`, `RelocateBuildingCommand.gd`, `features/runtime/` |
| Dragging a 6-floor building costs 29 to 37 ms p95 (BM2.2), more above | BM3.1 watch, BM11.2 fix | none |
| Six road maps have no mipmaps and may shimmer; not measured | next road art task | `assets/generated/roads/*.png.import` |
| Exit prints a "Static variable" error from `PreviewPipeline.gd:244` | manager to assign | that file |
| Known gaps of imported shells and templates | BM2.2.report.md, "Known gaps" | none |
| Zoom and orbit pivot switches exist only in the builder toolbar | next H task | `ui/flyout/flyout_content.gd` |
| `skills/11` section 8 lists the old mode order | next C task | `skills/11` |
