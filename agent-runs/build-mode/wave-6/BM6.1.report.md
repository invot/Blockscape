## BM6.1 Adaptive openings and structural details: report

Revision: working tree on `main` at cae99c1 plus the uncommitted Wave 6 work. Nothing committed.

- Files created: `systems/building_editor/build_mode/bm6_1_b/` (`BuildingLinks`, `BuildingLinkService`, `LinkWorld`, `SessionLinks`, `WindowSets`, `OpeningChoices`, `OpeningMesher`, `RoofDormers`, each with `.uid`), `tests/test_bm6_1_b.gd(.uid)`, `BM6.1.interface.md`, `BM6.1.progress.md`, `BM6.1.evidence/`.
- Files edited: `blocks/` `BlockPlan`, `BlockSession`, `BlockBuilder`, `BlockLotSite`, `BlockMeshBuilder`; `BuildingRoot.gd` (only registering `&"building_links"`, WAVE-HANDOFF grant); rule 21 helper folder `bm2_2_b/` `BlockChoices`, `BlockStyles`, `StyledEntrances`, `StyledMesher`, `StyledRoofs`. No older test changed. `ExteriorAssembly`, `LiveLotQuote`, `ApplyLotEditCommand` and `features/` needed no change.
- Stored data: `links` in `blocks` is written only when rows exist. New `overrides` fields `join`, `dormer`, `entry` and detail id `garden_door` appear only when used.

### What it does
- A path that ends at a wall gets a single door, double doors from 2.0 m, arched doors from 3.0 m, and back again. The front door moves along its own wall; another wall gets a door of its own.
- Path lower than the floor: steps up to 1.5 m, a ramp on request up to 0.6 m. Deeper, too narrow or at a round tower: no door and an advisory with the remedy.
- Locked and custom doors never change. Over a hand-made part, or for a path from before links existed, there is only a suggestion.
- Two or three equal windows join, split, go down to the floor as garden doors and come back. Refusals say why (mismatched, locked, nothing to step out on upstairs). A dormer can be put on a slope.
- In the builder: automatic windows right behind a neighbour's wall or a lower gable roof are closed. A new house leaves out decor that would stand on paving, new decor there is refused. The design keeps its decor.
- Overhang posts, plinths on slopes and roof joins existed already; no change was needed there, and I did not test them anew.

### Interface example
`get_links(id)` -> `{id 1, kind "double", state "locked", sources ["path:path_1"], track "1:2:0", at_m 4.88, width_m 1.65, value {rise_m 0.0, access "level", from "center", off_m -0.12}, prior "window", issue {advisory, "The path no longer leads to this entrance."}, ...}`

### Commands (own scratch APPDATA each)
| Command | Exit |
|---|---|
| `scripts/check.sh` | 0 (715 scripts). Earlier runs failed on siblings' files being written at that moment |
| `scripts/test.sh bm6_1_b` | 0, 208 assertions |
| `scripts/test.sh bm6_` (all five tasks together, at the end) | 0, 13315 assertions |
| `block_`, `bm1_`, `bm2_`, `bm3_`, `bm4_`, `bm5_`, `building`, `bc` | 0 each. All but `bm1_` ran before my last small edits; the full suite covers them |
| `scripts/test.sh architecture` | 1: one failure, not mine: `systems/roads/build_mode/bm6_2_r/PathContacts.gd:96` uses the private `PathRibbons._widest`. Repeated at the end, still there |
| `scripts/test.sh` | 1: 86532 assertions, 1 failure, the same one. One run; only the harmless exit message as `SCRIPT ERROR` |

### Windowed check (scripted, synthetic mouse for the path stroke, own window)
`probe/walk.gd`: 35 of 35 checks pass (`walk.log.txt`). A path drawn through a fence to the house made a gate and a door; wider gave double doors; the locked door stayed when the path moved, and a new one was suggested; four times Ctrl+Z brought back buildings, roads, fences and money exactly. In the builder three windows were joined, lowered, applied and undone. Pictures 1 to 9.
- Scripted calls, not clicks: widening and moving the path (`RoadCommand`), the lock (`link_action`), join and lower (`request_action`).
- `7_joined.jpg` shows the street side, so the joined windows are seen only in `9_applied.jpg` and `sets_*.jpg`.
`probe/shapes.gd`: door shapes in six families, steps, ramp, sets, garden doors, dormer. Judged by eye: sound. The arch is hidden behind the porch on porched styles.

### Cost
Headless, house of 19 x 14 m, 3 storeys: preview about 2 ms while drawing (18 ms the first time a door changes), links after a builder step 6 to 8 ms. FPS in the window: NOT RUN.

### Extras from the manager
- `!is_inside_tree()` messages of `BlockBuilder`: gone from the `bm1_` log.
- Paving to a moved door before Apply: the builder already drew it; I only stopped it where the player's own path leads to the door. NOT RUN in a window.
- `RelocateBuildingCommand`: see repair round 1.

### Contract requests
None beyond CR-100. (BM6.2 has since fixed `PathContacts.gd:96`.)

### Open risks
- A door stays inside its wall bay, so it can sit off the path's middle where the path meets a bay line (0.19 m in the test).
- Closed windows follow only builder steps on that building, not a neighbour built later.
- Several buildings open on one lot: links are worked out for the active one only; not covered by a test.
- A lock or variant clicked in the inspector goes through the full lot check, so a house that breaks today's lot rules refuses it with the reason.

## Repair round 1
Files edited: `bm6_1_b/` `BuildingLinks`, `LinkWorld`, `SessionLinks`; `ApplyLotEditCommand.gd`; `RelocateBuildingCommand.gd`; `blocks/BlockBuilder.gd`; `bm2_2_b/StyledMesher.gd` (rule 21); `tests/test_bm6_1_b.gd`. Stored data unchanged.

1. **Relocation (defect 3), fixed.** In the same step, automatic doors whose path is not at the new place go and the original wall returns. Windows closed for an old neighbour open again. A path that still leads to the house keeps its door; other paths at the new place only suggest one. Custom and locked doors stay. Charge unchanged, undo and redo exact. Both move commands do it. `saves.gd relocate`: 0 faults, no link after the move.
2. **Drag p95 (defect 2), fixed.** The extra 7 ms was in none of the wave's script work; those parts took the same time on every step. It was in handing the mesh to the graphics card (1 ms, sometimes 8). Every step dropped the whole last preview mesh. My reading: the driver then gives back a block of graphics memory and has to fetch it again. Holding other graphics memory made the spikes vanish here and appear in the Wave 5 tree, so it depends on how full memory happens to be, not on a slow function. The builder now keeps the last 8 preview meshes until it closes. The mesh code for the preview is unchanged.
3. **Civic pilasters (defect 6), fixed.** None stands inside a joined set; all others stay (`civic_joined.jpg`).
4. **`print_of` error seen by BM6.4: it loaded the files during my edit.** Its run started at 16:26:55.1 and I wrote `BuildingLinks.gd` and `SessionLinks.gd` at 16:26:57.7, so it had the old one of the first and the new one of the second. Line 36 cannot meet a null object there: `Links` is a preloaded script. The check did find a real weakness on the same line: a damaged saved row without `kind` or `track` raised a script error. Guarded, with a test.

Each regression test was run with its fix taken out and failed: relocation (6 failures), meshes kept (2), pilasters (2), damaged rows (1).

Input to picture, p95 in ms, median of the rounds, Wave 5 tree and now alternating, no other Godot running:
| Scene | Wave 5 | Now | Rounds each |
|---|---|---|---|
| cottage | 14.6 | 14.8 | 12 |
| suburban | 18.1 | 17.9 | 3 |
| 6 floors | 34.5 | 35.8 | 3 |

With other sessions working both trees were slower and uneven (cottage 16.4 and 18.6, nine rounds each), and single rounds in either tree still showed a spike. The median step is 0.2 to 0.6 ms slower than in Wave 5.

| Command (after the repair) | Exit |
|---|---|
| `scripts/check.sh` | 0, 716 scripts |
| `scripts/test.sh bm6_1_b` | 0, 248 assertions |
| `scripts/test.sh architecture` | 0, 1126 assertions |
| `bm6_`, `bm1_` to `bm4_`, `block_`, `building`, `bc`, `ux14`, `hv` | 0 each |
| full `scripts/test.sh` | NOT RUN, left to the gate |

Windowed runs: `saves.gd relocate`, `ten.gd`, the drag probe (`BM6.1.evidence/probe/drag.gd`). The relocated house was judged by its checks and link list, not by eye.
