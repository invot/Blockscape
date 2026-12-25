extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM11.7 (from BM11.6): the menus and the world by mouse only.

var hud: HUDRoot
var rig: RTSCamera3D
var net: RoadNetwork
var road: RoadTool
var tag := "before"
var at := Vector2.ZERO ## where the pointer is


func begin() -> void:
	tag = arg(1, "before")
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	rig = main.get_node("%RTSCamera3D")
	net = RoadService.get_network()
	road = main.find_children("*", "RoadTool", true, false)[0]
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text", "")))
	EventBus.toast.connect(func(_l: int, text: String) -> void: print("INFO toast ", text))


func mode(which: int) -> void:
	for node in hud.get_mode_switcher().find_children("*", "BaseButton", true, false):
		if "mode" in node and node.mode == which:
			await click((node as Control).get_global_rect().get_center())
	await frames(25)
	check(GameState.mode == which, "mode %d by click" % which)


func tiles() -> Array:
	return hud.get_flyout().find_children("*", "Control", true, false).filter(func(n: Node) -> bool:
		return (n is BaseButton or n is ToolTile) and (n as Control).is_visible_in_tree())


func words(node: Node) -> String:
	if node is Button and not (node as Button).text.is_empty():
		return (node as Button).text
	for label in node.find_children("*", "Label", true, false):
		if not (label as Label).text.is_empty():
			return (label as Label).text
	return ""


func tap(text: String) -> bool:
	for node in tiles():
		if words(node) == text:
			await click((node as Control).get_global_rect().get_center())
			await frames(12)
			return true
	print("INFO no tile '%s' among %s" % [text, tiles().map(words)])
	return false


func aim(p: Vector2, yaw: float, pitch: float, far: float) -> void:
	rig.set_view(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y), yaw, pitch, far)
	await frames(20)


func px(p: Vector2) -> Vector2:
	return to_screen(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))


func hover(p: Vector2, held := false, shift := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = px(p)
	event.global_position = event.position
	event.relative = event.position - px(at)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	event.shift_pressed = shift
	get_tree().root.push_input(event, true)
	at = p
	await frames(2)


func go(p: Vector2, held := false, steps := 10) -> void:
	var from := at
	for i in steps:
		await hover(from.lerp(p, (i + 1.0) / steps), held)


func press(p: Vector2, down: bool) -> void:
	button(px(p), MOUSE_BUTTON_LEFT, down)


func tick(p: Vector2) -> void:
	await go(p, false, 4)
	press(p, true)
	await frames(1)
	press(p, false)
	await frames(6)


func picture(name: String) -> void:
	await shot("%s_%s" % [tag, name])


## A small district: a planned community with houses, a fence with a gate, props, a tree and a
## road and a footpath outside.
var houses: Array[BuildingInstance] = []
var fences: FenceField
var props: PropField
func town(count := 6) -> void:
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for lot in lots():
		if houses.size() == count:
			break
		var one := build_on(lot, custom(houses.size()))
		if one != null:
			houses.append(one)
	fences = ServiceLocator.get_service(&"fences")
	props = main.find_children("*", "PropField", true, false)[0]
	CommandStack.commit(fences.build_fence(&"picket", 1.0, PackedVector2Array([Vector2(-20, 10), Vector2(10, 10)])))
	fences = ServiceLocator.get_service(&"fences")
	var id: StringName = fences.get_fences()[0]["id"]
	CommandStack.commit(fences.place_gate(id, 20.0, &"gate", 1.2))
	for row: Array in [[&"bench", Vector2(-14, 20)], [&"streetlamp", Vector2(-6, 20)], [&"tree", Vector2(2, 20)], [&"bin", Vector2(8, 20)]]:
		CommandStack.commit(PlacePropCommand.new(props, {"id": Ids.next(&"prop"), "entry_id": row[0], "position": Vector3(row[1].x, TerrainService.get_height_at(row[1].x, row[1].y), row[1].y), "rotation_deg": 0.0, "parcel_id": &""}))
	await frames(40)


## The part of the window round a screen point, unscaled.
func close_up(name: String, middle: Vector2, wide := Vector2(640, 420)) -> void:
	await drawn(3)
	var image := get_tree().root.get_texture().get_image()
	var area := Rect2i(Rect2(middle - wide * 0.5, wide)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	image.get_region(area).save_jpg("%s/%s_%s.jpg" % [out_dir, tag, name], 0.85)
	print("INFO shot ", name)


func strip(tool_id: StringName) -> void:
	var bar: Control = main.find_children("*", "ToolStrip", true, false)[0]
	await click((bar.call("get_tool_button", tool_id) as Control).get_global_rect().get_center())
	await frames(12)
	check(ToolService.get_active_tool() != null and ToolService.get_active_tool().tool_id == tool_id, "%s by click" % tool_id)


## The pointer straight to a pixel, with a step on the way.
func point_px(p: Vector2) -> void:
	move_to(p - Vector2(6, 4))
	await frames(2)
	move_to(p)
	await frames(6)
