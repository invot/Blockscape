extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM11.6: the menus and the world by mouse only.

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
		if words(node) == text or (node as Control).tooltip_text.contains(text) or "_label_text" in node and str(node._label_text).begins_with(text):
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


## The first road type: a picture tile that draws its own name.
func tap_road_type() -> void:
	for node: Control in hud.get_flyout().find_children("*", "RoadThumbTile", true, false):
		if node.is_visible_in_tree():
			await click(node.get_global_rect().get_center())
			await frames(12)
			return
	print("INFO no road type tile")


## A button of the road plan panel, by its words.
func panel(text: String) -> bool:
	for button: Button in hud.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text.begins_with(text) and not button.disabled:
			await click(button.get_global_rect().get_center())
			await frames(8)
			return true
	print("INFO no button ", text)
	return false
