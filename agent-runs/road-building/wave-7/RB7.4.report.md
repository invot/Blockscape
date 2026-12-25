# RB7.4 H — Find the cause and move the stop line

- `JunctionOverlay` now draws a world-space junction diagram (arms, main/yield labels, stop-line marks, preset and stop-line text) from `ToolService.road_junction_diagram()`, and supports pointer drag of the stop line through `road_junction_handles()` with clamping. `TrafficTrialOverlay` and junction overlay are mounted by HUDRoot.
- Checks: `tests/test_rb7_4_h.gd` 19/0; RB7 board stop-line drag screenshot. NOT RUN: click-through of diagram labels in a live window.
