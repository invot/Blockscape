extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## D8: the colour of the lawn behind a cut's stone edge against the lawn beside it. Args: 100, fall.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	var fall := float(arg(2, "-0.08"))
	slope(fall, lot)
	await frames(60)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	check(session.request_action(&"add_attachment", {"preset": &"deck_raised"}), "deck")
	var deck := session.selected_attachment
	if fall < 0.05 and fall > -0.05:
		session.request_action(&"set_attachment", {"values": {"depth_m": 6.0, "width_m": 9.0}})
	await frames(20)
	print("INFO ", issues_of(deck), session.site_status)
	for i in 3:
		if rows_of(home_id).is_empty():
			await click(hud._primary.get_global_rect().get_center())
			await frames(50)
	check(rows_of(home_id).size() == 1, "applied")
	await leave()
	var ground: Dictionary = home().blueprint.blocks.get("attachment_ground", {})
	var bank: Array = ground.get("bank", [])
	print("INFO bank cells ", bank.size())
	if bank.is_empty():
		return
	var at := home().transform * Transform3D(Basis.IDENTITY, -Vector3(home().blueprint.footprint_centroid().x, 0, home().blueprint.footprint_centroid().y))
	var seen: Array = []
	for row: Array in bank:
		seen.append(at * Vector3(row[0] + 0.78, (row[2] + row[3] + row[4] + row[5]) * 0.25, row[1] + 0.78))
	var mid := Vector3.ZERO
	for p: Vector3 in seen:
		mid += p / seen.size()
	var beside: Array = []
	for i in 24:
		var p := mid + Vector3(sin(i * TAU / 24), 0, cos(i * TAU / 24)) * 9.0
		p.y = TerrainService.get_height_at(p.x, p.z)
		beside.append(p)
	for hud_node in main.find_children("*", "CanvasLayer", true, false):
		hud_node.visible = false
	var mode_names := {"build": GameState.Mode.BUILD, "plan": GameState.Mode.COMMUNITY, "landscape": GameState.Mode.LANDSCAPE}
	for name: String in mode_names:
		GameState.set_mode(mode_names[name])
		for hud_node in main.find_children("*", "CanvasLayer", true, false):
			hud_node.visible = false
		await frames(20)
		await far_look(mid, atan2(-lot.frontage_dir.x, lot.frontage_dir.y) + 0.6, 12.0, 14.0)
		await drawn()
		var image := get_viewport().get_texture().get_image()
		var camera: Camera3D = main.get_node("%RTSCamera3D")
		var a := mean(image, camera, seen)
		var b := mean(image, camera, beside)
		print("RESULT %s fall %.2f bank %s  beside %s" % [name, fall, a, b])
		check((a[1] as Vector3).distance_to(b[1]) < 12.0, "%s: the bank looks like the lawn (%.0f apart)" % [name, (a[1] as Vector3).distance_to(b[1])])
		await shot("bank_%s_%s" % [arg(2), name])
	print("INFO colors ", TerrainCanvas.biome_colors(GridManager.biome), " splat ", TerrainService.get_canvas().get_splat_at(mid.x, mid.z))


func mean(image: Image, camera: Camera3D, points: Array) -> Array:
	var all := []
	for p: Vector3 in points:
		var on := camera.unproject_position(p) * Vector2(image.get_size()) / camera.get_viewport().get_visible_rect().size
		if Rect2(Vector2.ONE * 8, Vector2(image.get_size()) - Vector2.ONE * 16).has_point(on):
			var sum := Vector3.ZERO
			for i in 81:
				var c := image.get_pixel(int(on.x) + i % 9 - 4, int(on.y) + i / 9 - 4)
				sum += Vector3(c.r8, c.g8, c.b8) / 81.0
			all.append(sum)
	all.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y < b.y)
	return [all.size(), (all[all.size() / 4] as Vector3).round(), (all[all.size() / 2] as Vector3).round(), (all[all.size() * 3 / 4] as Vector3).round()] if not all.is_empty() else []
