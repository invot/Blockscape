class_name LandscapePlants
extends Node3D
## Sparse 48 m tiles. The cover map is the source of truth. Construction masks
## temporarily hide planting, so undoing construction uncovers the same trees.

const TILE := 48
const CELL := 4
const CLUSTER_REACH := 2.15
const MIX := TerrainBrush.Mix
const Nature := preload("res://assets/models/quaternius/nature/nature_mesh.gd")
const TREES := ["oak", "maple", "copper", "blossom", "fir", "pine"]
const DETAIL_RANGE := 210.0
var canvas: TerrainCanvas
var _tiles: Dictionary = {}
var _dirty: Dictionary = {}
var _mask := PackedByteArray()
var _construction_changed := true
var _ring: Node3D
var _entries: Array[Vector2] = []
var _check_entries := true
var _meshes: Dictionary = {}


func _ready() -> void:
	canvas = get_parent() as TerrainCanvas
	canvas.cover_changed.connect(_queue_area)
	canvas.heights_changed.connect(_replant)
	GridManager.district_changed.connect(_reset)
	EventBus.road_network_changed.connect(_roads_changed)
	EventBus.building_placed.connect(_building_changed)
	EventBus.building_removed.connect(_building_changed)
	_roads_changed()


func _reset() -> void:
	for tile: Node3D in _tiles.values():
		if tile != null:
			tile.queue_free()
	_tiles.clear()
	_dirty.clear()
	if _ring != null:
		_ring.queue_free()
		_ring = null
	_roads_changed()


func _roads_changed() -> void:
	_building_changed(&"")
	_check_entries = true


func _building_changed(_id: StringName) -> void:
	_construction_changed = true
	for key: Vector2i in _tiles:
		_dirty[key] = true


func _replant(area: Rect2) -> void:
	area = area.grow(CLUSTER_REACH)
	for key: Vector2i in _tiles:
		if area.intersects(Rect2(Vector2(key * TILE), Vector2.ONE * TILE)):
			_dirty[key] = true


func _queue_area(area: Rect2) -> void:
	area = area.grow(CLUSTER_REACH)
	var first := Vector2i((area.position / TILE).floor())
	var last := Vector2i((area.end / TILE).floor())
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			_dirty[Vector2i(x, z)] = true


func _process(_delta: float) -> void:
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
	if _dirty.is_empty():
		return
	if _construction_changed:
		_mask = TerrainProtection.build_mask(canvas)
		_construction_changed = false
	var remaining := 6
	for key: Vector2i in _dirty.keys():
		_dirty.erase(key)
		if _tiles.get(key) != null:
			_tiles[key].queue_free()
		_tiles.erase(key)
		var batches := _scatter(key)
		if not batches.is_empty():
			_tiles[key] = _publish(batches, self)
		remaining -= 1
		if remaining == 0:
			break


func _scatter(key: Vector2i) -> Dictionary:
	var batches := {}
	var rng := RandomNumberGenerator.new()
	var origin := Vector2(key * TILE)
	for z in range(0, TILE, CELL):
		for x in range(0, TILE, CELL):
			var site := origin + Vector2(x + 2, z + 2)
			rng.seed = hash(Vector2i(site))
			var p := site + Vector2(rng.randf_range(-1.45, 1.45), rng.randf_range(-1.45, 1.45))
			if not GridManager.is_in_bounds(p):
				continue
			var pixel := Vector2i(canvas.world_to_pixel(p.x, p.y).round())
			var code := canvas.cover.get_pixelv(pixel).a8
			var mix_id := code >> 5
			if mix_id == MIX.NONE or (code & 31) == 0:
				continue
			# Remember fully hidden tiles as well. On demolition or a change
			# in elevation these sites must be considered for planting again.
			if not _tiles.has(key):
				_tiles[key] = null
			if mix_id == MIX.ORCHARD:
				p = site
				if not GridManager.is_in_bounds(p):
					continue
				code = canvas.cover.get_pixelv(Vector2i(canvas.world_to_pixel(p.x, p.y).round())).a8
				if code >> 5 != MIX.ORCHARD:
					continue
			if TerrainProtection.covers(_mask, canvas, p):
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
			if not species.is_empty():
				_place(batches, species, Vector3(p.x, h - 0.05, p.y), size, rng)
	return batches


## Pack the smaller plants around a few centres with clear ground between.
## Check each offset independently so a tuft never spreads over a painted trail.
func _understory(batches: Dictionary, p: Vector2, mix_id: int, size: float, rng: RandomNumberGenerator) -> void:
	var flowers := mix_id == MIX.FLOWERS
	var count := rng.randi_range(4, 10) if flowers else rng.randi_range(2, 4)
	for i in count:
		var q := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.35, CLUSTER_REACH)
		if not GridManager.is_in_bounds(q) or TerrainProtection.covers(_mask, canvas, q):
			continue
		var pixel := Vector2i(canvas.world_to_pixel(q.x, q.y).round())
		if canvas.cover.get_pixelv(pixel).a8 >> 5 != mix_id:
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
		_place(batches, species, Vector3(q.x, y - 0.045, q.y), size * scale, rng)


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
			var cell := Vector2i(floori(pose.origin.x / 128), floori(pose.origin.z / 128))
			if not cells.has(cell):
				cells[cell] = {}
			if not cells[cell].has(species):
				cells[cell][species] = []
			cells[cell][species].append(pose)
	for batch: Dictionary in cells.values():
		_publish(batch, group)
	return group


func _publish(batches: Dictionary, parent: Node3D) -> Node3D:
	var group := Node3D.new()
	parent.add_child(group)
	for species: String in batches:
		var poses: Array = batches[species]
		if Nature.MODELS.has(species):
			var detail := _instances(Nature.mesh(species), poses)
			detail.name = species
			detail.visibility_range_end = DETAIL_RANGE
			group.add_child(detail)
			if species not in TREES:
				continue
		if not _meshes.has(species):
			_meshes[species] = _mesh(species)
		var far := _instances(_meshes[species], poses)
		far.name = species + "_far"
		if species in TREES:
			far.visibility_range_begin = DETAIL_RANGE
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(far)
	return group


func _instances(mesh: Mesh, poses: Array) -> MultiMeshInstance3D:
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.mesh = mesh
	data.instance_count = poses.size()
	for i in poses.size():
		data.set_instance_transform(i, poses[i])
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = data
	return visual


## Broad faceted crowns keep a whole forest light enough to view at district scale.
func _mesh(species: String) -> Mesh:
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
	if species in ["ridge", "knoll"]:
		crown.radial_segments = 14
		crown.rings = 8
		var tint := Color("4c704f") if species == "ridge" else Color("64814b")
		_part(mesh, crown, Vector3.ZERO, Vector3(164, 94 if species == "ridge" else 65, 178), tint)
	elif species == "sage":
		_part(mesh, crown, Vector3.UP * 0.21, Vector3(2.4, 1.15, 1.75), Color("929453"))
	else:
		var trunk := CylinderMesh.new()
		trunk.radial_segments = 6
		trunk.height = 1.0
		trunk.top_radius = 0.24
		_part(mesh, trunk, Vector3.UP * 1.55, Vector3(0.54, 3.9, 0.54), Color("75503c"))
		if species in ["fir", "pine"]:
			var cone := CylinderMesh.new()
			cone.radial_segments = 8
			cone.top_radius = 0.0
			cone.height = 1.0
			for tier in 4:
				var spread := 4.75 - tier * 0.82
				_part(mesh, cone, Vector3.UP * (3.2 + tier * 1.24), Vector3(spread, 3.95 - tier * 0.2, spread),
					Color("1e5141").lightened(tier * 0.065))
		else:
			var tint: Color = {"oak": Color("568341"), "maple": Color("90a740"),
				"blossom": Color("eda4aa"), "copper": Color("b86732")}[species]
			for i in 7:
				var direction := Vector3(cos(i * 2.4), 0, sin(i * 2.4))
				var pos := Vector3.UP * (3.2 + 0.46 * i) + direction * (1.2 - i * 0.17)
				_part(mesh, crown, pos, Vector3(3.25, 2.65, 3.0), tint.darkened(0.28 - 0.055 * i))
	mesh.generate_normals()
	mesh.index()
	return mesh.commit()


func _part(builder: SurfaceTool, shape: PrimitiveMesh, center: Vector3, size: Vector3, tint: Color) -> void:
	var arrays := shape.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in arrays[Mesh.ARRAY_INDEX]:
		var p := vertices[i]
		builder.set_color(tint)
		builder.add_vertex(center + p * size * (1.0 + 0.075 * sin(p.x * 37.0 + p.z * 7.0)))
