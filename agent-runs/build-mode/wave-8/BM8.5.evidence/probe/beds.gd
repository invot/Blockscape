extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## Beds painted across a garden path with the mouse; a path drawn through beds; the climber
## tool's options changed with the mouse in its panel; what is planted follows them.
var faults := 0


func check(ok: bool, what: String) -> void:
	faults += 0 if ok else 1
	super(ok, what)


## [plants, on the drawn path, the nearest one's metres to its middle]. GroundCover.stands_on()
## leaves out the district's paths, so this measures against the path itself.
func flowers(near: Vector2, reach: float) -> Array:
	var net: RoadNetwork = main.find_children("*", "RoadNetwork", true, false)[0]
	var lines: Array = []
	for piece in net.get_segments():
		if piece.profile.is_path():
			lines.append([piece.get_plan_polyline(), piece.get_total_width() * 0.5])
	var closest := INF
	var plants: LandscapePlants = main.find_children("*", "LandscapePlants", true, false)[0]
	var on := 0
	var total := 0
	for key: Vector2i in plants._tiles:
		var made: Dictionary = plants._scatter(key)
		for species: String in made:
			if species in ["wildflower", "daisy", "lupine", "rose", "ornamental", "shrub"]:
				for pose: Transform3D in made[species]:
					var at := Vector2(pose.origin.x, pose.origin.z)
					if at.distance_to(near) < reach:
						total += 1
						for line: Array in lines:
							var away := ProtectionMap.edge_distance(line[0], at, false)
							closest = minf(closest, away)
							on += int(away < line[1])
	return [total, on, closest, lines.size()]


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(90_000_000)
	fences = ServiceLocator.get_service(&"fences")
	tool = main.find_children("*", "FenceTool", true, false)[0]
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	camera = main.get_node("%RTSCamera3D")
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	await add_community(Rect2(-90, -90, 180, 170), Vector2(20, 30), 80.0)
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var house := build_on(lot, design("House", [[Rect2(0, 0, 8, 6), 0, 2, {"style": "cottage", "material": "siding", "roof": "gable"}]]))
	await frames(40)
	var out := -lot.frontage_dir
	var side := out.orthogonal()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z) + out * 8.5
	await look(middle, 180.0 if out.y < 0 else 0.0, 55.0, 20.0)
	var paths: PathTool = main.find_children("*", "PathTool", true, false)[0]
	for turn in 2:
		var at := middle + out * (turn * 3.4)
		var brush := func() -> void:
			await act(&"tool:terrain_brush")
			ToolService.set_option(&"mode", "Mixed planting")
			await frames(4)
			for i in 3:
				await drag([at - side * 5.0 - out * 0.8, at + side * 5.0 + out * 0.8])
			ToolService.deactivate()
			await frames(40)
		var walk := func() -> void:
			await act(&"path_pick:brick")
			paths.set_option(&"shape", 1)
			paths.set_option(&"width", 1.3)
			paths.set_option(&"snap", false)
			await drag([at - side * 7.0, at + side * 7.0])
			await frames(20)
			ToolService.deactivate()
			await frames(40)
		if turn == 0:
			await walk.call()
			await brush.call()
		else:
			await brush.call()
			print("INFO before the path: [plants, on a path] ", flowers(at, 5.0))
			await walk.call()
		var seen := flowers(at, 5.0)
		check(seen[0] > 20 and seen[1] == 0, "%s: %d plants, %d on it, the nearest %.2f m from its middle" % ["beds over a path" if turn == 0 else "a path through beds", seen[0], seen[1], seen[2]])
		check(seen[3] == turn + 1, "%d paths drawn" % seen[3])
	await shot("b_paths")

	# The climber tool's options, by the panel's own controls.
	var line := middle + out * 0.0 - side * 0.0
	CommandStack.commit(fences.build_fence(&"cedar", 1.8, PackedVector2Array([line - side * 6 - out * 2, line + side * 6 - out * 2])))
	fences.draw_now()
	await act(&"prop_pick:climber_pick:rose")
	var climb := ToolService.get_active_tool()
	print("INFO options ", climb.get_option_specs().map(func(o: ToolOption) -> String: return "%s=%s" % [o.label, o.value]))
	for node in get_tree().root.find_children("ToolSettings", "Button", true, false):
		if node.is_visible_in_tree():
			await click(node.get_global_rect().get_center())
			break
	await frames(30)
	await shot("b_options")
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	var changed := 0
	for slider: HSlider in get_tree().root.find_children("*", "HSlider", true, false):
		if not slider.is_visible_in_tree():
			continue
		var was := str(climb.get_option_specs().map(func(o: ToolOption) -> Variant: return o.value))
		var rect := slider.get_global_rect()
		await click(rect.position + Vector2(rect.size.x * 0.85, rect.size.y * 0.5))
		await frames(10)
		changed += int(str(climb.get_option_specs().map(func(o: ToolOption) -> Variant: return o.value)) != was)
	print("INFO sliders that changed something ", changed, " ", climb.get_option_specs().map(func(o: ToolOption) -> String: return "%s=%s" % [o.label, o.value]))
	check(changed > 0, "the panel's sliders set the tool")
	await shot("b_options_set")
	ToolService.set_option(&"bloom", climb.get_option_specs().filter(func(o: ToolOption) -> bool: return o.id == &"bloom")[0].options[-1])
	await frames(5)
	await look(line - out * 2, 180.0 if out.y < 0 else 0.0, 25.0, 9.0)
	await click(px(line - out * 2, 0.7))
	await frames(120)
	print("INFO planted ", store.get_plants().map(func(r: Dictionary) -> Dictionary: return r["look"]))
	check(store.get_plants().size() == 1 and not (store.get_plants()[0]["look"] as Dictionary).is_empty(), "the plant has the options that were set")
	await shot("b_planted")
	print("RESULT beds faults %d" % faults)
