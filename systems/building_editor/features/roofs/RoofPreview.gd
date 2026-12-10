extends Node3D
## BC3.1 isolated preview: four representative roofs on plinths, no district,
## no HUD, no save. Run it windowed to look at the geometry:
##
##   "$(bash scripts/godot.sh)" --path . --write-movie shots/bc31/preview.png \
##       --quit-after 8 res://systems/building_editor/features/roofs/roof_preview.tscn
##
## It is a visual harness only. The headless suite never loads this scene.

const PLINTH_HEIGHT := 1.0


func _ready() -> void:
	_setup_world()
	_add_example(&"hip", _rect(10.0, 6.0), Vector3(-8.0, 0.0, -4.0), Color(0.36, 0.42, 0.52))
	_add_example(&"shed", _rect(10.0, 6.0), Vector3(4.0, 0.0, -4.0), Color(0.52, 0.36, 0.30))
	# The dome sits on the trapezoid the review used: the outer ring must meet the
	# eave at all four corners, not start 2.27 m up at the two short-edge corners.
	_add_example(&"dome", _trapezoid(), Vector3(-8.0, 0.0, 6.0), Color(0.30, 0.46, 0.40))
	_add_example(&"barrel", _rect(10.0, 6.0), Vector3(4.0, 0.0, 6.0), Color(0.46, 0.40, 0.30))


func _setup_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.22, 0.34)
	sky_material.sky_horizon_color = Color(0.62, 0.68, 0.74)
	sky_material.ground_bottom_color = Color(0.10, 0.12, 0.14)
	sky_material.ground_horizon_color = Color(0.42, 0.46, 0.48)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -34.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)

	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.20, 0.23, 0.21)
	ground_material.roughness = 1.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(70.0, 70.0)
	ground.mesh = plane
	ground.material_override = ground_material
	ground.position = Vector3(0.0, -0.01, 0.0)
	add_child(ground)

	var camera := Camera3D.new()
	camera.fov = 46.0
	camera.position = Vector3(18.0, 13.0, 20.0)
	add_child(camera)
	camera.look_at(Vector3(0.0, 2.0, 1.0))
	camera.current = true


func _add_example(
	profile: StringName,
	outline: PackedVector2Array,
	position: Vector3,
	roof_color: Color
) -> void:
	var bounds := _bounds(outline)
	var centre := bounds.get_center()
	var plinth_material := StandardMaterial3D.new()
	plinth_material.albedo_color = Color(0.58, 0.56, 0.52)
	plinth_material.roughness = 0.95
	var plinth := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(bounds.size.x + 0.6, PLINTH_HEIGHT, bounds.size.y + 0.6)
	plinth.mesh = box
	plinth.material_override = plinth_material
	plinth.position = position + Vector3(centre.x, PLINTH_HEIGHT * 0.5, centre.y)
	add_child(plinth)

	var roof_material := StandardMaterial3D.new()
	roof_material.albedo_color = roof_color
	roof_material.roughness = 0.72
	var trim_material := BuildingMaterials.get_material(&"trim")
	var result := RoofPiecePlanner.build({
		"profile": profile,
		"outline": outline,
		"base_y": PLINTH_HEIGHT,
	}, {
		&"roof": roof_material,
		&"trim": trim_material,
		&"gutter": trim_material,
	})
	if not bool(result["ok"]):
		push_error("RoofPreview: %s did not build" % profile)
		return
	var instance := MeshInstance3D.new()
	instance.mesh = result["mesh"]
	instance.position = position
	add_child(instance)


func _rect(width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0),
		Vector2(width, 0),
		Vector2(width, depth),
		Vector2(0, depth),
	])


func _trapezoid() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(8, 5), Vector2(2, 5),
	])


func _bounds(poly: PackedVector2Array) -> Rect2:
	var minimum := poly[0]
	var maximum := poly[0]
	for point in poly:
		minimum.x = minf(minimum.x, point.x)
		minimum.y = minf(minimum.y, point.y)
		maximum.x = maxf(maximum.x, point.x)
		maximum.y = maxf(maximum.y, point.y)
	return Rect2(minimum, maximum - minimum)
