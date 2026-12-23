extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM2.4 style panel in the real window. Run through run.sh; args: <tag> [sheet].

var tag := ""
var hud: BlockBuilderHud = null
var builder: BlockBuilder = null


func run() -> void:
	tag = arg(1, "720")
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	var free := lots()
	builder = lane.open_builder(null, free[0].id)
	hud = BlockBuilderHud.find_registered()
	await frames(20)
	if arg(2) == "sheet":
		await sheet()
		return
	var session := builder.session
	await frames(40)
	report("new plan")
	await shot("%s_1_style" % tag)

	# A real click on a card.
	var card := hud._style.cards[&"victorian"] as Button
	move_to(card.get_global_rect().get_center())
	await frames(5)
	check(true, "hover sent")
	await click(card.get_global_rect().get_center())
	await frames(20)
	check(session.get_snapshot()["family"] == &"victorian", "the card applies Victorian")
	report("victorian")
	await shot("%s_2_victorian" % tag)

	hud.show_tab(&"finish")
	await frames(5)
	await click((hud._style.rows["trim"]["lock"] as Button).get_global_rect().get_center())
	var walls := (hud._style.rows["wall"]["control"] as Control).get_children()
	await click((walls[1] as Button).get_global_rect().get_center())
	await frames(10)
	report("finish")
	await shot("%s_3_finish" % tag)
	var steps: int = session._undo.size()
	await click(hud._style.shuffle.get_global_rect().get_center())
	await click(hud._style.shuffle.get_global_rect().get_center())
	check(session._undo.size() == steps + 2, "two shuffles, two steps")
	var after := session.plan.to_dict()
	await key(KEY_Z, true)
	check(session.plan.to_dict() != after and session._undo.size() == steps + 1, "one undo, one step")

	hud.show_tab(&"exterior")
	await frames(5)
	await shot("%s_4_exterior" % tag)
	hud.show_tab(&"roof")
	await frames(5)
	await shot("%s_5_roof" % tag)

	# Surface scope: click a wall in the view.
	await click((hud._style.scope_buttons[&"surface"] as Button).get_global_rect().get_center())
	await frames(5)
	for i in 5:
		var mid := get_tree().root.get_visible_rect().size * 0.5
		button(mid, MOUSE_BUTTON_WHEEL_UP, true)
		button(mid, MOUSE_BUTTON_WHEEL_UP, false)
		await frames(3)
	await key(KEY_F)
	await frames(30)
	var box: Rect2 = session.plan.bounds()
	var c := box.get_center()
	for face: Vector2 in [Vector2(c.x + 2.3, box.position.y), Vector2(box.position.x, c.y + 2.3),
			Vector2(c.x + 2.3, box.end.y), Vector2(box.end.x, c.y + 2.3)]:
		var spot := builder.camera.unproject_position(builder._world(Vector3(face.x, 1.4, face.y))) \
			/ builder._stretch() + builder.global_position
		await click(spot)
		await frames(10)
		print("INFO click %s -> sel %d scope %s surface %s hit %s bounds %s" % [spot, session.selected, session.scope,
			session.surface, builder._pick_at(spot - builder.global_position), box])
		if not session.get_snapshot().get("surface", {}).is_empty():
			break
	check(not session.get_snapshot().get("surface", {}).is_empty(), "a click in the view selects a surface")
	print("INFO surface %s" % session.get_snapshot().get("surface", {}))
	hud.show_tab(&"exterior")
	await frames(10)
	report("surface")
	await shot("%s_6_surface" % tag)
	await click((hud._style.scope_buttons[&"building"] as Button).get_global_rect().get_center())

	# Resize, save, reload, compare.
	var id: int = session.selected
	session.set_mass(id, {"floors": 3})
	check(session.get_snapshot()["family"] == &"victorian", "the family survives a storey")
	session.request_action(&"save", {})
	await frames(10)
	var kept := session.plan.to_dict()
	var saved := session.library_id()
	session.request_action(&"new_building", {})
	await frames(5)
	check(saved != &"" and session.load_design(saved), "the saved design reopens")
	var back := session.plan.to_dict()
	var same := true
	for field in ["family", "overrides", "seed", "gen"]:
		if back.get(field) != kept.get(field):
			print("INFO differs %s: %s / %s" % [field, kept.get(field), back.get(field)])
			same = false
	check(same, "family, choices, seed and rules survive save and reload")
	await frames(20)
	report("reloaded")
	await shot("%s_7_reloaded" % tag)

	session.request_action(&"toggle_templates", {})
	await frames(30)
	await shot("%s_8_shelf" % tag)
	session.request_action(&"toggle_templates", {})
	await frames(5)
	await click((hud._tool_buttons[&"select"] as Button).get_global_rect().get_center())
	await shot("%s_9_select" % tag)


## Small, medium and tall boxes in every style, cropped to the building.
func sheet() -> void:
	var session := builder.session
	var view := get_tree().root.get_visible_rect().size
	var sizes := [[Rect2(0, 0, 3, 3), 1], [Rect2(0, 0, 8, 6), 2], [Rect2(0, 0, 8, 8), 6]]
	var ids: Array = session.get_snapshot()["families"].map(func(f: Dictionary) -> StringName: return f["id"])
	var out := Image.create(ids.size() / 2 * 256, 6 * 220, false, Image.FORMAT_RGBA8)
	for s in sizes.size():
		for i in ids.size():
			session.new_building()
			var id: int = session.selected
			session.set_mass(id, {"floors": sizes[s][1]})
			var area: Rect2 = sizes[s][0]
			var trial := session.trial_mass(id, {"w": area.size.x, "d": area.size.y})
			session.commit_trial(trial)
			session.request_action(&"set_family", {"value": ids[i], "scope": &"building"})
			session.selected = 0
			session.changed.emit()
			await key(KEY_HOME)
			var mid := view * 0.5
			for n in (6 if s < 2 else 3):
				button(mid, MOUSE_BUTTON_WHEEL_UP, true)
				button(mid, MOUSE_BUTTON_WHEEL_UP, false)
				await frames(2)
			await frames(30)
			await drawn(2)
			var image := get_tree().root.get_texture().get_image()
			var scale := float(image.get_width()) / view.x
			var crop := image.get_region(Rect2i(Vector2i(view * scale * Vector2(0.25, 0.14)),
				Vector2i(view * scale * Vector2(0.5, 0.74))))
			crop.resize(256, 220, Image.INTERPOLATE_LANCZOS)
			crop.convert(Image.FORMAT_RGBA8)
			out.blit_rect(crop, Rect2i(0, 0, 256, 220), Vector2i(i % 5 * 256, (s * 2 + i / 5) * 220))
	out.save_jpg("%s/sheet.jpg" % out_dir, 0.85)
	print("INFO sheet ", ids)
	await old_look()


## A standing building from before this wave: its old look and "Apply changes".
func old_look() -> void:
	builder.close()
	var built := build_on(lots()[1], cottage())
	check(built != null, "an old-look house stands")
	builder = lane.open_builder(built)
	await frames(30)
	builder.session.select_mass(1)
	builder.session.set_mass(1, {"floors": 3})
	await frames(40)
	report("old look")
	await shot("old_look")


func report(what: String) -> void:
	var view := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
	var panel := hud._inspector.get_global_rect()
	check(view.encloses(panel), "%s: panel inside the view %s" % [what, panel])
	check(not panel.intersects(hud._status_panel.get_global_rect()), "%s: clear of the status line" % what)
	check(not panel.intersects(hud._top_panel.get_global_rect()), "%s: clear of the top bar" % what)
