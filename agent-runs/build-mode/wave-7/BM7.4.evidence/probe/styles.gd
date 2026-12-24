extends "base.gd"
## The fifteen presets on all ten styles at eye level, one sheet a style; then a district of
## them from the usual heights. styles.gd 100

const FAMILIES: Array[StringName] = [&"cottage", &"suburban", &"craftsman", &"victorian", &"traditional_brick", &"contemporary", &"modern_urban", &"commercial", &"industrial", &"civic"]


func run() -> void:
	percent = 100
	await start_sandbox(true)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var free := lots()
	var lot := free[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	hud.visible = false
	var notes := {}
	for family in (FAMILIES.slice(0, 2) if arg(2) == "short" else FAMILIES):
		var sheet := Image.create(1280, 3 * 170, false, Image.FORMAT_RGB8)
		var n := 0
		for preset: Dictionary in BlockPlan.Platforms.PRESETS:
			var id: StringName = preset["id"]
			var plan := styled([[Rect2(0, 0, 10, 7), 0, 2, {"roof": "flat"} if id == &"deck_roof" else {}]], family)
			session.plan = plan
			session.selected = 1
			session.select_mass(1)
			if not session.request_action(&"add_attachment", {"preset": id}):
				print("INFO %s %s refused: %s" % [family, id, session.get_snapshot().get("message")])
				n += 1
				continue
			var shape := session.plan.platform(session.selected_attachment)
			for note in issues_of(session.selected_attachment):
				notes["%s %s" % [id, note]] = int(notes.get("%s %s" % [id, note], 0)) + 1
			var dir := int(shape["dir"])
			session.select_attachment(0)
			session.select_mass(0)
			await view([0.55, PI * 0.5 + 0.55, PI + 0.55, -PI * 0.5 + 0.55][dir], 0.55 if id == &"deck_roof" else 0.12, 15.0, Vector3(5, 2.6, 3.5))
			await drawn(3)
			var image := get_tree().root.get_texture().get_image()
			image.convert(Image.FORMAT_RGB8)
			var tall := image.get_height()
			image = image.get_region(Rect2i(int(image.get_width() / 2 - tall * 0.75), 0, int(tall * 1.5), tall))
			image.resize(256, 170, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(image, Rect2i(0, 0, 256, 170), Vector2i(n % 5 * 256, n / 5 * 170))
			n += 1
		sheet.save_jpg(OS.get_environment("BM_OUT") + "/s_%s.jpg" % family, 0.85)
		print("INFO sheet ", family)
	print("INFO notes ", notes)
	hud.visible = true
	await leave()
	var i := 0
	for other in lots():
		var plan := styled([[Rect2(0, 0, 10, 7), 0, 2, {}]], FAMILIES[i % 10])
		var draft := session
		draft.plan = plan
		draft.select_mass(1)
		for one: StringName in [[&"porch_covered", &"deck_raised"], [&"porch_wrap", &"balcony_plain"], [&"porch_screened", &"balcony_wide"], [&"porch_open", &"deck_stepped"]][i % 4]:
			draft.request_action(&"add_attachment", {"preset": one})
		if build_on(other, draft.plan.duplicate_plan()) != null:
			i += 1
	print("INFO houses ", i)
	var from := home().transform.origin
	await far_look(from, front + 0.6, 38.0, 22.0)
	await shot("s_district_near")
	await far_look(from, front + 0.6, 90.0, 60.0)
	await shot("s_district_far")
	await far_look(from + Vector3(0, 1.5, 0), front + 0.5, 13.0, 1.0)
	await shot("s_street_eye")
	print("RESULT styles faults %d" % faults)
