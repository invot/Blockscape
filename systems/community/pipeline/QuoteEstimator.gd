class_name QuoteEstimator
extends RefCounted
## CP2.2 - the planner's integer-cent quote (DESIGN.md §7, §8).
##
## One function serves the HUD card and the commit: `quote(result, snapshot)` reads the
## evaluated result, never the world, so the number the player sees is the number
## `CommunityCosts` will charge. Every value is an `int` of cents; no float money escapes.
##
## Lines, in DESIGN §7 order:
##   - Roads: new collector/local/alley metres at their profile's cents per 100 m
##     (`snapshot.profile_table`, from `&"road_batch"`, or the built-in defaults).
##   - Paths: bike/walk metres at the path rate.
##   - Junctions: `CommunityCosts.JUNCTION_CENTS` per new junction.
##   - Lot survey: `CommunityCosts.BASE_LOT_SURVEY_CENTS` per lot.
##   - Trenching: `CommunityCosts.TRENCH_CENTS_PER_M` per new street metre.
##   - Grading: cut-and-fill volume under new streets x `EARTHWORK_CENTS_PER_M3`, sampled
##     from the snapshot's `terrain_grid` (a 2 m grid the main thread gathered). Flat ground
##     quotes 0; a worker never calls TerrainService.
##
## Existing streets cost 0 and never appear as a line.

const PROFILE_TABLE := {
	&"street": {"label": "Street", "kind": &"street", "half_width": 6.0, "cost_cents_per_100m": 407_200},
	&"avenue": {"label": "Avenue", "kind": &"street", "half_width": 10.0, "cost_cents_per_100m": 549_200},
	&"alley": {"label": "Alley", "kind": &"street", "half_width": 3.0, "cost_cents_per_100m": 220_000},
	&"walkway": {"label": "Walkway", "kind": &"path", "half_width": 3.0, "cost_cents_per_100m": 121_600},
	&"bike": {"label": "Bike path", "kind": &"path", "half_width": 2.5, "cost_cents_per_100m": 121_600},
}

const LABEL_ROADS := "Roads"
const LABEL_PATHS := "Paths"
const LABEL_JUNCTIONS := "Junctions"
const LABEL_LOTS := "Lot survey"
const LABEL_TRENCH := "Trenching"
const LABEL_GRADING := "Grading"


## The built-in table overlaid by the snapshot's own, one row at a time. A missing or
## malformed snapshot table changes nothing, so the preview still quotes.
static func profile_table(snapshot: Dictionary) -> Dictionary:
	var table: Dictionary = PROFILE_TABLE.duplicate(true)
	var raw: Variant = snapshot.get("profile_table", null)
	if raw is Dictionary:
		var rows: Dictionary = raw
		for key in rows.keys():
			if rows[key] is Dictionary:
				table[StringName(str(key))] = (rows[key] as Dictionary).duplicate(true)
	return table


## `{items: [{label, cents}], total_cents, revision}`. `total_cents` is exactly the sum of
## the items, and every `cents` is an int.
static func quote(result: Dictionary, snapshot: Dictionary = {}) -> Dictionary:
	var table := profile_table(snapshot)
	var graph := _dict(result.get("street_graph", {}))
	var street_cents := 0
	var path_cents := 0
	var street_m := 0.0
	var path_m := 0.0
	for raw in _rows(graph.get("edges", [])):
		var edge: Dictionary = raw
		var points := _polyline(edge.get("points", PackedVector2Array()))
		var length := RoadDraftMath.polyline_length(points)
		var edge_class := StringName(str(edge.get("class", &"local")))
		var source := StringName(str(edge.get("source", &"generated")))
		if source == &"existing" or edge_class == &"existing":
			continue
		var profile_id := StringName(str(edge.get("profile_id", &"street")))
		var rate := _rate(table, profile_id, edge_class)
		if edge_class == &"bike" or edge_class == &"walk":
			path_m += length
			path_cents += _line_cents(length, rate)
		else:
			street_m += length
			street_cents += _line_cents(length, rate)

	var lot_count := 0
	for raw in _rows(result.get("lots", [])):
		if StringName(str(raw.get("kind", &""))) == &"lot":
			lot_count += 1
	var junction_count := _junction_count(graph)
	var survey_cents := lot_count * CommunityCosts.BASE_LOT_SURVEY_CENTS
	var junction_cents := junction_count * CommunityCosts.JUNCTION_CENTS
	var trench_cents := int(round(street_m * float(CommunityCosts.TRENCH_CENTS_PER_M)))
	var grading_cents := _grading_cents(graph, snapshot)

	var items: Array[Dictionary] = []
	_add_line(items, LABEL_ROADS, street_cents)
	_add_line(items, LABEL_PATHS, path_cents)
	_add_line(items, LABEL_JUNCTIONS, junction_cents)
	_add_line(items, LABEL_LOTS, survey_cents)
	_add_line(items, LABEL_TRENCH, trench_cents)
	_add_line(items, LABEL_GRADING, grading_cents)
	var total := 0
	for item in items:
		total += int(item["cents"])
	return {
		"items": items,
		"total_cents": total,
		"revision": int(result.get("revision", 0)),
		"new_street_m": street_m,
		"new_path_m": path_m,
		"lots": lot_count,
		"junctions": junction_count,
	}


# --- grading -------------------------------------------------------------------------------

## Cut-and-fill under new streets: each edge's centreline is sampled on the snapshot grid,
## and the volume is `length x width x mean |height - mean|`. A hillside therefore costs
## more than a flat field, and a 2 m grid that is all one height costs exactly 0.
static func _grading_cents(graph: Dictionary, snapshot: Dictionary) -> int:
	var raw: Variant = snapshot.get("terrain_grid", null)
	if not (raw is Dictionary):
		return 0
	var grid: Dictionary = raw
	var heights := _floats(grid.get("heights", PackedFloat32Array()))
	var rect := _rect(grid.get("rect", Rect2()))
	var step := float(grid.get("step", 2.0))
	if heights.is_empty() or step <= 0.0 or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return 0
	var columns := int(floor(rect.size.x / step)) + 1
	var rows := int(floor(rect.size.y / step)) + 1
	if columns <= 1 or rows <= 1 or heights.size() < columns * rows:
		return 0
	var volume := 0.0
	for raw_edge in _rows(graph.get("edges", [])):
		var edge: Dictionary = raw_edge
		var edge_class := StringName(str(edge.get("class", &"local")))
		var source := StringName(str(edge.get("source", &"generated")))
		if source == &"existing" or edge_class == &"existing":
			continue
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var points := _polyline(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			continue
		var samples: Array[float] = []
		for point in points:
			samples.append(_grid_height(heights, rect, step, columns, rows, point))
		if samples.is_empty():
			continue
		var mean := 0.0
		for height in samples:
			mean += height
		mean /= float(samples.size())
		var deviation := 0.0
		for height in samples:
			deviation += absf(height - mean)
		deviation /= float(samples.size())
		var width := float(edge.get("half_width", 0.0)) * 2.0
		volume += RoadDraftMath.polyline_length(points) * width * deviation
	return int(round(volume * float(CommunityCosts.EARTHWORK_CENTS_PER_M3)))


static func _grid_height(
	heights: PackedFloat32Array,
	rect: Rect2,
	step: float,
	columns: int,
	rows: int,
	point: Vector2
) -> float:
	var column := clampi(int(round((point.x - rect.position.x) / step)), 0, columns - 1)
	var row := clampi(int(round((point.y - rect.position.y) / step)), 0, rows - 1)
	return float(heights[row * columns + column])


# --- helpers -------------------------------------------------------------------------------

## New junctions only: a node with three or more incident edges where at least one edge is
## freshly built. Existing-only crossings are the road lane's, not the planner's.
static func _junction_count(graph: Dictionary) -> int:
	var degree: Dictionary = {}
	var touches_new: Dictionary = {}
	for raw in _rows(graph.get("edges", [])):
		var edge: Dictionary = raw
		var edge_class := StringName(str(edge.get("class", &"")))
		var source := StringName(str(edge.get("source", &"")))
		var is_new := source != &"existing" and edge_class != &"existing"
		for endpoint in [edge.get("a", &""), edge.get("b", &"")]:
			var key := StringName(str(endpoint))
			if key == &"":
				continue
			degree[key] = int(degree.get(key, 0)) + 1
			if is_new:
				touches_new[key] = true
	var count := 0
	for key in degree.keys():
		if int(degree[key]) >= 3 and bool(touches_new.get(key, false)):
			count += 1
	return count


static func _rate(table: Dictionary, profile_id: StringName, edge_class: StringName) -> int:
	if table.has(profile_id):
		return int(_dict(table[profile_id]).get("cost_cents_per_100m", 0))
	if edge_class == &"bike" or edge_class == &"walk":
		return CommunityCosts.PATH_CENTS_PER_M * 100
	return int(_dict(table.get(&"street", {})).get("cost_cents_per_100m", 407_200))


static func _line_cents(length_m: float, cents_per_100m: int) -> int:
	return int(round(maxf(length_m, 0.0) * float(cents_per_100m) / 100.0))


static func _add_line(items: Array[Dictionary], label: String, cents: int) -> void:
	if cents == 0:
		return
	items.append({"label": label, "cents": int(cents)})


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


static func _floats(value: Variant) -> PackedFloat32Array:
	if value is PackedFloat32Array:
		return value as PackedFloat32Array
	var out := PackedFloat32Array()
	if value is Array:
		for raw in (value as Array):
			if raw is float or raw is int:
				out.append(float(raw))
	return out


static func _rect(value: Variant) -> Rect2:
	return value if value is Rect2 else Rect2()
