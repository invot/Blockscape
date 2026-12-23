# BM3.2 (lane I): report

**Status: finished. Final full suite pending at the gate** (BM3.5 runs it on a quiet tree). My run 2 had 20 failures while BM3.1 was editing, see below.
Base revision: `007957d` plus the uncommitted wave 3 tree. Nothing committed.

## What the player gets
- A building is picked by the wall that is drawn, and a small prop from 250 m up.
- `Shift`+click and `Shift`+drag pick a group, outlined on the ground; `Del` removes it as one undo step, or not at all.
- `Ctrl`+drag copies a prop, a group of props or a building; one step, one charge. A house takes its garage along. A garage dropped on its own lot joins the same house.
- Relocate moves a house with its garage: a ghost for each, one step, one undo.
- Repeated props line up with neighbours, with a thin guide line.
- `Shift` frees the snap during a drag (lots, props, roads, buildings). Letting go moves nothing.
- Focus loss, right click or Esc during a bulldoze drag puts everything back: no undo step, no charge.
- Cancelling a placement restores the turned angle.

## Files
- Created: `systems/interaction/build_mode/bm3_2_i/` (`ScreenSnap`, `SnapGuides`, `HandlePick`, `DistrictPick`, `DistrictGroup`, `PropCopy`, `AbortGestureCommand`), `tests/test_bm3_2_i.gd`, `BM3.2.*` here.
- Edited: `InteractionController.gd`, `GhostPreview.gd`; under the grant `PlaceBuildingTool.gd`, `DemolishTool.gd`, `PropTool.gd`, `PropHandle.gd` (later grant), `ParcelTool.gd`, `RoadTool.gd`. `SelectTool.gd` and `MarqueeOverlay.gd` needed no change.
- Interface: `BM3.2.interface.md`. BM3.1 already uses `ScreenSnap`, `SnapGuides` and `HandlePick` in `BlockBuilder.gd`; lane I reads no builder events.

## Commands (real exit codes, each with its own APPDATA)
Final code (after `BuildingProperty` was wired in):

| Command | Exit | Result |
|---|---:|---|
| `scripts/check.sh` | 0 | 645 scripts, 0 parse failures |
| `scripts/test.sh bm3_2_i` | 0 | 192 assertions |
| `scripts/test.sh architecture` | 0 | 1022; exit 1 before BM3.1 fixed private access in `BuildingProperty.gd` |
| `scripts/test.sh bm` (all build mode files, one process) | 0 | 8799 |
| `scripts/test.sh interaction` | 0 | 334 |
| `scripts/test.sh p61` (uses props) | 0 | 5478 assertions, 0 failures |
| `scripts/test.sh ux12` (uses props) | 0 | 106 assertions, 0 failures |
| `scripts/test.sh ux14` (uses props) | 0 | 231 assertions, 0 failures |
| `scripts/test.sh bm1_3_i` | 0 | 184 |
| `scripts/test.sh zoning` | 0 | 312 |
| `scripts/test.sh road_math` | 0 | 1043 |
| `scripts/test.sh building_lot_fit` | 0 | 45 |
| `scripts/test.sh building_math` | 0 | 428 |
| `scripts/test.sh bc61` | 0 | 309 |
| `scripts/test.sh cp43` | 0 | 108 |
| `scripts/test.sh cp15` | 0 | 302 |
| `scripts/test.sh cp21` | 0 | 259 |
| `scripts/test.sh` (full, 2 of 2) | **1** | 75558 assertions, **20 failures**, see below |

There is no test file named for props; the files that use the prop classes were run instead.

Before `BuildingProperty` was wired in: `scripts/test.sh` (full, 1 of 2) exit 0, 75307 assertions, 0 failures.

**The red full run.** It started at 23:17:28; BM3.1 saved `BlockBuilder.gd` at 23:18:03. The log shows `Nonexistent function '_drop' in base 'Control (BlockBuilder)'` in `test_bm3_1_b.gd`: a new test against an older class. That test aborted before its cleanup. The failures: 1 architecture (since fixed by BM3.1), 2 `bm3_1_b`, 8 `bm3_2_i`, 4 `cp15`, 5 `cp21`. All of these files pass now in fresh processes. That the aborted test left its builder open over the later ones is the likely cause of the rest, not proven.

## Acceptance
| Point | Evidence |
|---|---|
| Zoomed out and close | tests at several elevations; probe picks a bin from 250 m |
| Overlapping surfaces | test: the tower's wall, not the house behind |
| Hidden rear handle | `HandlePick` tests (pure). Not observed in the builder window here; that is BM3.1's integration |
| Two adjacent alignments, deliberate gap | `ScreenSnap` tests |
| No jump when `Shift` goes up | tests; in the probe the preview moved 0.055 m for a 1 px pointer move |
| Moving across the panel | test through real root input: held over the panel, released there, lands at the last map point |
| Camera gestures | test and probe: middle-drag orbits while a copy is held |

Windowed: scripted run of `Main.tscn` with synthetic input, 0 failures (`BM3.2.evidence/probe.gd`, `probe.log`, 7 screenshots). The probe adds its own community, lots, houses and bins, and turns on infinite funds for the last part. A pick costs about 0.2 ms.

## Bugs found by testing, fixed here
- A lot drawn with `Shift` was previewed exactly but rounded to the grid on commit. It now goes through `ZoneCommand.fitted_row`.
- A held copy swallowed the camera's middle-drag.
- A prop's info card opened in mid-screen and took the next click. `PropHandle.get_inspect_anchor()` now places it at the prop (test, and probe with three bins in mid-screen).
- The guide line stayed on screen after Snap was switched off.

## Open
1. The info card (18 px right of and below the prop) still covers what lies there, so picking left to right in a tight row can hit the card. That is the HUD's layout, for the `ui/` owner.
2. When a copy or move has unaccepted warnings, `Y` accepts them as before. A copy dropped first is refused with that hint and has to be dragged again.

## Limits kept on purpose
- `DemolishTool.cancel()` outside a held drag keeps its old "one undo entry" behaviour; `tests/test_interaction.gd` pins it.
- Curve roads: `Shift` still bends and does not free the end point.
- A building placed on a lot has no snap to release.
- The bulldozer still picks by ground, not by the wall. A pitched roof above the eaves is not part of the pick shape.
- A group that holds a building cannot be copied as a group.

Contract requests: none filed. Optional: an action for "place a copy of this building"; the copy now calls the `building_placement` service duck-typed.
