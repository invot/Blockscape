extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/speed.gd"
## stage.gd <tag>: the stand-alone builder: where the raise handle is, dust after a step; then a
## drag past the lot line in the district: what the readout says. Pictures <tag>_*.png in BM_OUT.


func keep(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	image.resize(1280, 720, Image.INTERPOLATE_LANCZOS)
	image.save_jpg(OS.get_environment("BM_OUT").path_join("%s_%s.jpg" % [arg(1), name]), 0.8)


func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	var root := ServiceLocator.get_service(&"building_root") as Node
	if root == null:
		root = lane
	builder = root.open_builder(null, &"", true)
	session = builder.session
	await frames(40)
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(10)
	var bar: Control = builder._hud.get("_top_panel")
	for handle: Dictionary in builder._handles:
		if handle["kind"] in [&"top", &"move"]:
			print("INFO %s handle at %s, bar %s, distance %.1f" % [handle["kind"], at_plan(handle["at"]), bar.get_global_rect(), builder.distance])
	await keep("open")
	session.set_mass(int(session.plan.masses[0]["id"]), {"w": 9.0})
	await frames(12)
	var puffs := builder._viewport.find_child("GroundPuffs", true, false)
	print("INFO dust %s" % [puffs.get("emitted") if puffs != null else "none"])
	await keep("dust")
	builder.close()
	await frames(10)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(20, 30))
	await open_home(styled([[Rect2(0, 0, 10, 8), 0, 2, {}]]), lots())
	for handle: Dictionary in builder._handles:
		if handle["kind"] == &"side" and absf(handle["out"].x) > 0.5:
			var from := at_plan(handle["at"])
			var way := (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from)
			button(from, MOUSE_BUTTON_LEFT, true)
			for i in 12:
				move_to(from + way * i, MOUSE_BUTTON_MASK_LEFT)
				await frames(2)
				if i % 3 == 2:
					print("INFO held %d m: ok %s '%s' site '%s' tick shown %s" % [i, session.gesture.get("ok"), session.gesture.get("reason", ""), session.site_status.get("text", ""), builder._hud.get("_site").visible])
			await keep("past")
			button(from + way * 11, MOUSE_BUTTON_LEFT, false)
			await frames(20)
			print("INFO let go: site '%s'" % session.site_status.get("text", ""))
			break
	await leave()


func open_home(plan: BlockPlan, spots: Array) -> void:
	var lot: ZoneParcel = spots.pop_front()
	home_id = build_on(lot, plan).id
	open(lot.id)
	await frames(60)
	session.select_mass(1)
	await view(0.6, 0.42, 40.0, Vector3(6, 2, 4))
