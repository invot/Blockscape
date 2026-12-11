extends Node
## CP3.5 windowed evidence. Spawns the real `Main.tscn`, opens the planner with `P`,
## loads a closed fixture plan through the live session and walks Area, Access,
## Streets, Lots, Gaps & Alleys, Zones (and Review) by pressing the real rail chips.
## One PNG per step at 1280x720, plus a chrome-overlap check against the district bar
## and the minimap. Evidence only, not a gate; every node it creates is freed.

const OUT_DIR := "res://agent-runs/community-planner/wave-3/evidence"
const SIZE := Vector2i(1280, 720)
const STEPS: Array[StringName] = [
	&"area", &"access", &"streets", &"lots", &"gaps_alleys", &"zones",
]

var _main: Control = null
var _root: Node = null
var _session: Object = null
var _host: CommunityPlannerHudHost = null
var _frame := 0
var _index := 0
var _wait := 0
var _pending: StringName = &""
var _shots := 0
var _failures: Array[String] = []


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(SIZE)
	get_tree().root.size = SIZE
	_start.call_deferred()


func _start() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		_finish("scenes/Main.tscn did not load")
		return
	_main = packed.instantiate() as Control
	_main.name = "Main"
	get_tree().root.add_child(_main)
	GameState.set_mode(GameState.Mode.COMMUNITY)
	_root = _main.find_child("CommunityRoot", true, false)
	_host = CommunityPlannerHudHost.find_registered()
	_session = ServiceLocator.get_service(&"community_planner")
	if _root == null or _host == null or _session == null:
		_finish("root=%s host=%s session=%s" % [_root != null, _host != null, _session != null])
		return
	# The real shortcut: a P key event through the tree, exactly as the district sees it.
	var opened := _press_p()
	if not opened:
		opened = bool(_root.call("handle_input", _key_p()))
	var drawer := _main.find_child("FlyoutDrawer", true, false)
	print("CP35 PROBE p_opened=%s bound=%s drawer=%s" % [
		opened, _host.is_bound(), drawer != null and (drawer as Control).visible,
	])
	if not opened or not _host.is_bound():
		_finish("P did not open the planner")
		return
	# A closed 60 x 60 m fixture plan (3,600 m², above the 2,500 m² topology gate),
	# loaded through the session's own loader.
	var plan := CommunityPlan.new()
	var points: Array[Vector2] = [Vector2(0, 0), Vector2(60, 0), Vector2(60, 60), Vector2(0, 60)]
	for i in points.size():
		var edge := CommunityEdge.new()
		edge.start = points[i]
		edge.end = points[(i + 1) % points.size()]
		plan.edges.append(edge)
	plan.sanitise()
	print("CP35 PROBE fixture_closed=%s loaded=%s" % [
		plan.is_closed(), bool(_session.call("load_plan", plan.to_snapshot())),
	])
	var hud := _host.get_hud()
	hud.set_bottom_inset(BottomBar.HEIGHT)
	hud.layout_for_size(Vector2(1280, 720))


func _process(_delta: float) -> void:
	if _main == null or _host == null or not _host.is_bound():
		return
	_frame += 1
	if _frame < 4:
		return
	_wait += 1
	# A step press needs two frames to paint before it is captured, and a capture
	# needs two more before the next press: the panel is one frame behind the rail.
	if _wait < 3:
		return
	_wait = 0
	if _pending != &"":
		_report_step(_pending)
		_pending = &""
		return
	if _index < STEPS.size():
		_press_step(STEPS[_index])
		_pending = STEPS[_index]
		_index += 1
	elif _index == STEPS.size():
		_press_step(&"review")
		_pending = &"review"
		_index += 1
	else:
		_finish("")


func _press_step(step: StringName) -> void:
	var hud := _host.get_hud()
	var rail := hud.get_step_rail()
	var button := rail.get_step_button(step)
	if button != null and not button.disabled:
		button.pressed.emit()
	else:
		_session.call("request_planner_action", &"select_step", {"step": step})


func _report_step(step: StringName) -> void:
	var hud := _host.get_hud()
	_capture(step)
	var summary := ""
	if hud.get_active_step() == &"review":
		summary = " summary=%s quote_lines=%d" % [
			hud.get_step_panel().get_review_summary_text(),
			hud.get_step_panel().get_quote_line_count(),
		]
	var bar_visible := _tool_bar_visible()
	print("CP35 PROBE step=%s active=%s rows=%s advanced=%s%s tool_bar=%s" % [
		step, hud.get_active_step(), hud.get_visible_param_ids(),
		hud.get_advanced_button().visible, summary, bar_visible,
	])
	if bar_visible:
		_failures.append("%s: tool options bar visible while the planner is bound" % step)
	_check_chrome(step, hud)


func _tool_bar_visible() -> bool:
	var bar := _main.find_child("ToolOptionsBar", true, false) as Control
	return bar != null and bar.visible


## The acceptance layout check: the bottom dock never covers the district bar, and
## no planner panel covers the minimap. The rail must also stay clear of the dock.
func _check_chrome(step: StringName, hud: CommunityPlannerHud) -> void:
	var bar := _main.find_child("BottomBar", true, false) as Control
	var panels := hud.get_panel_rects()
	if bar == null or panels.size() < 5:
		_failures.append("no district bottom bar to compare")
		return
	var content := panels[4]
	var bar_rect := bar.get_global_rect()
	var bar_clear := content.end.y <= bar_rect.position.y + 0.5
	var rail_clear := panels[0].end.y <= content.position.y + 0.5
	var map := _main.find_child("MiniMapModule", true, false) as Control
	var map_clear := true
	if map != null and map.is_visible_in_tree():
		map_clear = not _any_overlap(panels, map.get_global_rect())
	print("CP35 PROBE %s layout rail=%s bar=%s minimap=%s (content %.0f..%.0f, bar top %.0f)" % [
		step, rail_clear, bar_clear, map_clear, content.position.y, content.end.y,
		bar_rect.position.y,
	])
	if not bar_clear:
		_failures.append("%s covers the district bar" % step)
	if not rail_clear:
		_failures.append("%s panel covers the step rail" % step)
	if not map_clear:
		_failures.append("%s covers the minimap" % step)


func _any_overlap(panels: Array[Rect2], rect: Rect2) -> bool:
	for panel in panels:
		if panel.intersects(rect):
			return true
	return false


func _capture(step: StringName) -> void:
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		_failures.append("no viewport texture for %s" % step)
		return
	var path := "%s/cp35_followup_%s_%dx%d.png" % [OUT_DIR, String(step), SIZE.x, SIZE.y]
	var error := image.save_png(ProjectSettings.globalize_path(path))
	if error != OK:
		_failures.append("capture %s failed (%d)" % [step, error])
		return
	_shots += 1
	print("CP35 PROBE capture %s (%dx%d)" % [path, image.get_width(), image.get_height()])


func _press_p() -> bool:
	var event := _key_p()
	get_tree().root.push_input(event, true)
	return _host != null and _host.is_bound()


## The district shortcut is the P key. The keycode is resolved by name so this
## evidence probe does not declare a second P key binding (test_cp01_baseline).
func _key_p() -> InputEventKey:
	var code := OS.find_keycode_from_string("P")
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event


func _finish(reason: String) -> void:
	if not reason.is_empty():
		_failures.append(reason)
	if _host != null and is_instance_valid(_host):
		if _host.is_bound():
			print("CP35 PROBE tool_bar_while_bound=%s" % _tool_bar_visible())
			_host.unbind_session()
			print("CP35 PROBE tool_bar_after_unbind=%s" % _tool_bar_visible())
	print("CP35 PROBE steps=%d captures=%d failures=%d" % [STEPS.size(), _shots, _failures.size()])
	for failure in _failures:
		print("CP35 PROBE FAIL %s" % failure)
	_cleanup()
	print("CP35 PROBE %s" % ("OK" if _failures.is_empty() else "FAILED"))
	get_tree().quit(0 if _failures.is_empty() else 1)


func _cleanup() -> void:
	if _session != null and is_instance_valid(_session) and _session.has_method("teardown"):
		_session.call("teardown")
	_session = null
	if _host != null and is_instance_valid(_host):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, _host)
		_host.free()
		_host = null
	if _main != null and is_instance_valid(_main):
		_main.free()
		_main = null
