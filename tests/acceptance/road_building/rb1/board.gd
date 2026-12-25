class_name StreetSurfaceBoard
extends Node3D
## Exercise the production providers in a standalone scratch district.
const Fixture := preload("res://tests/acceptance/road_building/rb1/fixtures.gd")
const TAPERS := [
	"add_left", "end_left", "add_right", "end_right",
	"add_second_left", "end_second_left", "add_second_right", "end_second_right",
	"add_two_way_right", "end_two_way_right", "conversion_left", "conversion_right",
]


var roads: RoadRoot
var camera := Camera3D.new()
var ground := TerrainCanvas.new()
var parking := MeshInstance3D.new()


func _tapers() -> bool:
	var recipes := load("res://assets/road_building/SurfaceRecipes.gd") as Script
	for i in TAPERS.size():
		var row: Dictionary = recipes.call("resolve", TAPERS[i])
		var tex := row.get("texture") as Texture2D
		if tex == null or row.get("key") != TAPERS[i]:
			return false
		var paint := StandardMaterial3D.new()
		paint.albedo_texture = tex
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		paint.texture_repeat = false
		var plane := PlaneMesh.new()
		plane.size = Vector2(17, 17.0 * tex.get_height() / tex.get_width())
		plane.material = paint
		var tile := MeshInstance3D.new()
		tile.mesh = plane
		tile.position = Vector3(51 + (i % 4) * 17 + 4 * ((i % 4) / 2) + (3 if i == 11 else 0), 0.02, -121 + (i / 4) * 14)
		add_child(tile)
	return true


func _ready() -> void:
	get_window().size = Vector2i(1280, 800)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 32, 0)
	sun.light_energy = 1.3
	add_child(sun)
	add_child(camera)
	add_child(ground)
	TerrainService.register_canvas(ground)
	roads = preload("res://systems/roads/RoadRoot.tscn").instantiate() as RoadRoot
	add_child(roads)
	add_child(parking)
	await get_tree().process_frame
	var ok := await _run()
	CommandStack.clear()
	TerrainService.unregister_canvas(ground)
	get_tree().quit(0 if ok else 1)


func _drive(x: float) -> bool:
	var request := {"point": Vector2(x, 7.8), "side": 1, "width_m": 4.0,
		"approach": Vector2.DOWN, "curb_plan_id": &"entrance"}
	var connection := RoadService.prepare_driveway_connection(request)
	if not connection.get("ok", false):
		push_error(str(connection))
		return false
	if not RoadService.apply_curb_plan(connection.plan).get("ok", false):
		return false
	parking.mesh = SitePreview.build_mesh(Fixture.site(x))
	return parking.mesh.get_surface_count() > 0


func _run() -> bool:
	var path := "user://street_board_%s.res" % OS.get_process_id()
	if RoadService.load_state(Fixture.rows()) != OK:
		return false
	await get_tree().process_frame
	if not _drive(-34):
		return false
	EconomyManager.reset(Fixture.District.BALANCE)
	if not await _preview():
		return false
	if not _tapers():
		return false
	if not await _shot("tapers", Vector3(78, 35, -106.9), Vector3(78, 0, -107)):
		return false
	if not await _shot("skew", Vector3(-3, 62, 122), Vector3(3, 0, 72)):
		return false
	if not await _shot("angled", Vector3(14, 15, 20), Vector3(14, 0, 16)):
		return false
	var state := roads.network.capture_state()
	if SaveService.save_to(path) != OK:
		return false
	if not await _shot("district", Vector3(0, 147, 8.1), Vector3(0, 0, 8)):
		return false
	if not await _shot("corner", Vector3(-53, 21, 31), Vector3(-29, 0, 6)):
		return false
	if not _seam(-34):
		return false
	if not await _shot("walk", Vector3(-18, 1.75, 17), Vector3(-18, 0.35, 6)):
		return false
	for step in 20:
		var z := 17.0 - step * 0.5
		camera.position = Vector3(-18, 1.65 + TerrainService.get_surface_height_at(-18, z), z)
		camera.look_at(Vector3(-18, 0.1, z - 5))
		await RenderingServer.frame_post_draw
	if not await _shot("arrival", camera.position, Vector3(-18, 0.35, 3)):
		return false
	if not RoadService.remove_curb_plan(&"entrance") or not _drive(-43):
		return false
	if not await _shot("moved", Vector3(-53, 21, 31), Vector3(-29, 0, 6)):
		return false
	if not _seam(-43):
		return false
	if not await _shot("ring", Vector3(-60, 51, -51.9), Vector3(-60, 0, -52)):
		return false
	var traffic := roads.get_node("RoadTraffic")
	if int(traffic.call("get_vehicle_counts").parked) <= 0:
		return false
	if not await _shot("kerb", Vector3(-25, 1.5, 7), Vector3(-45, 0.3, 6)):
		return false
	var rect := Rect2i(Vector2i(ground.world_to_pixel(-18, 18)) - Vector2i(5, 5), Vector2i(11, 11))
	var before := ground.get_region_bytes(rect)
	var heights := ground.get_height_region(rect)
	for i in heights.size():
		heights[i] += maxf(0.0, 5.0 - Vector2(i % 11, i / 11).distance_to(Vector2(5, 5))) * 0.06
	var balance := EconomyManager.get_balance_cents()
	if not CommandStack.commit(TerrainCommand.new(ground, rect, before, heights.to_byte_array(), -100)):
		return false
	if ground.get_region_bytes(rect) == before or not await _shot("slope", Vector3(-18, 1.75, 24), Vector3(-18, 0.35, 6)):
		return false
	if not CommandStack.undo() or ground.get_region_bytes(rect) != before or CommandStack.can_undo():
		return false
	if EconomyManager.get_balance_cents() != balance or roads.network.capture_state() != state:
		return false
	if not await _shot("restored", Vector3(-18, 1.75, 24), Vector3(-18, 0.35, 6)):
		return false
	roads.network.clear()
	if SaveService.load_from(path) != OK or roads.network.capture_state() != state:
		return false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await get_tree().process_frame
	parking.mesh = SitePreview.build_mesh(Fixture.site(-34))
	if not await _shot("reload", Vector3(-53, 21, 31), Vector3(-29, 0, 6)):
		return false
	return _seam(-34)


func _shot(label: String, eye: Vector3, target: Vector3) -> bool:
	camera.position = eye
	camera.look_at(target)
	for i in 12:
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image().save_jpg("user://rb1_%s.jpg" % label, 0.93) == OK


func _preview() -> bool:
	var a := Vector3(76, 0, -24)
	var b := Vector3(122, 0, -24)
	var eye := Vector3(99, 25, -5)
	var target := (a + b) * 0.5
	var state := roads.network.capture_state()
	var funds := EconomyManager.get_balance_cents()
	var street := roads.library.get_profile(&"street")
	var plan := roads.network.plan_placement(&"", a, b, street)
	if not plan.get("ok", false):
		push_error(str(plan))
		return false
	roads.preview.show_draft(PackedVector3Array([a, b]), street, true)
	if not await _shot("preview", eye, target):
		return false
	roads.preview.clear()
	if roads.network.capture_state() != state or funds != EconomyManager.get_balance_cents():
		return false
	if not CommandStack.commit(RoadCommand.new(roads.network, plan)):
		return false
	if roads.network.capture_state() == state or funds <= EconomyManager.get_balance_cents():
		return false
	if not await _shot("applied", eye, target):
		return false
	if not CommandStack.undo() or CommandStack.can_undo():
		return false
	if roads.network.capture_state() != state or funds != EconomyManager.get_balance_cents():
		return false
	return await _shot("undo", eye, target)


func _seam(x: float) -> bool:
	var host := roads.get_node("RoadMeshes/frontage") as MeshInstance3D
	if host == null:
		return false
	# Test actual triangles on both sides of the ownership boundary.
	var apron := Fixture.visible_top(host.mesh, Vector2(x, 7.79))
	var entry := Fixture.visible_top(parking.mesh, Vector2(x, 7.81))
	if not is_finite(apron) or not is_finite(entry) or absf(apron - entry) > 0.02:
		push_error("Driveway %s apron %s entry %s" % [x, apron, entry])
		return false
	for i in 16:
		var z := 7.81 + 0.2 * i
		var top := Fixture.visible_top(parking.mesh, Vector2(x, z))
		if not is_finite(top) or top < TerrainService.get_drawn_height_at(x, z) - 0.001:
			push_error("Driveway buried at %s" % Vector2(x, z))
			return false
	return true
