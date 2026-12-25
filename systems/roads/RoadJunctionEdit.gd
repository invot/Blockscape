class_name RoadJunctionEdit
extends RefCounted
## Wave 6: pure junction-upgrade model. Builds candidate arms, movement IDs,
## crossings and phases from the road graph, validates conflicts and sites, and
## writes one deterministic record on the junction node.

const PRESET_AUTO := "auto"
const PRESET_PRIORITY := "priority"
const PRESET_SIGNAL := "signal"
const PRESET_ROUNDABOUT := "roundabout"
const PRESETS: Array[String] = [PRESET_AUTO, PRESET_PRIORITY, PRESET_SIGNAL, PRESET_ROUNDABOUT]


static func _fail(reason: String, node_id: StringName = &"", revision: int = -1) -> Dictionary:
	return {
		"ok": false, "blocked": true, "blocked_reason": reason, "reason": reason,
		"node_id": node_id, "revision": revision, "preset": PRESET_AUTO,
		"arms": [], "arm_ids": [], "movements": [], "movement_ids": [],
		"crossings": [], "crossing_ids": [], "phases": [], "conflicts": [],
		"priority_arm": "", "allowed_turns": {}, "manual_turns": {}, "preserved_manual": [],
		"roundabout": false, "ring_radius_m": 0.0, "stop_line_m": 0.0,
		"price_cents": 0, "cost_cents": 0, "delta_cents": 0,
		"affected_sites": [], "params": {},
	}


static func plan(network: RoadNetwork, node_id: StringName, params: Dictionary = {}) -> Dictionary:
	if network == null or not is_instance_valid(network):
		return _fail("The district road network is unavailable.")
	var node := network.get_road_node(node_id)
	if node == null:
		return _fail("Choose a junction first.", node_id, network.get_revision())
	var incident: Array[RoadSegment] = []
	for raw_id in node.segment_ids:
		var segment := network.get_segment(raw_id)
		if segment != null:
			incident.append(segment)
	if incident.size() < 2:
		return _fail("A junction needs at least two connected roads.", node_id, network.get_revision())
	var revision := network.get_revision()
	var existing: Dictionary = node.junction.duplicate(true) if node.junction != null else {}
	var preset := str(params.get("preset", existing.get("preset", PRESET_AUTO)))
	if not PRESETS.has(preset):
		return _fail("Unknown junction preset: %s." % preset, node_id, revision)
	var sites: Array[Dictionary] = []
	for raw_extra in params.get("affected_sites", []):
		if raw_extra is Dictionary:
			sites.append((raw_extra as Dictionary).duplicate(true))
	var graph := LaneGraph.new()
	graph.build(network.get_nodes(), network.get_segments())
	var arms: Array[Dictionary] = []
	for segment in incident:
		var other_id: StringName = segment.get_other_node_id(node_id)
		var other := network.get_road_node(other_id)
		var direction := Vector2.ZERO
		if other != null:
			direction = Vector2(other.position.x - node.position.x, other.position.z - node.position.z)
			if direction.length() > 0.0001:
				direction = direction.normalized()
		var lanes: Array[StringName] = []
		for lane_id in graph.get_lane_ids():
			if graph.get_lane_segment(lane_id) == segment.id:
				lanes.append(lane_id)
		var profile := segment.profile
		arms.append({
			"id": String(segment.id), "segment_id": segment.id, "other_node_id": other_id,
			"direction": direction,
			"bearing_deg": fposmod(rad_to_deg(atan2(direction.x, -direction.y)), 360.0),
			"width_m": profile.get_total_width() if profile != null else 0.0,
			"sidewalk_m": profile.get_sidewalk_width() if profile != null else 0.0,
			"lanes": lanes,
		})
	var priority := str(params.get("priority_arm", existing.get("priority_arm", "")))
	if priority.is_empty() or not _has_arm(arms, priority):
		priority = _widest_arm(arms)
	var manual: Dictionary = {}
	var stored_manual: Dictionary = existing.get("manual_turns", {}) if existing.get("manual_turns", {}) is Dictionary else {}
	var reset_arms: Array = params.get("reset_arms", []) if params.get("reset_arms", []) is Array else []
	if not bool(params.get("reset_manual", false)):
		for key in stored_manual.keys():
			var stored_key := str(key)
			var skip := false
			for raw_reset in reset_arms:
				if stored_key.begins_with(str(raw_reset) + ">"):
					skip = true
					break
			if not skip:
				manual[stored_key] = bool(stored_manual[key])
		if params.get("manual_turns", {}) is Dictionary:
			var incoming: Dictionary = params.get("manual_turns", {})
			for key in incoming.keys():
				manual[str(key)] = bool(incoming[key])
	var allowed: Dictionary = {}
	var movements: Array[Dictionary] = []
	var movement_ids: Array[String] = []
	for raw_from in arms:
		var from_arm: Dictionary = raw_from
		for raw_to in arms:
			var to_arm: Dictionary = raw_to
			if str(from_arm["id"]) == str(to_arm["id"]):
				continue
			var from_dir: Vector2 = from_arm["direction"]
			var to_dir: Vector2 = to_arm["direction"]
			var inbound := -from_dir
			var cross := inbound.x * to_dir.y - inbound.y * to_dir.x
			var dot := inbound.dot(to_dir)
			var angle := rad_to_deg(atan2(cross, dot))
			if absf(angle) > 150.0:
				continue
			var turn := "straight" if absf(angle) <= 35.0 else ("left" if angle < 0.0 else "right")
			var movement_id := "%s>%s" % [str(from_arm["id"]), str(to_arm["id"])]
			var is_allowed := true
			if preset == PRESET_ROUNDABOUT:
				is_allowed = true
			if manual.has(movement_id):
				is_allowed = bool(manual[movement_id])
			elif params.get("allowed_turns", {}) is Dictionary and (params.get("allowed_turns", {}) as Dictionary).has(movement_id):
				is_allowed = bool((params.get("allowed_turns", {}) as Dictionary)[movement_id])
			allowed[movement_id] = is_allowed
			var row := {
				"id": movement_id, "from_arm": str(from_arm["id"]), "to_arm": str(to_arm["id"]),
				"turn": turn, "allowed": is_allowed, "manual": manual.has(movement_id),
				"priority": str(from_arm["id"]) == priority, "pinned": movement_id,
				"crossing_ids": [],
			}
			movements.append(row)
			movement_ids.append(movement_id)
	var crossings: Array[Dictionary] = []
	var crossing_ids: Array[String] = []
	var crossing_overrides: Dictionary = params.get("crossings", {}) if params.get("crossings", {}) is Dictionary else {}
	for i in incident.size():
		for j in range(i + 1, incident.size()):
			var a: Dictionary = arms[i]
			var b: Dictionary = arms[j]
			var delta := absf(rad_to_deg((a["direction"] as Vector2).angle_to(b["direction"] as Vector2)))
			if delta < 50.0 or delta > 130.0:
				continue
			var crossing_id := "cross:%s+%s" % [str(a["id"]), str(b["id"])]
			var enabled := true
			if crossing_overrides.has(crossing_id):
				enabled = bool(crossing_overrides[crossing_id])
			crossings.append({"id": crossing_id, "arms": [str(a["id"]), str(b["id"])], "enabled": enabled, "sidewalk_ok": float(a["sidewalk_m"]) > 0.0 and float(b["sidewalk_m"]) > 0.0})
			crossing_ids.append(crossing_id)
			for raw_m in movements:
				var m: Dictionary = raw_m
				if (str(m["from_arm"]) == str(a["id"]) and str(m["to_arm"]) == str(b["id"])) or (str(m["from_arm"]) == str(b["id"]) and str(m["to_arm"]) == str(a["id"])):
					(m["crossing_ids"] as Array).append(crossing_id)
	var phases: Array[Dictionary] = []
	var conflicts: Array[String] = []
	var input_phases: Array = params.get("phases", existing.get("phases", [])) if params.get("phases", existing.get("phases", [])) is Array else []
	if preset == PRESET_SIGNAL:
		if input_phases.is_empty():
			var groups: Array = []
			for raw_m in movements:
				var m: Dictionary = raw_m
				if not bool(m["allowed"]):
					continue
				var placed := false
				for raw_group in groups:
					var group: Array = raw_group
					var fits := true
					for other_id in group:
						if not _movement_conflict(str(m["id"]), str(other_id)).is_empty():
							fits = false
							break
					if fits:
						group.append(str(m["id"]))
						placed = true
						break
				if not placed:
					groups.append([str(m["id"])])
			for raw_group in groups:
				phases.append({"id": "phase_%d" % phases.size(), "green": (raw_group as Array).duplicate(), "duration_s": 25.0 if phases.is_empty() else 18.0})
		else:
			var durations: Dictionary = params.get("durations", {}) if params.get("durations", {}) is Dictionary else {}
			var index := 0
			for raw_phase in input_phases:
				if not raw_phase is Dictionary:
					index += 1
					continue
				var p: Dictionary = raw_phase
				var pid := str(p.get("id", "phase_%d" % index))
				var green: Array[String] = []
				for raw_g in p.get("green", []):
					green.append(str(raw_g))
				var duration := float(p.get("duration_s", durations.get(pid, 20.0)))
				phases.append({"id": pid, "green": green, "duration_s": clampf(duration, 4.0, 120.0)})
				index += 1
		for raw_phase in phases:
			var phase: Dictionary = raw_phase
			var green_list: Array = phase["green"]
			for g_index in green_list.size():
				for h_index in range(g_index + 1, green_list.size()):
					var conflict_reason := _movement_conflict(str(green_list[g_index]), str(green_list[h_index]))
					if not conflict_reason.is_empty():
						var label := "%s and %s" % [str(green_list[g_index]), str(green_list[h_index])]
						conflicts.append("%s in %s" % [label, str(phase["id"])])
						if conflict_reason == "unknown":
							conflicts.append("Unknown movement in %s" % str(phase["id"]))
	else:
		phases = []
	var blocked := false
	var blocked_reason := ""
	if not conflicts.is_empty():
		blocked = true
		blocked_reason = "Conflicting green: %s." % str(conflicts[0])
	var stop_line := clampf(float(params.get("stop_line_m", existing.get("stop_line_m", 4.0))), 1.0, 12.0)
	var ring_radius := clampf(float(params.get("ring_radius_m", existing.get("ring_radius_m", 9.0))), 6.0, 18.0)
	if not blocked and preset == PRESET_SIGNAL:
		for raw_phase in phases:
			var phase: Dictionary = raw_phase
			if (phase["green"] as Array).is_empty():
				blocked = true
				blocked_reason = "Every signal phase needs at least one movement."
				break
	if not blocked:
		for raw_crossing in crossings:
			var crossing: Dictionary = raw_crossing
			if bool(crossing.get("enabled", true)) and not bool(crossing.get("sidewalk_ok", true)):
				blocked = true
				blocked_reason = "Crossing %s has no sidewalk access." % str(crossing["id"])
				sites.append({"kind": "crossing", "id": crossing["id"]})
				break
	var radius := 0.0
	for raw_arm in arms:
		radius = maxf(radius, float((raw_arm as Dictionary).get("width_m", 0.0)) * 0.75)
	radius += stop_line + (ring_radius if preset == PRESET_ROUNDABOUT else 0.0)
	var footprint := PackedVector2Array()
	var center := Vector2(node.position.x, node.position.z)
	for step in 24:
		var angle := TAU * float(step) / 24.0
		footprint.append(center + Vector2(cos(angle), sin(angle)) * radius)
	if not blocked:
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		if parcels != null:
			for parcel in parcels.parcels_intersecting_polygon(footprint):
				if parcel == null:
					continue
				if parcel.is_community_lot():
					blocked = true
					blocked_reason = "This street belongs to a community. Revise the community to edit it."
					sites.append({"kind": "community_parcel", "id": parcel.id})
					break
				if parcel.is_locked():
					blocked = true
					blocked_reason = "This junction would affect protected parcel %s." % String(parcel.id)
					sites.append({"kind": "protected_parcel", "id": parcel.id})
					break
				if not parcel.get_building_ids().is_empty() or not parcel.get_protected_building_ids().is_empty():
					blocked = true
					blocked_reason = "This junction would displace a building on parcel %s." % String(parcel.id)
					sites.append({"kind": "occupied_parcel", "id": parcel.id})
					break
		if not blocked:
			var buildings := ServiceLocator.get_service(&"buildings") as BuildingRegistry
			if buildings != null:
				for instance in buildings.overlaps_polygon(footprint):
					if instance == null:
						continue
					blocked = true
					blocked_reason = "This junction would displace building %s." % String(instance.id)
					sites.append({"kind": "building", "id": instance.id})
					break
	if not blocked and bool(params.get("protected", false)):
		blocked = true
		blocked_reason = "This junction is protected. Choose another upgrade."
	if not blocked and bool(params.get("occupied", false)):
		blocked = true
		blocked_reason = "An occupied site blocks this junction."
	if not blocked and bool(params.get("community_owned", false)):
		blocked = true
		blocked_reason = "This street belongs to a community. Revise the community to edit it."
	if not blocked:
		for raw_entrance in params.get("entrances", []):
			if raw_entrance is Dictionary and float((raw_entrance as Dictionary).get("distance_m", 999.0)) <= stop_line:
				blocked = true
				blocked_reason = "This junction would block the entrance at %.0f m." % float((raw_entrance as Dictionary).get("distance_m", 0.0))
				sites.append({"kind": "entrance", "id": (raw_entrance as Dictionary).get("id", "entrance")})
				break
	var preserved: Array[String] = []
	for key in manual.keys():
		if movement_ids.has(str(key)):
			preserved.append(str(key))
	var price := 8000
	match preset:
		PRESET_PRIORITY: price = 18000
		PRESET_SIGNAL: price = 60000 + 8000 * phases.size()
		PRESET_ROUNDABOUT: price = 180000 + 20000 * arms.size()
	if not manual.is_empty() and existing.get("preset", "") == preset:
		price = maxi(4000, price / 2)
	var arm_ids: Array[String] = []
	for raw_arm in arms:
		arm_ids.append(str((raw_arm as Dictionary)["id"]))
	var requested := params.duplicate(true)
	requested["preset"] = preset
	requested["priority_arm"] = priority
	requested["manual_turns"] = manual.duplicate(true)
	requested["stop_line_m"] = stop_line
	requested["ring_radius_m"] = ring_radius
	return {
		"ok": true, "blocked": blocked, "blocked_reason": blocked_reason,
		"reason": blocked_reason, "node_id": node_id, "revision": revision,
		"preset": preset, "roundabout": preset == PRESET_ROUNDABOUT,
		"priority_arm": priority, "arms": arms, "arm_ids": arm_ids,
		"movements": movements, "movement_ids": movement_ids,
		"crossings": crossings, "crossing_ids": crossing_ids,
		"phases": phases, "conflicts": conflicts,
		"allowed_turns": allowed, "manual_turns": manual, "preserved_manual": preserved,
		"ring_radius_m": ring_radius, "stop_line_m": stop_line,
		"price_cents": price, "cost_cents": price, "delta_cents": price,
		"affected_sites": sites, "params": requested,
	}


static func _has_arm(arms: Array[Dictionary], arm_id: String) -> bool:
	for raw in arms:
		if str((raw as Dictionary)["id"]) == arm_id:
			return true
	return false


static func _widest_arm(arms: Array[Dictionary]) -> String:
	var best := ""
	var widest := -1.0
	for raw in arms:
		var arm: Dictionary = raw
		var width := float(arm.get("width_m", 0.0))
		if width > widest:
			widest = width
			best = str(arm["id"])
	return best


static func _movement_conflict(a: String, b: String) -> String:
	if a == b:
		return ""
	var parts_a := a.split(">")
	var parts_b := b.split(">")
	if parts_a.size() != 2 or parts_b.size() != 2:
		return "unknown"
	if parts_a[0] == parts_b[0]:
		return "same approach"
	if parts_a[1] == parts_b[1]:
		return "same exit"
	if parts_a[0] == parts_b[1] and parts_a[1] == parts_b[0]:
		return "head-on"
	return ""


static func validate_plan(network: RoadNetwork, plan_data: Dictionary) -> String:
	if network == null or not is_instance_valid(network):
		return "The district road network is unavailable."
	var node_id := StringName(str(plan_data.get("node_id", "")))
	var node := network.get_road_node(node_id)
	if node == null:
		return "The junction no longer exists."
	if network.get_revision() != int(plan_data.get("revision", -1)):
		return "Junction changed. Review the edit again."
	var stored: Dictionary = plan_data.get("params", {}) if plan_data.get("params", {}) is Dictionary else {}
	var fresh := plan(network, node_id, stored)
	if not bool(fresh.get("ok", false)):
		return str(fresh.get("reason", "Cannot plan this junction edit."))
	if bool(fresh.get("blocked", false)):
		return str(fresh.get("reason", "Cannot apply this junction edit."))
	return ""


static func apply_plan(network: RoadNetwork, plan_data: Dictionary) -> Dictionary:
	var problem := validate_plan(network, plan_data)
	if not problem.is_empty():
		return {"ok": false, "reason": problem}
	var node := network.get_road_node(StringName(str(plan_data.get("node_id", ""))))
	if node == null:
		return {"ok": false, "reason": "The junction no longer exists."}
	var record := {
		"version": 1,
		"preset": str(plan_data.get("preset", PRESET_AUTO)),
		"priority_arm": str(plan_data.get("priority_arm", "")),
		"manual_turns": (plan_data.get("manual_turns", {}) as Dictionary).duplicate(true),
		"phases": (plan_data.get("phases", []) as Array).duplicate(true),
		"crossings": (plan_data.get("crossings", []) as Array).duplicate(true),
		"stop_line_m": float(plan_data.get("stop_line_m", 4.0)),
		"ring_radius_m": float(plan_data.get("ring_radius_m", 9.0)),
		"roundabout": bool(plan_data.get("roundabout", false)),
		"arm_ids": (plan_data.get("arm_ids", []) as Array).duplicate(),
		"movement_ids": (plan_data.get("movement_ids", []) as Array).duplicate(),
	}
	var previous := node.junction
	node.junction = record
	network.notify_network_changed()
	return {"ok": true, "reason": "", "record": record.duplicate(true), "previous": previous}


static func remap_for_topology(node: RoadNode) -> void:
	if node == null or node.junction.is_empty():
		return
	var arms: Array = []
	for sid in node.segment_ids:
		arms.append(String(sid))
	node.junction["arm_ids"] = arms
	var manual: Dictionary = node.junction.get("manual_turns", {}) if node.junction.get("manual_turns", {}) is Dictionary else {}
	var kept: Dictionary = {}
	for key in manual.keys():
		var parts := str(key).split(">")
		if parts.size() == 2 and arms.has(parts[0]) and arms.has(parts[1]):
			kept[str(key)] = bool(manual[key])
	node.junction["manual_turns"] = kept
