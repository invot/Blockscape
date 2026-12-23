# Wave 1 handoff (BM1.1)

Baseline: tag `build-mode-wave-1-start` (`69cb682`); the manager's opening gates all exited 0.
**The decisions are in [wave-0/WAVE-HANDOFF.md](../wave-0/WAVE-HANDOFF.md) section 1** (drafts, history, gesture table, focus loss, finding owners, extra paths). They stand unchanged. Only additions are listed here.

## Interfaces
| Provider | File | Consumer |
|---|---|---|
| BM1.1 | [BM1.1.interface.md](BM1.1.interface.md): `&"build_drafts"`, `GameState.district_uid` (settled) | BM1.2 |
| BM1.3 | `BM1.3.interface.md`: gesture cancel (CR-092), camera | BM1.2, BM1.4 |
| BM1.2 | `BM1.2.interface.md`: session snapshot keys for the HUD | BM1.4 |

## New decisions
1. `put`, `fetch`, `discard` and `list` take an optional trailing `scope`. The builder holds the scope it opened with, so a late write cannot land in another district.
2. A new district id is made in `GameState.set_scenario`. `Main.gd`, `LaunchOptions.gd` and `TitleScreen.gd` needed no code for that. `Main.gd` closes Build when a load brings another district; `TitleScreen.gd` offers work from districts that are gone.
3. Extra path for BM1.1: `tests/run_tests.gd` (lane C's own file), one line that gives test runs their own draft folder.
4. BM1.2 calls `discard` in `BuildingRoot`, after `CommandStack.commit` returned true, or for the player's explicit discard. Never on a refused Apply.
5. Contract requests go in your report; BM1.1 enters them at the final gate.

## Grant added during the wave
Older tests that simulate a drag without `button_mask` now meet the CR-092 backstop. A real mouse always sends the mask, so the test is wrong, not the backstop. The owner of the surface corrects the event in the test and changes no assertion:

| Task | Added path |
|---|---|
| BM1.4 | `tests/test_hud_binding.gd` (`test_minimap_drag_pans_the_camera`), `tests/test_ux24_minimap.gd` (`test_click_moves_the_camera_and_outside_events_are_ignored`) |
| BM1.3, BM1.2 | the same correction only, in any older test of their own camera, controller or builder |

# For Wave 2

Wave 1 is accepted: [BM1.1.report.md](BM1.1.report.md). Player wording is in `CONTROLS.md`, rules in `skills/11` sections 2, 3 and 8, contracts in `skills/01` v8.

## Interfaces that now exist
| What | Where |
|---|---|
| Drafts, `GameState.district_uid`, digest | [BM1.1.interface.md](BM1.1.interface.md) |
| Builder snapshot keys, `gesture_changed`, `message_level`, "Unfinished" shelf | [BM1.2.interface.md](BM1.2.interface.md) |
| Gesture cancel, pivots, `frame_working_area`, `set_working_area` | [BM1.3.interface.md](BM1.3.interface.md) |
| Roof / Exterior / Finish tabs, `show_tab()` | `ui/block_builder/block_builder_hud.gd`, [BM1.4.report.md](BM1.4.report.md) |

## Decisions Wave 2 must keep
1. **Drafts hold `BlockPlan.to_dict()`.** A plan format change must still read Wave 1 plans, or players' unfinished work cannot be opened. Test one stored Wave 1 draft (BM2.1, BM2.2).
2. **A draft is stale when `instance.blueprint.to_dict()` changes.** If BM2.1 or BM2.2 upgrades old blueprints on load, every draft on those buildings goes to "Unfinished" once. Prefer upgrades that leave `to_dict()` alone until the player edits.
3. **Unknown plan keys (CR-093)** must survive `BlockPlan.from_dict`. The draft payload already keeps its own.
4. **New edits** go through `begin_stroke` / `end_stroke` or `commit_trial`, so one gesture stays one step and cancel works. New sliders and pickers in the HUD do the same (BM2.4).
5. Shells with `authoring` are never replaced by blocks. Three creator stock designs (corner storefront, high-street tower, terrace porch) are affected; BM2.2 may give them block versions.

## Open items
| Item | Owner |
|---|---|
| Everything for BM2.1 and BM2.2 in the Wave 0 handoff, section 2, and "Old saves" in section 4 | BM2.1, BM2.2 |
| "Unfinished" designs have no delete button. `request_action(&"discard_draft", {"value": id})` works | BM2.4 |
| "Draft saved" and Discard still show when the work is back to what stands | BM2.2 (state), BM2.4 (label) |
| Parts 0.25 m apart share one grid line, so outline and wall can differ by that much | BM2.2 |
| `Shift` does not release the snap in the lot, prop, road and building tools | BM3.2; needs a grant for those tool files |
| Focus loss during a Bulldoze drag keeps what was already removed, as one undo step | BM3.2; needs `DemolishTool.gd` |
| Cancelling a placement keeps the turned angle | BM3.2; needs `PlaceBuildingTool.gd` |
| Zoom and orbit pivots can be switched only in the builder toolbar | next H task with `ui/flyout/flyout_content.gd` |
| `skills/11` section 8 lists modes 1 to 3 in another order than the game and `CONTROLS.md` | next C task |
| Script error at exit from `PreviewPipeline.gd:244` after a full suite | planner lane, low priority |
