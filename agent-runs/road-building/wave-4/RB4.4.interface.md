# RB4.4 I interface

`RoadLaneInput`: `collect_handles(network, project, selected_id)`, `hit_test(handles, pointer_screen, locked_side)` (32 logical px, stable ID ties), `signed_displacement(segment, station_m, side, pointer_world_xz)`, `resolve_mode(pointer_offset_px, outer_edge_px, previous_mode, mode_lock)` (24 px out, 12 px back), `arrival_from_action`, `begin_gesture`, `update_gesture`, `gesture_intent`, `end_gesture`. Mode lock, flip, arrival and focus-loss/cancel are explicit state transitions.
