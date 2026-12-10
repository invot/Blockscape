extends Node3D
## BC5.2 fix evidence: mount the real RoadRoot render path on the shipped sloped
## landscape, apply a perpendicular and a 35-degree curb plan, capture each with a
## camera, and measure the rendered meshes. Probe-only; no production file changes.

const OUT_DIR := "res://agent-runs/building-creator/wave-5/BC5.fix-evidence"
const VIEW_SIZE := Vector2i(1280, 720)
const ROAD_Z := 20.8
const ROAD_FROM := -10.0
const ROAD_TO := 90.0

var _viewport: SubViewport
var _world: Node3D
var _camera: Camera3D
var _root: Node3D
var _network: RoadNetwork
var _meshes: Node3D
var _segment: RoadSegment
var _canvas: TerrainCanvas
var _added := 0
var _last_apply_delta := 0
var _failures: Array[String] = []


func _ready() -> void:
	_build_world()
	await get_tree().process_frame
	await get_tree().process_frame
	_observe("baseline")
	await _perpendicular()
	await _angled()
	await _seam_closeup()
	print("BC5FIX SUMMARY failures=%d" % _failures.size())
	for failure in _failures:
		printerr("BC5FIX FAIL ", failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _build_world() -> void:
	_viewport = SubViewport.new()
	_viewport.size = VIEW_SIZE
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_world = Node3D.new()
	_world.name = "World"
	_viewport.add_child(_world)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.58, 0.67, 0.76)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.78, 0.84)
	environment.ambient_light_energy = 0.7
	var world_env := WorldEnvironment.new()
	world_env.environment = environment
	_world.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	_world.add_child(sun)

	var config := TerrainConfig.new()
	config.resolution = 129
	config.mesh_grid = 128
	config.chunk_count = 4
	_canvas = TerrainCanvas.new()
	_canvas.name = "TerrainSurface"
	_canvas.configure(config, true)
	_canvas.generate_landscape(TerrainCanvas.LANDSCAPE_SEED, true)
	_world.add_child(_canvas)
	TerrainService.register_canvas(_canvas)

	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	if packed == null:
		_failures.append("RoadRoot.tscn did not load")
		return
	_root = packed.instantiate()
	_world.add_child(_root)
	_network = _root.get_node("%RoadNetwork") as RoadNetwork
	_meshes = _root.get_node("%RoadMeshes") as Node3D
	_meshes.child_entered_tree.connect(_on_child_added)

	var library := RoadProfileLibrary.new(false)
	var street := library.get_profile(&"street")
	var start := _network.add_node(Vector3(ROAD_FROM, 0.0, ROAD_Z))
	var end := _network.add_node(Vector3(ROAD_TO, 0.0, ROAD_Z))
	_segment = _network.add_segment(start.id, end.id, street)
	if _segment == null:
		_failures.append("the street did not build")
		return

	_camera = Camera3D.new()
	_camera.fov = 55.0
	_camera.near = 0.05
	_camera.far = 600.0
	_world.add_child(_camera)
	_camera.current = true
	_place_camera(Vector3(18.0, 0.0, 36.0), Vector3(25.0, 0.0, 27.0), 7.0)


func _on_child_added(node: Node) -> void:
	if _segment != null and String(node.name) == String(_segment.id):
		_added += 1


func _ground(x: float, z: float) -> float:
	return _canvas.get_height_at(x, z)


func _place_camera(eye_xz: Vector3, look_xz: Vector3, height: float) -> void:
	var eye := Vector3(eye_xz.x, _ground(eye_xz.x, eye_xz.z) + height, eye_xz.z)
	var target := Vector3(look_xz.x, _ground(look_xz.x, look_xz.z) + 0.4, look_xz.z)
	_camera.look_at_from_position(eye, target, Vector3.UP)


func _request(s: float, width: float, angle_deg: float, plan_id: StringName) -> Dictionary:
	var center := _segment.sample_point(s)
	var tangent3 := _segment.sample_tangent(s)
	var tangent := Vector2(tangent3.x, tangent3.z).normalized()
	var outward := Vector2(-tangent.y, tangent.x)
	var outer := _segment.profile.get_total_width() * 0.5
	return {
		"point": Vector2(center.x, center.z) + outward * outer,
		"approach": outward.rotated(deg_to_rad(angle_deg)),
		"width_m": width,
		"side": 1,
		"curb_plan_id": plan_id,
	}


func _mesh() -> ArrayMesh:
	for child in _meshes.get_children():
		if child is MeshInstance3D and String(child.name) == String(_segment.id):
			return (child as MeshInstance3D).mesh as ArrayMesh
	return null


func _apply(request: Dictionary, label: String) -> Dictionary:
	var prepared := RoadService.prepare_driveway_connection(request)
	if not bool(prepared.get("ok", false)):
		_failures.append("%s prepare failed: %s" % [label, str(prepared.get("reason", ""))])
		return {}
	var before := _added
	var applied := RoadService.apply_curb_plan(prepared["plan"])
	if not bool(applied.get("ok", false)):
		_failures.append("%s apply failed: %s" % [label, str(applied.get("reason", ""))])
		return {}
	await get_tree().process_frame
	await get_tree().process_frame
	_last_apply_delta = _added - before
	return prepared


func _perpendicular() -> void:
	var prepared := await _apply(_request(35.0, 3.5, 0.0, &"probe_perp"), "perpendicular")
	if prepared.is_empty():
		return
	_place_camera(Vector3(18.0, 0.0, 36.0), Vector3(25.0, 0.0, 27.0), 7.0)
	await _capture("BC5.fix.perpendicular.png")
	_observe("perpendicular")
	await _save_state_check("perpendicular")


func _angled() -> void:
	RoadService.restore_curb_state({"version": 1, "plans": []})
	await get_tree().process_frame
	await get_tree().process_frame
	var prepared := await _apply(_request(35.0, 4.0, 35.0, &"probe_angle"), "angled")
	if prepared.is_empty():
		return
	_place_camera(Vector3(18.0, 0.0, 37.0), Vector3(25.0, 0.0, 27.0), 6.5)
	await _capture("BC5.fix.angled.png")
	_observe("angled")


func _seam_closeup() -> void:
	var plan := RoadService.get_curb_plans()
	if plan.is_empty():
		return
	_measure_seam("angled")
	var cut_start := float(plan[0]["cut_start_m"])
	var outer := float(plan[0]["outer_offset_m"])
	var cut_world := _segment.sample_point(cut_start).x
	_camera.fov = 50.0
	_place_camera(
		Vector3(cut_world - 4.0, 0.0, ROAD_Z + outer + 2.0),
		Vector3(cut_world, 0.0, ROAD_Z + outer - 0.5),
		2.2
	)
	await _capture("BC5.fix.sloped-seam.png")
	_camera.fov = 38.0
	_place_camera(
		Vector3(cut_world - 1.6, 0.0, ROAD_Z + outer + 0.8),
		Vector3(cut_world, 0.0, ROAD_Z + outer - 0.9),
		0.9
	)
	await _capture("BC5.fix.seam-close.png")


func _save_state_check(label: String) -> void:
	var state := RoadService.save_state()
	var curbs: Variant = state.get("curbs", {})
	var ok: bool = curbs is Dictionary and (curbs as Dictionary).get("plans", []).size() == 1
	_record("STATE %s save_has_one_curb=%s" % [label, str(ok)])
	if not ok:
		_failures.append("%s save lost the curb" % label)
	var empty := RoadNetwork.new()
	empty.name = "FreshNetwork"
	_world.add_child(empty)
	var fresh: Node = load("res://systems/roads/RoadService.gd").new()
	fresh.name = "FreshRoadService"
	fresh.set_network(empty)
	var loaded: int = fresh.load_state(state)
	var same: bool = loaded == OK and fresh.get_curb_plan_count() == 1
	_record("STATE %s load_ok=%s reload_plans=%d" % [label, str(loaded == OK), fresh.get_curb_plan_count()])
	if not same:
		_failures.append("%s reload lost the curb" % label)
	fresh.free()
	empty.free()


func _observe(label: String) -> void:
	var mesh := _mesh()
	if mesh == null:
		_failures.append("%s has no rendered segment mesh" % label)
		return
	var start := 33.25
	var finish := 36.75
	var plans := RoadService.get_curb_plans()
	if not plans.is_empty():
		start = float(plans[0]["cut_start_m"])
		finish = float(plans[0]["cut_end_m"])
	var world_start := _segment.sample_point(start).x
	var world_finish := _segment.sample_point(finish).x
	var in_cut := _road_sidewalk_in_cut(mesh, world_start, world_finish)
	_record("RENDER %s surfaces=%d sidewalk_in_cut=%s children=%d added=%d apply_delta=%d cut=%.2f..%.2f world=%.2f..%.2f" % [
		label, mesh.get_surface_count(), str(in_cut), _meshes.get_child_count(), _added, _last_apply_delta,
		start, finish, world_start, world_finish,
	])
	var names := PackedStringArray()
	for surface in mesh.get_surface_count():
		names.append("%d:%s" % [surface, mesh.surface_get_name(surface)])
	_record("SURFACES %s %s cuts=%s" % [label, " ".join(names), str(RoadService.get_curb_cuts_for_segment(_segment.id))])
	if not plans.is_empty():
		_record("PLAN %s side=%d point=%s road_z=%.2f" % [
			label, int(plans[0]["side"]), str(plans[0]["point"]), ROAD_Z,
		])
	if label != "baseline" and int(in_cut.x) != 0:
		_failures.append("%s keeps %d sidewalk tops in the cut" % [label, int(in_cut.x)])
	if label != "baseline" and int(in_cut.y) != 0:
		_failures.append("%s keeps %d curb risers in the cut" % [label, int(in_cut.y)])
	if label != "baseline" and mesh.get_surface_count() != 4:
		_failures.append("%s has %d surfaces, want 4" % [label, mesh.get_surface_count()])


func _road_sidewalk_in_cut(mesh: ArrayMesh, start: float, finish: float) -> Vector2i:
	var tops := 0
	var risers := 0
	var asphalt := _segment.profile.get_asphalt_span()
	var curb := absf(float(asphalt[0])) if asphalt.size() >= 2 else 5.8
	var half := _segment.profile.get_total_width() * 0.5
	var road_center_z := ROAD_Z
	for surface in mesh.get_surface_count():
		if surface >= 3:
			continue
		if mesh.surface_get_name(surface) != RoadMeshBuilder.SURFACE_SIDEWALK:
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var centroid := (a + b + c) / 3.0
			if centroid.x <= start + 0.02 or centroid.x >= finish - 0.02:
				continue
			var lateral := (centroid.z - road_center_z)
			if lateral <= curb + 0.02 or lateral >= half - 0.02:
				continue
			var normal := (normals[indices[i]] + normals[indices[i + 1]] + normals[indices[i + 2]]).normalized()
			if absf(normal.y) > 0.7:
				tops += 1
			elif absf(normal.z) > 0.7:
				risers += 1
	return Vector2i(tops, risers)


func _measure_seam(label: String) -> void:
	var plans := RoadService.get_curb_plans()
	if plans.is_empty():
		return
	var plan: Dictionary = plans[0]
	var mesh := DrivewayCurbPlan.build_apron_mesh(_segment, plan, TerrainService.get_height_at)
	var cut_start := float(plan["cut_start_m"])
	var cut_end := float(plan["cut_end_m"])
	var wall_start := _segment.sample_point(cut_start).x
	var wall_end := _segment.sample_point(cut_end).x
	var asphalt := _segment.profile.get_asphalt_span()
	var curb := absf(float(asphalt[0]))
	var outer := _segment.profile.get_total_width() * 0.5
	var walls := 0
	for boundary in [wall_start, wall_end]:
		var wall_min := INF
		var wall_max := -INF
		var curb_top := -INF
		var outer_top := -INF
		for index in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(index)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in range(0, indices.size() - 2, 3):
				var a := vertices[indices[i]]
				var b := vertices[indices[i + 1]]
				var c := vertices[indices[i + 2]]
				var span_x := maxf(a.x, maxf(b.x, c.x)) - minf(a.x, minf(b.x, c.x))
				if span_x <= 0.01 and absf(a.x - boundary) <= 0.01 and maxf(a.y, maxf(b.y, c.y)) - minf(a.y, minf(b.y, c.y)) > 0.05:
					wall_min = minf(wall_min, minf(a.y, minf(b.y, c.y)))
					wall_max = maxf(wall_max, maxf(a.y, maxf(b.y, c.y)))
					walls += 1
				if span_x <= 0.4 or absf(normals[indices[i]].y) < 0.7:
					continue
				for vertex_value in [a, b, c]:
					var vertex: Vector3 = vertex_value
					if absf(vertex.x - boundary) > 0.01:
						continue
					var lateral: float = vertex.z - ROAD_Z
					if absf(lateral - curb) <= 0.05:
						curb_top = maxf(curb_top, vertex.y)
					if absf(lateral - outer) <= 0.05:
						outer_top = maxf(outer_top, vertex.y)
		if wall_min < INF and curb_top > -INF and outer_top > -INF:
			_record("SEAM %s cut=%.2f wall_y=%.3f..%.3f top_y=%.3f..%.3f gap=%.4f" % [
				label, boundary, wall_min, wall_max, curb_top, outer_top,
				absf(wall_max - outer_top) + absf(wall_min - curb_top),
			])
			if absf(wall_min - curb_top) > 0.001 or absf(wall_max - outer_top) > 0.001:
				_failures.append("apron wall separates from its top at %.2f" % boundary)
	if walls == 0:
		_failures.append("no apron side wall was built")


func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	if image == null or image.is_empty():
		_failures.append("capture %s is empty" % file_name)
		return
	var path := OUT_DIR.path_join(file_name)
	var error := image.save_png(ProjectSettings.globalize_path(path))
	_record("IMAGE %s %dx%d error=%d" % [path, image.get_width(), image.get_height(), error])
	if error != OK:
		_failures.append("capture %s failed (%d)" % [file_name, error])


func _record(line: String) -> void:
	print("BC5FIX ", line)
