# BM2.1 report: stable generation and old saves (integrator)

Status: finished. **Final gate: PASS** (2026-12-22, second round). The first round failed on five defects; all are repaired, see "Second round".
Revision: `main` at `86f7980` (tag `build-mode-wave-2-start`) plus uncommitted wave work.

## Files
| File | Change |
|---|---|
| `core/build_mode/bm2_1_c/BuildDetail.gd` | new: rolls, slots, anchors, row checks, part numbering (static, no state) |
| `core/SaveService.gd` | a save this build refuses is moved to a free slot before anything is written over it |
| `tests/test_bm2_1_c.gd` | new, with a plan stored by the Wave 1 code as fixture |
| `BM2.1.interface.md`, `WAVE-HANDOFF.md` | rules, decisions, path grants |

`docs/CONTRACT-REQUESTS.md`: CR-093 moved to Resolved. `skills/01-architecture-contracts.md`: v9.

`core/ids.gd` needed no change.

## Decisions
- Old plans keep their look (`gen` absent = 0). Nothing is upgraded on load. Only Shuffle or choosing a family moves a plan to the new rules.
- `overrides` row shape, `next_id` and unknown keys: interface sections 1, 4 and 5.
- Old saves without a community stay refused; no repair. Found on the way: after a refused load the game opens a new sandbox in the same autosave slot, so the next autosave would have replaced the player's old district. It now moves to its own slot first, with a notice.

## Observed
| Check | Result |
|---|---|
| Wave 1 plan read and written twice | identical |
| Its drawing and price against values taken from the Wave 1 builder | identical (mesh digest, 41,088,500 cents) |
| Stored Wave 1 draft resumed from disk | same plan, same selection |
| Stored keys, cells and faces in reversed order | same drawing |
| Ids used by thumbnails, drawing, trials, an edit and undo | none |
| Mesh digest and rolls in two separate engine runs | equal; pinned in the test |
| Save over a refused file | old bytes intact in a free slot |

## Commands (phase 1; the gate runs are below)
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 (607 scripts) |
| `bash scripts/test.sh bm2_1_c` | 0 (223 assertions) |
| `bash scripts/test.sh architecture` | 0 |
| `bash scripts/test.sh` | 1: 67,454 assertions, 1 failure, in unfinished sibling work (BM2.3 has not yet written its rows in `assets/CREDITS.md`). Rerun at the gate |
| Windowed check | see Final gate |

## Final gate, first round (FAIL)

### Defects
Repeat 1 to 4 with `bash agent-runs/build-mode/wave-2/BM2.1.evidence/run.sh <scratch dir> defects`; every line must say pass (10 of 18 failed in this round; `defects.log` now holds the second round).

1. **BM2.2, blocks. A building can lose its only door.** `BlockPlan.auto_door()` / `detail_at()`.
   - a. Any hand-set or locked ground `shop` face counts as the entrance, but no shopfront draws a door. Locking one shop window of an untouched Commercial or Modern urban house removes the door, as does choosing Shop beside the door in any family.
   - b. Terrace porch made 2.5 or 3 m narrower: the door's row goes dormant, and the bay picked instead keeps its hand-set window.
   - Expected: with a ground floor there is always a `door` opening. Old plans (`gen` 0) keep their look.
2. **BM2.2, blocks. Build is refused after Restore automatic.** `BlockPlan.opening_at()`, `BlockChoices.rows_in()`. A leftover imported `size` row is applied to whatever opening is there now. Terrace porch or corner storefront, add a wing at the right front, Restore automatic: the door gets a window's size and sill, the wall is invalid, and the message says "Add a block first."
   - Expected: `size` applies only to the opening it was imported with and goes when `detail` is restored; a door has sill 0; the message names the real cause (`BlockSession.gd:337`).
3. **BM2.2, blocks. Hand-set windows of an old design jump.** Shuffle (building), or a family for one part, raises `gen` and so changes the wall grid, but only the touched part's old faces are converted first. With walls 0.25 m apart a round window moved from x 6.63 to 4.00. Undo is exact.
   - Expected: before `gen` rises, `convert_faces` runs for every part. Related: a family for one part also re-rolls some automatic details of the others (4 of 54 faces in the fixture); keep them or tell the player.
4. **BM2.2, minor, older than this wave.** `BlockSession.gd:699` gives a tower beside 20 storeys 21 floors; loading clamps to 20, so redo and reload differ. Expected: clamp when adding.
5. **BM2.3, needs a grant. Brick, siding and panel shimmer at district distance.** `assets/materials/building_creator/textures/{brick,siding,panel}_{albedo,normal,roughness}.png.import` have `mipmaps/generate=false`. Expected: true, then reimport; look again at close range and check the older buildings that share them. Picture: `mipmaps_90m.jpg` (left as shipped, right with mipmaps).

   | Mean flicker, 0-255, camera creeping sideways | 40 m | 90 m | 180 m |
   |---|---|---|---|
   | brick, as shipped / with mipmaps | 37.6 / 4.9 | 37.1 / 1.8 | 36.6 / 0.7 |
   | siding | 39.1 / 17.3 | 38.2 / 3.8 | 37.9 / 0.8 |
   | panel | 9.2 / 4.5 | 8.2 / 2.5 | 8.8 / 1.1 |
   | shake (BM2.3's own, has mipmaps) | 13.3 / 12.4 | 5.0 / 4.6 | 1.7 / 1.5 |

### Commands
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh bm2_1_c` | 0 (225 assertions; the PENDING return is gone) |
| `bash scripts/test.sh architecture` | 0 (983 assertions) |
| `bash scripts/test.sh` | 0 (73,449 assertions). It started after the last code edit; only documents and evidence changed since |

The green suite does not cover defects 1 to 4.

### Observed in the window (scripted mouse and keys)
| Check | Result |
|---|---|
| Ten families, small, medium and tall (1, 2, 6 floors), 6 % slope | 30 of 30 built, each standing exactly as previewed; 30 of 30 equal after save and load |
| Entrances and foundations, ten families, also on a 12 % slope | looked at: each has a door, and no gap under the walls was seen (`contact_sheet.jpg`). Lots are graded flat to about 0.17 m, so nothing steeper was under a house. Industrial and civic tall are partly hidden in their pictures |
| Locked round window | survives three shuffles, a family change and +2 m; undo and redo across the family change exact |
| Three creator designs on a zone that allows them, +2 m and one floor | reshaped, applied and undone with the authored record back |
| Title-screen builder | family by click, box drawn by mouse joins the house, saved to My designs |
| 150 % UI scale | right panel stays inside the view and scrolls on all tabs |
| Fuzz, 120 runs, 1,680 actions (headless) | undo exact, prices equal after reload, no locked row lost; its failures are defects 1, 2 and 4 |

### Limits
- A pre-Wave-2 building was reopened headless only (look, price, draft: identical). In the window: NOT RUN by me; BM2.4 has a picture of one.
- `StyledRoofs`, `ShellImport`, `style_panel.gd` and the HUD diff were checked by behaviour and pictures, not read line by line.
- Flicker was measured on a flat test wall, not in a full district.
- Refused old saves were tested with a made-up file, not the player's.
- Drag cost was not measured again (BM2.2: p95 33 to 41 ms at 6 floors).
- Two full suites are used up. The rerun after the fixes needs a fresh one.

Every changed path lies inside a write scope or a grant. Contract requests: none from any task.

## Second round (PASS)

| Check | Result |
|---|---|
| The 18 defect checks | 18 pass |
| Every ground wall set to one of seven details, chosen or locked, ten families, three sizes, then shuffle, family, restore | 1,680 cases: always a valid plan and a door a person fits through |
| Creator designs resized, extended, restored, re-chosen (round window, then door, on the imported bay) | 360 cases valid |
| Hand-set windows of 150 random old designs under six actions | 900 cases: none left its place, undo exact |
| Fuzz, new seeds, 200 runs, 2,800 actions, now with shopfronts, doors and balconies | nothing wrong except 3 steps of one `gen` 0 shopfront building without a door (judged below) |
| Six repaired entrances in the window | each has a visible door (`repairs.jpg`) |
| Removing a ground floor from under an upper part, Delete key and button | refused; the status panel says "Check: The building needs something on the ground floor."; no undo step is used. A pulled dot and Ctrl+Z still work after it |
| Wave 1 building in the window: built, saved, loaded, opened, closed, widened by 1 m, applied, undone | stored plan and drawing identical to Wave 1; a resize keeps the old rules; undo exact. The plan was stored by Wave 1 code, the save file was written by today's |

| Flicker at 90 m | first round | now |
|---|---|---|
| brick | 37.1 | 1.8 |
| siding | 38.2 | 3.7 |
| panel | 8.2 | 2.5 |

**Missing door on `gen` 0: accepted.** A shopfront-only building kept on the Wave 1 rules may show no door. It is the look the player already had, and decision 1 of the handoff keeps it. None of the 27 shipped designs is affected. The building stays valid; it only gets no garden path from a door. Choosing Door on a wall, Shuffle or a family adds one.

| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh bm2_1_c` | 0 (225 assertions) |
| `bash scripts/test.sh architecture` | 0 (983 assertions) |
| `run.sh <dir> defects`, `variations`, `again`, `shimmer` | 0, no failed check |
| Full suite | NOT RUN by me this round (no game code changed by me). BM2.2 reports 73,729 assertions green on the final code; the manager runs one more |

Not repeated: the ten families in three sizes on a slope, title screen and 150 % scale, all seen before the repairs. BM2.2 reports its own pictures unchanged except for the mipmaps.
