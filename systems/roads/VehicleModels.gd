class_name VehicleModels
extends RefCounted
## Cosmo's cars have a +Z nose and four wheel children. Merge by material
## once per model so all traffic can keep a single transform per vehicle.

const ROOT := "res://assets/models/cosmo/cars/"
const MODELS := ["coupe", "fenyr", "ghini", "italia", "jeep", "kamaro", "lamb", "mobil", "police", "rally", "van"]
const LAMPS := preload("res://systems/roads/vehicle_lamps.gdshader")
const MAX_WIDTH := 1.97
static var _library := {}
static var _lens: ShaderMaterial


static func mesh(index: int) -> ArrayMesh:
	var id: String = MODELS[posmod(index, MODELS.size())]
	if not _library.has(id):
		_library[id] = _assemble(id)
	return _library[id]


static func _collect(node: Node, parent: Transform3D, parts: Dictionary) -> void:
	var pose := parent
	if node is Node3D:
		pose = parent * node.transform
	if node is MeshInstance3D:
		parts[node] = pose
	for child in node.get_children():
		_collect(child, pose, parts)


static func _assemble(id: String) -> ArrayMesh:
	var scene := load(ROOT + id + ".glb") as PackedScene
	var source := scene.instantiate()
	var parts := {}
	_collect(source, Transform3D.IDENTITY, parts)
	var bounds := AABB()
	var first := true
	for part: MeshInstance3D in parts:
		var box: AABB = parts[part] * part.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var scale := minf(MAX_WIDTH / bounds.size.x, 5.0 / bounds.size.z)
	var basis := Basis(Vector3.UP, PI).scaled(Vector3.ONE * scale)
	var anchor := bounds.get_center()
	anchor.y = bounds.position.y
	var align := Transform3D(basis, -(basis * anchor))
	var by_material := {}
	var materials := {}
	for part: MeshInstance3D in parts:
		var pose: Transform3D = align * parts[part]
		for i in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(i)
			var key := material.resource_name
			if not by_material.has(key):
				var builder := SurfaceTool.new()
				builder.begin(Mesh.PRIMITIVE_TRIANGLES)
				by_material[key] = builder
				materials[key] = material
			by_material[key].append_from(part.mesh, i, pose)
	source.free()
	if _lens == null:
		_lens = ShaderMaterial.new()
		_lens.shader = LAMPS
	var result := ArrayMesh.new()
	result.resource_name = id
	for key: String in by_material:
		var builder: SurfaceTool = by_material[key]
		builder.set_material(_lens if key == "light" else materials[key])
		builder.commit(result)
		result.surface_set_name(result.get_surface_count() - 1, key)
	# The red sports car supplies only the front lenses in its emissive surface.
	if id == "lamb":
		var strip := BoxMesh.new()
		strip.size = Vector3(0.41, 0.105, 0.09)
		var rear := SurfaceTool.new()
		rear.begin(Mesh.PRIMITIVE_TRIANGLES)
		for side: float in [-1.0, 1.0]:
			var point := Vector3(side * scale * 0.65, 0.72 * scale, bounds.size.z * scale * 0.5 - 0.02)
			rear.append_from(strip, 0, Transform3D(Basis.IDENTITY, point))
		rear.set_material(_lens)
		rear.commit(result)
		result.surface_set_name(result.get_surface_count() - 1, "tail")
	return result


static func night_at(hour: int) -> bool:
	return hour < 6 or hour >= 18


static func switch_lamps(car: MeshInstance3D, night: bool) -> void:
	car.set_instance_shader_parameter(&"lamp_power", 1.0 if night else 0.13)


## Near the camera each moving car can borrow a pair of projected beams.
## Cars further away retain their illuminated lenses without extra lights.
static func headlights() -> Node3D:
	var pair := Node3D.new()
	pair.name = "Headlights"
	for side: float in [-1.0, 1.0]:
		var lamp := SpotLight3D.new()
		lamp.light_color = Color("fff2d9")
		lamp.light_energy = 6.0
		lamp.spot_range = 15.0
		lamp.spot_angle = 20.0
		lamp.spot_attenuation = 1.2
		lamp.shadow_enabled = false
		lamp.position.x = side * 0.62
		lamp.rotation_degrees = Vector3(-7.0, -side * 3.0, 0)
		pair.add_child(lamp)
	return pair

