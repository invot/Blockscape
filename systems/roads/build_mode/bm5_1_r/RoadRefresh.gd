class_name RoadRefresh
extends RefCounted
## Rebuilds only the streets and junctions an edit changed (BM5.1). Before, every edit beside
## a street rebuilt all of them: about 0.9 s in a district with 300 buildings.
##
## For each piece it keeps a print of everything its mesh is made from. The ground counts by
## its height under the piece, not by the rectangle of an edit, so building on a lot leaves
## the street beside it alone.
##
## While the terrain brush is held (BM11.6) the ground changes every frame: then the streets
## follow a few times a second, and the traffic once, after the stroke. What is left to do is
## kept, so the last run ends where a run for every edit would.

## An edited rectangle this near a piece makes it look at its ground again.
const GROUND_MARGIN_M := 1.5
## Other roads look at the height of asphalt only to tell a bridge from a crossing.
const LEVEL_STEP_M := 0.05
## Cutting a street elsewhere moves the start of this one's texture by rounding only.
const UV_SLACK_M := 0.02
## Pause between two runs in a stroke, and at least this many times what the last one took.
const STROKE_PAUSE_MS := 250
const STROKE_REST := 10

var _root: RoadRoot
var _nodes := {} ## id -> {print, ground, rect, reach, raise, instance, mask, arms}
var _segments := {} ## id -> {print, ground, rect, mask, street}
## Pieces built in the last run, for tests and the probe.
var last_nodes := 0
var last_segments := 0
## Held back during a stroke: changed ground, curbs to cut again, and the traffic.
var _waiting: Array[Rect2] = []
var _curbs := {}
var _traffic_waits := false
var _next_ms := 0


func _init(root: RoadRoot) -> void:
	_root = root


## Forget every mesh; the next run builds all of them.
func clear() -> void:
	_nodes.clear()
	_segments.clear()
	_waiting.clear()
	_curbs.clear()


## `areas`: where the ground changed. The network is compared by itself.
func run(areas: Array[Rect2] = []) -> void:
	_waiting.append_array(areas)
	if not areas.is_empty() and _is_stroke_live():
		if not _is_watching():
			_root.get_tree().process_frame.connect(_on_frame)
			_next_ms = Time.get_ticks_msec() + STROKE_PAUSE_MS
		_curbs.merge(_root._curb_dirty)
		_root._curb_dirty.clear()
		return
	_run_now(true)


func _is_stroke_live() -> bool:
	var tool := ToolService.get_active_tool()
	return _root.is_inside_tree() and tool != null and tool.tool_id == &"terrain_brush" and tool.is_armed()


func _is_watching() -> bool:
	return _root.is_inside_tree() and _root.get_tree().process_frame.is_connected(_on_frame)


func _on_frame() -> void:
	var live := _is_stroke_live()
	if live and (_waiting.is_empty() or Time.get_ticks_msec() < _next_ms):
		return
	if not live:
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_on_frame)
		if not _root.is_inside_tree():
			return
	var began := Time.get_ticks_msec()
	_root._rebuilding = true
	_run_now(not live)
	_root._rebuilding = false
	_root._queue_curb_rebuild()
	_next_ms = Time.get_ticks_msec() + maxi(STROKE_PAUSE_MS, (Time.get_ticks_msec() - began) * STROKE_REST)


func _run_now(with_traffic: bool) -> void:
	var areas := _waiting
	_waiting = []
	_root._curb_dirty.merge(_curbs)
	_curbs = {}
	var network := _root.network
	var ground := RoadRoot.ground_sampler()
	var dirty_nodes := {}
	var dirty_segments := {}
	var facts_of_nodes := {}
	var facts_of_segments := {}
	var cuts: Array[Rect2] = [] # where asphalt came, moved or went
	var streets_changed := false

	for id: StringName in _nodes.keys():
		if network.get_road_node(id) == null:
			streets_changed = streets_changed or bool(_nodes[id]["arms"])
			_drop_node(id, cuts)
	for id: StringName in _segments.keys():
		if network.get_segment(id) == null:
			streets_changed = streets_changed or bool(_segments[id]["street"])
			_drop_segment(id, cuts)

	# Junctions first: they say how far each street is cut back and lifted.
	# Where a street only goes on, its two pieces meet at one height: that needs the slabs.
	var joints: Array[RoadNode] = []
	for node in network.get_nodes():
		if StreetHeights.is_joint(node, StreetZones.arms(network, node)):
			joints.append(node)
			_root._aprons.erase(node.id)
			continue
		var facts := _facts_of_node(node)
		facts_of_nodes[node.id] = facts
		var known: Dictionary = _nodes.get(node.id, {})
		if known.is_empty() or known["print"] != facts:
			dirty_nodes[node.id] = true
		elif known["ground"] != 0 and _touches(areas, known["rect"]) and _ground_of_node(node, ground) != known["ground"]:
			dirty_nodes[node.id] = true
	for id: StringName in dirty_nodes:
		_build_node(network.get_road_node(id), facts_of_nodes[id], ground, cuts)
		streets_changed = streets_changed or bool(_nodes[id]["arms"])
	var slabs := dirty_nodes.duplicate()
	for node in joints:
		var facts := hash([_facts_of_node(node), StreetZones.arms(network, node).map(func(arm: RoadSegment) -> float:
			return RoadRoot.trim_at(arm, arm.get_other_node_id(node.id), _root._aprons))])
		facts_of_nodes[node.id] = facts
		var known: Dictionary = _nodes.get(node.id, {})
		if known.is_empty() or known["print"] != facts \
				or _touches(areas, known["rect"]) and _ground_of_node(node, ground) != known["ground"]:
			dirty_nodes[node.id] = true
	for id: StringName in dirty_nodes:
		if slabs.has(id):
			continue
		_build_node(network.get_road_node(id), facts_of_nodes[id], ground, cuts)
		streets_changed = streets_changed or bool(_nodes[id]["arms"])

	var curbs := _root._curb_signatures_now()
	for segment in network.get_segments():
		if segment.profile != null and segment.profile.is_surfaced():
			if _segments.has(segment.id): # an old walk that got a new surface
				_drop_segment(segment.id, cuts)
			continue
		var facts := _facts_of_segment(segment)
		facts_of_segments[segment.id] = facts
		var known: Dictionary = _segments.get(segment.id, {})
		if known.is_empty() or known["print"] != facts or absf(float(known["uv"]) - segment.uv_origin_m) > UV_SLACK_M \
				or str(curbs.get(segment.id, "")) != str(_root._curb_signatures.get(segment.id, "")):
			dirty_segments[segment.id] = true
		elif _touches(areas, known["rect"]) and _ground_of_segment(segment, ground) != known["ground"]:
			dirty_segments[segment.id] = true
		if dirty_segments.has(segment.id):
			_mark_asphalt(segment, cuts)

	# Whatever lies across changed asphalt is cut again.
	if not cuts.is_empty():
		for id: StringName in _nodes:
			if not dirty_nodes.has(id) and _nodes[id]["instance"] != null and _touches(cuts, _nodes[id]["rect"], 0.0):
				dirty_nodes[id] = true
				_build_node(network.get_road_node(id), facts_of_nodes[id], ground, [])
		for id: StringName in facts_of_segments:
			if not dirty_segments.has(id) and _touches(cuts, _segments[id]["rect"], 0.0):
				dirty_segments[id] = true
	for id: StringName in dirty_nodes:
		_clip_node(id)
	for id: StringName in dirty_segments:
		var segment := network.get_segment(id)
		_build_street(segment, facts_of_segments[id], ground)
		streets_changed = streets_changed or bool(_segments[id]["street"])
		_root._curb_dirty.erase(id)
	_root._curb_signatures = curbs
	last_nodes = dirty_nodes.size()
	last_segments = dirty_segments.size()
	_traffic_waits = _traffic_waits or streets_changed
	if _traffic_waits and with_traffic:
		_traffic_waits = false
		_root._traffic.junction_raises = _root._raises
		_root._traffic.rebuild(network, _root._aprons)


# --- junctions -----------------------------------------------------------------


func _facts_of_node(node: RoadNode) -> int:
	var facts := [node.position, node.turnaround_m, node.junction, GridManager.border, GridManager.get_bounds()]
	for segment in StreetZones.arms(_root.network, node):
		facts.append_array([segment.id, segment.control_points, segment.start_node_id == node.id, segment.is_curve,
			segment.is_bridge, segment.profile.signature() if segment.profile != null else ""])
	return hash(facts)


func _ground_of_node(node: RoadNode, ground: Callable) -> int:
	if not ground.is_valid():
		return 0
	var arms := StreetZones.arms(_root.network, node)
	if arms.size() == 1 and RoadRoot.approach_direction(arms[0], node.position) != Vector3.ZERO:
		# The strip that goes on past the border starts at this height.
		var start := PackedVector3Array([node.position])
		RoadMeshBuilder.drape(start, PackedVector3Array([RoadRoot.approach_direction(arms[0], node.position).cross(Vector3.UP)]),
			arms[0].get_total_width(), ground)
		return hash(start)
	if StreetHeights.is_joint(node, arms):
		return hash(_joint_raise(node, arms))
	if arms.is_empty() or not RoadIntersectionBuilder.needs_slab(node, arms):
		return 0
	var shape := StreetZones.junction(node, arms)
	if (shape["pavement"] as PackedVector2Array).size() < 3:
		return 0
	var heights := RoadIntersectionBuilder.surface_height(shape["pavement"], shape["sidewalk"], node.position.y, ground)
	return hash([heights, RoadIntersectionBuilder.head_profile(node, arms, float(heights["y"]), ground)])


func _joint_raise(node: RoadNode, arms: Array[RoadSegment]) -> float:
	return StreetHeights.joint_raise(node, arms, func(far: StringName) -> float:
		return maxf(float(_root._aprons.get(far, 0.0)) - RoadRoot.APRON_OVERLAP_M, 0.0))


func _build_node(node: RoadNode, facts: int, ground: Callable, cuts: Array[Rect2]) -> void:
	var id := node.id
	var known: Dictionary = _nodes.get(id, {})
	_free_node(known)
	var before := _root.meshes.get_child_count()
	var built := _root._build_junction(node, ground)
	var instance: MeshInstance3D = built.get("instance")
	var arms := StreetZones.arms(_root.network, node)
	if StreetHeights.is_joint(node, arms):
		built["raise"] = _joint_raise(node, arms)
	var extra: Array[Node] = [] # the strip that carries a street on past the border
	for i in range(before, _root.meshes.get_child_count()):
		if _root.meshes.get_child(i) != instance:
			extra.append(_root.meshes.get_child(i))
	for pair: Array in [[_root._aprons, "reach"], [_root._raises, "raise"]]:
		if float(built[pair[1]]) > 0.0:
			pair[0][id] = float(built[pair[1]])
		else:
			pair[0].erase(id)
	var owner := StringName("junction_%s" % id)
	var height := node.position.y + float(built["raise"])
	var asphalt := hash([built.get("pavement", PackedVector2Array()), roundi(height / LEVEL_STEP_M)])
	var moved: bool = int(known.get("mask", 0)) != asphalt
	if moved:
		cuts.append_array(_root._mask.bounds_of(owner))
	_root._mask.remove(owner)
	if instance != null:
		_root._mask.add(built["pavement"], height, owner)
	if moved:
		cuts.append_array(_root._mask.bounds_of(owner))
	var rect := Rect2(node.get_position_2d(), Vector2.ZERO).grow(12.0)
	if instance != null:
		var box := instance.mesh.get_aabb()
		rect = Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	_nodes[id] = {"print": facts, "ground": _ground_of_node(node, ground), "rect": rect, "reach": built["reach"],
		"raise": built["raise"], "instance": instance, "mask": asphalt, "extra": extra,
		"arms": not arms.is_empty()}


func _clip_node(id: StringName) -> void:
	var instance: MeshInstance3D = _nodes[id]["instance"]
	if instance == null:
		return
	var clipped := _root._mask.clip_mesh(instance.mesh as ArrayMesh,
		[RoadIntersectionBuilder.SURFACE_SIDEWALK], [StringName(instance.name)])
	if clipped != instance.mesh:
		instance.mesh = clipped
		_root._apply_junction_materials(instance)


func _free_node(known: Dictionary) -> void:
	if is_instance_valid(known.get("instance")):
		(known["instance"] as Node).free()
	for node: Variant in known.get("extra", []):
		if is_instance_valid(node):
			(node as Node).free()


func _drop_node(id: StringName, cuts: Array[Rect2]) -> void:
	_free_node(_nodes[id])
	_nodes.erase(id)
	_root._aprons.erase(id)
	_root._raises.erase(id)
	var owner := StringName("junction_%s" % id)
	cuts.append_array(_root._mask.bounds_of(owner))
	_root._mask.remove(owner)


# --- streets -------------------------------------------------------------------


func _facts_of_segment(segment: RoadSegment) -> int:
	return hash([segment.control_points, segment.is_curve, segment.is_bridge, segment.bridge_style,
		segment.uv_origin_m, segment.lane_markings, segment.lane_edits,
		_nodes.get(segment.start_node_id, {}).get("print", 0), _nodes.get(segment.end_node_id, {}).get("print", 0),
		segment.profile.signature() + str(segment.profile.lane_back) if segment.profile != null else "",
		segment.start_node_id, segment.end_node_id,
		# A row of bays goes on over a joint only while nothing else hangs on that node.
		_root.network.get_road_node(segment.start_node_id).segment_ids.size(), _root.network.get_road_node(segment.end_node_id).segment_ids.size(),
		_root._aprons.get(segment.start_node_id, 0.0), _root._aprons.get(segment.end_node_id, 0.0),
		_root._raises.get(segment.start_node_id, 0.0), _root._raises.get(segment.end_node_id, 0.0),
		_root._street_arms(segment.start_node_id), _root._street_arms(segment.end_node_id)])


## The heights the street is draped over, and how far its skirts reach down, at the very
## samples its mesh has.
func _ground_of_segment(segment: RoadSegment, ground: Callable) -> int:
	if not ground.is_valid() or segment.profile == null:
		return 0
	var positions := PackedVector3Array()
	var rights := PackedVector3Array()
	var start := RoadRoot.trim_at(segment, segment.start_node_id, _root._aprons)
	var length := segment.get_length() - start - RoadRoot.trim_at(segment, segment.end_node_id, _root._aprons)
	if length <= RoadMeshBuilder.MIN_TRIMMED_LENGTH_M:
		return 0
	var count := maxi(2, ceili(length / RoadMeshBuilder.SAMPLE_STEP_M) + 1)
	for i in count:
		var at := start + length * i / (count - 1)
		positions.append(segment.sample_point(at))
		rights.append(segment.sample_tangent(at).cross(Vector3.UP).normalized())
	var drops := RoadMeshBuilder.drape(positions, rights, _drape_width(segment), ground)
	return hash([positions, drops])


## Added lanes widen the section, so the ground under them counts too (CR-212).
func _drape_width(segment: RoadSegment) -> float:
	if segment.profile == null:
		return 0.0
	if segment.lane_edits.is_empty():
		return segment.get_total_width()
	var metrics := RoadMeshBuilder.lane_metrics(segment.profile, segment.lane_edits)
	return float(metrics.get("wide_total", segment.get_total_width()))


func _mark_asphalt(segment: RoadSegment, cuts: Array[Rect2]) -> void:
	var known: Dictionary = _segments.get(segment.id, {})
	var raises := [float(_root._raises.get(segment.start_node_id, 0.0)), float(_root._raises.get(segment.end_node_id, 0.0))]
	var asphalt := hash([segment.control_points, segment.is_curve, segment.profile.signature() if segment.profile != null else "",
		roundi(raises[0] / LEVEL_STEP_M), roundi(raises[1] / LEVEL_STEP_M)])
	var moved: bool = int(known.get("mask", 0)) != asphalt
	if moved:
		cuts.append_array(_root._mask.bounds_of(segment.id))
	_root._mask.remove(segment.id)
	_root._mask.add_segment(segment, raises[0], raises[1])
	if moved:
		cuts.append_array(_root._mask.bounds_of(segment.id))
	if known.is_empty():
		known = {"print": 0, "ground": 0, "rect": Rect2(), "street": false, "uv": 0.0}
		_segments[segment.id] = known
	known["mask"] = asphalt


func _build_street(segment: RoadSegment, facts: int, ground: Callable) -> void:
	_free_street(segment.id)
	_root._build_segment(segment, _root._aprons, _root._raises, ground)
	var known: Dictionary = _segments[segment.id]
	known["print"] = facts
	known["uv"] = segment.uv_origin_m
	known["ground"] = _ground_of_segment(segment, ground)
	known["rect"] = StreetZones.bounds(PathShape.flat(segment.control_points) if not segment.is_curve
		else segment.get_plan_polyline()).grow(segment.get_total_width() * 0.5)
	known["street"] = segment.profile != null and not segment.profile.is_path()


func _free_street(id: StringName) -> void:
	var instance: Variant = _root._segment_instances.get(id)
	if is_instance_valid(instance):
		(instance as Node).free()
	_root._segment_instances.erase(id)


func _drop_segment(id: StringName, cuts: Array[Rect2]) -> void:
	_free_street(id)
	_segments.erase(id)
	cuts.append_array(_root._mask.bounds_of(id))
	_root._mask.remove(id)


static func _touches(areas: Array[Rect2], rect: Rect2, margin := GROUND_MARGIN_M) -> bool:
	for area in areas:
		if area.grow(margin).intersects(rect, true):
			return true
	return false
