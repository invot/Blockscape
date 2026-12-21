extends SceneTree
## Terrain-drape windowed probe: boots scenes/Main.tscn, replaces the ground with the `hills`
## preset (9 m fBm), opens the planner, loads the alley_grid preset plan, selects Review and
## saves the viewport from a close oblique camera. Pass `flat` as the 2nd arg to skip the
## hills; the 3rd picks the drawing: `pull` (shipped), `nopull` (drape geometry, no depth pull)
## or `old` (the previous corner-lifted flat triangles, rebuilt in place for comparison).
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/community-planner/terrain-drape/drape_shot.gd -- OUT.png [hills|flat] [pull|nopull]

var _root: Control = null
var _frames := 0
var _out := "user://drape.png"
var _hills := true
var _mode := "pull"
var _camera_from := Vector3(-10.0, 0.0, 75.0)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	if args.size() > 1:
		_hills = args[1] != "flat"
	if args.size() > 2:
		_mode = args[2]
	_root = (load("res://scenes/Main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_root)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	if _frames == 6 and _hills:
		var terrain: Node = root.get_node("TerrainService")
		var canvas: Object = terrain.call("get_canvas")
		if canvas == null:
			print("no canvas yet")
			return
		var resolution: int = canvas.call("get_resolution")
		var values: PackedFloat32Array = load("res://systems/scenarios/TerrainPresetGenerator.gd").call("build", &"hills", 7, resolution, canvas.call("get_min_height"), canvas.call("get_max_height"))
		canvas.call("set_height_region", Rect2i(0, 0, resolution, resolution), values)
		canvas.call("flush_all")
		print("hills applied, revision ", terrain.call("get_revision"))
	if _frames == 10:
		var community: Node = null
		for node in root.find_children("*", "", true, false):
			if node.has_method("open_new_plan"):
				community = node
				break
		print("community root ", community)
		print("open ", community.call("open_new_plan", &"rectangle"))
		var session: Object = community.get("session")
		print("preset ", session.call("request_planner_action", &"apply_preset", {"id": &"alley_grid"}), " why=", session.call("get_last_refusal"))
	if _frames == 40:
		var community: Node = null
		for node in root.find_children("*", "", true, false):
			if node.has_method("open_new_plan"):
				community = node
				break
		var session: Object = community.get("session")
		print("step ", session.call("request_planner_action", &"select_step", {"step": &"review"}), " why=", session.call("get_last_refusal"))
		print("session step ", session.get("step"), " active ", session.get("active"))
	if _frames == 100:
		for overlay in root.find_children("*", "", true, false):
			if overlay.get_script() != null and str(overlay.get_script().resource_path).contains("PlanOverlay"):
				print("found PlanOverlay ", overlay.get_path(), " has_result ", overlay.call("has_result"))
				var res: Dictionary = overlay.call("get_result")
				var bpoly: PackedVector2Array = res.get("boundary", PackedVector2Array())
				print("boundary points ", bpoly.size(), " ", bpoly.slice(0, 6))
				var zones: Array = res.get("zones", [])
				for z in zones:
					print("zone polygon points ", (z.get("polygon", PackedVector2Array()) as PackedVector2Array).size())
			if not overlay.has_method("get_drape"):
				continue
			var drape: Object = overlay.call("get_drape")
			print("overlay drape ", drape != null, " samples ", drape.call("get_sample_count") if drape else 0)
			for layer in overlay.call("get_layer_names"):
				var mesh: ArrayMesh = overlay.call("get_layer_mesh", layer)
				var verts := 0
				for s in mesh.get_surface_count():
					verts += mesh.surface_get_array_len(s)
				print("  layer ", layer, " vertices ", verts)
				if _mode == "nopull":
					for s in mesh.get_surface_count():
						(mesh.surface_get_material(s) as ShaderMaterial).set_shader_parameter(&"depth_pull", 0.0)
			if _mode == "old":
				_draw_old(overlay)
	if _frames == 100:
		_aim_camera()
	if _frames == 130:
		var image := root.get_texture().get_image()
		print("SHOT ", _out, " ", image.save_png(_out))
		_root.free()
		quit(0)


func _aim_camera() -> void:
	var viewport: Viewport = root.get_node("Root/ViewportHost/WorldViewport")
	var camera := viewport.get_camera_3d()
	if camera == null or not camera.has_method("set_view"):
		return
	var terrain: Node = root.get_node("TerrainService")
	var focus := Vector3(0.0, float(terrain.call("get_height_at", 0.0, 0.0)), 0.0)
	camera.call("set_view", focus, 200.0, 28.0, 45.0)


## The pre-drape drawing: OverlayLayers fed the plain lifted sampler (corner lift only),
## with the depth pull off, written into the same layer meshes.
func _draw_old(overlay: Node) -> void:
	var layers_script: GDScript = load("res://systems/community/preview/OverlayLayers.gd")
	var built: Dictionary = layers_script.call("build", overlay.call("get_result"), {}, Callable(overlay, "_height_at"))
	for layer in overlay.call("get_layer_names"):
		var mesh: ArrayMesh = overlay.call("get_layer_mesh", layer)
		mesh.clear_surfaces()
		for surface in overlay.call("_combined_surfaces", built.get(layer, [])):
			mesh.add_surface_from_arrays(int(surface.get("primitive", Mesh.PRIMITIVE_TRIANGLES)), overlay.call("_surface_arrays", surface))
			var material: ShaderMaterial = overlay.call("_material_for", layer)
			var flat := material.duplicate() as ShaderMaterial
			flat.set_shader_parameter(&"depth_pull", 0.0)
			mesh.surface_set_material(mesh.get_surface_count() - 1, flat)
