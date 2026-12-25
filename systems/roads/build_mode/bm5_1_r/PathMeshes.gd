class_name PathMeshes
extends Node3D
## Draws the surfaced paths (BM5.1): one node of BM5.3's PathKit per ribbon. Earth and gravel
## are part of the ground (lane T); only their loose stones come from here. A path that did
## not change keeps its node. Meshes are made on worker threads and swapped in when ready.

const Kit := preload("res://assets/build-mode/paths/path_kit.gd")
const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")
const MATERIALS: Array[String] = ["dirt", "gravel", "brick", "concrete", "bed", "stone", "paver", "wood", "pebble"]
const TEXTURES: Array[String] = ["edge_mask", "dirt_albedo", "dirt_normal", "gravel_albedo", "gravel_normal",
	"concrete_albedo", "concrete_normal", "stone_albedo", "stone_normal", "wood_albedo", "wood_normal"]
const MARGIN_M := 5.0
## A built path goes on this far below the sidewalk it meets.
const TUCK_M := 0.06
## Border stones stand higher than the sidewalk, so they stop right at it.
const RIM_M := 0.01
## Of two crossing paths with the same surface the covered one lies this much lower, or the
## strip where they overlap would flicker.
const UNDER_M := 0.003
const WALL_TUCK_M := 0.1
## Enough to close the corner of a path that meets the sidewalk at up to 60 degrees.
const SLANT := 1.75

var _ribbons: PathRibbons
var _busy := false
var _leaving: Array[Dictionary] = [] ## slots of paths that went while a worker still builds them
var _shown := {} ## slot -> {key, node, wanted: row, task, box: [Node3D]}
## Every shared material and texture, held for good. PathKit loads them by name, and a load
## that really reads a file inside a worker task takes that task's number away from it.
static var _held: Array[Resource] = []


func setup(ribbons: PathRibbons) -> void:
	_ribbons = ribbons
	_ribbons.surfaces_changed.connect(look_again)
	look_again(GridManager.get_bounds().grow(100.0))


func _exit_tree() -> void:
	if _ribbons != null and _ribbons.surfaces_changed.is_connected(look_again):
		_ribbons.surfaces_changed.disconnect(look_again)
	for slot: Dictionary in _shown.values():
		_settle(slot)
	_shown.clear()
	_let_go(true)


## A ribbon or the ground changed in `area`.
func look_again(area: Rect2) -> void:
	var here := {} # slot name -> row; a piece has several when something covers its middle
	for row in _ribbons.get_ribbons(area.grow(MARGIN_M)):
		var rows := _ribbons.rows_of(row["piece_id"])
		here["%s/%d" % [row["piece_id"], rows.find_custom(func(other: Dictionary) -> bool: return is_same(other, row))]] = row
	for name: String in _shown.keys():
		if int(name.get_slice("/", 1)) >= _ribbons.rows_of(StringName(name.get_slice("/", 0))).size():
			_drop(name)
	for name: String in here:
		var row: Dictionary = here[name]
		if not PathSurfaces.has(row["surface"]) or row["bridge"]:
			if _shown.has(name):
				_drop(name)
			continue
		var job := _job(row)
		if not _shown.has(name):
			_shown[name] = {"key": 0, "node": null, "task": -1, "box": [], "wanted": {}}
		var slot: Dictionary = _shown[name]
		if slot["key"] == job["key"] or slot["wanted"].get("key", 0) == job["key"]:
			if slot["key"] == job["key"]:
				slot["wanted"] = {}
			continue
		slot["wanted"] = job
	_busy = true


## Everything a worker needs, and a print of it.
func _job(row: Dictionary) -> Dictionary:
	var area: Rect2 = (row["area"] as Rect2).grow(MARGIN_M)
	var ground := PathGround.new(area)
	var above: Array[Dictionary] = []
	var prints := [row["print"], ground.print_of()]
	for other in _ribbons.get_ribbons(row["area"]):
		if other["path_id"] != row["path_id"] and not other["bridge"] \
				and PathSurfaces.covers(other["surface"], other["path_id"], row["surface"], row["path_id"]):
			above.append(other)
			prints.append(other["print"])
	var streets: Array[Dictionary] = []
	var rims: Array[Dictionary] = []
	if &"street" in row["meets"]:
		var zones: Array[Dictionary] = _ribbons.streets().near(area)
		streets = _shrunk(zones, TUCK_M)
		rims = _shrunk(zones, RIM_M)
		for part in streets:
			prints.append_array([part.get("outline"), part.get("line"), part.get("half")])
	return {"key": hash(prints), "row": row, "ground": ground, "above": above, "streets": streets, "rims": rims}


## The street zones, smaller by `by` metres all around.
static func _shrunk(zones: Array[Dictionary], by: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for zone in zones:
		if not zone.has("outline"):
			out.append({"rect": zone["rect"], "line": zone["line"], "half": float(zone["half"]) - by})
			continue
		for inner in Geometry2D.offset_polygon(zone["outline"], -by):
			if not Geometry2D.is_polygon_clockwise(inner):
				out.append({"rect": zone["rect"], "outline": inner})
				break
	return out


func _process(_delta: float) -> void:
	_ribbons.follow_buildings()
	if not _busy:
		return
	_let_go(false)
	var open := not _leaving.is_empty()
	for slot: Dictionary in _shown.values():
		if slot["task"] >= 0:
			if (slot["box"] as Array).is_empty() and not WorkerThreadPool.is_task_completed(slot["task"]):
				open = true
				continue
			_settle(slot)
		if not slot["wanted"].is_empty():
			_start(slot)
			open = true
	_busy = open


## Wait for everything: tests, screenshots.
func finish() -> void:
	for slot: Dictionary in _shown.values():
		_settle(slot)
		if not slot["wanted"].is_empty():
			_start(slot)
			_settle(slot)
	_let_go(true)
	_busy = false


func is_busy() -> bool:
	return _busy


func _start(slot: Dictionary) -> void:
	if _held.is_empty():
		for name: String in MATERIALS:
			_held.append(Finishes.material(name))
		for name: String in TEXTURES:
			_held.append(Finishes.texture(name))
		# Shared stones are made once, here, not on two threads at a time.
		for id in PathSurfaces.IDS:
			Kit.build(id, PackedVector2Array([Vector2.ZERO, Vector2(1.0, 0.0)]), PackedFloat32Array([0.5, 0.5]), 0, {}).free()
	var box := []
	slot["box"] = box
	slot["key"] = slot["wanted"]["key"]
	slot["task"] = WorkerThreadPool.add_task(_make.bind(slot["wanted"], box), false, "path mesh")
	slot["wanted"] = {}


func _settle(slot: Dictionary) -> void:
	if slot["task"] < 0:
		return
	WorkerThreadPool.wait_for_task_completion(slot["task"])
	slot["task"] = -1
	if is_instance_valid(slot["node"]):
		(slot["node"] as Node).free()
	slot["node"] = slot["box"][0] if not (slot["box"] as Array).is_empty() else null
	slot["box"] = []
	if slot["node"] != null:
		_apply_finish(slot["node"])
		add_child(slot["node"])


## Retain authored relief, plank geometry, stones and normal maps. Concrete
## uses the supplied paving page in the original finish shader.
static func _apply_finish(node: Node3D) -> void:
	var top := node.get_node_or_null(^"Surface") as MeshInstance3D
	if top == null:
		return
	for i in top.mesh.get_surface_count():
		var original := top.mesh.surface_get_material(i) as ShaderMaterial
		if original == null or original != Finishes.material("concrete"):
			continue
		var page := RoadRoot.Recipes.resolve("site_path")
		var material := original.duplicate() as ShaderMaterial
		material.set_meta(&"recipe_key", page.key)
		material.set_shader_parameter("albedo_map", page.texture)
		material.set_shader_parameter("joint_period_m", 0.0)
		top.set_surface_override_material(i, material)


func _drop(name: String) -> void:
	var slot: Dictionary = _shown[name]
	_shown.erase(name)
	if is_instance_valid(slot["node"]):
		(slot["node"] as Node).free()
	if slot["task"] >= 0:
		# Waiting here would hold up the whole edit, half a second in a busy district.
		_leaving.append(slot)
		_busy = true


func _let_go(wait: bool) -> void:
	for slot: Dictionary in _leaving.duplicate():
		if wait or WorkerThreadPool.is_task_completed(slot["task"]):
			WorkerThreadPool.wait_for_task_completion(slot["task"])
			if not (slot["box"] as Array).is_empty():
				(slot["box"][0] as Node).free()
			_leaving.erase(slot)


## Runs on a worker: reads only what the job holds.
static func _make(job: Dictionary, box: Array) -> void:
	var row: Dictionary = job["row"]
	var ground: PathGround = job["ground"]
	var above: Array[Dictionary] = job["above"]
	var streets: Array[Dictionary] = job["streets"]
	var surface: StringName = row["surface"]
	var halves: PackedFloat32Array = row["half_widths"]
	var options := {"height": ground.at, "offsets": row["offsets"], "edge": row["edge"]}
	if not (row["level_y"] as PackedFloat32Array).is_empty():
		options["level_y"] = row["level_y"]
	if not above.is_empty() or not streets.is_empty():
		options["covered"] = func(plan: Vector2) -> bool:
			return StreetZones.covers(streets, plan) or _under(above, plan)
	if above.any(func(other: Dictionary) -> bool: return other["surface"] == surface):
		options["lift"] = -UNDER_M
	if not PathSurfaces.is_drawn_by_terrain(surface):
		for side in 2:
			var meets: StringName = row["meets"][side]
			var half := halves[0 if side == 0 else -1]
			if not meets.is_empty():
				options["tuck_start" if side == 0 else "tuck_end"] = TUCK_M + half * SLANT if meets == &"street" else WALL_TUCK_M
	var node: Node3D = Kit.build(surface, row["points"], halves, 0, options)
	var edge := node.get_node_or_null(^"Edge")
	if edge != null and not streets.is_empty():
		var rims: Array[Dictionary] = job["rims"]
		options["covered"] = func(plan: Vector2) -> bool:
			return StreetZones.covers(rims, plan) or _under(above, plan)
		var other: Node3D = Kit.build(surface, row["points"], halves, 0, options)
		var cut := other.get_node_or_null(^"Edge")
		node.remove_child(edge)
		edge.free()
		if cut != null:
			other.remove_child(cut)
			node.add_child(cut)
		other.free()
	if PathSurfaces.is_drawn_by_terrain(surface):
		for child in node.get_children():
			if child.name != &"Scatter":
				node.remove_child(child)
				child.free()
	box.append(node)


## Whether a stronger path lies over this place.
static func _under(above: Array[Dictionary], plan: Vector2) -> bool:
	for row in above:
		if not (row["area"] as Rect2).has_point(plan):
			continue
		var line: PackedVector2Array = row["points"]
		var place := PathShape.nearest(line, plan)
		var i: int = place["index"]
		var halves: PackedFloat32Array = row["half_widths"]
		var part := clampf(line[i].distance_to(place["point"]) / maxf(line[i].distance_to(line[i + 1]), 0.0001), 0.0, 1.0)
		if float(place["distance"]) <= lerpf(halves[i], halves[i + 1], part) and StreetZones.alongside(line, plan):
			return true
	return false
