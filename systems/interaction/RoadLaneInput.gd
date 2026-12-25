class_name RoadLaneInput
extends RefCounted
## Wave 4 RB4.4: outside grip candidates, screen-space hit slop, stable ties,
## mode hysteresis along the curved host and click-only gesture state.
## Pure helpers: no live graph or money writes. H reads the same fields through
## ToolService.road_lane_snapshot().

const HANDLE_HIT_PX := 32.0

const OUTSIDE_M := 0.7

## The handles on screen. InteractionController sets them, the lane overlay draws them.
static var shown: Array[Dictionary] = []
const MODE_OUT_PX := 24.0
const MODE_IN_PX := 12.0
const MODE_FOLLOW := &"follow"
const MODE_BRANCH := &"branch"
const ARRIVAL_CONTINUE := &"continue"
const ARRIVAL_MERGE := &"merge"


static func _project(project: Callable, world: Vector3) -> Vector2:
	if not project.is_valid():
		return Vector2(world.x, world.z)
	var value: Variant = project.call(world)
	return value if value is Vector2 else Vector2.ZERO


## Both sides of each nearby editable node plus a hollow mid-road station.
## The selected road keeps its handles at all zooms; when `selected_id` is empty
## all drivable segments are offered. Stable IDs break equal-distance ties.
static func collect_handles(network: RoadNetwork, project: Callable, selected_id: StringName = &"") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if network == null:
		return out
	for segment in network.get_segments():
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		if segment.is_private():
			continue
		if not selected_id.is_empty() and segment.id != selected_id:
			continue
		var length := segment.get_length()
		if length < 2.0:
			continue
		var width := RoadLaneEdit.lane_width_for(segment)
		var stations: Array[Dictionary] = [
			{"kind": "node", "station_m": 0.0, "node_id": segment.start_node_id},
			{"kind": "node", "station_m": length, "node_id": segment.end_node_id},
			{"kind": "mid", "station_m": length * 0.5, "node_id": &""},
		]
		for entry in stations:
			var station_m := float(entry["station_m"])
			var frame := RoadLaneEdit.frame_at(segment, station_m)
			var xz: Vector2 = frame["xz"]
			var right: Vector2 = frame["right"]
			for side in [-1, 1]:
				var offset := RoadLaneEdit.offset_for(segment, side, width)
				# Just outside the pavement, clear of parked cars and of the road's own middle.
				var out_m := float(side) * maxf(absf(offset), segment.get_total_width() * 0.5 + OUTSIDE_M)
				var world := Vector3(xz.x + right.x * out_m, (frame["pos"] as Vector3).y, xz.y + right.y * out_m)
				var screen := _project(project, world)
				var kind := str(entry["kind"])
				var side_word := "right" if side > 0 else "left"
				var id := StringName("%s:%s:%s:%s" % [String(segment.id), kind, str(int(station_m * 10.0)), side_word])
				out.append({
					"id": id, "segment_id": segment.id, "station_m": station_m,
					"side": side, "kind": kind, "node_id": entry["node_id"],
					"world": world, "screen": screen, "width": width,
					"offset_m": offset, "screen_radius_px": HANDLE_HIT_PX,
					"available": true, "reason": "",
					"label": "Add lane on the %s side" % side_word,
				})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["id"]) < String(b["id"]))
	return out


## Nearest handle within the 32 logical pixel radius. Locked side filters first;
## equal distances use the stable handle ID.
static func hit_test(handles: Array[Dictionary], pointer_screen: Vector2, locked_side: int = 0) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	for raw in handles:
		var handle: Dictionary = raw
		if locked_side != 0 and int(handle.get("side", 0)) != locked_side:
			continue
		if not bool(handle.get("available", true)):
			continue
		var screen: Vector2 = handle.get("screen", Vector2.ZERO)
		var dist := screen.distance_to(pointer_screen)
		if dist > HANDLE_HIT_PX + 0.0001:
			continue
		if best.is_empty() or dist < best_dist - 0.0001:
			best = handle
			best_dist = dist
		elif absf(dist - best_dist) <= 0.0001 and String(handle["id"]) < String(best["id"]):
			best = handle
			best_dist = dist
	return {"hit": not best.is_empty(), "handle": best, "distance_px": best_dist if not best.is_empty() else 0.0}


## Distance from the centreline, signed outward on the chosen side. Positive is
## away from the host; the right vector comes from the sampled curved host.
static func signed_displacement(segment: RoadSegment, station_m: float, side: int, pointer_world_xz: Vector2) -> float:
	if segment == null:
		return 0.0
	var frame := RoadLaneEdit.frame_at(segment, station_m)
	var xz: Vector2 = frame["xz"]
	var right: Vector2 = frame["right"]
	return (pointer_world_xz - xz).dot(right) * float(signi(side) if side != 0 else 1)


## Hysteresis with an explicit mode lock. Follow stays until the pointer is more
## than 24 logical pixels beyond the predicted outer edge; Branch returns inside
## 12 pixels of that edge. Following the curved host keeps both distances local.
static func resolve_mode(pointer_offset_px: float, outer_edge_px: float, previous_mode: StringName = MODE_FOLLOW, mode_lock: StringName = &"") -> StringName:
	if mode_lock == MODE_FOLLOW or mode_lock == MODE_BRANCH:
		return mode_lock
	var beyond := pointer_offset_px - outer_edge_px
	if previous_mode == MODE_BRANCH:
		return MODE_BRANCH if beyond >= MODE_IN_PX else MODE_FOLLOW
	return MODE_BRANCH if beyond > MODE_OUT_PX else MODE_FOLLOW


static func arrival_from_action(action: StringName) -> StringName:
	match action:
		&"merge", &"Merge into lane":
			return ARRIVAL_MERGE
		&"continue", &"Continue beside", &"follow":
			return ARRIVAL_CONTINUE
	return &""


## Start a pointer gesture. Returns a plain state dictionary with capture set
## only when a handle was hit within the hit slop.
static func begin_gesture(network: RoadNetwork, project: Callable, selected_id: StringName, pointer_screen: Vector2, pointer_world_xz: Vector2) -> Dictionary:
	var handles := collect_handles(network, project, selected_id)
	var picked := hit_test(handles, pointer_screen)
	var state := {
		"active": false, "capture": false, "lost_focus": false, "cancelled": false,
		"handle_id": &"", "segment_id": selected_id, "side": 0, "station_m": 0.0,
		"mode": MODE_FOLLOW, "mode_lock": &"", "arrival": ARRIVAL_CONTINUE,
		"handles": handles, "pointer_screen": pointer_screen, "pointer_world_xz": pointer_world_xz,
		"displacement_m": 0.0, "displacement_px": 0.0, "reason": "",
	}
	if not bool(picked["hit"]):
		state["reason"] = "No lane handle within 32 px."
		return state
	var handle: Dictionary = picked["handle"]
	state["active"] = true
	state["capture"] = true
	state["handle_id"] = handle["id"]
	state["segment_id"] = handle["segment_id"]
	state["side"] = int(handle["side"])
	state["station_m"] = float(handle["station_m"])
	state["kind"] = handle["kind"]
	state["width"] = float(handle.get("width", 3.4))
	return state


## Update an active gesture. Re-projects handles every call, so zooming during a
## capture keeps the same handle and side.
static func update_gesture(network: RoadNetwork, project: Callable, state: Dictionary, pointer_screen: Vector2, pointer_world_xz: Vector2) -> Dictionary:
	if not bool(state.get("active", false)) or bool(state.get("lost_focus", false)):
		return state
	state["pointer_screen"] = pointer_screen
	state["pointer_world_xz"] = pointer_world_xz
	var segment_id := StringName(str(state.get("segment_id", "")))
	var segment := network.get_segment(segment_id) if network != null else null
	if segment == null:
		state["reason"] = "The selected road no longer exists."
		state["active"] = false
		state["capture"] = false
		return state
	var station_m := float(state.get("station_m", 0.0))
	var side := int(state.get("side", 1))
	var handles := collect_handles(network, project, segment_id)
	state["handles"] = handles
	var frame := RoadLaneEdit.frame_at(segment, station_m)
	var xz: Vector2 = frame["xz"]
	var right: Vector2 = frame["right"]
	var sign_side := float(signi(side) if side != 0 else 1)
	var displacement_m := signed_displacement(segment, station_m, side, pointer_world_xz)
	state["displacement_m"] = displacement_m
	var center_px := _project(project, (frame["pos"] as Vector3))
	var outer_world := Vector3(xz.x + right.x * float(state.get("width", RoadLaneEdit.lane_width_for(segment))) * 0.5 * sign_side,
		(frame["pos"] as Vector3).y, xz.y + right.y * float(state.get("width", RoadLaneEdit.lane_width_for(segment))) * 0.5 * sign_side)
	var outer_px := _project(project, outer_world).distance_to(center_px)
	var pointer_px := pointer_screen.distance_to(center_px)
	var mode := resolve_mode(pointer_px, outer_px, StringName(str(state.get("mode", MODE_FOLLOW))), StringName(str(state.get("mode_lock", ""))))
	state["mode"] = mode
	state["displacement_px"] = pointer_px - outer_px
	state["outer_edge_px"] = outer_px
	return state


## Click-only actions keep working without a drag: lock the mode, flip side,
## choose the arrival separately, or cancel. Locked modes never auto-switch.
static func gesture_intent(state: Dictionary, action: StringName) -> Dictionary:
	if action == &"cancel" or action == &"escape":
		state["active"] = false
		state["capture"] = false
		state["cancelled"] = true
		return state
	if action == &"focus_lost":
		state["active"] = false
		state["capture"] = false
		state["lost_focus"] = true
		state["cancelled"] = true
		return state
	if action == &"lock_follow":
		state["mode_lock"] = MODE_FOLLOW
		state["mode"] = MODE_FOLLOW
		return state
	if action == &"lock_branch":
		state["mode_lock"] = MODE_BRANCH
		state["mode"] = MODE_BRANCH
		return state
	if action == &"unlock":
		state["mode_lock"] = &""
		return state
	if action == &"flip":
		state["side"] = -int(state.get("side", 1))
		return state
	var arrival := arrival_from_action(action)
	if not arrival.is_empty():
		state["arrival"] = arrival
	return state


static func end_gesture(state: Dictionary) -> Dictionary:
	if not bool(state.get("active", false)):
		return state
	state["active"] = false
	state["capture"] = false
	return state
