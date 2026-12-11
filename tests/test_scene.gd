extends "res://tests/TestCase.gd"
## Contract §10 scene test: the real Main.tscn loads, the tree matches the frozen
## topology, WorldRefs resolves, and the camera clamps at the district edge.

const SCENE_PATH := "res://scenes/Main.tscn"

## B6: a fixed user:// name let two suites running at once delete each other's file.
## The name now carries the process id, a microsecond tick and a per-process serial.
static var _temp_serial := 0


## Minimal inspectable: SelectionService only requires get_inspect_rows().
class FakeInspectable extends Node3D:
	func get_inspect_rows() -> Array[Dictionary]:
		return []


func test_main_scene_topology() -> void:
	var main := _spawn()
	if main == null:
		return
	check_eq(ProjectSettings.get_setting("application/run/main_scene"), SCENE_PATH, "main scene is Main.tscn")
	check_almost(main.anchor_right, 1.0, 0.0001, "root anchors full width")
	check_almost(main.anchor_bottom, 1.0, 0.0001, "root anchors full height")

	var host := main.get_node_or_null("%ViewportHost") as SubViewportContainer
	check_true(host != null, "ViewportHost is a SubViewportContainer")
	if host != null:
		check_true(host.stretch, "ViewportHost stretches the viewport")
		check_eq(host.mouse_filter, Control.MOUSE_FILTER_STOP, "ViewportHost consumes world input")

	var viewport := main.get_node_or_null("%WorldViewport") as SubViewport
	check_true(viewport != null, "WorldViewport is a SubViewport")
	if viewport != null:
		check_true(viewport.own_world_3d, "viewport owns its 3D world")
		check_eq(viewport.render_target_update_mode, SubViewport.UPDATE_ALWAYS, "viewport updates always")

	check_true(main.get_node_or_null("%World") is Node3D, "World is a Node3D")
	check_true(main.get_node_or_null("%BlurChain") is Node, "BlurChain is a Node")
	check_true(main.get_node_or_null("%HUD") is CanvasLayer, "HUD is a CanvasLayer")
	main.free()


func test_world_contents() -> void:
	var main := _spawn()
	if main == null:
		return

	var sun := main.get_node_or_null("%Sun") as DirectionalLight3D
	check_true(sun != null, "Sun is a DirectionalLight3D")
	if sun != null:
		check_true(sun.shadow_enabled, "Sun casts shadows")
		check_eq(
			sun.directional_shadow_mode,
			DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
			"Sun uses two shadow cascades"
		)

	var world_environment := main.get_node_or_null("%WorldEnvironment") as WorldEnvironment
	check_true(world_environment != null, "WorldEnvironment exists")
	if world_environment != null:
		var environment := world_environment.environment
		check_true(environment != null, "WorldEnvironment has an Environment")
		if environment != null:
			check_true(environment.ssao_enabled, "SSAO is on")
			check_true(environment.ssil_enabled, "SSIL is on")
			check_true(environment.glow_enabled, "glow is on")
			check_false(environment.sdfgi_enabled, "SDFGI is off (ADR-011)")

	var ground := main.get_node_or_null("%Ground") as MeshInstance3D
	check_true(ground != null, "greybox ground exists")
	if ground != null:
		var plane := ground.mesh as PlaneMesh
		check_true(plane != null, "ground uses a PlaneMesh")
		if plane != null:
			check_eq(plane.size, Vector2(400, 400), "ground is 400 x 400 m")

	var boundary := main.get_node_or_null("%Boundary") as MeshInstance3D
	check_true(boundary != null, "boundary exists")
	if boundary != null:
		check_true(boundary.mesh != null, "boundary has a mesh")
		if boundary.mesh != null:
			check_true(boundary.mesh.get_surface_count() > 0, "boundary has line geometry")
			var bounds := boundary.get_aabb()
			check_almost(bounds.position.x, -200.0, 0.01, "boundary starts at -200 X")
			check_almost(bounds.position.z, -200.0, 0.01, "boundary starts at -200 Z")
			check_almost(bounds.size.x, 400.0, 0.01, "boundary spans 400 m X")
			check_almost(bounds.size.z, 400.0, 0.01, "boundary spans 400 m Z")
			check_almost(bounds.size.y, 6.0, 0.01, "boundary is 6 m tall")

	var layer_roots := main.get_node_or_null("%LayerRoots") as Node3D
	check_true(layer_roots != null, "LayerRoots exists")
	if layer_roots != null:
		var actual: Array[String] = []
		for child in layer_roots.get_children():
			actual.append(String(child.name))
		var expected: Array[String] = ["RoadRoot", "ParcelRoot", "BuildingRoot", "PropRoot", "AgentRoot"]
		check_eq(actual, expected, "layer roots are present in contract order")

	var cameras := main.find_children("*", "Camera3D", true, false)
	check_eq(cameras.size(), 1, "exactly one Camera3D")
	check_true(cameras.size() == 1 and cameras[0] is RTSCamera3D, "camera uses RTSCamera3D")
	main.free()


func test_world_refs_resolve_and_clear() -> void:
	var main := _spawn()
	if main == null:
		return
	var refs := WorldRefs.current
	check_true(refs != null, "WorldRefs.current is set")
	if refs != null:
		check_eq(refs.world_viewport, main.get_node("%WorldViewport"), "WorldRefs exposes the viewport")
		check_eq(refs.world, main.get_node("%World"), "WorldRefs exposes the world")
		check_eq(refs.camera, main.get_node("%RTSCamera3D"), "WorldRefs exposes the camera")
		check_eq(refs.layer_roots.get_child_count(), 5, "WorldRefs exposes the five layer roots")
		check_true(refs.terrain_canvas != null, "WorldRefs exposes TerrainCanvas")
		check_eq(refs.blur_chain, main.get_node("%BlurChain"), "WorldRefs exposes BlurChain")
		check_eq(
			refs.get_layer_root(&"RoadRoot"),
			refs.layer_roots.get_node("RoadRoot"),
			"named layer root lookup"
		)
	main.free()
	check_true(WorldRefs.current == null, "WorldRefs clears itself on scene exit")


func test_camera_clamps() -> void:
	var main := _spawn()
	if main == null:
		return
	var camera := main.get_node_or_null("%RTSCamera3D") as RTSCamera3D
	check_true(camera != null, "camera node has the RTSCamera3D script")
	if camera == null:
		main.free()
		return

	check_eq(camera.clamp_focus(Vector3(1000, 0, -1000)), Vector3(240, 0, -240), "focus clamps at +X/-Z")
	check_eq(camera.clamp_focus(Vector3(-1000, 4, 1000)), Vector3(-240, 4, 240), "focus clamps at -X/+Z")
	check_eq(camera.clamp_elevation(0.0), 10.0, "zoom floor is 10 m")
	check_eq(camera.clamp_elevation(999.0), 350.0, "zoom ceiling is 350 m")
	var ground := TerrainService.get_height_at(0.0, 0.0)
	check_almost(camera.clamp_height(Vector3(0, ground - 2.0, 0)).y, ground + 3.0, 0.001, "camera stays 3 m above the terrain")

	camera.set_view(Vector3.ZERO, 0.0, 120.0, 100.0)
	check_eq(camera.get_pitch_degrees(), 80.0, "pitch clamps at 80 degrees")
	camera.set_view(Vector3.ZERO, 0.0, 0.0, 100.0)
	check_eq(camera.get_pitch_degrees(), 25.0, "pitch clamps at 25 degrees")

	camera.set_view(Vector3.ZERO, 0.0, 60.0, 100.0)
	camera.step_yaw(1)
	camera.snap_to_target()
	check_almost(camera.get_yaw_degrees(), 45.0, 0.01, "Q/E steps 45 degrees")
	camera.zoom_by(0.5)
	camera.snap_to_target()
	check_eq(camera.get_elevation(), 50.0, "wheel zoom scales elevation")

	var target := Node3D.new()
	target.position = Vector3(100, 0, -100)
	main.get_node("%World").add_child(target)
	camera.frame(target)
	camera.snap_to_target()
	check_eq(camera.get_focus(), Vector3(100, 0, -100), "F frames a Node3D target")
	check_eq(camera.get_elevation(), 72.0, "framing sets elevation from the target radius")
	target.free()

	camera.frame_position(Vector3(500, 0, 500), 50.0)
	camera.snap_to_target()
	check_eq(camera.get_focus(), Vector3(240, 0, 240), "frame clamps the focus")
	check_eq(camera.get_elevation(), 200.0, "frame sets elevation from the target radius")

	camera.set_view(Vector3(1000, 0, 1000), 0.0, 65.0, 340.0)
	check_eq(camera.get_focus(), Vector3(240, 0, 240), "set_view clamps the focus")
	check_true(camera.global_position.y >= 3.0, "camera stays above the terrain")

	# CR-007: the pan target is clamped, not the derived eye. At max zoom / shallow pitch the
	# focus still lands on the block edge and the eye keeps the requested elevation.
	camera.set_view(Vector3(1000, 0, 1000), 0.0, 25.0, 350.0)
	check_eq(camera.get_focus(), Vector3(240, 0, 240), "shallow max-zoom focus stays in bounds")
	check_eq(camera.get_elevation(), 350.0, "shallow max-zoom keeps the requested elevation")

	SelectionService.clear_selection()
	var inspectable := FakeInspectable.new()
	inspectable.position = Vector3(50, 0, 50)
	main.get_node("%World").add_child(inspectable)
	SelectionService.set_selection(inspectable)
	camera.frame(SelectionService.get_selected())
	camera.snap_to_target()
	check_eq(camera.get_focus(), Vector3(50, 0, 50), "F frames the selected inspectable")
	SelectionService.clear_selection()
	inspectable.free()
	main.free()


func test_lane_root_installer_instantiates_a_present_scene() -> void:
	var packed := PackedScene.new()
	var temp_root := Node3D.new()
	temp_root.name = "P02TempRoot"
	check_eq(packed.pack(temp_root), OK, "temp lane scene packs")
	temp_root.free()
	var path := _unique_user_scene_path("__p02_lane_root")
	var save_error := ResourceSaver.save(packed, path)
	check_eq(save_error, OK, "temp lane scene saves")

	if save_error == OK:
		var main := _spawn()
		if main != null:
			check_true(main.install_lane_root(path), "installer accepts a present scene")
			check_true(
				main.get_node("%World").get_node_or_null("P02TempRoot") != null,
				"lane root lands under World"
			)
			main.free()

	_remove_user_file(path)
	check_false(FileAccess.file_exists(path), "the temp lane scene is cleaned up")


## B6: two suites in one checkout share user://, so the temp name must not collide
## between them and one suite must never delete the other's file.
func test_lane_root_temp_paths_are_unique_and_removed() -> void:
	var first := _unique_user_scene_path("__p02_lane_root")
	var second := _unique_user_scene_path("__p02_lane_root")
	check_ne(first, second, "each call gets its own temp scene name")
	check_true(first.contains(str(OS.get_process_id())), "the name carries the process id")

	var packed := PackedScene.new()
	var temp_root := Node3D.new()
	check_eq(packed.pack(temp_root), OK, "the probe scene packs")
	temp_root.free()
	check_eq(ResourceSaver.save(packed, first), OK, "the first suite writes its temp scene")
	check_eq(ResourceSaver.save(packed, second), OK, "a second suite writes its own beside it")
	check_true(FileAccess.file_exists(first), "the second suite did not touch the first suite's file")
	_remove_user_file(first)
	_remove_user_file(second)
	check_false(FileAccess.file_exists(first), "the first temp file is removed")
	check_false(FileAccess.file_exists(second), "the second temp file is removed")


func test_lane_root_list_matches_contract() -> void:
	var expected := [
		"res://systems/terrain/TerrainRoot.tscn",
		"res://systems/roads/RoadRoot.tscn",
		"res://systems/zoning/ParcelRoot.tscn",
		"res://systems/building_editor/BuildingRoot.tscn",
		"res://systems/interaction/InteractionRoot.tscn",
		"res://systems/sim/AgentRoot.tscn",
		"res://systems/utilities/UtilityRoot.tscn",
		"res://systems/metrics/MetricsRoot.tscn",
		"res://systems/mobility/MobilityRoot.tscn",
		"res://systems/scenarios/ScenarioRoot.tscn",
		"res://systems/economy/EconomyRoot.tscn",
		"res://systems/community/CommunityRoot.tscn",
	]
	check_eq(Main.LANE_ROOTS, expected, "lane root list matches contract §10")
	for path in Main.LANE_ROOTS:
		check_true(String(path).begins_with("res://systems/"), "%s is a systems scene" % path)


## A throwaway scene path no other suite or test can be writing: the process id keeps
## two processes apart, the tick and the serial keep two calls in one process apart
## (B6). Always pair it with _remove_user_file().
func _unique_user_scene_path(prefix: String) -> String:
	_temp_serial += 1
	return "user://%s_%d_%d_%d.tscn" % [prefix, OS.get_process_id(), Time.get_ticks_usec(), _temp_serial]


func _remove_user_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _spawn() -> Control:
	var packed := load(SCENE_PATH) as PackedScene
	check_true(packed != null, "Main.tscn loads as a PackedScene")
	if packed == null:
		return null
	var main := packed.instantiate() as Control
	check_true(main != null, "Main.tscn instantiates a Control")
	if main == null:
		return null
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		main.free()
		return null
	root.add_child(main)
	return main
