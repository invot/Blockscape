extends Node
## Shared helpers for the BM0.1 probes: a deterministic district, block designs,
## synthetic input through the root window, and timing. Reads private builder state
## (handles, preview key) for measurement only.

var main: Control
var lane: BuildingRoot
var parcels: ParcelManager
var out_dir := OS.get_environment("BM_OUT")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_go.call_deferred()


func _go() -> void:
	await run()
	print("RESULT finished")
	get_tree().quit(0)


func run() -> void:
	pass


func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func drawn(count: int = 1) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func arg(index: int, fallback: String = "") -> String:
	var args := OS.get_cmdline_user_args()
	return args[index] if index < args.size() else fallback


func check(ok: bool, what: String) -> void:
	print("CHECK %s  %s" % ["pass" if ok else "FAIL", what])


# --- district -----------------------------------------------------------------


func start_main() -> void:
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	parcels = ServiceLocator.get_service(&"parcels")


## The sandbox the title screen would start: 400 m, meadow, road border.
func start_sandbox(free_funds: bool = true) -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": "meadow", "border": "road", "lot": Vector2(18, 28), "free": free_funds}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	await start_main()
	GameClock.set_speed(0)


## One rectangular grid community, committed through the real planner session.
func add_community(area: Rect2, lot: Vector2, block: float = 120.0) -> int:
	var session: Object = ServiceLocator.get_service(&"community_planner")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await frames(3)
	var plan := CommunityPlan.new()
	var c := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	for i in 4:
		var edge := CommunityEdge.new()
		edge.start = c[i]
		edge.end = c[(i + 1) % 4]
		plan.edges.append(edge)
	plan.sanitise()
	var snap := plan.to_snapshot()
	snap["entries"] = [{"id": "entry_1", "edge_index": 2, "t_along_edge": 0.5, "mode": 0}]
	if not session.is_active():
		session.set_active(true)
	print("INFO load_plan ", session.request_planner_action(&"load_plan", {"plan": snap}))
	session.request_planner_action(&"select_step", {"step": &"streets"})
	session.request_planner_action(&"select_pattern", {"pattern": &"grid"})
	for pair: Array in [["lot_width_m", lot.x], ["lot_depth_m", lot.y], ["block_length_m", block], ["seed", 7]]:
		session.request_planner_action(&"set_param", {"key": StringName(pair[0]), "value": pair[1]})
	session.evaluate_preview_now()
	session.request_planner_action(&"select_step", {"step": &"review"})
	session.request_planner_action(&"commit", {})
	session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
	await frames(20)
	print("INFO community lots=%d streets=%d refusal='%s'" % [parcels.get_count(),
		RoadService.get_segments().size(), session.get_last_commit_refusal()])
	if session.is_active():
		session.set_active(false)
	ToolService.deactivate()
	await frames(5)
	return parcels.get_count()


## Vacant lots, nearest to the avenue first, then left to right: a stable order.
func lots() -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	for lot in parcels.get_parcels():
		if lot.get_building_ids().is_empty():
			out.append(lot)
	out.sort_custom(func(a: ZoneParcel, b: ZoneParcel) -> bool:
		var p := a.get_centroid().snapped(Vector2.ONE)
		var q := b.get_centroid().snapped(Vector2.ONE)
		return p.y > q.y if p.y != q.y else p.x < q.x)
	return out


func design(name: String, masses: Array, decor: Array = [], faces: Dictionary = {}) -> BlockPlan:
	var plan := BlockPlan.new()
	plan.name = name
	plan.massed = true
	plan.seed_value = 7
	for i in masses.size():
		var row: Array = masses[i]
		var mass := BlockMass.make(row[0], row[1], row[2], row[3])
		mass["id"] = i + 1
		if row.size() > 4:
			mass["shape"] = row[4]
		if i == 0:
			mass["faces"] = faces
		plan.masses.append(mass)
	plan.rebuild_cells()
	for row: Array in decor:
		plan.decor.append({"id": row[0], "x": row[1], "z": row[2], "turn": 0})
	return plan


## Trees, flowers, bushes and fences around a footprint.
func yard(rect: Rect2, count: int) -> Array:
	var ids := [&"tree", &"flowers", &"bush", &"flowers", &"lamp", &"bench", &"fence", &"bush"]
	var out: Array = []
	var ring := rect.grow(1.2)
	for i in count:
		var t := float(i) / count * 4.0
		var side := int(t)
		var c := [ring.position, Vector2(ring.end.x, ring.position.y), ring.end, Vector2(ring.position.x, ring.end.y)]
		var p: Vector2 = (c[side] as Vector2).lerp(c[(side + 1) % 4], t - side)
		out.append([ids[i % ids.size()], snappedf(p.x, 0.25), snappedf(p.y, 0.25)])
	return out


func cottage() -> BlockPlan:
	var look := {"style": "cottage", "material": "stone", "paint": "paint_cream", "accent": "paint_teal", "windows": "tall", "roof": "gable"}
	return design("Detailed cottage", [
		[Rect2(0, 0, 8, 6), 0, 2, look],
		[Rect2(8, 1, 3.5, 4), 0, 1, look.merged({"roof": "hip"}, true)],
		[Rect2(2, 6, 4, 2.5), 0, 1, look.merged({"material": "siding"}, true)],
	], yard(Rect2(0, 0, 11.5, 8.5), 24), {"0:0:1": "arch", "0:1:0": "round", "0:1:2": "balcony"})


func suburban() -> BlockPlan:
	var look := {"style": "cottage", "material": "siding", "paint": "paint_sage", "roof": "gable"}
	return design("Suburban house with garage", [
		[Rect2(0, 0, 8, 8), 0, 2, look],
		[Rect2(8, 1, 4, 6), 0, 1, look.merged({"windows": "blank", "roof": "gable"}, true)],
		[Rect2(2, 8, 5, 2.5), 0, 1, look.merged({"style": "modern", "roof": "flat"}, true)],
	], yard(Rect2(0, 0, 12, 10.5), 32))


func custom(i: int) -> BlockPlan:
	var look := {
		"style": String(BlockMass.STYLES[i % 5]), "material": String(BlockMass.MATERIALS[i % 4]),
		"paint": String(BlockPlan.PAINTS[(i * 3) % 11]), "accent": String(BlockPlan.PAINTS[(i * 5 + 2) % 11]),
		"windows": String([&"auto", &"window", &"arch", &"tall", &"round", &"balcony"][i % 6]),
		"spacing": String(BlockMass.SPACINGS[i % 2]), "roof": String(BlockPlan.ROOFS[i % 6]),
		"pitch": 28.0 + float(i % 5) * 5.0,
	}
	var w := 6.0 + float(i % 4)
	var d := 6.0 + float(i % 3)
	var masses := [[Rect2(0, 0, w, d), 0, 1 + i % 3, look]]
	if i % 2 == 0:
		masses.append([Rect2(w, 1, 3, 4), 0, 1, look.merged({"roof": "hip"}, true)])
	return design("Street house %d" % i, masses, yard(Rect2(0, 0, w + 3, d), 8 + i % 5), {"0:0:1": "arch"})


func apartment() -> BlockPlan:
	return design("Apartment with balconies", [[Rect2(0, 0, 24, 13), 0, 6,
		{"style": "modern", "material": "brick", "paint": "paint_white", "windows": "balcony", "spacing": "alternate", "roof": "terrace"}]],
		yard(Rect2(0, 0, 24, 13), 24))


func complex_property() -> BlockPlan:
	var look := {"style": "townhouse", "material": "brick", "paint": "paint_red", "windows": "tall", "roof": "gable"}
	return design("Complex property", [
		[Rect2(0, 0, 12, 8), 0, 3, look],
		[Rect2(12, 1, 6, 6), 0, 2, look.merged({"material": "stone", "roof": "hip", "windows": "arch"}, true)],
		[Rect2(2, 8, 7, 5), 0, 1, look.merged({"material": "siding", "roof": "terrace"}, true)],
		[Rect2(9, 8, 5, 5), 0, 4, look.merged({"roof": "hip", "pitch": 45.0}, true), "tower"],
	], yard(Rect2(0, 0, 18, 13), 40), {"0:0:1": "arch", "0:1:2": "balcony", "0:2:3": "round"})


## Builds a design on a lot with the same quote and command the builder uses.
## Returns the placed instance, or null with the reason printed.
func build_on(lot: ZoneParcel, plan: BlockPlan) -> BuildingInstance:
	var session := BlockSession.new()
	session.plan = plan
	session.lot_id = lot.id
	session.design_id = StringName("bm01_%s" % lot.id)
	var clock := Time.get_ticks_msec()
	var blueprint := session.blueprint()
	session.site = BlockLotSite.for_lot(blueprint, lot.id, lane.registry)
	costs[0] += Time.get_ticks_msec() - clock
	clock = Time.get_ticks_msec()
	var request := BlockLotSite.request(session, blueprint, lane.registry)
	var quote := LiveLotQuote.compute(request)
	var codes: Array[StringName] = []
	for issue: Dictionary in quote.get("unacknowledged", []):
		codes.append(StringName(str(issue.get("code", ""))))
	if not codes.is_empty():
		request["acknowledged"] = codes
		request["acknowledged_revision"] = int(quote.get("issue_revision", -1))
		quote = LiveLotQuote.compute(request)
	costs[1] += Time.get_ticks_msec() - clock
	clock = Time.get_ticks_msec()
	if not bool(quote.get("can_apply", false)):
		if _refusals < 6:
			print("INFO refused %s: %s" % [plan.name, quote.get("reason", "")])
		_refusals += 1
		return null
	var before := {}
	for instance in lane.registry.get_all():
		before[instance.id] = true
	var committed := CommandStack.commit(ApplyLotEditCommand.prepare(request))
	costs[2] += Time.get_ticks_msec() - clock
	if not committed:
		return null
	for instance in lane.registry.get_all():
		if not before.has(instance.id):
			return instance
	return null

var _refusals := 0
## Milliseconds spent choosing the site, quoting and committing, over all build_on() calls.
var costs := [0, 0, 0]


func paint_cover(area: Rect2, mix_id: int) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var a := Vector2i(canvas.world_to_pixel(area.position.x, area.position.y).round())
	var b := Vector2i(canvas.world_to_pixel(area.end.x, area.end.y).round())
	var limit := Vector2i.ONE * canvas.get_resolution()
	a = a.clamp(Vector2i.ZERO, limit)
	b = b.clamp(Vector2i.ZERO, limit)
	var color := Color(0, 0, 0, 0)
	color.a8 = mix_id * 32 + 31
	canvas.cover.fill_rect(Rect2i(a, b - a), color)
	canvas.paint_changed(Rect2i(a, b - a))
	await frames(90)


# --- input --------------------------------------------------------------------


func move_to(at: Vector2, mask: int = 0, relative: Vector2 = Vector2.ZERO) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.relative = relative
	event.button_mask = mask
	get_tree().root.push_input(event, true)


func button(at: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.position = at
	event.global_position = at
	event.button_mask = (1 << (index - 1)) if pressed else 0
	get_tree().root.push_input(event, true)


func click(at: Vector2, index: int = MOUSE_BUTTON_LEFT) -> void:
	move_to(at)
	await frames(2)
	button(at, index, true)
	await frames(1)
	button(at, index, false)
	await frames(3)


func key(code: int, ctrl: bool = false, shift: bool = false, echo: bool = false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		event.echo = echo and pressed
		event.ctrl_pressed = ctrl
		event.shift_pressed = shift
		get_tree().root.push_input(event, true)
	await frames(3)


func to_screen(world: Vector3) -> Vector2:
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var host: Control = main.get_node("%ViewportHost")
	var viewport: SubViewport = main.get_node("%WorldViewport")
	return host.get_global_rect().position + camera.unproject_position(world) * (host.size / Vector2(viewport.size))


## Screen position of a builder handle: dir 0..3 for a side, 4 for the top.
func handle_at(builder: BlockBuilder, dir: int) -> Vector2:
	for handle: Dictionary in builder._handles:
		if int(handle["dir"]) == dir:
			return builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch() + builder.global_position
	return Vector2(-1, -1)


func press_button(text: String) -> bool:
	for node in get_tree().root.find_children("*", "Button", true, false):
		var b := node as Button
		if b.is_visible_in_tree() and not b.disabled and b.text == text:
			await click(b.get_global_rect().get_center())
			return true
	return false


func shot(name: String) -> void:
	await drawn(3)
	var image := get_tree().root.get_texture().get_image()
	image.resize(1280, 1280 * image.get_height() / image.get_width(), Image.INTERPOLATE_LANCZOS)
	image.save_jpg("%s/%s.jpg" % [out_dir, name], 0.82)
	print("INFO shot ", name)


# --- timing -------------------------------------------------------------------


func quiet_window() -> void:
	# Through the game's own setting: it re-applies its value and would undo a direct call.
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_vsync(false)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	# This PC's driver locks presentation to 60 Hz after a few hundred frames, whatever
	# the vsync mode (see vsync.gd). So frames are drawn without being presented: the
	# numbers are the real CPU and GPU cost. The window does not update meanwhile.
	RenderingServer.render_loop_enabled = false
	if not get_tree().process_frame.is_connected(_pump):
		get_tree().process_frame.connect(_pump)
	for viewport: Viewport in [get_tree().root, main.get_node("%WorldViewport")]:
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)


func _pump() -> void:
	RenderingServer.force_draw(false, get_process_delta_time())


func gpu_ms() -> float:
	var total := 0.0
	for viewport: Viewport in [get_tree().root, main.get_node("%WorldViewport")]:
		total += RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid())
	return total


static func pct(values: Array[float], q: float) -> float:
	if values.is_empty():
		return -1.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[mini(sorted.size() - 1, int(sorted.size() * q))]


## 60 warm-up frames at step 0, then `count` frames while `step.call(0..1)` moves the view.
func time_path(label: String, step: Callable, count: int = 300) -> void:
	step.call(0.0)
	await drawn(60)
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in count:
		step.call(float(i) / count)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		cpu.append((now - last) / 1000.0)
		last = now
		gpu.append(gpu_ms())
	print("RESULT frame | %s | p50 %.2f p95 %.2f max %.2f ms | gpu p50 %.2f p95 %.2f | draws %d prims %d" % [label,
		pct(cpu, 0.5), pct(cpu, 0.95), pct(cpu, 1.0), pct(gpu, 0.5), pct(gpu, 0.95),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


func rts_path(focus: Vector3, pitch: float, elevation: float, sweep: float) -> Callable:
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	return func(t: float) -> void: camera.set_view(focus, 20.0 + sweep * t, pitch, elevation)


## Drags the right-hand side handle in and out. Each sample is one pointer motion
## that changed the previewed size: `handler` is the synchronous work, `visible` runs
## from the event to the end of the frame that drew it (add up to one frame of OS
## input wait and the display's own delay).
func time_drag(label: String, builder: BlockBuilder, samples: int = 120) -> void:
	var from := handle_at(builder, 1)
	if from.x < 0:
		print("INFO no handle for ", label)
		return
	var out := handle_at(builder, 3).direction_to(from)
	var steps_before := builder.session._undo.size()
	move_to(from)
	await drawn(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	await drawn(1)
	var handler: Array[float] = []
	var visible: Array[float] = []
	var all: Array[float] = []
	var refused := 0
	var travel := 0.0
	var way := 1.0
	var tick := 0
	var last := Time.get_ticks_usec()
	while visible.size() < samples and tick < samples * 12:
		tick += 1
		travel += 4.0 * way
		if travel > 80.0 or travel < 4.0:
			way = -1.0 if travel > 40.0 else 1.0
		var was := builder._preview_key
		var started := Time.get_ticks_usec()
		move_to(from + out * travel, MOUSE_BUTTON_MASK_LEFT, out * 4.0 * way)
		var handled := Time.get_ticks_usec()
		var changed := builder._preview_key != was
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		all.append((now - last) / 1000.0)
		last = now
		if changed:
			handler.append((handled - started) / 1000.0)
			visible.append((now - started) / 1000.0)
			refused += 1 if builder._drag.get("trial") == null else 0
	button(from + out * 40.0, MOUSE_BUTTON_LEFT, false)
	await drawn(3)
	print("RESULT preview | %s | input-to-visible p50 %.2f p95 %.2f max %.2f ms | handler p50 %.2f p95 %.2f | drag frame p50 %.2f p95 %.2f | samples %d refused %d | undo steps added %d" % [
		label, pct(visible, 0.5), pct(visible, 0.95), pct(visible, 1.0), pct(handler, 0.5), pct(handler, 0.95),
		pct(all, 0.5), pct(all, 0.95), visible.size(), refused, builder.session._undo.size() - steps_before])


func memory(label: String) -> void:
	var output: Array = []
	OS.execute("powershell", ["-NoProfile", "-Command", "(Get-Process -Id %d).PeakWorkingSet64" % OS.get_process_id()], output)
	print("RESULT memory | %s | peak working set %d MB | engine static peak %d MB | video %d MB" % [label,
		int(str(output[0]).strip_edges()) / 1048576, OS.get_static_memory_peak_usage() / 1048576,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])


func environment() -> void:
	var settings := main.find_children("*", "GameSettings", true, false)
	var world: SubViewport = main.get_node("%WorldViewport")
	print("INFO engine %s | %s | %s | window %s world %s | msaa %d taa %s scale %.2f | debug build %s | settings nodes %d" % [
		Engine.get_version_info()["string"], RenderingServer.get_video_adapter_name(), OS.get_processor_name(),
		get_tree().root.size, world.size, world.msaa_3d, world.use_taa, world.scaling_3d_scale, OS.is_debug_build(), settings.size()])
