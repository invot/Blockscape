extends Node3D
## BC3.3 isolated preview: representative exterior details on greybox houses,
## with no district, no HUD and no save. Run it windowed to look at the geometry:
##
##   "$(bash scripts/godot.sh)" --path . --write-movie shots/bc33/preview.png \
##       --quit-after 6 res://systems/building_editor/features/details/details_preview.tscn
##
## The headless suite never loads this scene; it is a visual harness only.

const STORY_HEIGHT := 2.8
const HOUSE_COLOR := Color(0.66, 0.63, 0.58)


func _ready() -> void:
	_setup_world()
	_add_porch(Vector3(-16.0, 0.0, 0.0))
	_add_balcony(Vector3(-8.0, 0.0, 0.0))
	_add_loggia(Vector3(0.0, 0.0, 0.0))
	_add_awning(Vector3(8.0, 0.0, 0.0))
	_add_bridge(Vector3(-4.0, 0.0, 13.0))


# --- examples ----------------------------------------------------------------


func _add_porch(origin: Vector3) -> void:
	var rect := Rect2(0.0, 0.0, 6.0, 4.0)
	var story := _story(&"story_1", 0.0, rect)
	var context := ExteriorDetails.context_from_stories([story], 0.0)
	context["available_run"] = 2.0
	_add_house(origin, rect, STORY_HEIGHT)
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(3.0, 4.0))
	if porch == null:
		return
	porch.width = 3.6
	porch.depth = 2.0
	porch.elevation_offset = 0.4
	porch.params["columns"] = "corners"
	porch.params["rail_infill"] = "balusters"
	_add_detail(porch, context, origin)


func _add_balcony(origin: Vector3) -> void:
	var rect := Rect2(0.0, 0.0, 6.0, 4.0)
	var context := _two_storey_context(rect)
	_add_house(origin, rect, STORY_HEIGHT * 2.0)
	var balcony := ExteriorDetails.make_placement(&"balcony", &"story_2", &"wall", Vector2(3.0, 4.0))
	if balcony == null:
		return
	balcony.width = 3.0
	balcony.depth = 1.6
	balcony.params["rail_infill"] = "glass"
	_add_detail(balcony, context, origin)


func _add_loggia(origin: Vector3) -> void:
	var rect := Rect2(0.0, 0.0, 6.0, 4.0)
	var context := _two_storey_context(rect)
	_add_house(origin, rect, STORY_HEIGHT * 2.0)
	var loggia := ExteriorDetails.make_placement(&"loggia", &"story_2", &"wall", Vector2(3.0, 4.0))
	if loggia == null:
		return
	loggia.width = 4.2
	loggia.depth = 2.2
	loggia.params["column_spacing"] = 2.1
	loggia.params["rail_infill"] = "panel"
	_add_detail(loggia, context, origin)


func _add_awning(origin: Vector3) -> void:
	var rect := Rect2(0.0, 0.0, 6.0, 4.0)
	var story := _story(&"story_1", 0.0, rect)
	var context := ExteriorDetails.context_from_stories([story], 0.0)
	_add_house(origin, rect, STORY_HEIGHT)
	var awning := ExteriorDetails.make_placement(&"awning", &"story_1", &"wall", Vector2(3.0, 4.0))
	if awning == null:
		return
	awning.width = 4.4
	awning.depth = 2.0
	awning.params["mount_height"] = 2.5
	awning.params["valance"] = 0.35
	_add_detail(awning, context, origin)


func _add_bridge(origin: Vector3) -> void:
	var near_rect := Rect2(0.0, 0.0, 6.0, 4.0)
	var far_rect := Rect2(12.0, 0.0, 6.0, 4.0)
	var context := ExteriorDetails.context_from_stories([
		_story(&"story_a", 0.0, near_rect),
		_story(&"story_b", STORY_HEIGHT, far_rect),
	], 0.0)
	_add_house(origin, near_rect, STORY_HEIGHT)
	_add_house(origin + Vector3(12.0, 0.0, 0.0), far_rect, STORY_HEIGHT * 2.0)
	var bridge := ExteriorDetails.make_placement(&"bridge", &"story_a", &"wall", Vector2(6.0, 2.0))
	if bridge == null:
		return
	bridge.width = 2.4
	bridge.depth = 0.3
	bridge.span = {"kind": "slab", "story_id": "story_b", "point": Vector2(12.0, 2.0), "source_id": "", "t": 0.5, "face": 1}
	bridge.params["rail_infill"] = "glass"
	_add_detail(bridge, context, origin)


# --- scene helpers -----------------------------------------------------------


func _two_storey_context(rect: Rect2) -> Dictionary:
	return ExteriorDetails.context_from_stories([
		_story(&"story_1", 0.0, rect),
		_story(&"story_2", STORY_HEIGHT, rect),
	], 0.0)


func _add_house(origin: Vector3, rect: Rect2, height: float) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(rect.size.x, height, rect.size.y)
	var material := StandardMaterial3D.new()
	material.albedo_color = HOUSE_COLOR
	material.roughness = 0.92
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.material_override = material
	instance.position = origin + Vector3(rect.get_center().x, height * 0.5, rect.get_center().y)
	add_child(instance)


func _add_detail(placement: DetailPlacement, context: Dictionary, origin: Vector3) -> void:
	var resolved := ExteriorDetails.evaluate(placement, context)
	if not bool(resolved.get("ok", false)):
		push_error("DetailsPreview: %s did not solve" % String(placement.descriptor_id))
		return
	if bool(resolved.get("blocking", false)):
		push_warning("DetailsPreview: %s is blocking" % String(placement.descriptor_id))
	var mesh := ExteriorDetails.build_mesh(resolved)
	if mesh.get_surface_count() == 0:
		push_error("DetailsPreview: %s built no mesh" % String(placement.descriptor_id))
		return
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = origin
	add_child(instance)


func _story(story_id: StringName, elevation: float, rect: Rect2) -> Dictionary:
	var loop := PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])
	var loops: Array[PackedVector2Array] = [Geom2D.to_ccw(loop)]
	var blocks: Array[Dictionary] = [{"block_id": StringName("block_%s" % String(story_id)), "rect": rect}]
	return {
		"story_id": story_id,
		"id": story_id,
		"label": "Story %s" % String(story_id),
		"height": STORY_HEIGHT,
		"elevation": elevation,
		"exterior_loops": loops,
		"blocks": blocks,
		"components": [],
	}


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
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)

	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.20, 0.23, 0.21)
	ground_material.roughness = 1.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120.0, 120.0)
	ground.mesh = plane
	ground.material_override = ground_material
	ground.position = Vector3(0.0, -0.01, 6.0)
	add_child(ground)

	var camera := Camera3D.new()
	camera.fov = 50.0
	camera.position = Vector3(19.0, 14.0, 26.0)
	add_child(camera)
	camera.look_at(Vector3(-1.0, 2.4, 6.0))
	camera.current = true
