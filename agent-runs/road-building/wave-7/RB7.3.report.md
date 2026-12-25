# RB7.3 R — Show the actual traffic test

- `TrafficTrial.display_samples` produces deterministic vehicle markers per segment with a lane-change lateral blend; fast playback advances progress at 8x. `TrafficTrialOverlay` draws measured markers, highlights lane changes and lists queues; `HUDRoot.get_traffic_trial_overlay()` mounts it.
- Checks: `tests/test_rb7_3_r.gd` 64/0; RB7 board fast playback screenshot. GAP: markers are overlay symbols, not 3D car meshes changing lanes.
