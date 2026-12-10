extends Node
## Dev-only windowed preview for the Building Creator HUD shell (BC1.4, lane H).
##
##   "$(bash scripts/godot.sh)" --path . res://ui/building_creator/creator_preview.tscn
##
## Mounts Main, binds a fake live-lot session and leaves the shell on screen for a
## visual check. It is not part of the shipped HUD; BC2.1 replaces the fake with the
## real Studio session. Run it with --quit-after to make a finite windowed check.
##
## This is a scene, not a `-s` script: a `-s` main loop compiles its dependencies
## before the autoloads exist, and the host names ServiceLocator.

class PreviewSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot := {
		"session_mode": &"live_lot",
		"tab_id": &"structure",
		"tool_id": &"block",
		"story_id": &"story_2",
		"stories": [
			{"id": &"story_1", "label": "1", "height_m": 3.6},
			{"id": &"story_2", "label": "2", "height_m": 2.8},
			{"id": &"story_3", "label": "3", "height_m": 2.8, "linked": true},
			{"id": &"story_4", "label": "4", "height_m": 2.8, "linked": true},
			{"id": &"story_5", "label": "5", "height_m": 3.2},
		],
		"selection": {
			"kind": &"block",
			"label": "Block 2 · 8.0 × 6.0 m",
			"rows": [
				{"label": "Height", "value": "2.80 m"},
				{"label": "Floor area", "value": "48.0 m²", "tone": 1},
				{"label": "Setback", "value": "0.4 m short", "tone": 2},
			],
		},
		"catalog": {
			&"structure": [
				{"id": &"block", "label": "Block", "icon": &"ti-square-rounded", "hint": "Drag a rectangle"},
				{"id": &"wall", "label": "Wall", "icon": &"ti-square", "hint": "Draw a full wall"},
				{"id": &"half_wall", "label": "Half wall", "icon": &"ti-square", "hint": "Draw a half wall"},
				{
					"id": &"fence",
					"label": "Fence",
					"icon": &"ti-arrows-horizontal",
					"available": false,
					"hint": "Fences land with the structure module",
				},
			],
			&"roofs": [],
			&"openings": [],
			&"finishes": [],
			&"details": [],
			&"site": [],
			&"templates": [],
		},
		"issues": [
			{"severity": "advisory", "reason": "Side setback is 0.4 m short."},
			{"severity": "advisory", "reason": "Driveway apron is not yet connected."},
		],
		"estimated_cents": 4_825_000,
		"apply_quote": {"total_cents": 5_120_000, "revision": 7},
		"can_apply": true,
		"can_undo": true,
		"can_redo": false,
		"dirty": true,
	}

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		match action:
			&"select_tab":
				snapshot["tab_id"] = payload.get("tab_id", snapshot["tab_id"])
			&"select_tool":
				snapshot["tool_id"] = payload.get("tool_id", snapshot["tool_id"])
			&"select_story":
				snapshot["story_id"] = payload.get("story_id", snapshot["story_id"])
			&"acknowledge_advisories":
				snapshot["issues"] = []
			&"undo", &"redo", &"save_template":
				pass
			&"request_close", &"save_and_place", &"apply_lot":
				return true
			_:
				return false
		editor_state_changed.emit()
		return true


var _session: PreviewSession = null


func _ready() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		printerr("creator_preview: Main.tscn did not load")
		get_tree().quit(1)
		return
	var main := packed.instantiate()
	add_child(main)
	# Simulate the Studio entry: it hides the district HUD while a creator is open.
	# The creator host lives on its own layer, so it must stay readable.
	var district_hud := main.get_node_or_null("%HUD") as CanvasLayer
	if district_hud != null:
		district_hud.visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	var host := BuildingCreatorHudHost.find_registered()
	if host == null:
		host = BuildingCreatorHudHost.ensure(main)
	if host == null:
		printerr("creator_preview: no host to bind")
		get_tree().quit(1)
		return
	_session = PreviewSession.new()
	host.bind_session(_session)
	host.layout_for_size(get_viewport().get_visible_rect().size)
	await get_tree().process_frame
	await get_tree().process_frame
	# Optional capture of a tab whose tools land later:
	#   ... creator_preview.tscn --quit-after 24 -- --empty-tab
	if OS.get_cmdline_user_args().has("--empty-tab"):
		for _frame in 6:
			await get_tree().process_frame
		host.get_hud().select_tab(&"roofs")
		await get_tree().process_frame
		await get_tree().process_frame
	# Movie capture runs a fixed number of frames and then frees what it made, so
	# the recording exits clean instead of leaking the preview tree.
	var capture := _int_arg("--frames=")
	if capture > 0:
		for _frame in capture:
			await get_tree().process_frame
		host.unbind_session()
		if main != null and is_instance_valid(main):
			main.free()
		if host != null and is_instance_valid(host):
			host.free()
		get_tree().quit(0)


func _int_arg(prefix: String) -> int:
	for argument in OS.get_cmdline_user_args():
		var text := str(argument)
		if text.begins_with(prefix):
			return int(text.trim_prefix(prefix))
	return 0
