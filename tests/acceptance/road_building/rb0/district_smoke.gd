class_name RoadBaselineSmoke
extends Node3D
## Windowed smoke using the production renderer, tool, command stack and site builder.
const Fixture := preload("res://tests/acceptance/road_building/rb0/district.gd")
const FOLDER := "res://agent-runs/road-building/wave-0/RB0.1.evidence/"
var roads: RoadRoot
var camera := Camera3D.new()


func _ready() -> void:
	get_window().size = Vector2i(1100, 700)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-60, 25, 0)
	light.light_energy = 1.5
	add_child(light)
	var plane := PlaneMesh.new()
	plane.size = Vector2(220, 200)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("87a074")
	plane.material = material
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.position.y = -0.025
	add_child(ground)
	add_child(camera)
	roads = preload("res://systems/roads/RoadRoot.tscn").instantiate() as RoadRoot
	add_child(roads)
	await get_tree().process_frame
	var ok: bool = await _exercise()
	ToolService.deactivate()
	CommandStack.clear()
	get_tree().quit(0 if ok else 1)


func _exercise() -> bool:
	var path := "user://rb0_district_%d.res" % OS.get_process_id()
	var district := Fixture.district()
	if RoadService.load_state(district.get_section(&"roads")) != OK:
		return false
	EconomyManager.reset(Fixture.BALANCE)
	if SaveService.save_to(path) != OK:
		return false
	roads.network.clear()
	if SaveService.load_from(path) != OK or roads.network.get_segment_count() != 5:
		return false
	var before := roads.network.capture_state()
	var start := Fixture.route(roads.network)
	if start.size() != 2 or not await _shot("junction", Vector3(0, 36, 30), Vector3.ZERO):
		return false
	var tool := roads.road_tool
	ToolService.activate_tool(tool)
	tool.use_profile(roads.library.get_profile(&"street"))
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	var a := {"hit": true, "position": Vector3(-50, 0, 48), "normal": Vector3.UP}
	var b := {"hit": true, "position": Vector3(50, 0, 48), "normal": Vector3.UP}
	tool.handle_pointer(button, a)
	tool.handle_pointer(InputEventMouseMotion.new(), b)
	button.pressed = false
	tool.handle_pointer(button, b)
	ToolService.deactivate()
	if roads.network.get_segment_count() != 6 or EconomyManager.get_balance_cents() >= Fixture.BALANCE:
		return false
	var stalls: Array[Dictionary] = []
	for i in 6:
		var x := float(i) * 2.7 - 8.1
		stalls.append({"polygon": PackedVector2Array([
			Vector2(x, 56), Vector2(x+2.5, 56), Vector2(x+2.5, 61), Vector2(x, 61),
		])})
	var parking := MeshInstance3D.new()
	var data := {"kind": &"parking", "world": {"details": {"stalls": stalls}}}
	parking.mesh = SitePreview.build_mesh({"items": [data]})
	if parking.mesh.get_surface_count() == 0:
		return false
	add_child(parking)
	if not await _shot("parking", Vector3(10, 26, 66), Vector3(0, 0, 44)):
		return false
	parking.free()
	if not CommandStack.undo() or roads.network.capture_state() != before:
		return false
	if EconomyManager.get_balance_cents() != Fixture.BALANCE or CommandStack.get_undo_count() != 0:
		return false
	if not await _shot("undo", Vector3(10, 26, 66), Vector3(0, 0, 44)):
		return false
	roads.network.clear()
	var loaded := SaveService.load_from(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return loaded == OK and roads.network.capture_state() == before and Fixture.route(roads.network) == start


func _shot(label: String, eye: Vector3, target: Vector3) -> bool:
	camera.position = eye
	camera.look_at(target)
	for i in 8:
		await RenderingServer.frame_post_draw
	var shot := get_viewport().get_texture().get_image()
	return shot.save_jpg(FOLDER + label + ".jpg", 0.92) == OK
