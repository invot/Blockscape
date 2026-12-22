extends "res://tests/TestCase.gd"
## The spine's contract test: autoload order/files, every EventBus signal and arity,
## facade stub defaults, shared geometry, and the complete P0.1 services.

const AUTOLOAD_ORDER := [
	"EventBus", "GameClock", "GameState", "EconomyManager", "GridManager",
	"CommandStack", "SelectionService", "ToolService", "OverlayService",
	"ServiceLocator", "SaveService", "TerrainService", "RoadService",
]

const AUTOLOAD_FILES := {
	"EventBus": "core/EventBus.gd",
	"GameClock": "core/GameClock.gd",
	"GameState": "core/GameState.gd",
	"EconomyManager": "core/EconomyManager.gd",
	"GridManager": "core/GridManager.gd",
	"CommandStack": "core/CommandStack.gd",
	"SelectionService": "core/SelectionService.gd",
	"ToolService": "core/ToolService.gd",
	"OverlayService": "core/OverlayService.gd",
	"ServiceLocator": "core/ServiceLocator.gd",
	"SaveService": "core/SaveService.gd",
	"TerrainService": "systems/terrain/TerrainService.gd",
	"RoadService": "systems/roads/RoadService.gd",
}

const INPUT_ACTIONS := [
	"camera_pan_forward", "camera_pan_back", "camera_pan_left", "camera_pan_right",
	"camera_yaw_left", "camera_yaw_right", "camera_zoom_in", "camera_zoom_out",
	"camera_orbit", "camera_pan_drag", "camera_frame", "grid_snap_toggle",
	"undo", "redo", "demolish", "rotate_45", "rotate_neg_15", "rotate_pos_15",
	"pause", "mode_community", "mode_build", "mode_data", "mode_settings",
	"mode_cycle", "mode_build_last", "screenshot",
]

const EVENTBUS_SIGNALS := {
	"sim_tick": 1,
	"hour_changed": 4,
	"speed_changed": 2,
	"funds_changed": 2,
	"transaction_posted": 2,
	"insufficient_funds": 2,
	"command_committed": 1,
	"command_undone": 1,
	"command_redone": 1,
	"stack_changed": 2,
	"terrain_edited": 1,
	"road_network_changed": 0,
	"parcel_changed": 1,
	"parcel_removed": 1,
	"building_placed": 1,
	"building_removed": 1,
	"tool_activated": 1,
	"tool_deactivated": 1,
	"tool_options_changed": 0,
	"selection_changed": 1,
	"hover_changed": 1,
	"action_requested": 2,
	"ui_mode_changed": 1,
	"overlay_toggled": 2,
	"toast": 2,
	"save_completed": 1,
	"objective_updated": 2,
}

const KEY_BINDINGS := {
	"camera_pan_forward": [KEY_W, false, false],
	"camera_pan_left": [KEY_A, false, false],
	"camera_pan_back": [KEY_S, false, false],
	"camera_pan_right": [KEY_D, false, false],
	"undo": [KEY_Z, true, false],
	"redo": [KEY_Z, true, true],
	"demolish": [KEY_DELETE, false, false],
	"screenshot": [KEY_F12, false, false],
}


class FakeInspectable extends RefCounted:
	func get_inspect_rows() -> Array[Dictionary]:
		return []


class NotInspectable extends RefCounted:
	pass


class FakeOverlay extends RefCounted:
	var group: StringName = &"info"
	var label: String = ""
	var texture: Texture2D = null

	func _init(p_group: StringName = &"info", p_label: String = "", p_texture: Texture2D = null) -> void:
		group = p_group
		label = p_label
		texture = p_texture

	func get_overlay_group() -> StringName:
		return group

	func get_overlay_label() -> String:
		return label

	func get_heatmap() -> Texture2D:
		return texture


class FakeTool extends ToolBase:
	var activated := 0
	var deactivated := 0
	var cancelled := 0
	var last_option: StringName = &""
	var last_value: Variant = null

	func _init(p_id: StringName = &"fake") -> void:
		tool_id = p_id
		display_name = "Fake Tool"

	func activate() -> void:
		activated += 1

	func deactivate() -> void:
		deactivated += 1

	func cancel() -> void:
		cancelled += 1

	func get_option_specs() -> Array[ToolOption]:
		var option := ToolOption.new()
		option.id = &"radius"
		option.label = "Radius"
		return [option]

	func set_option(id: StringName, value: Variant) -> void:
		last_option = id
		last_value = value


class FakeProvider extends Node:
	func get_save_version() -> int:
		return 1

	func save_state() -> Dictionary:
		return {}

	func load_state(_state: Dictionary) -> Error:
		return OK


class FakeProviderNoVersion extends Node:
	func save_state() -> Dictionary:
		return {}

	func load_state(_state: Dictionary) -> Error:
		return OK


class FakeService extends Node:
	pass


# --- Autoloads, project settings, input -------------------------------------

func test_autoload_order_is_exact() -> void:
	var order := _read_autoload_order()
	check_eq(order.size(), AUTOLOAD_ORDER.size(), "13 autoloads")
	for i in mini(order.size(), AUTOLOAD_ORDER.size()):
		check_eq(order[i], AUTOLOAD_ORDER[i], "autoload %d is %s" % [i + 1, AUTOLOAD_ORDER[i]])


func test_autoload_files_exist() -> void:
	for name in AUTOLOAD_ORDER:
		var path: String = AUTOLOAD_FILES[name]
		check_true(FileAccess.file_exists("res://" + path), "%s file exists at %s" % [name, path])
		check_eq(ProjectSettings.get_setting("autoload/" + name), "*res://" + path, "%s autoload value" % name)


func test_autoload_nodes_are_live() -> void:
	var tree_root := get_tree_root()
	check_true(tree_root != null, "main loop is a SceneTree")
	if tree_root == null:
		return
	for name in AUTOLOAD_ORDER:
		check_true(tree_root.get_node_or_null(NodePath(name)) != null, "%s is in /root" % name)


# --- EventBus ---

func test_eventbus_signal_surface() -> void:
	for signal_name in EVENTBUS_SIGNALS:
		check_true(EventBus.has_signal(signal_name), "signal %s exists" % signal_name)
		check_eq(_signal_arity(signal_name), EVENTBUS_SIGNALS[signal_name], "%s arity" % signal_name)


func test_project_settings() -> void:
	check_eq(ProjectSettings.get_setting("display/window/size/viewport_width"), 1600, "viewport width")
	check_eq(ProjectSettings.get_setting("display/window/size/viewport_height"), 900, "viewport height")
	check_true(ProjectSettings.get_setting("display/window/size/resizable"), "window is resizable")
	check_eq(ProjectSettings.get_setting("display/window/stretch/mode"), "canvas_items", "stretch mode")
	check_eq(ProjectSettings.get_setting("physics/common/physics_ticks_per_second"), 60, "physics 60 Hz")
	check_eq(ProjectSettings.get_setting("rendering/renderer/rendering_method"), "forward_plus", "forward_plus renderer")
	check_eq(
		ProjectSettings.get_setting("application/run/main_scene", ""),
		"res://scenes/Main.tscn",
		"P0.2 world scene is the main scene"
	)


func test_input_map_actions_exist() -> void:
	for action in INPUT_ACTIONS:
		check_true(InputMap.has_action(action), "action %s exists" % action)
		if not InputMap.has_action(action):
			continue
		if action == "mode_data":
			# HUD v2 (PROPOSAL.md §8.1): Data left the mode order. The action keeps its
			# name so an old binding cannot push an error, and it has no events.
			check_eq(InputMap.action_get_events(action).size(), 0, "mode_data has no binding")
			continue
		check_true(not InputMap.action_get_events(action).is_empty(), "%s has a binding" % action)


func test_input_keycodes() -> void:
	for action in KEY_BINDINGS:
		if not InputMap.has_action(action):
			check_true(false, "action %s is missing" % action)
			continue
		var events := InputMap.action_get_events(action)
		check_false(events.is_empty(), "%s has an event" % action)
		if events.is_empty():
			continue
		var event := events[0] as InputEventKey
		check_true(event != null, "%s first event is a key" % action)
		if event == null:
			continue
		var want: Array = KEY_BINDINGS[action]
		check_eq(event.physical_keycode, want[0], "%s physical key" % action)
		check_eq(event.ctrl_pressed, want[1], "%s ctrl modifier" % action)
		check_eq(event.shift_pressed, want[2], "%s shift modifier" % action)


# --- Facade stubs ----------------------------------------------------------


func test_terrain_stub_answers_documented_defaults() -> void:
	check_false(TerrainService.is_ready(), "stub is not ready")
	check_eq(TerrainService.get_height_at(12.5, -33.0), 0.0, "flat height")
	check_eq(TerrainService.get_normal_at(0.0, 0.0), Vector3.UP, "flat normal")
	check_eq(TerrainService.get_revision(), 0, "revision zero")

	var hit := TerrainService.raycast_ground(Vector3(5, 10, -3), Vector3.DOWN)
	check_true(hit.get("hit", false), "ray hits the Y=0 plane")
	check_almost((hit.get("position") as Vector3).y, 0.0, 0.0001, "hit y is zero")
	check_almost((hit.get("position") as Vector3).x, 5.0, 0.0001, "hit preserves x")
	check_almost((hit.get("position") as Vector3).z, -3.0, 0.0001, "hit preserves z")

	var parallel := TerrainService.raycast_ground(Vector3(0, 10, 0), Vector3.RIGHT)
	check_false(parallel.get("hit", true), "parallel ray misses")
	var too_far := TerrainService.raycast_ground(Vector3(0, 3000, 0), Vector3.DOWN, 2000.0)
	check_false(too_far.get("hit", true), "beyond max_distance misses")

	var grid := TerrainService.sample_height_grid(Rect2(0, 0, 4, 4), 1.0)
	check_eq(grid.size(), 25, "4x4 at 1 m -> 5x5 samples")
	var non_zero := false
	for value in grid:
		if value != 0.0:
			non_zero = true
	check_false(non_zero, "stub grid is all zeros")
	check_eq(TerrainService.sample_height_grid(Rect2(0, 0, 4, 4), 1.5).size(), 9, "3x3 at 1.5 m")


func test_road_stub_answers_documented_defaults() -> void:
	check_false(RoadService.is_ready(), "stub is not ready")
	check_true(RoadService.get_segments().is_empty(), "no segments")
	check_true(RoadService.get_nodes().is_empty(), "no nodes")
	check_eq(RoadService.get_segment(&"missing"), null, "missing segment is null")
	check_true(RoadService.query_edges_in_rect(Rect2(-200, -200, 400, 400)).is_empty(), "no edges")
	check_eq(RoadService.nearest_segment(Vector2.ZERO), {}, "nearest_segment is empty")
	check_eq(RoadService.get_revision(), 0, "revision zero")


# --- Shared ids & geometry ---

func test_ids_are_base36_and_per_prefix() -> void:
	Ids.reset()
	check_eq(String(Ids.next(&"parcel")), "parcel_1", "first parcel id")
	check_eq(String(Ids.next(&"parcel")), "parcel_2", "counter increments")
	check_eq(String(Ids.next(&"bld")), "bld_1", "counters are per prefix")
	for i in 32:
		Ids.next(&"parcel")
	check_eq(String(Ids.next(&"parcel")), "parcel_z", "35 -> z in base36")
	check_eq(String(Ids.next(&"parcel")), "parcel_10", "36 -> 10 in base36")

	Ids.reset()
	Ids.observe(&"parcel_1f")
	check_eq(String(Ids.next(&"parcel")), "parcel_1g", "observe bumps past a loaded id")
	Ids.reset()
	Ids.observe(&"not-an-id")
	check_eq(String(Ids.next(&"parcel")), "parcel_1", "malformed ids are ignored")
	Ids.reset()


func test_geom2d_area_and_winding() -> void:
	var ccw := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var cw := PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)])
	check_almost(Geom2D.signed_area(ccw), 1.0, 0.0001, "CCW square area +1")
	check_almost(Geom2D.signed_area(cw), -1.0, 0.0001, "CW square area -1")
	check_eq(Geom2D.to_ccw(ccw), ccw, "to_ccw leaves CCW untouched")
	var reversed := Geom2D.to_ccw(cw)
	check_true(Geom2D.signed_area(reversed) > 0.0, "to_ccw makes CW positive")
	check_eq(reversed.size(), cw.size(), "to_ccw preserves the vertex count")
	check_eq(Geom2D.to_ccw(reversed), reversed, "to_ccw is idempotent")


func test_geom2d_simplicity() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var bow_tie := PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1)])
	var l_shape := PackedVector2Array([
		Vector2(0, 0), Vector2(4, 0), Vector2(4, 2), Vector2(2, 2), Vector2(2, 4), Vector2(0, 4)
	])
	check_true(Geom2D.is_simple(square), "square is simple")
	check_false(Geom2D.is_simple(bow_tie), "bow-tie is rejected")
	check_true(Geom2D.is_simple(l_shape), "concave L is simple")
	check_false(Geom2D.is_simple(PackedVector2Array([Vector2.ZERO, Vector2.ONE])), "two points rejected")


## A side sampled every metre is many collinear, non-adjacent stretches; none of them cross.
func test_geom2d_simplicity_with_long_sampled_sides() -> void:
	# The engine's segment test rejects this slanted rectangle.
	var origin := Vector2(379.11646, 0.5944214)
	var along := Vector2(0.26489437, 0.96427745)
	var across := Vector2(-along.y, along.x)
	var corners := PackedVector2Array([origin, origin + along * 100.0,
		origin + along * 100.0 + across * 20.0, origin + across * 20.0])
	var ring := Geom2D.resample_polyline(corners, 1.0, true)
	check_true(Geom2D.is_simple(ring), "a long straight side sampled every 1 m is simple")

	var seam := ring.duplicate()
	seam.append(seam[0] + Vector2(0.00005, 0.0))
	check_true(Geom2D.is_simple(seam), "a closing vertex a hair from the first is not a crossing")

	var folded := ring.duplicate()
	folded[50] += across * 30.0 # through the opposite side
	check_false(Geom2D.is_simple(folded), "a sampled ring folded across itself is rejected")

	var pinched := ring.duplicate()
	pinched[50] += across * 20.0 # onto the opposite side
	check_false(Geom2D.is_simple(pinched), "a sampled ring touching itself is rejected")


func test_geom2d_triangulation_faces_up() -> void:
	var l_shape := PackedVector2Array([
		Vector2(0, 0), Vector2(4, 0), Vector2(4, 2), Vector2(2, 2), Vector2(2, 4), Vector2(0, 4)
	])
	var indices := Geom2D.triangulate(l_shape)
	check_eq(indices.size(), 3 * (l_shape.size() - 2), "L yields 3*(n-2) indices")
	var all_up := true
	for i in range(0, indices.size() - 2, 3):
		var a := l_shape[indices[i]]
		var b := l_shape[indices[i + 1]]
		var c := l_shape[indices[i + 2]]
		var pa := Vector3(a.x, 0.0, a.y)
		var pb := Vector3(b.x, 0.0, b.y)
		var pc := Vector3(c.x, 0.0, c.y)
		if not Geom2D.faces_up(pa, pb, pc):
			all_up = false
	check_true(all_up, "every triangle faces up (Godot front face)")
	check_true(_engine_normals_face_up(_lift(l_shape), indices), "engine normals of the L face +Y")

	var cw_square := PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)])
	var cw_indices := Geom2D.triangulate(cw_square)
	check_eq(cw_indices.size(), 6, "CW square triangulates")
	var cw_up := true
	for i in range(0, cw_indices.size() - 2, 3):
		var a := cw_square[cw_indices[i]]
		var b := cw_square[cw_indices[i + 1]]
		var c := cw_square[cw_indices[i + 2]]
		var pa := Vector3(a.x, 0.0, a.y)
		var pb := Vector3(b.x, 0.0, b.y)
		var pc := Vector3(c.x, 0.0, c.y)
		if not Geom2D.faces_up(pa, pb, pc):
			cw_up = false
	check_true(cw_up, "CW input returns indices into the input and faces up")
	check_true(_engine_normals_face_up(_lift(cw_square), cw_indices), "engine normals of the CW square face +Y")

	var bow_tie := PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1)])
	check_true(Geom2D.triangulate(bow_tie).is_empty(), "invalid polygon triangulates to empty")


func test_geom2d_faces_up_matches_engine() -> void:
	# Anchor the sign to Godot itself, not to our own helper: PlaneMesh is drawn from
	# above, and SurfaceTool.generate_normals() follows the renderer's front face.
	var plane_arrays := PlaneMesh.new().get_mesh_arrays()
	var pv: PackedVector3Array = plane_arrays[Mesh.ARRAY_VERTEX]
	var pi: PackedInt32Array = plane_arrays[Mesh.ARRAY_INDEX]
	check_true(Geom2D.faces_up(pv[pi[0]], pv[pi[1]], pv[pi[2]]), "PlaneMesh's first triangle faces up")
	check_true(Geom2D.face_normal_y(pv[pi[0]], pv[pi[1]], pv[pi[2]]) > 0.0, "face_normal_y > 0 for PlaneMesh")

	var a := Vector3(0, 0, 0)
	var b := Vector3(1, 0, 0)
	var c := Vector3(0, 0, 1)
	check_true(Geom2D.faces_up(a, b, c), "CCW plan triangle lifted to XZ faces up")
	check_false(Geom2D.faces_up(a, c, b), "reversed triangle faces down")
	check_true((b - a).cross(c - a).y < 0.0, "up-facing triangle has a NEGATIVE right-hand cross.y")
	check_true(_engine_normals_face_up(PackedVector3Array([a, b, c]), PackedInt32Array([0, 1, 2])),
		"SurfaceTool agrees that a, b, c faces up")
	check_false(_engine_normals_face_up(PackedVector3Array([a, b, c]), PackedInt32Array([0, 2, 1])),
		"SurfaceTool agrees that a, c, b faces down")


func test_geom2d_upward_indices() -> void:
	# Plan-CW order lifted to 3D faces down in Godot, so it must be flipped.
	var vertices := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)])
	var downward := PackedInt32Array([0, 2, 1])
	check_false(Geom2D.faces_up(vertices[0], vertices[2], vertices[1]), "fixture faces down")
	var fixed := Geom2D.upward_indices(vertices, downward)
	check_true(Geom2D.faces_up(vertices[fixed[0]], vertices[fixed[1]], vertices[fixed[2]]),
		"upward_indices flips a downward triangle")
	check_true(_engine_normals_face_up(vertices, fixed), "engine normals face +Y after upward_indices")

	var already_up := PackedInt32Array([0, 1, 2])
	check_eq(Geom2D.upward_indices(vertices, already_up), already_up, "an up-facing triangle is untouched")

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_INDEX + 1)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = downward
	Geom2D.ensure_upward(arrays, downward)
	var corrected: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	check_true(Geom2D.faces_up(vertices[corrected[0]], vertices[corrected[1]], vertices[corrected[2]]),
		"ensure_upward writes corrected indices back")


func _lift(poly: PackedVector2Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in poly:
		out.append(Vector3(p.x, 0.0, p.y))
	return out


## True when SurfaceTool's generated normals (the renderer's front-face convention)
## all point up for these triangles.
func _engine_normals_face_up(vertices: PackedVector3Array, indices: PackedInt32Array) -> bool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in indices:
		st.add_vertex(vertices[index])
	st.generate_normals()
	var normals: PackedVector3Array = st.commit_to_arrays()[Mesh.ARRAY_NORMAL]
	if normals.is_empty():
		return false
	for n in normals:
		if n.y <= 0.5:
			return false
	return true


func test_geom2d_helpers() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	check_true(Geom2D.point_in_polygon(Vector2(5, 5), square), "centre is inside")
	check_false(Geom2D.point_in_polygon(Vector2(15, 5), square), "outside is outside")

	var inset := Geom2D.rect_inset(Rect2(0, 0, 10, 10), 2.0)
	check_eq(inset, Rect2(2, 2, 6, 6), "rect inset")
	check_eq(Geom2D.rect_inset(Rect2(0, 0, 10, 10), 6.0), Rect2(5, 5, 0, 0), "oversized inset collapses at centre")

	var line := Geom2D.resample_polyline(
		PackedVector2Array([Vector2.ZERO, Vector2(10, 0)]), 2.5, false
	)
	check_eq(line.size(), 5, "10 m at 2.5 m -> 5 samples")
	check_eq(line[0], Vector2.ZERO, "first sample included")
	check_eq(line[4], Vector2(10, 0), "last sample included")

	var loop := Geom2D.resample_polyline(
		PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]), 10.0, true
	)
	check_eq(loop.size(), 4, "closed loop does not duplicate the start")

	check_almost(Geom2D.interior_angle_deg(Vector3.ZERO, Vector3(-1, 0, 0), Vector3(1, 0, 0)), 180.0, 0.001, "straight continuation is 180")
	check_almost(Geom2D.interior_angle_deg(Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, 1)), 90.0, 0.001, "right angle is 90")
	var thirty := Vector3(cos(deg_to_rad(30.0)), 0.0, sin(deg_to_rad(30.0)))
	check_almost(Geom2D.interior_angle_deg(Vector3.ZERO, Vector3(1, 0, 0), thirty), 30.0, 0.001, "sliver is 30")


# --- Services ---

func test_overlay_service_registry_and_groups() -> void:
	OverlayService.unregister_provider(&"t_info_a")
	OverlayService.unregister_provider(&"t_info_b")
	OverlayService.unregister_provider(&"t_grids")
	OverlayService.unregister_provider(&"t_plain")

	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var texture := ImageTexture.create_from_image(image)
	var info_a := FakeOverlay.new(&"info", "Noise", texture)
	var info_b := FakeOverlay.new(&"info", "Traffic")
	var grids := FakeOverlay.new(&"grids", "Grids")
	var plain := FakeOverlay.new(&"info", "")

	OverlayService.register_provider(&"t_info_a", info_a)
	OverlayService.register_provider(&"t_info_b", info_b)
	OverlayService.register_provider(&"t_grids", grids)
	OverlayService.register_provider(&"t_plain", plain)

	var toggles: Array = []
	var on_toggle := func(id: StringName, enabled: bool) -> void: toggles.append([id, enabled])
	EventBus.overlay_toggled.connect(on_toggle)

	OverlayService.set_overlay(&"t_info_a", true)
	check_true(OverlayService.is_active(&"t_info_a"), "info A active")
	check_eq(OverlayService.get_label(&"t_info_a"), "Noise", "provider label used")
	check_eq(OverlayService.get_label(&"t_plain"), "T Plain", "missing label falls back to a humanised id")
	check_eq(OverlayService.get_heatmap(&"t_info_a"), texture, "heatmap returned")

	OverlayService.set_overlay(&"t_info_b", true)
	check_false(OverlayService.is_active(&"t_info_a"), "same group is exclusive")
	check_true(OverlayService.is_active(&"t_info_b"), "new info overlay active")

	OverlayService.set_overlay(&"t_grids", true)
	check_eq(OverlayService.get_active().size(), 2, "different groups coexist")
	check_true(OverlayService.is_active(&"t_info_b"), "info survives a grid toggle")

	OverlayService.toggle_overlay(&"t_info_b")
	check_false(OverlayService.is_active(&"t_info_b"), "toggle turns it off")
	check_eq(OverlayService.get_heatmap(&"t_missing"), null, "missing provider has no heatmap")
	OverlayService.set_overlay(&"t_missing", true)
	check_false(OverlayService.is_active(&"t_missing"), "unknown overlay is ignored")

	OverlayService.unregister_provider(&"t_grids")
	check_false(OverlayService.is_active(&"t_grids"), "unregistering an active provider disables it")

	EventBus.overlay_toggled.disconnect(on_toggle)
	check_true(toggles.has([&"t_info_a", false]), "group peer emitted a disable")
	check_true(toggles.has([&"t_grids", false]), "unregister emitted a disable")

	OverlayService.unregister_provider(&"t_info_a")
	OverlayService.unregister_provider(&"t_info_b")
	OverlayService.unregister_provider(&"t_plain")
	check_false(OverlayService.has_provider(&"t_info_a"), "registry cleaned")

	var doomed := Node.new()
	OverlayService.register_provider(&"t_doomed", doomed)
	OverlayService.set_overlay(&"t_doomed", true)
	check_true(OverlayService.is_active(&"t_doomed"), "node provider is active")
	doomed.free()
	check_false(OverlayService.is_active(&"t_doomed"), "freed provider is inactive")
	check_eq(OverlayService.get_active().size(), 0, "freed provider is pruned from get_active")
	OverlayService.unregister_provider(&"t_doomed")


func test_tool_service_lifecycle() -> void:
	ToolService.deactivate()
	var events: Array = []
	var on_activated := func(id: StringName) -> void: events.append(["on", id])
	var on_deactivated := func(id: StringName) -> void: events.append(["off", id])
	var option_events: Array = [0]
	var on_options := func() -> void: option_events[0] += 1
	EventBus.tool_activated.connect(on_activated)
	EventBus.tool_deactivated.connect(on_deactivated)
	EventBus.tool_options_changed.connect(on_options)

	var first := FakeTool.new(&"first")
	var second := FakeTool.new(&"second")

	check_true(ToolService.activate_tool(first), "first activates")
	check_eq(ToolService.get_active_tool(), first, "first is active")
	check_eq(ToolService.get_option_specs().size(), 1, "options forwarded")
	check_eq(ToolService.get_option_specs()[0].id, &"radius", "option id survives")

	check_true(ToolService.activate_tool(second), "second activates")
	check_eq(first.deactivated, 1, "first deactivated")
	check_eq(second.activated, 1, "second activated")

	ToolService.set_option(&"radius", 4.0)
	check_eq(second.last_option, &"radius", "set_option forwarded")
	check_eq(second.last_value, 4.0, "option value forwarded")

	var options_before_cancel: int = option_events[0]
	ToolService.cancel()
	check_eq(second.cancelled, 1, "cancel reaches the tool")
	check_eq(option_events[0], options_before_cancel + 1, "cancel refreshes the option bar")
	check_eq(ToolService.get_active_tool(), second, "cancel keeps the tool active")

	ToolService.deactivate()
	check_eq(ToolService.get_active_tool(), null, "deactivate clears the active tool")
	check_eq(second.deactivated, 1, "deactivate reached the second tool")

	EventBus.tool_activated.disconnect(on_activated)
	EventBus.tool_deactivated.disconnect(on_deactivated)
	EventBus.tool_options_changed.disconnect(on_options)
	check_eq(events, [["on", &"first"], ["off", &"first"], ["on", &"second"], ["off", &"second"]], "lifecycle signals")

	first.free()
	second.free()


func test_selection_validates_inspectables() -> void:
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	var inspectable := FakeInspectable.new()
	var other := NotInspectable.new()
	var selections: Array = []
	var on_selection := func(target: Object) -> void: selections.append(target)
	EventBus.selection_changed.connect(on_selection)

	SelectionService.set_selection(inspectable)
	check_eq(SelectionService.get_selected(), inspectable, "inspectable stored")
	SelectionService.set_hover(other)
	check_eq(SelectionService.get_hovered(), null, "non-inspectable hover rejected")
	SelectionService.set_hover(inspectable)
	check_eq(SelectionService.get_hovered(), inspectable, "inspectable hover stored")
	SelectionService.set_selection(null)
	check_false(SelectionService.has_selection(), "selection cleared")

	EventBus.selection_changed.disconnect(on_selection)
	check_eq(selections.size(), 2, "selection_changed on change only")


# --- Clock, grid, state ---

func test_game_clock_advances_on_hour_boundaries() -> void:
	GameClock.reset(1)
	var ticks: Array = [0]
	var hours: Array = []
	var on_tick := func(_tick: int) -> void: ticks[0] += 1
	var on_hour := func(hour: int, day: int, month: int, year: int) -> void: hours.append([hour, day, month, year])
	EventBus.sim_tick.connect(on_tick)
	EventBus.hour_changed.connect(on_hour)

	GameClock.advance(10.0)

	check_eq(GameClock.get_tick(), 200, "10 s at 1x = 200 ticks")
	check_eq(ticks[0], 200, "200 sim_tick emissions")
	check_eq(hours, [[1, 1, 1, 1]], "one hour_changed at 01:00, 1 Jan Year 1")
	check_eq(GameClock.get_hour(), 1, "hour is 1")
	check_eq(GameClock.get_minute(), 0, "minute is 0")

	GameClock.advance(5.0)
	check_eq(GameClock.get_minute(), 30, "five more seconds -> :30")

	EventBus.sim_tick.disconnect(on_tick)
	EventBus.hour_changed.disconnect(on_hour)


func test_game_clock_speed_pause_and_calendar() -> void:
	GameClock.reset(1)
	GameClock.set_speed(0)
	GameClock.advance(10.0)
	check_eq(GameClock.get_tick(), 0, "paused clock does not advance")
	check_true(GameClock.is_paused(), "is_paused true at speed 0")

	var speed_events: Array = []
	var on_speed := func(index: int, paused: bool) -> void: speed_events.append([index, paused])
	var sim_ticks: Array = [0]
	var on_tick := func(_tick: int) -> void: sim_ticks[0] += 1
	EventBus.speed_changed.connect(on_speed)
	EventBus.sim_tick.connect(on_tick)
	GameClock.set_speed(2)
	GameClock.advance(10.0)
	GameClock.toggle_pause()
	EventBus.speed_changed.disconnect(on_speed)
	EventBus.sim_tick.disconnect(on_tick)

	check_eq(GameClock.get_tick(), 200, "20 Hz step rate is fixed at 2x")
	check_eq(sim_ticks[0], 200, "sim_tick stays at 20 Hz at 2x")
	check_eq(speed_events, [[2, false], [0, true]], "speed_changed payloads")
	check_eq(GameClock.get_hour(), 2, "each step advances 2 game ticks, so 2 hours")

	GameClock.reset(1)
	GameClock.advance(240.0)
	check_eq(GameClock.get_day(), 2, "24 h rolls to day 2")
	check_eq(GameClock.get_hour(), 0, "midnight")
	GameClock.reset(0)


func test_game_clock_calendar_months_and_years() -> void:
	GameClock.reset(1)
	_advance_game_hours(720)
	check_eq(GameClock.get_day(), 1, "30 days -> day 1")
	check_eq(GameClock.get_month(), 2, "30 days -> February")
	check_eq(GameClock.get_year(), 1, "30 days stays in year 1")
	check_eq(GameClock.get_hour(), 0, "month boundary is midnight")

	GameClock.reset(1)
	_advance_game_hours(8616)
	check_eq(GameClock.get_day(), 30, "359 days -> 30 December")
	check_eq(GameClock.get_month(), 12, "359 days -> December")
	check_eq(GameClock.get_year(), 1, "359 days stays in year 1")

	GameClock.reset(1)
	_advance_game_hours(8640)
	check_eq(GameClock.get_day(), 1, "360 days -> 1 January")
	check_eq(GameClock.get_month(), 1, "360 days -> January")
	check_eq(GameClock.get_year(), 2, "360 days -> year 2")
	GameClock.reset(0)


## 50 in-game hours = 10,000 ticks, exactly MAX_TICKS_PER_CALL at 1x.
func _advance_game_hours(hours: int) -> void:
	var remaining := hours
	while remaining > 0:
		var chunk := mini(remaining, 50)
		GameClock.advance(float(chunk) * 10.0)
		remaining -= chunk


func test_game_clock_at_three_times_speed() -> void:
	GameClock.reset(3)
	var ticks: Array = [0]
	var hours: Array = []
	var on_tick := func(_tick: int) -> void: ticks[0] += 1
	var on_hour := func(hour: int, day: int, month: int, year: int) -> void: hours.append([hour, day, month, year])
	EventBus.sim_tick.connect(on_tick)
	EventBus.hour_changed.connect(on_hour)

	GameClock.advance(10.0)

	EventBus.sim_tick.disconnect(on_tick)
	EventBus.hour_changed.disconnect(on_hour)
	check_eq(ticks[0], 200, "20 Hz step rate stays fixed at 3x")
	check_eq(GameClock.get_hour(), 3, "3 game hours in 10 s")
	check_eq(hours.size(), 3, "three hour boundaries crossed")
	check_eq(hours, [[1, 1, 1, 1], [2, 1, 1, 1], [3, 1, 1, 1]], "hour payloads in order")
	check_eq(GameClock.get_minute(), 0, "lands exactly on the hour")
	GameClock.reset(0)


func test_grid_manager_snapping() -> void:
	GridManager.reset()
	check_eq(GridManager.snap_position(Vector2(1.24, -0.76)), Vector2(1, -1), "1 m snapping")
	check_true(GridManager.is_in_bounds(Vector2(-200, 200)), "bounds include the corner")
	check_false(GridManager.is_in_bounds(Vector2(-201, 0)), "outside the district")
	check_eq(GridManager.clamp_to_bounds(Vector2(500, -500)), Vector2(200, -200), "clamped to bounds")

	GridManager.set_snap_increment(0.25)
	check_almost(GridManager.snap_position(Vector2(1.24, -0.76)).x, 1.25, 0.0001, "0.25 m snapping snaps x")
	check_almost(GridManager.snap_position(Vector2(1.24, -0.76)).y, -0.75, 0.0001, "0.25 m snapping snaps z")
	check_almost(GridManager.grid_snap_increment, 0.25, 0.0001, "skill alias reads the increment")

	GridManager.set_snap_increment(0.3)
	check_almost(GridManager.snap_increment, 0.25, 0.0001, "illegal increment ignored")

	GridManager.toggle_grid()
	check_eq(GridManager.snap_position(Vector2(1.24, -0.76)), Vector2(1.24, -0.76), "grid off -> no snap")
	check_almost(GridManager.snap_angle(deg_to_rad(50.0)), deg_to_rad(45.0), 0.0001, "45 degree angle snap")

	GridManager.toggle_grid()
	GridManager.set_angle_snap(0.0)
	check_almost(GridManager.snap_angle(deg_to_rad(50.0)), deg_to_rad(50.0), 0.0001, "free angle snap")
	GridManager.reset()


func test_game_state_mode_signal() -> void:
	GameState.set_mode(GameState.Mode.COMMUNITY)
	var modes: Array = []
	var on_mode := func(mode: StringName) -> void: modes.append(mode)
	EventBus.ui_mode_changed.connect(on_mode)

	GameState.set_mode(GameState.Mode.BUILD)
	GameState.set_mode(GameState.Mode.BUILD)
	GameState.set_mode(99)

	EventBus.ui_mode_changed.disconnect(on_mode)
	# LANDSCAPE (4) is appended after SETTINGS, so it is the new top of the range.
	check_eq(modes, [&"build", &"landscape"], "emits once per real change, clamps the top")
	check_eq(GameState.get_mode_name(), &"landscape", "mode name for the top mode")
	check_eq(GameState.get_mode_name(GameState.Mode.SETTINGS), &"settings", "mode name for 3")
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_service_locator_null_and_lifecycle() -> void:
	ServiceLocator.unregister(&"t_service")
	check_eq(ServiceLocator.get_service(&"t_service"), null, "absent service is null")
	check_false(ServiceLocator.has_service(&"t_service"), "has_service false when absent")

	var service := FakeService.new()
	ServiceLocator.register(&"t_service", service)
	check_eq(ServiceLocator.get_service(&"t_service"), service, "registered service returned")
	check_true(ServiceLocator.has_service(&"t_service"), "has_service true when present")

	var replacement := FakeService.new()
	ServiceLocator.register(&"t_service", replacement)
	ServiceLocator.unregister(&"t_service", service)
	check_eq(ServiceLocator.get_service(&"t_service"), replacement, "stale unregister keeps the replacement")

	ServiceLocator.unregister(&"t_service", replacement)
	check_eq(ServiceLocator.get_service(&"t_service"), null, "matching unregister removes it")

	var doomed := FakeService.new()
	ServiceLocator.register(&"t_doomed", doomed)
	doomed.free()
	check_eq(ServiceLocator.get_service(&"t_doomed"), null, "freed service returns null")
	check_false(ServiceLocator.has_service(&"t_doomed"), "freed service is absent")

	service.free()
	replacement.free()


func test_core_stateful_services_have_save_hooks() -> void:
	EconomyManager.reset(12_345_678)
	EconomyManager.set_hourly_cashflow(-42)
	EconomyManager.is_infinite_funds = true
	var economy_state := EconomyManager.save_state()
	EconomyManager.reset()
	check_eq(EconomyManager.get_save_version(), 1, "economy save version")
	check_eq(EconomyManager.load_state(economy_state), OK, "economy load")
	check_eq(EconomyManager.get_balance_cents(), 12_345_678, "economy balance restored")
	check_eq(EconomyManager.get_hourly_cashflow_cents(), -42, "cashflow restored")
	check_true(EconomyManager.is_infinite_funds, "infinite funds restored")
	check_eq(EconomyManager.load_state({}), OK, "economy tolerates a missing section")

	GameClock.reset(1)
	GameClock.advance(20.0)
	var clock_state := GameClock.save_state()
	GameClock.reset(3)
	check_eq(GameClock.get_save_version(), 1, "clock save version")
	check_eq(GameClock.load_state(clock_state), OK, "clock load")
	check_eq(GameClock.get_tick(), 400, "sim ticks restored")
	check_eq(GameClock.get_hour(), 2, "game hours restored")
	check_eq(GameClock.get_speed_index(), 1, "speed restored")
	check_eq(GameClock.load_state({}), OK, "clock tolerates a missing section")

	GameClock.reset(1)
	GameClock.set_speed(2)
	GameClock.toggle_pause()
	var paused_state := GameClock.save_state()
	GameClock.reset(3)
	GameClock.load_state(paused_state)
	GameClock.toggle_pause()
	check_eq(GameClock.get_speed_index(), 2, "resume speed survives save/load")
	GameClock.reset(0)

	# HUD v2 (PROPOSAL.md §8.1): DATA left the mode order, so a save that stored it
	# opens in Community; SETTINGS is a real mode and round-trips.
	GameState.set_mode(GameState.Mode.SETTINGS)
	GameState.set_population(1234)
	GameState.set_scenario(&"harbour")
	var state := GameState.save_state()
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.set_population(0)
	GameState.set_scenario(&"sandbox")
	check_eq(GameState.get_save_version(), 1, "state save version")
	check_eq(GameState.load_state(state), OK, "state load")
	check_eq(GameState.mode, GameState.Mode.SETTINGS, "mode restored")
	check_eq(GameState.population, 1234, "population restored")
	check_eq(String(GameState.scenario_id), "harbour", "scenario restored")
	check_eq(GameState.load_state({"mode": GameState.Mode.DATA}), OK, "an old DATA save loads")
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "a saved DATA mode lands on Community")
	check_eq(GameState.load_state({}), OK, "state tolerates a missing section")
	GameState.set_mode(GameState.Mode.COMMUNITY)

	# The §5b hooks are what SaveService validates, so real autoloads must register.
	SaveService.register_provider(&"t_clock", GameClock)
	SaveService.register_provider(&"t_economy", EconomyManager)
	SaveService.register_provider(&"t_state", GameState)
	check_true(SaveService.has_provider(&"t_clock"), "GameClock registers as a save provider")
	check_true(SaveService.has_provider(&"t_economy"), "EconomyManager registers as a save provider")
	check_true(SaveService.has_provider(&"t_state"), "GameState registers as a save provider")
	SaveService.unregister_provider(&"t_clock")
	SaveService.unregister_provider(&"t_economy")
	SaveService.unregister_provider(&"t_state")


func test_save_service_registry() -> void:
	var provider := FakeProvider.new()
	SaveService.register_provider(&"t_fake", provider)
	check_true(SaveService.has_provider(&"t_fake"), "provider registered")
	check_eq(SaveService.get_provider(&"t_fake"), provider, "provider returned")
	# P2.2 replaced the stub: the facade writes and reads a real .res save now.
	var save_path := SaveSlots.path_for(&"contract_probe")
	check_eq(SaveService.save_to(save_path), OK, "save_to writes a real save")
	check_eq(SaveService.load_from(save_path), OK, "load_from reads it back")
	check_eq(SaveSlots.delete_slot(&"contract_probe"), OK, "the probe save is removed")

	var invalid := Node.new()
	SaveService.register_provider(&"t_invalid", invalid)
	check_false(SaveService.has_provider(&"t_invalid"), "provider without hooks is rejected")

	var no_version := FakeProviderNoVersion.new()
	SaveService.register_provider(&"t_no_version", no_version)
	check_false(SaveService.has_provider(&"t_no_version"), "provider without get_save_version is rejected")
	no_version.free()

	SaveService.unregister_provider(&"t_fake")
	check_false(SaveService.has_provider(&"t_fake"), "provider unregistered")
	provider.free()
	invalid.free()


func test_tool_option_defaults() -> void:
	var option := ToolOption.new()
	check_eq(option.kind, ToolOption.Kind.TOGGLE, "default kind")
	check_eq(option.unit, "", "default unit")
	check_true(option.live_preview, "live preview on by default")
	check_eq(option.value, null, "no default value")
	check_true(option is Resource, "ToolOption is a Resource")


func _read_autoload_order() -> Array[String]:
	var out: Array[String] = []
	var file := FileAccess.open("res://project.godot", FileAccess.READ)
	if file == null:
		return out
	var in_autoload := false
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.begins_with("["):
			in_autoload = line == "[autoload]"
			continue
		if not in_autoload or line.is_empty() or line.begins_with(";"):
			continue
		var equals := line.find("=")
		if equals > 0:
			out.append(line.substr(0, equals).strip_edges())
	file.close()
	return out


func _signal_arity(signal_name: String) -> int:
	for entry in EventBus.get_signal_list():
		if entry.get("name", "") == signal_name:
			var args: Array = entry.get("args", [])
			return args.size()
	return -1
