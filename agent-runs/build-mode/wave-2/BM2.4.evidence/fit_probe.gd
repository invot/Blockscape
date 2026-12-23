extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM2.4 polish: every family name on whole words, and a cue when the list goes on.


func run() -> void:
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	lane.open_builder(null, lots()[0].id)
	var hud := BlockBuilderHud.find_registered()
	for percent: int in [100, 150]:
		for settings in get_tree().root.find_children("*", "GameSettings", true, false):
			settings.set_ui_scale(percent)
		await frames(60)
		var view := get_tree().root.get_visible_rect().size
		var scroll := hud._inspector_scroll.get_global_rect()
		var shown := 0
		for id: StringName in hud._style.cards:
			var card: Button = hud._style.cards[id]
			var font := card.get_theme_font("font")
			var size := card.get_theme_font_size("font_size")
			for word: String in card.text.split(" "):
				var wide := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
				check(wide <= card.size.x - 4.0, "%d%% '%s' %.0f in %.0f" % [percent, word, wide, card.size.x])
			if scroll.grow(0.5).encloses(card.get_global_rect()):
				shown += 1
		print("INFO %d%% canvas %s cards fully shown %d/10 cue %s alpha %.0f panel %s scroll %s" % [percent, view,
			shown, hud._more.visible, hud._more.modulate.a, hud._inspector.get_global_rect(), scroll.size])
		check(shown == 10 or (hud._more.visible and hud._more.modulate.a == 1.0), "%d%% all shown or says more" % percent)
		check(Rect2(Vector2.ZERO, view).encloses(hud._inspector.get_global_rect()), "%d%% panel inside" % percent)
		await shot("fit_%d" % percent)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(100)
