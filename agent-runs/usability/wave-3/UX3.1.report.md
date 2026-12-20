# UX3.1 — Getting-started checklist: report

Lane: H (+ `scenes/Main.gd` SANDBOX start mode) · Closes F5 · Result: PASS · Fix round 1: review `63b11664` issues fixed

## Files

Created:
- `ui/onboarding/start_checklist.gd` (+ `.uid`) — the pearl-glass checklist card, step state from world state, Show me signal, visibility/tips state, finished sentence + fade, tests' getters.
- `tests/test_ux31_onboarding.gd` (+ `.uid`) — 11 tests, 179 assertions: step ticks from world state (and not before), loaded save ticks at once, Show me goto/mode and a real active lane tool (real CommunityRoot, ParcelRoot, BuildingRoot, InteractionRoot, UtilityRoot), visibility/x/Hide for good/tips reset/restart, finished state stays hidden after ×, in a scenario and with tips off (plus × during the fade then a world signal), sandbox launch mode + `open_catalog_tab`, three-resolution region overlap + top-left overlay docking.

Edited (all in grant):
- `ui/HUDRoot.tscn` — mounts `StartChecklist` (`%StartChecklist`, hidden by default, `load_steps` 11 → 12).
- `ui/HUDRoot.gd` — docks the card, routes Show me (re-applies the goto after the tool action so a planner bind/unbind cannot leave the wrong column open), opens catalog tabs; no other HUD behaviour changed.
- `scenes/Main.gd` — SANDBOX branch only: `set_mode` now opens Build for a free-build sandbox (`GridManager.lot_size != Vector2.ZERO`) and Community otherwise, then asks the HUD to open Lots or Plan through `_open_sandbox_catalog`.
- `tests/test_hv11_regions.gd`, `tests/test_hv41_release.gd` — only the new checklist region assertions (dock, gap, above catalog, no overlaps).

Report artefacts: `agent-runs/usability/wave-3/UX3.1.report.md`, `UX3.1.done`, and 9 PNG screenshots (`UX3.1.*.png`).

## Behaviour

- Card: pearl-glass `GlassPanel`, flush left, docked under the view panel and under any visible top-left panel drawn by the ScenarioHud (sandbox guide / goals) or the bound planner HUD (`PlannerTips`). This keeps every row readable at all times; the dock follows panels as they show, grow, collapse or hide.
- Five steps with the exact texts:
  1. `Plan a community` — `Community > Plan` · Show me: `FlyoutContent.GOTO_PLAN` then `tool:community_planner`.
  2. `Draw lots` — `Community > Lots` · Show me: `FlyoutContent.GOTO_LOTS` then `tool:parcel`.
  3. `Place a building` — `Build > Buildings` · Show me: `FlyoutContent.GOTO_HOMES` then `tool:place_building:stock_cottage`.
  4. `Connect water and power` — `Select the building, then Connect` · Show me: `catalog:goto:community/services` then `tool:utility`.
  5. `Press play` — `Space · watch people move in` · Show me: unpauses the clock if paused.
- Progress comes only from world state: `WorldRead.community_count()`, `WorldRead.parcel_count()` (so lots placed from Build in free-build count), `WorldRead.building_count()`, any building's lot `get_parcel_status()` reporting power **and** water through `ServiceLocator &"utilities"`, and `GameClock` running with population > 0 (`max(GameState.population, sim.get_agent_count())` when a `&"sim"` service exists). A loaded world ticks at once.
- Tips state: shown in a sandbox only while `game/show_tips` is true, `start:done` is absent from `game/tips_seen` and the card is not hidden for this session with `×`. These rules gate the finished state too: when all steps are done the card shows `"You're set. Explore the other tools any time."`, adds `start:done` and fades after 6 s (0.4 s fade) only while those rules allow it to show. `×` hides it for the rest of the session, including during the 6 s finished pause, and a later world signal does not bring it back. A scenario never sees the card and never writes `start:done`, even with an all-done world. With `game/show_tips` false the card stays hidden even with an all-done world; turning tips back on shows the finished sentence and stores `start:done` then. `Hide for good` adds `start:done` at once. Settings > Accessibility > Show tips again clears `tips_seen` and brings the card back. Progress updates on world signals and a 0.25 s visible poll.
- Show me tooltips use plain player words: `Open Community > Plan and draw an area`, `Open Community > Lots and draw a lot`, `Open Build > Buildings and pick a building`, `Open Community > Services and add water and power`, `Start the clock`.
- Typed GDScript, no `ui/` → `systems/` imports (services are reached duck-typed via `ServiceLocator` and `WorldRead`).

## Interface handoffs

`ui/onboarding/start_checklist.gd` (`class_name StartChecklist extends GlassPanel`):
- `signal show_me_requested(step_id: StringName)`
- Constants: `CARD_WIDTH`, `STEP_PLAN`, `STEP_LOTS`, `STEP_BUILDING`, `STEP_UTILITIES`, `STEP_PRESS_PLAY`, `START_DONE := "start:done"`, `FINISHED_TEXT`, `FADE_DELAY_SECONDS := 6.0`, `FADE_SECONDS := 0.4`
- `static func step_for(step_id: StringName) -> Dictionary`
- `static func show_tips_enabled() -> bool`, `static func tips_seen() -> PackedStringArray`, `static func reset_session_memory() -> void`
- `func refresh() -> void`
- `func get_step_ids() -> Array[StringName]`, `func get_step_done() -> Array[bool]`, `func is_step_done(step_id: StringName) -> bool`, `func get_step_rows() -> Array[Dictionary]`
- `func get_show_me_button(step_id: StringName) -> Button`, `get_close_button() -> Button`, `get_hide_for_good_button() -> Button`, `hide_for_good_button_text() -> String`, `get_status_label() -> Label`
- `func is_finish_shown() -> bool`, `is_finished_fading() -> bool`, `is_finished_hidden() -> bool`, `get_finish_text() -> String`
- `func is_session_hidden() -> bool`, `should_show() -> bool`, `is_sandbox() -> bool`
- `func hide_for_session() -> void`, `hide_for_good() -> void`, `advance_time(delta: float) -> void`

`ui/HUDRoot.gd`:
- `func get_start_checklist() -> StartChecklist`
- `func open_catalog_tab(tab_id: StringName) -> bool` — selects a catalog column for the current mode (Plan/Lots); called duck-typed by `Main._open_sandbox_catalog(tab_id)`.

`scenes/Main.gd`:
- `func _open_sandbox_catalog(tab_id: StringName) -> void` (private helper, duck-typed to `HUDRoot.open_catalog_tab`; no-op without a HUD).

## Commands run (final state)

All from `/d/projects/Blockscape` with the probe files removed:

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | 553 scripts, 0 parse failures | 0 |
| `bash scripts/test.sh architecture` | 905 assertions, 0 failures | 0 |
| `bash scripts/test.sh ux31_onboarding` | 179 assertions, 0 failures (11 tests) | 0 |
| `bash scripts/test.sh hv11_regions` | 173 assertions, 0 failures | 0 |
| `bash scripts/test.sh hv41_release` | 1423 assertions, 0 failures | 0 |
| `bash scripts/test.sh ux32_zone_palette` (neighbour sanity, first pass) | 110 assertions, 0 failures | 0 |
| `bash scripts/test.sh ux33_scenario_brief` (neighbour sanity, first pass) | 93 assertions, 0 failures | 0 |

- Numbers above are from fix round 1. The five required commands were re-run after the fixes; `ux32_zone_palette` and `ux33_scenario_brief` were run in the first pass only and were not re-run in fix round 1.
- Full `bash scripts/test.sh` was **not** run, per the prompt (integrator runs it at wave close).
- Headless `hv11_regions` / `hv41_release` stderr shows the pre-existing "non-equal opposite anchors" warning because those tests assign `hud.size = viewport` on a full-anchor HUDRoot; no failures. `ux31_onboarding` stderr is clean.

## Fix round 1 (review `63b11664`)

1. `ui/onboarding/start_checklist.gd`: `refresh()` enters `_finished` and writes `start:done` only when `should_show()` allows the card (`is_sandbox()`, `show_tips_enabled()`, not `_session_hidden`, `start:done` absent). `_update_visibility()` uses `_finish_allowed()` (sandbox, tips on, not hidden for the session) so the finished card never forces itself visible in a scenario, with tips off or after `×`. `hide_for_session()` clears the finished/fade state and suppresses the card for the rest of the session, including during the 6 s pause and after later world signals. `is_finish_shown()` and the finished label follow the same rule.
2. `tests/test_ux31_onboarding.gd`: added 4 tests — × then all steps done stays hidden (and no `start:done`), × during the finished fade then world signals stays hidden, scenario with an all-done world stays hidden and writes no `start:done`, `show_tips` false with an all-done world stays hidden (then tips back on shows it and stores `start:done`). Removed the three tautological `STEPS[...]["goto"] == GOTO_*` assertions. The Show me test now mounts the real lane roots and checks `ToolService.get_active_tool()` is the real tool (`community_planner`, `parcel`, `place_building`, `utility`) for each step.
3. `ui/HUDRoot.gd`: Show me re-applies its goto after the tool action so a planner bind/unbind on tool swap cannot reset the catalog to its first column.
4. Tooltips replaced with plain player words (see Behaviour).
5. `UX3.1.report.md`: corrected the test count (11, not 6), the assertion count (179) and the visibility claims; this section records the real behaviour.

Windowed fix-round probe on the real `res://scenes/Main.tscn` at 1280x720 (temp script in the system temp folder, removed after the run; `user://settings.cfg` backed up and restored: `SETTINGS restored existed=true`): window `(1280, 720)`, logical canvas `(1600, 900)`, **26 PASS, 0 FAIL, exit 0**. Conditions observed: (C1) × then fake all-done world → `step_done=[true, true, true, true, true]`, `visible=false`, `finish=''`, `start:done=false`; (C2) scenario `riverside` with all-done world → `visible=false`, `finish=''`, `start:done=false`; (C3) `game/show_tips=false` with all-done world → `visible=false`, `finish=''`, `start:done=false`, then tips back on → `visible=true`, `finish='You're set. Explore the other tools any time.'`, `start:done=true`. A fresh non-free sandbox showed the checklist with all 5 steps unticked (`START visible=true step_done=[false, false, false, false, false]`).

## Windowed check at 1280×720 — first pass (observed)

Tool: `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 res://ui/onboarding/dev/ux31_probe.tscn` — a temporary probe scene inside the grant (deleted after the run, including its `.uid`). It backed up and removed the real `user://settings.cfg` so the run was a true first-time player, and restored the original file at the end (`SETTINGS restored existed=true`). Probe result: **58 PASS, 0 FAIL, exit 0**, window and screenshots 1280×720.

Observed in that run:
1. **Title → Sandbox with default options**: the default choices (standard 18 × 28 m lot preset) make it a free-build sandbox, so it opened in **Build** with **Lots** selected. Checklist visible, 5 unticked rows, docked below the ScenarioHud sandbox guide panel.
2. **Show me 1** → Community > Plan, planner armed. Added community "Maple Court" (`add_community`, id `community_1`). Step 1 ticked. PlannerTips ("Draw an area 1 of 3") was visible at loopback; the checklist moved below it.
3. **Show me 2** → Community > Lots, lot tool armed (`parcel`). Added a 24 × 28 m residential lot. Step 2 ticked; checklist moved back under the ScenarioHud panel once the planner tips hid.
4. **Show me 3** → Build > Buildings, building tool armed (`place_building`). Placed the default stock cottage on the lot. Step 3 ticked; the ScenarioHud guide collapsed and the checklist moved up under it.
5. **Show me 4** → Community > Services; active tool was `utility` (armed from Community mode). Power substation, water tower and compactor placed near the lot; inspector `connect_utilities` action emitted → parcel status `{power: true, water: true, sewage: true, load: 15.9936, demand: 15.9936}`. Step 4 ticked.
6. **Show me 5** → clock running; clock advanced to hour 3 at speed 3 → SimService demand pass moved in **2 agents** (`get_agent_count() = 2`; `GameState.population` stayed 0). Step 5 ticked. Finished sentence shown: `"You're set. Explore the other tools any time."`; `game/tips_seen = ["start:done"]`; card faded out after 6 s.
7. **Restart** (new sandbox, no lot preset): opened in **Community** with Plan, `lot_size = (0,0)`; finished checklist did **not** return.
8. **Settings > Accessibility > Show tips again**: pressed the real button → `tips_seen = []` and the checklist came back, unticked, in the new sandbox.

Layout evidence from the probe (logical canvas coords; window is 1280×720 with the project's 1600×900 `canvas_items` base, so everything renders scaled 0.8 into the 1280×720 image):

| Moment | Checklist rect (pos, size) | Top-left overlay rect | Result |
|---|---|---|---|
| start | (0, 144) 300 × 253 | ScenarioPanel (12, 46) 320 × 90 | no overlap |
| step 1 | (0, 198) 300 × 253 | ScenarioPanel bottom 136; PlannerTips (12, 96) 320 × 94 | no overlap |
| step 2 | (0, 144) 300 × 253 | ScenarioPanel bottom 136 | no overlap |
| step 3 | (0, 106) 300 × 253 | ScenarioPanel (12, 46) 320 × 52 | no overlap |
| step 4 | (0, 106) 300 × 253 | ScenarioPanel bottom 98 | no overlap |
| step 5 | (0, 106) 300 × 276 | ScenarioPanel bottom 98 | no overlap |

At every moment the card stayed left-docked, on screen and above the catalog (catalog top is at logical y 750 in the live window). Exact 1280×720 logical layout (not the 1600×900 stretched one) is asserted headlessly in `test_ux31_onboarding.gd`, `test_hv11_regions.gd` and `test_hv41_release.gd`.

Screenshots taken at 1280×720 and **viewed** before this report:
- `UX3.1.start.png` — first-time sandbox, card under the guide, Build > Lots open.
- `UX3.1.step1_plan.png` — Community > Plan, step 1 ticked, card below PlannerTips and the scenario guide.
- `UX3.1.step2_lots.png` — Community > Lots, steps 1–2 ticked, lot drawn in the world.
- `UX3.1.step3_building.png` — Build > Buildings, steps 1–3 ticked, cottage placed.
- `UX3.1.step4_utilities.png` — Community > Services, step 4 ticked, utilities connected and toast shown.
- `UX3.1.step5_play.png` — all steps ticked, finished sentence, clock running, agents moving.
- `UX3.1.step5_faded.png` — card gone after the fade.
- `UX3.1.restart_hidden.png` — new Community/Plan sandbox after restart, no checklist.
- `UX3.1.tips_back.png` — Settings > Accessibility > Show tips again: checklist back, unticked, card under the sandbox panel.

The first windowed pass exposed an overlap that the headless tests had not: the existing ScenarioHud sandbox guide panel (`ScenarioPanel`, top-left at 12, 46) and, in Plan mode, the planner's `PlannerTips` card were covering the checklist's top rows. Fixed inside this grant in `HUDRoot.layout_for_size` / `_top_left_overlay_bottom` by docking the card below any visible left-docked top-left overlay and re-laying out on their resize/visibility. The probe and screenshots were regenerated and re-viewed after the fix. No other lane's files were edited.

## F-numbers closed

- **F5** (PLAN §1): closed. A new sandbox now guides the player step by step: opens in Community with Plan (or Build with Lots for a free-build sandbox), shows the five-step checklist that ticks from world state, and finishes with the "You're set" sentence.
- UX3.2 zone-tint dependency: the palette-following tint path is present in the tree (UX3.2 is PASS in this checkout; `test_ux32_zone_palette` 110 assertions pass; the palette selector is visible under Settings > Accessibility in `UX3.1.tips_back.png`). No placeholder was needed for the checklist's lot/zone steps. UX3.3's scenario brief is also present (PASS, 93 assertions), and the checklist hides itself in scenarios.

## Proposed contract requests / integrator notes

1. **CR-UX3.1-1 — `FlyoutContent.GOTO_SERVICES` constant.** There is no `GOTO_*` constant for Community > Services; step 4 uses the literal `&"catalog:goto:community/services"` (the same format `GOTO_PREFIX` builds). Proposed: `const GOTO_SERVICES: StringName = &"catalog:goto:community/services"` in `ui/flyout/flyout_content.gd`, caller `StartChecklist.STEPS[3]["goto"]`. Fallback today: the literal works; no blocker.
2. **CR-UX3.1-2 — `GameState.population` has no in-game writer.** Step 5 reads `max(GameState.population, ServiceLocator &"sim".get_agent_count())` because nothing in the game calls `GameState.set_population` today (the windowed run moved in 2 sim agents while `GameState.population` stayed 0). Proposed: have `SimService` publish its agent count to `GameState.set_population` on agents change (or name the duck-typed `&"sim"` read as the contract). Fallback today: duck-typed `&"sim"` read; a build without that service would need `GameState.population` set by some other system. Not a blocker.
3. **Observation, no request — utility tool from Community mode.** `Show me 4` opens Community > Services and arms `tool:utility`; in the windowed run the active tool became `utility` and the connect path worked. `UtilityRoot`'s own guards mention Build mode, so the integrator may want to confirm this is intended when both lanes are merged.
4. **Observation — top-left docking is duck-typed to existing panels.** `HUDRoot` discovers visible left-docked panels generically (x ≤ 48, not full-canvas, not centred modals) under ScenarioHud (e.g. `ScenarioPanel`) and, while a planner session is bound, under the planner HUD (`PlannerTips`), and hooks their `resized`/`visibility_changed`. If those lanes change their panel structure, the scan follows visible rects; no API change is required from them.
5. **Shared checkout state.** UX3.2's (`systems/zoning/ZoneOverlayMesh.gd`, `systems/community/preview/*.gd`) and UX3.3's (`ui/scenario/ScenarioHud.gd`, `tests/test_hud_binding.gd`, `tests/test_scenarios.gd`) edits are still uncommitted alongside this lane's files; the integrator commits them. `agent-runs/usability/wave-2/gate/full-test.log` was already untracked before this lane started and was left untouched.

## Known gaps / remaining work

- Full `bash scripts/test.sh` was not run (prompt instructs the integrator to run it at wave close).
- Windowed check of a **non-free-build** sandbox opening in Community > Plan *through the title screen with the checklist visible* was not captured: the title screen's default sandbox always uses a lot preset. The restart run confirmed the non-free launch lands in Community > Plan (checklist hidden because `start:done` was stored); the fix-round probe started a non-free sandbox directly (`start_sandbox(false, false)`) and showed the checklist visible with all 5 steps unticked; the launch-mode and catalog-tab logic for both variants is covered by `tests/test_ux31_onboarding.gd`.
- The windowed run drove each step through the real services (`ParcelManager`, `BuildingRegistry`, `UtilityService`, `SimService`/`GameClock` via service calls/actions) rather than mouse strokes on the 3D view; the Show me buttons and the Show tips again button were pressed through their real button signals, and the screenshots are of the real HUD/world at 1280×720.
- The temporary probe (`ui/onboarding/dev/**`) was removed; only `start_checklist.gd` and its `.uid` remain under `ui/onboarding/`.
