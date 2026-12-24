extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM7.3 in the window: the builder's Exterior entries and the card of a porch and a
## balcony, worked with the mouse against the real session. The platforms are put
## down by action: dragging them out waits for BM7.1. Args: UI scale.

var percent := 100
var hud: BlockBuilderHud
var session: BlockSession


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var lot := lots()[2]
	var house := build_on(lot, cottage())
	check(house != null, "a house stands")
	if house == null:
		return
	lane.open_builder(lane.registry.get_instance(house.id), lot.id)
	await frames(90)
	hud = BlockBuilderHud.find_registered()
	session = hud._session
	session.select_mass(1)
	await frames(20)
	var panel: Node = hud.find_child("AttachPanel", true, false)
	var entries: Node = hud.find_child("AttachEntries", true, false)

	await press(hud._tabs[&"exterior"][0], "Exterior tab")
	await press(entries.type_buttons[&"porch"], "Porch")
	await hover(entries.preset_buttons[&"porch_covered"])
	await shot("entries_%d" % percent)
	await press(entries.preset_buttons[&"porch_covered"], "Covered porch")
	check(session.tool == &"attach" and session.attachment_tool == &"porch_covered", "the tool is armed")
	key(KEY_ESCAPE)
	await frames(10)
	print("INFO tool after Esc ", session.tool)

	check(session.request_action(&"add_attachment", {"preset": &"porch_covered"}), "a porch is put down")
	await frames(30)
	var porch := session.selected_attachment
	check(panel.visible, "its card is up")
	await shot("porch_shape_%d" % percent)
	var price: String = panel.price.text
	var depth: HSlider = panel.rows["depth_m"]["control"]
	var before := float(prop("depth_m"))
	await click(depth.get_global_rect().position + Vector2(depth.size.x * 0.45, depth.size.y * 0.5))
	await frames(20)
	check(float(prop("depth_m")) != before, "depth by mouse %s -> %s" % [before, prop("depth_m")])
	check(panel.price.text != price, "price follows: %s -> %s" % [price, panel.price.text])
	await press(hud._undo, "Undo")
	check(is_equal_approx(float(prop("depth_m")), before), "one undo step")
	await reselect(porch)

	await press(panel.tabs["frame"][0], "Frame")
	await shot("porch_frame_%d" % percent)
	await press(panel.tabs["access"][0], "Access")
	await shot("porch_access_%d" % percent)
	await press(panel.tabs["finish"][0], "Finish")
	await press(panel.finish.rows["post"]["head"], "Posts")
	await seen(panel.finish.find_child("material_bx_board_painted", true, false))
	await press(panel.finish.find_child("material_bx_board_painted", true, false), "painted posts")
	var tint: Control = panel.finish.find_child("tint_paint_blue", true, false)
	await seen(tint)
	var floor_was := finish("floor")
	await hover(tint)
	check(finish("post").split(":").size() < 3, "hover changes nothing")
	await shot("hover_tint_%d" % percent)
	await press(panel.finish.find_child("tint_paint_blue", true, false), "blue")
	check(finish("post").contains(":"), "posts painted: %s" % finish("post"))
	await press(panel.finish.rows["rail"]["head"], "Rail")
	await press(panel.finish.find_child("material_bx_metal_painted", true, false), "metal rail")
	check(finish("rail") == "bx_metal_painted", "rails metal")
	check(finish("floor") == floor_was, "the floor keeps its finish")
	await shot("porch_finish_%d" % percent)
	await press(panel.finish.copy_button, "Copy finish")

	check(session.request_action(&"add_attachment", {"preset": &"porch_open"}), "a second porch")
	await frames(30)
	var second := session.selected_attachment
	await press(panel.tabs["finish"][0], "Finish")
	await press(panel.finish.paste_button, "Paste finish")
	check(finish("rail") == "bx_metal_painted", "pasted")
	await press(hud._undo, "Undo")
	await reselect(second)
	check(finish("rail") != "bx_metal_painted", "paste undone in one step")
	await reselect(porch)
	await press(panel.tabs["finish"][0], "Finish")
	await press(panel.finish.all_button, "Apply to all porches")
	await reselect(second)
	check(finish("rail") == "bx_metal_painted", "all porches alike")
	await press(panel.tabs["finish"][0], "Finish")
	await press(panel.finish.reset_button, "Reset finish")
	check(finish("rail") != "bx_metal_painted", "reset")

	check(session.request_action(&"add_attachment", {"preset": &"balcony_plain"}), "a balcony")
	await frames(30)
	await press(panel.tabs["frame"][0], "Frame")
	var infill: OptionButton = panel.rows["rail_infill"]["control"]
	await seen(infill)
	await pick(infill, "Glass", "infill_menu_%d" % percent)
	check(str(prop("rail_infill")) == "glass", "glass infill: %s" % prop("rail_infill"))
	await press(panel.tabs["finish"][0], "Finish")
	await press(panel.finish.rows["floor"]["head"], "Floor")
	await press(panel.finish.find_child("material_bx_deck_concrete", true, false), "concrete floor")
	check(finish("floor") == "bx_deck_concrete", "concrete balcony: %s" % finish("floor"))
	await shot("balcony_%d" % percent)
	print("INFO balcony issues ", session.get_snapshot()["attachment"].get("issues"))
	await press(panel.find_child("remove", true, false), "Remove")
	check(not panel.visible, "removed")
	session.select_mass(1)
	await frames(10)
	await press(hud._tabs[&"exterior"][0], "Exterior tab")
	await shot("built_%d" % percent)


func prop(id: String) -> Variant:
	for row: Dictionary in session.get_snapshot()["attachment"].get("properties", []):
		if row["id"] == id:
			return row["value"]
	return null


func finish(slot_id: String) -> String:
	for slot: Dictionary in session.get_snapshot()["attachment"].get("slots", []):
		if String(slot["id"]) == slot_id:
			return String(slot["value"])
	return ""


func reselect(id: int) -> void:
	session.select_attachment(id)
	await frames(15)


## Scroll the card or panel until the control is in sight.
func seen(control: Control) -> void:
	var node: Node = control.get_parent() if control != null else null
	while node != null and not node is ScrollContainer:
		node = node.get_parent()
	if node != null:
		(node as ScrollContainer).ensure_control_visible(control)
		await frames(5)


func press(control: Control, what: String) -> void:
	check(control != null and control.is_visible_in_tree(), "%s is there" % what)
	if control == null or not control.is_visible_in_tree():
		return
	await seen(control)
	await click(control.get_global_rect().get_center())
	await frames(15)


func hover(control: Control) -> void:
	move_to(control.get_global_rect().get_center())
	await frames(40)


## Press on the drop-down, drag to the row and let go. Near the bottom of the screen
## the list opens over its own button, where a quick click would take the row under it.
func pick(menu: OptionButton, label: String, shot_name: String) -> void:
	var from := menu.get_global_rect().get_center()
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	await frames(15)
	var popup := menu.get_popup()
	await shot(shot_name)
	for i in popup.item_count:
		if popup.get_item_text(i) != label:
			continue
		var row := popup.size.y / float(popup.item_count)
		var at := Vector2(popup.position) + Vector2(popup.size.x * 0.5, row * (i + 0.5))
		print("INFO popup ", popup.visible, " at ", popup.position, " ", popup.size, " button ", menu.get_global_rect())
		move_to(at, MOUSE_BUTTON_MASK_LEFT)
		await frames(5)
		button(at, MOUSE_BUTTON_LEFT, false)
		await frames(15)
		return
	check(false, "no row %s" % label)
