extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/real.gd"
## D2 with the mouse: a café with a table of the player's and a locked pot; a path drawn along its
## front and one up to it; undone, redone, bulldozed. What is said, what steps aside, what stays.

var said: Array = []
var _session: BlockSession


func picture() -> Dictionary:
	var out := {}
	for one: Dictionary in shown_items():
		var key := "%s %.2f %.2f" % [one["item"], one["at"].x, one["at"].y]
		out[key] = one
	return out


func said_now() -> String:
	var texts := []
	for l: Label in get_tree().root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and "path" in l.text.to_lower() and l.text.length() > 25:
			texts.append(l.text)
	return str(texts)


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	camera = main.get_node("%RTSCamera3D")
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	tool = main.find_children("*", "FenceTool", true, false)[0]
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: said.append(n.get("text")))
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var paths: PathTool = main.find_children("*", "PathTool", true, false)[0]
	var lot := lots()[7]
	# One of the player's tables, and a pot locked where the player saw it, as the card's Lock does.
	var one := BlockSession.new()
	one.plan = styled(KINDS[0])
	one.selected = 1
	one.request_action(&"add_detail", {"item": "table_round"})
	var own := one.plan.detail_rows.size()
	for e in one.plan.details():
		if e["id"] is String and e["item"] == "pot_tall":
			one.select_detail(e["id"])
			one.request_action(&"lock_detail")
			break
	print("INFO rows ", one.plan.detail_rows)
	check(own == 1 and one.plan.detail_rows.size() == 2, "a table of the player's, a locked pot")
	var house := build_on(lot, one.plan)
	house.transform.origin -= Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * 3.0
	lane.registry._sync_bake()
	await frames(120)
	await settled()
	var at := World.place(house.transform, house.blueprint.footprint_centroid())
	var mine := {}
	for row: Dictionary in lane.registry._details.get_details(house.id):
		if not row["id"] is String:
			var c: Vector3 = at * (row["box"] as AABB).get_center()
			mine[row["item"]] = Vector2(c.x, c.z)
	print("INFO the player's ", mine)
	var before := picture()
	for turn in 2:
		said.clear()
		# Straight over both of the player's things, then up to the wall between two windows.
		var a: Vector2 = mine.values()[0]
		var ends := [Vector3(-1.0, 0, -0.9), Vector3(13.0, 0, -0.9)] if turn == 0 else [Vector3(3.0, 0, -4.5), Vector3(3.0, 0, -0.5)]
		var line := ends.map(func(p: Vector3) -> Vector2: return Vector2((at * p).x, (at * p).z))
		camera.set_process(true)
		camera.set_physics_process(true)
		await look((line[0] + line[1]) * 0.5, 0.0 if lot.frontage_dir.y > 0 else 180.0, 50.0, 20.0)
		await act(&"path_pick:brick")
		paths.set_option(&"shape", 0)
		paths.set_option(&"width", 1.3)
		paths.set_option(&"snap", false)
		await drag(line)
		await frames(20)
		await shot("way_notice_%d" % turn)
		print("INFO path %d, on screen %s | notices %s" % [turn, said_now(), said])
		ToolService.deactivate()
		await frames(60)
		await settled()
		var after := picture()
		var gone := before.keys().filter(func(k: String) -> bool: return not after.has(k))
		var fresh := after.keys().filter(func(k: String) -> bool: return not before.has(k))
		print("INFO path %d: %d items before, gone %s new %s" % [turn, before.size(), gone, fresh])
		for item: String in mine:
			check(after.values().any(func(o: Dictionary) -> bool: return o["item"] == item and o["at"].distance_to(mine[item]) < 0.4), "path %d: the player's %s is still there" % [turn, item])
		audit("path %d" % turn)
		await see("way_path_%d" % turn, house, lot)
		key(KEY_Z, true)
		await frames(60)
		await settled()
		check(picture().keys() == before.keys() or alike(picture(), before), "path %d undone: all as before" % turn)
		key(KEY_Z, true, true)
		await frames(60)
		await settled()
		check(alike(picture(), after), "path %d redone: the same as drawn first" % turn)
		# Taken away with the bulldozer.
		camera.set_process(true)
		camera.set_physics_process(true)
		await look((line[0] + line[1]) * 0.5, 0.0 if lot.frontage_dir.y > 0 else 180.0, 60.0, 16.0)
		await act(&"tool:demolish")
		if ToolService.get_active_tool() == null or not "what" in ToolService.get_active_tool():
			for b: Button in get_tree().root.find_children("*", "Button", true, false):
				if b.is_visible_in_tree() and b.text == "Bulldoze":
					await click(b.get_global_rect().get_center())
					break
		var there: Vector2 = (line[0] as Vector2).lerp(line[1], 0.04 if turn == 0 else 0.3)
		await click(px(there))
		await frames(30)
		ToolService.deactivate()
		await frames(60)
		await settled()
		var ribbons: Array = ServiceLocator.get_service(&"path_surfaces").get_ribbons(Rect2(there, Vector2.ZERO).grow(0.2))
		check(ribbons.is_empty() and alike(picture(), before), "path %d bulldozed (%d left): all as before" % [turn, ribbons.size()])
	print("RESULT pathway faults %d" % faults)


func alike(a: Dictionary, b: Dictionary) -> bool:
	return a.size() == b.size() and a.keys().all(func(k: String) -> bool: return b.has(k))
