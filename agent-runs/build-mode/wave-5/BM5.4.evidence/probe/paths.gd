extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM5.4: the path tool driven from Terrain, Build and the block builder by clicks on
## the real tiles and buttons, then mouse and keys on the ground. Args: 100 | 150.

var network: RoadNetwork
var tool: PathTool
var hud: HUDRoot
var middle := Vector2.ZERO
var place := ""
var notices: Array[String] = []
var percent := 100


func at(x: float, z: float) -> Vector2:
	var p := middle + Vector2(x, z)
	return to_screen(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))


func world(p: Vector2) -> Vector2:
	return at(p.x - middle.x, p.y - middle.y)


func paths() -> int:
	return network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path()).size()


func drag(points: Array, steps := 8) -> void:
	move_to(points[0])
	await frames(2)
	button(points[0], MOUSE_BUTTON_LEFT, true)
	await frames(2)
	for i in range(1, points.size()):
		for k in steps:
			move_to((points[i - 1] as Vector2).lerp(points[i], (k + 1.0) / steps), MOUSE_BUTTON_MASK_LEFT)
			await frames(1)
	await frames(3)


func drop(point: Vector2) -> void:
	button(point, MOUSE_BUTTON_LEFT, false)
	await frames(5)


func ok(passed: bool, what: String) -> void:
	check(passed, "%d %% %s: %s" % [percent, place, what])


func bar() -> ToolOptionsBar:
	return main.find_children("*", "ToolOptionsBar", true, false)[0]


func tile(id: StringName) -> ToolTile:
	for node in hud.get_flyout().find_children("*", "ToolTile", true, false):
		if (node as ToolTile).id == id and not node.is_queued_for_deletion():
			return node
	return null


## Click a choice where the player finds it in `place`. False when it cannot be reached.
func choose(id: StringName, action: StringName) -> bool:
	if place == "builder":
		GameState.set_mode(GameState.Mode.BUILD)
		ToolService.deactivate()
		EventBus.action_requested.emit(&"edit_shell", null)
		await frames(30)
		var builder := BlockBuilderHud.find_registered()
		if builder == null or not builder.visible:
			return false
		var rail: Button = builder.get("_paths_button")
		await click(rail.get_global_rect().get_center())
		var palette: Control = builder.get("_paths")
		var choice: Button = palette.get("buttons")[action]
		await click(choice.get_global_rect().get_center())
		await frames(20)
		return not builder.visible
	var mode := GameState.Mode.LANDSCAPE if place == "terrain" else GameState.Mode.BUILD
	if GameState.mode != mode:
		GameState.set_mode(mode)
		await frames(10)
	var drawer := hud.get_flyout()
	if not drawer.is_open():
		drawer.open_with(GameState.get_mode_name())
		await frames(20)
	if drawer.get_active_tab_id() != &"paths":
		drawer.select_tab(&"paths")
		await frames(20)
	var found := tile(id)
	if found == null:
		return false
	var row: Control = drawer.get("_tiles")
	for i in 20:
		var centre := found.get_global_rect().get_center()
		var room := row.get_global_rect().grow_individual(-30, 0, -30, 0)
		if room.has_point(centre):
			break
		var chevron: Control = drawer.get("_scroll_forward" if centre.x > room.end.x else "_scroll_back")
		if not chevron.is_visible_in_tree():
			break
		await click(chevron.get_global_rect().get_center())
		await get_tree().create_timer(0.5).timeout
	found = tile(id)
	if not row.get_global_rect().has_point(found.get_global_rect().get_center()):
		print("INFO %s out of view %s / %s" % [id, found.get_global_rect(), row.get_global_rect()])
		return false
	await click(found.get_global_rect().get_center())
	await frames(8)
	return true


func clear_to(count: int) -> void:
	while paths() > count and CommandStack.undo():
		await frames(2)


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	EconomyManager.set_balance_cents(1000000000)
	await add_community(Rect2(-90, -90, 180, 170), Vector2(12, 20), 80.0)
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	hud.get_settings().set_ui_scale(percent)
	network = RoadService.get_network()
	tool = (main.find_children("*", "RoadRoot", true, false)[0] as RoadRoot).path_tool
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: notices.append(str(n.get("text", ""))))
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	await frames(60)
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var view: SubViewport = main.get_node("%WorldViewport")
	var hit := TerrainService.raycast_ground(camera.project_ray_origin(view.size * 0.5), camera.project_ray_normal(view.size * 0.5))
	middle = Vector2(hit["position"].x, hit["position"].z)
	print("INFO middle ", middle)
	var had := paths()
	for where: String in ["terrain", "build", "builder"]:
		place = where
		await sequence(had)
		await clear_to(had)
	hud.get_settings().set_ui_scale(100)


func sequence(had: int) -> void:
	var cents := EconomyManager.get_balance_cents()
	# draw, with the price before release
	ok(await choose(&"path:brick", &"path_pick:brick") and ToolService.get_active_tool() == tool and tool.surface == &"brick", "brick arms the tool")
	await drag([at(-14, 4), at(-4, 1), at(4, 7), at(14, 3)])
	await get_tree().create_timer(0.4).timeout
	var quote: Dictionary = tool.get_cost_preview()
	ok(quote["valid"] and int(quote["total_cents"]) < 0, "quote before release %d '%s'" % [quote["total_cents"], quote["reason"]])
	ok(bar().get_total_cents() == int(quote["total_cents"]) and bar().visible, "the options bar shows it: %s" % bar().get_total_text())
	await shot("%s_%d_drag" % [place, percent])
	await drop(at(14, 3))
	ok(paths() == had + 1, "one path: %d" % (paths() - had))
	ok(EconomyManager.get_balance_cents() - cents == int(quote["total_cents"]), "charged what was shown: %d / %d at %s, bar %s" % [EconomyManager.get_balance_cents() - cents, quote["total_cents"], at(14, 3), bar().get_bar_rect()])
	# crossing, by clicks and Enter
	ok(await choose(&"path:concrete", &"path_pick:concrete") and tool.surface == &"concrete", "concrete picked")
	ToolService.set_option(&"shape", 1)
	await click(at(0, 14))
	await click(at(0, -6))
	await key(KEY_ENTER)
	await frames(6)
	ok(paths() == had + 4, "crossing cuts both: %d pieces" % (paths() - had))
	await frames(40)
	await shot("%s_%d_crossing" % [place, percent])
	# point editing
	ok(await choose(&"path:edit", &"path_edit") and tool.mode == PathTool.EDIT, "edit points armed")
	var near := network.nearest_segment(middle + Vector2(-10, 3), 4.0)
	await click(at(-10, 2.6))
	var shown := tool._piece != &""
	ok(shown, "a click shows the points: %d (nearest %.1f)" % [tool.get_status()["points"], near.get("distance", -1.0)])
	if shown:
		var piece := tool._piece
		var grip := tool._grips[0]
		var before := EconomyManager.get_balance_cents()
		await drag([world(grip), world(grip + Vector2(-2, -3))])
		await drop(world(grip + Vector2(-2, -3)))
		ok(network.get_segment(piece) != null and tool._grips[0].distance_to(grip + Vector2(-2, -3)) < 0.8, "the point moved (charge %d)" % (EconomyManager.get_balance_cents() - before))
		# width through the options bar
		var width_was := float(tool.get_status()["width_m"])
		if not (bar().find_child("Panel", false, false) as Control).visible:
			await click((bar().find_child("ToolSettings", false, false) as Control).get_global_rect().get_center())
			await frames(8)
		var slider := bar().get_option_control(&"width")
		var plus: Button = null
		if slider != null:
			for child in slider.get_children():
				if child is Button and (child as Button).text == "+":
					plus = child
		ok(plus != null and plus.is_visible_in_tree(), "width + is on screen")
		if plus != null:
			for i in 8:
				await click(plus.get_global_rect().get_center())
			await get_tree().create_timer(0.8).timeout
		ok(float(tool.get_status()["width_m"]) > width_was + 0.5, "wider: %.1f to %.1f m" % [width_was, tool.get_status()["width_m"]])
		await shot("%s_%d_width" % [place, percent])
		await click((bar().find_child("ToolSettings", false, false) as Control).get_global_rect().get_center())
		# replace, one whole path
		ok(await choose(&"path:flagstone", &"path_pick:flagstone"), "flagstone picked")
		ok(await choose(&"path:replace", &"path_replace") and tool.mode == PathTool.REPLACE, "replace armed")
		var mid := network.get_segment(piece).sample_point(network.get_segment(piece).get_length() * 0.5)
		var target := Vector2(mid.x, mid.z)
		move_to(world(target))
		await frames(4)
		var replace_quote: Dictionary = tool.get_cost_preview()
		ok(replace_quote["valid"], "replace quote on hover %d '%s'" % [replace_quote["total_cents"], replace_quote["reason"]])
		before = EconomyManager.get_balance_cents()
		await click(world(target))
		ok(network.get_segment(piece) != null and network.get_segment(piece).profile.surface == &"flagstone", "replaced")
		ok(EconomyManager.get_balance_cents() - before == int(replace_quote["total_cents"]), "replace charged what was shown")
		# path-only erase
		ok(await choose(&"path:erase", &"path_erase") and tool.mode == PathTool.ERASE, "erase armed")
		var streets := network.get_segments().size() - paths()
		var count := paths()
		before = EconomyManager.get_balance_cents()
		await click(world(target))
		ok(network.get_segment(piece) == null and paths() == count - 1, "one piece erased")
		ok(network.get_segments().size() - paths() == streets and EconomyManager.get_balance_cents() == before, "streets and money untouched")
		var street := network.get_segments().filter(func(s: RoadSegment) -> bool: return not s.profile.is_path())[0] as RoadSegment
		var on_street := street.sample_point(street.get_length() * 0.5)
		await click(at(0, -6.0))
		ok(network.get_segments().size() - paths() == streets, "erase never takes a street")
		# undo and redo by keys
		var full := paths()
		var money := EconomyManager.get_balance_cents()
		var steps := 0
		while paths() > had and steps < 20:
			await key(KEY_Z, true)
			await frames(3)
			steps += 1
		ok(paths() == had and EconomyManager.get_balance_cents() == cents, "Ctrl+Z %d times: all gone, money back %d" % [steps, EconomyManager.get_balance_cents() - cents])
		for i in steps:
			await key(KEY_Y, true)
			await frames(3)
		ok(paths() == full and EconomyManager.get_balance_cents() == money, "Ctrl+Y redoes: %d/%d" % [paths(), full])
		await clear_to(had)
	# Esc mid stroke
	ok(await choose(&"path:gravel", &"path_pick:gravel") and tool.mode == PathTool.DRAW, "gravel picked")
	var money_now := EconomyManager.get_balance_cents()
	await drag([at(-10, 8), at(8, 8)])
	await key(KEY_ESCAPE)
	await drop(at(8, 8))
	ok(paths() == had and EconomyManager.get_balance_cents() == money_now and ToolService.get_active_tool() == tool, "Esc drops the stroke, keeps the tool")
	# too little money
	EconomyManager.set_balance_cents(1)
	notices.clear()
	await drag([at(-10, 8), at(8, 8)])
	await get_tree().create_timer(0.4).timeout
	var poor: Dictionary = tool.get_cost_preview()
	ok(not poor["affordable"] and str(poor["reason"]).begins_with("Not enough money"), "before release: '%s'" % poor["reason"])
	ok(bar().is_total_red() and bar().get_reason_text() == str(poor["reason"]), "bar says it in red: '%s'" % bar().get_reason_text())
	await shot("%s_%d_poor" % [place, percent])
	await drop(at(8, 8))
	ok(paths() == had and EconomyManager.get_balance_cents() == 1, "nothing built, nothing charged; notices %s" % [notices])
	EconomyManager.set_balance_cents(money_now)
	await key(KEY_ESCAPE)
	# refusal: a stroke through two lots
	ok(await choose(&"path:brick", &"path_pick:brick"), "brick picked again")
	ToolService.set_option(&"shape", 1)
	var spots := lots().map(func(l: ZoneParcel) -> Vector2: return l.get_centroid())
	spots.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_to(middle) < b.distance_to(middle))
	var first: Vector2 = spots[0]
	var second := Vector2.INF
	for spot: Vector2 in spots.slice(1):
		if absf(spot.y - first.y) < 1.0 and absf(spot.x - first.x) < 14.0:
			second = spot
			break
	notices.clear()
	await drag([world(first), world(second)])
	await get_tree().create_timer(0.4).timeout
	var refused: Dictionary = tool.get_cost_preview()
	ok(not refused["valid"] and str(refused["reason"]).length() > 8, "refused before release: '%s'" % refused["reason"])
	ok(bar().get_reason_text() == str(refused["reason"]), "bar shows the reason")
	await shot("%s_%d_refused" % [place, percent])
	await drop(world(second))
	ok(paths() == had and EconomyManager.get_balance_cents() == money_now, "nothing built or charged")
	if ToolService.get_active_tool() != null:
		await key(KEY_ESCAPE)


func shot(name: String) -> void:
	await drawn(3)
	var image := get_tree().root.get_texture().get_image()
	if image.get_width() > 1280:
		image.resize(1280, image.get_height() * 1280 / image.get_width())
	image.save_png(out_dir.path_join(name + ".png"))
