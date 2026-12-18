extends RefCounted

const BLOCK := 56.0
const SHOPS := [&"stock_market", &"stock_corner_storefront", &"stock_cafe", &"stock_lofts", &"stock_bakery_shop", &"stock_station", &"stock_brownstone"]
const HOUSES := [&"stock_cottage", &"stock_terrace_porch", &"stock_duplex", &"stock_garden_house", &"stock_villa", &"stock_craftsman"]
const TOWERS := [&"stock_lofts", &"stock_office", &"stock_apartments", &"stock_library", &"stock_row_house", &"stock_marina_apartments", &"stock_penthouse"]
const TREES := ["maple", "oak", "fir", "blossom", "maple", "oak", "copper"]
const Kit := preload("res://scenes/world/GardenKit.gd")
const PAINT := ["a93e32", "eee3c9", "307783", "e8b545", "343f59"]

var _traffic: Array[Node3D] = []
var _world: Node3D
var _meshes := {}
var _rng := RandomNumberGenerator.new()


func build(world: Node3D) -> void:
	_world = world
	_rng.seed = 409
	for i in range(-4, 5):
		var center := i * BLOCK
		_box(Vector3(center, 0, 0), Vector3(11, 0.12, 520), "454854")
		_box(Vector3(0, 0, center), Vector3(520, 0.12, 11), "454854")
		for j in range(-4, 4):
			var start := j * BLOCK
			for n in range(9):
				var offset := start + 8 + 5 * n
				_box(Vector3(center, 0.07, offset), Vector3(0.18, 0.02, 2.5), "e9d79d")
				_box(Vector3(offset, 0.07, center), Vector3(2.5, 0.02, 0.18), "e9d79d")
			if absi(i) <= 2 and absi(j) <= 2:
				for side in [-1.0, 1.0]:
					for n in range(-5, 6):
						_box(Vector3(center + n * 0.9, 0.07, start + side * 7), Vector3(0.48, 0.02, 2.2), "e9e5d7")
						_box(Vector3(center + side * 7, 0.07, start + n * 0.9), Vector3(2.2, 0.02, 0.48), "e9e5d7")
					_car(Vector3(center + side * 4.2, 0.08, start + _rng.randf_range(12, 44)), 0)
					_car(Vector3(start + _rng.randf_range(12, 44), 0.08, center + side * 4.2), PI / 2)
	for i in range(-4, 4):
		for j in range(-4, 3):
			_block(Vector3((i + 0.5) * BLOCK, 0, (j + 0.5) * BLOCK))


	# Two-way traffic through the focal street. Respawns are out of view.
	for i in 12:
		var car := Node3D.new()
		world.add_child(car)
		var direction := 1 if i % 2 == 0 else -1
		car.position = Vector3(direction * 1.65, 0.08, -156 + i * 26)
		car.rotation.y = PI if direction > 0 else 0.0
		_world = car
		_car(Vector3.ZERO, 0)
		_traffic.append(car)
	_world = world


func advance(delta: float) -> void:
	for i in _traffic.size():
		var car := _traffic[i]
		var speed := 7.5 if i % 2 == 0 else -9.0
		car.position.z = wrapf(car.position.z + speed * delta, -156.0, 156.0)


func _block(center: Vector3) -> void:
	_box(center, Vector3(45, 0.36, 45), "c8bfad")
	_box(center + Vector3.UP * 0.18, Vector3(39, 0.06, 39), "75964f")
	var close := center.length() < 125
	for x in [-1, 1]:
		for z in [-1, 1]:
			var pos := center + Vector3(x * 10, 0.22, z * 10)
			var pool := HOUSES if pos.z > 0 else SHOPS
			if pos.z < -40 or absf(pos.x) > 64:
				pool = TOWERS
			var id: StringName = pool[_rng.randi_range(0, pool.size() - 1)]
			if pos.z < -82 and _rng.randf() < 0.14:
				id = &"stock_office_tower" if x > 0 else &"stock_highstreet_tower"
			if not _meshes.has(id):
				var blueprint := BlueprintLibrary.load_blueprint(id)
				if blueprint == null:
					blueprint = BlueprintLibrary.load_blueprint(&"stock_terrace_porch")
				_meshes[id] = BuildingShellBuilder.build_mesh(blueprint)
			var mesh: Mesh = _meshes[id]
			var bounds := mesh.get_aabb()
			var factor := minf(1.25, 18.5 / maxf(1, maxf(bounds.size.x, bounds.size.z)))
			var building := _place(pos, mesh)
			building.rotation.y = PI if z > 0 else 0.0
			building.scale = Vector3.ONE * factor
			if pos.z < -60 and id == &"stock_office":
				building.scale.y *= _rng.randf_range(1.0, 1.22)
			if close:
				_box(pos + Vector3(0, 0, z * 6), Vector3(1.6, 0.04, 8), "c8bfad")
	if close:
		for side in [-20.0, 20.0]:
			for offset in [-17, -5, 6, 17]:
				_tree(center + Vector3(offset, 0.2, side))
				_tree(center + Vector3(side, 0.2, offset))


func _tree(pos: Vector3) -> void:
	var tree := _place(pos, Kit.mesh(TREES[_rng.randi_range(0, TREES.size() - 1)]))
	tree.scale = Vector3.ONE * _rng.randf_range(0.77, 1.15)
	tree.rotation.y = _rng.randf_range(0.0, TAU)
	var bush := _place(pos + Vector3(0.75, 0, 0.45), Kit.mesh("hedge"))
	bush.scale = Vector3.ONE * _rng.randf_range(0.7, 1.5)


func _car(pos: Vector3, angle: float) -> void:
	var color: String = PAINT[_rng.randi_range(0, PAINT.size() - 1)]
	_box(pos + Vector3.UP * 0.5, Vector3(1.8, 0.8, 4.2), color).rotation.y = angle
	_box(pos + Vector3.UP * 1.13, Vector3(1.6, 0.58, 2.6), "263744").rotation.y = angle
	_box(pos + Vector3.UP * 1.44, Vector3(1.5, 0.1, 2.2), color).rotation.y = angle


func _material(color: String) -> Material:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color)
	return material


func _box(pos: Vector3, dimensions: Vector3, color: String) -> MeshInstance3D:
	var key := "box" + color
	if not _meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.material = _material(color)
		_meshes[key] = mesh
	var instance := _place(pos, _meshes[key])
	instance.scale = dimensions
	return instance


func _place(pos: Vector3, mesh: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	_world.add_child(instance)
	return instance
