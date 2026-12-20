# UX4.1 — Release: invariants, docs, new-player walkthrough — report

- Lane: Integrator · serial · branch `main` · workspace `D:/projects/Blockscape`
- Result: **PASS** (headless gates green; windowed walkthrough 133 checks, 0 failures)
- Prompt: `docs/usability/prompts/UX4.1.prompt.txt`

## Files

### Created

- `tests/test_ux41_release.gd` — the pack's release invariants (11 tests, 650 assertions,
  including the nested HV4.1 suite).
- `agent-runs/usability/wave-4/UX4.1.walkthrough_probe.gd` — windowed walkthrough probe.
- `agent-runs/usability/wave-4/UX4.1.walkthrough.tscn` — scene wrapper for the probe (autoloads
  exist before the script compiles; a `-s` main-loop script compiles before them).
- `agent-runs/usability/wave-4/UX4.1.walkthrough.log` — probe log (`checks=133 failures=0`,
  `SHOTS 30`, exit 0).
- `agent-runs/usability/wave-4/UX4.1.walkthrough.md` — the written new-player walkthrough tied to
  the screenshots.
- `agent-runs/usability/wave-4/UX4.1.01-title.png` … `UX4.1.30-scenario-goals.png` — 30 real
  1280×720 screenshots of the real `Main.tscn` (list below).
- `agent-runs/usability/wave-4/UX4.1.report.md` — this report.
- `agent-runs/usability/wave-4/UX4.1.done` — `PASS`.

### Edited

- `core/SaveService.gd` — CR-078: `player_actions_owned_by_hud` flag; the bus handler returns
  early for `save_as`, `save`, `load`, `quit_menu`, `quit_desktop` while the HUD owns them.
- `ui/HUDRoot.gd` — CR-078: sets the flag in `_enter_tree` / clears it in `_exit_tree`; removes the
  detach/reconnect bridge. UX4.1: `_on_building_removed_selection` clears the selection when the
  selected building is removed, so its inspector card closes. Headless quit toast now uses
  `QUIT_HEADLESS_TEXT` ("To quit, close the game window.").
- `ui/community/community_planner_hud_host.gd` — refusal strings in player words (release scan).
- `ui/building_creator/building_creator_hud_host.gd` — status string in player words (release scan).
- `scenes/TitleScreen.gd` — gardens checkbox label "Plant gardens on lots automatically" (release
  scan).
- `ui/flyout/flyout_content.gd` — CR-080: `GOTO_SERVICES := &"catalog:goto:community/services"`.
- `ui/onboarding/start_checklist.gd` — CR-080: `STEPS[3]["goto"]` uses `FlyoutContent.GOTO_SERVICES`.
- `systems/sim/SimService.gd` — CR-081: `_sync_population()` calls
  `GameState.set_population(get_agent_count())`, connected to `agents_changed` in `_ready` and
  disconnected in `_exit_tree`.
- `tests/test_ux11_game_menu.gd` — updated the two tests that pinned the old detach bridge and the
  old headless quit toast text to the flag semantics and `HUDRoot.QUIT_HEADLESS_TEXT`.
- `tests/test_hud_binding.gd` — toast expectation uses `HUDRoot.QUIT_HEADLESS_TEXT`.
- `CONTROLS.md` — mode keys 1 Terrain, 2 Build, 3 Community, 4 Settings; Esc opens the game menu;
  right click vs right-drag; Delete with Undo; notices and history; Camera and Accessibility
  settings; getting-started checklist; scenario brief and goals; minimap; zone tints and palette;
  saving and quitting; Settings pages; planner Review without ticks; Skip tips wording.
- `README.md` — removed the stale "Quitting is not available yet" limitation; described named save
  slots, autosave, the unsaved prompt and title Continue; updated Known limitations (play-through,
  pollution overlay, utility hookup, save limits); added the usability pack to the wave history and
  the true CR counts (23 Open, 61 Resolved, CR-000 example excluded); added `docs/usability/PLAN.md`
  and `agent-runs/usability/` to Documentation.
- `CHANGELOG.md` — one "Usability pack — 2026-12-20 — Waves 0 to 4" entry.
- `docs/usability/PLAN.md` — §1 table gained a Status column: F1–F21 all **Fixed**, each with the
  task and test evidence.
- `docs/CONTRACT-REQUESTS.md` — CR-078, CR-079, CR-080, CR-081 moved from `## Open` to
  `## Resolved` with resolution notes; CR-082 to CR-086 added under `## Open`; all existing entries
  kept intact.

### Accepted contract request files (waves 1–3), each listed

- **CR-078** (accepted, applied): `core/SaveService.gd`, `ui/HUDRoot.gd`.
- **CR-079** (accepted, already applied in wave 1; confirmed, no code change): `data/UtilityConfig.gd`.
- **CR-080** (accepted, applied): `ui/flyout/flyout_content.gd`, `ui/onboarding/start_checklist.gd`.
- **CR-081** (accepted, applied): `systems/sim/SimService.gd`.

Grant note: the three release-scan text fixes in `ui/community/community_planner_hud_host.gd`,
`ui/building_creator/building_creator_hud_host.gd` and `scenes/TitleScreen.gd` are outside the
named CR files; they were needed so the required `ui/` and `scenes/` banned-string invariant can
pass. They change only player-visible strings.

## Tests

- Added `tests/test_ux41_release.gd`:
  1. Static scan of `ui/` and `scenes/` literals (skips `dev/` dirs, strips comments): no
     "Terraform", "Landscape", "coming in", "not connected yet", "not available yet", "not ready",
     "registry" or `(error N)`.
  2. Scripted main-flow notices/toasts scan for the same banned strings.
  3. Discard prompt for `quit_menu`, `quit_desktop`, `load` and the window close notification, with
     Cancel and Save paths.
  4. Real `BuildingRoot` registry: Delete is one press, posts "Removed …" with Undo, clears the
     selection and closes the inspector card; toast Undo restores the building.
  5. Esc via `InteractionController` opens the game menu.
  6. Planner Review Commit needs no ticks; advisory groups are information only.
  7. Chrome tooltips include their InputMap keys; mode buttons name Terrain, Build, Community,
     Settings.
  8. Every PLAN §3.3 setting is reachable from Settings and round-trips; Show tips again resets
     tips.
  9. HV4.1 structural invariants still hold (runs `tests/test_hv41_release.gd` `run_all()`).
  10. Wave 1-3 contract resolutions stay in place (CR-078 flag toggle, CR-080 `GOTO_SERVICES`,
      CR-081 listener wiring).
  11. The SimService population mirror writes `GameState.population` from the live agent count.
- Updated `tests/test_ux11_game_menu.gd` and `tests/test_hud_binding.gd` for the CR-078 flag and
  `HUDRoot.QUIT_HEADLESS_TEXT`.

### Commands run (all from `cd /d/projects/Blockscape`)

| Command | Exit | Result |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 554 scripts, 0 parse failures` |
| `bash scripts/test.sh architecture` | 0 | 905 assertions, 0 failures |
| `bash scripts/test.sh ux41_release` | 0 | 650 assertions, 0 failures |
| `bash scripts/test.sh ux11_game_menu` | 0 | 295 assertions, 0 failures |
| `bash scripts/test.sh ux12_input` | 0 | 105 assertions, 0 failures |
| `bash scripts/test.sh ux13_notices` | 0 | 253 assertions, 0 failures |
| `bash scripts/test.sh ux14_messages` | 0 | 231 assertions, 0 failures |
| `bash scripts/test.sh ux15_utility_status` | 0 | 105 assertions, 0 failures |
| `bash scripts/test.sh ux21_chrome` | 0 | 699 assertions, 0 failures |
| `bash scripts/test.sh ux22_catalog_settings` | 0 | 5,378 assertions, 0 failures |
| `bash scripts/test.sh ux23_planner_review` | 0 | 225 assertions, 0 failures |
| `bash scripts/test.sh ux24_minimap` | 0 | 48 assertions, 0 failures |
| `bash scripts/test.sh ux25_unfinished` | 0 | 79 assertions, 0 failures |
| `bash scripts/test.sh ux31_onboarding` | 0 | 196 assertions, 0 failures |
| `bash scripts/test.sh ux32_zone_palette` | 0 | 158 assertions, 0 failures |
| `bash scripts/test.sh ux33_scenario_brief` | 0 | 93 assertions, 0 failures |
| `bash scripts/test.sh hv41_release` | 0 | 1,423 assertions, 0 failures |
| `bash scripts/test.sh hud_binding` | 0 | 674 assertions, 0 failures |
| `bash scripts/test.sh ux01_seams` | 0 | 356 assertions, 0 failures |
| `bash scripts/test.sh contract_requests` | 0 | 266 assertions, 0 failures |
| Windowed walkthrough (below) | 0 | 133 checks, 0 failures, 30 screenshots |

- `bash scripts/test.sh` (full suite): **NOT RUN** — the user instruction says the close-out runs
  it. The last full gate on record is the usability wave 3 gate: 62,314 assertions, 0 failures
  (`agent-runs/usability/wave-3/gate/full-test.log`).
- `bash scripts/test.sh` was not piped into `head`/`tail`; exit codes were captured directly.

## Walkthrough

- **Run:** `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 res://agent-runs/usability/wave-4/UX4.1.walkthrough.tscn`
  with isolated `APPDATA`/`LOCALAPPDATA` temp folders (empty `user://`).
- **Observed:** real window `(1280, 720)`, viewport `(1280, 720)`, display `Windows`; real
  `TitleScreen.tscn` and `Main.tscn`; 133 checks, 0 failures; 30 screenshots at 1280×720; exit 0.
- **Steps driven:** Title → Sandbox defaults → Create; checklist Show me 1–5 (community, lot,
  cottage, utilities, press play) to the finished sentence; minimap popover and Terrain flyout;
  edit → Esc → game menu → Quit to menu → Cancel; Save (`save-1`), Save as new (`save-2`), Load…
  first row (`save-2`); Delete a building → toast Undo; palette → deuteranopia; autosave at a
  2-minute test interval → "Autosaved"; window close → Cancel; scenario list → Quiet Residential
  Haven brief → Start → goals panel.
- **Real UI vs. scripted world edits:** every menu, button, mode switch, setting, toast, prompt,
  save/load, delete/undo, palette, autosave and scenario brief is the real UI. World edits (draw a
  community, draw a lot, place a cottage, place utility sources) call the same managers the tools
  call, because synthetic SubViewport drags are not player input. Stated in the walkthrough text.
- **1920×1080 walkthrough:** **NOT RUN**. The user explicitly required 1280×720 screenshots with
  the walkthrough text as the primary evidence; the 1280×720 full walkthrough ran. Exact check for
  the integrator if a 1920×1080 pass is wanted:
  `"$(bash scripts/godot.sh)" --path . --resolution 1920x1080 res://agent-runs/usability/wave-4/UX4.1.walkthrough.tscn`
  with empty `APPDATA`/`LOCALAPPDATA`; expect `checks=133 failures=0`, `SHOTS 30`, exit 0.
- **Walkthrough verdict:** PASS. A new player can get from the title screen to a living district
  using only on-screen guidance.

### Screenshots (all 1280×720, in `agent-runs/usability/wave-4/`)

| File | What it shows |
|---|---|
| `UX4.1.01-title.png` | Title screen: Blockscape, Sandbox, Scenario, Builder, Quit |
| `UX4.1.02-sandbox-setup.png` | New sandbox card with defaults and Create sandbox |
| `UX4.1.03-sandbox-start.png` | First frame of Main.tscn: Start here checklist, guide card, Build > Lots |
| `UX4.1.04-show-me-plan.png` | Show me 1: Community > Plan, planner armed |
| `UX4.1.05-step1-community.png` | Community recorded; step 1 ticked |
| `UX4.1.06-show-me-lots.png` | Show me 2: Community > Lots, lot tool armed |
| `UX4.1.07-show-me-building.png` | Show me 3: Build > Buildings |
| `UX4.1.08-building-placed.png` | Cottage placed; step 3 ticked |
| `UX4.1.09-show-me-services.png` | Show me 4: Community > Services |
| `UX4.1.10-utilities-connected.png` | Lot connected; step 4 ticked |
| `UX4.1.11-show-me-play.png` | Show me 5: play pressed |
| `UX4.1.12-checklist-done.png` | Residents moved in; finished sentence; step 5 ticked |
| `UX4.1.13-minimap-popover.png` | Minimap popover with lots, community and building |
| `UX4.1.14-flyout-terrain.png` | Terrain mode and Terrain > Roads flyout |
| `UX4.1.15-edit-made.png` | Park lot committed; district marked unsaved |
| `UX4.1.16-game-menu.png` | Game menu on Esc |
| `UX4.1.17-unsaved-prompt.png` | Unsaved changes prompt: Save, Don't save, Cancel |
| `UX4.1.18-saved.png` | Save wrote `save-1`; "Saved to …" notice |
| `UX4.1.19-save-as-new.png` | Save as new wrote `save-2` |
| `UX4.1.20-load-list.png` | Load game list with both saves, Load and Delete per row |
| `UX4.1.21-loaded.png` | Loaded `save-2`; "Game loaded" notice |
| `UX4.1.22-delete-undo-toast.png` | Building removed; inspector closed; notice with Undo and Show me |
| `UX4.1.23-after-undo.png` | Building restored by toast Undo |
| `UX4.1.24-settings-palette.png` | Settings > Accessibility palette changed to deuteranopia |
| `UX4.1.25-palette-world.png` | District with the new zone tints |
| `UX4.1.26-autosaved.png` | "Autosaved" notice after the autosave tick |
| `UX4.1.27-window-close-prompt.png` | Window close with unsaved work asks first |
| `UX4.1.28-scenario-list.png` | Scenario list on the title screen |
| `UX4.1.29-scenario-brief.png` | Quiet Residential Haven brief: story, goals, rules, Start |
| `UX4.1.30-scenario-goals.png` | Goals panel after Start with Brief and Scenarios |

### Visual evidence

- Viewed directly: `01`, `02`, `03`, `04`, `12`, `13`, `14`, `16`, `17`, `20`, `22`, `23`, `24`,
  `26`, `27`, `28`, `29`, `30` (18 of 30; `01`, `02`, `28` as downscaled previews because the
  originals exceed the image attachment limit).
- Seen in the viewed screenshots: real 1280×720 frames of the real HUD; the checklist and guide
  card on the first frame; the planner, lot, building and services steps; the finished checklist
  sentence; the minimap popover; Terrain > Roads; the game menu and unsaved prompt; the load list;
  the removal toast with Undo and Show me and no stale inspector card; the restored building after
  Undo; the Accessibility palette page (with the clipped third card); the Autosaved notice; the
  window-close prompt; the scenario list, brief and goals panel.
- Not individually viewed: `05`–`11`, `15`, `18`, `19`, `21`, `25` (12 of 30). They are captured by
  the same probe run and covered by its assertions.
- Log noise: `ERROR: Convex decomposing failed!` appears four times in the walkthrough log
  (planner bind); stderr only, filed as CR-085.

## Findings closed (PLAN.md §1)

All F1–F21 are **Fixed** in the new Status column, with task and test evidence. UX4.1 closed or
locked:

- **F4** docs half: `CONTROLS.md` and `README.md` now match the game; `tests/test_ux41_release.gd`
  scans `ui/` and `scenes/` for stale names.
- **F10** follow-up: removed building closes its inspector card; Delete is one press with Undo.
- **F11 / F13** locked by the release scan (no banned strings in `ui/`, `scenes/` or main-flow
  notices).
- **F15 / F16 / F19 / F20 / F21** locked by the release invariants (keyed tooltips, no-tick
  Commit, every §3.3 setting reachable and round-trips, HV4.1 structure, scenario brief).
- **F1 / F2** CR-078 applied: `SaveService` no longer competes with the HUD for player save ids.
- **F5** CR-080 and CR-081 applied: checklist uses `GOTO_SERVICES`; population mirrors the sim.

## Interface handoffs (names and signatures created)

- `core/SaveService.gd`: `var player_actions_owned_by_hud: bool = false` (additive; default keeps
  the old bus behaviour for core-only runs).
- `ui/flyout/flyout_content.gd`: `const GOTO_SERVICES: StringName = &"catalog:goto:community/services"`.
- `systems/sim/SimService.gd`: `func _sync_population() -> void` (private; connects/disconnects
  `agents_changed`).
- `ui/HUDRoot.gd`: `func _on_building_removed_selection(instance_id: StringName) -> void` (private
  handler on `EventBus.building_removed`).
- No frozen signature, key or action id changed.

## Proposed contract requests

- **CR-082** — `docs/hud-v2/PROPOSAL.md` still names Landscape and tick-to-acknowledge Review
  (docs outside the UX4.1 grant).
- **CR-083** — Settings > Accessibility wide cards clip "Show tips again" at 1280×720
  (`ui/chrome/flyout_drawer.gd` card row; `UX4.1.24-settings-palette.png`).
- **CR-084** — removing a prop or a road leaves its inspector card on screen (building case fixed).
- **CR-085** — `Convex decomposing failed!` stderr noise from `LotTiler._convex_parts()`.
- **CR-086** — a new sandbox shows two different first moves at once: the guide card "Start with a
  street" and the checklist "Plan a community" (`UX4.1.03-sandbox-start.png`).

## Remaining work / close-out notes

- Full `bash scripts/test.sh` was **not run** (user instruction: the close-out runs it). All
  touched suites and `architecture` are green; the close-out should run the full suite and expect
  the wave-3 baseline (62,314 assertions) plus the new UX4.1 assertions.
- 1920×1080 walkthrough was not run (1280×720 was the required primary evidence; exact command
  above).
- Open CRs from this run: CR-082 to CR-086. CR-082 is docs-only; CR-083, CR-084 and CR-086 are
  visible polish/confusion items for the next pack; CR-085 is stderr noise.
- The walkthrough probe and scene live under `agent-runs/usability/wave-4/` (inside the
  `.gdignore` folder); they are evidence, not game code.
- No commit, push, tag, branch or worktree was made; no `git add -A` was used.
