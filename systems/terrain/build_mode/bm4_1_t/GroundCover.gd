class_name GroundCover
extends Node3D
## BM4.1: the small plants of ordinary ground (grass, clover, flowers, ferns, stones), in
## 16 m tiles around the camera. Interface: agent-runs/build-mode/wave-4/BM4.1.interface.md.
##
## CoverPlanter decides what grows, on worker threads. This node keeps the tiles near the
## camera, remembers what construction covers, and redoes only the tiles that changed.
## Nothing here is saved.

## A temporary clearance came, changed or went. Gardens listen to it.
signal clearance_changed(areas: Array[Rect2])
## The same for the paths of gardens, which nobody else announces.
signal garden_paths_changed(areas: Array[Rect2])

const SERVICE_KEY := &"ground_cover"
const TILE := CoverPlanter.TILE
const SHADER := preload("res://systems/terrain/shaders/ground_cover.gdshader")
## Full density up to here, metres.
const NEAR := 12.0
## The number of plants per tile is worked out again after this much camera travel, for the
## nearest place the camera can reach until then.
const STRIDE_M := 2.0
const MAX_JOBS := 3
const STARTS_PER_FRAME := 2
const APPLY_BUDGET_US := 1500
const GROW_SECONDS := 0.35
## How far beyond an outline plants thin out, metres.
const MARGIN := 0.04
const FRINGE := 0.30
## Large enough for a shadow to be noticed.
const SHADOWED := [&"shrub", &"stone", &"fern", &"tall", &"weed"]
const SLOW_SWAY := [&"shrub", &"fern", &"tall", &"seed", &"bloom_blue", &"bloom_gold", &"bloom_red"]

## A preview may show the district's painted ground too.
var use_district_paint := false
var canvas: TerrainCanvas
## Tiles worked out since the start, for tests and the report.
var rebuilt := 0

var _preview := false
var _area := Rect2()
var _level_y := 0.0
var _seed := TerrainCanvas.LANDSCAPE_SEED
var _level: Dictionary = {}
var _environment: EnvironmentService
var _fast: ShaderMaterial
var _slow: ShaderMaterial

var _tiles: Dictionary = {} ## Vector2i -> Tile
var _queue: Array[Vector2i] = []
var _running: Array[Tile] = []
var _growing: Array[Tile] = []
var _replan := true
var _eye := Vector3.INF
var _planned_from := Vector3.INF

## Everything that keeps plants away: owner -> {print, rows, rect}
var _shapes: Dictionary = {}
var _shapes_by_tile: Dictionary = {} ## Vector2i -> {owner: true}
var _lawns: Dictionary = {}
var _lawns_by_tile: Dictionary = {}
var _lifted: Dictionary = {} ## owner -> Array[StringName]
var _parcel_revision := -1


class Tile:
	extends RefCounted
	var key := Vector2i.ZERO
	var plants: Dictionary = {} ## what grows, whatever stands on it
	var grown := false
	var dirty := true
	var stale_ground := true
	var task := -1
	var site: Dictionary = {}
	var shapes: Array[Dictionary] = []
	var result: Dictionary = {} ## species -> buffer
	var result_ranks: Dictionary = {} ## species -> rank of every plant, ascending
	var shown: Dictionary = {} ## the result that is drawn; a worker may be making the next one
	var visuals: Array[MultiMeshInstance3D] = []
	var ranks: Array[PackedFloat32Array] = []
	var far := false ## drawn with the light meshes
	var heights := Vector2.ZERO
	var age := 0.0

	## Runs on a worker thread. The node does not touch the tile's results meanwhile.
	func work() -> void:
		if not site.is_empty():
			plants = CoverPlanter.grow(site)
		result = CoverPlanter.thin(plants, shapes, key)
		result_ranks = {}
		for species: StringName in result:
			var buffer: PackedFloat32Array = result[species]
			var ranks := PackedFloat32Array()
			ranks.resize(buffer.size() / CoverPlanter.STRIDE)
			for i in ranks.size():
				ranks[i] = buffer[i * CoverPlanter.STRIDE + 12]
			result_ranks[species] = ranks


func _init() -> void:
	name = "GroundCover"
	_level = EnvironmentService.LEVELS[EnvironmentService.DEFAULT_QUALITY]


## For a view with its own flat ground. `area` is in district metres.
func configure_preview(area: Rect2, ground_y := 0.0) -> void:
	_preview = true
	_area = area
	_level_y = ground_y


func _ready() -> void:
	_environment = ServiceLocator.get_service(&"environment") as EnvironmentService
	_fast = _material(3)
	_slow = _material(2)
	if _environment != null:
		_environment.settings_changed.connect(_follow_settings)
		_environment.bind(_fast)
		_environment.bind(_slow)
		_level = _environment.get_level()
	_apply_level()
	if canvas != null:
		canvas.heights_changed.connect(_ground_changed)
		canvas.cover_changed.connect(_ground_changed)
	if not _preview and canvas != null:
		canvas.protection.planting_changed.connect(_construction_changed)
		canvas.relief.changed.connect(_paths_changed)
		_paths_changed([])
		GridManager.district_changed.connect(reset)
		ServiceLocator.register(SERVICE_KEY, self)
		_construction_changed([])
		_follow_lots()


func _exit_tree() -> void:
	for tile in _running:
		WorkerThreadPool.wait_for_task_completion(tile.task)
		tile.task = -1
	_running.clear()
	if ServiceLocator.get_service(SERVICE_KEY) == self:
		ServiceLocator.unregister(SERVICE_KEY, self)


func _material(beat: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"wind_beat", beat)
	return material


# --- what covers the ground ----------------------------------------------------


func set_clearance(owner_key: StringName, shapes: Array) -> int:
	var rows: Array[Dictionary] = []
	for shape: Variant in shapes:
		var outline: Variant = shape.get("polygon") if shape is Dictionary else shape
		if not outline is PackedVector2Array or outline.size() < 3:
			continue
		var margin := MARGIN
		var fringe := FRINGE
		if shape is Dictionary:
			margin = maxf(float(shape.get("margin", MARGIN)), 0.0)
			fringe = maxf(float(shape.get("fringe", FRINGE)), 0.0)
		rows.append({"outline": outline, "margin": margin, "fringe": fringe})
	return _set_shapes(StringName("clear/%s" % owner_key), rows)


func clear_clearance(owner_key: StringName) -> int:
	return _set_shapes(StringName("clear/%s" % owner_key), [])


func set_paths(owner_key: StringName, ribbons: Array[Dictionary]) -> int:
	var rows: Array[Dictionary] = []
	for ribbon in ribbons:
		var points: PackedVector2Array = ribbon.get("points", PackedVector2Array())
		if points.size() >= 2:
			rows.append({"line": points, "half": float(ribbon.get("half_width", 0.6)),
				"fringe": float(ribbon.get("feather", 0.35)), "wear": clampf(float(ribbon.get("wear", 1.0)), 0.0, 1.0)})
	return _set_shapes(StringName("path/%s" % owner_key), rows)


func clear_paths(owner_key: StringName) -> int:
	return _set_shapes(StringName("path/%s" % owner_key), [])


func set_lawns(owner_key: StringName, outlines: Array[PackedVector2Array]) -> int:
	var stamp := hash(outlines)
	var old: Dictionary = _lawns.get(owner_key, {})
	if (old.is_empty() and outlines.is_empty()) or old.get("print") == stamp:
		return 0
	var touched := _unlist(_lawns_by_tile, owner_key, old)
	_lawns.erase(owner_key)
	if not outlines.is_empty():
		var rect := ProtectionMap.bounds_of(outlines[0])
		for outline in outlines:
			rect = rect.merge(ProtectionMap.bounds_of(outline))
		_lawns[owner_key] = {"print": stamp, "rows": outlines, "rect": rect}
		_list(_lawns_by_tile, owner_key, rect, touched)
	return _mark(touched, true)


func clear_lawns(owner_key: StringName) -> int:
	return set_lawns(owner_key, [])


## Buildings that are being redrawn elsewhere and clear nothing meanwhile.
func set_lifted(owner_key: StringName, building_ids: Array[StringName]) -> int:
	if building_ids.is_empty():
		if not _lifted.has(owner_key):
			return 0
		_lifted.erase(owner_key)
	else:
		if _lifted.get(owner_key) == building_ids:
			return 0
		_lifted[owner_key] = building_ids.duplicate()
	return _construction_changed([])


func clear_lifted(owner_key: StringName) -> int:
	return set_lifted(owner_key, [])


## Whether a temporary clearance reaches within `reach` metres of a point. Standing
## buildings, roads and paths do not count.
func is_cleared(point: Vector2, reach: float) -> bool:
	var near := {}
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		near.merge(_shapes_by_tile.get(tile_of(point + corner * reach), {}))
	for owner_key: StringName in near:
		if not String(owner_key).begins_with("clear/"):
			continue
		for row: Dictionary in _shapes[owner_key]["rows"]:
			if not (row["rect"] as Rect2).grow(reach).has_point(point):
				continue
			var outline: PackedVector2Array = row["outline"]
			if Geometry2D.is_point_in_polygon(point, outline):
				return true
			var before := outline[-1]
			for corner in outline:
				if point.distance_to(Geometry2D.get_closest_point_to_segment(point, before, corner)) < reach:
					return true
				before = corner
	return false


## Whether anything lies within `reach` metres of a point: buildings, their decks and steps,
## streets, and what a preview clears. Paths of the district are PathRelief's.
func stands_on(point: Vector2, reach := 0.0) -> bool:
	var near := {}
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		near.merge(_shapes_by_tile.get(tile_of(point + corner * reach), {}))
	for owner_key: StringName in near:
		if String(owner_key).begins_with("path/path:"):
			continue
		for row: Dictionary in _shapes[owner_key]["rows"]:
			if not (row["rect"] as Rect2).grow(reach).has_point(point):
				continue
			if row.has("line"):
				if ProtectionMap.edge_distance(row["line"], point, false) <= float(row["half"]) + reach:
					return true
				continue
			var outline: PackedVector2Array = row["outline"]
			if Geometry2D.is_point_in_polygon(point, outline) or (reach > 0.0 and ProtectionMap.edge_distance(outline, point, true) < reach):
				return true
	return false


static func tile_of(point: Vector2) -> Vector2i:
	return Vector2i((point / TILE).floor())


func _set_shapes(owner_key: StringName, rows: Array[Dictionary]) -> int:
	var stamp := hash(rows)
	var old: Dictionary = _shapes.get(owner_key, {})
	if (old.is_empty() and rows.is_empty()) or (not old.is_empty() and old["print"] == stamp):
		return 0
	var touched := _unlist(_shapes_by_tile, owner_key, old)
	_shapes.erase(owner_key)
	var areas: Array[Rect2] = []
	if not old.is_empty():
		areas.append(old["rect"])
	if not rows.is_empty():
		var rect: Rect2
		for i in rows.size():
			_prepare(rows[i])
			rect = rows[i]["rect"] if i == 0 else rect.merge(rows[i]["rect"])
		_shapes[owner_key] = {"print": stamp, "rows": rows, "rect": rect}
		_list(_shapes_by_tile, owner_key, rect, touched)
		areas.append(rect)
	if String(owner_key).begins_with("clear/"):
		clearance_changed.emit(areas)
	elif String(owner_key).begins_with("path/") and not String(owner_key).begins_with("path/path:"):
		garden_paths_changed.emit(areas)
	return _mark(touched, false)


## The rings or bands CoverPlanter draws: bare ground, then two steps of fringe.
static func _prepare(row: Dictionary) -> void:
	var fringe: float = row["fringe"]
	var steps := [[1.0, 80], [0.5, 165], [0.0, 255]]
	if row.has("line"):
		var bands := []
		for step: Array in steps:
			bands.append([float(row["half"]) + fringe * step[0], int(step[1] * float(row.get("wear", 1.0)))])
		row["bands"] = bands
		row["rect"] = ProtectionMap.bounds_of(row["line"]).grow(float(row["half"]) + fringe)
		return
	var rings := []
	for step: Array in steps:
		var out: float = row["margin"] + fringe * step[0]
		if out <= 0.001:
			rings.append([row["outline"], step[1]])
			continue
		for outline in Geometry2D.offset_polygon(row["outline"], out):
			rings.append([outline, step[1]])
	row["rings"] = rings
	row["rect"] = ProtectionMap.bounds_of(row["outline"]).grow(float(row["margin"]) + fringe)


func _list(index: Dictionary, owner_key: StringName, rect: Rect2, touched: Dictionary) -> void:
	var first := tile_of(rect.position)
	var last := tile_of(rect.end)
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, z)
			if not index.has(key):
				index[key] = {}
			index[key][owner_key] = true
			touched[key] = true


func _unlist(index: Dictionary, owner_key: StringName, old: Dictionary) -> Dictionary:
	var touched := {}
	if old.is_empty():
		return touched
	_list(index, owner_key, old["rect"], touched)
	for key: Vector2i in touched:
		index[key].erase(owner_key)
		if index[key].is_empty():
			index.erase(key)
	return touched


func _mark(keys: Dictionary, ground: bool) -> int:
	for key: Vector2i in keys:
		var tile: Tile = _tiles.get(key)
		if tile != null:
			tile.dirty = true
			tile.stale_ground = tile.stale_ground or ground
			_replan = true
	return keys.size()


func _ground_changed(area: Rect2) -> void:
	area = area.grow(canvas.get_quad_spacing())
	for tile: Tile in _tiles.values():
		if area.intersects(Rect2(Vector2(tile.key) * TILE, Vector2.ONE * TILE)):
			tile.dirty = true
			tile.stale_ground = true
			_replan = true


## Buildings and roads, from the terrain's own list of what stands on it.
func _construction_changed(_areas: Array[Rect2]) -> int:
	var touched := 0
	var found := {}
	var up := {}
	for ids: Array in _lifted.values():
		for id: StringName in ids:
			up[StringName("building:%s" % id)] = true
	var sources := canvas.protection.get_sources() if canvas != null else {}
	for id: StringName in sources:
		var source: Dictionary = sources[id]
		if source["kind"] in [&"lot", &"path"] or up.has(id):
			continue
		if (source["line"] as PackedVector2Array).is_empty():
			continue
		var key := StringName("site/%s" % id)
		found[key] = true
		if source["kind"] == &"road":
			touched += _set_shapes(key, [{"line": source["line"], "half": float(source["half"]) + 0.12, "fringe": 0.45}])
		elif source["kind"] == &"junction":
			touched += _set_shapes(key, [{"outline": source["line"], "margin": 0.12, "fringe": 0.45}])
		else:
			touched += _set_shapes(key, [{"outline": source["line"], "margin": MARGIN, "fringe": FRINGE}])
	for key: StringName in _shapes.keys():
		if String(key).begins_with("site/") and not found.has(key):
			touched += _set_shapes(key, [])
	return touched


## District paths, from lane R's ribbons. Owners are "path:<path id>".
func _paths_changed(_areas: Array[Rect2]) -> void:
	var found := canvas.relief.planting()
	for id: StringName in found:
		set_paths(StringName("path:%s" % id), found[id])
	for key: StringName in _shapes.keys():
		if String(key).begins_with("path/path:") and not found.has(StringName(String(key).trim_prefix("path/path:"))):
			_set_shapes(key, [])


func _follow_lots() -> void:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var revision := parcels.get_revision() if parcels != null else -1
	if revision == _parcel_revision:
		return
	_parcel_revision = revision
	var found := {}
	if parcels != null:
		for lot in parcels.get_parcels():
			var key := StringName("lot:%s" % lot.id)
			found[key] = true
			set_lawns(key, [lot.get_polygon()])
	for key: StringName in _lawns.keys():
		if String(key).begins_with("lot:") and not found.has(key):
			clear_lawns(key)


# --- quality -------------------------------------------------------------------


func _follow_settings() -> void:
	set_level(_environment.get_level())


## A row of EnvironmentService.LEVELS. Changes what is drawn, never what is planted.
func set_level(row: Dictionary) -> void:
	_level = row
	_apply_level()


func _apply_level() -> void:
	for material: ShaderMaterial in [_fast, _slow]:
		if material == null:
			continue
		material.set_shader_parameter(&"fade_range", Vector2(NEAR, _range()))
		material.set_shader_parameter(&"density", float(_level["cover_density"]))
		var colors := TerrainCanvas.biome_colors(GridManager.biome)
		for parameter: StringName in colors:
			material.set_shader_parameter(parameter, colors[parameter])
	for tile: Tile in _tiles.values():
		for visual in tile.visuals:
			_set_shadow(visual)
	_replan = true
	_eye = Vector3.INF


func _set_shadow(visual: MultiMeshInstance3D) -> void:
	var casts: bool = _level["cover_shadows"] and StringName(visual.get_meta(&"species")) in SHADOWED
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _range() -> float:
	return float(_level["cover_range_m"])


func set_seed(value: int) -> void:
	if value != _seed:
		_seed = value
		_stale_all()


func _stale_all() -> void:
	for tile: Tile in _tiles.values():
		tile.dirty = true
		tile.stale_ground = true
	_replan = true


## Start again: another district.
func reset() -> void:
	for tile: Tile in _tiles.values():
		_drop(tile)
	_tiles.clear()
	_queue.clear()
	_growing.clear()
	_parcel_revision = -1
	_apply_level()


# --- tiles ---------------------------------------------------------------------


## Share of the plants still standing at a distance; ground_cover.gdshader has the same.
static func kept(distance: float, reach: float, density: float) -> float:
	return density * pow(clampf((reach - distance) / (reach - NEAR), 0.0, 1.0), 1.6)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if not _preview:
		_follow_lots()
	_collect(APPLY_BUDGET_US)
	_grow_in(delta)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := global_transform.affine_inverse() * camera.global_position
	if eye.distance_squared_to(_eye) > STRIDE_M * STRIDE_M:
		_eye = eye
		for tile: Tile in _tiles.values():
			_thin_out(tile)
	if _replan or eye.distance_squared_to(_planned_from) > 9.0:
		_plan(eye)
	var starts := 0
	while not _queue.is_empty() and _running.size() < MAX_JOBS and starts < STARTS_PER_FRAME:
		var tile: Tile = _tiles.get(_queue.pop_back())
		if tile != null and tile.dirty and tile.task < 0:
			_start(tile)
			starts += 1


## The tiles in range, nearest last in the queue; the others go.
func _plan(eye: Vector3) -> void:
	_replan = false
	_planned_from = eye
	_queue.clear()
	var reach := _range()
	var plan := Vector2(eye.x, eye.z)
	var first := tile_of(plan - Vector2.ONE * reach)
	var last := tile_of(plan + Vector2.ONE * reach)
	var bounds := _bounds()
	var far: Dictionary = {}
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, z)
			var away := _distance(key, eye)
			if away >= reach or not bounds.intersects(Rect2(Vector2(key) * TILE, Vector2.ONE * TILE)):
				continue
			var tile: Tile = _tiles.get(key)
			if tile == null:
				tile = Tile.new()
				tile.key = key
				_tiles[key] = tile
			if tile.dirty:
				_queue.append(key)
				far[key] = away
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return far[a] > far[b])
	for key: Vector2i in _tiles.keys():
		var tile: Tile = _tiles[key]
		if tile.task < 0 and _distance(key, eye) > reach + TILE * 1.5:
			_drop(tile)
			_tiles.erase(key)


func _bounds() -> Rect2:
	return _area if _preview else GridManager.get_bounds()


func _distance(key: Vector2i, eye: Vector3) -> float:
	var low := Vector2(key) * TILE
	var tile: Tile = _tiles.get(key)
	var ground := _level_y
	if tile != null and tile.grown:
		ground = clampf(eye.y, tile.heights.x, tile.heights.y)
	elif not _preview and canvas != null:
		ground = canvas.get_height_at(low.x + TILE * 0.5, low.y + TILE * 0.5)
	return eye.distance_to(Vector3(clampf(eye.x, low.x, low.x + TILE), ground, clampf(eye.z, low.y, low.y + TILE)))


func _start(tile: Tile) -> void:
	_prepare_job(tile)
	tile.task = WorkerThreadPool.add_task(tile.work, false, "Ground cover")
	_running.append(tile)


## Copy what the worker needs. The ground may change while it runs.
func _prepare_job(tile: Tile) -> void:
	tile.dirty = false
	tile.site = {}
	if tile.stale_ground:
		tile.site = site_for(tile.key)
		tile.stale_ground = false
	tile.shapes = []
	var area := Rect2(Vector2(tile.key) * TILE, Vector2.ONE * TILE)
	for owner_key: StringName in _shapes_by_tile.get(tile.key, {}):
		for row: Dictionary in _shapes[owner_key]["rows"]:
			if area.intersects(row["rect"], true):
				tile.shapes.append(row)


## Everything CoverPlanter.grow() may look at, as copies.
func site_for(key: Vector2i) -> Dictionary:
	var origin := Vector2(key) * TILE
	var site := {"key": key, "seed": _seed, "bounds": _bounds(), "biome": GridManager.biome,
		"water": -1000.0, "shore": PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), "level": _level_y, "lattice": PackedFloat32Array(), "lattice_side": 0,
		"lattice_origin": Vector2.ZERO, "step": 1.0, "paint": PackedByteArray(),
		"paint_rect": Rect2i(), "paint_scale": 1.0, "paint_half": 0.0, "lawns": []}
	for owner_key: StringName in _lawns_by_tile.get(key, {}):
		site["lawns"].append_array(_lawns[owner_key]["rows"])
	var half := canvas.config.district_size * 0.5 if canvas != null else 0.0
	if canvas != null and not _preview:
		var step := canvas.get_quad_spacing()
		var first := ((origin + Vector2.ONE * half) / step).floor()
		var side := ceili(TILE / step) + 2
		var from := first * step - Vector2.ONE * half
		var lattice := PackedFloat32Array()
		lattice.resize(side * side)
		for z in side:
			for x in side:
				lattice[z * side + x] = canvas.get_height_at(from.x + x * step, from.y + z * step)
		var shore := PackedFloat32Array()
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
			shore.append(_shore_at(origin + corner * TILE))
		site.merge({"shore": shore, "lattice": lattice, "lattice_side": side, "lattice_origin": from, "step": step,
			"water": canvas.get_water_level()}, true)
	if canvas != null and (use_district_paint or not _preview):
		var last := Vector2i.ONE * (canvas.get_resolution() - 1)
		var low := Vector2i(canvas.world_to_pixel(origin.x, origin.y).floor()).clamp(Vector2i.ZERO, last)
		var high := Vector2i(canvas.world_to_pixel(origin.x + TILE, origin.y + TILE).ceil()).clamp(Vector2i.ZERO, last)
		var rect := Rect2i(low, high - low + Vector2i.ONE)
		site.merge({"paint": canvas.cover.get_region(rect).get_data(), "paint_rect": rect,
			"paint_scale": 1.0 / canvas.get_pixel_spacing(), "paint_half": half}, true)
	return site


## 1 where water stands within about 10 m.
func _shore_at(corner: Vector2) -> float:
	for z in range(-10, 11, 5):
		for x in range(-10, 11, 5):
			if canvas.get_height_at(corner.x + x, corner.y + z) < canvas.get_water_level() - 0.1:
				return 1.0
	return 0.0


func _collect(budget_us: int) -> void:
	var start := Time.get_ticks_usec()
	for i in range(_running.size() - 1, -1, -1):
		var tile := _running[i]
		if not WorkerThreadPool.is_task_completed(tile.task):
			continue
		WorkerThreadPool.wait_for_task_completion(tile.task)
		tile.task = -1
		_running.remove_at(i)
		if _tiles.get(tile.key) == tile:
			_show(tile)
			if tile.dirty:
				_replan = true
		if Time.get_ticks_usec() - start > budget_us:
			return


func _show(tile: Tile) -> void:
	rebuilt += 1
	for visual in tile.visuals:
		visual.queue_free()
	tile.visuals.clear()
	tile.ranks.clear()
	if not tile.grown:
		tile.heights = _height_span(tile)
	tile.far = _is_far(tile)
	tile.shown = tile.result
	for species: StringName in tile.result:
		var buffer: PackedFloat32Array = tile.result[species]
		var visual := MultiMeshInstance3D.new()
		visual.multimesh = _batch(species, buffer, tile.far)
		visual.material_override = _slow if species in SLOW_SWAY else _fast
		visual.set_meta(&"species", species)
		_set_shadow(visual)
		tile.ranks.append(tile.result_ranks[species])
		tile.visuals.append(visual)
		add_child(visual)
	if not tile.grown:
		tile.grown = true
		tile.age = 0.0
		_growing.append(tile)
		for visual in tile.visuals:
			visual.set_instance_shader_parameter(&"grown", 0.0)
	else:
		for visual in tile.visuals:
			visual.set_instance_shader_parameter(&"grown", minf(tile.age / GROW_SECONDS, 1.0))
	_thin_out(tile)


## The mesh goes in before the plants. Given to a batch that has its plants already, it makes
## the renderer read them all back from the graphics card, which costs 5 ms and more.
static func _batch(species: StringName, buffer: PackedFloat32Array, far: bool) -> MultiMesh:
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_custom_data = true
	data.mesh = CoverMeshes.far_mesh(species) if far else CoverMeshes.mesh(species)
	data.instance_count = buffer.size() / CoverPlanter.STRIDE
	data.buffer = buffer
	return data


func _is_far(tile: Tile) -> bool:
	return _eye != Vector3.INF and _distance(tile.key, _eye) - STRIDE_M > CoverMeshes.FAR


func _height_span(tile: Tile) -> Vector2:
	var lattice: PackedFloat32Array = tile.site.get("lattice", PackedFloat32Array())
	if lattice.is_empty():
		return Vector2.ONE * _level_y
	var span := Vector2(INF, -INF)
	for height in lattice:
		span = Vector2(minf(span.x, height), maxf(span.y, height))
	return span


## Leave out the plants the shader would shrink to nothing. They are sorted by rank.
func _thin_out(tile: Tile) -> void:
	if tile.visuals.is_empty() or _eye == Vector3.INF:
		return
	var away := _distance(tile.key, _eye) - STRIDE_M
	var far := away > CoverMeshes.FAR
	var limit := kept(away, _range(), float(_level["cover_density"])) * 1.10
	for i in tile.visuals.size():
		var count := tile.ranks[i].bsearch(limit)
		var species: StringName = tile.visuals[i].get_meta(&"species")
		if tile.far != far and species in CoverMeshes.WITH_FAR:
			tile.visuals[i].multimesh = _batch(species, tile.shown[species], far)
		var data := tile.visuals[i].multimesh
		if data.visible_instance_count != count:
			data.visible_instance_count = count
			tile.visuals[i].visible = count > 0
	tile.far = far


func _grow_in(delta: float) -> void:
	for i in range(_growing.size() - 1, -1, -1):
		var tile := _growing[i]
		tile.age += delta
		for visual in tile.visuals:
			visual.set_instance_shader_parameter(&"grown", minf(tile.age / GROW_SECONDS, 1.0))
		if tile.age >= GROW_SECONDS:
			_growing.remove_at(i)


func _drop(tile: Tile) -> void:
	for visual in tile.visuals:
		visual.queue_free()
	tile.visuals.clear()
	tile.ranks.clear()
	_growing.erase(tile)


# --- for tests, photos and the report ------------------------------------------


## Build everything in range now.
func flush(eye: Variant = null) -> void:
	if not _preview:
		_follow_lots()
	for tile in _running:
		WorkerThreadPool.wait_for_task_completion(tile.task)
		tile.task = -1
		tile.dirty = true
	_running.clear()
	if eye is Vector3:
		_eye = eye
	elif is_inside_tree() and get_viewport().get_camera_3d() != null:
		_eye = global_transform.affine_inverse() * get_viewport().get_camera_3d().global_position
	if _eye == Vector3.INF:
		return
	for tile: Tile in _tiles.values():
		_thin_out(tile)
	_plan(_eye)
	for key in _queue:
		var tile: Tile = _tiles[key]
		_prepare_job(tile)
		tile.work()
		_show(tile)
	_queue.clear()


func is_settled() -> bool:
	return _running.is_empty() and _queue.is_empty() and not _replan


## What stands in a tile now: species -> 16 floats per plant.
func get_tile_plants(key: Vector2i) -> Dictionary:
	var tile: Tile = _tiles.get(key)
	return tile.result if tile != null and tile.task < 0 else {}


func get_stats() -> Dictionary:
	var stats := {"tiles": _tiles.size(), "plants": 0, "drawn": 0, "batches": 0, "triangles": 0, "rebuilt": rebuilt}
	for tile: Tile in _tiles.values():
		for visual in tile.visuals:
			var data := visual.multimesh
			var drawn := data.visible_instance_count if data.visible_instance_count >= 0 else data.instance_count
			stats["plants"] += data.instance_count
			stats["drawn"] += drawn
			stats["batches"] += 1 if visual.visible else 0
			stats["triangles"] += drawn * data.mesh.surface_get_array_index_len(0) / 3
	return stats
