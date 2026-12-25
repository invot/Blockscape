class_name RoadPlanInput
extends RefCounted
## World-input candidate resolver for the road plan map (RB3.3).
##
## Priority per PLAYBOOK section 2: node -> compatible segment -> tangent/parallel
## guide -> angle -> grid -> raw pointer. Magnets use the same world radii as the
## road tool so the same path resolves equally at every zoom; magnetic targets keep
## a wider release radius (hysteresis) and switch only when a new target is clearly
## closer. Bridge-level and wrong-height targets are never magnets. Shift, the
## persistent Free switch or a bypass keeps the raw pointer untouched. Pending
## nodes come from the public snapshot; pending segments stay with the road tool's
## own resolver when no controller candidate wins.

const NODE_ACQUIRE_M := 5.0
const NODE_RELEASE_FACTOR := 1.5
const SEGMENT_MIN_M := 3.0
const SEGMENT_RELEASE_FACTOR := 1.35
const RELEASE_MIN_PX := 24.0
const SWITCH_PX := 4.0
const TIE_PX := 0.5
const GUIDE_ACQUIRE_PX := 12.0
const GUIDE_SEARCH_M := 40.0
const LEVEL_TOLERANCE_M := 0.45
const TRACE_LIMIT := 64

var _held: Dictionary = {}
var _last: Dictionary = {}
var _trace: Array[Dictionary] = []


func reset() -> void:
	_held = {}
	_last = {}
	_trace.clear()


func reset_hold() -> void:
	_held = {}


func get_record() -> Dictionary:
	return _last.duplicate(true)


func get_trace() -> Array[Dictionary]:
	return _trace.duplicate(true)


## Record a direct pick (bend grip, continue ring, existing anchor).
func record_pick(kind: StringName, position: Vector3, pointer: Vector2, target_id: StringName = &"") -> Dictionary:
	var rec := _empty_record(pointer, {})
	rec["source"] = kind
	rec["kind"] = kind
	rec["target_id"] = target_id
	rec["position"] = position
	rec["held"] = false
	_last = rec
	_append_trace(rec)
	return rec.duplicate(true)


## Update the last record after a drag motion (anchor dragging).
func update_pick(position: Vector3, pointer: Vector2) -> Dictionary:
	if _last.is_empty():
		return {}
	_last["position"] = position
	_last["pointer"] = pointer
	_last["screen"] = pointer
	if not _trace.is_empty():
		_trace[-1]["position"] = position
		_trace[-1]["pointer"] = pointer
		_trace[-1]["screen"] = pointer
	return _last.duplicate(true)


## Mark the last resolved record as a direct pick (for example a continue ring)
## while keeping the winning snap source from the resolver.
func record_kind(kind: StringName) -> Dictionary:
	if _last.is_empty():
		return {}
	_last["kind"] = kind
	if not _trace.is_empty():
		_trace[-1]["kind"] = kind
	return _last.duplicate(true)


## The road tool reported the source it actually used for a legacy-resolved hit.
func adopt_tool_source(source: StringName) -> Dictionary:
	if _last.is_empty() or not bool(_last.get("defer_source", false)):
		return {}
	if source.is_empty():
		return {}
	_last["source"] = source
	_last["defer_source"] = false
	if not _trace.is_empty():
		_trace[-1]["source"] = source
		_trace[-1]["defer_source"] = false
	return _last.duplicate(true)


## Resolve one pointer hit into the hit handed to the tool plus its trace record.
func resolve(
	tool: ToolBase, hit: Dictionary, snapshot: Dictionary, _event: InputEventMouse,
	camera: Camera3D, pointer: Vector2
) -> Dictionary:
	var out_hit := hit.duplicate()
	var rec := _empty_record(pointer, snapshot)
	if camera == null or not bool(hit.get("hit", false)) or not (hit.get("position") is Vector3):
		rec["source"] = &"free"
		rec["kind"] = &"none"
		return _finish(out_hit, rec)
	var raw: Vector3 = hit["position"]
	var raw_xz := Vector2(raw.x, raw.z)
	var m_per_px := metres_per_pixel(camera, raw)
	var temporary_bypass := bool(hit.get("snap_free", false))
	var persistent_free := bool(snapshot.get("free", false))
	if temporary_bypass or persistent_free:
		out_hit["snap_free"] = true
		out_hit["snap_source"] = &"free"
		out_hit["position"] = raw
		rec["source"] = &"free"
		rec["kind"] = &"bypass" if temporary_bypass else &"free"
		rec["bypass"] = temporary_bypass
		rec["position"] = raw
		rec["held"] = false
		_held = {}
		return _finish(out_hit, rec)
	var net := RoadService.get_network()
	if net != null and not is_instance_valid(net):
		net = null
	var magnets := bool(snapshot.get("magnets", false))
	var guides := bool(snapshot.get("guides", false))
	var grid := bool(snapshot.get("grid", false))
	var node_candidate: Dictionary = {}
	var segment_candidate: Dictionary = {}
	var suppressed := false
	if magnets and net != null:
		node_candidate = _best_node(net, snapshot, raw, pointer, camera, m_per_px)
		if node_candidate.is_empty():
			segment_candidate = _best_segment(net, raw, pointer, camera, m_per_px)
		suppressed = _near_ineligible(net, raw)
	var guide_candidate: Dictionary = {}
	if node_candidate.is_empty() and segment_candidate.is_empty() and guides and net != null:
		guide_candidate = _best_guide(net, snapshot, raw, pointer, camera)
	if not node_candidate.is_empty():
		var node_pos: Vector3 = node_candidate["position"]
		out_hit["hit"] = true
		out_hit["position"] = node_pos
		out_hit["snap_free"] = false
		out_hit["snap_source"] = &"node"
		_held = {"kind": &"node", "id": node_candidate["id"], "position": node_pos}
		rec["source"] = &"node"
		rec["kind"] = &"node"
		rec["target_id"] = node_candidate["id"]
		rec["position"] = node_pos
		rec["held"] = bool(node_candidate.get("held", false))
		return _finish(out_hit, rec)
	if not segment_candidate.is_empty():
		var seg_pos: Vector3 = segment_candidate["position"]
		out_hit["hit"] = true
		out_hit["position"] = seg_pos
		out_hit["snap_free"] = false
		out_hit["snap_source"] = &"road"
		_held = {"kind": &"road", "id": segment_candidate["id"], "position": seg_pos}
		rec["source"] = &"road"
		rec["kind"] = &"segment"
		rec["target_id"] = segment_candidate["id"]
		rec["position"] = seg_pos
		rec["held"] = bool(segment_candidate.get("held", false))
		return _finish(out_hit, rec)
	if not guide_candidate.is_empty():
		var guide_pos: Vector3 = guide_candidate["position"]
		out_hit["hit"] = true
		out_hit["position"] = guide_pos
		out_hit["snap_free"] = true
		out_hit["snap_source"] = &"guide"
		_held = {}
		rec["source"] = &"guide"
		rec["kind"] = guide_candidate.get("kind", &"tangent")
		rec["target_id"] = guide_candidate.get("id", &"")
		rec["position"] = guide_pos
		rec["held"] = false
		return _finish(out_hit, rec)
	if suppressed:
		# The raw pointer would let the road tool snap onto a bridge deck or a
		# wrong-height target. Resolve grid here and keep the tool off its magnets.
		_held = {}
		var resolved := raw_xz
		var source: StringName = &"free"
		if grid:
			var snapped := GridManager.snap_position(raw_xz)
			if snapped.distance_to(raw_xz) > 0.0001:
				resolved = snapped
				source = &"grid"
		var pos := Vector3(resolved.x, TerrainService.get_height_at(resolved.x, resolved.y), resolved.y)
		out_hit["hit"] = true
		out_hit["position"] = pos
		out_hit["snap_free"] = true
		out_hit["snap_source"] = source
		rec["source"] = source
		rec["kind"] = &"suppressed"
		rec["position"] = pos
		rec["defer_source"] = false
		return _finish(out_hit, rec)
	# No controller candidate: keep the road tool's own resolution (pending graph,
	# grid, angle) and adopt the source it reports afterwards.
	_held = {}
	rec["source"] = _predict_legacy_source(raw_xz, snapshot)
	rec["kind"] = &"tool"
	rec["defer_source"] = true
	rec["position"] = raw
	return _finish(out_hit, rec)


func _finish(hit: Dictionary, rec: Dictionary) -> Dictionary:
	var pos: Variant = hit.get("position", Vector3.ZERO)
	rec["world"] = pos if pos is Vector3 else Vector3.ZERO
	rec["screen"] = rec.get("pointer", Vector2.ZERO)
	_last = rec
	_append_trace(rec)
	return {"hit": hit, "record": rec.duplicate(true)}


func _append_trace(rec: Dictionary) -> void:
	_trace.append(rec.duplicate(true))
	while _trace.size() > TRACE_LIMIT:
		_trace.pop_front()


func _empty_record(pointer: Vector2, snapshot: Dictionary) -> Dictionary:
	return {
		"source": &"", "kind": &"", "target_id": &"", "position": Vector3.ZERO,
		"pointer": pointer, "screen": pointer, "world": Vector3.ZERO,
		"held": false, "bypass": false, "defer_source": false,
		"grid": bool(snapshot.get("grid", false)),
		"magnets": bool(snapshot.get("magnets", false)),
		"guides": bool(snapshot.get("guides", false)),
		"free": bool(snapshot.get("free", false)),
	}


func _predict_legacy_source(raw_xz: Vector2, snapshot: Dictionary) -> StringName:
	if bool(snapshot.get("grid", false)):
		var snapped := GridManager.snap_position(raw_xz)
		if snapped.distance_to(raw_xz) > 0.0001:
			return &"grid"
	return &"free"


## Metres per viewport pixel at `at`. Orthographic plan uses its visible height.
static func metres_per_pixel(camera: Camera3D, at: Vector3) -> float:
	if camera == null:
		return 1.0
	if camera is RTSCamera3D and (camera as RTSCamera3D).is_road_plan_view():
		var plan_camera := camera as RTSCamera3D
		var viewport := plan_camera.get_viewport()
		var height := 900.0
		if viewport != null:
			var visible := viewport.get_visible_rect().size.y
			if visible > 1.0:
				height = visible
		return plan_camera.get_plan_size() / maxf(height, 1.0)
	var a := camera.unproject_position(at)
	var b := camera.unproject_position(at + Vector3.RIGHT)
	return 1.0 / maxf(a.distance_to(b), 0.0001)


func _best_node(
	net: RoadNetwork, snapshot: Dictionary, raw: Vector3, pointer: Vector2,
	camera: Camera3D, m_per_px: float
) -> Dictionary:
	var raw_xz := Vector2(raw.x, raw.z)
	var held_kind := StringName(_held.get("kind", &""))
	var held_id := StringName(_held.get("id", &"")) if held_kind == &"node" else &""
	var release_m := maxf(NODE_ACQUIRE_M * NODE_RELEASE_FACTOR, RELEASE_MIN_PX * m_per_px)
	var rows: Array[Dictionary] = []
	var seen := {}
	for node in net.get_nodes():
		seen[node.id] = true
		_consider_node(rows, node.id, node.position, raw, raw_xz, pointer, camera, held_id, release_m, net, node)
	for raw_row in snapshot.get("pending_nodes", []):
		if not (raw_row is Dictionary):
			continue
		var row: Dictionary = raw_row
		var id := StringName(row.get("id", &""))
		if id.is_empty() or seen.has(id):
			continue
		var position: Variant = row.get("position", null)
		if not (position is Vector3):
			continue
		_consider_node(rows, id, position as Vector3, raw, raw_xz, pointer, camera, held_id, release_m, net, null)
	return _choose_with_hysteresis(rows)


func _consider_node(
	rows: Array[Dictionary], id: StringName, position: Vector3, raw: Vector3, raw_xz: Vector2,
	pointer: Vector2, camera: Camera3D, held_id: StringName, release_m: float,
	net: RoadNetwork, live: RoadNode
) -> void:
	if id.is_empty():
		return
	var world_dist := Vector2(position.x, position.z).distance_to(raw_xz)
	var is_held := id == held_id
	var limit := release_m if is_held else NODE_ACQUIRE_M
	if world_dist > limit:
		return
	if absf(position.y - raw.y) > LEVEL_TOLERANCE_M:
		return
	if live != null and not live.segment_ids.is_empty():
		var all_bridge := true
		for raw_id in live.segment_ids:
			var segment := net.get_segment(raw_id)
			if segment == null or not segment.is_bridge:
				all_bridge = false
				break
		if all_bridge:
			return
	if camera.is_position_behind(position):
		return
	var screen := camera.unproject_position(position)
	rows.append({
		"id": id, "position": position, "world_dist": world_dist,
		"screen": screen, "screen_dist": pointer.distance_to(screen), "held": is_held,
	})


func _best_segment(
	net: RoadNetwork, raw: Vector3, pointer: Vector2, camera: Camera3D, m_per_px: float
) -> Dictionary:
	var raw_xz := Vector2(raw.x, raw.z)
	var held_kind := StringName(_held.get("kind", &""))
	var held_id := StringName(_held.get("id", &"")) if held_kind == &"road" else &""
	var rows: Array[Dictionary] = []
	var near := net.nearest_segment(raw_xz, GUIDE_SEARCH_M)
	var fresh_id: StringName = &""
	if not near.is_empty():
		var segment := net.get_segment(StringName(near.get("segment_id", &"")))
		if _segment_eligible(segment, raw, net, Vector2(near.get("point", Vector2.ZERO))):
			fresh_id = segment.id
			var reach := maxf(segment.profile.get_total_width() * 0.5, SEGMENT_MIN_M)
			var is_held := fresh_id == held_id
			var limit := maxf(reach * SEGMENT_RELEASE_FACTOR, RELEASE_MIN_PX * m_per_px) if is_held else reach
			if float(near.get("distance", INF)) <= limit:
				_append_segment_row(rows, segment, Vector2(near.get("point", Vector2.ZERO)), raw, pointer, camera, is_held)
	if held_id != &"" and held_id != fresh_id:
		var held_segment := net.get_segment(held_id)
		if held_segment != null:
			var closest := _closest_on_segment(held_segment, raw_xz)
			if not closest.is_empty():
				var point: Vector2 = closest["point"]
				var reach := maxf(held_segment.profile.get_total_width() * 0.5, SEGMENT_MIN_M)
				var release_m: float = maxf(reach * SEGMENT_RELEASE_FACTOR, RELEASE_MIN_PX * m_per_px)
				if float(closest["distance"]) <= release_m and _segment_eligible(held_segment, raw, net, point):
					_append_segment_row(rows, held_segment, point, raw, pointer, camera, true)
	return _choose_with_hysteresis(rows)


func _append_segment_row(
	rows: Array[Dictionary], segment: RoadSegment, point: Vector2, raw: Vector3,
	pointer: Vector2, camera: Camera3D, is_held: bool
) -> void:
	var pos := Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y)
	if camera.is_position_behind(pos):
		return
	var screen := camera.unproject_position(pos)
	rows.append({
		"id": segment.id, "position": pos, "screen": screen,
		"screen_dist": pointer.distance_to(screen), "held": is_held,
	})


func _closest_on_segment(segment: RoadSegment, xz: Vector2) -> Dictionary:
	if segment == null:
		return {}
	var points := segment.get_plan_polyline(0.5)
	if points.size() < 2:
		return {}
	var best: Dictionary = {}
	var best_distance := INF
	for i in points.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(xz, points[i], points[i + 1])
		var distance := xz.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			best = {"point": closest, "distance": distance}
	return best


func _segment_eligible(segment: RoadSegment, raw: Vector3, _net: RoadNetwork, point: Vector2) -> bool:
	if segment == null or segment.is_bridge or segment.profile == null:
		return false
	if absf(TerrainService.get_height_at(point.x, point.y) - raw.y) > LEVEL_TOLERANCE_M:
		return false
	return true


func _choose_with_hysteresis(rows: Array[Dictionary]) -> Dictionary:
	if rows.is_empty():
		return {}
	var best: Dictionary = {}
	var held: Dictionary = {}
	for row in rows:
		if bool(row.get("held", false)):
			held = row
		if best.is_empty() or _better(row, best):
			best = row
	if not held.is_empty() and best != held:
		if float(held["screen_dist"]) <= float(best["screen_dist"]) + SWITCH_PX:
			return held
	return best


func _better(a: Dictionary, b: Dictionary) -> bool:
	var da := float(a["screen_dist"])
	var db := float(b["screen_dist"])
	if da + TIE_PX < db:
		return true
	if absf(da - db) <= TIE_PX:
		return String(a["id"]) < String(b["id"])
	return false


## Any wrong-height or all-bridge live target under the pointer that the road tool
## would otherwise magnet onto.
func _near_ineligible(net: RoadNetwork, raw: Vector3) -> bool:
	var raw_xz := Vector2(raw.x, raw.z)
	for node in net.get_nodes():
		var world_dist := Vector2(node.position.x, node.position.z).distance_to(raw_xz)
		if world_dist > NODE_ACQUIRE_M:
			continue
		if absf(node.position.y - raw.y) > LEVEL_TOLERANCE_M:
			return true
		if not node.segment_ids.is_empty():
			var all_bridge := true
			for raw_id in node.segment_ids:
				var segment := net.get_segment(raw_id)
				if segment == null or not segment.is_bridge:
					all_bridge = false
					break
			if all_bridge:
				return true
	var near := net.nearest_segment(raw_xz, GUIDE_SEARCH_M)
	if not near.is_empty():
		var segment := net.get_segment(StringName(near.get("segment_id", &"")))
		if segment != null and segment.profile != null:
			var reach := maxf(segment.profile.get_total_width() * 0.5, SEGMENT_MIN_M)
			if float(near.get("distance", INF)) <= reach:
				var point: Vector2 = near.get("point", Vector2.ZERO)
				if segment.is_bridge:
					return true
				if absf(TerrainService.get_height_at(point.x, point.y) - raw.y) > LEVEL_TOLERANCE_M:
					return true
	return false


## Tangent extension of a nearby road, or a line parallel to it through the armed
## start point. Both need the pointer within screen pixels of the guide line.
func _best_guide(
	net: RoadNetwork, snapshot: Dictionary, raw: Vector3, pointer: Vector2, camera: Camera3D
) -> Dictionary:
	if camera == null:
		return {}
	var raw_xz := Vector2(raw.x, raw.z)
	var candidates: Array[Dictionary] = []
	var near := net.nearest_segment(raw_xz, GUIDE_SEARCH_M)
	if near.is_empty():
		return {}
	var segment := net.get_segment(StringName(near.get("segment_id", &"")))
	if segment == null or segment.is_bridge or segment.profile == null:
		return {}
	var tangent: Vector2 = near.get("tangent", Vector2.ZERO)
	if tangent.length_squared() < 0.000001:
		return {}
	tangent = tangent.normalized()
	var base: Vector2 = near.get("point", raw_xz)
	var along := (raw_xz - base).dot(tangent)
	var tangent_xz := base + tangent * along
	if GridManager.is_in_bounds(tangent_xz):
		var screen := _world_screen(camera, tangent_xz, raw.y)
		var dist := pointer.distance_to(screen)
		if dist <= GUIDE_ACQUIRE_PX:
			candidates.append({
				"kind": &"tangent", "id": segment.id, "position": _ground_point(tangent_xz, raw.y),
				"screen_dist": dist,
			})
	var start := _start_position(snapshot)
	if not start.is_empty():
		var start_pos: Vector3 = start["position"]
		var start_xz := Vector2(start_pos.x, start_pos.z)
		var parallel_xz := start_xz + tangent * (raw_xz - start_xz).dot(tangent)
		if GridManager.is_in_bounds(parallel_xz) and parallel_xz.distance_to(start_xz) > 0.2:
			var screen_p := _world_screen(camera, parallel_xz, raw.y)
			var dist_p := pointer.distance_to(screen_p)
			if dist_p <= GUIDE_ACQUIRE_PX:
				candidates.append({
					"kind": &"parallel", "id": segment.id, "position": _ground_point(parallel_xz, raw.y),
					"screen_dist": dist_p,
				})
	if candidates.is_empty():
		return {}
	var best: Dictionary = candidates[0]
	for i in range(1, candidates.size()):
		var row: Dictionary = candidates[i]
		if float(row["screen_dist"]) + TIE_PX < float(best["screen_dist"]):
			best = row
		elif absf(float(row["screen_dist"]) - float(best["screen_dist"])) <= TIE_PX:
			if String(row["kind"]) < String(best["kind"]):
				best = row
	return best


func _start_position(snapshot: Dictionary) -> Dictionary:
	var grips: Variant = snapshot.get("grips", [])
	if grips is Array:
		for raw_row in grips as Array:
			if not (raw_row is Dictionary):
				continue
			var row: Dictionary = raw_row
			var kind := StringName(row.get("kind", &""))
			var role := StringName(row.get("role", &""))
			if kind == &"start" or role == &"start":
				var position: Variant = row.get("position", null)
				if position is Vector3:
					return {"position": position}
	return {}


func _world_screen(camera: Camera3D, xz: Vector2, y: float) -> Vector2:
	return camera.unproject_position(Vector3(xz.x, y, xz.y))


func _ground_point(xz: Vector2, fallback_y: float) -> Vector3:
	var height := TerrainService.get_height_at(xz.x, xz.y)
	if not is_finite(height):
		height = fallback_y
	return Vector3(xz.x, height, xz.y)
