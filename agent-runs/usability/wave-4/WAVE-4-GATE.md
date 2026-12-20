# Usability wave 4 — gate record

- **Verdict:** green
- **Date:** 2026-12-20
- **Wave 4 commit:** `1094ecf3f5f7beab6aade8db202a1eab9e0143c5` (`1094ecf`), "Usability wave 4: release invariants, docs and new-player walkthrough"
- **Tags:** `usability-wave-4-end` (annotated, tag object `ab837ef70f208e7661739f10fb2f873a350d22b6`, points to `1094ecf`) and `usability-pack-end` (annotated, tag object `cd2dd22a256ebccc63b8b2234270f947908aaa36`, points to `1094ecf`)
- **Pushed:** `main` (`b67f0f9..1094ecf`) and both tags pushed to `origin`
- **Usability pack:** closed at `1094ecf` (waves 1-4)

## Final gate numbers

| Gate | Result | Exit |
|---|---|---|
| `bash scripts/test.sh cp35_hud_panels` | 173 assertions, 0 failures; `test.sh: OK` | 0 |
| `bash scripts/check.sh` | 554 scripts, 0 parse failures; `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh architecture` | 905 assertions, 0 failures; `test.sh: OK` | 0 |
| `bash scripts/test.sh` | 123 test files, 62,983 assertions, 0 failures; `test.sh: OK` | 0 |
| Windowed check 1280x720 | window (1280, 720), viewport (1280, 720); `GATE SUMMARY 1280x720: checks=189 failures=0`; `SHOTS 9` | 0 |
| Windowed check 2560x1440 | Requested 2560x1440 clamps to 2560x1415 (window and viewport 2560x1415, logical 1600x900); `GATE SUMMARY 2560x1415: checks=189 failures=0`; `SHOTS 9` | 0 |

The full test log ends with `tests: 62983 assertions, 0 failures`, `test.sh: OK` and
`FULL_TEST_EXIT=0`. It has no `FAIL` lines, no `CrashHandlerException` and no
`Object was deleted while awaiting a callback` lines. The run took about 62 minutes
(started 09:17, ended 10:19). `test_ux41_release.gd` reports 650 assertions, 0 failures.
The log `agent-runs/usability/wave-4/gate/full-test.log` (and `full-test-red.log`, plus
the wave 2 and wave 3 logs) stays untracked.

## Red gate and fix

The first full run with the wave 4 changes was red: `test_cp35_hud_panels.gd 173 assertions,
1 failures`, `FAIL test_cp35_hud_panels.gd: test_refused_step_option_is_reported_not_retried ::
the HUD states the refusal` at `tests/test_cp35_hud_panels.gd:395`; total
`tests: 62983 assertions, 1 failures`, exit 1, no shutdown crash. That log is kept as
`agent-runs/usability/wave-4/gate/full-test-red.log` (untracked).

Cause: the test still pinned the old refusal sentence. The new player text in
`ui/community/community_planner_hud_host.gd:235` was reviewed and kept unchanged: "That
setting cannot be changed right now. Finish the current step first." It is plain, says what
to do next, names the step rule, and uses no banned release wording. The host was not edited.
`tests/test_cp35_hud_panels.gd:395` now asserts the whole message with `check_eq`:

```
check_eq(hud.get_status_text(), "That setting cannot be changed right now. Finish the current step first.", "the HUD states the refusal in full")
```

No other test pinned the old string. After the fix, `cp35_hud_panels`, `check.sh` and
`architecture` passed, and the second full run was green with `FULL_TEST_EXIT=0`.

The UX4.1 report wording was also fixed: `agent-runs/usability/wave-4/UX4.1.report.md` now
says "11 tests, 650 assertions, including the nested HV4.1 suite" and lists all 11 tests
(9 HV4.1, 10 wave contract resolutions, 11 sim population mirror).

## Windowed evidence

Evidence is in `agent-runs/usability/wave-4/gate/`: `gate_1280x720.log`,
`gate_2560x1415.log` and 18 screenshots (9 per size). Both runs used a real window on the
Windows display (Vulkan 1.4 Forward+, AMD Radeon RX 9060 XT), with isolated temp
`APPDATA`/`LOCALAPPDATA` folders (empty `user://`). The temporary probe scene and the temp
profiles were deleted after use.

Each size has these 9 screenshots: `palette_standard`, `palette_protanopia`,
`palette_deuteranopia`, `palette_tritanopia`, `sandbox_checklist_tips_catalog`,
`removed_building_inspector`, `scenario_brief`, `scenario_goals_tips_catalog`,
`scenario_completion`.

What the 189 checks per size cover:

- Window size (1280x720 as requested; 2560x1440 clamps to 2560x1415) and the sandbox HUD.
- Checklist and Show me 1: planner bind, tips, catalog, layout overlap checks, HUD canvas.
- Steps 1-5, CR-080 Services step, CR-081 population mirror.
- Removed building closes its inspector card and Undo restores it.
- Four zone palettes (standard, protanopia, deuteranopia, tritanopia) and their overlay tints.
- CR-078: one bus `save_as` writes exactly one save and the HUD wrote `save-1`.
- Live HUD word scan (192 player strings, no banned wording).
- Scenario: brief on start, Start needed, goals panel layout with planner tips and catalog,
  park lot progress (0.5 after one lot, park goal complete after two, toast once), industrial
  warning notice with the shared sentence and a world focus point, calm-day completion,
  completion modal and Continue.

Both logs have 189 `PASS` lines, 0 `FAIL` lines and `PROBE_EXIT=0`. The only stderr noise is
`Convex decomposing failed!` (4 times per log, CR-085, expected and non-fatal).

## Committed files (56, commit `1094ecf`)

```
agent-runs/usability/wave-4/1443ee0e-9882-4445-9ab7-6a5ccdd6f870.check.done
agent-runs/usability/wave-4/1443ee0e-9882-4445-9ab7-6a5ccdd6f870.check.md
agent-runs/usability/wave-4/UX4.1.01-title.png
agent-runs/usability/wave-4/UX4.1.02-sandbox-setup.png
agent-runs/usability/wave-4/UX4.1.03-sandbox-start.png
agent-runs/usability/wave-4/UX4.1.04-show-me-plan.png
agent-runs/usability/wave-4/UX4.1.05-step1-community.png
agent-runs/usability/wave-4/UX4.1.06-show-me-lots.png
agent-runs/usability/wave-4/UX4.1.07-show-me-building.png
agent-runs/usability/wave-4/UX4.1.08-building-placed.png
agent-runs/usability/wave-4/UX4.1.09-show-me-services.png
agent-runs/usability/wave-4/UX4.1.10-utilities-connected.png
agent-runs/usability/wave-4/UX4.1.11-show-me-play.png
agent-runs/usability/wave-4/UX4.1.12-checklist-done.png
agent-runs/usability/wave-4/UX4.1.13-minimap-popover.png
agent-runs/usability/wave-4/UX4.1.14-flyout-terrain.png
agent-runs/usability/wave-4/UX4.1.15-edit-made.png
agent-runs/usability/wave-4/UX4.1.16-game-menu.png
agent-runs/usability/wave-4/UX4.1.17-unsaved-prompt.png
agent-runs/usability/wave-4/UX4.1.18-saved.png
agent-runs/usability/wave-4/UX4.1.19-save-as-new.png
agent-runs/usability/wave-4/UX4.1.20-load-list.png
agent-runs/usability/wave-4/UX4.1.21-loaded.png
agent-runs/usability/wave-4/UX4.1.22-delete-undo-toast.png
agent-runs/usability/wave-4/UX4.1.23-after-undo.png
agent-runs/usability/wave-4/UX4.1.24-settings-palette.png
agent-runs/usability/wave-4/UX4.1.25-palette-world.png
agent-runs/usability/wave-4/UX4.1.26-autosaved.png
agent-runs/usability/wave-4/UX4.1.27-window-close-prompt.png
agent-runs/usability/wave-4/UX4.1.28-scenario-list.png
agent-runs/usability/wave-4/UX4.1.29-scenario-brief.png
agent-runs/usability/wave-4/UX4.1.30-scenario-goals.png
agent-runs/usability/wave-4/UX4.1.done
agent-runs/usability/wave-4/UX4.1.report.md
agent-runs/usability/wave-4/UX4.1.walkthrough.log
agent-runs/usability/wave-4/UX4.1.walkthrough.md
agent-runs/usability/wave-4/UX4.1.walkthrough.tscn
agent-runs/usability/wave-4/UX4.1.walkthrough_probe.gd
CHANGELOG.md
CONTROLS.md
README.md
core/SaveService.gd
docs/CONTRACT-REQUESTS.md
docs/usability/PLAN.md
scenes/TitleScreen.gd
systems/sim/SimService.gd
tests/test_cp35_hud_panels.gd
tests/test_hud_binding.gd
tests/test_ux11_game_menu.gd
tests/test_ux41_release.gd
tests/test_ux41_release.gd.uid
ui/HUDRoot.gd
ui/building_creator/building_creator_hud_host.gd
ui/community/community_planner_hud_host.gd
ui/flyout/flyout_content.gd
ui/onboarding/start_checklist.gd
```

`docs/CONTRACT-REQUESTS.md` moved CR-078 to CR-081 from `## Open` to `## Resolved` and adds
CR-082 to CR-086 under `## Open`. This gate record and the gate evidence (2 logs, 18
screenshots) are added in the commit after `1094ecf`.

## Open CRs (from `docs/CONTRACT-REQUESTS.md`)

- **CR-082** — `docs/hud-v2/PROPOSAL.md` still names Landscape and tick-to-acknowledge Review.
- **CR-083** — Settings > Accessibility wide cards clip "Show tips again" at 1280×720.
- **CR-084** — Removing a prop or a road leaves its inspector card on screen.
- **CR-085** — `Convex decomposing failed!` prints to stderr during a normal planner bind.
- **CR-086** — A new sandbox shows two different first moves at once.

## Follow-ups (carried from wave 3)

- No `industrial` key in `palette_colors()`; industrial keeps `#d8a13a`.
- `LOT_FILL` is fixed blue in the 150 ms grow animation (`systems/community/preview/OverlayLayers.gd`).
- `resolved_palette()` scans the scene tree on each call.
- `GameClock` keeps ticking while `play_state` is `MODAL`.
- Scenario brief closes only with Start.
- Scenario brief has no Esc or shade close.
- `hide_for_good` has no sandbox/tips guard.
- Show tips again on an all-done world.
- CR heading format.

## Note

An earlier review probe reset the local `user://settings.cfg` to defaults.
