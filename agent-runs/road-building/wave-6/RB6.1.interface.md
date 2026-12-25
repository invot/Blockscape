# RB6.1 interface — additive v17 (CR-204)

- `RoadNode.junction: Dictionary`; persisted as node row `junction` only when non-empty.
- `RoadJunctionEdit.plan(network, node_id, params)`, `validate_plan(network, plan)`, `apply_plan(network, plan)`, `remap_for_topology(node)`.
- `JunctionEditCommand.new(network, plan)`; `get_charge_cents()`, `get_result()`.
- ToolService: `road_junction_active()`, `road_junction_snapshot()`, `road_junction_changed_serial()`, `road_junction_begin(node_id, params)`, `road_junction_update(params)`, `road_junction_intent(action, value = null)`, `road_junction_commit()`. Intents: auto, priority, signal, roundabout, reverse_priority, toggle_turn, reset_arm, reset_manual, toggle_crossing, cancel, accept.
- Snapshot keys include arms, arm_ids, movements, movement_ids, crossings, crossing_ids, phases, conflicts, priority_arm, allowed_turns, manual_turns, preserved_manual, roundabout, ring_radius_m, stop_line_m, price_cents, affected_sites, can_apply, reason.
- `HUDRoot.get_junction_overlay() -> JunctionOverlay`.
