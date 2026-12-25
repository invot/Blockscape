class_name RoadNetwork
extends Node
## The road graph. Owns every mutation and emits EventBus.road_network_changed (the
## owning system emits it — contract §3). RoadService is the read-only facade on top.
## skills/03-roads-geometry.md §1, §5, §6.
##
## Undo is snapshot based: capture_state()/apply_state() round-trip the whole graph
## with stable ids, so a command that splits three roads and places four segments is
## still one exact undo entry. The graph is small (≤ ~500 segments in a 400 m
## district) and this is far cheaper to get right than per-operation inverse patches.

const CELL_SIZE := 20.0
const SNAP_RADIUS_M := 3.0
const MIN_JOIN_ANGLE_DEG := 45.0
## A cubic whose control offset exceeds about half the chord folds back over itself; 0.6 is the
## largest offset that still reads as a bend for every sane chord length.
const MAX_CURVE_BULGE_RATIO := 0.6
## Inclusive boundary: atan/acos noise must not reject a legal 45° corner.
const ANGLE_EPSILON := 0.001
const JACKKNIFE_GUARD_M := 2.0
const MIN_SEGMENT_LENGTH_M := 2.0
const DECK_CLEARANCE_M := 4.0
const PLAN_STEP_M := 0.5
const MIN_CROSSING_GAP_M := 0.5
const MAX_JUNCTION_ELEVATION_MISMATCH := 0.5
const DRAFT_SAMPLE_M := 2.0

const NO_REASON := ""

var _nodes: Dictionary = {} ## StringName -> RoadNode
var _segments: Dictionary = {} ## StringName -> RoadSegment
var _cells: Dictionary = {} ## Vector2i -> Array[StringName]
var _revision: int = 0
var _bumps_suspended := false
## A dry-run copy (CP2.3) must not wake RoadRoot's mesh rebuild or any other listener.
var _emits_enabled := true
var observe_ids := true


# --- reads ------------------------------------------------------------------

func get_revision() -> int:
	return _revision


func get_node_count() -> int:
	return _nodes.size()


func get_segment_count() -> int:
	return _segments.size()


func is_empty() -> bool:
	return _nodes.is_empty() and _segments.is_empty()


func get_road_node(node_id: StringName) -> RoadNode:
	var node: RoadNode = _nodes.get(node_id)
	return node


func get_segment(segment_id: StringName) -> RoadSegment:
	var segment: RoadSegment = _segments.get(segment_id)
	return segment


func get_nodes() -> Array[RoadNode]:
	var out: Array[RoadNode] = []
	for raw in _nodes.values():
		var node: RoadNode = raw
		out.append(node)
	return out


func get_segments() -> Array[RoadSegment]:
	var out: Array[RoadSegment] = []
	for raw in _segments.values():
		var segment: RoadSegment = raw
		out.append(segment)
	return out


## Closest node within `radius`, or null. Node snapping is what keeps the network
## watertight: a click 2.4 m from an existing end reuses that node.
func find_node_within(xz: Vector2, radius: float = SNAP_RADIUS_M) -> RoadNode:
	var best: RoadNode = null
	var best_distance := radius
	for raw in _nodes.values():
		var node: RoadNode = raw
		var distance := xz.distance_to(node.get_position_2d())
		if distance <= best_distance:
			best_distance = distance
			best = node
	return best


## {"segment_id", "distance", "point", "tangent"} or {} inside max_distance.
func nearest_segment(xz: Vector2, max_distance: float = 60.0) -> Dictionary:
	return _nearest(xz, max_distance, false)


## The same for what a lot can face: paths with a surface and garden paths do not count (BM5.1).
func nearest_street(xz: Vector2, max_distance: float = 60.0) -> Dictionary:
	return _nearest(xz, max_distance, true)


func _nearest(xz: Vector2, max_distance: float, streets_only: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := max_distance
	for raw_id in _segments_near(xz, max_distance):
		var segment := get_segment(raw_id)
		if segment == null:
			continue
		if streets_only and (not segment.lot_id.is_empty() or segment.profile != null and segment.profile.is_surfaced()):
			continue
		var points := segment.get_plan_polyline(PLAN_STEP_M)
		if points.size() < 2:
			continue
		for i in points.size() - 1:
			var closest := Geometry2D.get_closest_point_to_segment(xz, points[i], points[i + 1])
			var distance := xz.distance_to(closest)
			if distance <= best_distance:
				best_distance = distance
				var tangent := points[i + 1] - points[i]
				if tangent.length_squared() <= 0.000001:
					continue
				best = {
					"segment_id": raw_id,
					"distance": distance,
					"point": closest,
					"tangent": tangent.normalized(),
				}
	return best


## Curb edges inside `rect` for the lot tools. `a`/`b` are the curb polyline, `side`
## is +1 for the right-hand curb and -1 for the left, chosen so that
## ZoneGeom.road_band(a, b, half_width, side) grows toward the centreline — both
## sides together cover the whole road. `half_width` and `sidewalk_width` are
## published so a consumer never has to look the segment up (CR-010; P1.3 reads them).
func query_edges_in_rect(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return out
	for raw_id in _segments_in_rect(rect):
		var segment := get_segment(raw_id)
		# A garden path is nobody's street.
		if segment == null or segment.profile == null or segment.is_private():
			continue
		var half := segment.profile.get_total_width() * 0.5
		var sidewalk := segment.profile.get_sidewalk_width()
		var points := segment.get_plan_polyline(DRAFT_SAMPLE_M)
		if points.size() < 2:
			continue
		for side_value in [-1.0, 1.0]:
			for i in points.size() - 1:
				var span := points[i + 1] - points[i]
				if span.length_squared() <= 0.000001:
					continue
				var tangent := span.normalized()
				var right := Vector2(-tangent.y, tangent.x)
				var a: Vector2 = points[i] + right * half * side_value
				var b: Vector2 = points[i + 1] + right * half * side_value
				if not _rect_touches_segment(rect, a, b):
					continue
				out.append({
					"segment_id": raw_id,
					"a": a,
					"b": b,
					"side": int(side_value),
					"half_width": half,
					"sidewalk_width": sidewalk,
				})
	return out


# --- mutations --------------------------------------------------------------

func clear() -> void:
	if is_empty():
		return
	_reset()
	_bump()


func add_node(position: Vector3, forced_id: StringName = &"") -> RoadNode:
	var node := _add_node_raw(position, forced_id)
	_bump()
	return node


func add_segment(
	start_node_id: StringName,
	end_node_id: StringName,
	profile: RoadProfile,
	points: PackedVector3Array = PackedVector3Array(),
	forced_id: StringName = &""
) -> RoadSegment:
	var segment := _add_segment_raw(start_node_id, end_node_id, profile, points, forced_id)
	_recompute_uv_origins()
	_bump()
	return segment


## Remove a segment and, by default, the nodes it leaves isolated.
func remove_segment(segment_id: StringName, prune_orphan_nodes: bool = true) -> bool:
	if not _segments.has(segment_id):
		return false
	_remove_segment_raw(segment_id, prune_orphan_nodes)
	_recompute_uv_origins()
	_bump()
	return true


func remove_node(node_id: StringName) -> bool:
	var node := get_road_node(node_id)
	if node == null:
		return false
	for raw_id in node.segment_ids.duplicate():
		_remove_segment_raw(raw_id, false)
	_nodes.erase(node_id)
	_recompute_uv_origins()
	_bump()
	return true


## Split one segment at a plan point. Refuses within the jackknife guard of either
## end so the result is never a useless 0.5 m stub. Returns
## {"ok", "reason", "node_id", "segment_a", "segment_b", "distance"}.
func split_segment(segment_id: StringName, at_xz: Vector2) -> Dictionary:
	var segment := get_segment(segment_id)
	if segment == null:
		return _failure("No such road segment.")
	if segment.is_bridge:
		return _failure("Join a bridge at its ends.")
	var located := _closest_on_segment(segment, at_xz)
	if located.is_empty():
		return _failure("Cannot split this road.")
	var distance := float(located["d"])
	var length := segment.get_length()
	if distance < JACKKNIFE_GUARD_M or length - distance < JACKKNIFE_GUARD_M:
		return _failure("Too close to a junction to split (2 m minimum).")
	var point: Vector2 = located["point"]
	if find_node_within(point, JACKKNIFE_GUARD_M) != null:
		return _failure("Too close to a junction to split (2 m minimum).")
	var out := _split_raw(segment, distance)
	_recompute_uv_origins()
	_bump()
	return out


## A new road may meet two paths closer together than two streets could be (BM5.1).
func _split_for_road(segment_id: StringName, at_xz: Vector2) -> Dictionary:
	var host := get_segment(segment_id)
	if host != null and host.profile != null and host.profile.is_surfaced() and not host.is_bridge:
		var located := _closest_on_segment(host, at_xz)
		if not located.is_empty() and minf(located["d"], host.get_length() - float(located["d"])) > 0.1:
			return _split_raw(host, located["d"])
	return split_segment(segment_id, at_xz)


## Cut a segment `distance` metres from its start, wherever that is (BM5.1).
func _split_raw(segment: RoadSegment, distance: float) -> Dictionary:
	var length := segment.get_length()
	var start_node_id := segment.start_node_id
	var end_node_id := segment.end_node_id
	var profile := segment.profile
	var is_curve := segment.is_curve
	var was_speed := segment.speed_limit_kph
	var was_markings := segment.lane_markings
	var first_points := _sample_between(segment, 0.0, distance)
	var second_points := _sample_between(segment, distance, length)
	var first_curve: Dictionary = {}
	var second_curve: Dictionary = {}
	if segment.is_authored_curve() and first_points.size() >= 2 and second_points.size() >= 2:
		first_curve = RoadCurve.slice_knots(segment.curve_knots, segment.curve_corners,
			segment.curve_tangents, segment.control_points, 0.0, distance,
			first_points[0], first_points[first_points.size() - 1])
		second_curve = RoadCurve.slice_knots(segment.curve_knots, segment.curve_corners,
			segment.curve_tangents, segment.control_points, distance, length,
			second_points[0], second_points[second_points.size() - 1])

	var sample := segment.sample_point(distance)
	var node := _add_node_raw(Vector3(sample.x, sample.y, sample.z))
	_remove_segment_raw(segment.id, false)
	var first := _add_segment_raw(start_node_id, node.id, profile, first_points)
	var second := _add_segment_raw(node.id, end_node_id, profile, second_points)
	first.is_curve = is_curve
	second.is_curve = is_curve
	first.speed_limit_kph = was_speed
	second.speed_limit_kph = was_speed
	first.lane_markings = was_markings
	second.lane_markings = was_markings
	if not first_curve.is_empty():
		first.set_authored(first_curve["curve_knots"], first_curve["curve_corners"], first_curve["curve_tangents"], true)
	if not second_curve.is_empty():
		second.set_authored(second_curve["curve_knots"], second_curve["curve_corners"], second_curve["curve_tangents"], true)
	PathShape.share(segment, distance, first, second)
	if not segment.lane_edits.is_empty():
		first.lane_edits = RoadLaneEdit.remap_for_split(segment.lane_edits, segment.id, first.id, 0.0, distance)
		second.lane_edits = RoadLaneEdit.remap_for_split(segment.lane_edits, segment.id, second.id, distance, length - distance)
	return {
		"ok": true,
		"reason": NO_REASON,
		"node_id": node.id,
		"segment_a": first.id,
		"segment_b": second.id,
		"distance": distance,
	}


## Plan a placement without touching the graph: one call, two consumers (the tool's
## cost preview and RoadCommand). Returns
## {"ok", "reason", "profile", "draft", "break_distances", "crossings",
##  "start_node_id", "start_position", "end_node_id", "end_position",
##  "length_m", "charge_cents", "is_curve"}.
func plan_placement(
	start_node_id: StringName,
	start_position: Vector3,
	end_position: Vector3,
	profile: RoadProfile,
	is_curve: bool = false,
	curve_bulge: float = 0.0,
	end_node_id: StringName = &"",
	curve: Dictionary = {}
) -> Dictionary:
	if profile == null:
		return _plan_failure("No road profile selected.")
	if profile.get_total_width() > RoadProfile.MAX_STREET_WIDTH + 0.0001:
		return _plan_failure("Road too wide. Choose a profile up to 16.8 m.")
	if profile.get_total_width() < RoadProfile.MIN_TOTAL_WIDTH:
		return _plan_failure("Road profile has no width.")
	if not start_node_id.is_empty() and start_node_id == end_node_id:
		return _plan_failure("A road cannot loop back to its own node.")

	var start_node := get_road_node(start_node_id)
	if start_node != null:
		start_position = start_node.position
	var end_node := get_road_node(end_node_id)
	if end_node != null:
		end_position = end_node.position

	var draft := PackedVector3Array()
	var authored: Dictionary = {}
	if curve.is_empty():
		draft = _build_draft(start_position, end_position, is_curve, curve_bulge)
	else:
		var knots: PackedVector3Array = curve.get("knots", PackedVector3Array())
		if knots.size() < 2:
			return _plan_failure("Road too short (2 m minimum).")
		knots = knots.duplicate()
		knots[0] = start_position
		knots[knots.size() - 1] = end_position
		var corners: PackedInt32Array = curve.get("corners", PackedInt32Array())
		var tangents: PackedVector3Array = curve.get("tangents", PackedVector3Array())
		var knot_problem := RoadCurve.validate_knots(knots)
		if not knot_problem.is_empty():
			return _plan_failure(knot_problem)
		draft = RoadCurve.sample(knots, corners, tangents)
		var curve_problem := RoadCurve.validate(draft, profile.get_total_width() * 0.5)
		if not curve_problem.is_empty():
			return _plan_failure(curve_problem)
		authored = {
			"authored": true, "curve_version": RoadCurve.VERSION,
			"curve_knots": knots, "curve_corners": corners, "curve_tangents": tangents,
		}
		is_curve = bool(curve.get("is_curve", true))
	if draft.size() < 2:
		return _plan_failure("Road too short (2 m minimum).")
	var length := _polyline_length(draft)
	if length < MIN_SEGMENT_LENGTH_M:
		return _plan_failure("Road too short (2 m minimum).")
	for point in draft:
		if not GridManager.is_in_bounds(Vector2(point.x, point.z)):
			return _plan_failure("Outside the district.")

	# Starting or ending in the middle of an existing road is a T junction: split that
	# segment and reuse the new node, so a road is never built on top of another.
	var start_split: Dictionary = {}
	var start_split_id: StringName = &""
	if start_node == null:
		start_split = _split_candidate(Vector2(start_position.x, start_position.z))
		if not start_split.is_empty():
			start_split_id = start_split["segment_id"]
			var start_hit: Vector2 = start_split["point"]
			# The new node sits ON the host road, so it takes the host's elevation, not the
			# terrain height under the click: a branch off a road on a hill otherwise arrives
			# metres off the host and its junction is refused.
			var start_point := Vector3(start_hit.x, _host_height(start_split, draft[0].y), start_hit.y)
			start_position = start_point
			if not authored.is_empty():
				var start_knots: PackedVector3Array = authored["curve_knots"]
				start_knots[0] = start_point
				authored["curve_knots"] = start_knots
				draft = RoadCurve.sample(start_knots, authored["curve_corners"], authored["curve_tangents"])
			else:
				draft[0] = start_point
	var end_split: Dictionary = {}
	var end_split_id: StringName = &""
	if end_node == null:
		var end_candidate := _split_candidate(Vector2(end_position.x, end_position.z))
		if not end_candidate.is_empty() and end_candidate["segment_id"] != start_split_id:
			end_split = end_candidate
			end_split_id = end_split["segment_id"]
			var end_hit: Vector2 = end_split["point"]
			var end_point := Vector3(end_hit.x, _host_height(end_split, draft[draft.size() - 1].y), end_hit.y)
			end_position = end_point
			if not authored.is_empty():
				var end_knots: PackedVector3Array = authored["curve_knots"]
				end_knots[end_knots.size() - 1] = end_point
				authored["curve_knots"] = end_knots
				draft = RoadCurve.sample(end_knots, authored["curve_corners"], authored["curve_tangents"])
			else:
				draft[draft.size() - 1] = end_point

	length = _polyline_length(draft)
	if length < MIN_SEGMENT_LENGTH_M:
		return _plan_failure("Road too short (2 m minimum).")
	if not authored.is_empty():
		var split_problem := RoadCurve.validate(draft, profile.get_total_width() * 0.5)
		if not split_problem.is_empty():
			return _plan_failure(split_problem)

	if start_node == null and not start_split.is_empty():
		var start_reason := _split_join_reason(start_split, draft[1] - draft[0])
		if not start_reason.is_empty():
			return _plan_failure(start_reason)
	if end_node == null and not end_split.is_empty():
		var end_reason := _split_join_reason(
			end_split, draft[draft.size() - 2] - draft[draft.size() - 1]
		)
		if not end_reason.is_empty():
			return _plan_failure(end_reason)

	if end_node != null:
		var mismatch := absf(draft[draft.size() - 1].y - end_node.position.y)
		if mismatch > MAX_JUNCTION_ELEVATION_MISMATCH:
			return _plan_failure(
				"Elevation mismatch at the junction (%.2f m > %.2f m)."
				% [mismatch, MAX_JUNCTION_ELEVATION_MISMATCH]
			)

	if start_node != null:
		var departure := _plan_direction(draft[1] - draft[0])
		var reason := _join_angle_reason(start_node, departure)
		if not reason.is_empty():
			return _plan_failure(reason)
	if end_node != null:
		var approach := _plan_direction(draft[draft.size() - 2] - draft[draft.size() - 1])
		var end_reason := _join_angle_reason(end_node, approach)
		if not end_reason.is_empty():
			return _plan_failure(end_reason)

	var crossings := _find_crossings(draft, start_node, end_node, start_split_id, end_split_id)
	for host in [start_split_id, end_split_id]:
		if host != &"" and get_segment(host).is_bridge:
			return _plan_failure("Join a bridge at its ends.")
	for crossing in crossings:
		if get_segment(crossing["segment_id"]).is_bridge:
			return _plan_failure("Join a bridge at its ends.")
		var at := float(crossing["d"])
		if at < JACKKNIFE_GUARD_M or length - at < JACKKNIFE_GUARD_M:
			return _plan_failure("Too close to an existing junction (2 m minimum).")

	var breaks := PackedFloat32Array()
	breaks.append(0.0)
	for crossing in crossings:
		breaks.append(clampf(float(crossing["d"]), 0.0, length))
	breaks.append(length)

	var charge := profile.get_cost_cents(length)
	var result := {
		"ok": true,
		"reason": NO_REASON,
		"profile": profile,
		"draft": draft,
		"break_distances": breaks,
		"crossings": crossings,
		"start_node_id": start_node_id,
		"start_position": start_position,
		"end_node_id": end_node_id,
		"end_position": end_position,
		"length_m": length,
		"charge_cents": charge,
		"is_curve": is_curve,
		"start_split": start_split,
		"end_split": end_split,
	}
	if not authored.is_empty():
		result.merge(authored)
	return result


## One authored-curve edit plan for an existing segment: move a knot, change a corner
## or straighten. Validates and samples through the same canonical sampler as a preview.
func plan_curve_edit(
	segment_id: StringName,
	knots: PackedVector3Array,
	corners := PackedInt32Array(),
	tangents := PackedVector3Array(),
	is_curve := true
) -> Dictionary:
	var segment := get_segment(segment_id)
	if segment == null:
		return _plan_failure("No such road segment.")
	if segment.is_bridge:
		return _plan_failure("Join a bridge at its ends.")
	if knots.size() < 2:
		return _plan_failure("Road too short (2 m minimum).")
	var start_node := get_road_node(segment.start_node_id)
	var end_node := get_road_node(segment.end_node_id)
	if start_node == null or end_node == null:
		return _plan_failure("No such road segment.")
	var fixed := knots.duplicate()
	fixed[0] = start_node.position
	fixed[fixed.size() - 1] = end_node.position
	var knot_problem := RoadCurve.validate_knots(fixed)
	if not knot_problem.is_empty():
		return _plan_failure(knot_problem)
	var points := RoadCurve.sample(fixed, corners, tangents)
	var problem := RoadCurve.validate(points, segment.get_total_width() * 0.5)
	if not problem.is_empty():
		return _plan_failure(problem)
	for point in points:
		if not GridManager.is_in_bounds(Vector2(point.x, point.z)):
			return _plan_failure("Outside the district.")
	var length := _polyline_length(points)
	if length < MIN_SEGMENT_LENGTH_M:
		return _plan_failure("Road too short (2 m minimum).")
	return {
		"ok": true, "reason": NO_REASON, "curve_edit": true, "edited_id": segment_id,
		"source_revision": get_revision(), "profile": segment.profile, "draft": points,
		"length_m": length, "is_curve": is_curve, "authored": true,
		"curve_version": RoadCurve.VERSION, "curve_knots": fixed,
		"curve_corners": corners.duplicate(), "curve_tangents": tangents.duplicate(),
		"charge_cents": 0, "crossings": [], "end_part": true,
	}


## Execute a plan: split every crossed road, then build one segment per chain span.
## Returns false if a split refuses; the caller restores its snapshot.
## One rebuild per placement, not one per intermediate split: a 4-way crossing otherwise rebuilds
## every mesh two or three times inside a single click, and RoadRoot rebuilds the whole network.
func apply_plan(plan: Dictionary) -> bool:
	var was_suspended := _bumps_suspended
	_bumps_suspended = true
	var ok := _apply_plan_steps(plan)
	_bumps_suspended = was_suspended
	_bump()
	return ok


func _apply_plan_steps(plan: Dictionary) -> bool:
	if plan.is_empty() or not bool(plan.get("ok", false)):
		return false
	if plan.has("path"):
		return PathPlan.apply(self, plan)
	var edited_id := StringName(plan.get("edited_id", ""))
	if edited_id != &"":
		var edited := get_segment(edited_id)
		if edited == null or get_revision() != int(plan.get("source_revision", -1)):
			return false
		if plan.get("replace_profile", false):
			_remove_cells(edited_id)
			edited.profile = plan["profile"]
			_insert_cells(edited)
			return true
		if plan.get("curve_edit", false):
			var curve_points: Variant = plan.get("draft")
			if not (curve_points is PackedVector3Array) or (curve_points as PackedVector3Array).size() < 2:
				return false
			var points_edit: PackedVector3Array = (curve_points as PackedVector3Array).duplicate()
			var start_node_edit := get_road_node(edited.start_node_id)
			var end_node_edit := get_road_node(edited.end_node_id)
			if start_node_edit == null or end_node_edit == null:
				return false
			points_edit[0] = start_node_edit.position
			points_edit[points_edit.size() - 1] = end_node_edit.position
			_remove_cells(edited_id)
			edited.control_points = points_edit
			if bool(plan.get("authored", false)) and int(plan.get("curve_version", 0)) == RoadCurve.VERSION:
				edited.set_authored(
					plan.get("curve_knots", PackedVector3Array()),
					plan.get("curve_corners", PackedInt32Array()),
					plan.get("curve_tangents", PackedVector3Array()), true)
			else:
				edited.clear_authored()
			edited.is_curve = bool(plan.get("is_curve", edited.is_curve))
			edited.invalidate()
			_insert_cells(edited)
			_recompute_uv_origins()
			return true
		var moved_id := StringName(plan["moved_node"])
		var tip := get_road_node(moved_id)
		if tip == null or tip.segment_ids.size() != 1 or not edited.has_node(moved_id):
			return false
		# Simple moves retain both IDs and the original direction of travel.
		if plan["end_node_id"] == &"" and plan["end_split"].is_empty() and plan["crossings"].is_empty():
			var points: PackedVector3Array = plan["draft"].duplicate()
			if moved_id == edited.start_node_id:
				points.reverse()
			_remove_cells(edited_id)
			tip.position = plan["end_position"]
			edited.control_points = points
			edited.invalidate()
			_insert_cells(edited)
			_recompute_uv_origins()
			return true
		# A new connection requires the ordinary split/junction machinery.
		_remove_segment_raw(edited_id, false)
		_nodes.erase(moved_id)
	var profile: RoadProfile = plan.get("profile")
	var draft: PackedVector3Array = plan.get("draft")
	var breaks: PackedFloat32Array = plan.get("break_distances")
	var crossings: Array = plan.get("crossings")
	if profile == null or draft.size() < 2 or breaks.size() < 2:
		return false

	var start_node := get_road_node(plan.get("start_node_id", &""))
	if start_node == null:
		var start_split: Dictionary = plan.get("start_split", {})
		if not start_split.is_empty():
			var start_id: StringName = start_split["segment_id"]
			var start_point: Vector2 = start_split["point"]
			var start_result := _split_for_road(start_id, start_point)
			if not bool(start_result.get("ok", false)):
				return false
			start_node = get_road_node(start_result["node_id"])
		else:
			var start_position: Vector3 = plan.get("start_position", Vector3.ZERO)
			start_node = _add_node_raw(start_position)
	if start_node == null:
		return false

	var end_node := get_road_node(plan.get("end_node_id", &""))
	if end_node == null:
		var end_split: Dictionary = plan.get("end_split", {})
		if not end_split.is_empty():
			var end_id: StringName = end_split["segment_id"]
			var end_point: Vector2 = end_split["point"]
			var end_result := _split_for_road(end_id, end_point)
			if not bool(end_result.get("ok", false)):
				return false
			end_node = get_road_node(end_result["node_id"])
		else:
			var end_position: Vector3 = plan.get("end_position", Vector3.ZERO)
			end_node = _add_node_raw(end_position)
	if end_node == null:
		return false

	var chain: Array[StringName] = [start_node.id]
	for raw in crossings:
		var crossing: Dictionary = raw
		var crossing_id: StringName = crossing["segment_id"]
		var crossing_point: Vector2 = crossing["point"]
		var split := _split_for_road(crossing_id, crossing_point)
		if not bool(split.get("ok", false)):
			return false
		chain.append(split["node_id"])
	chain.append(end_node.id)

	if chain.size() < 2:
		return false
	for i in chain.size() - 1:
		var from_distance := breaks[i]
		var to_distance := breaks[i + 1]
		if to_distance - from_distance < 0.01:
			continue
		var points := _slice_points(draft, from_distance, to_distance)
		if points.size() < 2:
			continue
		var segment := _add_segment_raw(chain[i], chain[i + 1], profile, points)
		segment.is_curve = bool(plan.get("is_curve", false))
		segment.is_bridge = bool(plan.get("bridge", false))
		if segment.is_bridge:
			segment.bridge_style = BridgeStructure.style_index(plan.get("bridge_style", 0))
		if bool(plan.get("authored", false)) and int(plan.get("curve_version", 0)) == RoadCurve.VERSION:
			var knot_slice: Dictionary = {}
			if chain.size() == 2:
				knot_slice = plan
			else:
				knot_slice = RoadCurve.slice_knots(
					plan.get("curve_knots", PackedVector3Array()),
					plan.get("curve_corners", PackedInt32Array()),
					plan.get("curve_tangents", PackedVector3Array()),
					draft, from_distance, to_distance, points[0], points[points.size() - 1])
			if not knot_slice.is_empty():
				segment.set_authored(
					knot_slice.get("curve_knots", PackedVector3Array()),
					knot_slice.get("curve_corners", PackedInt32Array()),
					knot_slice.get("curve_tangents", PackedVector3Array()), true)
	_recompute_uv_origins()
	_bump()
	return true


# --- persistence (contract §5b) --------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	return capture_state()


func load_state(state: Dictionary) -> Error:
	apply_state(state)
	return OK


## Deep snapshot with primitives, Packed*Arrays and nested dictionaries only (no
## Resource or Object references). Ids are preserved so undo and save/load restore
## exactly what was there.
## Suppress or restore road_network_changed for a batched or dry-run edit. Returns the
## previous value so a caller can put it back. Used by RoadBatchPlanner (CP2.3) so a
## six-edge batch rebuilds the meshes once, and a scratch copy never emits at all.
func set_emissions_enabled(enabled: bool) -> bool:
	var previous := _emits_enabled
	_emits_enabled = enabled
	return previous


func are_emissions_enabled() -> bool:
	return _emits_enabled


## One coalesced road_network_changed after a batched apply.
func notify_network_changed() -> void:
	_bump()


## A detached copy with the same graph for a dry run (CP2.3): no EventBus emissions.
## The caller owns the returned node and must free() it.
func duplicate_for_dry_run() -> RoadNetwork:
	var copy := RoadNetwork.new()
	copy.set_emissions_enabled(false)
	copy.observe_ids = false
	copy.apply_state(capture_state())
	return copy


func capture_state() -> Dictionary:
	var nodes: Array[Dictionary] = []
	for node in get_nodes():
		var row := {
			"id": String(node.id),
			"pos": [node.position.x, node.position.y, node.position.z],
			"segments": _ids_to_strings(node.segment_ids),
		}
		if node.turnaround_m > 0.0:
			row["turnaround"] = node.turnaround_m
		if not node.junction.is_empty():
			row["junction"] = node.junction.duplicate(true)
		nodes.append(row)
	var segments: Array[Dictionary] = []
	for segment in get_segments():
		var row := {
			"id": String(segment.id),
			"a": String(segment.start_node_id),
			"b": String(segment.end_node_id),
			"curve": segment.is_curve,
			"points": segment.control_points.duplicate(),
			"profile": segment.profile.to_dict() if segment.profile != null else {},
			"markings": segment.lane_markings,
			"speed": segment.speed_limit_kph,
		}
		if segment.is_bridge:
			row["bridge"] = true
			row["bridge_style"] = segment.bridge_style
		if segment.is_authored_curve():
			row["curve_version"] = segment.curve_version
			row["curve_knots"] = segment.curve_knots.duplicate()
			row["curve_corners"] = segment.curve_corners.duplicate()
			row["curve_tangents"] = segment.curve_tangents.duplicate()
		if not segment.lane_edits.is_empty():
			row["lane_edits"] = segment.lane_edits.duplicate(true)
		PathShape.write(segment, row)
		segments.append(row)
	return {"nodes": nodes, "segments": segments}


## Replace the whole graph. Emits one road_network_changed; ids come from the state.
func apply_state(state: Dictionary) -> void:
	_reset()
	for raw in state.get("nodes", []):
		var data: Dictionary = raw
		var id := StringName(data.get("id", ""))
		if id.is_empty():
			continue
		var node := RoadNode.new()
		node.id = id
		var pos: Array = data.get("pos", [0.0, 0.0, 0.0])
		if pos.size() >= 3:
			node.position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		node.turnaround_m = maxf(float(data.get("turnaround", 0.0)), 0.0)
		if data.get("junction", {}) is Dictionary:
			node.junction = (data.get("junction", {}) as Dictionary).duplicate(true)
		_nodes[id] = node

	for raw in state.get("segments", []):
		var data: Dictionary = raw
		var id := StringName(data.get("id", ""))
		if id.is_empty():
			continue
		var segment := RoadSegment.new()
		segment.id = id
		segment.start_node_id = StringName(data.get("a", ""))
		segment.end_node_id = StringName(data.get("b", ""))
		segment.is_curve = bool(data.get("curve", false))
		segment.is_bridge = bool(data.get("bridge", false))
		segment.bridge_style = BridgeStructure.style_index(data.get("bridge_style", 0))
		var points: Variant = data.get("points")
		segment.control_points = points if points is PackedVector3Array else PackedVector3Array()
		var profile_data: Variant = data.get("profile")
		if profile_data is Dictionary and not (profile_data as Dictionary).is_empty():
			segment.profile = RoadProfile.from_dict(profile_data)
		segment.lane_markings = int(data.get("markings", 1))
		segment.speed_limit_kph = float(data.get("speed", 50.0))
		PathShape.read(segment, data)
		var raw_lane_edits: Variant = data.get("lane_edits")
		if raw_lane_edits is Array:
			for raw_row in raw_lane_edits:
				if raw_row is Dictionary:
					segment.lane_edits.append((raw_row as Dictionary).duplicate(true))
		var curve_ver := int(data.get("curve_version", 0))
		var raw_knots: Variant = data.get("curve_knots")
		if curve_ver == RoadCurve.VERSION and raw_knots is PackedVector3Array and (raw_knots as PackedVector3Array).size() >= 2:
			segment.curve_version = RoadCurve.VERSION
			segment.curve_knots = (raw_knots as PackedVector3Array).duplicate()
			var raw_corners: Variant = data.get("curve_corners")
			segment.curve_corners = (raw_corners as PackedInt32Array).duplicate() if raw_corners is PackedInt32Array else PackedInt32Array()
			var raw_tangents: Variant = data.get("curve_tangents")
			segment.curve_tangents = (raw_tangents as PackedVector3Array).duplicate() if raw_tangents is PackedVector3Array else PackedVector3Array()
			if segment.control_points.size() < 2:
				segment.control_points = RoadCurve.sample(segment.curve_knots, segment.curve_corners, segment.curve_tangents)
		else:
			segment.curve_version = 0
		_segments[id] = segment
		var start_node := get_road_node(segment.start_node_id)
		if start_node != null:
			start_node.add_segment(id)
		var end_node := get_road_node(segment.end_node_id)
		if end_node != null and end_node != start_node:
			end_node.add_segment(id)
		_insert_cells(segment)

	if observe_ids:
		for raw_id in _nodes.keys():
			Ids.observe(raw_id)
		for raw_id in _segments.keys():
			Ids.observe(raw_id)
			Ids.observe(_segments[raw_id].path_id)
	_recompute_uv_origins()
	_bump()


# --- internals: graph ------------------------------------------------------

func _reset() -> void:
	_nodes.clear()
	_segments.clear()
	_cells.clear()


func _bump() -> void:
	if _bumps_suspended:
		return
	# The revision is the graph's change counter and always advances with an edit; only the
	# EventBus emission is optional (a dry-run copy or a batched apply).
	_revision += 1
	if _emits_enabled:
		EventBus.road_network_changed.emit()


func _add_node_raw(position: Vector3, forced_id: StringName = &"") -> RoadNode:
	var node := RoadNode.new()
	node.id = forced_id if not forced_id.is_empty() else Ids.next(&"node")
	node.position = position
	_nodes[node.id] = node
	return node


func _add_segment_raw(
	start_node_id: StringName,
	end_node_id: StringName,
	profile: RoadProfile,
	points: PackedVector3Array = PackedVector3Array(),
	forced_id: StringName = &""
) -> RoadSegment:
	var start_node := get_road_node(start_node_id)
	var end_node := get_road_node(end_node_id)
	if start_node == null or end_node == null or start_node == end_node:
		return null
	var segment := RoadSegment.new()
	segment.id = forced_id if not forced_id.is_empty() else Ids.next(&"seg")
	segment.start_node_id = start_node_id
	segment.end_node_id = end_node_id
	segment.profile = profile
	var geometry := points.duplicate()
	if geometry.size() < 2:
		geometry = PackedVector3Array([start_node.position, end_node.position])
	# Watertight joints: the first and last control points ARE the nodes.
	geometry[0] = start_node.position
	geometry[geometry.size() - 1] = end_node.position
	segment.control_points = geometry
	segment.invalidate()
	if profile != null and profile.is_path():
		segment.path_id = segment.id
	_segments[segment.id] = segment
	start_node.add_segment(segment.id)
	end_node.add_segment(segment.id)
	_insert_cells(segment)
	return segment


func _remove_segment_raw(segment_id: StringName, prune_orphan_nodes: bool) -> void:
	var segment := get_segment(segment_id)
	if segment == null:
		return
	_segments.erase(segment_id)
	_remove_cells(segment_id)
	for node_id in [segment.start_node_id, segment.end_node_id]:
		var node := get_road_node(node_id)
		if node == null:
			continue
		node.remove_segment(segment_id)
		if prune_orphan_nodes and node.segment_ids.is_empty():
			_nodes.erase(node_id)


## Dijkstra over segment lengths from the first node. Every segment starts its v
## coordinate at its start node's graph distance, so the texture is continuous along
## the traversal tree and only seams once per graph loop (hidden under a junction).
func _recompute_uv_origins() -> void:
	for segment in get_segments():
		segment.uv_origin_m = 0.0
	if _nodes.is_empty():
		return
	var distance: Dictionary = {}
	var frontier: Array[StringName] = []
	# Surfaced paths (BM5.1) carry no road texture. Counting along them would shift the
	# streets they join.
	var on_street := func(id: StringName) -> bool:
		var road := get_segment(id)
		return road != null and (road.profile == null or not road.profile.is_surfaced())
	var seed: StringName = _nodes.keys()[0]
	for id: StringName in _nodes:
		if _nodes[id].segment_ids.is_empty() or _nodes[id].segment_ids.any(on_street):
			seed = id
			break
	distance[seed] = 0.0
	frontier.append(seed)
	while not frontier.is_empty():
		var best_index := 0
		var best := INF
		for i in frontier.size():
			var value := float(distance[frontier[i]])
			if value < best:
				best = value
				best_index = i
		var current: StringName = frontier[best_index]
		frontier.remove_at(best_index)
		var node := get_road_node(current)
		if node == null:
			continue
		for raw_id in node.segment_ids:
			var segment := get_segment(raw_id)
			if segment == null or not on_street.call(raw_id):
				continue
			var other := segment.get_other_node_id(current)
			if other.is_empty():
				continue
			var candidate := float(distance.get(current, 0.0)) + segment.get_length()
			if not distance.has(other) or candidate < float(distance[other]):
				distance[other] = candidate
				frontier.append(other)
	for segment in get_segments():
		segment.uv_origin_m = float(distance.get(segment.start_node_id, 0.0))


# --- internals: broad phase ------------------------------------------------

func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i(int(floor(point.x / CELL_SIZE)), int(floor(point.y / CELL_SIZE)))


func _insert_cells(segment: RoadSegment) -> void:
	if segment == null:
		return
	var box := segment.get_aabb()
	if box.size == Vector3.ZERO:
		return
	var min_cell := _cell_of(Vector2(box.position.x, box.position.z))
	var max_cell := _cell_of(Vector2(box.end.x, box.end.z))
	for cx in range(min_cell.x, max_cell.x + 1):
		for cz in range(min_cell.y, max_cell.y + 1):
			var cell := Vector2i(cx, cz)
			if not _cells.has(cell):
				_cells[cell] = []
			var bucket: Array = _cells[cell]
			bucket.append(segment.id)


func _remove_cells(segment_id: StringName) -> void:
	var empty_cells: Array[Vector2i] = []
	for cell in _cells.keys():
		var bucket: Array = _cells[cell]
		bucket.erase(segment_id)
		if bucket.is_empty():
			empty_cells.append(cell)
	for cell in empty_cells:
		_cells.erase(cell)


func _segments_in_rect(rect: Rect2) -> Array[StringName]:
	var out: Array[StringName] = []
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return out
	var min_cell := _cell_of(rect.position)
	var max_cell := _cell_of(rect.end)
	for cx in range(min_cell.x, max_cell.x + 1):
		for cz in range(min_cell.y, max_cell.y + 1):
			var cell := Vector2i(cx, cz)
			if not _cells.has(cell):
				continue
			for raw_id in _cells[cell]:
				var segment_id: StringName = raw_id
				if out.has(segment_id):
					continue
				out.append(segment_id)
	return out


func _segments_near(xz: Vector2, radius: float) -> Array[StringName]:
	var box := Rect2(xz - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	return _segments_in_rect(box)


func _rect_touches_segment(rect: Rect2, a: Vector2, b: Vector2) -> bool:
	var segment_box := Rect2(a, Vector2.ZERO).expand(b)
	return segment_box.intersects(rect)


# --- internals: geometry ---------------------------------------------------

## A point sitting on an existing segment, far enough from its ends to split cleanly.
## {"segment_id", "point", "d"} or {} — a click near a node belongs to the node.
func _split_candidate(xz: Vector2) -> Dictionary:
	var near := nearest_segment(xz, 0.6)
	if near.is_empty():
		return {}
	var segment_id: StringName = near["segment_id"]
	var segment := get_segment(segment_id)
	if segment == null:
		return {}
	var point: Vector2 = near["point"]
	if find_node_within(point, JACKKNIFE_GUARD_M) != null:
		return {}
	var located := _closest_on_segment(segment, point)
	if located.is_empty():
		return {}
	var distance := float(located["d"])
	if distance < JACKKNIFE_GUARD_M or segment.get_length() - distance < JACKKNIFE_GUARD_M:
		return {}
	return {"segment_id": segment_id, "point": point, "d": distance}


## The elevation of a split candidate's host road at the split point, or `fallback` (the click's
## own height) when the host cannot answer.
func _host_height(split: Dictionary, fallback: float) -> float:
	var segment := get_segment(split.get("segment_id", &""))
	if segment == null:
		return fallback
	return segment.sample_point(float(split.get("d", 0.0))).y


func _closest_on_segment(segment: RoadSegment, xz: Vector2) -> Dictionary:
	var points := segment.get_plan_polyline(PLAN_STEP_M)
	if points.size() < 2:
		return {}
	var best: Dictionary = {}
	var best_distance := INF
	var travelled := 0.0
	for i in points.size() - 1:
		var span := points[i + 1] - points[i]
		var span_length := span.length()
		if span_length <= 0.000001:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(xz, points[i], points[i + 1])
		var distance := xz.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			best = {
				"distance": distance,
				"point": closest,
				"d": travelled + points[i].distance_to(closest),
			}
		travelled += span_length
	return best


## Plan-space copy of the placement draft (contract §14.3): ONE formula, two callers.
## Straight is exactly two points. A curve is a cubic Bezier whose controls sit `bulge`
## off the chord at 1/3 and 2/3, clamped to 60 % of the chord, sampled every 2 m with at
## least 4 steps. `RoadDraftMath` in lane P mirrors it; CP2.3's parity test compares them.
static func sample_draft_2d(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not is_curve:
		out.append(a)
		out.append(b)
		return out
	var chord := b - a
	var length := chord.length()
	if length < 0.001:
		out.append(a)
		out.append(b)
		return out
	var direction := chord / length
	var clamped := clampf(bulge, -length * MAX_CURVE_BULGE_RATIO, length * MAX_CURVE_BULGE_RATIO)
	var normal := Vector2(-direction.y, direction.x)
	var control_a := a + chord / 3.0 + normal * clamped
	var control_b := a + chord * (2.0 / 3.0) + normal * clamped
	var steps := maxi(4, int(ceil(length / DRAFT_SAMPLE_M)))
	for i in steps + 1:
		var t := float(i) / float(steps)
		out.append(_cubic_bezier_2d(a, control_a, control_b, b, t))
	return out


static func _cubic_bezier_2d(a: Vector2, b: Vector2, c: Vector2, d: Vector2, t: float) -> Vector2:
	var inverse := 1.0 - t
	return (
		a * (inverse * inverse * inverse)
		+ b * (3.0 * inverse * inverse * t)
		+ c * (3.0 * inverse * t * t)
		+ d * (t * t * t)
	)


## The 3D draft is `sample_draft_2d` lifted onto the straight start->end grade, so the
## plan view and the built centreline cannot drift apart.
func _build_draft(start: Vector3, end: Vector3, is_curve: bool, bulge: float) -> PackedVector3Array:
	var flat := sample_draft_2d(
		Vector2(start.x, start.z), Vector2(end.x, end.z), is_curve, bulge
	)
	var out := PackedVector3Array()
	var last := flat.size() - 1
	for i in flat.size():
		var t := 0.0 if last <= 0 else float(i) / float(last)
		out.append(Vector3(flat[i].x, lerpf(start.y, end.y, t), flat[i].y))
	return out


## A branch that starts or ends on another road's *span* must clear the same 45° rule as a branch
## at a node. The host passes through the split point in both directions, so both halves count:
## without this a 5° branch could be laid along a street's centreline and every later consumer
## (frontage, mobility) would inherit the sliver.
func _split_join_reason(split: Dictionary, away: Vector3) -> String:
	var segment := get_segment(split.get("segment_id", &""))
	if segment == null:
		return NO_REASON
	var direction := Vector2(away.x, away.z)
	if direction.length_squared() <= 0.000001:
		return NO_REASON
	direction = direction.normalized()
	var tangent := segment.sample_tangent(float(split.get("d", 0.0)))
	var flat := Vector2(tangent.x, tangent.z)
	if flat.length_squared() <= 0.000001:
		return NO_REASON
	flat = flat.normalized()
	for sign_value in [1.0, -1.0]:
		var half: Vector2 = flat * sign_value
		var angle := rad_to_deg(acos(clampf(direction.dot(half), -1.0, 1.0)))
		if angle < MIN_JOIN_ANGLE_DEG - ANGLE_EPSILON:
			return "Angle too acute (<45°)"
	return NO_REASON


func _join_angle_reason(node: RoadNode, away: Vector2) -> String:
	if away.length_squared() <= 0.000001:
		return NO_REASON
	var departure := Vector3(away.x, 0.0, away.y)
	for raw_id in node.segment_ids:
		var segment := get_segment(raw_id)
		if segment == null:
			continue
		var other := get_road_node(segment.get_other_node_id(node.id))
		if other == null:
			continue
		var angle := Geom2D.interior_angle_deg(node.position, other.position, node.position + departure)
		if angle < MIN_JOIN_ANGLE_DEG - ANGLE_EPSILON:
			return "Angle too acute (<45°)"
	return NO_REASON


func _find_crossings(
	draft: PackedVector3Array,
	start_node: RoadNode,
	end_node: RoadNode,
	skip_a: StringName = &"",
	skip_b: StringName = &""
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var flat := PackedVector2Array()
	for point in draft:
		flat.append(Vector2(point.x, point.z))
	var cumulative := _cumulative_2d(flat)
	var bounds := Rect2(flat[0], Vector2.ZERO).expand(flat[0])
	for point in flat:
		bounds = bounds.expand(point)
	# A dead-straight draft has a zero-area box, and a road running exactly along its edge only
	# touches it on a line: grow the query so the host segment's cell is actually returned.
	bounds = bounds.grow(PLAN_STEP_M * 0.5)
	var seen: Dictionary = {}
	for raw_id in _segments_in_rect(bounds):
		var segment := get_segment(raw_id)
		if segment == null:
			continue
		if raw_id == skip_a or raw_id == skip_b:
			continue
		if start_node != null and segment.has_node(start_node.id):
			continue
		if end_node != null and segment.has_node(end_node.id):
			continue
		var other_points := segment.get_plan_polyline(PLAN_STEP_M)
		if other_points.size() < 2:
			continue
		var other_cumulative := _cumulative_2d(other_points)
		var other_length := segment.get_length()
		var found := false
		for i in flat.size() - 1:
			if found:
				break
			for j in other_points.size() - 1:
				var hit: Variant = Geometry2D.segment_intersects_segment(
					flat[i], flat[i + 1], other_points[j], other_points[j + 1]
				)
				if hit == null:
					continue
				var point: Vector2 = hit
				var along := cumulative[i] + flat[i].distance_to(point)
				var along_other := other_cumulative[j] + other_points[j].distance_to(point)
				if along_other < JACKKNIFE_GUARD_M or other_length - along_other < JACKKNIFE_GUARD_M:
					continue
				if seen.has(raw_id) and absf(float(seen[raw_id]) - along) < MIN_CROSSING_GAP_M:
					continue
				var host_y := segment.sample_point(along_other * other_length / maxf(other_cumulative[-1], 0.001)).y
				var t := flat[i].distance_to(point) / maxf(flat[i].distance_to(flat[i + 1]), 0.001)
				if segment.is_bridge and host_y - lerpf(draft[i].y, draft[i + 1].y, t) >= DECK_CLEARANCE_M:
					continue
				seen[raw_id] = along
				out.append({
					"segment_id": raw_id,
					"d": along, "host_y": host_y,
					"point": point,
				})
				found = true
				break
			if found:
				break
	out.sort_custom(func(a, b) -> bool: return float(a["d"]) < float(b["d"]))
	return out


## Samples a slice of a *built* segment along its real arc length, so splitting conserves
## `get_length()` (Curve3D smooths between control points; slicing the control polyline would
## drift by a few centimetres on a curve).
func _sample_between(segment: RoadSegment, from_distance: float, to_distance: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var span := to_distance - from_distance
	if span <= 0.0:
		return out
	var steps := maxi(2, int(ceil(span / PLAN_STEP_M)) + 1)
	for i in steps:
		out.append(segment.sample_point(from_distance + span * float(i) / float(steps - 1)))
	return out


func _slice_points(points: PackedVector3Array, from_distance: float, to_distance: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if points.size() < 2:
		return points.duplicate()
	var cumulative := PackedFloat32Array([0.0])
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
		cumulative.append(total)
	if total <= 0.0001:
		return points.duplicate()
	var from_clamped := clampf(from_distance, 0.0, total)
	var to_clamped := clampf(to_distance, 0.0, total)
	out.append(_point_at_distance(points, cumulative, from_clamped))
	for i in points.size():
		if cumulative[i] > from_clamped + 0.0001 and cumulative[i] < to_clamped - 0.0001:
			out.append(points[i])
	out.append(_point_at_distance(points, cumulative, to_clamped))
	return out


func _point_at_distance(
	points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float
) -> Vector3:
	var total := cumulative[cumulative.size() - 1]
	if distance <= 0.0:
		return points[0]
	if distance >= total:
		return points[points.size() - 1]
	for i in range(1, points.size()):
		if cumulative[i] >= distance:
			var span := cumulative[i] - cumulative[i - 1]
			if span <= 0.000001:
				return points[i]
			var ratio := (distance - cumulative[i - 1]) / span
			return points[i - 1].lerp(points[i], ratio)
	return points[points.size() - 1]


func _polyline_length(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
	return total


func _cumulative_2d(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0])
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
		out.append(total)
	return out


func _plan_direction(vector: Vector3) -> Vector2:
	return Vector2(vector.x, vector.z)


func _ids_to_strings(ids: Array[StringName]) -> Array:
	var out: Array = []
	for id in ids:
		out.append(String(id))
	return out


func _failure(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


func _plan_failure(reason: String) -> Dictionary:
	var out := _failure(reason)
	out["ok"] = false
	return out
