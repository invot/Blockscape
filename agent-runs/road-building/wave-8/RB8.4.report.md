# RB8.4 H report - direct road play and hints

- Road Workshop button in the scenario panel (visible when `has_scenario(&"road_workshop")`), picker prefixes for workshop and traffic challenges.
- Challenge brief shows optional hint from `constraints.hint`; Show hint / Hide hint toggles and replays the hint. Retry button in panel for workshop/challenge entries. Completion card has Retry, Edit again, Keep in free build, Continue.
- Tests: rb8_2_cs 64/0 (fake owner checks button wiring), ux33_scenario_brief 93/0. Windowed board exit 0 with 3 screenshots and `RB8 window failures []`.
- Reviewed captures: 01-workshop-picker, 02-challenge-hint, 03-win-actions saved under RB8.1.evidence.
- GAP: title-screen integration and real mouse click-through were not run; the board starts the HUD and drives the public UI actions.
