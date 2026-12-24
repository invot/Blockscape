extends Node
## The new controls over a fixture session, for layout only. Args: percent, out dir.
const Fixture := preload("res://tests/test_bm7_3_h.gd")

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var percent := int(OS.get_cmdline_user_args()[1])
	var out := OS.get_cmdline_user_args()[2]
	get_window().content_scale_factor = percent / 100.0
	var session := Fixture.FakeSession.new()
	var state: Dictionary = Fixture._state()
	state.merge({"selected": {"w": 8.0, "d": 6.0, "floors": 2, "shape": "box", "roof": "gable", "windows": "auto"},
		"windows": [&"auto"], "styles": [&"cottage"], "materials": [&"paint"], "name": "Fixture", "can_build": true,
		"attachments": [{"id": 4, "type": "deck", "label": "Raised deck", "status": "ok"},
			{"id": 7, "type": "balcony", "label": "Juliet", "status": "lost"}]}, true)
	session.state = state
	var hud := BlockBuilderHud.new()
	add_child(hud)
	hud.bind_session(session)
	await _frames(10)
	hud.show_tab(&"exterior")
	var entries: Node = hud.find_child("AttachEntries", true, false)
	entries.call(&"open", &"porch")
	await _shot(out, "exterior_%d" % percent)
	var porch: Dictionary = Fixture._porch(true)
	porch["issues"] = [{"code": "no_way_down", "severity": "blocking", "reason": "There is no room for steps.", "remedy": "Turn them to a side."}]
	state["selected"] = {}
	state["attachment"] = porch
	state["paints"] = []
	for id: StringName in BlockPlan.PAINTS:
		state["paints"].append({"id": id, "color": BuildingMaterials.ALBEDO.get(id, Color.WHITE)})
	session.changed.emit()
	await _shot(out, "shape_%d" % percent)
	var panel: Node = hud.find_child("AttachPanel", true, false)
	panel.call(&"show_tab", "finish")
	panel.get("finish").call(&"open", "post")
	await _shot(out, "finish_%d" % percent)
	state["attachment"] = {}
	session.changed.emit()
	await _shot(out, "lost_%d" % percent)
	get_tree().quit()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(out: String, id: String) -> void:
	await _frames(15)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_jpg(out.path_join(id + ".jpg"), 0.85)
	print("SHOT ", id)
