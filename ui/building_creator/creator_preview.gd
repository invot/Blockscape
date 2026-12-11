extends Node
## Dev-only windowed preview for the Building Creator HUD shell (BC1.4, BC4.5).
##
##   "$(bash scripts/godot.sh)" --path . res://ui/building_creator/creator_preview.tscn
##
## Mounts Main, binds a fake live-lot session and leaves the shell on screen for a
## visual check. It is not part of the shipped HUD; BC2.1 replaces the fake with the
## real Studio session. Run it with --quit-after to make a finite windowed check.
##
## BC4.5 fills the fixture catalog for all seven tabs, with swatches on Finishes,
## controls on Exterior Details, and a selected opening whose anchor is blocked.
##
## This is a scene, not a `-s` script: a `-s` main loop compiles its dependencies
## before the autoloads exist, and the host names ServiceLocator.

class PreviewSession:
	extends RefCounted
	signal editor_state_changed

	const TAB_ORDER: Array[StringName] = [
		&"structure", &"roofs", &"openings", &"finishes", &"details", &"site", &"templates"
	]

	var snapshot := {
		"session_mode": &"live_lot",
		"tab_id": &"structure",
		"tool_id": &"block",
		"story_id": &"story_2",
		"tool_state": {},
		"stories": [
			{"id": &"story_1", "label": "1", "height_m": 3.6},
			{"id": &"story_2", "label": "2", "height_m": 2.8},
			{"id": &"story_3", "label": "3", "height_m": 2.8, "linked": true, "linked_count": 4},
			{"id": &"story_4", "label": "4", "height_m": 2.8, "linked": true, "linked_count": 4},
			{"id": &"story_5", "label": "5", "height_m": 3.2},
		],
		"selection": {
			"kind": &"component",
			"id": &"opening_2",
			"story_id": &"story_2",
			"label": "Window · 1.20 × 1.50 m",
			"anchor_blocked": true,
			"anchor_reason": "The wall that held this window was resized.",
			"rows": [
				{"label": "Width", "value": 1.2, "unit": "m"},
				{"label": "Height", "value": 1.5, "unit": "m"},
				{"label": "Sill", "value": 0.9, "unit": "m", "tone": 2},
				{"label": "Story", "value": "Story 2"},
			],
			"actions": [
				{
					"id": &"reattach_anchor",
					"label": "Reattach anchor",
					"hint": "Pick the wall this window belongs to.",
				},
				{
					"id": &"remove_anchor",
					"label": "Remove opening",
					"hint": "Delete the window and its trim.",
					"tone": 3,
				},
			],
		},
		"catalog": {
			&"structure": [
				{"id": &"block", "label": "Block", "icon": &"ti-square-rounded", "family": &"shell", "hint": "Drag a rectangle on the active story"},
				{"id": &"wall", "label": "Full wall", "icon": &"ti-square", "family": &"shell", "hint": "Draw a full-height wall; a closed outline needs it"},
				{"id": &"arc", "label": "Arc wall", "icon": &"ti-vector-bezier-2", "family": &"shell", "hint": "Two anchors, then pull the middle handle"},
				{"id": &"platform", "label": "Split level", "icon": &"ti-resize", "family": &"platform", "hint": "Drag a pad, then step it in 0.2 m levels"},
			],
			&"roofs": [
				{"id": &"gable", "label": "Gable", "icon": &"ti-home-2", "family": &"pitched", "hint": "Ridge along the long axis"},
				{"id": &"hip", "label": "Hip", "icon": &"ti-home", "family": &"pitched", "hint": "Four slopes to a ridge"},
				{"id": &"shed", "label": "Shed", "icon": &"ti-trending-up", "family": &"flat", "hint": "A single slope"},
				{"id": &"parapet", "label": "Flat / parapet", "icon": &"ti-square", "family": &"flat", "hint": "Flat cap with a raised edge"},
			],
			&"openings": [
				{"id": &"window", "label": "Window", "icon": &"ti-square", "family": &"residential", "hint": "Cut a window into the selected wall"},
				{"id": &"door", "label": "Door", "icon": &"ti-square-rounded", "family": &"residential", "hint": "Residential entry with a trim frame"},
				{"id": &"storefront", "label": "Storefront", "icon": &"ti-building-store", "family": &"commercial", "hint": "Glazed commercial front"},
			],
			&"finishes": [
				{"id": &"stucco", "label": "Stucco", "icon": &"ti-droplet", "family": &"stucco", "swatch": "#e8e0d2", "hint": "Fine render · 1.20 m pattern"},
				{"id": &"siding", "label": "Siding", "icon": &"ti-droplet", "family": &"siding", "swatch": "#b9c4ae", "hint": "Horizontal boards · 0.20 m pattern"},
				{"id": &"brick", "label": "Brick", "icon": &"ti-droplet", "family": &"masonry", "swatch": "#b06a4f", "hint": "Running bond · 0.60 m pattern"},
				{"id": &"concrete", "label": "Concrete", "icon": &"ti-droplet", "family": &"concrete", "swatch": "#c9c9c4", "hint": "Board-formed panels · 1.80 m pattern"},
				{"id": &"glass", "label": "Curtain wall", "icon": &"ti-droplet", "family": &"glass", "swatch": "#9fc3d6", "hint": "Glass and mullions · 1.50 m pattern"},
			],
			&"details": [
				{
					"id": &"porch",
					"label": "Porch",
					"icon": &"ti-home",
					"family": &"porch",
					"hint": "A raised stoop with rails and posts",
					"controls": [
						{"id": "height", "label": "Height", "kind": "stepper", "unit": "m", "min": 2.0, "max": 8.0, "step": 0.1, "default": 3.0},
						{"id": "skirt", "label": "Foundation skirt", "kind": "toggle", "default": true},
						{"id": "bracket", "label": "Bracket", "kind": "select", "options": ["none", "wood", "steel"], "default": "wood"},
					],
				},
				{"id": &"rail", "label": "Rail", "icon": &"ti-arrows-horizontal", "family": &"rails", "hint": "A guard rail along an edge"},
				{"id": &"awning", "label": "Awning", "icon": &"ti-home-2", "family": &"shade", "hint": "A canvas awning over a door"},
			],
			&"site": [
				{"id": &"garage", "label": "Garage", "icon": &"ti-home", "family": &"garage", "hint": "Attached or detached; 7.5 m apron"},
				{"id": &"driveway", "label": "Driveway", "icon": &"ti-road", "family": &"access", "hint": "Drive from the curb to the garage"},
				{"id": &"parking", "label": "Parking", "icon": &"ti-parking", "family": &"parking", "hint": "Parking stamp at 45°, 60° or 90°"},
			],
			&"templates": [
				{"id": &"cottage_a", "label": "Cottage A", "icon": &"ti-building-cottage", "family": &"residential", "hint": "Two-storey cottage · saved design"},
				{"id": &"rowhouse_b", "label": "Rowhouse B", "icon": &"ti-building", "family": &"residential", "hint": "Three-storey rowhouse · saved design"},
			],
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
				var tab := StringName(str(payload.get("tab_id", snapshot["tab_id"])))
				snapshot["tab_id"] = tab
				var rows: Array = (snapshot["catalog"] as Dictionary).get(tab, [])
				if not rows.is_empty():
					snapshot["tool_id"] = (rows[0] as Dictionary)["id"]
				snapshot["tool_state"] = (
					{"status": &"blocked", "reason": "The active story has no wall face to host this detail."}
					if tab == &"details"
					else {}
				)
			&"select_tool":
				snapshot["tool_id"] = payload.get("tool_id", snapshot["tool_id"])
			&"select_story":
				snapshot["story_id"] = payload.get("story_id", snapshot["story_id"])
			&"set_property":
				pass
			&"selection_action":
				var selection: Dictionary = snapshot["selection"]
				if StringName(str(payload.get("action_id", &""))) == &"reattach_anchor":
					selection["anchor_blocked"] = false
					selection["actions"] = [
						{
							"id": &"remove_anchor",
							"label": "Remove opening",
							"hint": "Delete the window and its trim.",
							"tone": 3,
						},
					]
					snapshot["selection"] = selection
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
	# The project canvas is 1600 x 900. A layout override drives the same HUD at a
	# laptop or desktop logical size for a windowed smoke of both layouts.
	#   ... creator_preview.tscn -- --layout=1280x720
	var layout := _parse_layout()
	if layout != Vector2.ZERO:
		get_window().content_scale_size = Vector2i(int(layout.x), int(layout.y))
		host.layout_for_size(layout)
	else:
		host.layout_for_size(get_viewport().get_visible_rect().size)
	await get_tree().process_frame
	await get_tree().process_frame
	# Optional capture of a named tab, for a later wave's visual check:
	#   ... creator_preview.tscn --quit-after 24 -- --tab=finishes
	for argument in OS.get_cmdline_user_args():
		var text := str(argument)
		if text.begins_with("--tab="):
			var tab := StringName(text.trim_prefix("--tab="))
			host.get_hud().select_tab(tab)
			await get_tree().process_frame
			await get_tree().process_frame
	# Optional capture of a collapsed or expanded catalog:
	#   ... -- --collapse
	if OS.get_cmdline_user_args().has("--collapse"):
		host.get_hud().set_catalog_collapsed(true)
		await get_tree().process_frame
	if OS.get_cmdline_user_args().has("--diag"):
		var hud := host.get_hud()
		var rects := hud.get_panel_rects()
		var catalog: Rect2 = rects[2]
		print(
			"BC45 DIAG viewport=%s catalog=%s fit=%.1f panel=%.1f family=%d tools=%d" % [
				str(get_viewport().get_visible_rect().size),
				str(catalog),
				hud.catalog_fit_height(catalog.size.x),
				hud.get_panel_controls().get_preferred_height(catalog.size.x - 28.0),
				hud.get_family_ids().size(),
				hud.get_visible_tools(),
			]
		)

	# Movie capture runs a fixed number of frames and then frees what it made, so
	# the recording exits clean instead of leaking the preview tree.
	var capture := _int_arg("--frames=")
	if capture > 0:
		for _frame in capture:
			await get_tree().process_frame
		# A windowed still for the report. Movie Maker records this project's
		# 1600 x 900 base canvas, not the window, so a direct frame is truer.
		var shot := _string_arg("--shot=")
		if not shot.is_empty():
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			image.save_png(_global_path(shot))
		host.unbind_session()
		if main != null and is_instance_valid(main):
			main.free()
		if host != null and is_instance_valid(host):
			host.free()
		get_tree().quit(0)


func _string_arg(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		var text := str(argument)
		if text.begins_with(prefix):
			return text.trim_prefix(prefix)
	return ""


func _global_path(path: String) -> String:
	if path.is_absolute_path():
		return path
	return ProjectSettings.globalize_path("res://" + path)


func _parse_layout() -> Vector2:
	for argument in OS.get_cmdline_user_args():
		var text := str(argument)
		if not text.begins_with("--layout="):
			continue
		var parts := text.trim_prefix("--layout=").split("x")
		if parts.size() == 2:
			return Vector2(maxf(float(int(parts[0])), 480.0), maxf(float(int(parts[1])), 320.0))
	return Vector2.ZERO


func _int_arg(prefix: String) -> int:
	for argument in OS.get_cmdline_user_args():
		var text := str(argument)
		if text.begins_with(prefix):
			return int(text.trim_prefix(prefix))
	return 0
