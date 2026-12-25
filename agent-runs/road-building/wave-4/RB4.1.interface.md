# RB4.1 C interface

Additive `ToolService` lane session (CR-202, v15): `road_lane_active() -> bool`, `road_lane_snapshot() -> Dictionary` (empty outside a session), `road_lane_begin(host_id, params)`, `road_lane_update(params)`, `road_lane_intent(action)` for continue/merge/toggle_arrival/flip/left/right/accept/apply/cancel/remove/discard, `road_lane_commit() -> bool`. Rejection keeps the last valid split, side and mode; `reason` reports the block. `LaneEditCommand` charges exact integer cents once, emits one `road_network_changed` per direction, and restores the snapshot on undo.
