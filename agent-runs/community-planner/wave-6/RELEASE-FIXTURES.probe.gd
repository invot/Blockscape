extends SceneTree
## Wave 6 release-fixture review probe (lane QA, read-only).
##
## Measures candidate fixtures for DESIGN §13 scenario 2 (two blocks, two rear alleys)
## and scenario 3 (park + commercial zones), so the fixture choice is made on numbers,
## not on a guess. Nothing here is production or an existing test: it only evaluates
## snapshots through the shipped `PlanEvaluator` and reads the shipped land oracle.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-6/RELEASE-FIXTURES.probe.gd
##
## A `-s` script compiles before autoloads exist, and `PlanEvaluator` reaches
## `GapAlleyModule`, which names `EventBus`. So every planner script is `load()`ed inside
## `_initialize()` and called duck-typed, exactly like `cp53_probe.gd`.

const OUT_JSON := "res://agent-runs/community-planner/wave-6/RELEASE-FIXTURES.probe.json"

var _evaluator: GDScript = null
var _tiler: GDScript = null
var _carver: GDScript = null
var _layouts: GDScript = null
var _plan_script: GDScript = null
var _edge_script: GDScript = null
var _entry_script: GDScript = null
var _params_script: GDScript = null
var _zone_script: GDScript = null

var _report: Dictionary = {}


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	_tiler = load("res://systems/community/generation/LotTiler.gd") as GDScript
	_carver = load("res://systems/community/generation/AlleyCarver.gd") as GDScript
	_layouts = load("res://systems/community/generation/ZoneLayouts.gd") as GDScript
	_plan_script = load("res://data/community/CommunityPlan.gd") as GDScript
	_edge_script = load("res://data/community/CommunityEdge.gd") as GDScript
	_entry_script = load("res://data/community/EntryNode.gd") as GDScript
	_params_script = load("res://data/community/PlanParams.gd") as GDScript
	_zone_script = load("res://data/community/CustomZonePlan.gd") as GDScript
	if _evaluator == null or _tiler == null or _carver == null or _plan_script == null:
		push_error("release-fixtures probe: cannot load the planner pipeline")
		quit(1)
		return
	_report["scenario_2"] = _scenario_two_candidates()
	_report["scenario_2_original"] = _original_s2()
	_report["scenario_3"] = _scenario_three_candidates()
	_write()
	print("PROBE OK -> %s" % OUT_JSON)
	quit(0)


# --- scenario 2 candidates ---------------------------------------------------


func _scenario_two_candidates() -> Dictionary:
	# A player draws a rectangle, drops road entries and turns rear alleys on. The
	# two-entry variants put one entry on the bottom and one on the top edge, which is
	# what makes a through street and therefore two blocks.
	var candidates := [
		{"name": "s2_original_140x100_one_entry", "width": 140.0, "depth": 100.0,
			"entries": [[0, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_180x120_two_opposite", "width": 180.0, "depth": 120.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_200x140_two_opposite", "width": 200.0, "depth": 140.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_220x160_two_opposite", "width": 220.0, "depth": 160.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_200x140_two_opposite_perimeter", "width": 200.0, "depth": 140.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": true},
		{"name": "s2_200x140_two_opposite_no_greenway", "width": 200.0, "depth": 140.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": false, "perimeter": false},
		{"name": "s2_160x120_two_adjacent", "width": 160.0, "depth": 120.0,
			"entries": [[0, 0.5], [1, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_240x180_two_opposite", "width": 240.0, "depth": 180.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_200x60_two_opposite", "width": 200.0, "depth": 60.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_200x80_two_opposite", "width": 200.0, "depth": 80.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_220x90_two_opposite", "width": 220.0, "depth": 90.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false},
		{"name": "s2_220x90_two_opposite_mixed", "width": 220.0, "depth": 90.0,
			"entries": [[0, 0.5], [2, 0.5]], "greenway": true, "perimeter": false,
			"pattern": "mixed"},
	]
	var out: Dictionary = {}
	for row in candidates:
		var candidate: Dictionary = row
		out[str(candidate["name"])] = _measure(candidate, true)
	return out


func _original_s2() -> Dictionary:
	var snapshot := _snapshot(140.0, 100.0, {
		"pattern": "grid", "seed": 9, "rear_alleys": true, "greenway": true,
	}, [[0, 0.5]], [])
	return _summary("s2_original_140x100_one_entry", snapshot)


# --- scenario 3 candidates ---------------------------------------------------


func _scenario_three_candidates() -> Dictionary:
	var entries := [[0, 0.5, 0], [1, 0.5, 1], [2, 0.5, 2]]
	var params := {
		"pattern": "mixed", "seed": 13, "rear_alleys": false, "greenway": true,
	}
	var variants := {
		"no_zones": [],
		"zones_d": [
			{"key": &"zone_park", "category": 2, "x": -62.0, "y": -30.0,
				"width": 44.0, "depth": 40.0},
			{"key": &"zone_shops", "category": 1, "x": 0.0, "y": -34.0,
				"width": 56.0, "depth": 58.0},
		],
		"zones_e": [
			{"key": &"zone_park", "category": 2, "x": -58.0, "y": -36.0,
				"width": 46.0, "depth": 44.0},
			{"key": &"zone_shops", "category": 1, "x": -4.0, "y": -38.0,
				"width": 58.0, "depth": 60.0},
		],
	}
	var out: Dictionary = {}
	for name in variants.keys():
		var zones: Array = variants[name]
		var rows: Array = []
		for raw in zones:
			var zone: Dictionary = raw
			rows.append([pragma_zone(zone), int(zone["category"])])
		var snapshot := _snapshot(160.0, 120.0, params, entries, _zone_rows(zones))
		out[str(name)] = _summary("s3_%s" % str(name), snapshot)
	return out


# --- measurement -------------------------------------------------------------


func _measure(candidate: Dictionary, alleys: bool) -> Dictionary:
	var params := {
		"pattern": str(candidate.get("pattern", "grid")), "seed": 9, "rear_alleys": alleys,
		"greenway": bool(candidate["greenway"]),
		"perimeter_street": bool(candidate["perimeter"]),
	}
	if candidate.has("block_length_m"):
		params["block_length_m"] = float(candidate["block_length_m"])
	var entries: Array = []
	for raw in candidate["entries"] as Array:
		entries.append([int((raw as Array)[0]), float((raw as Array)[1]), 0])
	var snapshot := _snapshot(float(candidate["width"]), float(candidate["depth"]),
		params, entries, [])
	return _summary(str(candidate["name"]), snapshot)


func _summary(name: String, snapshot: Dictionary) -> Dictionary:
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	var worker_params: Dictionary = _evaluator.call("worker_params", snapshot)
	var blocks: Array = result.get("blocks", [])
	var lots: Array = result.get("lots", [])
	var alley_blocks := 0
	var alley_edges := 0
	var fronting_alley := 0
	var access_alley := 0
	var rear_garage := 0
	var alley_garage_wrong := 0
	var lot_kinds: Dictionary = {}
	var block_rows: Array = []
	var block_source: Dictionary = {}
	for raw in blocks:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		block_source[str(block_key)] = block
		var rows := _lots_of_block(lots, block_key)
		var area := absf(Geom2D.signed_area(block.get("polygon", PackedVector2Array())))
		if bool(block.get("alley", false)):
			alley_blocks += 1
		alley_edges += (block.get("alley_edges", []) as Array).size()
		var carve: Dictionary = _carver.call("carve", block, worker_params)
		var coverage: Dictionary = _tiler.call("check_coverage", block, rows)
		var outside_area := 0.0
		for row in coverage.get("outside", []) as Array:
			outside_area += float((row as Dictionary).get("area_m2", 0.0))
		var lot_area := 0.0
		for lot in rows:
			lot_area += float((lot as Dictionary).get("area_m2", 0.0))
		block_rows.append({
			"key": str(block_key),
			"area_m2": snappedf(area, 0.01),
			"alley": bool(block.get("alley", false)),
			"alley_edges": (block.get("alley_edges", []) as Array).size(),
			"lots": rows.size(),
			"lot_area_m2": snappedf(lot_area, 0.01),
			"coverage_ok": bool(coverage.get("ok", false)),
			"coverage_error_ratio": float(coverage.get("area_error_ratio", 0.0)),
			"outside_area_m2": snappedf(outside_area, 0.01),
			"overlaps": (coverage.get("overlaps", []) as Array).size(),
			"untyped": (coverage.get("untyped", []) as Array).size(),
			"carve_ok": bool(carve.get("ok", false)),
			"carve_reason": str(carve.get("reason", "")),
		})
	for raw in lots:
		var lot: Dictionary = raw
		var kind := str(lot.get("kind", &"lot"))
		lot_kinds[kind] = int(lot_kinds.get(kind, 0)) + 1
		var frontage := String(str(lot.get("frontage_edge", &"")))
		var access := String(str(lot.get("access_edge", &"")))
		if frontage.begins_with("a:"):
			fronting_alley += 1
		if access.begins_with("a:"):
			access_alley += 1
			if StringName(str(lot.get("garage", &""))) == &"rear_alley":
				rear_garage += 1
			else:
				alley_garage_wrong += 1
		elif StringName(str(lot.get("garage", &""))) == &"rear_alley":
			alley_garage_wrong += 1
	var graph_alley_edges := 0
	for raw_edge in (result.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		if StringName(str((raw_edge as Dictionary).get("class", &""))) == &"alley":
			graph_alley_edges += 1
	var modules: Dictionary = _evaluator.call("zone_modules")
	var issue_codes: Dictionary = {}
	for raw in result.get("issues", []) as Array:
		var issue: Dictionary = raw
		var code := str(issue.get("code", &""))
		issue_codes[code] = int(issue_codes.get(code, 0)) + 1
	var zone_rows: Array = []
	for raw in result.get("zones", []) as Array:
		var zone: Dictionary = raw
		zone_rows.append({
			"key": str(zone.get("key", &"")),
			"category": str(zone.get("category_name", &"")),
			"area_m2": snappedf(absf(Geom2D.signed_area(
				zone.get("polygon", PackedVector2Array()))), 0.01),
		})
	var path_classes: Dictionary = {}
	for raw in result.get("paths", []) as Array:
		var path: Dictionary = raw
		var klass := str(path.get("class", &""))
		path_classes[klass] = int(path_classes.get(klass, 0)) + 1
	var lot_keys_by_kind: Array = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		if String(str(lot.get("access_edge", &""))).begins_with("a:"):
			lot_keys_by_kind.append(str(lot.get("key", &"")))
	var summary := {
		"blocks": blocks.size(),
		"lots": lots.size(),
		"lot_kinds": lot_kinds,
		"alley_blocks": alley_blocks,
		"alley_edges": graph_alley_edges,
		"zone_modules": {
			"carver": modules.get("carver", null) != null,
			"layouts": modules.get("layouts", null) != null,
		},
		"lots_fronting_alley": fronting_alley,
		"lots_access_alley": access_alley,
		"lots_rear_garage": rear_garage,
		"alley_garage_wrong": alley_garage_wrong,
		"issue_codes": issue_codes,
		"zones": zone_rows,
		"zone_lots": (result.get("zone_lots", []) as Array).size(),
		"path_classes": path_classes,
		"blocks_detail": block_rows,
		"alley_lot_keys": lot_keys_by_kind.slice(0, 5),
	}
	print("RF %s: blocks=%d lots=%d alley_blocks=%d alley_edges=%d access_alley=%d rear_garage=%d wrong=%d zones=%d zone_lots=%d paths=%s zone_modules=%s" % [
		name, blocks.size(), lots.size(), alley_blocks, graph_alley_edges, access_alley,
		rear_garage, alley_garage_wrong, zone_rows.size(),
		int(summary["zone_lots"]), str(path_classes), str(summary["zone_modules"]),
	])
	for row in block_rows:
		var block: Dictionary = row
		var source: Dictionary = block_source.get(str(block["key"]), {})
		var loop: Dictionary = source.get("loop", {})
		var kinds: Dictionary = {}
		var samples: Array = []
		for raw_stretch in loop.get("stretches", []) as Array:
			var stretch: Dictionary = raw_stretch
			var kind := str(stretch.get("kind", &""))
			kinds[kind] = int(kinds.get(kind, 0)) + 1
			if samples.size() < 4:
				samples.append("%s:%s:%.1f" % [kind, str(stretch.get("edge_key", &"")),
					float(stretch.get("s1", 0.0)) - float(stretch.get("s0", 0.0))])
		print("   loop %s has_graph=%s kinds=%s samples=%s" % [
			str(block["key"]), str(source.has("street_graph")), str(kinds), str(samples),
		])
		print("   block %s area=%.1f alley=%s alley_edges=%d lots=%d cover_ok=%s err=%.4f outside=%.2f overlaps=%d untyped=%d carve=%s/%s" % [
			str(block["key"]), float(block["area_m2"]), str(block["alley"]),
			int(block["alley_edges"]), int(block["lots"]), str(block["coverage_ok"]),
			float(block["coverage_error_ratio"]), float(block["outside_area_m2"]),
			int(block["overlaps"]), int(block["untyped"]),
			str(block["carve_ok"]), str(block["carve_reason"]),
		])
	if not issue_codes.is_empty():
		print("   issues=%s" % str(issue_codes))
		var shown_issues := 0
		for raw_issue in result.get("issues", []) as Array:
			var issue_row: Dictionary = raw_issue
			var issue_code := str(issue_row.get("code", &""))
			if issue_code != "alley_refused" and issue_code != "zone_too_small" \
					and issue_code != "zone_invalid" and shown_issues < 8:
				continue
			shown_issues += 1
			print("     issue %s target=%s reason=%s" % [
				issue_code, str(issue_row.get("target_key", &"")),
				str(issue_row.get("reason", "")),
			])
	if not zone_rows.is_empty():
		print("   zones=%s" % str(zone_rows))
		for raw in result.get("zones", []) as Array:
			var zone: Dictionary = raw
			var layout: Dictionary = _layouts.call("layout", zone, result.get("street_graph", {}))
			var pad_rows: Array = []
			for raw_pad in layout.get("pads", []) as Array:
				var pad: Dictionary = raw_pad
				pad_rows.append("%s/%s %.0f m2" % [str(pad.get("key", &"")),
					str(pad.get("kind", &"")), float(pad.get("area_m2", 0.0))])
			print("   layout %s: lots=%d paths=%d pads=%d parking=%d issues=%s pads_rows=%s" % [
				str(zone.get("key", &"")), (layout.get("lots", []) as Array).size(),
				(layout.get("paths", []) as Array).size(),
				(layout.get("pads", []) as Array).size(),
				(layout.get("parking", []) as Array).size(),
				str(layout.get("issues", [])), str(pad_rows),
			])
	return summary


func _lots_of_block(lots: Array, block_key: StringName) -> Array:
	var out: Array = []
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(str(lot.get("block_key", &""))) == block_key:
			out.append(lot)
	return out


func pragma_zone(row: Dictionary) -> Dictionary:
	return row


# --- snapshot builder (same shape cp53_probe uses) ---------------------------


func _zone_rows(zones: Array) -> Array:
	return zones


func _snapshot(
	width: float, depth: float, params: Dictionary, entries: Array, zones: Array
) -> Dictionary:
	var plan: Resource = _plan_script.new()
	plan.set("id", &"release_fixture")
	plan.set("name", "Release fixture probe")
	var corners: Array[Vector2] = [
		Vector2(-width * 0.5, -depth * 0.5), Vector2(width * 0.5, -depth * 0.5),
		Vector2(width * 0.5, depth * 0.5), Vector2(-width * 0.5, depth * 0.5),
	]
	var plan_edges: Array = plan.get("edges")
	for index in corners.size():
		plan_edges.append(_edge(corners[index], corners[(index + 1) % corners.size()]))
	var plan_entries: Array = plan.get("entries")
	for raw in entries:
		var row: Array = raw
		var entry: Resource = _entry_script.new()
		entry.set("id", StringName("entry_%d" % plan_entries.size()))
		entry.set("edge_index", int(row[0]))
		entry.set("t_along_edge", float(row[1]))
		var mode := 0 if row.size() < 3 else int(row[2])
		entry.set("mode", mode)
		plan_entries.append(entry)
	plan.set("params", _params_script.call("from_dict", params))
	var plan_zones: Array = plan.get("zones")
	for raw in zones:
		var row: Dictionary = raw
		var zone: Resource = _zone_script.new()
		zone.set("key", StringName(str(row["key"])))
		zone.set("category", int(row["category"]))
		var origin := Vector2(float(row["x"]), float(row["y"]))
		var size := Vector2(float(row["width"]), float(row["depth"]))
		var zone_edges: Array = zone.get("edges")
		zone_edges.append(_edge(origin, origin + Vector2(size.x, 0)))
		zone_edges.append(_edge(origin + Vector2(size.x, 0), origin + size))
		zone_edges.append(_edge(origin + size, origin + Vector2(0, size.y)))
		zone_edges.append(_edge(origin + Vector2(0, size.y), origin))
		zone.set("params", _zone_script.call("default_params", int(row["category"])))
		plan_zones.append(zone)
	plan.call("sanitise")
	var out: Dictionary = plan.call("to_snapshot")
	out["revision"] = 1
	return out


func _edge(start_point: Vector2, end_point: Vector2) -> Resource:
	var edge: Resource = _edge_script.new()
	edge.set("start", start_point)
	edge.set("end", end_point)
	edge.set("bulge_h", 0.0)
	return edge


func _write() -> void:
	var file := FileAccess.open(OUT_JSON, FileAccess.WRITE)
	if file == null:
		push_error("release-fixtures probe: cannot write %s" % OUT_JSON)
		return
	file.store_string(JSON.stringify(_report, "  "))
	file.close()
