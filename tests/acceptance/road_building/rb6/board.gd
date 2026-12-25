extends Node
## Wave 6 windowed acceptance board: junction overlay presets, phase strip,
## conflict warning, ring conversion, commit, undo and reload.

const OUT_DIR := "agent-runs/road-building/wave-6/RB6.1.evidence"

var _failures: Array[String] = []
var _overlay: JunctionOverlay = null
var _net: RoadNetwork = null
var _center: StringName = &""


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path("res://%s/%s.png" % [OUT_DIR, shot_name]))


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb6_board"
	p.display_name = "Street"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT_DIR))
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var c := _net.add_node(Vector3.ZERO)
	_center = c.id
	for raw_offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60), Vector3(0, 0, -60)]:
		var offset: Vector3 = raw_offset
		var other := _net.add_node(offset)
		_net.add_segment(c.id, other.id, _profile())
	var layer := CanvasLayer.new()
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color("1c2724")
	backdrop.size = Vector2(1280, 720)
	layer.add_child(backdrop)
	_overlay = JunctionOverlay.new()
	layer.add_child(_overlay)
	_overlay.size = Vector2(1280, 720)
	ToolService.road_junction_begin(_center, {"preset": "auto"})
	_overlay.refresh()
	await get_tree().process_frame
	_check(_overlay.visible, "overlay visible")
	_check(_overlay.find_child("JunctionButton_roundabout", true, false) != null, "preset buttons exist")
	var arrows := 0
	for raw in ToolService.road_junction_snapshot()["movements"]:
		var movement_id := str((raw as Dictionary)["id"]).replace(">", "_to_")
		if _overlay.find_child("Arrow_%s" % movement_id, true, false) != null:
			arrows += 1
	_check(arrows == 12, "four-way has twelve arrows")
	await _shot("01-auto-four-way")
	var signal_button := _overlay.find_child("JunctionButton_signal", true, false) as Button
	if signal_button != null:
		signal_button.pressed.emit()
	var snap := ToolService.road_junction_snapshot()
	_check(str(snap.get("preset", "")) == "signal", "signal preset active")
	_check((snap.get("phases", []) as Array).size() >= 2, "signal has ordered phases")
	_check((snap.get("conflicts", []) as Array).is_empty(), "auto phases do not conflict")
	_overlay.advance_preview()
	_check(_overlay.get_current_phase_id() != "", "preview advances")
	await _shot("02-signal-phases")
	var arms: Array = snap["arm_ids"]
	var bad := [{"id": "phase_bad", "green": ["%s>%s" % [str(arms[0]), str(arms[1])], "%s>%s" % [str(arms[0]), str(arms[2])]]}]
	ToolService.road_junction_update({"phases": bad})
	_overlay.refresh()
	var warning := _overlay.find_child("ConflictWarning", true, false) as Label
	_check(warning != null and warning.visible, "conflict warning visible")
	var accept := _overlay.find_child("JunctionButton_accept", true, false) as Button
	_check(accept != null and accept.disabled, "conflicting green disables apply")
	await _shot("03-conflict-warning")
	ToolService.road_junction_update({"phases": []})
	ToolService.road_junction_intent(&"roundabout")
	_overlay.refresh()
	_check(bool(ToolService.road_junction_snapshot().get("roundabout", false)), "ring preset active")
	await _shot("04-roundabout-preview")
	var balance := EconomyManager.get_balance_cents()
	var price := int(ToolService.road_junction_snapshot().get("price_cents", 0))
	var accept_two := _overlay.find_child("JunctionButton_accept", true, false) as Button
	if accept_two != null:
		accept_two.pressed.emit()
	_check(not ToolService.road_junction_active(), "accept closes the session")
	_check(EconomyManager.get_balance_cents() == balance - price, "exact cents charged once")
	_check(str(_net.get_road_node(_center).junction.get("preset", "")) == "roundabout", "ring record saved")
	await _shot("05-ring-applied")
	_check(CommandStack.undo(), "ring undoes")
	_check(_net.get_road_node(_center).junction.is_empty(), "undo clears record")
	_check(EconomyManager.get_balance_cents() == balance, "undo refunds")
	_check(CommandStack.redo(), "ring redoes")
	var saved := _net.capture_state()
	var loaded := RoadNetwork.new()
	loaded.apply_state(saved)
	_check(str(loaded.get_road_node(_center).junction.get("preset", "")) == "roundabout", "ring reloads")
	loaded.free()
	print("RB6 window failures ", _failures)
	for item in _failures:
		print("  FAIL ", item)
	get_tree().quit(0 if _failures.is_empty() else 1)
