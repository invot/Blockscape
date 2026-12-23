extends "res://agent-runs/build-mode/wave-5/BM5.4.evidence/probe/paths.gd"
## BM5.4 integrated check: all seven surfaces over lawn and slope, crossed, widened,
## switched, erased, undone, saved and loaded. Also the greyed choices' reason.


func key_of(s: RoadSegment) -> String:
	return "%s|%.1f|%s" % [s.profile.surface, s.get_total_width(), s.control_points[0].snapped(Vector3.ONE * 0.1)]


func keys() -> Array:
	var out: Array = network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path()).map(key_of)
	out.sort()
	return out


func run() -> void:
	percent = int(arg(1, "100"))
	place = "terrain"
	await start_sandbox(false)
	EconomyManager.set_balance_cents(1000000000)
	await add_community(Rect2(-90, -90, 180, 170), Vector2(12, 20), 80.0)
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	network = RoadService.get_network()
	tool = (main.find_children("*", "RoadRoot", true, false)[0] as RoadRoot).path_tool
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	await frames(60)
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var view: SubViewport = main.get_node("%WorldViewport")
	var hit := TerrainService.raycast_ground(camera.project_ray_origin(view.size * 0.5), camera.project_ray_normal(view.size * 0.5))
	middle = Vector2(hit["position"].x, hit["position"].z)
	var had := paths()

	# A greyed choice says why.
	notices.clear()
	EventBus.toast.connect(func(_s: int, t: String) -> void: notices.append(t))
	await choose(&"path:erase", &"path_erase")
	var greyed := tile(&"path:erase")
	ok(had == 0 and ToolService.get_active_tool() != tool and greyed != null, "Erase with no path arms nothing")
	ok(greyed != null and ("Draw a path first" in greyed.tooltip_text or str(notices).contains("Draw a path first")), "and says why: '%s' %s" % [greyed.tooltip_text if greyed else "", notices])

	var c := middle + Vector2(12, 0)
	TerrainService.apply_grading(PackedVector2Array([c + Vector2(-9, -16), c + Vector2(9, -16), c + Vector2(9, 16), c + Vector2(-9, 16)]), 5.0)
	await frames(90)
	print("INFO lawn %.1f slope top %.1f" % [TerrainService.get_height_at(middle.x - 20, middle.y), TerrainService.get_height_at(c.x, c.y)])
	var z := -12.0
	for id: StringName in PathSurfaces.IDS:
		EventBus.action_requested.emit(StringName("path_pick:" + id), null)
		await frames(2)
		ToolService.set_option(&"shape", 1)
		ok(absf(tool.width - float(PathSurfaces.row(id)["width_m"])) < 0.01, "%s offers its own width %.1f" % [id, tool.width])
		var cents := EconomyManager.get_balance_cents()
		await drag([at(-20, z), at(14, z)])
		await get_tree().create_timer(0.4).timeout
		var quote: Dictionary = tool.get_cost_preview()
		await drop(at(14, z))
		ok(quote["valid"] and EconomyManager.get_balance_cents() - cents == int(quote["total_cents"]), "%s: quote %d charged %d '%s'" % [id, quote["total_cents"], EconomyManager.get_balance_cents() - cents, quote["reason"]])
		z += 4.5
	ok(paths() >= had + 7, "seven drawn: %d pieces" % (paths() - had))
	await frames(90)
	await shot("seven_%d" % percent)
	# cross them all, then widen and switch
	EventBus.action_requested.emit(&"path_pick:concrete", null)
	await frames(2)
	ToolService.set_option(&"shape", 1)
	var before := paths()
	await click(at(-8, -16))
	await click(at(-8, 19))
	await key(KEY_ENTER)
	await frames(10)
	ok(paths() > before + 7, "one stroke crosses all seven: %d new pieces" % (paths() - before))
	EventBus.action_requested.emit(&"path_edit", null)
	await frames(2)
	await click(at(-16, -12))
	var piece := tool._piece
	ok(piece != &"", "points of the first path")
	if piece != &"":
		ToolService.set_option(&"width", 3.0)
		await get_tree().create_timer(0.8).timeout
		ok(network.get_segment(tool._piece) != null and network.get_segment(tool._piece).get_total_width() > 2.9, "widened to 3 m")
	EventBus.action_requested.emit(&"path_pick:boardwalk", null)
	EventBus.action_requested.emit(&"path_replace", null)
	await frames(3)
	await click(at(-14, -12 + 4.5))
	await frames(5)
	ok(keys().any(func(k: String) -> bool: return k.begins_with("boardwalk")), "switched material")
	EventBus.action_requested.emit(&"path_erase", null)
	await frames(2)
	before = paths()
	await click(at(-14, -12 + 9.0))
	ok(paths() == before - 1, "one piece erased")
	await frames(90)
	await shot("seven_%d_changed" % percent)
	var full := keys()
	await key(KEY_Z, true)
	await frames(5)
	ok(paths() == before, "Ctrl+Z brings the erased piece back")
	await key(KEY_Y, true)
	await frames(5)
	ok(keys() == full, "Ctrl+Y erases it again")
	# save and load
	var saver: Node = get_tree().root.get_node("SaveService")
	ok(saver.save_slot(&"bm54probe") == OK, "saved")
	await clear_to(had)
	ok(paths() == had, "cleared before loading: %d left" % (paths() - had))
	ok(saver.load_slot(&"bm54probe") == OK, "loaded")
	await frames(120)
	network = RoadService.get_network()
	ok(keys() == full, "same surfaces, widths and places after reload: %d / %d" % [keys().size(), full.size()])
	await shot("seven_%d_loaded" % percent)
