extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/round.gd"
## The pictures of designs: Templates in the builder and My designs in the Build menu. Run with a
## user folder that has a decorated design. thumbs.gd <UI scale>


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	var lot := lots()[2]
	home_id = build_on(lot, BlockPlan.from_blueprint(BlueprintLibrary.list_user()[0])).id
	open(lot.id)
	await frames(90)
	await press_button("Templates")
	await frames(150)
	await shot("thumbs_templates_%d" % percent)
	for scroll: ScrollContainer in hud.find_children("*", "ScrollContainer", true, false):
		if scroll.is_visible_in_tree():
			scroll.scroll_vertical = 100000
	await frames(60)
	await shot("thumbs_templates_end_%d" % percent)
	key(KEY_ESCAPE)
	await frames(20)
	await leave()
	for word: String in ["Build", "My designs"]:
		for b: Button in get_tree().root.find_children("*", "Button", true, false):
			var says: bool = b.text == word or b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == word)
			if b.is_visible_in_tree() and says:
				await click(b.get_global_rect().get_center())
				break
		await frames(60)
	await frames(90)
	await shot("thumbs_mine_%d" % percent)
