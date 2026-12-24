extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM8.4 in the district: the climber tiles and mixed planting in the Terrain drawer,
## a rose on a drawn fence, the fence erased, and the lost-plant rows. Args: UI scale.

var percent := 100
var drawer: FlyoutDrawer


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	for node in get_tree().root.find_children("*", "", true, false):
		if node is FlyoutDrawer:
			drawer = node
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	camera.set_view(Vector3(0, TerrainService.get_height_at(0, 60), 60), 16.0, 40.0, 30.0)
	await plants_drawer()
	await shot("d_drawer_%d" % percent)
	await tile(&"fence:picket", &"fences")
	var a := Vector3(-4, TerrainService.get_height_at(-4, 60), 60)
	var b := Vector3(4, TerrainService.get_height_at(4, 60), 60)
	drawer.close()
	await frames(30)
	var from := to_screen(a)
	var to := to_screen(b)
	move_to(from)
	await frames(5)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in 10:
		move_to(from.lerp(to, (i + 1) / 10.0), MOUSE_BUTTON_MASK_LEFT)
		await frames(2)
	button(to, MOUSE_BUTTON_LEFT, false)
	await frames(30)
	await plants_drawer()
	await tile(&"climber:rose", &"plants")
	check(active_tool() == &"climber", "the climber tool: %s" % active_tool())
	drawer.close()
	await frames(30)
	await click(to_screen(Vector3(-1, a.y + 0.6, 60)))
	await frames(90)
	var view: Object = ServiceLocator.get_service(&"climber_view")
	var store: Object = ServiceLocator.get_service(&"climbers")
	var planted: Array = store.get_plants(Rect2(-50, 20, 100, 100)) if store != null else []
	check(planted.size() == 1, "a rose on the fence: %d" % planted.size())
	await shot("d_rose_%d" % percent)
	check(view.lost_plants().is_empty(), "nothing lost yet")
	ToolService.deactivate()
	await plants_drawer()
	check(find_tile(&"climber_lost_remove") == null, "no row while nothing is lost")
	await tile(&"fence:erase", &"fences")
	drawer.close()
	await frames(30)
	move_to(from)
	await frames(5)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in 24:
		move_to(from.lerp(to, (i + 1) / 24.0), MOUSE_BUTTON_MASK_LEFT)
		await frames(2)
	button(to, MOUSE_BUTTON_LEFT, false)
	await frames(60)
	ToolService.deactivate()
	print("INFO lost ", view.lost_plants())
	check(view.lost_plants().size() == 1, "the rose lost its fence")
	camera.set_view(Vector3(40, 0, 90), 30.0, 45.0, 0.0)
	await plants_drawer()
	await shot("d_lost_%d" % percent)
	await tile(&"climber_lost_show", &"plants")
	await frames(90)
	drawer.close()
	await frames(20)
	await shot("d_shown_%d" % percent)
	await plants_drawer()
	await tile(&"climber_lost_remove", &"plants")
	await frames(30)
	check(view.lost_plants().is_empty(), "removed")
	check(drawer.is_open() and drawer.get_active_category_id() == &"plants" and find_tile(&"climber_lost_remove") == null, "the row goes, the drawer stays")
	await shot("d_removed_%d" % percent)
	CommandStack.undo()
	await frames(30)
	check(view.lost_plants().size() == 1, "undo brings it back")
	await plants_drawer()
	await tile(&"flowers", &"plants")
	check(active_tool() == &"terrain_brush", "mixed planting arms the brush")
	await shot("d_mixed_%d" % percent)


func plants_drawer() -> void:
	drawer.open_with(&"landscape")
	await frames(20)
	drawer.select_tab(&"plants")
	await frames(20)


## Scrolls the tile into view and clicks it.
func tile(id: StringName, category: StringName) -> void:
	if not drawer.is_open():
		drawer.open_with(&"landscape")
		await frames(20)
	drawer.select_tab(category)
	await frames(15)
	var node := find_tile(id)
	check(node != null, "tile %s" % id)
	if node == null:
		return
	var parent := node.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent != null:
		(parent as ScrollContainer).ensure_control_visible(node)
	await frames(10)
	await click(node.get_global_rect().get_center())
	await frames(20)


func find_tile(id: StringName) -> ToolTile:
	var queue: Array[Node] = [drawer]
	while not queue.is_empty():
		var node: Node = queue.pop_back()
		if node is ToolTile and (node as ToolTile).id == id and not node.is_queued_for_deletion():
			return node
		queue.append_array(node.get_children())
	return null


func active_tool() -> StringName:
	var tool := ToolService.get_active_tool()
	return tool.tool_id if tool != null else &""
