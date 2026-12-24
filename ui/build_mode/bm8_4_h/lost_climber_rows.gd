class_name LostClimberRows
extends Node
## Climbing plants whose fence or wall is gone stay in the save but leave nothing to
## click (BM8.4). While there are any, the Garden drawer counts them, goes to them and
## removes them (one undo step). Reads BM8.2's `climber_view` service.

const SERVICE := &"climber_view"
const SHOW := &"prop_pick:climber_lost_show"
const REMOVE := &"prop_pick:climber_lost_remove"

## Looked up by name so a district without climbers simply shows nothing.
static var _listener: LostClimberRows = null
var _next := 0


static func lost() -> Array:
	var view: Object = ServiceLocator.get_service(SERVICE)
	if view == null or not view.has_method(&"lost_plants"):
		return []
	return view.call(&"lost_plants")


## The drawer rows: two buttons that carry the count, or nothing.
static func rows() -> Array:
	var plants := lost()
	if plants.is_empty():
		return []
	_listen()
	var count := plants.size()
	var said := "%d climber%s lost %s support. %s" % [count, "" if count == 1 else "s",
		"its" if count == 1 else "their", (plants[0] as Dictionary).get("reason", "")]
	return [
		{"kind": &"tile", "id": &"climber_lost_show", "label": "Show %d lost" % count, "icon": &"ti-focus-centered",
			"enabled": true, "action": SHOW, "description": said + " Go to where it grew; press again for the next."},
		{"kind": &"tile", "id": &"climber_lost_remove", "label": "Remove %d lost" % count, "icon": &"ti-trash",
			"enabled": true, "action": REMOVE, "description": said + " Removing is free, and undo brings them back."},
	]


static func _listen() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if is_instance_valid(_listener) or tree == null:
		return
	_listener = LostClimberRows.new()
	_listener.name = "LostClimberRows"
	tree.root.add_child.call_deferred(_listener)
	EventBus.action_requested.connect(_listener._on_action)


func _on_action(action: StringName, _target: Object) -> void:
	if action == SHOW:
		show_next()
	elif action == REMOVE:
		var view: Object = ServiceLocator.get_service(SERVICE)
		if view != null and view.has_method(&"remove_lost"):
			view.call(&"remove_lost")
			_redraw.call_deferred()


## The same framing a notice's "Show me" uses.
func show_next() -> bool:
	var plants := lost()
	var refs := WorldRefs.current
	var camera: Camera3D = refs.camera if refs != null and is_instance_valid(refs) else null
	if plants.is_empty() or camera == null or not camera.has_method(&"frame_position"):
		return false
	camera.call(&"frame_position", (plants[_next % plants.size()] as Dictionary)["at"], 12.0)
	_next += 1
	return true


## The open drawer drops the rows, staying on its category.
func _redraw() -> void:
	var queue: Array[Node] = [get_tree().root]
	while not queue.is_empty():
		var node: Node = queue.pop_back()
		if node is FlyoutDrawer and (node as FlyoutDrawer).is_open():
			var drawer := node as FlyoutDrawer
			var category := drawer.get_active_category_id()
			drawer.set_tree(FlyoutContent.tree_for_mode(&"landscape"))
			drawer.select_tab(category)
			return
		queue.append_array(node.get_children())
