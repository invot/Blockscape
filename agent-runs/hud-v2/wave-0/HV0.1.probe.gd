extends SceneTree
## HV0.1 windowed acceptance harness (HUD v2 Wave 0).
##
## Boots the normal `scenes/Main.tscn` in a real window and drives the real key path:
## `1`-`4` select Build, Community, Terrain and Settings, `Tab` cycles the four modes,
## `P` opens the planner in Community and is refused to the planner while the road tool
## is active (the road profile cycles instead), and the planner cannot reach Streets
## before one entry point is accepted.
##
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
##       -s res://agent-runs/hud-v2/wave-0/HV0.1.probe.gd
##
## Duck-typed on purpose: a `-s` main-loop script compiles before autoload globals exist.
## Prints `HV01P:` lines; exit 0 only when every observable holds.

const DIR := "res://agent-runs/hud-v2/wave-0/"
const ROAD_TOOL_PATH := "res://systems/roads/RoadTool.gd"
const ROAD_LIBRARY_PATH := "res://systems/roads/RoadProfileLibrary.gd"
const MODE_COMMUNITY := 0
const MODE_BUILD := 1
const MODE_SETTINGS := 3
const MODE_LANDSCAPE := 4

var _root: Control = null
var _frames := 0
var _failures: Array[String] = []
var _state: Node = null
var _locator: Node = null
var _tools: Node = null
var _session: Object = null
var _road_tool: ToolBase = null
var _profile_before := &""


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
	_locator = root.get_node_or_null("ServiceLocator")
	_tools = root.get_node_or_null("ToolService")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	match _frames:
		6:
			_check_keys()
		10:
			_check_tab()
		14:
			_check_planner_gate()
		26:
			_check_road_profile()
		30:
			_open_catalog()
		44:
			_check_catalog()
		50:
			_finish()


# --- checks -----------------------------------------------------------------

func _check_keys() -> void:
	_state.call("set_mode", MODE_COMMUNITY)
	var cases := [
		[KEY_1, MODE_BUILD, "1"],
		[KEY_2, MODE_COMMUNITY, "2"],
		[KEY_3, MODE_LANDSCAPE, "3"],
		[KEY_4, MODE_SETTINGS, "4"],
	]
	for row in cases:
		var target := int(row[1])
		_state.call("set_mode", MODE_SETTINGS if target != MODE_SETTINGS else MODE_BUILD)
		_push_key(int(row[0]))
		var got := int(_state.get("mode"))
		_expect(got == target, "key %s selects mode %d (got %d)" % [str(row[2]), target, got])
	_note("modes after 1-4: %s" % str(_state.call("get_mode_name")))
	_capture(DIR + "HV0.1.keys.png", "keys")


func _check_tab() -> void:
	_state.call("set_mode", MODE_BUILD)
	var seen: Array[int] = []
	for _index in 4:
		seen.append(int(_state.get("mode")))
		_push_key(KEY_TAB)
	_expect(
		seen == [MODE_BUILD, MODE_COMMUNITY, MODE_LANDSCAPE, MODE_SETTINGS],
		"Tab cycles Build, Community, Terrain, Settings (got %s)" % str(seen)
	)
	_expect(int(_state.get("mode")) == MODE_BUILD, "Tab wraps back to Build (got %d)" % int(_state.get("mode")))


func _check_planner_gate() -> void:
	_state.call("set_mode", MODE_COMMUNITY)
	_tools.call("deactivate")
	_push_key(KEY_P)
	_session = _locator.call("get_service", &"community_planner")
	_expect(_session != null, "the live planner session exists")
	if _session == null:
		return
	_expect(bool(_session.call("is_active")), "P opens the planner in Community with no tool")
	_expect(bool(_session.call("load_plan", _closed_plan())), "a closed plan with no entry loads")
	var snapshot: Dictionary = _session.call("get_planner_snapshot")
	var enabled: Array[String] = []
	for raw in snapshot.get("steps", []) as Array:
		if bool((raw as Dictionary).get("enabled", false)):
			enabled.append(str((raw as Dictionary).get("id", "")))
	_expect(enabled == ["area", "access"], "only Area and Access are enabled (got %s)" % str(enabled))
	var opened := bool(_session.call("request_planner_action", &"select_step", {"step": &"streets"}))
	_expect(not opened, "Streets refuses before an entry is accepted")
	_expect(
		str(_session.call("get_last_refusal")) == "Pick at least one entry point first.",
		"the exact refusal text (got '%s')" % str(_session.call("get_last_refusal"))
	)
	_capture(DIR + "HV0.1.planner-gate.png", "planner-gate")
	_expect(
		bool(_session.call("apply_edit", {
			"kind": &"set_entries",
			"entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}],
		}, "Entry")),
		"one entry lands"
	)
	_expect(
		bool(_session.call("request_planner_action", &"select_step", {"step": &"streets"})),
		"Streets opens once the entry is accepted"
	)
	_capture(DIR + "HV0.1.planner-open.png", "planner-open")
	_session.call("request_close")
	_tools.call("deactivate")


func _check_road_profile() -> void:
	_state.call("set_mode", MODE_COMMUNITY)
	_tools.call("deactivate")
	_session = _locator.call("get_service", &"community_planner")
	var script := load(ROAD_TOOL_PATH) as GDScript
	var library: Variant = (load(ROAD_LIBRARY_PATH) as GDScript).new()
	_road_tool = script.new() as ToolBase
	_root.add_child(_road_tool)
	_road_tool.call("setup", null, null, library)
	_expect(bool(_tools.call("activate_tool", _road_tool)), "the road tool is active in Community")
	var draft: Variant = _road_tool.get("draft")
	_profile_before = StringName(str(draft.get("profile_id")))
	_push_key(KEY_P)
	var after: Variant = _road_tool.get("draft")
	var profile_after := StringName(str(after.get("profile_id")))
	_expect(profile_after != _profile_before, "P cycles the road profile (%s -> %s)" % [_profile_before, profile_after])
	if _session != null:
		_expect(not bool(_session.call("is_active")), "P did not open the planner while the road tool is active")
	_expect(int(_state.get("mode")) == MODE_COMMUNITY, "the mode stayed Community")
	_capture(DIR + "HV0.1.road-p.png", "road-p")
	_tools.call("deactivate")


## Open the real drawer on Community > Communities, one frame before the screenshot,
## so the fade and the layout have settled.
func _open_catalog() -> void:
	var hud_root := _find_with(_root, &"get_flyout")
	if hud_root == null:
		return
	var flyout: Variant = hud_root.call("get_flyout")
	if flyout == null:
		return
	var content := load("res://ui/flyout/flyout_content.gd") as GDScript
	var tabs: Variant = content.call("tabs_for_mode", &"community")
	var communities: Array = []
	for raw in tabs as Array:
		if StringName(str((raw as Dictionary).get("id", &""))) == &"communities":
			communities.append(raw)
	flyout.call("open_with", &"community")
	flyout.call("set_tabs", communities)


## The moved Lots tile, drawn by the real drawer: Community > Communities, one tile.
func _check_catalog() -> void:
	var hud_root := _find_with(_root, &"get_flyout")
	_expect(hud_root != null, "Main mounts the HUD")
	if hud_root == null:
		return
	var flyout: Variant = hud_root.call("get_flyout")
	_expect(flyout != null, "the drawer exists")
	if flyout == null:
		return
	var content := load("res://ui/flyout/flyout_content.gd") as GDScript
	var lots := _find_id(flyout as Node, &"lots_tool")
	_expect(lots != null, "the Communities tab carries the Lots tile")
	var build_tabs: Variant = content.call("tabs_for_mode", &"build")
	var build_lots := false
	for raw in build_tabs as Array:
		for row in (raw as Dictionary).get("rows", []) as Array:
			if row is Dictionary and StringName(str((row as Dictionary).get("id", ""))) == &"lots_tool":
				build_lots = true
	_expect(not build_lots, "the Build tab no longer carries it")
	_capture(DIR + "HV0.1.catalog-lots.png", "catalog")


func _find_with(node: Node, method: StringName) -> Node:
	if method == &"":
		return null
	if node.has_method(method):
		return node
	for child in node.get_children():
		var hit := _find_with(child, method)
		if hit != null:
			return hit
	return null


func _find_id(node: Node, id: StringName) -> Node:
	if node.get("id") == id:
		return node
	for child in node.get_children():
		var hit := _find_id(child, id)
		if hit != null:
			return hit
	return null


# --- fixtures ---------------------------------------------------------------

## A 40 x 40 m closed square with no entry, in the plan's (x, z) space.
func _closed_plan() -> Dictionary:
	var points := [Vector2(-20, -20), Vector2(20, -20), Vector2(20, 20), Vector2(-20, 20)]
	var edges: Array = []
	for index in points.size():
		edges.append({
			"start": points[index],
			"end": points[(index + 1) % points.size()],
			"curve_t": 0.5,
			"bulge_h": 0.0,
		})
	return {
		"name": "HV0.1 Probe",
		"edges": edges,
		"entries": [],
		"params": {
			"pattern": "grid", "seed": 1, "grid_angle_deg": 0.0,
			"block_length_m": 20.0, "lot_width_m": 10.0, "lot_depth_m": 10.0,
			"curviness": 0.0, "perimeter_street": false, "rear_alleys": false,
		},
		"zones": [],
		"overrides": [],
		"manual_counter": 0,
		"is_committed": false,
		"is_draft": false,
	}


# --- plumbing ---------------------------------------------------------------

func _push_key(code: int) -> void:
	var viewport := _root.get_viewport()
	if viewport == null:
		return
	viewport.gui_release_focus()
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	viewport.push_input(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	viewport.push_input(release)


func _capture(path: String, label: String) -> void:
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_note("%s: screenshot NOT captured (no viewport image)" % label)
		return
	var status := image.save_png(path)
	_note("%s: screenshot %s (exit %d)" % [label, path, status])


func _finish() -> void:
	if _root != null:
		_root.free()
	if _failures.is_empty():
		_note("RESULT PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("HV01P FAIL: %s" % failure)
	_note("RESULT FAIL (%d)" % _failures.size())
	quit(1)


func _expect(condition: bool, what: String) -> void:
	_note("%s %s" % ["ok  " if condition else "FAIL", what])
	if not condition:
		_failures.append(what)


func _note(text: String) -> void:
	print("HV01P: %s" % text)
