# RB4.3 V interface

Additive `LaneGraph` reads: `get_lane_ids()`, `get_lane_links(lane_id)`, `get_lane_capacity(lane_id)`, `get_lane_role(lane_id)`, `get_lane_segment(lane_id)`, `get_lane_movement_count(lane_id)`, `get_allowed_movements(segment_id, direction)`, `find_lane_route(from_lane, to_lane)`. One-way profiles omit the reverse segment edge. Continue beside links branch to a distinct continue lane; Merge links the branch to exactly one target lane and lowers only the merge pocket capacity. Aggregate routing, U-turn rule and legacy saves are unchanged.
