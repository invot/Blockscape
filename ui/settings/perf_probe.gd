extends SceneTree
## Windowed performance + screenshot probe (P5.3 item 2). Dev tool, not shipped.
##
## Headless rendering is a dummy renderer (skills/00 §2), so the only honest fps and
## draw-call numbers come from a real window. This script is a `-s` entry point,
## hence no class_name (same reason as tests/run_tests.gd).
##
##   "$(bash scripts/godot.sh)" --path . --resolution 1920x1080 \
##       -s res://ui/settings/perf_probe.gd -- --perf
##   "$(bash scripts/godot.sh)" --path . -s res://ui/settings/perf_probe.gd -- --shots
##   "$(bash scripts/godot.sh)" --path . -s res://ui/settings/perf_probe.gd -- --perf --reference
##
## `--reference` adds a synthetic reference block (200 box buildings, 60 parcel quads
## and a 1 km road strip) to the world, because the shipped scene is an empty district.
## It is a load harness, not the P5.2 economy reference block: same draw-call shape,
## no simulation.
##
## Prints one table per run and quits 0. A window that cannot be created still
## prints the table with zeros, so a CI host can read the log.

const MAIN_SCENE := "res://scenes/Main.tscn"
const WARMUP_FRAMES := 30
const SAMPLE_FRAMES := 180
const SHOT_SCALES: Array[float] = [0.8, 1.0, 1.5]
## The shots set GameSettings, whose setter saves. This throwaway path keeps the
## player's `user://settings.cfg` untouched, and the file is deleted after the run.
const PROBE_SETTINGS := "user://perf_probe_settings.cfg"

var _draw_calls := 0
var _primitives := 0
var _objects := 0
var _fps_sum := 0.0
var _frame_ms_sum := 0.0
var _samples := 0
var _peak_draw_calls := 0
## Peak CPU time BlurChain spent scheduling its two passes (µs). The chain only
## re-renders on camera movement, so a still camera reads ~0.
var _blur_usec_peak := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := "perf"
	var reference := false
	var no_vsync := false
	for arg in args:
		if arg == "--shots":
			mode = "shots"
		elif arg == "--reference":
			reference = true
		elif arg == "--novsync":
			no_vsync = true

	var scene := (load(MAIN_SCENE) as PackedScene).instantiate() if ResourceLoader.exists(MAIN_SCENE) else null
	if scene != null:
		root.add_child(scene)
	for i in WARMUP_FRAMES:
		await process_frame

	if mode == "shots":
		await _capture_shots()
	else:
		# A vsync-locked frame time (16.68 ms at 60 Hz) hides GPU cost. Measuring
		# unlocked is the only number that moves when a change costs something.
		if no_vsync and String(DisplayServer.get_name()) != "headless":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			await process_frame
		if reference:
			_add_reference_block()
			for i in WARMUP_FRAMES:
				await process_frame
		await _measure()
	quit(0)


## Frame time comes from the wall clock between process frames, not from
## Performance.TIME_FPS: in a `-s` harness that monitor reported 1.0 fps against a
## measured 1.8 ms frame, so it is not usable here. fps is derived from the same
## wall clock, so the two columns always agree.
func _measure() -> void:
	var last_usec := Time.get_ticks_usec()
	for i in SAMPLE_FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		var frame_ms := float(now - last_usec) / 1000.0
		last_usec = now
		_draw_calls = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_primitives = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		_objects = int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		_peak_draw_calls = maxi(_peak_draw_calls, _draw_calls)
		if i % 10 == 0:
			_sample_blur()
		_fps_sum += 1000.0 / maxf(frame_ms, 0.001)
		_frame_ms_sum += frame_ms
		_samples += 1
	_print_table()


func _print_table() -> void:
	var window := root
	var size := DisplayServer.window_get_size()
	var divisor := maxi(_samples, 1)
	print("PERF  window %dx%d  vsync %s  driver %s" % [
		size.x, size.y,
		"on" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else "off",
		DisplayServer.get_name(),
	])
	print("PERF  %8s %8s %8s %8s %8s" % ["fps", "frame_ms", "draws", "prims", "objects"])
	print("PERF  %8.1f %8.2f %8d %8d %8d" % [
		_fps_sum / float(divisor),
		_frame_ms_sum / float(divisor),
		_draw_calls,
		_primitives,
		_objects,
	])
	print("PERF  samples %d  peak_draws %d  blur_usec_peak %d  nodes %d" % [
		_samples, _peak_draw_calls, _blur_usec_peak, _count_nodes(root)
	])
	# Advisory only, like every wall-clock number in this project (skills/08 §7).
	# The HUD lays out in logical pixels: the design canvas DIVIDED by the content
	# scale (FU5: 1600 x 900 at 100 % and 1066 x 600 at 150 %, on any window), not the
	# window divided by it (P5.3 check B3 already stopped the multiply).
	var content_scale := maxf(window.content_scale_factor, 0.001)
	var design := GameSettings.design_size()
	print("PERF  hud_viewport %dx%d  content_scale %.2f" % [
		int(design.x / content_scale),
		int(design.y / content_scale),
		window.content_scale_factor,
	])


## 200 buildings, 60 parcels and a 1 km road strip: the draw-call shape the wave 5
## acceptance describes, without the simulation behind it.
func _add_reference_block() -> void:
	var world := _find_node(root, "World") as Node3D
	if world == null:
		return
	var building_root := Node3D.new()
	building_root.name = "PerfBuildings"
	world.add_child(building_root)
	var box := BoxMesh.new()
	box.size = Vector3(12.0, 9.0, 9.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.78, 0.74, 0.68)
	material.roughness = 0.85
	for i in 200:
		var instance := MeshInstance3D.new()
		instance.mesh = box
		instance.material_override = material
		var column := i % 20
		var row := int(float(i) / 20.0)
		instance.position = Vector3(
			-190.0 + float(column) * 20.0, 4.5, -190.0 + float(row) * 20.0
		)
		building_root.add_child(instance)

	var parcel_root := Node3D.new()
	parcel_root.name = "PerfParcels"
	world.add_child(parcel_root)
	var quad := PlaneMesh.new()
	quad.size = Vector2(18.0, 18.0)
	var parcel_material := StandardMaterial3D.new()
	parcel_material.albedo_color = Color(0.62, 0.72, 0.62, 0.7)
	parcel_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in 60:
		var parcel := MeshInstance3D.new()
		parcel.mesh = quad
		parcel.material_override = parcel_material
		parcel.position = Vector3(-190.0 + float(i % 10) * 40.0, 0.08, -170.0 + float(i / 10) * 55.0)
		parcel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parcel_root.add_child(parcel)

	var road_root := Node3D.new()
	road_root.name = "PerfRoad"
	world.add_child(road_root)
	var road := PlaneMesh.new()
	road.size = Vector2(8.0, 400.0)
	var road_material := StandardMaterial3D.new()
	road_material.albedo_color = Color(0.22, 0.22, 0.24)
	for i in 3:
		var strip := MeshInstance3D.new()
		strip.mesh = road
		strip.material_override = road_material
		strip.position = Vector3(-150.0 + float(i) * 150.0, 0.05, 0.0)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		road_root.add_child(strip)


## F5: writing `root.content_scale_factor` directly did not stick. A scale change
## moves the viewport's logical size, which emits `size_changed`; `GameSettings` then
## re-applies its stored `ui_scale` — still 100 — and every capture came out 100 %.
## Set the value the HUD re-applies, through its own setter, and report the factor the
## engine actually got. The temp settings path stops the setter saving over the
## player's file.
func _capture_shots() -> void:
	var settings := GameSettings.current
	if settings != null and is_instance_valid(settings):
		settings.settings_path = PROBE_SETTINGS
	else:
		settings = null
	var design := GameSettings.design_size()
	for scale in SHOT_SCALES:
		var percent := roundi(scale * 100.0)
		if settings != null:
			settings.set_ui_scale(percent)
		else:
			# No HUD (a trimmed Main): apply the same clamp the HUD would.
			root.content_scale_factor = GameSettings.applied_factor_for(percent)
		for i in 20:
			await process_frame
		var factor := root.content_scale_factor
		var effective := roundi(factor * 100.0)
		var image := root.get_texture().get_image() if root.get_texture() != null else null
		if image == null:
			print("SHOT  scale %.2f: no viewport image" % scale)
			continue
		var path := "user://p53_scale_%d.png" % percent
		var error := image.save_png(path)
		print("SHOT  requested %.2f  effective %.2f  hud %dx%d  -> %s (%d)" % [
			scale,
			float(effective) / 100.0,
			roundi(design.x / maxf(factor, 0.001)),
			roundi(design.y / maxf(factor, 0.001)),
			ProjectSettings.globalize_path(path),
			error,
		])
	if settings != null:
		settings.set_ui_scale(GameSettings.DEFAULT_UI_SCALE)
		settings.settings_path = GameSettings.SETTINGS_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROBE_SETTINGS))
	root.content_scale_factor = 1.0


## BlurChain sits under the Main.tscn slot; a trimmed build may have neither.
func _sample_blur() -> void:
	var refs := WorldRefs.current
	if refs == null or refs.blur_chain == null:
		return
	var chain: Node = refs.blur_chain
	if not chain.has_method("get_last_schedule_usec") and chain.get_child_count() > 0:
		chain = chain.get_child(0)
	if chain.has_method("get_last_schedule_usec"):
		_blur_usec_peak = maxi(_blur_usec_peak, int(chain.call("get_last_schedule_usec")))


func _count_nodes(node: Node) -> int:
	var count := 1
	for child in node.get_children():
		count += _count_nodes(child)
	return count


func _find_node(node: Node, wanted: String) -> Node:
	if node.name == wanted:
		return node
	for child in node.get_children():
		var found := _find_node(child, wanted)
		if found != null:
			return found
	return null
