## UX3.3 — Scenario brief and goals: report

- Lane: `ui/scenario` · Closes **F21**.
- Files created:
  - `tests/test_ux33_scenario_brief.gd` (+ `.uid`)
  - `agent-runs/usability/wave-3/UX3.3.brief_quiet_haven.png`
  - `agent-runs/usability/wave-3/UX3.3.panel_quiet_haven.png`
  - `agent-runs/usability/wave-3/UX3.3.notice_quiet_haven.png`
  - `agent-runs/usability/wave-3/UX3.3.brief_campus_housing.png`
  - `agent-runs/usability/wave-3/UX3.3.panel_campus_housing.png`
  - `agent-runs/usability/wave-3/UX3.3.report.md`, `agent-runs/usability/wave-3/UX3.3.done`
  - A temporary windowed probe (`agent-runs/usability/wave-3/UX3.3.probe.gd`, not part of the deliverable) was run and deleted; its isolated temp `APPDATA`/`LOCALAPPDATA` folder was deleted too.
- Files edited (all inside the grant):
  - `ui/scenario/ScenarioHud.gd`
  - `tests/test_scenarios.gd` (one line: the scenario panel summary text, old layout)
  - `tests/test_hud_binding.gd` (one line: the scenario panel summary text, old layout)
- Tests added: `tests/test_ux33_scenario_brief.gd` — 8 tests, 93 assertions, all passing. Covers:
  1. Starting a scenario opens the centred brief with the name, story, one line per goal with its target, and the enforced rule; the play state becomes `MODAL`.
  2. The **Start** button closes the brief and resumes `PLAYING`.
  3. The goals panel lists each goal with a progress bar, numeric progress (`41 / 60 homes`, `1 / 3 days`, `0 / 1 lot kept`), closest to done first, and a one-sentence hover explanation (including the reorder after a goal completes).
  4. The **Brief** button reopens the card and pauses again.
  5. The sandbox never shows a brief or the Brief button; `open_brief()` is a no-op there.
  6. A goal completion posts a severity-0 `EventBus.notice_posted` notice.
  7. A missing service hides the panel, brief, picker and completion modal and releases the pause.
  8. A broken `no_industrial` rule posts a severity-1 notice with a world `focus` point (lot centre), and a service toast in the same moment suppresses the duplicate notice.

### What changed and why

- **Brief card (`ScenarioBrief`)** — centred card with shade, scenario name, brief text, one line per goal (`• label — target`), the enforced rule(s), and a primary **Start** button. It opens when a scenario starts and never for the sandbox. Targets are derived from the active definition's `ScenarioObjective` rows (count nouns like homes/shops/park lots, days held for budget/metric holds, lot unchanged for preserve, whole-unit money for the treasury floor). While open it holds `GameState.play_state = MODAL` through the same helper the completion modal now shares (`_take_pause` / `_release_pause` / `_rehold_pause_if_needed`), so a newer `ModalHost` sheet keeps its pause and the card takes the pause back when the sheet below closes (the existing B7 order cases still pass). Pause is released in `_exit_tree`.
- **Start detection** — binds the service duck-typed. When the service exposes `scenario_started` (the shipped `ScenarioService`), the brief opens on that signal; a fake without the signal falls back to the active-definition change, so both paths behave the same. A load does not open the brief on the shipped service because no start signal is sent.
- **Goals panel** — each goal gets a bordered row with the label, right-aligned numbers (`current / target` or hold days), and a `ProgressBar` (green when complete, blue otherwise, no repeated percentage label). Rows are ordered closest to done first (stable on ties). The row's `tooltip_text` is one sentence that explains what counts toward the goal. A **Brief** pill button sits beside **Scenarios** and reopens the card. The panel summary now says `N / M goals complete` (updated the two scenario HUD test assertions that checked the old wording).
- **Notices** — goal completion posts `{"text": "Goal complete: <label>.", "severity": 0}`; scenario completion posts `{"text": "Scenario complete: <name>.", "severity": 0}` alongside the existing modal; an industrial lot in a `no_industrial` scenario posts a severity-1 notice with `focus` at the offending lot centre. The HUD listens to `EventBus.toast`: when `ScenarioService` already sent the same event as a toast in the last 1.5 s (for example `Objective complete: <label>.`), the HUD does not post a second notice.
- **Rule display** — only rules the game enforces are shown; today that is `no_industrial` → `No industrial zones`. `max_road_segments` is present in `quiet_residential_haven.json` but no system in the tree enforces it, so the brief does not claim it.
- **No HUD-root wiring needed** — `HUDRoot` already mounts `ScenarioHud` in the modal band (above the tool bars, below `ModalHost`), so the brief and its shade mount from inside `ui/scenario` and draw over the HUD. No file outside the grant was touched.

### Interface handoffs (names and signatures created)

`ui/scenario/ScenarioHud.gd` (`class_name ScenarioHud`), additive to the existing surface:
- `func is_brief_open() -> bool`
- `func get_brief_title() -> String`
- `func get_brief_text() -> String`
- `func get_brief_goal_texts() -> Array[String]`
- `func get_brief_constraint_texts() -> Array[String]`
- `func get_start_button() -> Button`
- `func get_brief_button() -> Button`
- `func open_brief() -> void`
- `func dismiss_brief() -> void`
- `func get_goal_labels() -> Array[String]`
- `func get_goal_numbers() -> Array[String]`
- `func get_goal_tooltips() -> Array[String]`
- `func get_goal_progress_values() -> Array[float]`
- `func get_goal_bars() -> Array[ProgressBar]`
- `func get_goal_row_count() -> int`
- Node names: `ScenarioBrief`, `StartButton`, `BriefButton`, `Goal_<objective id>`.
- Kept unchanged: `refresh`, `get_title_text`, `get_summary_text`, `get_objective_texts` (now `label — numbers`), `is_panel_visible`, `is_completion_open`, `get_completion_title`, `dismiss_completion`, `open_picker`, `is_picker_open`, `get_picker_scenario_ids`, `start_scenario_from_picker`, `start_sandbox`, static `build_overview_lines`.

### Commands run (from `cd /d/projects/Blockscape`)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh res://ui/scenario/ScenarioHud.gd` | `check: 1 script, 0 parse failures` | 0 |
| `bash scripts/check.sh res://tests/test_ux33_scenario_brief.gd` | `check: 1 script, 0 parse failures` | 0 |
| `bash scripts/test.sh ux33_scenario_brief` | `test_ux33_scenario_brief.gd 93 assertions, 0 failures` | 0 |
| `bash scripts/test.sh scenarios` | `test_scenarios.gd 288 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 905 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hv11_regions` | `test_hv11_regions.gd 173 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 674 assertions, 0 failures` | 0 |
| `bash scripts/test.sh interaction` | `test_interaction.gd 326 assertions, 0 failures` | 0 |
| `bash scripts/check.sh` (whole project) | `check: 553 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |

- **Transient gate failure (other lane, retried once):** the first `hv11_regions` (3 failures) and `hud_binding` (21 failures) runs failed because lane H/UX3.1 was mid-edit on `ui/onboarding/start_checklist.gd` (`Parse Error: Function "_mark_done()" not found in base self`) and `ui/HUDRoot.gd` (`Failed to compile depended scripts`). After a 60 s wait the retry passed: `check.sh` 553/0, `hv11_regions` 173/0, `hud_binding` 674/0. No file outside the grant was edited.
- Full `bash scripts/test.sh` was **not** run to the end, per the wave instruction (the integrator runs it at wave close).

### Visual / windowed evidence

Windowed run via `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 -s res://agent-runs/usability/wave-3/UX3.3.probe.gd` (Vulkan 1.4 Forward+, RX 9060 XT, isolated temp app-data folder), **42 checks passed, 0 failures, exit 0**. Two scenarios were started through the real `scenes/TitleScreen.tscn` (`start_scenario` → `LaunchOptions` → `scenes/Main.tscn`), then returned to the title screen before the second start. All five screenshots are 1280×720 and were viewed:

- `UX3.3.brief_quiet_haven.png` — Quiet Residential Haven brief: centred card with name, story, 2 goal lines with targets (`2 park lots`, `at most 65 dB(A) for 1 day`), Rules (`No industrial zones`) and **Start**; play state `MODAL` while open.
- `UX3.3.panel_quiet_haven.png` — after Start: brief closed, play state `PLAYING`, top-left panel with `0 / 2 goals complete`, **Brief** and **Scenarios** buttons, each goal row with label, numbers (`0 / 2 park lots`, `0 / 1 day`) and a progress bar; goals closest to done first.
- `UX3.3.notice_quiet_haven.png` — after adding two park lots through the real `ParcelManager`: the park goal reads `2 / 2 park lots`, its bar is full green, the summary reads `1 / 2 goals complete`, and a notice card appears at the bottom right (`Objective complete: Create 2 park lots of at least 900 m2.` — the service's toast, because the HUD suppresses its own duplicate).
- `UX3.3.brief_campus_housing.png` — Campus & Housing Renewal brief: name, story, 3 goal lines (`4 homes`, `lot unchanged`, `§ 120,000 for 3 days`), Rules (`No industrial zones`), **Start**.
- `UX3.3.panel_campus_housing.png` — after Start: panel with `0 / 3 goals complete`, goals ordered closest to done first (`Keep the Old Campus Hall lot unchanged` `1 / 1 lot kept` full bar, `Have 4 residential buildings…` `2 / 4 homes` half bar, `Stay solvent…` `0 / 3 days` empty bar).

NOT RUN in the window:
- Completion modal + scenario-complete notice in a live window (covered headless by `test_scenarios.gd` B7 cases; the modal still opens and posts its notice).
- The no-industrial failure notice with a focus point in a live window (covered headless in `test_ux33_scenario_brief.gd` with a fake parcel registry; the shipped service also emits its own warning toast at scenario start).

### Contract requests

None — no frozen signature, PLAN §3 name or key was changed. Two out-of-grant notes for the integrator:
1. `systems/scenarios/ScenarioService.gd` (not in this grant) still emits `EventBus.toast.emit(0, "Objective complete: %s." % label)` and `"Scenario complete: %s."` in `evaluate_now()`. The windowed notice therefore reads "Objective complete" while the HUD says "goals", and the HUD suppresses its own `"Goal complete: …"` notice when that toast just fired. Align the service wording to `"Goal complete: <label>."` (and keep the toast for builds without the HUD) if the integrator wants one word everywhere; no signature change.
2. Optional: Esc does not close the brief card (only **Start** does); adding that would need an input hook on the HUD root, which is outside this grant and was not required.

### Known gaps / remaining work

- F21 is closed: the brief card, goals panel, Brief button and goal-completion notice are implemented and verified (headless + windowed).
- `max_road_segments` is not displayed as a rule because no system enforces it today.
- Progress numbers for count goals are derived from `progress * count` because `get_objective_rows()` carries only the 0..1 ratio; they match the real counts exactly for integer goals (verified `2 / 4 homes`, `2 / 2 park lots` in the windowed run). If a future service row carries the raw value, the panel should read it instead.
- A load of a saved scenario does not open the brief (no `scenario_started` signal); starting a scenario does.
