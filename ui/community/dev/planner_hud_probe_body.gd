extends Node
## CP1.5 follow-up probe: the real district (Main.tscn with its HUD active, no planner
## root yet) plus the planner shell on a fake session with four readable pattern cards.
## One PNG per acceptance size, plus a pointer-surface check at each size.
##
## Evidence only, not a gate. It frees every node it creates.

const OUT_DIR := "res://agent-runs/community-planner/wave-1/evidence"
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(2560, 1440)]

var _main: Control = null
var _host: CommunityPlannerHudHost = null
var _session: Object = null
var _viewport_host: Control = null
var _frame := 0
var _shots: Array[String] = []


class FakeSession:
	extends RefCounted
	signal planner_state_changed

	## Original street-pattern thumbnails, drawn as polylines. Nothing is traced from
	## another game's art; each is a simple schematic of the pattern's street logic.
	static var PATTERN_PREVIEWS := {
		&"grid": [
			PackedVector2Array([Vector2(0, 12), Vector2(80, 12)]),
			PackedVector2Array([Vector2(0, 32), Vector2(80, 32)]),
			PackedVector2Array([Vector2(20, 0), Vector2(20, 50)]),
			PackedVector2Array([Vector2(54, 0), Vector2(54, 50)]),
		],
		&"curving": [
			PackedVector2Array([
				Vector2(0, 14), Vector2(18, 6), Vector2(40, 16), Vector2(62, 6), Vector2(80, 14),
			]),
			PackedVector2Array([
				Vector2(0, 36), Vector2(18, 30), Vector2(40, 40), Vector2(62, 30), Vector2(80, 38),
			]),
			PackedVector2Array([Vector2(40, 16), Vector2(40, 40)]),
		],
		&"courts": [
			PackedVector2Array([Vector2(0, 24), Vector2(50, 24)]),
			PackedVector2Array([
				Vector2(50, 24), Vector2(60, 13), Vector2(72, 24), Vector2(60, 35), Vector2(50, 24),
			]),
			PackedVector2Array([Vector2(26, 24), Vector2(26, 46)]),
			PackedVector2Array([Vector2(26, 46), Vector2(54, 46)]),
		],
		&"mixed": [
			PackedVector2Array([
				Vector2(14, 14), Vector2(66, 14), Vector2(66, 38), Vector2(14, 38), Vector2(14, 14),
			]),
			PackedVector2Array([
				Vector2(0, 5), Vector2(20, 0), Vector2(40, 5), Vector2(60, 0), Vector2(80, 5),
			]),
			PackedVector2Array([
				Vector2(0, 47), Vector2(20, 42), Vector2(40, 47), Vector2(60, 42), Vector2(80, 47),
			]),
			PackedVector2Array([Vector2(40, 14), Vector2(40, 38)]),
		],
	}

	func request_planner_action(_action: StringName, _payload: Dictionary) -> bool:
		return true


	func get_planner_snapshot() -> Dictionary:
		return {
			"active": true,
			"step": &"streets",
			"steps": [
				{"id": &"area", "label": "Area", "enabled": true, "done": true},
				{"id": &"access", "label": "Access", "enabled": true, "done": true},
				{"id": &"streets", "label": "Streets", "enabled": true, "done": false},
				{"id": &"lots", "label": "Lots", "enabled": true, "done": false},
				{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": true, "done": false},
				{"id": &"zones", "label": "Zones", "enabled": false, "done": false},
			],
			"params": {
				"lot_width_m": 15.2, "collector_profile": &"avenue", "rear_alleys": false,
			},
			"param_specs": [
				{
					"id": &"lot_width_m", "label": "Lot width", "kind": "slider",
					"value": 15.2, "min_value": 9.1, "max_value": 36.5, "step": 0.1, "unit": "m",
				},
				{
					"id": &"collector_profile", "label": "Collector", "kind": "select",
					"value": &"avenue", "options": ["avenue", "street"],
				},
				{"id": &"rear_alleys", "label": "Rear alleys", "kind": "toggle", "value": false},
			],
			"patterns": [
				{"id": &"grid", "label": "Grid", "preview": _preview(&"grid")},
				{"id": &"curving", "label": "Curving", "preview": _preview(&"curving")},
				{"id": &"courts", "label": "Courts", "preview": _preview(&"courts")},
				{"id": &"mixed", "label": "Mixed", "preview": _preview(&"mixed")},
			],
			"pattern": &"grid",
			"counts": {
				"lots": 128, "homes": 128, "gaps": 4,
				"street_m": 1520.0, "alley_m": 240.0, "path_m": 310.0, "area_m2": 41250.0,
			},
			"quote": {
				"items": [
					{"label": "Streets", "cents": 1_482_500},
					{"label": "Lot survey", "cents": 192_000},
				],
				"total_cents": 1_674_500,
				"balance_after_cents": 8_325_500,
				"revision": 11,
			},
			"issues": [
				{
					"code": &"too_narrow", "severity": &"advisory",
					"reason": "3 lots are narrower than 9 m", "target_key": &"lot_3", "fix": true,
				},
				{
					"code": &"angle", "severity": &"blocking",
					"reason": "A junction is 43 degrees", "target_key": &"node_7",
				},
			],
			"hint": "Click a card to pick a pattern · drag a node to re-flow its neighbours",
			"can_undo": true,
			"can_redo": false,
			"can_commit": true,
			"dirty": true,
			"seed": 12,
			"name": "Riverside",
			"selection": {"kind": &"lot", "key": &"lot_3", "label": "Lot 3", "rows": []},
			"commit_confirm": {
				"items": [
					{"label": "Streets", "cents": 1_482_500},
					{"label": "Lot survey", "cents": 192_000},
				],
				"balance_after_cents": 8_325_500,
				"advisories": [{"reason": "3 lots are narrower than 9 m"}],
				"quote_revision": 11,
			},
		}


	func _preview(id: StringName) -> Array:
		return PATTERN_PREVIEWS.get(id, [])


func _ready() -> void:
	# The project stretches a 1600x900 canvas; the probe wants the real layout maths at
	# the two acceptance sizes, so design units == physical pixels here.
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	_start.call_deferred()


func _start() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("PROBE FAIL: scenes/Main.tscn did not load")
		get_tree().quit(1)
		return
	_main = packed.instantiate() as Control
	_main.name = "Main"
	get_tree().root.add_child(_main)
	_viewport_host = _main.find_child("ViewportHost", true, false) as Control
	_host = CommunityPlannerHudHost.ensure(_main)
	if _host == null:
		print("PROBE FAIL: could not mount the planner host")
		get_tree().quit(1)
		return
	_session = FakeSession.new()
	print("PROBE district=%s hud=%s bound=%s" % [
		_main != null,
		_main.get_node_or_null("HUD/HUDRoot") != null,
		_host.bind_session(_session),
	])
	# The planner must not cover the district's bottom bar; CP2.1 will make the same
	# call once it mounts the host under the district. 0 in a bare test.
	var bar := _main.find_child("BottomBar", true, false) as Control
	var hud := _host.get_hud()
	hud.set_bottom_inset(BottomBar.HEIGHT if bar != null else 0.0)
	_resize(SIZES[0])


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 6:
		_layout_and_capture()
		_resize(SIZES[1])
	elif _frame == 12:
		_layout_and_capture()
		_cleanup()
		print("PROBE OK: %d captures" % _shots.size())
		get_tree().quit(0)


## The bottom of the top-left district chrome: the status chip and the scenario
## panel under it. Falls back to 0 when neither is mounted.
func _top_chrome_bottom() -> float:
	var hud_root := _main.get_node_or_null("HUD/HUDRoot")
	if hud_root == null:
		return 0.0
	var bottom := 0.0
	var chip := hud_root.find_child("DistrictStatusChip", true, false) as Control
	if chip != null and chip.is_visible_in_tree():
		bottom = maxf(bottom, chip.get_global_rect().end.y)
	var scenario := hud_root.get_node_or_null("ScenarioHud")
	if scenario != null:
		for panel in scenario.find_children("*", "PanelContainer", true, false):
			var control := panel as Control
			if control == null or not control.is_visible_in_tree():
				continue
			var rect := control.get_global_rect()
			if rect.size.x > 0.0 and rect.size.x < 640.0 and rect.size.y > 0.0 and rect.size.y < 400.0:
				bottom = maxf(bottom, rect.end.y)
	return bottom


func _resize(size: Vector2i) -> void:
	DisplayServer.window_set_size(size)
	get_tree().root.size = size


func _layout_and_capture() -> void:
	if _host == null:
		return
	var tree := get_tree()
	var physical := Vector2(DisplayServer.window_get_size())
	var scale := tree.root.get_final_transform().get_scale()
	var logical := CommunityPlannerHudHost.logical_size(physical, scale)
	var hud := _host.get_hud()
	# The scenario panel is laid out after the first frame, so measure the chrome here
	# rather than at bind time; the HUD keeps RAIL_TOP as its floor.
	var chrome_bottom := _top_chrome_bottom()
	hud.set_top_inset(chrome_bottom + 4.0)
	print("PROBE top_chrome=%.1f rail_top=%.1f" % [chrome_bottom, hud.get_top_inset()])
	_host.layout_for_size(logical)
	var rects := hud.get_panel_rects()
	print("PROBE size=%s logical=%s panels=%d" % [
		DisplayServer.window_get_size(), logical, rects.size()
	])
	for index in rects.size():
		print("  panel[%d] %s -> %s" % [index, hud.get_panels()[index].name, rects[index]])
	print("  district_hud=%s bottom_bar=%s" % [
		_main != null and _main.get_node_or_null("HUD/HUDRoot") != null,
		_main != null and _main.find_child("BottomBar", true, false) != null,
	])
	print("  quote=%s balance=%s" % [hud.get_quote_total_text(), hud.get_balance_after_text()])
	print("  counts=%s" % hud.get_counts_text())
	print("  patterns=%d cards=%s" % [
		hud.get_visible_patterns(),
		[
			hud.get_pattern_card(&"grid") != null,
			hud.get_pattern_card(&"curving") != null,
			hud.get_pattern_card(&"courts") != null,
			hud.get_pattern_card(&"mixed") != null,
		],
	])
	_pointer_surface(logical, hud)

	var image := tree.root.get_texture().get_image()
	if image == null:
		print("  capture FAILED (no viewport texture)")
		return
	var path := "%s/cp15_hud_over_district_%dx%d.png" % [
		OUT_DIR, DisplayServer.window_get_size().x, DisplayServer.window_get_size().y
	]
	var error := image.save_png(ProjectSettings.globalize_path(path))
	print("  capture %s -> error %d (%dx%d)" % [path, error, image.get_width(), image.get_height()])
	if error == OK:
		_shots.append(path)


## Bare-world passthrough: hover the free canvas, the planner's empty hint strip and a
## real planner button. The world surface must win the first two; the button the third.
func _pointer_surface(viewport: Vector2, hud: CommunityPlannerHud) -> void:
	if _viewport_host == null:
		print("  pointer: NO ViewportHost")
		return
	var free_point := Vector2(viewport.x * 0.5, viewport.y * 0.33)
	var hint_panel := hud.get_panels()[3]
	var hint_point := Vector2(viewport.x * 0.5, hint_panel.position.y + hint_panel.size.y * 0.5)
	var commit_rect := hud.get_commit_button().get_global_rect()
	_probe_point("free_canvas", free_point)
	_probe_point("hint_strip", hint_point)
	_probe_point("commit_button", commit_rect.get_center())


func _probe_point(label: String, point: Vector2) -> void:
	_push_motion(point)
	var hovered := get_tree().root.gui_get_hovered_control()
	var hover_name := "none"
	if hovered != null:
		hover_name = "%s:%s" % [hovered.name, hovered.get_class()]
	print("  pointer %s at %s -> hovered=%s" % [label, point, hover_name])


func _push_motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	get_tree().root.push_input(event, true)


func _cleanup() -> void:
	if _host != null and is_instance_valid(_host):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, _host)
		_host.free()
		_host = null
	if _main != null and is_instance_valid(_main):
		_main.free()
		_main = null
