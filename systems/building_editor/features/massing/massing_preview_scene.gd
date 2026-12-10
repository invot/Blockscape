extends Node3D
## BC3.5 isolated preview: a 20-story linked stack with an 8 m lobby, a detached
## top story, curved storefronts, split-level podium pads and stair/ramp access.
##
## Run it windowed to look at the geometry:
##   "$(bash scripts/godot.sh)" --path . --write-movie shots/bc35/preview.png \
##       --quit-after 6 res://systems/building_editor/features/massing/massing_preview.tscn
##
## The headless suite never loads this scene. It is a visual harness only.

const LOBBY_HEIGHT := 8.0
const STORY_HEIGHT := 3.0
const GLASS_COLOR := Color(0.42, 0.62, 0.74, 0.55)

var _footprints: Dictionary = {}


func _ready() -> void:
	_setup_world()
	var plan := _fixture_plan()
	var evaluated := MassingPlan.evaluate(plan, {"ground_y": 0.0, "max_run": 20.0})
	if bool(evaluated.get("blocking", false)):
		push_warning("MassingPreview: the fixture is blocking")
	var mesh := MassingPreview.build_mesh(evaluated, _footprints, {"ground_y": 0.0, "facade": "concrete"})
	if mesh.get_surface_count() == 0:
		push_error("MassingPreview: the fixture built no mesh")
		return
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)
	_add_glass_curves(evaluated)
	_add_caption(evaluated)


func _fixture_plan() -> Dictionary:
	var rows: Array = []
	rows.append({"story_id": &"story_lobby", "height": LOBBY_HEIGHT})
	for index in 19:
		var number := index + 2
		var stack_id: StringName = &"story_02"
		if number == 20:
			# The top story is detached: its own stack, same index and base.
			stack_id = &"story_20"
		rows.append({
			"story_id": StringName("story_%02d" % number),
			"height": STORY_HEIGHT,
			"stack_id": stack_id,
		})
	var loaded := MassingPlan.from_stories(rows)
	var plan: Dictionary = loaded["plan"]
	_footprints[String(&"story_lobby")] = Rect2(-12.0, -9.0, 24.0, 18.0)
	for index in 19:
		var number := index + 2
		var rect: Rect2
		if number <= 5:
			rect = Rect2(-10.0, -7.5, 20.0, 15.0)
		elif number <= 15:
			rect = Rect2(-8.0, -6.0, 16.0, 12.0)
		else:
			rect = Rect2(-6.0, -4.5, 12.0, 9.0)
		_footprints[String(StringName("story_%02d" % number))] = rect

	var front := MassingCurve.make(&"story_lobby", Vector2(-7.0, 9.0), Vector2(7.0, 9.0), 0.3, {
		"curve_id": &"curve_storefront",
		"height": LOBBY_HEIGHT,
		"thickness": 0.18,
		"segments": 20,
	})
	var side := MassingCurve.make(&"story_lobby", Vector2(12.0, -4.0), Vector2(12.0, 4.0), -0.2, {
		"curve_id": &"curve_corner",
		"height": LOBBY_HEIGHT,
		"thickness": 0.18,
		"segments": 16,
	})
	plan = MassingPlan.add_curve(plan, front)["plan"]
	plan = MassingPlan.add_curve(plan, side)["plan"]
	plan = MassingPlan.add_platform(plan, &"story_lobby", Rect2(5.0, 9.0, 6.0, 3.0), 0.4, {
		"platform_id": &"level_plaza",
	})["plan"]
	plan = MassingPlan.add_platform(plan, &"story_lobby", Rect2(-12.0, 9.0, 5.0, 3.5), 1.2, {
		"platform_id": &"level_dock",
	})["plan"]
	plan = MassingPlan.add_access(plan, &"level_plaza", MassingAccess.KIND_STAIR,
		MassingGeom.SIDE_SOUTH, 0.5, {"access_id": &"access_plaza"})["plan"]
	plan = MassingPlan.add_access(plan, &"level_dock", MassingAccess.KIND_RAMP,
		MassingGeom.SIDE_SOUTH, 0.5, {"access_id": &"access_dock", "width": 1.6})["plan"]
	return plan


## The curve ribbon in the shared mesh is concrete; add a glass overlay just
## outside it so the curved storefront reads in the preview.
func _add_glass_curves(evaluated: Dictionary) -> void:
	for raw in evaluated.get("curves", []) as Array:
		if not (raw is Dictionary):
			continue
		var curve: Dictionary = raw
		var points := MassingCurve.polyline(curve, int(curve.get("segments", 16)))
		if points.size() < 2:
			continue
		var base := float(MassingStack.story_base(
			MassingPlan.stories_of(evaluated["plan"]),
			StringName(str(curve["story_id"]))
		)) + 0.12
		var height := maxf(float(curve.get("height", LOBBY_HEIGHT)) * 0.72, 0.5)
		var mesh := _ribbon_mesh(points, float(curve.get("thickness", 0.18)) * 0.6, base, height)
		if mesh.get_surface_count() == 0:
			continue
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = GLASS_COLOR
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.metallic = 0.2
		material.roughness = 0.15
		instance.material_override = material
		add_child(instance)


func _ribbon_mesh(points: PackedVector2Array, thickness: float, base_y: float, height: float) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	var half := thickness * 0.5
	var top := base_y + height
	for index in points.size() - 1:
		var a := points[index]
		var b := points[index + 1]
		var delta := b - a
		if delta.length_squared() <= 0.0000001:
			continue
		var normal := Vector2(-delta.y, delta.x).normalized()
		var a_left := a - normal * half
		var b_left := b - normal * half
		var a_right := a + normal * half
		var b_right := b + normal * half
		var outward := Vector3(normal.x, 0.0, normal.y)
		surfaces.add_quad(
			Vector3(a_right.x, base_y, a_right.y),
			Vector3(b_right.x, base_y, b_right.y),
			Vector3(b_right.x, top, b_right.y),
			Vector3(a_right.x, top, a_right.y),
			outward, &"glass"
		)
		surfaces.add_quad(
			Vector3(b_left.x, base_y, b_left.y),
			Vector3(a_left.x, base_y, a_left.y),
			Vector3(a_left.x, top, a_left.y),
			Vector3(b_left.x, top, b_left.y),
			-outward, &"glass"
		)
	return surfaces.commit(BuildingMaterials.all())


func _add_caption(evaluated: Dictionary) -> void:
	var quantities: Dictionary = evaluated.get("quantities", {})
	var layer := CanvasLayer.new()
	add_child(layer)
	var label := Label.new()
	label.text = "BC3.5 massing — %d stories · %.0f m lobby · linked stack · 1 detached\n%d curves · %d split levels · %d access anchors" % [
		int(quantities.get("story_count", 0)),
		LOBBY_HEIGHT,
		int(quantities.get("curve_count", 0)),
		int(quantities.get("platform_count", 0)),
		int(quantities.get("access_count", 0)),
	]
	label.position = Vector2(28.0, 22.0)
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color(0.93, 0.95, 0.98))
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.09, 0.9))
	label.add_theme_constant_override("outline_size", 8)
	layer.add_child(label)


func _setup_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.13, 0.20, 0.31)
	sky_material.sky_horizon_color = Color(0.60, 0.66, 0.72)
	sky_material.ground_bottom_color = Color(0.08, 0.10, 0.12)
	sky_material.ground_horizon_color = Color(0.38, 0.42, 0.44)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.9
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -34.0, 0.0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	add_child(sun)

	# Fill from the opposite side so the shadowed faces still read as mass.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-26.0, 146.0, 0.0)
	fill.light_energy = 0.5
	fill.light_color = Color(0.74, 0.82, 0.96)
	fill.shadow_enabled = false
	add_child(fill)

	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.20, 0.23, 0.21)
	ground_material.roughness = 1.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(260.0, 260.0)
	ground.mesh = plane
	ground.material_override = ground_material
	ground.position = Vector3(0.0, -0.02, 6.0)
	add_child(ground)

	var camera := Camera3D.new()
	camera.fov = 40.0
	add_child(camera)
	if OS.get_cmdline_user_args().has("base"):
		# Close view of the 8 m lobby, the curved storefronts, the two pads and
		# their stair/ramp anchors. Used for the second evidence frame.
		camera.fov = 44.0
		camera.look_at_from_position(Vector3(26.0, 13.0, 34.0), Vector3(0.0, 4.5, 0.0), Vector3.UP)
	else:
		# Far 3/4 view: the whole 20-story stack, its setbacks and the roof.
		camera.look_at_from_position(Vector3(104.0, 58.0, 132.0), Vector3(0.0, 32.0, 0.0), Vector3.UP)
	camera.current = true
