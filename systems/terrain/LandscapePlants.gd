class_name LandscapePlants
extends Node3D
## Sparse 48 m tiles. The cover map is the source of truth. Construction masks
## temporarily hide planting, so undoing construction uncovers the same trees.

const TILE := 48
const CELL := 4
const CLUSTER_REACH := 2.15
const MIX := TerrainBrush.Mix
const Nature := preload("res://assets/models/quaternius/nature/nature_mesh.gd")
const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
const TREES := ["oak", "maple", "copper", "blossom", "fir", "pine"]
## A batch swaps its meshes as one, measured from its middle: the nearest plant of it may
## stand half a tile closer. Metres from that plant.
const NEAR_RANGE := 30.0
## The full crown and its far shape look alike from here on.
const FAR_RANGE := 130.0
## Room between the side of a path and the root of a painted plant, metres.
const PATH_GAP := 0.15
const PATH_GAP_TREE := 0.5
const RING_CELL := 128
## Garden planting (BM8.2): one place in each cell of a finer net, metres.
const BED := 0.8
## Kinds that keep together, by neighbourhood: species, size, room to a wall or a path. The
## last two of a row are the taller ones and come with the denser strokes.
const BEDS := [
	[["wildflower", 1.35, 0.25], ["daisy", 1.15, 0.25], ["lupine", 1.1, 0.3], ["rose", 0.7, 0.55]],
	[["lupine", 1.15, 0.3], ["wildflower", 1.35, 0.25], ["ornamental", 0.9, 0.45], ["shrub", 0.7, 0.55]],
	[["daisy", 1.2, 0.25], ["wildflower", 1.3, 0.25], ["rose", 0.7, 0.55], ["ornamental", 0.95, 0.45]],
]
## Time for planting tiles in one frame, and from how many waiting tiles on (a load, another
## quality) it is six at a time instead.
const FRAME_BUDGET_US := 3500
const MANY := 12
var canvas: TerrainCanvas
## The painted cover and what turns a place into one of its pixels, for one tile's planting.
var _paint := PackedByteArray()
var _side := 0
var _width := 1.0
var _tiles: Dictionary = {}
var _dirty: Dictionary = {}
var _mask := PackedByteArray()
var _revision := []
var cover: GroundCover
var climbers: ClimberView
var _ring: Node3D
var _entries: Array[Vector2] = []
var _check_entries := true
var _meshes: Dictionary = {}
var _drawn_range := 0.0
var _growth := PlantGrowth.new()


func _ready() -> void:
	canvas = get_parent() as TerrainCanvas
	canvas.cover_changed.connect(_queue_area)
	canvas.heights_changed.connect(_replant)
	GridManager.district_changed.connect(_reset)
	EventBus.road_network_changed.connect(_roads_changed)
	canvas.protection.planting_changed.connect(_construction_changed)
	canvas.relief.changed.connect(_construction_changed)
	_drawn_range = _detail_range()
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	if environment != null:
		environment.settings_changed.connect(_quality_changed)
		environment.settings_changed.connect(_motion_changed)
	cover = GroundCover.new()
	cover.canvas = canvas
	cover.clearance_changed.connect(_cleared)
	cover.garden_paths_changed.connect(_cleared)
	add_child(cover)
	climbers = ClimberView.new()
	add_child(climbers)
	var store := ClimberStore.new()
	store.name = "ClimberStore"
	add_child(store)
	climbers.follow(store)
	var tool := ClimberTool.new()
	tool.name = "ClimberTool"
	tool.setup(store, climbers)
	add_child(tool)


func _reset() -> void:
	for tile: Node3D in _tiles.values():
		if tile != null:
			tile.queue_free()
	_tiles.clear()
	_dirty.clear()
	_growth.clear()
	if _ring != null:
		_ring.queue_free()
		_ring = null
	_revision = []
	_check_entries = true


func _roads_changed() -> void:
	_check_entries = true


## Only the tiles under what really changed. The same trees stand there afterwards, less
## those that are now covered.
func _construction_changed(areas: Array[Rect2]) -> void:
	_mask = canvas.protection.planting
	for area in areas:
		_replant(area)


func _cleared(areas: Array[Rect2]) -> void:
	for area in areas:
		_replant(area)


## Undo and redo swap buildings without a signal, so ask the services. Raising a counter
## alone costs one comparison of outlines and replants nothing.
func _follow_construction() -> void:
	var buildings := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var latest := [buildings.get_revision() if buildings != null else -1,
		parcels.get_revision() if parcels != null else -1, RoadService.get_revision(), canvas.get_resolution()]
	if latest != _revision:
		_revision = latest
		canvas.protection.update()


func _replant(area: Rect2) -> void:
	area = area.grow(CLUSTER_REACH)
	for key: Vector2i in _tiles:
		if area.intersects(Rect2(Vector2(key * TILE), Vector2.ONE * TILE)):
			_dirty[key] = true


func _queue_area(area: Rect2) -> void:
	for key in _tiles_under(area):
		_growth.touched(key, _dirty.has(key))
		_dirty[key] = true


## The player has just planted here: what is new there grows in. Call it after the change.
func sow(area: Rect2) -> void:
	for key in _tiles_under(area):
		if _dirty.has(key):
			_growth.sow(key)


func is_growing() -> bool:
	return _growth.is_growing()


func _tiles_under(area: Rect2) -> Array[Vector2i]:
	area = area.grow(CLUSTER_REACH)
	var out: Array[Vector2i] = []
	var first := Vector2i((area.position / TILE).floor())
	var last := Vector2i((area.end / TILE).floor())
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			out.append(Vector2i(x, z))
	return out


func _process(delta: float) -> void:
	_growth.advance(delta)
	if _check_entries:
		_check_entries = false
		var entries: Array[Vector2] = []
		var half := GridManager.get_bounds().end.x
		for node in RoadService.get_nodes():
			var point := Vector2(node.position.x, node.position.z)
			if maxf(absf(point.x), absf(point.y)) >= half - 1.1:
				entries.append(point)
		if _ring != null and _entries != entries:
			_ring.queue_free()
			_ring = null
		_entries = entries
	if _ring == null:
		_ring = _publish_ring()
		_ring.name = "Countryside"
	_follow_construction()
	if _dirty.is_empty():
		return
	var remaining := 6
	var start := Time.get_ticks_usec()
	var many := _dirty.size() > MANY
	for key: Vector2i in _dirty.keys():
		_dirty.erase(key)
		if _tiles.get(key) != null:
			_tiles[key].queue_free()
		_tiles.erase(key)
		var batches := _scatter(key)
		var moments := _growth.moments(key, batches, _may_grow(key))
		if not batches.is_empty():
			_tiles[key] = _publish(batches, self, float(TILE), moments)
		remaining -= 1
		if remaining == 0 or (not many and Time.get_ticks_usec() - start > FRAME_BUDGET_US):
			break


func _scatter(key: Vector2i) -> Dictionary:
	var batches := {}
	var rng := RandomNumberGenerator.new()
	var origin := Vector2(key * TILE)
	_read_paint()
	for z in range(0, TILE, CELL):
		for x in range(0, TILE, CELL):
			var site := origin + Vector2(x + 2, z + 2)
			_garden(batches, key, site - Vector2(2, 2))
			rng.seed = hash(Vector2i(site))
			var p := site + Vector2(rng.randf_range(-1.45, 1.45), rng.randf_range(-1.45, 1.45))
			if not GridManager.is_in_bounds(p):
				continue
			var code := _paint_at(p)
			var mix_id := code >> 5
			if mix_id == MIX.NONE or mix_id == MIX.GARDEN or (code & 31) == 0:
				continue
			# Remember fully hidden tiles as well. On demolition or a change
			# in elevation these sites must be considered for planting again.
			if not _tiles.has(key):
				_tiles[key] = null
			if mix_id == MIX.ORCHARD:
				p = site
				if not GridManager.is_in_bounds(p):
					continue
				code = _paint_at(p)
				if code >> 5 != MIX.ORCHARD:
					continue
			var covered := TerrainProtection.value_at(_mask, canvas, p)
			if covered == ProtectionMap.KEEP_CLEAR:
				continue
			var h := canvas.get_height_at(p.x, p.y)
			if h < canvas.get_water_level() - 0.05 or canvas.get_normal_at(p.x, p.y).y < 0.78:
				continue
			var density := float(code & 31) / 31.0
			var species := ""
			var size := rng.randf_range(0.73, 1.27)
			var roll := rng.randf()
			match mix_id:
				MIX.WOODLAND, MIX.EVERGREENS:
					if roll < density * 1.35:
						if mix_id == MIX.EVERGREENS:
							species = "fir" if rng.randf() < 0.6 else "pine"
						else:
							species = ["oak", "oak", "maple", "maple", "fir", "pine", "copper"][rng.randi_range(0, 6)]
					elif roll < density * 1.75:
						species = "hedge" if rng.randf() < 0.55 else "granite"
						size *= 0.65
					if rng.randf() < density:
						_understory(batches, p, mix_id, size, rng)
				MIX.ORCHARD:
					if roll < density * 2.0:
						species = "blossom"
						size = 0.84
				MIX.FLOWERS:
					if roll < density * 1.8:
						species = ["daisy", "daisy", "lupine", "rose"][rng.randi_range(0, 3)]
						_understory(batches, p, mix_id, size, rng)
				MIX.SCRUB:
					if roll < density * 0.45:
						species = "boulder" if rng.randf() < 0.7 else "sage"
			if covered == ProtectionMap.NO_TREES and species in TREES:
				continue # the crown would grow through the wall
			if not species.is_empty() and canvas.relief.clears(p, PATH_GAP_TREE if species in TREES else PATH_GAP, _path_chance(p)):
				continue
			if not species.is_empty():
				_place(batches, species, Vector3(p.x, h - 0.05, p.y), size, rng)
	return batches


## The beds in one 4 m cell. A place decides once what would grow there and at which density:
## painting over it again adds plants and never swaps one.
func _garden(batches: Dictionary, key: Vector2i, corner: Vector2) -> void:
	# Twenty-five places, so five looks at the paint are enough to pass over empty ground.
	var found := false
	for step: Vector2 in [Vector2(2, 2), Vector2(0.5, 0.5), Vector2(3.5, 0.5), Vector2(0.5, 3.5), Vector2(3.5, 3.5)]:
		found = found or _paint_at(corner + step) >> 5 == MIX.GARDEN
	if not found:
		return
	if not _tiles.has(key):
		_tiles[key] = null
	var rng := RandomNumberGenerator.new()
	for i in 25:
		rng.seed = hash([Vector2i((corner * 3.0).round()), i, 82])
		var p := corner + (Vector2(i % 5, i / 5) + Vector2(rng.randf_range(0.12, 0.88), rng.randf_range(0.12, 0.88))) * BED
		var luck := rng.randf()
		var pick := rng.randf()
		var size := rng.randf_range(0.82, 1.16)
		if not GridManager.is_in_bounds(p):
			continue
		var code := _paint_at(p)
		var density := float(code & 31) / 31.0
		if code >> 5 != MIX.GARDEN or luck > sqrt(density):
			continue
		var h := canvas.get_height_at(p.x, p.y)
		if h < canvas.get_water_level() - 0.05 or canvas.get_normal_at(p.x, p.y).y < 0.78:
			continue
		# Neighbours within a few metres share a row, and later plants are the taller ones.
		var bed: Array = BEDS[posmod(hash(Vector2i((p / 5.0).floor())), BEDS.size())]
		var kind: Array = bed[clampi(int(luck * 2.4 + pick * 1.7), 0, 3)]
		var room: float = kind[2]
		if canvas.relief.clears(p, room, _path_chance(p)):
			continue
		if cover != null:
			if cover.stands_on(p, room):
				continue
		elif TerrainProtection.value_at(_mask, canvas, p) == ProtectionMap.KEEP_CLEAR:
			continue
		_place(batches, kind[0], Vector3(p.x, h - 0.04, p.y), float(kind[1]) * size, rng)


func _read_paint() -> void:
	_paint = canvas.cover.get_data()
	_side = canvas.get_resolution()
	_width = canvas.config.district_size


## The plant mix and density painted at a place. As TerrainCanvas.world_to_pixel() has it.
func _paint_at(p: Vector2) -> int:
	var last := _side - 1
	var x := clampi(roundi((p.x + _width * 0.5) / _width * last), 0, last)
	var y := clampi(roundi((p.y + _width * 0.5) / _width * last), 0, last)
	return _paint[(y * _side + x) * 4 + 3]


## Which plants stay on a half worn path. From the place alone: the random numbers of the
## planting must not depend on paths.
static func _path_chance(at: Vector2) -> float:
	return fposmod(at.x * 7.31 + at.y * 3.17, 1.0)


## Pack the smaller plants around a few centres with clear ground between.
## Check each offset independently so a tuft never spreads over a painted trail.
func _understory(batches: Dictionary, p: Vector2, mix_id: int, size: float, rng: RandomNumberGenerator) -> void:
	var flowers := mix_id == MIX.FLOWERS
	var count := rng.randi_range(4, 10) if flowers else rng.randi_range(2, 4)
	for i in count:
		var q := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.35, CLUSTER_REACH)
		if not GridManager.is_in_bounds(q):
			continue
		if _paint_at(q) >> 5 != mix_id:
			continue
		var y := canvas.get_height_at(q.x, q.y)
		if y < canvas.get_water_level() - 0.05 or canvas.get_normal_at(q.x, q.y).y < 0.78:
			continue
		var species := "grass"
		if flowers and i % 3 == 0:
			species = "daisy" if rng.randf() < 0.7 else "lupine"
		elif not flowers and i % 2 == 0:
			species = "fern"
		var scale := rng.randf_range(0.9, 1.75) if species == "grass" else rng.randf_range(0.51, 1.05)
		# A hidden plant still draws its random numbers: the rest of its cluster stays put.
		var hidden := TerrainProtection.value_at(_mask, canvas, q) == ProtectionMap.KEEP_CLEAR \
			or canvas.relief.clears(q, 0.0, _path_chance(q))
		_place({} if hidden else batches, species, Vector3(q.x, y - 0.045, q.y), size * scale, rng)


## Break the horizon into stands with broad gaps. Leave the seaward side and
## approach corridors open. All positions derive from the district seed.
func _outskirts() -> Dictionary:
	var batches := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = TerrainCanvas.LANDSCAPE_SEED
	var half := GridManager.get_bounds().end.x
	var sea := GridManager.border == "water"
	var ground := -3.0 if sea else -0.06
	for axis: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		if sea and axis == Vector2.DOWN:
			continue
		for i in range(-int(half), int(half), 42):
			var base := axis * (half + rng.randf_range(24, 154)) + axis.orthogonal() * i
			var firs := GridManager.biome == "highlands" or rng.randf() < 0.36
			for j in (11 if GridManager.biome == "prairie" else 26):
				var p := base + Vector2(rng.randfn(0, 15), rng.randfn(0, 19))
				if p.dot(axis) < half + 6 or (sea and p.y > half):
					continue
				# Consume the same random draws even when a route hides this tree.
				var tree_size := rng.randf_range(0.9, 2.1)
				if not _corridor_free(_entries, axis, p, half, 13.0):
					rng.randf()
					continue
				var species := ("fir" if j % 2 else "pine") if firs else "oak" if j % 3 else "maple"
				if j % 6 == 0:
					species = "granite"
				_place(batches, species, Vector3(p.x, ground, p.y), tree_size, rng)
		# Beyond the woodland leave a route through the hills for each exit.
		var rise := 1.5 if GridManager.biome == "highlands" else 0.6 if GridManager.biome == "prairie" else 1.0
		for k in range(-int(half) - 210, int(half) + 211, 64):
			var p := axis * (half + rng.randf_range(270, 410)) + axis.orthogonal() * k
			var size := rng.randf_range(0.65, 1.35)
			if sea and p.y > half - 130 or not _corridor_free(_entries, axis, p, half, 100 * size + 10):
				continue
			var kind := "ridge" if k % 3 else "knoll"
			if not batches.has(kind):
				batches[kind] = []
			var scale := Vector3(size, size * rise, size)
			batches[kind].append(Transform3D(Basis.from_scale(scale), Vector3(p.x, ground - 10, p.y)))
	return batches


func _corridor_free(entries: Array[Vector2], axis: Vector2, p: Vector2, half: float, width: float) -> bool:
	for entry in entries:
		if entry.dot(axis) >= half - 1.1 and absf((entry - p).dot(axis.orthogonal())) < width:
			return false
	return true


func _place(batches: Dictionary, species: String, at: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	if not batches.has(species):
		batches[species] = []
	var scale := size * float(Nature.SCALE.get(species, 1.0))
	var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale)
	batches[species].append(Transform3D(basis, at))


## Batch the ring by location so zooming in near one edge does not draw
## the full-resolution forest on all four sides.
func _publish_ring() -> Node3D:
	var group := Node3D.new()
	add_child(group)
	var cells := {}
	var ring := _outskirts()
	for species: String in ring:
		for pose: Transform3D in ring[species]:
			var cell := Vector2i(floori(pose.origin.x / RING_CELL), floori(pose.origin.z / RING_CELL))
			if not cells.has(cell):
				cells[cell] = {}
			if not cells[cell].has(species):
				cells[cell][species] = []
			cells[cell][species].append(pose)
	for batch: Dictionary in cells.values():
		_publish(batch, group, RING_CELL)
	return group


func _publish(batches: Dictionary, parent: Node3D, cell := float(TILE), moments := {}) -> Node3D:
	var group := Node3D.new()
	parent.add_child(group)
	var spread := cell * 0.7
	for species: String in batches:
		var poses: Array = batches[species]
		if not Plants.has(StringName(species)):
			var mesh: Mesh = Nature.mesh(species) if Nature.MODELS.has(species) else _shape(species)
			var single := _add(group, mesh, poses, species)
			if species not in ["ridge", "knoll"]:
				single.visibility_range_end = _detail_range() + spread
			else:
				single.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		var levels := Plants.lods(StringName(species))
		var shadowed := int(Plants.info(StringName(species))["shadow"])
		var from := 0.0
		for level in levels:
			var visual := _add(group, Plants.mesh(StringName(species), 0, level), poses,
				species + ["", "_middle", "_far"][level], moments.get(species, PackedFloat32Array()))
			visual.visibility_range_begin = from
			from = spread + (NEAR_RANGE if level == 0 else minf(_detail_range(), FAR_RANGE))
			# Trees stand to the horizon; smaller plants give way to the ground's own colour.
			if level < levels - 1:
				visual.visibility_range_end = from
			elif species not in TREES:
				visual.visibility_range_end = _detail_range() + spread
			if level > shadowed:
				visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return group


func _add(group: Node3D, mesh: Mesh, poses: Array, title: String, moments := PackedFloat32Array()) -> MultiMeshInstance3D:
	var visual := _instances(mesh, poses, moments)
	visual.name = title
	group.add_child(visual)
	return visual


func _detail_range() -> float:
	return float(_level()["detail_range_m"])


func _level() -> Dictionary:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	return environment.get_level() if environment != null else EnvironmentService.LEVELS[EnvironmentService.DEFAULT_QUALITY]


## Another quality draws the same plants with other ranges.
func _quality_changed() -> void:
	if _drawn_range == _detail_range():
		return
	_drawn_range = _detail_range()
	for key: Vector2i in _tiles:
		_dirty[key] = true
	if _ring != null:
		_ring.queue_free()
		_ring = null


## New plants grow where that can be seen and is wanted.
func _may_grow(key: Vector2i) -> bool:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	if environment == null or environment.is_reduced_motion() or environment.get_quality() == &"low":
		return false
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return true
	var at := (Vector2(key) + Vector2(0.5, 0.5)) * TILE
	return camera.global_position.distance_to(Vector3(at.x, canvas.get_height_at(at.x, at.y), at.y)) < PlantGrowth.NEAR_M + TILE * 0.7


func _motion_changed() -> void:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	if environment != null and environment.is_reduced_motion():
		_growth.finish()


## `moments`: when each plant is full grown (PlantGrowth), or empty.
func _instances(mesh: Mesh, poses: Array, moments := PackedFloat32Array()) -> MultiMeshInstance3D:
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_custom_data = not moments.is_empty()
	data.mesh = mesh
	data.instance_count = poses.size()
	for i in poses.size():
		data.set_instance_transform(i, poses[i])
	for i in moments.size():
		data.set_instance_custom_data(i, Color(moments[i], 0.0, 0.0, 0.0))
	if not moments.is_empty():
		_growth.follow(mesh)
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = data
	return visual


## The hills and the sagebrush. Everything else comes from the plant library.
func _shape(species: String) -> Mesh:
	if _meshes.has(species):
		return _meshes[species]
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.94
	mesh.set_material(material)
	var crown := SphereMesh.new()
	crown.radial_segments = 7
	crown.rings = 3
	if species == "sage":
		_part(mesh, crown, Vector3.UP * 0.21, Vector3(2.4, 1.15, 1.75), Color("929453"))
	else:
		crown.radial_segments = 14
		crown.rings = 8
		var tint := Color("4c704f") if species == "ridge" else Color("64814b")
		_part(mesh, crown, Vector3.ZERO, Vector3(164, 94 if species == "ridge" else 65, 178), tint)
	mesh.generate_normals()
	mesh.index()
	_meshes[species] = mesh.commit()
	return _meshes[species]


func _part(builder: SurfaceTool, shape: PrimitiveMesh, center: Vector3, size: Vector3, tint: Color) -> void:
	var arrays := shape.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in arrays[Mesh.ARRAY_INDEX]:
		var p := vertices[i]
		builder.set_color(tint)
		builder.add_vertex(center + p * size * (1.0 + 0.075 * sin(p.x * 37.0 + p.z * 7.0)))
