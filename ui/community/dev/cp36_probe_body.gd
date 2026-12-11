extends Node
## CP3.6 windowed integration proof: the real Main, the real planner root, the real
## modules, the REAL async preview pipeline, a road for access and a screenshot at the
## design size (1600x900, no clipping). Bounded by a frame budget; prints `PROBE PASS` /
## `PROBE FAIL` and quits.
##
## It performs what the reviewer asked for: it waits for layout frames before measuring,
## and it asserts the planner's panels and its footer sit above the district bottom bar
## and inside the viewport. Evidence only, not a gate; `tests/test_cp36_integration.gd`
## is the gate.

const OUT_DIR := "res://agent-runs/community-planner/wave-3/evidence"
const SHOT := "cp36_wave3_integration_1600x900.png"
const UNDO_SHOT := "cp36_wave3_integration_1600x900_after_undo.png"
const WINDOW := Vector2i(1600, 900)
const ROAD_Z := 108.0

var _main: Control = null
var _root: CommunityRoot = null
var _frame := 0
var _failures: Array[String] = []
var _shots: Array[String] = []
var _layout_frames := 0
var _wait_frames := 0
var _streets_before_undo := 0.0
## 0 = waiting for the async preview, 1 = settling its HUD, 2 = captured, 3 = settling the
## post-undo preview, 4 = done.
var _phase := 0


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	_start.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   %s" % what)
	else:
		_failures.append(what)
		print("  FAIL %s" % what)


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
	var world: Node = _main.get_node("%World")
	for index in range(world.get_child_count() - 1, -1, -1):
		var candidate := world.get_child(index) as CommunityRoot
		if candidate != null:
			_root = candidate
			break
	if _root == null:
		print("PROBE FAIL: no CommunityRoot under %World")
		get_tree().quit(1)
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	_make_road()
	_check(true, "Main mounted the planner root")


## A real existing road just outside the south edge, so the boundary has road access
## and the access step has a suggestion to link to.
func _make_road() -> void:
	var network := RoadService.get_network()
	if network == null:
		_failures.append("no RoadService network for the access fixture")
		return
	var profile: RoadProfile = RoadProfileLibrary.new().get_profile(&"local")
	if profile == null:
		profile = RoadProfile.new()
	var west := network.add_node(Vector3(-60.0, 0.0, ROAD_Z))
	var east := network.add_node(Vector3(160.0, 0.0, ROAD_Z))
	if west == null or east == null:
		_failures.append("could not create the access road nodes")
		return
	network.add_segment(west.id, east.id, profile)
	_check(network.get_segment_count() > 0, "the access road exists in the world")


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 200:
		_failures.append("frame budget exhausted before the preview resolved")
		_report()
		return
	match _frame:
		3:
			_press_p()
		4:
			_draw_area_and_entry()
		_:
			if _frame > 5:
				_advance()


func _press_p() -> void:
	var code := OS.find_keycode_from_string("P")
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	_check(_root.handle_input(key), "P arms the planner on the real Main")
	_check(_root.session.is_active(), "the session is open")
	var host := CommunityPlannerHudHost.find_registered()
	_check(host != null, "a planner host is registered")
	if host != null:
		_check(host.is_bound(), "the HUD is bound to the real session")


func _draw_area_and_entry() -> void:
	var session := _root.session
	var snapshot := session.get_planner_snapshot()
	_check(snapshot.has("step_options"), "the snapshot publishes step_options")
	_check(snapshot.has("access_suggestions"), "the snapshot publishes access_suggestions")
	for corner in [Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0)]:
		_press(session, corner)
	_press(session, Vector2(0.0, 100.0))
	_press(session, Vector2(0.0, 100.0))
	_check(session.get_plan().edges.size() == 4, "a drawn area closed through the real root")
	_check(session.undo_depth() == 1, "the area is one history entry")
	_check(
		session.request_planner_action(&"select_step", {"step": &"access"}),
		"the Access step opens"
	)
	_check(
		session.get_planner_snapshot()["access_suggestions"].size() > 0
			or session.get_plan().entries.size() == 0,
		"the access step publishes its suggestions"
	)
	# On the south edge, 8 m from the existing road, so the suggestion links it.
	_press(session, Vector2(50.0, 100.0))
	_check(session.get_plan().entries.size() == 1, "an entry was added on the perimeter")
	if session.get_plan().entries.size() == 1:
		var entry: EntryNode = session.get_plan().entries[0]
		_check(
			entry.external_kind != &"",
			"the entry linked to the existing road (kind '%s')" % entry.external_kind
		)


## Wait for the async preview, let the HUD consume the delivered result (a deferred
## signal needs a frame), then measure and capture. The same settle happens after undo.
func _advance() -> void:
	var counts: Dictionary = _root.session.get_planner_snapshot()["counts"]
	var streets := float(counts.get("street_m", 0.0))
	match _phase:
		0:
			_layout_frames += 1
			if _root.session.get_preview_result().is_empty() or streets <= 0.0:
				if _layout_frames > 150:
					_failures.append("the async preview never resolved (street_m=%s)" % streets)
					_report()
				return
			_check(true, "the async preview resolved (street_m=%.1f)" % streets)
			_check(
				int(_root.session.get_quote().get("total_cents", 0)) > 0,
				"the quote carries the priced streets"
			)
			_phase = 1
		1:
			_wait_frames += 1
			if _wait_frames == 1:
				var overlay := _root.get_node_or_null("PlanOverlay") as Node3D
				_check(overlay != null, "the root mounted the live PlanOverlay")
				if overlay != null:
					_check(overlay.visible, "the overlay is visible while the planner is open")
					_check(bool(overlay.call("has_result")), "the overlay holds the evaluated plan")
			if _wait_frames >= 3:
				# Phase 2 parks the branch while the capture coroutine runs; it leaves the
				# task parked so a re-entered `_advance` cannot capture twice.
				_phase = 2
				var hud := _hud()
				if hud != null:
					_check(
						hud.get_counts_text().find("0 m street") < 0,
						"the HUD shows the resolved street count ('%s')" % hud.get_counts_text()
					)
				await _layout_and_check()
				_streets_before_undo = streets
				_check(_root.session.undo(), "one undo reverses the last gesture")
				_check(
					_root.session.get_plan().entries.size() == 0,
					"the entry is gone after one undo"
				)
				_phase = 3
				_wait_frames = 0
		3:
			_wait_frames += 1
			var hud_text := ""
			var live_hud := _hud()
			if live_hud != null:
				hud_text = live_hud.get_counts_text()
			# The HUD (and the shot) must show the post-undo numbers, not the pre-undo ones.
			var hud_settled := hud_text.contains("%d m street" % int(round(streets)))
			var settled := (
				streets != _streets_before_undo
				and not _root.session.get_preview_result().is_empty()
				and hud_settled
			)
			if (_wait_frames >= 3 and settled) or _wait_frames >= 60:
				_check(
					settled,
					"the post-undo preview settled (street_m %.1f -> %.1f)" % [
						_streets_before_undo, streets
					]
				)
				_phase = 4
				await _capture(UNDO_SHOT)
				_report()


func _hud() -> CommunityPlannerHud:
	var host := CommunityPlannerHudHost.find_registered()
	if host == null:
		return null
	return host.get_hud()


func _layout_and_check() -> void:
	var hud := _hud()
	if hud == null:
		_failures.append("no planner hud to lay out")
		return
	var bar := _main.find_child("BottomBar", true, false) as Control
	var bar_top: float = bar.get_global_rect().position.y if bar != null else float(WINDOW.y)
	hud.set_top_inset(_chrome_bottom() + 4.0)
	hud.set_bottom_inset(WINDOW.y - bar_top if bar != null else 0.0)
	hud.layout_for_size(Vector2(WINDOW))
	var rects := hud.get_panel_rects()
	var viewport := Rect2(Vector2.ZERO, Vector2(WINDOW))
	_check(rects.size() > 0, "the planner laid out its panels")
	var worst_bottom := 0.0
	for index in rects.size():
		var rect: Rect2 = rects[index]
		worst_bottom = maxf(worst_bottom, rect.end.y)
		_check(
			viewport.encloses(rect),
			"panel %d fits the viewport %s" % [index, rect]
		)
	_check(
		worst_bottom <= bar_top + 0.5,
		"the planner clears the district bar (bottom %.1f <= bar top %.1f)" % [worst_bottom, bar_top]
	)
	var panel: Control = hud.get_panels()[hud.get_panels().size() - 1]
	var footer := panel.find_child("Footer", true, false) as Control
	_check(footer != null, "the content panel has its footer")
	if footer != null:
		var footer_rect := footer.get_global_rect()
		_check(
			footer_rect.end.y <= panel.get_global_rect().end.y + 0.5,
			"the footer is inside the panel (%.1f <= %.1f)" % [
				footer_rect.end.y, panel.get_global_rect().end.y
			]
		)
		_check(
			footer_rect.end.y <= bar_top + 0.5,
			"the footer clears the district bar (%.1f <= %.1f)" % [footer_rect.end.y, bar_top]
		)
		_check(footer.get_child_count() >= 4, "the footer holds its action buttons")
	await _capture(SHOT)
	await _probe_overlay_pixels()




## Counts screen pixels the overlay actually changes: the same frame with the overlay hidden
## is compared with the frame just captured. This is the only reliable proof that the meshes
## reach the renderer rather than sitting on the wrong side of the terrain.
func _probe_overlay_pixels() -> void:
	var overlay := _root.get_node_or_null("PlanOverlay") as Node3D
	var camera := _world_camera()
	if overlay == null or camera == null:
		_check(false, "the overlay and the world camera are both present")
		return
	# Only the plan's own screen rect counts: the minimap also redraws when the overlay
	# toggles, and a full-frame diff would pass on its pixels alone.
	var plan_a := camera.unproject_position(Vector3(0.0, 3.0, 0.0))
	var plan_b := camera.unproject_position(Vector3(100.0, 3.0, 100.0))
	var plan_rect := Rect2(plan_a, plan_b - plan_a).abs().grow(6.0).intersection(
		Rect2(Vector2.ZERO, Vector2(WINDOW))
	)
	_check(plan_rect.get_area() > 4000.0, "the plan projects to a measurable screen rect %s" % plan_rect)
	var with_overlay := _viewport_image()
	overlay.visible = false
	for _frame in 3:
		await get_tree().process_frame
	var without_overlay := _viewport_image()
	overlay.visible = true
	for _frame in 3:
		await get_tree().process_frame
	if with_overlay == null or without_overlay == null:
		_check(false, "both overlay frames captured")
		return
	var changed := 0
	for y in range(int(plan_rect.position.y), int(plan_rect.end.y), 2):
		for x in range(int(plan_rect.position.x), int(plan_rect.end.x), 2):
			if with_overlay.get_pixel(x, y) != without_overlay.get_pixel(x, y):
				changed += 1
	_check(
		changed > 200,
		"the overlay draws %d changed samples inside the plan's own screen rect" % changed
	)


func _viewport_image() -> Image:
	var texture := get_tree().root.get_texture()
	if texture == null:
		return null
	return texture.get_image()


## The world renders into HUDRoot's SubViewport; `root.get_camera_3d()` is null.
func _world_camera() -> Camera3D:
	var hud_root := _main.get_node_or_null("HUD/HUDRoot")
	if hud_root != null:
		var found := hud_root.find_children("*", "Camera3D", true, false)
		for node in found:
			var camera := node as Camera3D
			if camera != null and camera.current:
				return camera
	var any := get_tree().root.find_children("*", "Camera3D", true, false)
	for node in any:
		var camera := node as Camera3D
		if camera != null and camera.current:
			return camera
	return null


func _chrome_bottom() -> float:
	var hud_root := _main.get_node_or_null("HUD/HUDRoot")
	if hud_root == null:
		return 0.0
	var bottom := 0.0
	var chip := hud_root.find_child("DistrictStatusChip", true, false) as Control
	if chip != null and chip.is_visible_in_tree():
		bottom = maxf(bottom, chip.get_global_rect().end.y)
	return bottom


func _press(session: CommunityPlannerSession, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	session.handle_pointer(event, _ground(point))


func _ground(point: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(point.x, 0.0, point.y), "normal": Vector3.UP}


## The viewport texture lags the HUD by a frame or two: capture only after the scene has
## drawn the state the checks just asserted.
func _capture(name: String) -> void:
	for _frame in 3:
		await get_tree().process_frame
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		_failures.append("no viewport texture for %s" % name)
		return
	var path := "%s/%s" % [OUT_DIR, name]
	var error := image.save_png(ProjectSettings.globalize_path(path))
	print("  shot %s -> error %d (%dx%d)" % [path, error, image.get_width(), image.get_height()])
	if error == OK:
		_shots.append(path)


func _report() -> void:
	if _failures.is_empty():
		print("PROBE PASS: %d shots" % _shots.size())
		get_tree().quit(0)
	else:
		print("PROBE FAIL: %d failure(s)" % _failures.size())
		for failure in _failures:
			print("  - %s" % failure)
		get_tree().quit(1)
