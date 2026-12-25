# RB7.1 interface — additive v18 (CR-205)

- `TrafficTrial.make_schedule(network, params, live_trips = []) -> Dictionary` (version, seed, source schedule/live/sample_peak, pairs, demand_id, trips_total); `validate_schedule(state, schedule)`; `simulate(state, schedule, ticks = 40)` -> {summary, queues, graph_hash, demand_id, ticks}; `display_samples(state, schedule, progress_s, speed = 1.0)`; `state_hash(state)`.
- ToolService: `road_trial_active()`, `road_trial_snapshot()`, `road_trial_changed_serial()`, `road_trial_begin(params)`, `road_trial_update(params)`, `road_trial_intent(action)` (replay, fast/speed, restore_best, apply, cancel/exit/close), `road_trial_display_samples(progress_s, speed = -1.0)`.
- `TrafficSim.get_trip_samples()`, `TrafficSim.set_junction_records(records)`.
- `road_junction_handles(project, selected_id = &"")`, `road_junction_diagram(project, selected_id = &"")`.
- `JunctionOverlay.set_world_projection(project)`, `get_diagram()`, `begin_stop_line_drag(screen, radius = 48.0)`, `drag_stop_line(screen)`, `end_stop_line_drag()`, `is_dragging_stop_line()`.
- `TrafficTrialOverlay` + `HUDRoot.get_traffic_trial_overlay()`; state-driven roundabout radius in `RoadIntersectionBuilder.plan`.
