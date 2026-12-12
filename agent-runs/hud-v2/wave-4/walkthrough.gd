extends SceneTree
## HV4.1 windowed walkthrough (docs/hud-v2/prompts/HV4.1.prompt.txt). Boots scenes/Main.tscn
## at the window's size and drives the release walkthrough, saving one screenshot per step:
##   "$(bash scripts/godot.sh)" --path . --resolution 1920x1080 -s res://agent-runs/hud-v2/wave-4/walkthrough.gd
## Catalog items are pressed through the drawer's own handlers; world gestures are mouse
## events pushed into the window (GUI → world viewport → InteractionController → tool).
## The game's autosave is backed up first and restored at the end.

const OUT := "res://agent-runs/hud-v2/wave-4/HV4.1.%s.png"
const AUTOSAVE := "user://saves/autosave.res"
const BACKUP := "user://saves/autosave.hv41-backup.res"

var _root: Control = null
var _had_autosave := false
var _lines: Array[String] = []


func _initialize() -> void:
	_root = (load("res://scenes/Main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_root)
	_run.call_deferred()


func _say(text: String) -> void:
	_lines.append(text)
	print("WALK ", text)


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _auto(name: String) -> Node:
	return root.get_node(name)


func _svc(name: StringName) -> Object:
	return _auto("ServiceLocator").call("get_service", name)


func _hud() -> Control:
	return _root.find_child("HUDRoot", true, false) as Control


func _drawer() -> Object:
	return _hud().call("get_flyout")


func _camera() -> Camera3D:
	return _root.find_child("RTSCamera3D", true, false) as Camera3D


func _session() -> Object:
	return _svc(&"community_planner")


func _planner_hud() -> Object:
	var host: Object = _svc(&"community_planner_hud")
	return host.call("get_hud") if host != null else null


func _shot(name: String) -> void:
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT % name)
	_say("shot %s -> %s (%s)" % [name, path, image.save_png(path)])


func _screen(point: Vector2) -> Vector2:
	var height := 0.0
	var terrain: Object = _auto("TerrainService")
	if terrain != null:
		height = float(terrain.call("get_height_at", point.x, point.y))
	var world_screen := _camera().unproject_position(Vector3(point.x, height, point.y))
	var host := _root.get_node("ViewportHost") as Control
	var viewport := _root.get_node("ViewportHost/WorldViewport") as SubViewport
	var scale := host.size / Vector2(viewport.size) if viewport.size.x > 0 else Vector2.ONE
	return host.global_position + world_screen * scale


## Canvas units (the 1600x900 base the project stretches) to window pixels, which is
## what push_input expects.
func _window(at: Vector2) -> Vector2:
	return root.get_final_transform() * at


func _button(at_canvas: Vector2, pressed: bool) -> void:
	var at := _window(at_canvas)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(event)


func _motion(at_canvas: Vector2, held: bool) -> void:
	var at := _window(at_canvas)
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	root.push_input(event)


func _drag(a: Vector2, b: Vector2, hold_frames: int = 2) -> void:
	var from := _screen(a)
	var to := _screen(b)
	_motion(from, false)
	await _wait(2)
	_button(from, true)
	await _wait(hold_frames)
	for step in range(1, 11):
		_motion(from.lerp(to, step / 10.0), true)
		await _wait(1)
	_button(to, false)
	await _wait(4)


func _click(at: Vector2) -> void:
	await _drag(at, at)


func _frame(center: Vector2, radius: float) -> void:
	_camera().call("frame_position", Vector3(center.x, 0.0, center.y), radius)
	await _wait(40)


func _open_mode(mode: int, name: StringName) -> void:
	_auto("GameState").call("set_mode", mode)
	await _wait(4)
	var drawer: Object = _drawer()
	if not bool(drawer.call("is_open")):
		drawer.call("open_with", name)
	drawer.call("finish_transition")
	await _wait(6)


func _catalog_summary() -> String:
	var parts: Array[String] = []
	for category in _drawer().call("get_catalog_tree"):
		parts.append("%s%s" % [category["label"], "" if bool(category["enabled"]) else " (off: %s)" % category["disabled_reason"]])
	return ", ".join(parts)


func _community_count() -> int:
	var registry: Object = _session().call("get_registry")
	return int(registry.call("count")) if registry != null else -1


func _balance() -> int:
	return int(_auto("EconomyManager").call("get_balance_cents"))


# --- one community: outline, entry, generate, commit ------------------------------

func _plan_community(shape: StringName, a: Vector2, b: Vector2, label: String, entry_at: Vector2) -> void:
	await _open_mode(0, &"community")
	_drawer().call("_on_tile_pressed", StringName("new_" + String(shape)))
	await _wait(8)
	var session := _session()
	_say("%s: planner active=%s step=%s" % [label, session.get("active"), session.call("get_step")])
	await _drag(a, b)
	await _wait(6)
	_say("%s: boundary closed=%s edges=%d" % [label, session.call("is_boundary_closed"), (session.call("get_plan") as Object).get("edges").size()])
	_shot("%s-outline" % label)
	# Access: click the suggested road entry the step offers.
	session.call("request_planner_action", &"select_step", {"step": &"access"})
	await _wait(6)
	var access: Object = null
	for module in session.call("get_modules"):
		if StringName(module.call("get_module_id")) == &"access_edit":
			access = module
	var suggestions: Array = access.call("get_suggestions") if access != null else []
	_say("%s: %d suggested entries" % [label, suggestions.size()])
	if not suggestions.is_empty():
		await _click(suggestions[0]["point"])
	var entries: int = (session.call("get_plan") as Object).get("entries").size()
	if entries == 0:
		var plan_edges: Array = (session.call("get_plan") as Object).get("edges")
		var math: Script = null
		for row in ProjectSettings.get_global_class_list():
			if row["class"] == &"ArcEdgeMath":
				math = load(row["path"])
		if math != null:
			entry_at = math.call("param_to_point", plan_edges.map(func(e: Object) -> Dictionary: return e.call("to_dict")), 0, 0.5)
		_say("%s: outline starts %s" % [label, plan_edges.map(func(e: Object) -> Vector2: return e.get("start"))])
		_say("%s: no suggestion here; clicking the outline at %s to add a road entry" % [label, entry_at])
		var active_tool: Object = _auto("ToolService").call("get_active_tool")
		_say("%s: active tool=%s, screen point %s, hovered=%s" % [label, active_tool.get("tool_id") if active_tool != null else "none", _screen(entry_at), root.gui_get_hovered_control()])
		await _click(entry_at)
		entries = (session.call("get_plan") as Object).get("entries").size()
		_say("%s: access refusal='%s' session refusal='%s'" % [label, access.call("get_last_refusal") if access != null else "-", session.call("get_last_refusal")])
	_say("%s: entries=%d" % [label, entries])
	session.call("request_planner_action", &"select_step", {"step": &"streets"})
	await _wait(12)
	_shot("%s-generated" % label)
	session.call("request_planner_action", &"select_step", {"step": &"review"})
	await _wait(12)
	var planner := _planner_hud()
	var card: Object = planner.call("get_review_card")
	_say("%s: review total=%s blocking=%d groups=%d" % [label, card.call("get_total_text"), card.call("get_blocking_count"), card.call("get_group_count")])
	_shot("%s-review" % label)
	for index in int(card.call("get_group_count")):
		(card.call("get_group_check", index) as CheckBox).button_pressed = true
	var before := _balance()
	(card.call("get_commit_button") as Button).pressed.emit()
	await _wait(8)
	if bool(planner.call("is_modal_open")):
		var confirm := planner.call("get_modal_confirm_button") as Button
		_say("%s: confirm enabled=%s" % [label, not confirm.disabled])
		confirm.pressed.emit()
		await _wait(20)
	_say("%s: communities=%d charged=%d refusal='%s'" % [label, _community_count(), before - _balance(), session.call("get_last_commit_refusal")])
	await _wait(10)
	_shot("%s-committed" % label)


# --- the walkthrough ---------------------------------------------------------------

func _run() -> void:
	_had_autosave = FileAccess.file_exists(AUTOSAVE)
	if _had_autosave:
		_say("autosave backup: %s" % DirAccess.copy_absolute(ProjectSettings.globalize_path(AUTOSAVE), ProjectSettings.globalize_path(BACKUP)))
	await _wait(20)
	# The real cursor is wherever the user left it; edge panning would drift the camera
	# under the scripted gestures, so the probe switches it off (the settings toggle).
	_camera().set("edge_pan_enabled", false)
	_auto("EventBus").connect("toast", func(severity: int, message: String) -> void: _say("toast[%d] %s" % [severity, message]))
	_say("window %s" % root.size)
	var host := _root.get_node("ViewportHost") as SubViewportContainer
	var viewport := _root.get_node("ViewportHost/WorldViewport") as SubViewport
	_say("host pos %s size %s stretch %s shrink %s; world viewport %s; camera viewport %s current=%s" % [host.global_position, host.size, host.stretch, host.stretch_shrink, viewport.size, _camera().get_viewport(), _camera().current])
	var controller := _root.find_child("InteractionController", true, false)
	for probe in [Vector2(0, 0), Vector2(-60, -40)]:
		var screen := _screen(probe)
		var hit: Dictionary = controller.call("_ground_hit", screen - host.global_position) if controller != null else {}
		_say("probe %s -> screen %s -> controller hit %s" % [probe, screen, hit.get("position")])

	# 1. New sandbox: only Community > Plan is live.
	await _open_mode(0, &"community")
	_say("1 sandbox: communities=%d balance=%d catalog: %s" % [_community_count(), _balance(), _catalog_summary()])
	await _open_mode(1, &"build")
	_say("1 sandbox: build catalog: %s" % _catalog_summary())
	_shot("01-sandbox-build-gated")
	await _open_mode(0, &"community")
	_shot("01-sandbox-community")

	# 2. Plan > New > Rectangle, accept an entry, generate, commit.
	await _frame(Vector2(40, 0), 140.0)
	await _plan_community(&"rectangle", Vector2(-60, -40), Vector2(40, 40), "02-rectangle", Vector2(-60, 0))

	# 3. Plan > New > Circle beside it, snapped to its east edge.
	await _plan_community(&"circle", Vector2(85, 0), Vector2(130, 0), "03-circle", Vector2(85, 45))
	var registry: Object = _session().call("get_registry")
	if registry != null:
		var plans: Array = registry.call("get_communities")
		for plan in plans:
			var xs: Array[float] = []
			for edge in plan.get("edges"):
				xs.append(edge.get("start").x)
			_say("3 community %s: %d edges, x %.2f..%.2f" % [plan.get("id"), plan.get("edges").size(), xs.min(), xs.max()])

	# 4. Build > Buildings: place one building on a lot.
	await _open_mode(1, &"build")
	_say("4 build catalog: %s" % _catalog_summary())
	var drawer: Object = _drawer()
	drawer.call("select_tab", &"buildings")
	await _wait(4)
	var rows: Array = drawer.call("get_row_ids")
	_say("4 buildings rows: %s" % [rows])
	_shot("04-build-buildings")
	var buildings: Object = _svc(&"buildings")
	var built_before: int = buildings.call("get_all").size() if buildings != null and buildings.has_method("get_all") else -1
	if not rows.is_empty():
		drawer.call("_on_tile_pressed", rows[0])
		await _wait(8)
	var tool: Object = _auto("ToolService").call("get_active_tool")
	_say("4 after pressing %s: active tool=%s" % [rows[0] if not rows.is_empty() else "-", tool.get("tool_id") if tool != null else "none"])
	if tool == null or StringName(tool.get("tool_id")) != &"place_building":
		_say("4 BUG: the Buildings item arms no placement tool; arming BuildingRoot.activate_place_tool(StockBlueprints.default_blueprint())")
		var modal: Object = _hud().call("get_modal_host") if _hud().has_method("get_modal_host") else null
		if modal != null and modal.has_method("close"):
			modal.call("close")
		var building_root := _find_with(_root, "activate_place_tool")
		var blueprint: Object = load("res://systems/building_editor/StockBlueprints.gd").call("default_blueprint")
		_say("4 activate_place_tool=%s" % building_root.call("activate_place_tool", blueprint))
		await _wait(4)
	var parcels: Object = _svc(&"parcels")
	var lots: Array = parcels.call("get_parcels") if parcels != null else []
	_say("4 lots=%d" % lots.size())
	var ordered := lots.duplicate()
	ordered.sort_custom(func(x: Object, y: Object) -> bool: return float(x.call("get_area")) > float(y.call("get_area")))
	var tries := 0
	for lot in ordered:
		if tries >= 8:
			break
		tries += 1
		var centroid: Vector2 = lot.call("get_centroid")
		await _frame(centroid, 40.0)
		_motion(_screen(centroid), false)
		await _wait(6)
		var count_before: int = buildings.call("get_all").size()
		await _click(centroid)
		await _wait(10)
		var place: Object = _auto("ToolService").call("get_active_tool")
		var verdict: Dictionary = place.get("placement") if place != null else {}
		var simple: bool = Geometry2D.triangulate_polygon(lot.call("get_polygon")).size() > 0
		_say("4 try %d: lot %s %.0f m² (%d vertices, triangulates=%s): %s" % [tries, lot.get("id"), float(lot.call("get_area")), (lot.call("get_polygon") as PackedVector2Array).size(), simple, "placed" if buildings.call("get_all").size() > count_before else str(verdict.get("reason", "?"))])
		if buildings.call("get_all").size() > count_before:
			_shot("04-building-placed")
			break
	var built_after: int = buildings.call("get_all").size() if buildings != null and buildings.has_method("get_all") else -1
	_say("4 buildings %d -> %d, balance=%d" % [built_before, built_after, _balance()])
	_auto("ToolService").call("deactivate")
	_shot("04-build-after")

	# 5. Terrain > Roads: link the two communities.
	await _frame(Vector2(40, 0), 140.0)
	await _open_mode(4, &"landscape")
	_say("5 terrain catalog: %s" % _catalog_summary())
	drawer = _drawer()
	drawer.call("select_tab", &"roads")
	await _wait(4)
	var road_rows: Array = drawer.call("get_row_ids")
	_say("5 road rows: %s" % [road_rows])
	if not road_rows.is_empty():
		drawer.call("_on_tile_pressed", road_rows[0])
		await _wait(6)
	tool = _auto("ToolService").call("get_active_tool")
	_say("5 active tool=%s" % [tool.get("tool_id") if tool != null else "none"])
	var roads: Node = _auto("RoadService")
	var segments_before: int = roads.call("get_segments").size()
	var west: Vector2 = Vector2(-1.0e9, 0)
	var east: Vector2 = Vector2(1.0e9, 0)
	for node in roads.call("get_nodes"):
		var p: Vector3 = node.get("position")
		if p.x < 40.0 and p.x > west.x:
			west = Vector2(p.x, p.z)
		if p.x > 60.0 and p.x < east.x:
			east = Vector2(p.x, p.z)
	_say("5 linking node %s to node %s" % [west, east])
	await _drag(west, east, 4)
	await _wait(10)
	_say("5 segments %d -> %d, balance=%d" % [segments_before, roads.call("get_segments").size(), _balance()])
	_auto("ToolService").call("deactivate")
	_shot("05-road-link")

	# 6. Terrain > Shape: raise a hill.
	drawer.call("select_tab", &"shape")
	await _wait(4)
	var shape_rows: Array = drawer.call("get_row_ids")
	if not shape_rows.is_empty():
		drawer.call("_on_tile_pressed", shape_rows[0])
		await _wait(6)
	tool = _auto("ToolService").call("get_active_tool")
	_say("6 active tool=%s" % [tool.get("tool_id") if tool != null else "none"])
	var hill := Vector2(-20, -75)
	var terrain: Object = _auto("TerrainService")
	var h0 := float(terrain.call("get_height_at", hill.x, hill.y))
	await _frame(hill, 60.0)
	var at := _screen(hill)
	_motion(at, false)
	await _wait(2)
	_say("6 hill screen %s hovered=%s" % [at, root.gui_get_hovered_control()])
	_button(at, true)
	await _wait(3)
	_say("6 armed after press=%s" % (tool.call("is_armed") if tool != null else "-"))
	await _wait(57)
	_button(at, false)
	await _wait(10)
	var h1 := float(terrain.call("get_height_at", hill.x, hill.y))
	_say("6 height at %s: %.2f -> %.2f, balance=%d, undo depth=%d" % [hill, h0, h1, _balance(), _auto("CommandStack").call("undo_depth") if _auto("CommandStack").has_method("undo_depth") else -1])
	_auto("ToolService").call("deactivate")
	_shot("06-hill")

	# 7. Settings > Game: save, reload, compare.
	await _frame(Vector2(40, -20), 170.0)
	await _open_mode(3, &"settings")
	drawer = _drawer()
	drawer.call("select_tab", &"game")
	await _wait(4)
	var before := _state()
	var save_button: Button = drawer.call("get_action_button", &"save")
	_say("7 save button=%s" % [save_button])
	if save_button != null:
		save_button.pressed.emit()
	await _wait(10)
	_shot("07-saved")
	var load_button: Button = drawer.call("get_action_button", &"load")
	if load_button != null:
		load_button.pressed.emit()
	await _wait(40)
	await _open_mode(0, &"community")
	var after := _state()
	for key in before:
		_say("7 %s: %s" % [key, "identical" if var_to_str(before[key]) == var_to_str(after[key]) else "DIFFERS before=%s after=%s" % [before[key], after[key]]])
	_shot("07-reloaded")

	# Restore the player's autosave.
	if _had_autosave:
		_say("autosave restore: %s" % DirAccess.copy_absolute(ProjectSettings.globalize_path(BACKUP), ProjectSettings.globalize_path(AUTOSAVE)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(BACKUP))
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(AUTOSAVE))
	var file := FileAccess.open("res://agent-runs/hud-v2/wave-4/HV4.1.walkthrough.log", FileAccess.WRITE)
	file.store_string("\n".join(_lines) + "\n")
	file.close()
	_root.free()
	quit(0)


func _state() -> Dictionary:
	var communities: Array = []
	var registry: Object = _session().call("get_registry")
	if registry != null:
		for plan in registry.call("get_communities"):
			communities.append([plan.get("id"), plan.get("name"), plan.get("edges").size()])
	var money: Object = _hud().call("get_money_panel")
	var lots: Array = _svc(&"parcels").call("get_parcels")
	return {
		"balance": _balance(),
		"communities": communities,
		"lots": lots.size(),
		"segments": _auto("RoadService").call("get_segments").size(),
		"money panel (balance and net)": _texts(money as Node).slice(0, 2),
		"community catalog": var_to_str(load("res://ui/flyout/flyout_content.gd").call("tree_for_mode", &"community").map(func(c: Dictionary) -> Array: return [c["label"], c["enabled"]])),
	}


func _texts(node: Node) -> Array:
	var out: Array = []
	if node == null:
		return out
	if node is Label and (node as Label).is_visible_in_tree():
		out.append((node as Label).text)
	elif node is Button and (node as Button).is_visible_in_tree() and (node as Button).text != "":
		out.append((node as Button).text)
	for child in node.get_children():
		out.append_array(_texts(child))
	return out


func _find_with(node: Node, method: String) -> Node:
	if node.has_method(method):
		return node
	for child in node.get_children():
		var hit := _find_with(child, method)
		if hit != null:
			return hit
	return null
