# BC6 — Wave 6 windowed player-workflow replay: final

- **Status: PASS.**
- Date: 2026-12-10 23:15 CST.
- Worktree: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`), pinned Godot `4.8-beta3` from `scripts/godot.sh`.
- Window: 1280 x 720. The project canvas is 1600 x 900, stretched at 0.8; both processes assert this.
- Writes: `shots/bc6_review/**`, `agent-runs/building-creator/wave-6/BC6.final-evidence/**`, this report and `.done`. No production or Git writes.
- Gate: `agent-runs/building-creator/wave-6/BC6.1.live-repair.done` = **PASS**, written 2026-12-10 22:54:25 (`gate.pass.log`; the earlier missing-gate probe is kept as `gate.precheck.log`).

## 1. Result

| Process | Exit | Result |
|---|---|---|
| Journey replay | **0** | `BC6R RESULT checks=275 failures=0` |
| Fresh-process recovery | **0** | `BC6RR RESULT checks=39 failures=0` |

Neither log has a `SCRIPT ERROR`. The final district holds 2 lots and 5 buildings, the undo stack is 0, and funds are 267,137,431 cents. The recovery process reused the journey process's APPDATA, so it is a real fresh-process reload of the same save.

## 2. Commands

```bash
cd /d/projects/Blockscape-creator
ISO=/tmp/bc6-final-run11-1796966075-417
export APPDATA="$(cygpath -w "$ISO/appdata")"
timeout 300 "$(bash scripts/godot.sh)" --path . --resolution 1280x720 --position 40,40 \
  res://shots/bc6_review/probe_final.tscn            # exit 0
timeout 180 "$(bash scripts/godot.sh)" --path . --resolution 1280x720 --position 40,40 \
  res://shots/bc6_review/probe_final_recover.tscn    # exit 0
```

The exact APPDATA path is the first line of `BC6.final-evidence/journey.log`.

## 3. Source pin, gate and drift

The gate said PASS at 22:54:25. Three producers moved after that and before the final run; the run at **23:14–23:15** used the versions below. All 16 pinned files were hashed immediately before and after the run and were **identical** (`producer.final.sha256.txt`).

| File | SHA-256 (first 8) | Note |
|---|---|---|
| `systems/building_editor/BuildingStudio.gd` | `48408d1c` | written 22:46:47 |
| `systems/building_editor/StudioLotContext.gd` | `5c5e681f` | new file, written 23:00:53 |
| `systems/building_editor/BuildingRoot.gd` | `c384222a` | unchanged from the review |
| `systems/building_editor/PlaceBuildingTool.gd` | `23749b73` | written 23:10:04 |
| `systems/building_editor/ApplyLotEditCommand.gd` | `d9b9ce55` | unchanged |
| `systems/building_editor/LiveLotQuote.gd` | `c55613e7` | unchanged |
| `systems/building_editor/BuildingPlacer.gd` | `b040a057` | unchanged |
| `systems/building_editor/BuildingRegistry.gd` | `d58fa3bd` | unchanged |
| `systems/building_editor/BlueprintLibrary.gd` | `bec527be` | unchanged |
| `systems/zoning/ParcelRoot.gd` | `b7ac5f33` | unchanged |
| `ui/building_creator/building_creator_hud.gd` | `7d0736ad` | written 23:00:53 |
| `ui/building_creator/creator_live_block.gd` | `09df9927` | unchanged from the review |
| `ui/building_creator/creator_templates_panel.gd` | `163eed08` | unchanged from the review |
| `ui/inspector/inspector_card.gd` | `a80b377d` | unchanged from the review |
| `ui/building_pool/building_pool_host.gd` | `e38dc628` | unchanged from the review |
| `ui/building_pool/building_pool_panel.gd` | `362f013e` | unchanged from the review |

The gate is the prerequisite; the final run on this pinned tree is the certification, because the gate predates the 23:00:53 and 23:10:04 writes. `source-drift.txt` records the gate hash/time, the review-manifest comparison, the live-lot additions and the mtimes. The full hashes are in `producer.final.sha256.txt`.

## 4. Journeys exercised at 1280 x 720

| # | Journey | Result |
|---|---|---|
| 1 | Build mode and two lots from the Lots tile, Residential then Commercial from the visible Zone select | PASS |
| 2 | Blank Studio: draw a 10 x 8 shell, Save to Library, pick it from Templates, Save & Place on lot P | PASS |
| 3 | Protected building through the Inspector: live revision, apply, one undo, exact shell and charge restored | PASS |
| 4 | Live wall paint: select the block at its wall, choose a material swatch, click the face, commit, apply, Undo/Redo | PASS |
| 5 | Boundary growth plus move on the protected building: one staged quote, one undo entry | PASS |
| 6 | Empty commercial lot: stock Corner Store, `var_store_brick_custom`, `cw_store_metal`, user fork, apply | PASS |
| 7 | User-fork variant and colorway on the placed store: after apply, immediate reopen, after reload, fresh process | PASS |
| 8 | Target-lot revision change before Apply: displayed quote updates, review, confirm, one apply | PASS |
| 9 | Escape while dirty, Keep editing, Discard; no city change | PASS |
| 10 | Camera, tool and clock restoration after every live session | PASS |
| 11 | Save and reference recovery: three stock ids, user fork, fresh process | PASS |

## 5. Finish leg — real wall selection, valid material control, commit and Undo

The live protected shell first selected the real block at its wall, then used the material control, then clicked the face:

- Wall selection: `pick = {kind: handle, id: block_1, handle: 4, distance: 0.15}`; the selection became `{kind: block, id: block_1, story_id: story_1}`. The Studio has no separate selectable face entity before a finish tool is active; the block handle is the real wall selection, and the face itself is picked by the paint click.
- Finishes tab: the strip starts with **0** swatches while a structure tool is active (logged: `finishes strip before a finish tool: 0`). Pressing the real material tile `stucco_fine` armed the finish tool and the strip then showed **11** swatches.
- Pressed `stucco_coarse`; the session's tool became `stucco_coarse` (the valid paint control).
- One live-view click 0.6 m outside the north face (the tool's face reach is 1.2 m) committed exactly one record:
  `{paint_id: paint_3, slot: wall_field, finish_id: stucco_coarse, scope: face, anchor: {source: block_1, t: 0.525, offset_m: 5.25}, face: outward}`.
- Apply charged the revision and added one district undo entry; drafting spent nothing before it. The applied shell carried `stucco_coarse`.
- One Undo removed the painted finish and restored the exact shell and charge. Redo carried the finish back in the same undo entry; the next Undo returned the baseline.

Checks that passed: `the paint record names stucco_coarse at scope face`, `the applied building carries the chosen finish stucco_coarse`, `one Undo removed the painted finish from the shell`, `Redo carried the finish back in the same undo entry`.

Note: an earlier iteration clicked exactly at the wall base and the paint refused with `Point at a wall face on the active story.` The final click is just outside the face, inside the paint reach; the selected block, the swatch and the commit are all real. The refusal at the base is recorded in `iterations/journey.run7.log`.

## 6. User-fork variant and colorway retention

The saved user fork is `bp_g`, template `tmpl_4`, elevation `var_store_brick_custom`, colorway `cw_store_metal`. All of these passed:

- After Apply: the placed store retained its elevation, colorway and template handle.
- Immediate reopen: `tmpl_4`, `var_store_brick_custom`, `cw_store_metal`; the reopened shell record carries both ids.
- Same-process reload: the placed store's record keeps `var_store_brick_custom` / `cw_store_metal`.
- Fresh process: `the fresh-process placed store keeps its elevation: var_store_brick_custom` and `... colorway: cw_store_metal`.

## 7. Target-lot revision change before Apply

In a live revision on the built store, the painted face quote was a real quote (`noop=false`, status `Ready to apply`). The target lot then moved under it through `ParcelManager.touch(parcel_2)`, with no player input:

- Before any press, the live block showed `Quote is stale: the lot changed since this quote` and the primary read `Review the quote`.
- Pressing it was refused with the toast `The lot changed. Review the new quote, then apply again.`; the refreshed revision `40435498` was displayed and the primary became `Confirm new price`. The press wrote **no** city change: no building added, no undo entry, funds unchanged.
- Pressing `Confirm new price` added **no** building and exactly **one** undo entry; the session closed. No earlier city write happened.

Checks that passed: `the displayed quote names the target-lot change before the player applies`, `the Apply control reflects the changed quote before a press`, `the review press wrote no city change`, `the revision edit added no building`, `the revision edit is one undo entry`, `the player can review the target-lot change and still apply`.

## 8. Save and reference recovery

The save slot `bc6final` references `bp_1`, `bp_g`, `stock_corner_storefront`, `stock_terrace_porch` and `stock_highstreet_tower`. The fresh process:

- Loaded the slot (exit 0) with 2 lots and 5 buildings.
- Found the exact three stock ids, each with a live shell and a non-empty template stamp.
- Resolved `tmpl_corner_storefront`, `tmpl_terrace_porch` and `tmpl_highstreet_tower`.
- Listed and reopened the user fork, reusing the same funds (267,137,431 cents).
- Reopened the placed store live with `var_store_brick_custom` / `cw_store_metal`.

## 9. Other checks

Build/Lots/Zone, the blank Studio save/pick/Save & Place, the protected Inspector revision, boundary plus move as one undo entry, Escape and Discard, camera/tool/clock restoration, and the user-template pick all passed in the same 275-check run.

## 10. Evidence

`agent-runs/building-creator/wave-6/BC6.final-evidence/`:

- 16 screenshots at 1280 x 720: `01.build-lots` through `15.fresh-recovery`, including `04.live-wall-paint`, `09.revision-change-before-apply`, `09b.revision-price-confirm`, `10.store-applied` and `15.fresh-recovery`.
- `journey.log` (`BC6R RESULT checks=275 failures=0`), `recover.log` (`BC6RR RESULT checks=39 failures=0`).
- `gate.pass.log` (the gate file, its mtime and hash), `gate.precheck.log` (the earlier missing-gate probe).
- `source-drift.txt`, `parse.log`, `boot.log`, `producer.final.sha256.txt` (16 full hashes).
- `iterations/`: ten probe-development runs, `journey.run1..run10.log` / `recover.run1..run10.log`. The final run is `journey.log` / `recover.log`.

Probes: `shots/bc6_review/probe_final.gd` and `.tscn`, `probe_final_recover.gd` and `.tscn`. Each parses with exit 0; the project parse is 352 scripts, 0 failures.

## 11. Limits

- The replay uses real visible controls and the production callbacks. Esc is sent with `Input.parse_input_event` and world gestures use `InputEvent`s at canvas coordinates, as in the previous review.
- The finish click is 0.6 m outside the wall face. A click exactly at the wall base was refused in an earlier iteration; that is recorded, not hidden.
- The gate precedes the 23:00:53 and 23:10:04 writes; the final run on the pinned 16-file tree is the certification, not the gate log alone.
- The applied store's inspector in `09b` and `15` shows the warning `Wall block_shop is missing, the detail is attached to the nearest slab edge.` No check fails on it; the store's elevation and colorway stay correct.
- No production or Git changes were made by this replay.
