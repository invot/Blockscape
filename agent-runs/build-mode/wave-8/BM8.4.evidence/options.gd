extends "district.gd"
## BM8.4: the Options button of the drawer shows all of its text, with the brush and
## the climber tool. Args: UI scale.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	for node in get_tree().root.find_children("*", "", true, false):
		if node is FlyoutDrawer:
			drawer = node
	for one: Array in [[&"flowers", "mixed"], [&"climber:wisteria", "climber"], [&"terrain_hills", "hills"], [&"", "beside"]]:
		if one[1] == "beside":
			# The brush still armed, another drawer open: the button names it itself.
			await plants_drawer()
			await tile(&"flowers", &"plants")
			drawer.open_with(&"community")
			await frames(20)
		else:
			await plants_drawer()
			await tile(one[0], &"shape" if one[1] == "hills" else &"plants")
		ToolService.set_option(&"radius", 3.0)
		await frames(20)
		var button_node: Button = null
		for node in get_tree().root.find_children("ToolSettings", "Button", true, false):
			button_node = node
		var font := button_node.get_theme_font("font")
		var box := button_node.get_theme_stylebox("normal").get_minimum_size()
		var tall := font.get_multiline_string_size(button_node.text, HORIZONTAL_ALIGNMENT_CENTER, button_node.size.x - box.x,
			button_node.get_theme_font_size("font_size"), -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND)
		print("INFO %s button %s text '%s' needs %s slot %s" % [one[1], button_node.size, button_node.text.replace("\n", " / "), tall, drawer.get_tool_summary_slot()])
		check(tall.y + box.y <= button_node.size.y + 0.5, "%s: all the text fits" % one[1])
		check(button_node.get_global_rect().end.y <= get_tree().root.get_visible_rect().end.y, "%s: on screen" % one[1])
		await shot("o_%s_%d" % [one[1], percent])
