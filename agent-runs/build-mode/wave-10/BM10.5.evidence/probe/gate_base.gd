extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/personal.gd"
## Shared by the Wave 10 gate probes: a lived-in district, what must not change, the light and
## camera as they are, and every sound that starts (read from the players; run.sh is silent).

var stage: PresentationService
var view_panel: PhotoMode
var hooks: AudioHooks
var lot: ZoneParcel
var started: Array = [] ## [ms, player, file, tag]
var events: Array = []
var _heard := {}


func furnish(scale := 100) -> void:
	percent = scale
	await start_sandbox(false)
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	stage = ServiceLocator.get_service(&"presentation")
	view_panel = get_tree().root.get_node("PhotoMode")
	hooks = get_tree().root.find_children("*", "AudioHooks", true, false)[0]
	lot = lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	stage.feedback_posted.connect(func(e: Dictionary) -> void: events.append(e))
	get_tree().process_frame.connect(_listen)
	await frames(60)
	_listen()
	started.clear()
	events.clear()


func _listen() -> void:
	if not is_instance_valid(hooks):
		return
	for player: AudioStreamPlayer in hooks.find_children("*", "AudioStreamPlayer", true, false):
		if str(player.name).begins_with("Ambience") or not player.has_stream_playback():
			continue
		var id := player.get_stream_playback().get_instance_id()
		if _heard.get(player.name) != id:
			_heard[player.name] = id
			started.append([Time.get_ticks_msec(), str(player.name), player.stream.resource_path.get_file()])


func sounds() -> Array:
	return started.map(func(r: Array) -> String: return r[2])


func told() -> Array:
	return events.map(func(e: Dictionary) -> String: return "%s/%s/%s" % [e["source"], e["verb"], e["phase"]])


func hush() -> void:
	await frames(50)
	started.clear()
	events.clear()


## Everything a save holds, without the moment it was written.
func saved() -> Dictionary:
	var out := {}
	var game := SaveService.collect_save()
	for row: Dictionary in game.get_property_list():
		if row["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not "time" in str(row["name"]) and not "saved" in str(row["name"]) and row["name"] != "created_at":
			var value: Variant = game.get(row["name"])
			if value is Dictionary and row["name"] in ["sections", "providers", "systems"]:
				for id: Variant in value:
					out["%s.%s" % [row["name"], id]] = var_to_str(value[id]).hash()
			else:
				out[row["name"]] = var_to_str(value).hash()
	return out


func differs(a: Dictionary, b: Dictionary) -> Array:
	return a.keys().filter(func(k: Variant) -> bool: return a[k] != b.get(k))


func facts() -> Array:
	return [GameClock._sim_ticks, GameClock._game_ticks, GameClock.speed_index, EconomyManager.get_balance_cents(), GameState.play_state, GameState.mode, GameState.population]


## The lights, skies and lenses of the district and the builder.
func light() -> Dictionary:
	var out := {}
	for sun: DirectionalLight3D in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		out[str(sun.get_path())] = [sun.global_transform, sun.light_color, sun.light_energy, sun.shadow_enabled]
	for world: WorldEnvironment in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		var env := world.environment
		if env != null:
			out[str(world.get_path())] = [env.ambient_light_color, env.ambient_light_energy, env.ambient_light_sky_contribution, env.background_energy_multiplier, env.fog_light_color, env.fog_density, env.tonemap_exposure, env.adjustment_brightness, env.adjustment_saturation, env.glow_intensity]
	for eye: Camera3D in get_tree().root.find_children("*", "Camera3D", true, false):
		out[str(eye.get_path())] = eye.attributes
	return out


func same_view(a: Dictionary, b: Dictionary) -> bool:
	for name in a:
		var x: Variant = a[name]
		var y: Variant = b.get(name)
		if x is Vector3 and y is Vector3:
			if x.distance_to(y) > 0.02:
				return false
		elif (x is float or x is int) and (y is float or y is int):
			if absf(x - y) > 0.02:
				return false
		elif x != y:
			return false
	return true


func hud_layers() -> Array:
	var out := []
	for layer: CanvasLayer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if layer != view_panel and layer.get_parent() != view_panel:
			out.append("%s=%s" % [layer.get_path(), layer.visible])
	return out


func named(id: String) -> Button:
	return view_panel.find_child(id, true, false) as Button


func tap(id: String) -> void:
	var node := named(id)
	check(node != null and node.is_visible_in_tree(), "button %s" % id) if node == null or not node.is_visible_in_tree() else null
	if node != null:
		await click(node.get_global_rect().get_center())
	await frames(4)


func pictures(folder := "user://screenshots") -> Array:
	return Array(DirAccess.get_files_at(folder)) if DirAccess.dir_exists_absolute(folder) else []


func path_line(points: PackedVector2Array) -> void:
	EventBus.action_requested.emit(&"path_pick:brick", null)
	await frames(4)
	var tool: Node = main.find_children("*", "PathTool", true, false)[0]
	tool.set_option(&"shape", 1)
	tool.set_option(&"width", 1.3)
	tool.set_option(&"snap", false)
	await stroke(points)
	await frames(10)
	ToolService.deactivate()
	await frames(10)


func ground(p: Vector2) -> Vector2:
	return to_screen(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))


func stroke(points: PackedVector2Array, let_go := true) -> void:
	move_to(ground(points[0]))
	await frames(2)
	button(ground(points[0]), MOUSE_BUTTON_LEFT, true)
	for i in range(1, points.size()):
		for k in 10:
			move_to(ground(points[i - 1].lerp(points[i], (k + 1.0) / 10)), MOUSE_BUTTON_MASK_LEFT)
			await frames(2)
	if let_go:
		button(ground(points[-1]), MOUSE_BUTTON_LEFT, false)
		await frames(4)
