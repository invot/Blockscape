extends SceneTree
## Final verification of the two proposed release fixtures, on the current tree.
##
## S2: 180 x 120 m grid, rear alleys on, three road entries on the bottom edge and three
##     on the top edge (t = 0.2 / 0.5 / 0.8). Checked on seeds 1, 9 and 42 so the result
##     is not one seed's luck.
## S3: 160 x 120 m mixed, road + bike + walk entries, one park zone and one commercial
##     zone, with the shipped zone layouts inspected directly.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-6/RELEASE-FIXTURES.verify.gd

var _evaluator: GDScript = null
var _tiler: GDScript = null
var _layouts: GDScript = null


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	_tiler = load("res://systems/community/generation/LotTiler.gd") as GDScript
	_layouts = load("res://systems/community/generation/ZoneLayouts.gd") as GDScript
	if _evaluator == null or _tiler == null or _layouts == null:
		push_error("verify: cannot load the planner pipeline")
		quit(1)
		return
	var entries := [[0, 0.2, 0], [0, 0.5, 0], [0, 0.8, 0],
		[2, 0.2, 0], [2, 0.5, 0], [2, 0.8, 0]]
	for seed_value in [1, 9, 42]:
		_s2(_rect(180.0, 120.0, {
			"pattern": "grid", "seed": seed_value, "rear_alleys": true, "greenway": true,
		}, entries), "seed=%d" % seed_value)
	_s3(_rect(160.0, 120.0, {
		"pattern": "mixed", "seed": 13, "rear_alleys": false, "greenway": true,
	}, [[0, 0.5, 0], [1, 0.5, 1], [2, 0.5, 2]], [
		{"key": &"zone_park", "category": 2, "x": -58.0, "y": -36.0, "width": 46.0, "depth": 44.0},
		{"key": &"zone_shops", "category": 1, "x": -4.0, "y": -38.0, "width": 58.0, "depth": 60.0},
	]))
	quit(0)


func _s2(snapshot: Dictionary, label: String) -> void:
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	var alley_keys: Array = []
	var end_rows: Array = []
	for raw in (result.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_keys.append(str(edge.get("key", &"")))
			end_rows.append("%s %s" % [str(edge.get("key", &"")),
				_alley_ends(result, edge)])
	var alley_lots := 0
	var wrong_garage: Array = []
	var samples: Array = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		var access := String(str(lot.get("access_edge", &"")))
		if not access.begins_with("a:"):
			continue
		alley_lots += 1
		if StringName(str(lot.get("garage", &""))) != &"rear_alley":
			wrong_garage.append("%s garage=%s" % [
				str(lot.get("key", &"")), str(lot.get("garage", &"")),
			])
		if samples.size() < 3:
			samples.append("%s access=%s garage=%s" % [
				str(lot.get("key", &"")), access, str(lot.get("garage", &"")),
			])
	var cover_bad := 0
	var overlaps := 0
	var outside := 0.0
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var rows: Array = []
		for lot_raw in result.get("lots", []) as Array:
			if StringName(str((lot_raw as Dictionary).get("block_key", &""))) \
					== StringName(str(block.get("key", &""))):
				rows.append(lot_raw)
		var coverage: Dictionary = _tiler.call("check_coverage", block, rows)
		if not bool(coverage.get("ok", false)):
			cover_bad += 1
		overlaps += (coverage.get("overlaps", []) as Array).size()
		for row_out in coverage.get("outside", []) as Array:
			outside += float((row_out as Dictionary).get("area_m2", 0.0))
	var refusal_codes := {}
	for raw in result.get("issues", []) as Array:
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", &""))) != &"alley_refused":
			continue
		var reason := str(issue.get("reason", ""))
		refusal_codes[reason] = int(refusal_codes.get(reason, 0)) + 1
	print("VERIFY s2 %s: blocks=%d lots=%d alley_edges=%s alley_lots=%d wrong_garage=%d cover_bad=%d overlaps=%d outside=%.2f other_refusals=%s" % [
		label, (result.get("blocks", []) as Array).size(),
		(result.get("lots", []) as Array).size(), str(alley_keys), alley_lots,
		wrong_garage.size(), cover_bad, overlaps, outside, str(refusal_codes),
	])
	for row in end_rows:
		print("   alley ends: %s" % str(row))
	for row in wrong_garage:
		print("   wrong garage: %s" % str(row))
	for row in samples:
		print("   alley lot: %s" % str(row))


## Distance from each alley spine end to the nearest non-alley street centreline.
## A rear alley is only legitimate if both ends join a street (DESIGN 6.4 step 2);
## ends that stop short would be dead ends inside the block.
func _alley_ends(result: Dictionary, alley: Dictionary) -> String:
	var edges: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	var rows: Array = []
	for point_raw in [alley.get("start", Vector2.ZERO), alley.get("end", Vector2.ZERO)]:
		var point: Vector2 = point_raw
		var best := INF
		var best_key := "-"
		for edge_raw in edges:
			var edge: Dictionary = edge_raw
			if StringName(str(edge.get("key", &""))) == StringName(str(alley.get("key", &""))):
				continue
			if StringName(str(edge.get("class", &""))) == &"alley":
				continue
			var points: PackedVector2Array = edge.get("points", PackedVector2Array())
			for index in maxi(points.size() - 1, 0):
				var closest := Geometry2D.get_closest_point_to_segment(point, points[index], points[index + 1])
				var distance := point.distance_to(closest)
				if distance < best:
					best = distance
					best_key = str(edge.get("key", &""))
		rows.append("->%.2fm@%s" % [best, best_key])
	return " ".join(rows)


func _s3(snapshot: Dictionary) -> void:
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	var zone_rows: Array = []
	for raw in result.get("zones", []) as Array:
		var zone: Dictionary = raw
		zone_rows.append("%s:%s:%.0f m2" % [str(zone.get("key", &"")),
			str(zone.get("category_name", &"")),
			absf(Geom2D.signed_area(zone.get("polygon", PackedVector2Array())))])
	print("VERIFY s3: blocks=%d lots=%d entries=%d zones=%s paths=%d" % [
		(result.get("blocks", []) as Array).size(),
		(result.get("lots", []) as Array).size(),
		(result.get("entries", []) as Array).size(), str(zone_rows),
		(result.get("paths", []) as Array).size(),
	])
	for raw in result.get("paths", []) as Array:
		var path: Dictionary = raw
		print("   path %s class=%s length=%.1f" % [str(path.get("key", &"")),
			str(path.get("class", &"")), float(path.get("length_m", 0.0))])
	var cover_bad := 0
	var outside := 0.0
	var overlaps := 0
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var rows: Array = []
		for lot_raw in result.get("lots", []) as Array:
			if StringName(str((lot_raw as Dictionary).get("block_key", &""))) \
					== StringName(str(block.get("key", &""))):
				rows.append(lot_raw)
		var coverage: Dictionary = _tiler.call("check_coverage", block, rows)
		if not bool(coverage.get("ok", false)):
			cover_bad += 1
		overlaps += (coverage.get("overlaps", []) as Array).size()
		for row_out in coverage.get("outside", []) as Array:
			outside += float((row_out as Dictionary).get("area_m2", 0.0))
	print("VERIFY s3 block land: cover_bad=%d overlaps=%d outside=%.2f" % [
		cover_bad, overlaps, outside,
	])
	for raw in result.get("zones", []) as Array:
		var zone: Dictionary = raw
		var layout: Dictionary = _layouts.call("layout", zone, result.get("street_graph", {}))
		var pads: Array = []
		for raw_pad in layout.get("pads", []) as Array:
			pads.append("%s %.0f m2" % [str((raw_pad as Dictionary).get("kind", &"")),
				float((raw_pad as Dictionary).get("area_m2", 0.0))])
		print("VERIFY s3 layout %s: trails=%d pads=%d parking=%d parking_stalls=%d" % [
			str(zone.get("key", &"")), (layout.get("paths", []) as Array).size(),
			(layout.get("pads", []) as Array).size(),
			(layout.get("parking", []) as Array).size(),
			int(((layout.get("parking", []) as Array)[0] if not (layout.get("parking", []) as Array).is_empty() else {}).get("stalls", 0))
			if not (layout.get("parking", []) as Array).is_empty() else 0,
		])
		if not pads.is_empty():
			print("   pads: %s" % str(pads))


func _rect(width: float, depth: float, params: Dictionary, entries: Array, zones: Array = []) -> Dictionary:
	var plan_script := load("res://data/community/CommunityPlan.gd") as GDScript
	var edge_script := load("res://data/community/CommunityEdge.gd") as GDScript
	var entry_script := load("res://data/community/EntryNode.gd") as GDScript
	var params_script := load("res://data/community/PlanParams.gd") as GDScript
	var zone_script := load("res://data/community/CustomZonePlan.gd") as GDScript
	var plan: Resource = plan_script.new()
	plan.set("id", &"release_verify")
	plan.set("name", "Release verify")
	var corners: Array[Vector2] = [
		Vector2(-width * 0.5, -depth * 0.5), Vector2(width * 0.5, -depth * 0.5),
		Vector2(width * 0.5, depth * 0.5), Vector2(-width * 0.5, depth * 0.5),
	]
	var plan_edges: Array = plan.get("edges")
	for index in corners.size():
		var edge: Resource = edge_script.new()
		edge.set("start", corners[index])
		edge.set("end", corners[(index + 1) % corners.size()])
		edge.set("bulge_h", 0.0)
		plan_edges.append(edge)
	var plan_entries: Array = plan.get("entries")
	for raw in entries:
		var row: Array = raw
		var entry: Resource = entry_script.new()
		entry.set("id", StringName("entry_%d" % plan_entries.size()))
		entry.set("edge_index", int(row[0]))
		entry.set("t_along_edge", float(row[1]))
		entry.set("mode", int(row[2]))
		plan_entries.append(entry)
	plan.set("params", params_script.call("from_dict", params))
	var plan_zones: Array = plan.get("zones")
	for raw in zones:
		var row: Dictionary = raw
		var zone: Resource = zone_script.new()
		zone.set("key", StringName(str(row["key"])))
		zone.set("category", int(row["category"]))
		var origin := Vector2(float(row["x"]), float(row["y"]))
		var size := Vector2(float(row["width"]), float(row["depth"]))
		var zone_edges: Array = zone.get("edges")
		zone_edges.append(_edge(edge_script, origin, origin + Vector2(size.x, 0)))
		zone_edges.append(_edge(edge_script, origin + Vector2(size.x, 0), origin + size))
		zone_edges.append(_edge(edge_script, origin + size, origin + Vector2(0, size.y)))
		zone_edges.append(_edge(edge_script, origin + Vector2(0, size.y), origin))
		zone.set("params", zone_script.call("default_params", int(row["category"])))
		plan_zones.append(zone)
	plan.call("sanitise")
	var out: Dictionary = plan.call("to_snapshot")
	out["revision"] = 1
	return out


func _edge(edge_script: GDScript, start_point: Vector2, end_point: Vector2) -> Resource:
	var edge: Resource = edge_script.new()
	edge.set("start", start_point)
	edge.set("end", end_point)
	edge.set("bulge_h", 0.0)
	return edge
