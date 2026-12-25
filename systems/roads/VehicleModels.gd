class_name VehicleModels
extends RefCounted
## Cosmo's cars have a +Z nose and four wheel children. Merge by material
## once per model so all traffic can keep a single transform per vehicle.

const ROOT := "res://assets/models/cosmo/cars/"
const MODELS := ["coupe", "fenyr", "ghini", "italia", "jeep", "kamaro", "lamb", "mobil", "police", "rally", "van", "armor"]
const PAINT := preload("res://systems/roads/vehicle_paint.gdshader")
const SWATCHES := {
	"coupe": "424242", "fenyr": "2e2efe", "ghini": "585858", "italia": "ff0000",
	"jeep": "fe9a2e", "kamaro": "ffbf00", "lamb": "df0101", "mobil": "2e64fe",
	"police": "424242", "rally": "fe642e", "van": "8aa16d", "armor": "424242",
}
const ACCENTS := {"jeep": "ff8000", "kamaro": "dba901", "lamb": "b40404", "rally": "ff4000"}
const COLORS := ["f2efe5", "bc3543", "2c78bb", "e3a83e", "218675", "81749e"]
const PATROL := ["243e6b", "385d59", "485770", "743247", "206398", "22242c"]
const LAMPS := preload("res://systems/roads/vehicle_lamps.gdshader")
const BASE_WIDTH_M := 1.97
const BASE_LENGTH_M := 5.0
## Apply after fitting the source models so even the longest cars grow uniformly.
const VISUAL_SCALE := 1.10
static var _library := {}
static var _lens: ShaderMaterial
static var _contact: ShaderMaterial


static func mesh(index: int) -> ArrayMesh:
	var id: String = MODELS[posmod(index, MODELS.size())]
	if not _library.has(id):
		_library[id] = _assemble(id)
	return _library[id]


static func paint(car: MeshInstance3D, variation: int) -> void:
	var colors := PATROL if car.mesh.resource_name == "police" else COLORS
	var index := posmod(variation, colors.size() + 1)
	var tint := Vector3.ONE * -1.0
	if index != 0:
		var color := Color(colors[index - 1]).srgb_to_linear()
		tint = Vector3(color.r, color.g, color.b)
	car.set_instance_shader_parameter(&"body_color", tint)


static func _finish(id: String, material: StandardMaterial3D, roof_bar: bool) -> ShaderMaterial:
	var finish := ShaderMaterial.new()
	finish.shader = PAINT
	finish.set_shader_parameter(&"palette", material.albedo_texture)
	finish.set_shader_parameter(&"original", Color(SWATCHES[id]))
	finish.set_shader_parameter(&"accent", Color(ACCENTS.get(id, SWATCHES[id])))
	finish.set_shader_parameter(&"roof_bar", roof_bar)
	return finish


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
	var scale := minf(BASE_WIDTH_M / bounds.size.x, BASE_LENGTH_M / bounds.size.z) * VISUAL_SCALE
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
			# The wheel rims use the same greys as some car bodies.
			var shell := part.get_aabb().size.length() > 3.0
			if shell and key == "metallic":
				key = "paint"
			elif shell and key == "texture" and id in ["police", "jeep"]:
				key = "trim"
			if not by_material.has(key):
				var builder := SurfaceTool.new()
				builder.begin(Mesh.PRIMITIVE_TRIANGLES)
				by_material[key] = builder
				if key in ["paint", "trim"]:
					materials[key] = _finish(id, material, key == "trim" and id == "police")
				else:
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
		strip.size = Vector3(0.41, 0.105, 0.09) * VISUAL_SCALE
		var rear := SurfaceTool.new()
		rear.begin(Mesh.PRIMITIVE_TRIANGLES)
		for side: float in [-1.0, 1.0]:
			var point := Vector3(side * scale * 0.65, 0.72 * scale, bounds.size.z * scale * 0.5 - 0.02 * VISUAL_SCALE)
			rear.append_from(strip, 0, Transform3D(Basis.IDENTITY, point))
		rear.set_material(_lens)
		rear.commit(result)
		result.surface_set_name(result.get_surface_count() - 1, "tail")
	# A soft contact shadow stays attached to the car at every zoom level.
	if _contact == null:
		_contact = ShaderMaterial.new()
		_contact.shader = preload("res://systems/roads/vehicle_contact.gdshader")
	var footprint := PlaneMesh.new()
	footprint.size = Vector2(bounds.size.x, bounds.size.z) * scale
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, footprint.get_mesh_arrays())
	result.surface_set_name(result.get_surface_count() - 1, "contact")
	result.surface_set_material(result.get_surface_count() - 1, _contact)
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
		lamp.position.x = side * 0.62 * VISUAL_SCALE
		lamp.rotation_degrees = Vector3(-7.0, -side * 3.0, 0)
		pair.add_child(lamp)
	return pair

