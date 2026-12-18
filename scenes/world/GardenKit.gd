extends RefCounted
## Shared, metre-scale geometry for the title, parcel gardens and tree brush.
## Each species is one vertex-coloured surface, including branches and flowers.
static var _catalog := {}
var _builder := SurfaceTool.new()
var _random := RandomNumberGenerator.new()
var _primitives := {}

static func mesh(id: String) -> ArrayMesh:
	if not _catalog.has(id):
		_catalog[id] = new()._make(id)
	return _catalog[id]


func _make(id: String) -> ArrayMesh:
	_random.seed = id.hash()
	_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.91
	_builder.set_material(material)
	match id:
		"oak": _deciduous(Color("5c853c"), 6.8, 2.65)
		"maple": _deciduous(Color("8ca63f"), 5.5, 1.8)
		"copper": _deciduous(Color("ba5d32"), 5.8, 2.1)
		"blossom": _deciduous(Color("e89c9a"), 4.5, 1.8)
		"fir": _conifer()
		"hedge", "rose", "daisy": _shrub(id)
		"mailbox":
			_box(Vector3(0, 0.53, 0), Vector3(0.1, 1.16, 0.1), Color("7e573c"))
			_box(Vector3(0, 1.12, 0), Vector3(0.32, 0.3, 0.48), Color("344553"))
			_box(Vector3(0.17, 1.28, 0), Vector3(0.025, 0.22, 0.07), Color("c14330"))
		"path":
			_box(Vector3.ZERO, Vector3(1, 0.09, 1), Color("c6bca7"))
		"post":
			_box(Vector3(0, 0.52, 0), Vector3(0.13, 1.22, 0.13), Color("80573c"))
			_box(Vector3(0, 1.14, 0), Vector3(0.16, 0.06, 0.16), Color("533a2a"))
		"picket", "cedar":
			for h in [0.32, 0.86]:
				_box(Vector3(0, h, 0), Vector3(1, 0.09, 0.06), Color("83573a"))
			for i in 8:
				var x := (i + 0.5) / 8.0 - 0.5
				var tint := Color("e4d8bb") if id == "picket" else Color("aa7047")
				var width := 0.083 if id == "picket" else 0.118
				_box(Vector3(x, 0.56, 0.05), Vector3(width, 1.02, 0.045), tint.darkened(_random.randf_range(0.0, 0.12)))
	_builder.index()
	return _builder.commit()


func _deciduous(tint: Color, height: float, spread: float) -> void:
	var bark := Color("654632")
	var fork := Vector3(0.12, height * 0.32, -0.08)
	_branch(Vector3.DOWN * 0.18, fork, 0.22, bark)
	_branch(fork, Vector3(-0.25, height * 0.83, 0.16), 0.14, bark)
	for i in 11:
		var angle := 2.39996 * i
		var direction := Vector3(cos(angle), 0, sin(angle))
		var tier := i / 10.0
		var reach := spread * (0.96 - tier * 0.60) * _random.randf_range(0.75, 1.15)
		var tip := direction * reach + Vector3.UP * height * (0.49 + tier * 0.39)
		var origin := fork.lerp(Vector3(-0.25, height * 0.83, 0.16), tier * 0.8)
		var elbow := origin.lerp(tip, 0.56) - Vector3.UP * 0.24
		_branch(origin, elbow, 0.105, bark)
		_branch(elbow, tip, 0.068, bark.lightened(0.07))
		var side := tip + direction.cross(Vector3.UP) * spread * 0.39 - Vector3.UP * 0.24
		_branch(elbow, side, 0.053, bark)
		var shade := tint.darkened(0.27 * (1.0 - tier))
		var radius := spread * _random.randf_range(0.36, 0.49)
		_tuft(tip, Vector3(radius, height * 0.145, radius), shade)
		_tuft(side, Vector3.ONE * radius * 0.68, shade.lightened(0.06))
		_tuft(tip + Vector3.UP * 0.46 + direction * radius * 0.57, Vector3.ONE * radius * 0.56, shade.lightened(0.11))
		# A ragged outer fringe of small sprays breaks the silhouette.
		for k in 5:
			var theta := k * 2.4 + angle
			var leaf := tip + Vector3(cos(theta), _random.randf_range(-0.65, 0.72), sin(theta)) * radius * 0.94
			var size := _random.randf_range(0.28, 0.49) * radius
			_tuft(leaf, Vector3(size, size * 0.72, size), shade.lightened(_random.randf_range(0.0, 0.14)))


func _conifer() -> void:
	_branch(Vector3.DOWN * 0.2, Vector3.UP * 7.6, 0.24, Color("624832"))
	for i in 10:
		var base := 1.6 + i * 0.62
		var span := 1.75 - i * 0.145
		for j in 8:
			var angle := j * TAU / 8 + i * 1.77
			var radial := Vector3(sin(angle), 0, cos(angle))
			var mid := Vector3.UP * base + radial * span * 0.48
			var tip := Vector3.UP * (base - 0.34) + radial * span * _random.randf_range(0.75, 1.15)
			_branch(Vector3.UP * (base + 0.85), tip, span * 0.32, Color("295545").lightened(i * 0.012))
			_tuft(mid, Vector3(span * 0.53, 0.83, span * 0.53), Color("35634d").darkened(_random.randf_range(0.0, 0.2)))


func _shrub(id: String) -> void:
	for i in 7:
		var center := Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * 0.29
		center.y = _random.randf_range(0.22, 0.48)
		_tuft(center, Vector3(0.38, 0.42, 0.37), Color("4a7736").darkened(_random.randf_range(0, 0.31)))
		if id != "hedge":
			var color := Color("d65161") if id == "rose" else Color("ffdb8a")
			for k in 3:
				var flower := center + Vector3(cos(k * 2), 1.65, sin(k * 2)) * 0.21
				_tuft(flower, Vector3(0.095, 0.085, 0.095), color.lightened(0.12 * k))


func _branch(a: Vector3, b: Vector3, radius: float, tint: Color) -> void:
	if not _primitives.has("branch"):
		var cylinder := CylinderMesh.new()
		cylinder.radial_segments = 6
		cylinder.top_radius = 0.49
		cylinder.bottom_radius = 1
		cylinder.height = 1
		_primitives.branch = cylinder.get_mesh_arrays()
	var orient := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	_part(_primitives.branch, (a + b) * 0.5, orient * Basis.from_scale(Vector3(radius, a.distance_to(b), radius)), tint)


func _box(center: Vector3, dimensions: Vector3, tint: Color) -> void:
	if not _primitives.has("box"):
		_primitives.box = BoxMesh.new().get_mesh_arrays()
	_part(_primitives.box, center, Basis.from_scale(dimensions), tint)


func _tuft(center: Vector3, radii: Vector3, tint: Color) -> void:
	if not _primitives.has("tuft"):
		var sphere := SphereMesh.new()
		sphere.radius = 1
		sphere.height = 2
		sphere.radial_segments = 6
		sphere.rings = 2
		_primitives.tuft = sphere.get_mesh_arrays()
	var rotate := Basis(Vector3.UP, _random.randf_range(0, TAU))
	_part(_primitives.tuft, center, rotate * Basis.from_scale(radii), tint, true)


func _part(arrays: Array, pos: Vector3, basis: Basis, tint: Color, leaves := false) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normal_basis := basis.inverse().transposed()
	for i in indices:
		var v := vertices[i]
		var point := basis * v
		if leaves:
			point *= 1.0 + sin(v.x * 33.0 + v.z * 5.0 + _center_hash(pos)) * 0.28
		_builder.set_color(tint.darkened(maxf(0, 0.15 - v.y * 0.17)) if leaves else tint)
		_builder.set_normal((normal_basis * normals[i]).normalized())
		_builder.add_vertex(pos + point)


func _center_hash(pos: Vector3) -> float:
	return pos.x * 15.7 + pos.y * 14.3 + pos.z * 9.1
