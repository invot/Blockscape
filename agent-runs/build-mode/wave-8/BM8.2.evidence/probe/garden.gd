extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## BM8.2 in the district with mouse and keys: beds round a house and a path, climbers on a fence.
var faults := 0
var view: ClimberView
var store: ClimberStore
var climb: ClimberTool


func check(ok: bool, what: String) -> void:
	faults += 0 if ok else 1
	super(ok, what)


func settle() -> void:
	for i in 300:
		await frames(1)
		if not view.is_busy():
			break
	await frames(30)


func cover() -> PackedByteArray:
	return TerrainService.get_canvas().cover.get_data()


func money() -> int:
	return EconomyManager.get_balance_cents()


func run() -> void:
	await start_sandbox(false)
	if arg(1) == "clamped": # until BM8.3's shader fix is in; the final run is without it
		var look_of: Shader = load("res://assets/build-mode/climbers/climber.gdshader")
		look_of.code = look_of.code.replace("pow(base, vec3(2.2))", "pow(max(base, vec3(0.0)), vec3(2.2))")
	EconomyManager.set_balance_cents(90_000_000)
	fences = ServiceLocator.get_service(&"fences")
	tool = main.find_children("*", "FenceTool", true, false)[0]
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	camera = main.get_node("%RTSCamera3D")
	view = ServiceLocator.get_service(&"climber_view")
	store = ServiceLocator.get_service(&"climbers")
	climb = main.find_children("*", "ClimberTool", true, false)[0]
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	await add_community(Rect2(-90, -90, 180, 170), Vector2(20, 30), 80.0)
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var plan := design("House", [[Rect2(0, 0, 8, 6), 0, 2, {"style": "cottage", "material": "siding", "roof": "gable"}]])
	var session := BlockSession.new()
	session.plan = plan
	session.selected = int(plan.masses[0]["id"])
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	var house := build_on(lot, session.plan)
	check(house != null, "a house with a porch")
	await frames(60)
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var middle := lot.get_centroid()
	var door := Vector2(house.transform.origin.x, house.transform.origin.z)
	out = -out # the garden is behind the house
	var yaw := 180.0 if out.y < 0 else 0.0
	await look(door + out * 5.0, yaw, 48.0, 30.0)
	await shot("garden_before")
	# --- beds
	var old := cover()
	await act(&"tool:terrain_brush")
	ToolService.set_option(&"mode", "Mixed planting")
	await frames(4)
	var brush: TerrainTool = ToolService.get_active_tool() as TerrainTool
	check(brush != null and TerrainBrush.MODE_LABELS[brush.brush.mode] == "Mixed planting", "the brush is armed")
	var spot := door + out * 9.0 + side * 6.0
	for i in 3:
		await click(px(spot))
		await frames(30)
		await shot("patch_%d" % i)
	for i in 3:
		await drag([door + out * 8.0 - side * 9.0, door + out * 8.0 + side * 9.0, door + out * 11.0 + side * 9.0, door + out * 11.0 - side * 9.0])
	await drag([door + side * 7.5 + out * 9.0, door + side * 7.5 - out * 8.0, door - side * 7.5 - out * 8.0, door - side * 7.5 + out * 9.0, door + out * 3.0 - side * 3.0, door + out * 3.0 + side * 3.0])
	await frames(60)
	await shot("beds")
	await look(door + out * 6.0, yaw + 25.0, 22.0, 15.0)
	await shot("beds_near")
	var plants: LandscapePlants = main.find_children("*", "LandscapePlants", true, false)[0]
	var on_house := 0
	var total := 0
	var ground: GroundCover = plants.cover
	for key: Vector2i in plants._tiles:
		for species: String in plants._scatter(key):
			for pose: Transform3D in plants._scatter(key)[species]:
				var at := Vector2(pose.origin.x, pose.origin.z)
				if species in ["wildflower", "daisy", "lupine", "rose", "ornamental", "shrub"] and at.distance_to(door) < 16.0:
					total += 1
					on_house += int(Geometry2D.is_point_in_polygon(at, house.get_footprint_world()) or ground.stands_on(at))
	print("RESULT garden plants %d, on the house, porch or a path %d" % [total, on_house])
	check(total > 60 and on_house == 0, "beds keep off house, porch and paths")
	for i in 7:
		await key(KEY_Z, true)
		await frames(6)
	check(cover() == old, "seven undos, the old ground")
	for i in 7:
		await key(KEY_Y, true)
		await frames(6)
	check(cover() != old, "redo")
	ToolService.deactivate()
	# --- climbers
	await look(door + out * 5.0, yaw, 48.0, 30.0)
	await act(&"fence_pick:picket")
	tool.set_option(&"snap", false)
	var line := door + out * 13.0
	await drag([line - side * 8, line + side * 8])
	check(fences.get_fences().size() == 1, "a fence")
	await look(line, yaw + 20.0, 25.0, 11.0)
	var n := 0
	for species: String in ["ivy", "rose", "clematis", "honeysuckle", "wisteria"]:
		await act(StringName("prop_pick:climber_pick:" + species))
		if ToolService.get_active_tool() != climb or climb.species != StringName(species):
			print("INFO no species ", species)
			continue
		var before := money()
		move_to(px(line + side * (-6.0 + n * 3.0), 0.5))
		await frames(20)
		if n == 1:
			await shot("climber_ghost")
		await click(px(line + side * (-6.0 + n * 3.0), 0.5))
		await settle()
		print("INFO %s: %d plants, paid %d" % [species, store.get_plants().size(), before - money()])
		n += 1
	check(store.get_plants().size() == n and n >= 4, "climbers planted with the mouse")
	await shot("climbers")
	# prune
	await act(&"climber_prune")
	var was := store.get_plants()
	await drag([line - side * 6.0, line - side * 5.0], 0.6)
	await settle()
	check(store.get_plants() != was, "pruned with a drag")
	await shot("pruned")
	await key(KEY_Z, true)
	await settle()
	check(store.get_plants() == was, "one undo brings it back")
	# fence gone and back
	ToolService.deactivate()
	var fence: StringName = fences.get_fences()[0]["id"]
	CommandStack.commit(fences.remove_fence(fence))
	await settle()
	check(view.lost_plants().size() == n and view.find_children("*", "MultiMeshInstance3D", true, false).is_empty(), "no fence: all wait, none is drawn")
	await key(KEY_Z, true)
	await settle()
	check(view.lost_plants().is_empty(), "the fence is back and so are they")
	var pieces := view.find_children("*", "MultiMeshInstance3D", true, false).size()
	# reload
	var saved := store.get_plants()
	var paint := cover()
	check(SaveService.save_slot(&"garden") == OK, "saved")
	check(SaveService.load_slot(&"garden") == OK, "loaded")
	await frames(60)
	view = ServiceLocator.get_service(&"climber_view")
	store = ServiceLocator.get_service(&"climbers")
	await settle()
	check(store.get_plants() == saved and cover() == paint, "all of it after a reload")
	check(view.find_children("*", "MultiMeshInstance3D", true, false).size() == pieces, "drawn as before: %d" % pieces)
	await look(line, yaw + 20.0, 25.0, 11.0)
	await shot("reloaded")
	# a click on a plant on the open map must not open anything strange; a click on the house opens the builder
	print("RESULT faults %d" % faults)
