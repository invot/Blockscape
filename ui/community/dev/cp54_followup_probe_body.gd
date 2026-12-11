extends Node
## CP5.4 follow-up windowed proof: the REAL mounted Main, the REAL CommunityRoot
## session, and the REAL HUD host. No probe double.
##
## Exercises the tip milestones with the state the session actually publishes today:
## `steps[area].done` for a closed boundary, and `steps[access/streets].done == false`
## until an entry or pattern is really accepted. Step order alone must not advance the
## tips (CP5.4 review-fix). Also proves Skip survives a host rebuild inside the app
## session, and that reduced motion settles immediately. Captures 720p evidence.

const OUT_DIR := "res://agent-runs/community-planner/wave-5/evidence"
const WINDOW := Vector2i(1280, 720)

var _failures: Array[String] = []
var _shots: Array[String] = []
var _main: Control = null
var _host: CommunityPlannerHudHost = null
var _session: Object = null


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   %s" % what)
	else:
		_failures.append(what)
		print("  FAIL %s" % what)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("PROBE FAIL: scenes/Main.tscn did not load")
		get_tree().quit(1)
		return
	_main = packed.instantiate() as Control
	_main.name = "Main"
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	GameState.set_mode(GameState.Mode.COMMUNITY)
	await get_tree().process_frame

	_session = ServiceLocator.get_service(&"community_planner")
	_check(_session != null, "the real planner session is registered by CommunityRoot")
	if _session == null:
		_report()
		return
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(bool(_session.call("is_active")), "the real session opens from the Plan community action")
	_host = CommunityPlannerHudHost.find_registered()
	_check(_host != null and _host.is_bound(), "the real HUD host binds to the real session")
	if _host == null:
		_report()
		return
	var hud := _host.get_hud()
	var tips := hud.get_tips()
	_check(tips.get_tip_id() == &"draw_area", "the real session starts on draw an area")
	_check(tips.visible, "the first tip is visible")
	await _shot("cp54_followup_720p_tips_area.png")

	# Milestone 1: the session publishes steps[area].done once the boundary is closed.
	_check(
		bool(_session.call("request_planner_action", &"load_plan", {"plan": _closed_plan_snapshot()})),
		"a closed plan loads through the real session"
	)
	await get_tree().process_frame
	var snapshot: Dictionary = _session.call("get_planner_snapshot")
	var steps: Array = snapshot.get("steps", [])
	_check(not steps.is_empty() and bool((steps[0] as Dictionary).get("done", false)),
		"the session publishes steps[area].done for a closed boundary")
	_check(tips.get_tip_id() == &"accept_entry", "the published area flag advances to accept an entry")
	await _shot("cp54_followup_720p_tips_access.png")

	# Milestone 2: the session publishes no accepted entry, so moving to Streets must
	# not claim one (a generated street network is not an entry).
	_check(
		bool(_session.call("request_planner_action", &"select_step", {"step": &"streets"})),
		"Streets opens on the real session"
	)
	await get_tree().process_frame
	await get_tree().process_frame
	var access_done: bool = bool((steps[1] as Dictionary).get("done", true))
	_check(not access_done, "the session publishes no accepted entry yet")
	_check(tips.get_tip_id() == &"accept_entry", "moving past Access does not claim an accepted entry")
	_check(
		bool(_session.call("request_planner_action", &"select_pattern", {"pattern": &"curving"})),
		"a pattern is picked on the real session"
	)
	await get_tree().process_frame
	await _shot("cp54_followup_720p_tips_streets.png")

	# Milestone 3: Streets is not done either, so step order alone must not retire it.
	_check(
		bool(_session.call("request_planner_action", &"select_step", {"step": &"lots"})),
		"Lots opens on the real session"
	)
	await get_tree().process_frame
	_check(tips.get_tip_id() == &"accept_entry", "moving past Streets does not retire the tip")
	_check(tips.visible, "the tip stays until an entry is accepted or the player skips")

	# Skip persists across a host rebuild inside this app session.
	_session.call("request_planner_action", &"load_plan", {"plan": _closed_plan_snapshot()})
	await get_tree().process_frame
	tips.reset()
	_host.refresh()
	_check(tips.visible, "a fresh plan shows the tips again")
	tips.dismiss()
	_check(PlannerTips.is_dismissed_for_session(), "Skip is remembered for the app session")
	_host.free()
	_check(CommunityPlannerHudHost.ensure_for_session(_session), "a rebuilt host binds the same real session")
	_host = CommunityPlannerHudHost.find_registered()
	var fresh: PlannerTips = null
	if _host != null:
		_check(not _host.get_hud().get_tips().visible,
			"the rebuilt host keeps the session's dismissal")
		# Reduced motion settles immediately on the real snapshot.
		PlannerTips.reset_session_memory()
		fresh = _host.get_hud().get_tips()
		fresh.reset()
		_host.get_hud().set_reduced_motion(true)
		_host.refresh()
		await get_tree().process_frame
		_check(fresh.visible, "reduced motion still shows the tip")
		_check(not fresh.is_fade_running(), "reduced motion starts no tween")
		_check(is_equal_approx(fresh.modulate.a, 1.0), "reduced motion is opaque at once")
		await _shot("cp54_followup_720p_reduced_motion.png")
		_host.get_hud().set_reduced_motion(false)

	# 720p layout with the real district bar reserved.
	_host.get_hud().set_bottom_inset(40.0)
	_host.get_hud().layout_for_size(Vector2(WINDOW))
	await get_tree().process_frame
	var panels := _host.get_hud().get_panel_rects()
	var inside := true
	for panel in panels:
		if panel.position.x < -0.5 or panel.position.y < -0.5 \
				or panel.end.x > float(WINDOW.x) + 0.5 or panel.end.y > float(WINDOW.y) + 0.5:
			inside = false
	_check(inside, "every docked panel is on screen at 720p")
	var content := panels[4]
	if fresh != null:
		var tips_rect := Rect2(fresh.position, fresh.size)
		_check(tips_rect.end.y <= content.position.y + 0.5, "the tips clear the bottom panel")
	_check(_host.get_hud().get_commit_button().get_global_rect().end.y <= content.end.y + 0.5,
		"the footer stays inside the bottom panel")
	_report()


func _closed_plan_snapshot() -> Dictionary:
	var plan := CommunityPlan.new()
	var points: Array[Vector2] = [
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40),
	]
	for index in points.size():
		var edge := CommunityEdge.new()
		edge.start = points[index]
		edge.end = points[(index + 1) % points.size()]
		plan.edges.append(edge)
	plan.sanitise()
	return plan.to_snapshot()


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var texture := get_viewport().get_texture()
	if texture == null:
		_failures.append("no viewport texture for %s" % file_name)
		return
	var image := texture.get_image()
	if image == null:
		_failures.append("no image for %s" % file_name)
		return
	var err := image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
	if err != OK:
		_failures.append("save_png failed for %s (%d)" % [file_name, err])
	else:
		_shots.append(file_name)
		print("  shot %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])


func _report() -> void:
	print("PROBE shots: %s" % ", ".join(_shots))
	if _failures.is_empty():
		print("PROBE PASS cp54_followup_real_session")
		get_tree().quit(0)
		return
	for failure in _failures:
		print("PROBE FAILURE: %s" % failure)
	print("PROBE FAIL cp54_followup_real_session")
	get_tree().quit(1)
