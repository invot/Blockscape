extends SceneTree
## CP2.4 windowed smoke probe (evidence tool, lives under agent-runs so it is not
## part of the product tree). It boots the normal `Main.tscn`, opens the Build sheet,
## presses the real Lots tile, adds one ordinary and one comparable planned parcel
## through the live `&"parcels"` service, selects each and reads the real InspectorCard
## plus the zone overlay, and saves two screenshots next to this file.
##
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
##       -s res://agent-runs/community-planner/wave-2/CP2.4.windowed-probe.gd
##
## Everything is duck-typed on purpose: a `-s` main-loop script is compiled before the
## autoload globals exist, so it may not name `GameState`, `ServiceLocator`, `EventBus`
## or any project class whose script uses them. Autoloads are fetched by name from the
## tree and `ZoneParcel` is loaded at run time, after boot.
##
## Prints `CP24W:` lines; exit 0 only when every observable holds.

const OUT_ORDINARY := "res://agent-runs/community-planner/wave-2/CP2.4.windowed-ordinary.png"
const OUT_COMMUNITY := "res://agent-runs/community-planner/wave-2/CP2.4.windowed-community.png"
const ZONE_PARCEL_PATH := "res://data/ZoneParcel.gd"

var _root: Control = null
var _frames := 0
var _failures: Array[String] = []
var _state: Node = null
var _tools: Node = null
var _selection: Node = null
var _locator: Node = null
var _bus: Node = null
var _build_mode := 1
var _manager: Object = null
var _overlay: Node = null
var _hud: Node = null
var _ordinary: Resource = null
var _planned: Resource = null


func _initialize() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		_note("Main.tscn did not load")
		quit(1)
		return
	_root = packed.instantiate() as Control
	if _root == null:
		_note("Main.tscn did not instantiate a Control")
		quit(1)
		return
	root.add_child(_root)
	_state = root.get_node_or_null("GameState")
	_tools = root.get_node_or_null("ToolService")
	_selection = root.get_node_or_null("SelectionService")
	_locator = root.get_node_or_null("ServiceLocator")
	_bus = root.get_node_or_null("EventBus")
	var constants: Dictionary = (_state.get_script() as GDScript).get_script_constant_map() if _state != null else {}
	var modes: Variant = constants.get("Mode", {})
	if modes is Dictionary:
		_build_mode = int((modes as Dictionary).get("BUILD", 1))
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	match _frames:
		4:
			_state.call("set_mode", _build_mode)
		10:
			_press_lots_tile()
		16:
			_seed_parcels()
		18:
			_select(_ordinary, "ordinary")
		20:
			_capture(OUT_ORDINARY, "ordinary")
		22:
			_select(_planned, "planned")
		24:
			_capture(OUT_COMMUNITY, "community")
		26:
			_finish()


func _lots_tile() -> Node:
	return _find(_root, func(node: Node) -> bool:
		return node.has_method("activate") and StringName(str(node.get("id"))) == &"lots_tool"
	)


func _press_lots_tile() -> void:
	var tile := _lots_tile()
	if tile == null and _hud != null:
		# The Build sheet may not have been built yet: open it the way the HUD does.
		var flyout: Variant = _hud.call("get_flyout")
		if flyout != null and (flyout as Object).has_method("open_with"):
			(flyout as Object).call("open_with", _state.call("get_mode_name"))
			tile = _lots_tile()
	if tile == null:
		_note("ToolTile 'lots_tool' not found; falling back to the sheet's action id")
		_bus.emit_signal("action_requested", &"tool:parcel", null)
	else:
		_note("Lots tile found: id=%s visible=%s" % [tile.get("id"), tile.is_visible_in_tree()])
		tile.call("activate")
	var tool: Variant = _tools.call("get_active_tool")
	_expect(tool != null, "the Lots tile armed a tool")
	if tool == null:
		return
	_note("active tool id=%s label=%s" % [tool.get("tool_id"), tool.get("display_name")])
	_expect(StringName(str(tool.get("tool_id"))) == &"parcel", "the armed tool is the Lots (parcel) tool")
	var specs: Variant = tool.call("get_option_specs")
	_expect(specs is Array and not (specs as Array).is_empty(), "the Lots tool publishes options")
	if specs is Array and not (specs as Array).is_empty():
		var options: PackedStringArray = (specs as Array)[0].get("options")
		_note("mode option=%s" % str(options))
		_expect(options.has("Reshape"), "Move/Reshape modes are still offered")


func _seed_parcels() -> void:
	_manager = _locator.call("get_service", &"parcels") as Object
	_overlay = _root.find_child("ZoneOverlay", true, false)
	_hud = _find(_root, func(node: Node) -> bool: return node.has_method("get_inspector"))
	_expect(_manager != null, "the live &\"parcels\" service exists on normal Main")
	_expect(_overlay != null, "the live zone overlay exists on normal Main")
	_expect(_hud != null, "the live HUD root exists")
	var parcel_script := load(ZONE_PARCEL_PATH) as GDScript
	_expect(parcel_script != null, "ZoneParcel loads at run time")
	if _manager == null or parcel_script == null:
		return

	_ordinary = parcel_script.new()
	_ordinary.set("id", &"cp24_smoke_ordinary")
	_ordinary.set("zone", 0)
	_ordinary.call("assign_polygon", _rect(-44.0, -16.0, 24.0, 18.0), 0.0)

	_planned = parcel_script.new()
	_planned.set("id", &"cp24_smoke_planned")
	_planned.set("zone", 0)
	_planned.call("assign_polygon", _rect(6.0, -16.0, 24.0, 18.0), 0.0)
	_planned.set("community_id", &"community_1f")
	_planned.set("lot_key", &"block_3/lot_2")
	_planned.set("garage", &"rear_alley")
	_planned.set("frontage_dir", Vector2(0, -1))
	_planned.set("access_dir", Vector2(0, 1))
	_planned.set("setbacks_m", Vector3(7.6, 1.5, 6.1))

	_expect(bool(_manager.call("add_parcel", _ordinary)), "the ordinary smoke lot registers")
	_expect(bool(_manager.call("add_parcel", _planned)), "the planned smoke lot registers")
	if _overlay != null:
		_overlay.call("_process", 0.2)
		var mesh: Variant = _overlay.get("mesh")
		if mesh != null:
			_note("overlay surfaces=%d" % int((mesh as Object).call("get_surface_count")))


func _select(parcel: Resource, label: String) -> void:
	if parcel == null or _manager == null:
		return
	_selection.call("set_selection", parcel)
	var card := _inspector_card()
	_expect(card != null, "%s: the HUD InspectorCard exists" % label)
	if card == null:
		return
	_expect(bool(card.call("is_showing")), "%s: the inspector is showing" % label)
	_expect(card.call("get_target") == parcel, "%s: the inspector targets the selected lot" % label)
	_note("%s: title='%s' badge='%s' rows=%d" % [
		label,
		str(card.call("get_title_text")),
		str(card.call("get_badge_text")),
		int(card.call("get_row_count")),
	])
	_note("%s: rows=%s" % [label, str(_row_texts(card))])
	var labels := _row_labels(card)
	if label == "ordinary":
		_expect(int(card.call("get_row_count")) == 3, "ordinary: three frozen rows (zone, area, density)")
		_expect(not labels.has("Community"), "ordinary: no Community row")
		_expect(not labels.has("Garage"), "ordinary: no Garage row")
	else:
		_expect(labels.has("Community"), "planned: the Community row is rendered")
		_expect(labels.has("Garage"), "planned: the Garage row is rendered")
		_expect(not labels.has("Protection"), "planned: no invented protection row")


func _inspector_card() -> Node:
	if _hud == null:
		return null
	var value: Variant = _hud.call("get_inspector")
	return value as Node


## Row text pairs from the real card: each row is HBox[bar, label, spacer, value].
func _row_texts(card: Node) -> Array[String]:
	var out: Array[String] = []
	# The rows box is the VBox whose first child is an HBox that starts with the tone
	# ColorRect; the header HBox has no tone bar, so it never matches.
	var box := _find(card, func(node: Node) -> bool:
		if not (node is VBoxContainer) or node.get_child_count() == 0:
			return false
		var first := node.get_child(0)
		return first is HBoxContainer and first.get_child_count() > 0 \
			and first.get_child(0) is ColorRect
	)
	if box == null:
		return out
	for row in box.get_children():
		var texts: Array[String] = []
		for child in row.get_children():
			if child is Label:
				texts.append((child as Label).text)
		if texts.size() >= 2:
			out.append("%s=%s" % [texts[0], texts[1]])
	return out


func _row_labels(card: Node) -> Array[String]:
	var out: Array[String] = []
	for row in _row_texts(card):
		out.append(row.get_slice("=", 0))
	return out


func _capture(path: String, label: String) -> void:
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_note("%s: screenshot NOT captured (no viewport image)" % label)
		return
	var status := image.save_png(path)
	_note("%s: screenshot %s (exit %d)" % [label, path, status])


func _finish() -> void:
	if _overlay != null:
		var mesh: Variant = _overlay.get("mesh")
		if mesh != null:
			_note("final overlay surfaces=%d" % int((mesh as Object).call("get_surface_count")))
	if _failures.is_empty():
		_note("RESULT PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("CP24W FAIL: %s" % failure)
	_note("RESULT FAIL (%d)" % _failures.size())
	quit(1)


func _expect(condition: bool, what: String) -> void:
	_note("%s %s" % ["ok  " if condition else "FAIL", what])
	if not condition:
		_failures.append(what)


func _note(text: String) -> void:
	print("CP24W: %s" % text)


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _find(node: Node, predicate: Callable) -> Node:
	if node == null:
		return null
	if bool(predicate.call(node)):
		return node
	for child in node.get_children():
		var found := _find(child, predicate)
		if found != null:
			return found
	return null
