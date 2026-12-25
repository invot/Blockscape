extends "play.gd"
## The road plan panel: on screen, no button cut or under another, at the UI scale and window size given;
## and no lane handle is drawn or answers. SIZE=1280x720 ... roadpanel.gd <tag> <UI scale>


func run() -> void:
	await begin()
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(int(arg(2, "100")))
	await frames(20)
	await aim(Vector2(0, 0), 0.0, 60.0, 150.0)
	await mode(GameState.Mode.LANDSCAPE)
	if not await tap("Roads"): # at 150 % the groups are one drop-down
		for menu: OptionButton in hud.get_flyout().find_children("*", "OptionButton", true, false):
			for i in menu.item_count:
				if menu.is_visible_in_tree() and menu.get_item_text(i) == "Roads":
					menu.select(i)
					menu.item_selected.emit(i)
					break
			print("INFO drop-down ", range(menu.item_count).map(func(k: int) -> String: return menu.get_item_text(k)))
		await frames(20)
	await tap_type()
	await panel("Got it")
	await tick(Vector2(-30, 0))
	await tick(Vector2(20, 0))
	button(px(at), MOUSE_BUTTON_RIGHT, true)
	await frames(1)
	button(px(at), MOUSE_BUTTON_RIGHT, false)
	await go(Vector2(0, 0))
	await frames(20)
	await picture("panel_%s_%d" % [arg(2, "100"), get_tree().root.size.x])
	var screen := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
	var plan: Control = hud.find_children("*", "RoadPlanHud", true, false)[0]
	var others := hud.get_flyout().find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree())
	var seen := 0
	for one: Button in plan.find_children("*", "Button", true, false):
		if not one.is_visible_in_tree():
			continue
		seen += 1
		var area := one.get_global_rect()
		if not screen.encloses(area):
			check(false, "'%s' is off the screen: %s in %s" % [one.text, area, screen])
		for other: Button in others:
			if other != one and not plan.is_ancestor_of(other) and other.get_global_rect().intersects(area.grow(-1)):
				check(false, "'%s' lies over '%s'" % [one.text, words(other)])
		if one.get_combined_minimum_size().x > area.size.x + 0.5:
			check(false, "'%s' is cut" % one.text)
	check(seen > 5, "%d buttons looked at" % seen)
	check(RoadLaneInput.shown.is_empty() and not RoadTool.lanes_are_drawn, "no lane handle")
	await key(KEY_ESCAPE)
	await frames(10)
	await key(KEY_ESCAPE)
	await frames(10)
	await picture("question_%s_%d" % [arg(2, "100"), get_tree().root.size.x])
	for one: Button in plan.find_children("Prompt*", "Button", true, false):
		if one.is_visible_in_tree() and one.has_focus():
			var ink := one.get_theme_color("font_focus_color")
			check(ink.get_luminance() < 0.5 or one.theme_type_variation == &"PrimaryButton", "the focused '%s' can be read (%s)" % [one.text, ink])
			var middle := one.get_global_rect().get_center()
			var shot_at := middle * Vector2(get_tree().root.size) / get_tree().root.get_visible_rect().size
			await close_up("focus_idle", shot_at, Vector2(520, 160))
			await point_px(middle)
			await close_up("focus_hovered", shot_at, Vector2(520, 160))
			button(middle, MOUSE_BUTTON_LEFT, true)
			await frames(4)
			await close_up("focus_pressed", shot_at, Vector2(520, 160))
			button(middle, MOUSE_BUTTON_LEFT, false)
			await frames(10)
			check(not one.is_visible_in_tree() and ToolService.road_plan_snapshot().get("dirty", false), "it keeps the plan and closes the question")


## The first road type; in a narrow drawer it lies behind the arrow "More tools".
func tap_type() -> void:
	for turn in 6:
		for node: Control in hud.get_flyout().find_children("*", "RoadThumbTile", true, false):
			var area := node.get_global_rect()
			var row := node.get_parent()
			while row != null and not row is ScrollContainer:
				row = row.get_parent()
			if node.is_visible_in_tree() and (row == null or (row as Control).get_global_rect().has_point(area.get_center())):
				await click(area.get_center())
				await frames(12)
				return
		var more := hud.get_flyout().find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool: return b.is_visible_in_tree() and b.tooltip_text == "More tools")
		if more.is_empty():
			return
		await click((more[0] as Control).get_global_rect().get_center())
		await frames(30)
