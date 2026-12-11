extends Node
## CP5.2 diagnostic probe: mounts the real Main world (terrain + camera + HUD) and one
## `PlanOverlay` fed a synthetic 100 x 100 m plan, then names which layer draws what.
##
##   "$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/cp52_diag_probe.gd
##
## It avoids the planner session on purpose, so a parallel task's transient parse error in
## `pipeline/` cannot hide the rendering question.

const OUT_DIR := "res://agent-runs/community-planner/wave-5"
const SHOT := "CP5.2.diag.png"
const WINDOW := Vector2i(1600, 900)
const OVERLAY_PATH := "res://systems/community/preview/PlanOverlay.gd"
const PLAN_ORIGIN := Vector3(0.0, 0.0, 0.0)

var _main: Control = null
var _overlay: Node3D = null
var _frame := 0
var _done := false
var _overlay_script: GDScript = null


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	_overlay_script = load(OVERLAY_PATH) as GDScript
	_start.call_deferred()


func _start() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null or _overlay_script == null:
		print("DIAG FAIL: no Main.tscn or no PlanOverlay")
		get_tree().quit(1)
		return
	_main = packed.instantiate() as Control
	get_tree().root.add_child(_main)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 5:
		_mount_overlay()
	if _frame < 10 or _overlay == null:
		if _frame > 180:
			print("DIAG FAIL: overlay never mounted")
			get_tree().quit(1)
		return
	if _frame < 16 or _done:
		return
	_done = true
	_measure()
	await _capture()
	await _overlay_visibility_diff()
	get_tree().quit(0)


func _mount_overlay() -> void:
	var world: Node = _main.get_node("%World")
	_overlay = _overlay_script.new()
	_overlay.name = "PlanOverlay"
	world.add_child(_overlay)
	var boundary := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
	])
	var lots: Array[Dictionary] = []
	for row in 3:
		for column in 3:
			var x := float(column) * 33.3
			var z := 10.0 + float(row) * 26.0
			lots.append({
				"key": StringName("lot_%d_%d" % [row, column]),
				"kind": &"lot",
				"polygon": PackedVector2Array([
					Vector2(x, z), Vector2(x + 33.0, z),
					Vector2(x + 33.0, z + 25.0), Vector2(x, z + 25.0),
				]),
				"frontage_edge": &"e0",
				"depth_m": 25.0,
				"pinned": false,
			})
	var result := {
		"boundary": boundary,
		"edge_rows": [
			{"start": Vector2(0.0, 0.0), "end": Vector2(100.0, 0.0), "bulge_h": 0.0},
			{"start": Vector2(100.0, 0.0), "end": Vector2(100.0, 100.0), "bulge_h": 0.0},
			{"start": Vector2(100.0, 100.0), "end": Vector2(0.0, 100.0), "bulge_h": 0.0},
			{"start": Vector2(0.0, 100.0), "end": Vector2(0.0, 0.0), "bulge_h": 0.0},
		],
		"street_graph": {
			"nodes": [
				{"key": &"n0", "pos": Vector2(20.0, 5.0), "kind": &"junction"},
				{"key": &"n1", "pos": Vector2(80.0, 5.0), "kind": &"junction"},
			],
			"edges": [{
				"key": &"e0", "a": &"n0", "b": &"n1", "class": &"local",
				"points": PackedVector2Array([Vector2(20.0, 5.0), Vector2(80.0, 5.0)]),
				"half_width": 7.0,
			}],
		},
		"blocks": [{"key": &"block_0", "polygon": boundary}],
		"lots": lots,
		"zones": [],
		"entries": [],
		"issues": [],
	}
	_overlay.call("set_result", result, {"hover": {"key": &"n0"}, "selection": {}})


func _measure() -> void:
	var result: Dictionary = _overlay.call("get_result")
	print("DIAG overlay transform pos=%s scale=%s" % [
		_overlay.global_position, _overlay.global_transform.basis.get_scale(),
	])
	var camera := _world_camera()
	print("DIAG camera pos=%s fov=%.1f current=%s" % [
		camera.position if camera != null else Vector3.ZERO,
		camera.fov if camera != null else 0.0,
		str(camera.current) if camera != null else "none",
	])
	for layer in _overlay.call("get_layer_names"):
		var mesh: ArrayMesh = _overlay.call("get_layer_mesh", layer)
		var box := _aabb(mesh)
		print("DIAG layer %-9s world=(%.1f,%.1f)..(%.1f,%.1f) y=(%.1f..%.1f)" % [
			String(layer), box.position.x, box.position.z, box.end.x, box.end.z,
			box.position.y, box.end.y,
		])
	print("DIAG boundary corners screen: %s %s %s %s" % [
		_screen(camera, Vector2(0.0, 0.0)), _screen(camera, Vector2(100.0, 0.0)),
		_screen(camera, Vector2(100.0, 100.0)), _screen(camera, Vector2(0.0, 100.0)),
	])


func _screen(camera: Camera3D, point: Vector2) -> String:
	if camera == null:
		return "none"
	var world := Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y)
	return str(camera.unproject_position(world).round())


func _aabb(mesh: ArrayMesh) -> AABB:
	var box := AABB()
	var first := true
	if mesh == null:
		return box
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (vertices is PackedVector3Array):
			continue
		for point in vertices as PackedVector3Array:
			if first:
				box = AABB(point, Vector3.ZERO)
				first = false
			else:
				box = box.expand(point)
	return box


func _world_camera() -> Camera3D:
	for node in get_tree().root.find_children("*", "Camera3D", true, false):
		var camera := node as Camera3D
		if camera != null and camera.current:
			return camera
	return null


## Show one layer at a time and report the pixel box it changes, so a layer that renders at
## the wrong screen footprint is named outright.
func _layer_diff() -> void:
	var names: Array = _overlay.call("get_layer_names")
	var instances: Array[Node3D] = []
	for layer in names:
		instances.append(_overlay.call("get_layer_instance", layer) as Node3D)
	for instance in instances:
		instance.visible = false
	for _wait in 3:
		await get_tree().process_frame
	var base := get_tree().root.get_texture().get_image()
	for index in names.size():
		instances[index].visible = true
		for _wait in 3:
			await get_tree().process_frame
		var shot := get_tree().root.get_texture().get_image()
		instances[index].visible = false
		var min_x := 1 << 20
		var min_y := 1 << 20
		var max_x := -1
		var max_y := -1
		var changed := 0
		for y in range(0, shot.get_height(), 2):
			for x in range(0, shot.get_width(), 2):
				if shot.get_pixel(x, y) != base.get_pixel(x, y):
					changed += 1
					min_x = mini(min_x, x)
					min_y = mini(min_y, y)
					max_x = maxi(max_x, x)
					max_y = maxi(max_y, y)
		print("DIAG pixels %-9s changed=%-6d box=(%d,%d)..(%d,%d)" % [
			String(names[index]), changed, min_x, min_y, max_x, max_y,
		])
	for instance in instances:
		instance.visible = true


## Hide the whole overlay and report the pixel box that changes. If the big blue outline
## survives the overlay being hidden, it is not the overlay at all.
func _overlay_visibility_diff() -> void:
	var overlay_was_visible := _overlay.visible
	_overlay.visible = false
	for _wait in 4:
		await get_tree().process_frame
	var hidden := get_tree().root.get_texture().get_image()
	var hidden_path := "%s/CP5.2.diag.hidden.png" % OUT_DIR
	hidden.save_png(ProjectSettings.globalize_path(hidden_path))
	_overlay.visible = overlay_was_visible
	for _wait in 4:
		await get_tree().process_frame
	var shown := get_tree().root.get_texture().get_image()
	var min_x := 1 << 20
	var min_y := 1 << 20
	var max_x := -1
	var max_y := -1
	var changed := 0
	for y in range(0, shown.get_height(), 2):
		for x in range(0, shown.get_width(), 2):
			if shown.get_pixel(x, y) != hidden.get_pixel(x, y):
				changed += 1
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	print("DIAG overlay-only changed=%d box=(%d,%d)..(%d,%d) (hidden kept at %s)" % [
		changed, min_x, min_y, max_x, max_y, hidden_path,
	])


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for _wait in 3:
		await get_tree().process_frame
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		print("DIAG FAIL: no viewport image")
		return
	var path := "%s/%s" % [OUT_DIR, SHOT]
	print("DIAG shot %s err=%d %dx%d" % [
		path, image.save_png(ProjectSettings.globalize_path(path)),
		image.get_width(), image.get_height(),
	])
