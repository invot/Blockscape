# Usability wave 3 — gate record

- **Verdict:** green
- **Date:** 2026-12-20
- **Close-out commit:** `85042126041c700cbfdbb9a4ebe61887e0e4654e` (`8504212`)
- **Tag:** `usability-wave-3-end` (annotated, tag object `e975f4b0f149d2fe10586e38752df1ccf7652531`, points to `8504212`)
- **Pushed:** `main` and `usability-wave-3-end` pushed to `origin`
- **Wave 4:** `agent-runs/usability/wave-4/` exists with `README.md`; wave 4 starts from `usability-wave-3-end`

## Final gate numbers

| Gate | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | 553 scripts, 0 parse failures; `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh architecture` | 905 assertions, 0 failures; `test.sh: OK` | 0 |
| `bash scripts/test.sh` | 122 test files, 62,314 assertions, 0 failures; `test.sh: OK` | 0 |
| Windowed check 1280x720 | `GATE SUMMARY 1280x720: checks=135 failures=0` | 0 |
| Windowed check 2560x1440 | Requested 2560x1440 clamps to 2560x1415; `GATE SUMMARY 2560x1415: checks=135 failures=0` | 0 |

The full test log ends with `tests: 62314 assertions, 0 failures`, `test.sh: OK` and
`FULL_TEST_EXIT=0`. It has no `FAIL` lines, no `CrashHandlerException` and no
`Object was deleted while awaiting a callback` lines. The log
`agent-runs/usability/wave-3/gate/full-test.log` (and the old
`agent-runs/usability/wave-2/gate/full-test.log`) stays untracked.

Windowed evidence is in `agent-runs/usability/wave-3/gate/`: `gate_1280x720.log`,
`gate_2560x1415.log` and 16 screenshots (4 palette modes and 4 scenario/sandbox views per
size). The 2560x1440 request clamps to 2560x1415 (logical 1600x900) on this display.

## Shutdown crash cause and fix

Two full runs before the final one printed the pass summary (62,314 assertions, 0 failures)
but then crashed during shutdown with signal 11 and exit 139. Right before the crash the log
printed `Object was deleted while awaiting a callback.` 89-92 times.

Cause: Godot 4.8-beta3 keeps one `MessageQueue` for the whole synchronous test run. The
UI-heavy suites queue deferred layout and `queue_free()` work, and with no frame between
suites the queue fills to its 32 MB limit. During the shutdown flush, a deferred call pushes
one more message; the out-of-memory path calls `CallQueue::statistics()`, which walks and
destructs messages that `flush()` already destructed, and crashes.

Fixes:
- `tests/run_tests.gd`: `_run_suite()` is now awaited and asks for one `process_frame`
  between suites. This flushes deferred UI layout and free work while the test objects are
  still in the tree, so the queue never accumulates across suites.
- `ui/scenario/ScenarioHud.gd`: removed brief/goal-row children are freed at once with
  `free()` after `remove_child()` instead of `queue_free()`, so repeated refreshes do not
  pile up orphaned rows in the queue.

The final full run after both fixes exited 0 with no crash.

## Committed files (78, commit `8504212`)

```
agent-runs/usability/wave-3/3587b335-2b2c-4276-bb54-75d762fbeec6.check.done
agent-runs/usability/wave-3/3587b335-2b2c-4276-bb54-75d762fbeec6.check.md
agent-runs/usability/wave-3/3587b335-2b2c-4276-bb54-75d762fbeec6.check.prompt.txt
agent-runs/usability/wave-3/63b11664-d30d-402c-a37c-4c499c8f0ded.check.done
agent-runs/usability/wave-3/63b11664-d30d-402c-a37c-4c499c8f0ded.check.md
agent-runs/usability/wave-3/63b11664-d30d-402c-a37c-4c499c8f0ded.check.prompt.txt
agent-runs/usability/wave-3/63b11664-d30d-402c-a37c-4c499c8f0ded.check2.done
agent-runs/usability/wave-3/63b11664-d30d-402c-a37c-4c499c8f0ded.check2.md
agent-runs/usability/wave-3/README.md
agent-runs/usability/wave-3/UX3.1.done
agent-runs/usability/wave-3/UX3.1.report.md
agent-runs/usability/wave-3/UX3.1.restart_hidden.png
agent-runs/usability/wave-3/UX3.1.start.png
agent-runs/usability/wave-3/UX3.1.step1_plan.png
agent-runs/usability/wave-3/UX3.1.step2_lots.png
agent-runs/usability/wave-3/UX3.1.step3_building.png
agent-runs/usability/wave-3/UX3.1.step4_utilities.png
agent-runs/usability/wave-3/UX3.1.step5_faded.png
agent-runs/usability/wave-3/UX3.1.step5_play.png
agent-runs/usability/wave-3/UX3.1.tips_back.png
agent-runs/usability/wave-3/UX3.2.deuteranopia.png
agent-runs/usability/wave-3/UX3.2.done
agent-runs/usability/wave-3/UX3.2.protanopia.png
agent-runs/usability/wave-3/UX3.2.report.md
agent-runs/usability/wave-3/UX3.2.standard.png
agent-runs/usability/wave-3/UX3.2.tritanopia.png
agent-runs/usability/wave-3/UX3.3.brief_campus_housing.png
agent-runs/usability/wave-3/UX3.3.brief_quiet_haven.png
agent-runs/usability/wave-3/UX3.3.done
agent-runs/usability/wave-3/UX3.3.notice_quiet_haven.png
agent-runs/usability/wave-3/UX3.3.panel_campus_housing.png
agent-runs/usability/wave-3/UX3.3.panel_quiet_haven.png
agent-runs/usability/wave-3/UX3.3.report.md
agent-runs/usability/wave-3/e114b174-9778-420a-82ab-7dd976be7e6c.check.done
agent-runs/usability/wave-3/e114b174-9778-420a-82ab-7dd976be7e6c.check.md
agent-runs/usability/wave-3/e114b174-9778-420a-82ab-7dd976be7e6c.check.prompt.txt
agent-runs/usability/wave-3/gate/gate_1280x720.log
agent-runs/usability/wave-3/gate/gate_1280x720_palette_deuteranopia.png
agent-runs/usability/wave-3/gate/gate_1280x720_palette_protanopia.png
agent-runs/usability/wave-3/gate/gate_1280x720_palette_standard.png
agent-runs/usability/wave-3/gate/gate_1280x720_palette_tritanopia.png
agent-runs/usability/wave-3/gate/gate_1280x720_sandbox_checklist_tips_catalog.png
agent-runs/usability/wave-3/gate/gate_1280x720_scenario_brief.png
agent-runs/usability/wave-3/gate/gate_1280x720_scenario_completion.png
agent-runs/usability/wave-3/gate/gate_1280x720_scenario_goals_tips_catalog.png
agent-runs/usability/wave-3/gate/gate_2560x1415.log
agent-runs/usability/wave-3/gate/gate_2560x1415_palette_deuteranopia.png
agent-runs/usability/wave-3/gate/gate_2560x1415_palette_protanopia.png
agent-runs/usability/wave-3/gate/gate_2560x1415_palette_standard.png
agent-runs/usability/wave-3/gate/gate_2560x1415_palette_tritanopia.png
agent-runs/usability/wave-3/gate/gate_2560x1415_sandbox_checklist_tips_catalog.png
agent-runs/usability/wave-3/gate/gate_2560x1415_scenario_brief.png
agent-runs/usability/wave-3/gate/gate_2560x1415_scenario_completion.png
agent-runs/usability/wave-3/gate/gate_2560x1415_scenario_goals_tips_catalog.png
agent-runs/usability/wave-4/README.md
docs/CONTRACT-REQUESTS.md
scenes/Main.gd
systems/community/preview/OverlayLayers.gd
systems/community/preview/PlanOverlay.gd
systems/scenarios/ScenarioService.gd
systems/zoning/ZoneOverlayMesh.gd
tests/run_tests.gd
tests/test_hud_binding.gd
tests/test_hud_chrome.gd
tests/test_hv11_regions.gd
tests/test_hv41_release.gd
tests/test_scenarios.gd
tests/test_ux31_onboarding.gd
tests/test_ux31_onboarding.gd.uid
tests/test_ux32_zone_palette.gd
tests/test_ux32_zone_palette.gd.uid
tests/test_ux33_scenario_brief.gd
tests/test_ux33_scenario_brief.gd.uid
ui/HUDRoot.gd
ui/HUDRoot.tscn
ui/onboarding/start_checklist.gd
ui/onboarding/start_checklist.gd.uid
ui/scenario/ScenarioHud.gd
```

`docs/CONTRACT-REQUESTS.md` carries CR-080 (`FlyoutContent.GOTO_SERVICES`) and CR-081
(`GameState.population` writer from `SimService`) under `## Open`. This gate record is added
in the commit after `8504212`.

## Follow-ups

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

A review probe reset the local `user://settings.cfg` to defaults.
