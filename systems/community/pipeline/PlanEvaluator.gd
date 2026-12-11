class_name PlanEvaluator
extends RefCounted
## CP2.2 - pure plan evaluation for the live preview (DESIGN.md §7, §10).
##
## One static entry point, `evaluate(snapshot, previous)`, turns the session's plain-data
## snapshot into the preview result. No scene, no autoload, no Resource: the same call runs on
## a WorkerThreadPool thread, synchronously in a test, and from a `-s` probe. Order is the
## DESIGN §7 order:
##   boundary -> entries -> StreetSynth -> StreetOverrides -> BlockExtractor -> AlleyCarver
##   -> LotTiler/LotReflow (with overrides) -> paths -> counts -> issues -> quote.
##
## ZoneCarver / ZoneLayouts (CP2.5) are loaded BY PATH and skipped when the files are not in
## the checkout yet, so this task does not wait for its parallel neighbour. Loading happens
## once, on the thread that first asks; `PreviewPipeline` prewarms it on the main thread.
##
## Reuse: a block whose geometry hash and the override list are unchanged reuses the previous
## result's lots (`previous["_block_cache"]`), which is what makes a lot-only edit cheap.
##
## Everything here is plain data: Dictionaries, Arrays, Packed*Array and Vector2/Vector3.

const RESULT_VERSION := 1
const ZONE_CARVER_PATH := "res://systems/community/generation/ZoneCarver.gd"
const ZONE_LAYOUTS_PATH := "res://systems/community/generation/ZoneLayouts.gd"
const MODE_NAMES: Array[StringName] = [&"road", &"bike", &"walk"]
const LOT_KINDS: Array[StringName] = [&"lot", &"gap", &"path", &"commons"]

## Loaded once per process. `null` means "CP2.5 is not in this checkout yet"; zones are then
## subtracted by BlockExtractor (which already understands zone polygons) and their interior
## layouts are skipped.
static var _zone_scripts_loaded := false
static var _zone_carver: GDScript = null
static var _zone_layouts: GDScript = null


## The seam frozen in DESIGN §10. Pure and deterministic for equal input.
static func evaluate(snapshot: Dictionary, previous: Dictionary = {}) -> Dictionary:
	var started := Time.get_ticks_usec()
	var edges := _rows(snapshot.get("edges", []))
	var params := worker_params(snapshot)
	var boundary := ArcEdgeMath.boundary_polygon(edges)
	var issues: Array[Dictionary] = []
	var entries := _resolve_entries(edges, _rows(snapshot.get("entries", [])), boundary)
	var zones := _resolve_zones(_rows(snapshot.get("zones", [])))
	if not zones.is_empty():
		var zone_rows: Array[Dictionary] = []
		for zone in zones:
			zone_rows.append({
				"key": zone["key"],
				"category": StringName(str(zone["category_name"])),
				"zone": int(zone["zone"]),
				"polygon": zone["polygon"],
			})
		params["zone_polygons"] = zone_rows

	var timings: Dictionary = {}
	var mark := Time.get_ticks_usec()
	var graph := StreetSynth.generate(boundary, entries, params, _existing_rows(snapshot))
	timings["generate"] = Time.get_ticks_usec() - mark
	mark = Time.get_ticks_usec()
	graph = StreetOverrides.apply(graph, _rows(snapshot.get("overrides", [])))
	timings["overrides"] = Time.get_ticks_usec() - mark
	mark = Time.get_ticks_usec()
	_append_issues(issues, graph.get("issues", []))

	var blocks_stage := _build_blocks(boundary, graph, zones, params, edges, previous)
	var blocks: Array[Dictionary] = blocks_stage["blocks"]
	_append_issues(issues, blocks_stage["boundary_issues"])
	_append_issues(issues, blocks_stage["issues"])
	var zone_lots: Array[Dictionary] = blocks_stage["zone_lots"]
	var zone_paths: Array[Dictionary] = blocks_stage["paths"]
	var reused_block_stage := bool(blocks_stage["reused"])
	timings["blocks"] = Time.get_ticks_usec() - mark
	mark = Time.get_ticks_usec()

	var overrides := _rows(snapshot.get("overrides", []))
	var previous_cache := _dict(previous.get("_block_cache", {}))
	var block_cache: Dictionary = {}
	var lots: Array[Dictionary] = []
	var reused_blocks := 0
	for block in blocks:
		var block_key := StringName(str(block.get("key", &"block")))
		var block_params := _block_params(params, block_key, overrides)
		var block_hash := BlockExtractor.stable_hash(
			var_to_str([block.get("polygon", PackedVector2Array()), block.get("holes", []),
				block_params, _lot_overrides(overrides, block_key)])
		)
		var block_lots: Array = []
		if previous_cache.has(block_hash):
			var cached: Variant = previous_cache[block_hash]
			if cached is Array and not (cached as Array).is_empty():
				block_lots = cached
				reused_blocks += 1
		if block_lots.is_empty():
			block_lots = LotTiler.tile(block, block_params, overrides)
		for raw in block_lots:
			if raw is Dictionary:
				lots.append(raw as Dictionary)
		block_cache[block_hash] = block_lots
		# Coverage is Gate 4's job at commit (`LotTiler.check_coverage`); it is O(lots²)
		# polygon intersections, which would blow the 33 ms preview budget for a 120-lot
		# plan. The preview reports the tiler's own per-lot advisories instead.
		for raw in block_lots:
			if not (raw is Dictionary):
				continue
			var lot: Dictionary = raw
			for raw_issue in _rows(lot.get("issues", [])):
				issues.append(raw_issue.duplicate(true))

	timings["lots"] = Time.get_ticks_usec() - mark
	mark = Time.get_ticks_usec()
	for raw in zone_lots:
		lots.append(raw)
	var paths := _collect_paths(graph)
	paths.append_array(zone_paths)
	var counts := _counts(boundary, graph, blocks, lots, paths)
	var block_rows: Array[Dictionary] = []
	for block in blocks:
		block_rows.append({
			"key": block.get("key", &""),
			"polygon": block.get("polygon", PackedVector2Array()),
			"holes": block.get("holes", []),
			"alley": bool(block.get("alley", false)),
		})

	var result := {
		"ok": boundary.size() >= 3,
		"version": RESULT_VERSION,
		"revision": int(snapshot.get("revision", 0)),
		"boundary": boundary,
		"edge_rows": edges,
		"entries": entries,
		"street_graph": graph,
		"blocks": block_rows,
		"lots": lots,
		"zones": zones,
		"paths": paths,
		"counts": counts,
		"issues": issues,
		"orphaned_overrides": _rows(graph.get("orphaned_overrides", [])),
		"reused_blocks": reused_blocks,
		"reused_block_stage": reused_block_stage,
		"_block_cache": block_cache,
		"_blocks_cache": {
			"hash": blocks_stage["hash"],
			"edges_hash": blocks_stage["edges_hash"],
			"blocks": blocks,
			"alley_edges": blocks_stage["alley_edges"],
			"zone_lots": zone_lots,
			"paths": zone_paths,
			"issues": blocks_stage["issues"],
			"boundary_issues": blocks_stage["boundary_issues"],
		},
		"timings_usec": timings,
	}
	result["quote"] = QuoteEstimator.quote(result, snapshot)
	timings["quote"] = Time.get_ticks_usec() - mark
	timings["total"] = Time.get_ticks_usec() - started
	timings["evaluate"] = timings["total"]
	result["timings_usec"] = timings
	return result


## Parameters with the snapshot's profile table applied. `profile_half_widths` is derived
## from `profile_table` only when the plan itself did not supply it, so the generator and the
## quote agree on one set of widths on the main thread and on the worker.
static func worker_params(snapshot: Dictionary) -> Dictionary:
	var params := _dict(snapshot.get("params", {})).duplicate(true)
	if params.has("profile_half_widths"):
		return params
	var table := QuoteEstimator.profile_table(snapshot)
	var widths: Dictionary = {}
	for key in table.keys():
		var row := _dict(table[key])
		widths[StringName(str(key))] = float(row.get("half_width", 6.0))
	params["profile_half_widths"] = widths
	return params


## CP2.5's modules, or `null` when the files are not in this checkout. Public so a probe or
## the session can ask without running an evaluation.
static func zone_modules() -> Dictionary:
	if not _zone_scripts_loaded:
		_zone_scripts_loaded = true
		_zone_carver = _load_script(ZONE_CARVER_PATH)
		_zone_layouts = _load_script(ZONE_LAYOUTS_PATH)
	return {"carver": _zone_carver, "layouts": _zone_layouts}


# --- snapshot rows -------------------------------------------------------------------------

static func _resolve_entries(
	edges: Array, entry_rows: Array[Dictionary], boundary: PackedVector2Array
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var centroid := _centroid(boundary)
	for row in entry_rows:
		var mode_index := clampi(int(row.get("mode", 0)), 0, MODE_NAMES.size() - 1)
		var edge_index := int(row.get("edge_index", 0))
		var pos := ArcEdgeMath.param_to_point(edges, edge_index, float(row.get("t_along_edge", 0.5)))
		var inward := centroid - pos
		if inward.length_squared() < 0.01:
			inward = Vector2.ZERO
		out.append({
			"id": StringName(str(row.get("id", ""))),
			"mode": MODE_NAMES[mode_index],
			"pos": pos,
			"inward": inward.normalized(),
			"external_node_id": StringName(str(row.get("external_id", ""))),
			"linked": StringName(str(row.get("external_kind", &""))) != &"",
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["id"]) < String(b["id"])
	)
	return out


static func _resolve_zones(zone_rows: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in zone_rows:
		var edges := _rows(row.get("edges", []))
		var category := int(row.get("category", 0))
		var polygon := ArcEdgeMath.boundary_polygon(edges)
		if polygon.size() < 3:
			continue
		out.append({
			"key": StringName(str(row.get("key", ""))),
			"category": category,
			"category_name": CustomZonePlan.category_name(category).to_lower(),
			"zone": CustomZonePlan.zone_value(category),
			"polygon": polygon,
			"params": _dict(row.get("params", {})).duplicate(true),
			"edges": edges,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"])
	)
	return out


## Existing roads to adopt. The session may publish them directly as `existing`, or inside
## the main-thread `world` snapshot as `existing_roads` / `roads` / `road_edges`; the first
## non-empty list wins, so CP2.1 can choose either spelling without a contract change.
## `road_edges` is `WorldSnapshot`'s RoadService rows (`a`/`b` curb endpoints); they are
## converted to the `{segment_id, points, half_width, profile_id}` shape StreetSynth adopts.
static func _existing_rows(snapshot: Dictionary) -> Array:
	var rows := _rows(snapshot.get("existing", []))
	if rows.is_empty():
		var world := _dict(snapshot.get("world", {}))
		rows = _rows(world.get("existing_roads", []))
		if rows.is_empty():
			rows = _rows(world.get("roads", []))
		if rows.is_empty():
			rows = _road_edge_rows(_rows(world.get("road_edges", [])))
	var out: Array = []
	for row in rows:
		if row.is_empty():
			continue
		out.append(row)
	return out


## `WorldSnapshot.build()` publishes RoadService rows, whose `a`/`b` are the curb
## polyline's endpoints. A row that already carries `points` is used as-is; otherwise the
## chord between `a` and `b` is adopted (approximate by half a width, documented in the
## CP2.2 follow-up report).
static func _road_edge_rows(rows: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in rows:
		var segment_id := StringName(str(row.get("segment_id", row.get("id", &""))))
		if segment_id == &"":
			continue
		var points := _polyline(row.get("points", PackedVector2Array()))
		if points.size() < 2:
			var a: Variant = row.get("a", null)
			var b: Variant = row.get("b", null)
			if a is Vector2 and b is Vector2:
				points = PackedVector2Array([a as Vector2, b as Vector2])
		if points.size() < 2:
			continue
		out.append({
			"segment_id": segment_id,
			"points": points,
			"half_width": float(row.get("half_width", 6.0)),
			"profile_id": StringName(str(row.get("profile_id", &"street"))),
		})
	return out


## The block stage (extract, carve alleys, carve zones) is pure for a given boundary,
## street graph, zone set and the four params it reads. Reusing it makes a warm evaluation
## and a lot-only edit skip ~37 ms of extraction; the alley edges and zone lots/paths are
## cached with it so the reused result stays complete.
static func _build_blocks(
	boundary: PackedVector2Array,
	graph: Dictionary,
	zones: Array[Dictionary],
	params: Dictionary,
	edges: Array,
	previous: Dictionary
) -> Dictionary:
	var key := _blocks_hash(boundary, graph, zones, params)
	var edges_key := str(hash(edges))
	var cached := _dict(previous.get("_blocks_cache", {}))
	if String(cached.get("hash", "")) == key and String(cached.get("edges_hash", "")) == edges_key:
		var cached_blocks := _rows(cached.get("blocks", []))
		if not cached_blocks.is_empty():
			var alley_edges := _rows(cached.get("alley_edges", []))
			for alley in alley_edges:
				_append_alley_edge(graph, alley)
			return {
				"blocks": cached_blocks,
				"alley_edges": alley_edges,
				"zone_lots": _rows(cached.get("zone_lots", [])),
				"paths": _rows(cached.get("paths", [])),
				"issues": _rows(cached.get("issues", [])),
				"boundary_issues": _rows(cached.get("boundary_issues", [])),
				"reused": true,
				"hash": key,
				"edges_hash": edges_key,
			}
	var stage_issues: Array[Dictionary] = []
	var boundary_issues: Array[Dictionary] = []
	for raw in ArcEdgeMath.validate_boundary(edges, {}):
		if raw is Dictionary:
			boundary_issues.append((raw as Dictionary).duplicate(true))
	var blocks := BlockExtractor.extract(boundary, graph, zones, params)
	blocks = _carve_alleys(blocks, params, graph, stage_issues)
	var zone_stage := _carve_zones(blocks, zones, graph, stage_issues)
	var alley_edges: Array[Dictionary] = []
	for edge in _rows(graph.get("edges", [])):
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(edge)
	return {
		"blocks": _rows(zone_stage["blocks"]),
		"alley_edges": alley_edges,
		"zone_lots": _rows(zone_stage["lots"]),
		"paths": _rows(zone_stage["paths"]),
		"issues": stage_issues,
		"boundary_issues": boundary_issues,
		"reused": false,
		"hash": key,
		"edges_hash": edges_key,
	}


static func _blocks_hash(
	boundary: PackedVector2Array, graph: Dictionary, zones: Array[Dictionary], params: Dictionary
) -> String:
	# `hash()` recurses through arrays/dictionaries and is stable for one run, which is all
	# an in-memory cache needs; `var_to_str` on the whole graph cost ~14 ms per evaluation.
	return str(hash([
		boundary,
		graph.get("nodes", []),
		graph.get("edges", []),
		zones,
		float(params.get("tag_tolerance_m", 1.5)),
		float(params.get("min_block_area_m2", 0.0)),
		bool(params.get("rear_alleys", false)),
	]))


## Override kinds that change a block's lots. Street edits change the block polygon
## instead, so they must not invalidate every block's cached lots.
const LOT_OVERRIDE_KINDS: Array[StringName] = [
	&"pin_station", &"unpin_station", &"move_station", &"place_lot", &"freeform_lot",
	&"merge_lots", &"split_lot", &"add_gap", &"remove_gap", &"set_lot_garage",
]


static func _lot_overrides(overrides: Array[Dictionary], block_key: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in overrides:
		if not LOT_OVERRIDE_KINDS.has(StringName(str(row.get("kind", &"")))):
			continue
		var row_block := StringName(str(row.get("block_key", &"")))
		if row_block == &"":
			row_block = _block_of_lot_key(row.get("lot_key", &""))
		if row_block == &"":
			row_block = _block_of_lot_key(row.get("lot_a", &""))
		if row_block == &"":
			row_block = _block_of_lot_key(row.get("lot_b", &""))
		if row_block != &"" and row_block != block_key:
			continue
		out.append(row)
	return out


## Lot keys are `"<block_key>/lot_<n>"` (LotTiler), so a lot-keyed record can be scoped
## to its block instead of invalidating every block's cached lots. An unrecognised key
## returns empty, which keeps the record global (the conservative choice).
static func _block_of_lot_key(value: Variant) -> StringName:
	var text := str(value)
	var slash := text.rfind("/lot_")
	if slash <= 0:
		return &""
	return StringName(text.substr(0, slash))


# --- generation stages ---------------------------------------------------------------------

static func _carve_alleys(
	blocks: Array[Dictionary], params: Dictionary, graph: Dictionary, issues: Array[Dictionary]
) -> Array[Dictionary]:
	if blocks.is_empty():
		return blocks
	var out: Array[Dictionary] = []
	for block in blocks:
		var wanted := bool(block.get("alley", false))
		if not wanted:
			out.append(block)
			continue
		var carve := AlleyCarver.carve(block, params)
		if bool(carve.get("ok", false)):
			var halves: Array = carve.get("halves", []) as Array
			for raw in halves:
				if raw is Dictionary:
					out.append(raw as Dictionary)
			var alley: Variant = carve.get("alley", null)
			if alley is Dictionary:
				_append_alley_edge(graph, alley as Dictionary)
		else:
			out.append(block)
			issues.append(_issue(
				&"alley_refused", &"advisory",
				str(carve.get("reason", "The alley does not fit this block.")),
				StringName(str(block.get("key", &"")))
			))
	return out


## Returns `{blocks, lots, paths, issues}`. Without CP2.5 the blocks pass through unchanged
## (BlockExtractor already subtracted the zone polygons) and the extra arrays are empty.
static func _carve_zones(
	blocks: Array[Dictionary],
	zones: Array[Dictionary],
	graph: Dictionary,
	issues: Array[Dictionary]
) -> Dictionary:
	var out := {
		"blocks": blocks,
		"lots": [] as Array[Dictionary],
		"paths": [] as Array[Dictionary],
	}
	if blocks.is_empty() or zones.is_empty():
		return out
	var modules := zone_modules()
	var carver: GDScript = modules.get("carver", null)
	var layouts: GDScript = modules.get("layouts", null)
	var working := blocks
	if carver != null and carver.has_method("carve"):
		var carved: Variant = carver.call("carve", working, zones)
		if carved is Array:
			var rows: Array = carved
			var typed: Array[Dictionary] = []
			for raw in rows:
				if raw is Dictionary:
					typed.append(raw as Dictionary)
			if not typed.is_empty():
				working = typed
				out["blocks"] = working
	if layouts == null or not layouts.has_method("layout"):
		return out
	var extra_lots: Array[Dictionary] = out["lots"]
	var extra_paths: Array[Dictionary] = out["paths"]
	for zone in zones:
		var layout: Variant = layouts.call("layout", zone, graph)
		if not (layout is Dictionary):
			continue
		var row: Dictionary = layout
		for extra in _rows(row.get("lots", [])):
			if extra.is_empty():
				continue
			extra_lots.append(extra)
		for extra in _rows(row.get("paths", [])):
			var points := _polyline(extra.get("points", extra.get("polygon", PackedVector2Array())))
			if points.size() < 2:
				continue
			extra_paths.append({
				"key": StringName(str(extra.get("key", &""))),
				"class": StringName(str(extra.get("class", &"walk"))),
				"points": points,
				"length_m": RoadDraftMath.polyline_length(points),
				"half_width": float(extra.get("half_width", 1.5)),
			})
		for extra in _rows(row.get("issues", [])):
			issues.append(extra.duplicate(true))
	return out


static func _append_alley_edge(graph: Dictionary, alley: Dictionary) -> void:
	var edges: Array = graph.get("edges", []) as Array
	var key := StringName(str(alley.get("key", &"")))
	for raw in edges:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("key", &""))) == key:
			return
	edges.append(alley.duplicate(true))
	graph["edges"] = edges


static func _collect_paths(graph: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for edge in _rows(graph.get("edges", [])):
		var edge_class := StringName(str(edge.get("class", &"")))
		if edge_class != &"bike" and edge_class != &"walk":
			continue
		var points := _polyline(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			continue
		out.append({
			"key": StringName(str(edge.get("key", &""))),
			"class": edge_class,
			"points": points,
			"length_m": RoadDraftMath.polyline_length(points),
			"half_width": float(edge.get("half_width", 1.5)),
		})
	return out


static func _counts(
	boundary: PackedVector2Array,
	graph: Dictionary,
	blocks: Array[Dictionary],
	lots: Array[Dictionary],
	paths: Array[Dictionary]
) -> Dictionary:
	var counts := {
		"lots": 0,
		"homes": 0,
		"gaps": 0,
		"commons": 0,
		"blocks": blocks.size(),
		"alley_m": 0.0,
		"street_m": 0.0,
		"path_m": 0.0,
		"area_m2": absf(Geom2D.signed_area(boundary)),
		"junctions": 0,
	}
	for lot in lots:
		match StringName(str(lot.get("kind", &""))):
			&"lot":
				counts["lots"] = int(counts["lots"]) + 1
				counts["homes"] = int(counts["homes"]) + 1
			&"gap":
				counts["gaps"] = int(counts["gaps"]) + 1
			&"commons":
				counts["commons"] = int(counts["commons"]) + 1
	var degree: Dictionary = {}
	var existing_only: Dictionary = {}
	for edge in _rows(graph.get("edges", [])):
		var edge_class := StringName(str(edge.get("class", &"")))
		var source := StringName(str(edge.get("source", &"")))
		var is_existing := source == &"existing" or edge_class == &"existing"
		var length := RoadDraftMath.polyline_length(_polyline(edge.get("points", PackedVector2Array())))
		if not is_existing:
			if edge_class == &"alley":
				counts["alley_m"] = float(counts["alley_m"]) + length
			elif edge_class != &"bike" and edge_class != &"walk":
				counts["street_m"] = float(counts["street_m"]) + length
		for endpoint in [edge.get("a", &""), edge.get("b", &"")]:
			var key := StringName(str(endpoint))
			if key == &"":
				continue
			degree[key] = int(degree.get(key, 0)) + 1
			existing_only[key] = bool(existing_only.get(key, true)) and is_existing
	for path in paths:
		counts["path_m"] = float(counts["path_m"]) + float(path["length_m"])
	for key in degree.keys():
		if int(degree[key]) >= 3 and not bool(existing_only.get(key, false)):
			counts["junctions"] = int(counts["junctions"]) + 1
	return counts


# --- helpers -------------------------------------------------------------------------------

static func _block_params(params: Dictionary, block_key: StringName, overrides: Array[Dictionary]) -> Dictionary:
	var out := params
	for record in overrides:
		if StringName(str(record.get("kind", &""))) != &"set_block_depth":
			continue
		var record_key := StringName(str(record.get("block_key", &"")))
		if record_key != &"" and record_key != block_key:
			continue
		if out == params:
			out = params.duplicate(true)
		out["lot_depth_m"] = float(record.get("depth_m", params.get("lot_depth_m", 33.5)))
	return out


static func _append_issues(target: Array[Dictionary], source: Variant) -> void:
	for raw in _rows(source):
		target.append(raw.duplicate(true))


static func _issue(code: StringName, severity: StringName, reason: String, target_key: StringName) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": target_key,
	}


static func _load_script(path: String) -> GDScript:
	if not ResourceLoader.exists(path):
		return null
	var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
	if resource is GDScript:
		return resource as GDScript
	return null


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in (value as Array):
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _polyline(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in (value as Array):
			if raw is Vector2:
				out.append(raw as Vector2)
	return out


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())
