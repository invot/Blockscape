extends "res://agent-runs/build-mode/wave-11/BM11.1.evidence/probe/play.gd"
## Shared helpers for the road-building release closure probes. They drive the real
## game window with pointer and key events through the same helpers as the Wave 11 gate.

func wait_scene(suffix: String, limit: int = 600) -> bool:
	for i in limit:
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path.ends_with(suffix):
			return true
		await get_tree().process_frame
	return false


## A tile of the catalog by its words, tooltip or label (the BM11.6 rule).
func tap(text: String) -> bool:
	for node in tiles():
		# A drop-down shows the current entry as its text; clicking it only opens the list.
		if node is OptionButton:
			continue
		if words(node) == text or (node as Control).tooltip_text.contains(text) or ("_label_text" in node and str(node._label_text).begins_with(text)):
			await click((node as Control).get_global_rect().get_center())
			await frames(12)
			return true
	print("INFO no tile '%s' among %s" % [text, tiles().map(words)])
	return false


## Choose one row of a drop-down with the pointer: press on the field and release on
## the row (BM7.3 rule; near the bottom the list opens over its own button).
func pick_option(menu: OptionButton, label: String) -> bool:
	var index := -1
	for i in menu.item_count:
		if menu.get_item_text(i) == label:
			index = i
			break
	if index < 0:
		return false
	var from := menu.get_global_rect().get_center()
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	await frames(12)
	var popup := menu.get_popup()
	if not popup.visible:
		button(from, MOUSE_BUTTON_LEFT, false)
		return false
	var row := popup.size.y / float(maxi(popup.item_count, 1))
	var at := Vector2(popup.position) + Vector2(popup.size.x * 0.5, row * (index + 0.5))
	move_to(at, MOUSE_BUTTON_MASK_LEFT)
	await frames(4)
	button(at, MOUSE_BUTTON_LEFT, false)
	await frames(12)
	return menu.selected == index


## Open Roads from the Terrain catalog: the tab at 100 %, or the drop-down at narrow widths.
func open_roads() -> bool:
	if GameState.mode != GameState.Mode.LANDSCAPE:
		await mode(GameState.Mode.LANDSCAPE)
		await frames(10)
	if await tap("Roads"):
		return true
	for menu: OptionButton in hud.get_flyout().find_children("*", "OptionButton", true, false):
		if not menu.is_visible_in_tree():
			continue
		for i in menu.item_count:
			if menu.get_item_text(i) == "Roads":
				if await pick_option(menu, "Roads"):
					return true
				menu.select(i)
				menu.item_selected.emit(i)
				await frames(20)
				return true
	print("INFO no Roads entry")
	return false


## The first road type tile; in a narrow drawer it lies behind "More tools".
func tap_type() -> bool:
	for turn in 6:
		for node: Control in hud.get_flyout().find_children("*", "RoadThumbTile", true, false):
			var area := node.get_global_rect()
			var row := node.get_parent()
			while row != null and not row is ScrollContainer:
				row = row.get_parent()
			if node.is_visible_in_tree() and (row == null or (row as Control).get_global_rect().has_point(area.get_center())):
				await click(area.get_center())
				await frames(12)
				return true
		var more := hud.get_flyout().find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool: return b.is_visible_in_tree() and b.tooltip_text == "More tools")
		if more.is_empty():
			break
		await click((more[0] as Control).get_global_rect().get_center())
		await frames(30)
	print("INFO no road type tile")
	return false


func plan_panel() -> Control:
	var found := hud.find_children("*", "RoadPlanHud", true, false)
	return found[0] as Control if not found.is_empty() else null


## Every visible button of the road plan is on screen, not cut and not covered by the flyout.
func check_plan_layout(what: String) -> int:
	var plan := plan_panel()
	if plan == null or not plan.visible:
		check(false, "%s: the road plan panel is on screen" % what)
		return 0
	var screen := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
	var others := hud.get_flyout().find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree())
	var seen := 0
	for one: Button in plan.find_children("*", "Button", true, false):
		if not one.is_visible_in_tree():
			continue
		seen += 1
		var area := one.get_global_rect()
		if not screen.encloses(area):
			check(false, "%s: '%s' is off the screen: %s in %s" % [what, one.text, area, screen])
		for other: Button in others:
			if other != one and not plan.is_ancestor_of(other) and other.get_global_rect().intersects(area.grow(-1)):
				check(false, "%s: '%s' lies over '%s'" % [what, one.text, words(other)])
		if one.get_combined_minimum_size().x > area.size.x + 0.5:
			check(false, "%s: '%s' is cut" % [what, one.text])
	check(seen >= 4, "%s: %d plan buttons looked at" % [what, seen])
	return seen


## Draw a straight street from a to b with real pointer clicks; the caller sets the view.
func draw_street(a: Vector2, b: Vector2) -> bool:
	await go(a, false, 6)
	await tick(a)
	await tick(b)
	return int(ToolService.road_plan_snapshot().get("items", []).size()) > 0


func check_inside(label: String, node: Control) -> void:
	var screen := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
	check(node != null and node.is_visible_in_tree() and screen.encloses(node.get_global_rect()), "%s is on screen" % label)
	if node != null:
		check(node.get_combined_minimum_size().x <= node.get_global_rect().size.x + 0.5, "%s is not cut" % label)
