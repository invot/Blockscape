# RB5.1 interface — additive v16 (CR-203)

- ToolService: `road_lane_intent(&"approve_parking" | &"use_parking")`; snapshot keys `parking_loss`, `parking_lost`, `parking_approval_required`, `parking_conversion`, `affected_sites`; `road_lane_handles(project, selected_id) -> Array[Dictionary]`; `road_lane_changed_serial() -> int`; `road_lane_approve_parking() -> bool`.
- RoadLaneEdit.plan params: `accept_parking_loss`, `entrances: [{id, station_m, side?}]`, `community_owned`; reads ServiceLocator keys `&"parcels"` and `&"buildings"`.
- InteractionController: `get_lane_handles(project, selected_id)`, `get_lane_gesture() -> Dictionary`, `cancel_lane_gesture()`; live plus/branch drag in 3D.
- TrafficSim: `sync_lane_strips(lanes)`, `add_lane_trip(from, to, vph) -> bool`, `get_lane_flow(id)`, `get_lane_saturation(id)`, `get_lane_links(id)`, `get_lane_delay_s(id)`, `get_lane_trip_count()`.
- HUDRoot: `get_road_lane_overlay() -> RoadLaneOverlay`; overlay reads only snapshots/intents (no `res://systems/` references) and adds the parking decision button.
