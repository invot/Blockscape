extends RefCounted
## A gesture advances one private graph. Snapshots preserve the exact splits and
## local counter positions through undo, redo and branching.
const Transaction = preload("res://systems/roads/RoadDraftCommand.gd")
var graph := RoadNetwork.new()
var source: RoadNetwork
var stamp: Dictionary
var frames: Array[Dictionary] = []
var cursor := 0
var revision := 0


func _init(live: RoadNetwork) -> void:
	source = live
	graph.set_emissions_enabled(false)
	graph.observe_ids = false
	stamp = Transaction.source_stamp(live)
	if is_instance_valid(live):
		graph.apply_state(live.capture_state())
	frames.append({"state": graph.capture_state(), "ids": Ids.snapshot(), "owners": {},
		"strokes": {}, "patch": {}, "heights": PackedFloat32Array(), "changed": {},
		"quote": {"length_m": 0.0, "worst_grade_pct": 0.0, "cost_cents": 0,
			"items": [], "pending_nodes": [], "affected_owners": []}})


func changed() -> Dictionary:
	return frames[cursor].changed


func sampler() -> Callable:
	var frame := frames[cursor]
	if frame.patch.is_empty():
		return RoadRoot.ground_sampler()
	var lattice := SiteGrading.Lattice.new(frame.patch)
	lattice.heights = frame.heights
	return func(x: float, z: float) -> float:
		var uv := (Vector2(x, z) - lattice.origin) / lattice.spacing
		if uv.x < 0 or uv.y < 0 or uv.x >= lattice.width - 1 or uv.y >= lattice.height - 1:
			return TerrainService.get_height_at(x, z)
		return lattice.sample(x, z)


func snapshot() -> Dictionary:
	var result: Dictionary = frames[cursor].quote.duplicate(true)
	result.merge({"dirty": cursor > 0, "can_undo": cursor > 0, "can_redo": cursor + 1 < frames.size(),
		"revision": revision, "reason": Transaction.issue(source, stamp)})
	return result


func history(redo: bool) -> bool:
	var next := cursor + (1 if redo else -1)
	if next < 0 or next >= frames.size():
		return false
	cursor = next
	graph.apply_state(frames[cursor].state)
	revision += 1
	return true


func stage(input: Dictionary) -> String:
	var reason := Transaction.issue(source, stamp)
	if not reason.is_empty():
		return reason
	if input.has("lane_plan"):
		return _stage_lane(input)
	var plan := input.duplicate(true)
	plan.profile = input.profile.copy()
	var prior := frames[cursor]
	var edited := StringName(plan.get("edited_id", &""))
	var affected := {}
	var hosts: Array = plan.get("crossings", []).duplicate()
	hosts.append_array([plan.get("start_split", {}), plan.get("end_split", {}), {"segment_id": edited}])
	# A shared node takes several roads along (BM11.6).
	var carried := {}
	for road: RoadSegment in plan.get("rows", []):
		carried[road.id] = true
		hosts.append({"segment_id": road.id})
	for host in hosts:
		var id := StringName(host.get("segment_id", &""))
		var owner := StringName(prior.owners.get(id, id))
		if source.get_segment(owner) != null:
			affected[owner] = true
			if not RoadService.get_curb_cuts_for_segment(owner).is_empty():
				return "This road has driveways. Disconnect them before editing it."
	for key in ["start_node_id", "end_node_id"]:
		var node := source.get_road_node(plan.get(key, &""))
		if node != null:
			for id in node.segment_ids:
				affected[id] = true
	# A split propagates the host's profile reference to both pieces. Preserve
	# attribution now, before serialization creates independent profile copies.
	var origins := {}
	for segment in graph.get_segments():
		origins[segment.profile] = segment.id
	var frame := {"plan": plan, "owners": {}, "strokes": {}, "changed": {},
		"patch": {}, "heights": PackedFloat32Array(), "quote": prior.quote.duplicate(true)}
	# Same synchronous, emission-free Ids sandbox as the community batch planner.
	var saved := Ids.snapshot()
	Ids.restore(prior.ids)
	var ok := RoadNodeMove.apply(graph, plan) if plan.has("rows") else graph.apply_plan(plan)
	frame.ids = Ids.snapshot()
	Ids.restore(saved)
	if not ok:
		graph.apply_state(prior.state)
		return "The road could not be split. Move the junction farther from the end."
	for segment in graph.get_segments():
		var id := segment.id
		var original := StringName(origins.get(segment.profile, edited))
		if carried.has(id):
			frame.strokes[id] = cursor
		elif id == edited or segment.profile == plan.profile:
			original = edited
			frame.strokes[id] = cursor
		elif prior.strokes.has(original):
			frame.strokes[id] = prior.strokes[original]
		frame.owners[id] = prior.owners.get(original, original)
		if frame.strokes.has(id) or source.get_segment(id) == null:
			frame.changed[id] = true
	var quote: Dictionary = frame.quote
	quote.items.append({"length_m": plan.length_m, "cost_cents": plan.charge_cents,
		"affected_owners": affected.keys(), "worst_grade_pct": 0.0,
		"ground": _on_ground(plan)})
	quote.length_m += plan.length_m
	quote.cost_cents += plan.charge_cents
	for owner in affected:
		if not quote.affected_owners.has(owner):
			quote.affected_owners.append(owner)
	_grade(frame)
	_measure(frame)
	frame.state = graph.capture_state()
	graph.apply_state(frame.state)
	frames.resize(cursor + 1)
	frames.append(frame)
	cursor += 1
	revision += 1
	return ""


## Stage one accepted lane edit (CR-212) as a plan step: the lane rows go onto the
## draft graph, the quote carries their price and Undo restores the frame before it.
func _stage_lane(input: Dictionary) -> String:
	var lane_plan: Dictionary = input.get("lane_plan", {}) if input.get("lane_plan", {}) is Dictionary else {}
	var problem := RoadLaneEdit.validate_plan(source, lane_plan)
	if not problem.is_empty():
		return problem
	var rows: Array = lane_plan.get("lanes", [])
	if rows.is_empty():
		return "This lane edit has nothing to build."
	var prior := frames[cursor]
	var affected: Array = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var id := StringName(str((raw as Dictionary).get("segment_id", "")))
		if graph.get_segment(id) == null:
			return "A road in this lane edit is no longer in this plan."
		if not affected.has(id):
			affected.append(id)
	var frame := {"plan": {"lane_plan": lane_plan.duplicate(true)}, "owners": prior.owners.duplicate(),
		"strokes": {}, "changed": {}, "patch": {}, "heights": PackedFloat32Array(),
		"quote": prior.quote.duplicate(true)}
	for id: StringName in affected:
		var owner := StringName(prior.owners.get(id, id))
		frame.owners[id] = owner
		frame.changed[id] = true
		if not (frame.quote.affected_owners as Array).has(owner):
			frame.quote.affected_owners.append(owner)
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var segment := graph.get_segment(StringName(str(row.get("segment_id", ""))))
		if segment != null:
			segment.lane_edits.append(row.duplicate(true))
	var price := maxi(0, int(lane_plan.get("price_cents", lane_plan.get("cost_cents", 0))))
	var quote: Dictionary = frame.quote
	quote.items.append({"kind": "lane", "length_m": 0.0, "cost_cents": price,
		"affected_owners": affected.duplicate(), "worst_grade_pct": 0.0, "ground": false})
	quote.cost_cents += price
	frame.state = graph.capture_state()
	graph.apply_state(frame.state)
	frames.resize(cursor + 1)
	frames.append(frame)
	cursor += 1
	revision += 1
	return ""


func _on_ground(plan: Dictionary) -> bool:
	var roads: Array = [plan]
	if plan.has("rows"):
		roads = plan.rows.map(func(road: RoadSegment) -> Dictionary: return {"profile": road.profile, "draft": road.control_points})
	return roads.all(func(road: Dictionary) -> bool: return not RoadCommand.new(graph, road)._grading_site().is_empty())


## Grade the final connected runs together, holding the original streets fixed.
## RoadCommand includes grading in the profile price (no second earthworks fee).
func _grade(frame: Dictionary) -> void:
	var site := {"nodes": {}, "edges": [], "lots": [], "areas": []}
	for id in frame.strokes:
		var segment := graph.get_segment(id)
		if not frame.quote.items[frame.strokes[id]].ground:
			continue
		var points := PackedVector2Array()
		for p in segment.control_points:
			points.append(Vector2(p.x, p.z))
		for key in [segment.start_node_id, segment.end_node_id]:
			var node := graph.get_road_node(key)
			var fixed := source.get_road_node(key) != null
			for arm in node.segment_ids:
				if not frame.strokes.has(arm):
					fixed = true
			site.nodes[key] = {"pos": Vector2(node.position.x, node.position.z), "fixed": fixed}
		site.edges.append({"key": id, "a": segment.start_node_id, "b": segment.end_node_id,
			"class": &"local", "points": points, "half_width": segment.get_total_width() * 0.5, "existing": false})
	if site.edges.is_empty():
		return
	var rect := SiteGrading.bounds(site)
	var patch := TerrainService.read_height_patch(rect)
	if patch.is_empty():
		return
	var result := SiteGrading.grade(site, patch, SiteGrading.existing_roads(rect), SiteGrading.existing_lots(rect, site))
	var ground := SiteGrading.Lattice.new(patch)
	if result.changed:
		frame.patch = patch
		frame.heights = result.heights
		ground.heights = result.heights
	else:
		# A gentle hill needs no earthworks, but the deck still follows its ground.
		ground.heights = patch.get("heights", PackedFloat32Array())
	for edge in site.edges:
		var segment := graph.get_segment(edge.key)
		var points := segment.control_points.duplicate()
		if points.size() <= 2:
			# A straight deck has only its ends. Add stations so the curve can follow the grade.
			var from := points[0]
			var to := points[points.size() - 1]
			var count := maxi(2, ceili(Vector2(to.x - from.x, to.z - from.z).length() / 2.0) + 1)
			points = PackedVector3Array()
			for i in count:
				points.append(from.lerp(to, float(i) / float(count - 1)))
		for i in points.size():
			points[i].y = ground.sample(points[i].x, points[i].z)
		for key in [edge.a, edge.b]:
			var node := graph.get_road_node(key)
			var index := 0 if key == edge.a else -1
			if not site.nodes[key].fixed:
				node.position.y = points[index].y
			points[index] = node.position
		segment.control_points = points
		if segment.is_authored_curve():
			var knots := segment.curve_knots.duplicate()
			for k in knots.size():
				knots[k].y = ground.sample(knots[k].x, knots[k].z)
			segment.curve_knots = knots
		segment.invalidate()


func _measure(frame: Dictionary) -> void:
	var quote: Dictionary = frame.quote
	quote.pending_nodes = []
	quote.worst_grade_pct = 0.0
	for item in quote.items:
		item.worst_grade_pct = 0.0
	var touched := {}
	for id in frame.changed:
		var segment := graph.get_segment(id)
		touched[segment.start_node_id] = true
		touched[segment.end_node_id] = true
		if not frame.strokes.has(id):
			continue
		var row: Dictionary = quote.items[frame.strokes[id]]
		var points := segment.control_points
		for i in range(1, points.size()):
			var d := points[i] - points[i - 1]
			var grade := absf(d.y) * 100.0 / maxf(Vector2(d.x, d.z).length(), 0.001)
			row.worst_grade_pct = maxf(row.worst_grade_pct, grade)
			if grade > quote.worst_grade_pct:
				quote.worst_grade_pct = grade
				quote.peak_position = points[i - 1].lerp(points[i], 0.5)
	for id in touched:
		var node := graph.get_road_node(id)
		quote.pending_nodes.append({"id": id, "position": node.position, "degree": node.segment_ids.size()})


func command() -> EditorCommand:
	if cursor == 0 or not Transaction.issue(source, stamp).is_empty():
		return null
	var result := Transaction.new(source, frames.slice(0, cursor + 1), stamp)
	return result if result.validate().is_empty() else null
