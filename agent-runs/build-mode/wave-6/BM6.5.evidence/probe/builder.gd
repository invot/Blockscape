extends "gate.gd"
## A linked house in the builder, by clicks: open, one floor more, Apply; Unlock in the
## builder; then its path is moved; everything back and forward. builder.gd

func run() -> void:
	await setup(Rect2(-90, -90, 180, 170), Vector2(26, 34))
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var house := build_on(lot, design("House", [[Rect2(0, 0, 14, 7), 0, 2, {"roof": "gable"}]]))
	GameState.set_mode(GameState.Mode.BUILD)
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	var wall := middle - out * face
	await aim(wall - out * 4.0, 0.0 if out.y < 0 else 180.0, 50.0, 26.0)
	await open_book()
	await act(&"path_pick:brick")
	paths.set_option(&"shape", 1)
	paths.set_option(&"width", 1.3)
	paths.set_option(&"snap", false)
	await pull([wall - out * 7.0 + side * 3.0, wall + side * 3.0 - out * 0.05])
	await book("path", shown)
	ToolService.deactivate()
	var before: Array = homes_links.get_links(house.id)
	print("INFO linked ", brief(before))
	await click(px(middle, 3.0))
	await frames(20)
	check(await hit("Edit Shell in Builder"), "Edit Shell in Builder")
	await frames(60)
	var builder: BlockBuilder = lane.get_builder()
	check(builder != null and builder.session.mode == &"edit", "the builder is open on the house")
	print("INFO rows in the builder ", brief(builder.session.link_rows()))
	check(builder.session.link_rows().size() == before.size(), "the builder shows the same link")
	await shot("builder_open")
	check(await hit("Lock"), "Lock in the builder")
	await frames(10)
	print("INFO locked in the draft ", brief(builder.session.link_rows()))
	check(await hit("+") or builder.session.request_action(&"add_floor"), "one floor more")
	await frames(20)
	await shot("builder_locked")
	check(await hit("Apply changes"), "Apply changes")
	await frames(60)
	print("INFO applied ", _last_notice)
	await shot("builder_applied")
	builder.session.request_action(&"close")
	await frames(40)
	await book("applied from the builder")
	var rows: Array = homes_links.get_links(house.id)
	print("INFO after Apply ", brief(rows))
	check(rows.size() == 1 and str(rows[0]["state"]) == "locked", "the lock is on the standing house")
	await aim(wall - out * 4.0, 0.0 if out.y < 0 else 180.0, 50.0, 26.0)
	SelectionService.clear_selection()
	await act(&"erase_pick:paths")
	await click(px(wall - out * 5.0 + side * 3.0))
	await book("path erased", 0)
	print("INFO without the path ", brief(homes_links.get_links(house.id)))
	ToolService.deactivate()
	await travel()
	print("RESULT builder done")


func hit(text: String) -> bool:
	for node in get_tree().root.find_children("*", "BaseButton", true, false):
		if (node as Control).is_visible_in_tree() and not (node as BaseButton).disabled and words(node) == text:
			await click((node as Control).get_global_rect().get_center())
			await frames(10)
			return true
	return false


func words(node: Node) -> String:
	if node is Button and not (node as Button).text.is_empty():
		return (node as Button).text
	for label in node.find_children("*", "Label", true, false):
		if not (label as Label).text.is_empty():
			return (label as Label).text
	return ""
