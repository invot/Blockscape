extends "gate.gd"
## The drawer, the eraser and Ctrl+Z with real clicks. ui.gd <percent>

func run() -> void:
	await setup(Rect2(-90, -90, 180, 170), Vector2(26, 34))
	hud.get_settings().set_ui_scale(int(arg(1, "100")))
	await frames(30)
	print("INFO window focus ", get_window().has_focus())
	# Build, Fences, Picket by clicks only.
	for button_node in hud.get_mode_switcher().find_children("*", "BaseButton", true, false):
		if "mode" in button_node and button_node.mode == GameState.Mode.BUILD:
			await click((button_node as Control).get_global_rect().get_center())
	await frames(30)
	check(GameState.mode == GameState.Mode.BUILD, "Build by click")
	if not await tap("Fences"): # one picker for the sections where the drawer is narrow
		check(await tap("Lot designs"), "the section picker")
		await shot("ui_picker_%s" % arg(1, "100"))
		await key(KEY_DOWN)
		for i in 4:
			if hud.get_flyout().get_active_tab_id() != &"fences":
				await key(KEY_DOWN)
		await key(KEY_ENTER)
		await frames(20)
	print("INFO section ", hud.get_flyout().get_active_tab_id())
	await frames(30)
	await shot("ui_fences_%s" % arg(1, "100"))
	var lit := hud.get_mode_switcher().find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool: return "mode" in b and b.button_pressed).map(func(b: BaseButton) -> int: return b.mode)
	print("INFO lit ", lit, " build is ", GameState.Mode.BUILD)
	check(lit == [GameState.Mode.BUILD], "Build is lit while its drawer is open")
	print("INFO tiles ", tiles())
	check(await tap("Picket"), "Picket")
	check(ToolService.get_active_tool() == fencer, "the fence tool is on")
	fencer.set_option(&"snap", false)
	await aim(Vector2(0, 118), 0.0, 60.0, 40.0)
	await open_book()
	await pull([Vector2(-14, 118), Vector2(14, 118)])
	await book("a fence of 28 m", shown)
	var id: StringName = fences.get_fences()[-1]["id"]
	# The eraser, dragged along the fence in few and in many steps.
	for each: int in [1, 2, 4, 8, 30]:
		await act(&"erase_pick:fences")
		await pull([Vector2(-13.5, 118), Vector2(13.5, 118)], 0.4, "", each)
		await calm()
		var gone := 0.0
		for row: Dictionary in fences.get_links(id):
			gone += float(row["width_m"])
		print("INFO erased in %d moves: %.1f m of 28, %d step(s), fence there %s" % [each, gone if fences.has_fence(id) else 28.0, CommandStack.get_undo_count() - 1, fences.has_fence(id)])
		check(CommandStack.get_undo_count() <= 2, "one drag is one step")
		ToolService.deactivate()
		if CommandStack.get_undo_count() > 1:
			CommandStack.undo()
		await calm()
		compare(steps[-1], world(), "erased and undone, %d moves" % each)
	# Ctrl+Z: with the tool on, after a click on the drawer, with a card open.
	CommandStack._redo.clear()
	var tries := 0
	var missed := 0
	for how in ["plain", "tool", "drawer", "card", "tile hover", "after release"]:
		for i in 5:
			await act(&"fence_pick:picket")
			fencer.set_option(&"snap", false)
			await pull([Vector2(-10, 122 + i), Vector2(10, 122 + i)])
			match how:
				"plain": ToolService.deactivate()
				"drawer": await tap("Search") if not await tap("Fences") else true
				"card":
					ToolService.deactivate()
					await click(px(Vector2(5, 118), 0.5))
				"tile hover":
					ToolService.deactivate()
					move_to(Vector2(700, get_window().size.y - 40))
			await frames(3)
			var count := CommandStack.get_undo_count()
			await key(KEY_Z, true)
			await frames(6)
			tries += 1
			if CommandStack.get_undo_count() != count - 1:
				missed += 1
				print("INFO Ctrl+Z missed: %s, try %d, focus %s, owner %s, steps %d" % [how, i, get_window().has_focus(), get_viewport().gui_get_focus_owner(), count])
				CommandStack.undo()
			SelectionService.clear_selection()
	print("INFO Ctrl+Z %d tries, %d missed, window focus %s" % [tries, missed, get_window().has_focus()])
	await shot("ui_end_%s" % arg(1, "100"))
	print("RESULT ui done")


func tiles() -> Array:
	var out := []
	for node in hud.get_flyout().find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n is BaseButton or n is ToolTile):
		if (node as Control).is_visible_in_tree():
			out.append(words(node))
	return out


func words(node: Node) -> String:
	if node is Button and not (node as Button).text.is_empty():
		return (node as Button).text
	for label in node.find_children("*", "Label", true, false):
		if not (label as Label).text.is_empty():
			return (label as Label).text
	return ""


func tap(text: String) -> bool:
	for node in hud.get_flyout().find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n is BaseButton or n is ToolTile):
		if (node as Control).is_visible_in_tree() and words(node) == text:
			await click((node as Control).get_global_rect().get_center())
			await frames(10)
			return true
	return false
