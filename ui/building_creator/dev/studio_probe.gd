extends Control
## BC4.5.fix dev probe — the real Main entry, the real Studio, the real HUD.
##
## Run windowed:
##   "$(bash scripts/godot.sh)" --path . res://ui/building_creator/dev/studio_probe.tscn
##
## It instantiates Main.tscn, opens the Studio through the same `edit_shell`
## action the Build sheet sends, adds 19 floors (20 stories, many blocking
## issues), arms a roof tool and switches tabs to prove the strip survives, then captures
## 1280 x 720 and 1920 x 1080 frames. Frames land in
## agent-runs/building-creator/wave-5/. This scene is verification tooling, not
## part of the game; it is not referenced by Main or any .tscn.

const SHOT_DIR := "res://agent-runs/building-creator/wave-5/"
const COMPACT := Vector2i(1280, 720)
const WIDE := Vector2i(1920, 1080)

## Untyped on purpose: this dev probe must not make ui/ depend on systems/.
var _studio = null
var _hud: BuildingCreatorHud = null
var _host: BuildingCreatorHudHost = null
var _failed := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	print("PROBE boot")
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		_fail("Main.tscn did not load")
		_finish()
		return
	add_child(packed.instantiate())
	await _frames(30)
	EventBus.action_requested.emit(&"edit_shell", null)
	await _frames(30)
	_studio = _find_studio()
	if _studio == null:
		_fail("the Studio did not open from edit_shell")
		_finish()
		return
	var host := BuildingCreatorHudHost.find_registered()
	_host = host
	if host == null or host.get_hud() == null:
		_fail("the HUD host did not bind")
		_finish()
		return
	_hud = host.get_hud()
	var session: Variant = _studio.get_session()
	if session == null:
		_fail("the Studio has no session")
		_finish()
		return
	print("PROBE studio_open session=%s" % str(session != null))

	# 20 stories: the review's D6 case, 19 blocking issues plus their footprints.
	for index in 19:
		session.add_floor(2.8)
	await _frames(8)
	print("PROBE stories=%d issues=%d" % [session.story_rows().size(), session.issues.size()])

	# D1: every feature tab must render its descriptors.
	var counts: Array[String] = []
	for tab_id in CreatorCatalog.TAB_IDS:
		_hud.select_tab(tab_id)
		await _frames(2)
		counts.append("%s=%d" % [str(tab_id), _hud.get_visible_tools()])
	print("PROBE tabs %s" % " ".join(counts))

	# D1b: a roof tool stays named and keeps its strip on the Structure tab.
	session.select_tool(&"gable")
	await _frames(4)
	_hud.select_tab(&"structure")
	await _frames(6)
	var title_after := _hud.get_tool_state_text()
	var hint_after := _hud.get_panel_controls().get_hint_text()
	var label_ok := title_after == "Gable"
	var hint_ok := hint_after.contains("Gable")
	_check(label_ok, "tool label survives the tab switch: %s" % title_after)
	_check(hint_ok, "tool hint survives the tab switch: %s" % hint_after)

	# D7 + D6: logical layout fills the window; the side panel bounds 20 stories.
	get_window().size = COMPACT
	await _frames(20)
	print("PROBE compact scale=%s last=%s" % [
		str(get_viewport().get_final_transform().get_scale()), str(_hud.get_last_viewport())
	])
	print("PROBE side height=%.1f min=%.1f content=%.1f scroll=%.1f" % [
		_hud.get_side_panel_height(),
		_hud.get_side_min_height(),
		_hud.get_side_content_height(),
		_hud.get_side_scroll_height(),
	])
	_check(
		_hud.get_side_min_height() <= _hud.get_side_panel_height() + 0.5,
		"the side panel stays inside its designed height"
	)
	_check(
		_hud.get_side_content_height() > _hud.get_side_scroll_height(),
		"the 20-story context column scrolls"
	)
	_check(
		_hud.get_last_viewport().is_equal_approx(Vector2(1600, 900)),
		"the HUD lays out the 1600 x 900 canvas at 1280 x 720"
	)
	await _capture("BC4.5.fix.compact.png")

	# D3/D5: a finished paint tool exposes its swatches and live controls.
	session.select_tool(&"stucco_fine")
	await _frames(6)
	_hud.select_tab(&"finishes")
	await _frames(6)
	var panel := _hud.get_panel_controls()
	var swatches := panel.get_swatch_ids()
	print("PROBE swatches=%d chosen=%s state=%s" % [
		swatches.size(), str(_hud.get_chosen_finish()), panel.get_state_text()
	])
	_check(swatches.size() > 1, "the Finishes tab renders swatch buttons")

	# D3, live: a swatch and a scope chip must reach the session's controls.
	if swatches.size() > 1:
		var target := swatches[1]
		panel.get_swatch_button(target).pressed.emit()
		await _frames(6)
		var controls := _control_values(session.get_editor_snapshot())
		print("PROBE finish_after=%s controls=%s" % [str(target), str(controls)])
		_check(
			StringName(str(controls.get("finish", &""))) == target,
			"the swatch reached the session's finish control"
		)
		panel.get_scope_button(&"perimeter").pressed.emit()
		await _frames(6)
		controls = _control_values(session.get_editor_snapshot())
		_check(
			StringName(str(controls.get("paint_scope", &""))) == &"perimeter",
			"the scope chip reached the session's paint_scope control"
		)

	get_window().size = WIDE
	await _frames(20)
	print("PROBE wide scale=%s last=%s" % [
		str(get_viewport().get_final_transform().get_scale()), str(_hud.get_last_viewport())
	])
	_check(
		_hud.get_last_viewport().is_equal_approx(Vector2(1600, 900)),
		"the HUD lays out the 1600 x 900 canvas at 1920 x 1080"
	)
	await _capture("BC4.5.fix.wide.png")

	# A finish *tile* arms a new finish and resets the scope in the session. The
	# HUD must follow the published values, not keep the old ring and chip.
	session.select_tool(&"stucco_coarse")
	await _frames(6)
	var tile_values := _control_values(session.get_editor_snapshot())
	print("PROBE finish_tile chosen=%s scope=%s controls=%s" % [
		str(_hud.get_chosen_finish()), str(_hud.get_paint_scope()), str(tile_values)
	])
	_check(
		StringName(str(tile_values.get("finish", &""))) == _hud.get_chosen_finish(),
		"the ring follows an armed finish tile"
	)
	_check(
		StringName(str(tile_values.get("paint_scope", &""))) == _hud.get_paint_scope(),
		"the scope chip follows the session after a finish tile"
	)

	# BC5: the Openings Door publishes Trim, Frame and Glass with `options` but no
	# `kind`. Each one must build a real select, take a non-default choice in the
	# session, and still show it after a forced HUD refresh.
	var opening_ids := _catalog_ids(session.get_editor_snapshot(), &"openings")
	if opening_ids.has(&"door"):
		_hud.select_tab(&"openings")
		await _frames(6)
		session.select_tool(&"door")
		await _frames(6)
		var door_defaults := _control_values(session.get_editor_snapshot())
		var door_selects: int = await _prove_dropdowns(session, &"door")
		print("PROBE dropdown tab=openings tool=door selects=%d" % door_selects)
		_check(door_selects >= 3, "the Door renders Trim, Frame and Glass as selects")
		_host.refresh()
		await _frames(2)
		var door_values := _control_values(session.get_editor_snapshot())
		print("PROBE door trim=%s frame=%s glass=%s" % [
			str(door_values.get("trim", "")),
			str(door_values.get("frame", "")),
			str(door_values.get("glass", "")),
		])
		for control_id in [&"trim", &"frame", &"glass"]:
			var key := str(control_id)
			var shown := _hud.get_panel_controls().get_control_node(control_id) as OptionButton
			_check(
				str(door_values.get(key, "")) != str(door_defaults.get(key, "")),
				"Door/%s uses a non-default choice" % key
			)
			_check(
				shown != null and shown.get_item_text(shown.selected) == str(door_values.get(key, "")),
				"Door/%s displays the session value after a refresh" % key
			)
		await _capture_dropdown(session, &"door", "BC5.openings.door.png")
	else:
		_fail("the real Studio published the Door opening")

	# D11: Details and Site publish PackedStringArray options. Arm every Details
	# tool and the first Site tool; every select must build its items, and a
	# non-default choice must reach the session's control and stay displayed.
	var details := _catalog_ids(session.get_editor_snapshot(), &"details")
	_hud.select_tab(&"details")
	await _frames(6)
	var details_proven := 0
	for tool_id in details:
		var count: int = await _prove_dropdowns(session, tool_id)
		details_proven += count
		print("PROBE dropdown tab=details tool=%s selects=%d" % [str(tool_id), count])
	_check(details_proven > 0, "the Details tools render packed option lists")
	if not details.is_empty():
		await _capture_dropdown(session, details[0], "BC4.5.dropdown.fix.details.png")
	else:
		_fail("the real Studio published no Details tool")

	var site_ids := _catalog_ids(session.get_editor_snapshot(), &"site")
	if not site_ids.is_empty():
		_hud.select_tab(&"site")
		await _frames(6)
		var site_count: int = await _prove_dropdowns(session, site_ids[0])
		print("PROBE dropdown tab=site tool=%s selects=%d" % [str(site_ids[0]), site_count])
		_check(site_count > 0, "the first Site tool renders its packed option list")
		await _capture_dropdown(session, site_ids[0], "BC4.5.dropdown.fix.site.png")
	else:
		_fail("the real Studio published no Site tool")
	_finish()


## Arm one feature tool and choose a non-default value in every select it
## publishes. Each choice must reach the session's feature_controls and survive
## the HUD refresh. Returns how many selects were proven.
func _prove_dropdowns(session: Variant, tool_id: StringName) -> int:
	session.select_tool(tool_id)
	await _frames(4)
	var controls: Array = session.get_editor_snapshot().get("feature_controls", [])
	var proven := 0
	for raw in controls:
		if not (raw is Dictionary):
			continue
		var control: Dictionary = raw
		if not _is_select(control):
			continue
		var texts := _option_texts(control.get("options", null))
		if texts.is_empty():
			continue
		var control_id := StringName(str(control.get("id", &"")))
		var current := str(control.get("value", control.get("default", "")))
		var node := _hud.get_panel_controls().get_control_node(control_id) as OptionButton
		_check(node != null, "%s/%s builds its OptionButton" % [str(tool_id), str(control_id)])
		if node == null:
			continue
		_check(
			node.item_count == texts.size(),
			"%s/%s shows all %d options" % [str(tool_id), str(control_id), texts.size()]
		)
		var chosen := _non_default_index(node, current)
		_check(chosen >= 0, "%s/%s has a non-default option" % [str(tool_id), str(control_id)])
		if chosen < 0:
			continue
		var chosen_text := node.get_item_text(chosen)
		node.select(chosen)
		node.item_selected.emit(chosen)
		await _frames(4)
		var after := _control_values(session.get_editor_snapshot())
		_check(
			str(after.get(str(control_id), "")) == chosen_text,
			"%s/%s accepted %s" % [str(tool_id), str(control_id), chosen_text]
		)
		_host.refresh()
		await _frames(2)
		var shown := _hud.get_panel_controls().get_control_node(control_id) as OptionButton
		_check(
			shown != null and shown.get_item_text(shown.selected) == chosen_text,
			"%s/%s displays %s after a refresh" % [str(tool_id), str(control_id), chosen_text]
		)
		_check(shown == node, "%s/%s keeps its widget across a refresh" % [str(tool_id), str(control_id)])
		proven += 1
	return proven


func _capture_dropdown(session: Variant, tool_id: StringName, file_name: String) -> void:
	session.select_tool(tool_id)
	await _frames(6)
	for raw in session.get_editor_snapshot().get("feature_controls", []):
		if not (raw is Dictionary):
			continue
		var control: Dictionary = raw
		if not _is_select(control):
			continue
		var control_id := StringName(str(control.get("id", &"")))
		var node := _hud.get_panel_controls().get_control_node(control_id) as OptionButton
		if node == null or node.item_count < 2:
			continue
		var default_value := str(control.get("default", ""))
		var shown_text := node.get_item_text(node.selected) if node.selected >= 0 else ""
		if shown_text == default_value:
			var chosen := _non_default_index(node, default_value)
			if chosen < 0:
				continue
			node.select(chosen)
			node.item_selected.emit(chosen)
			await _frames(8)
			shown_text = node.get_item_text(chosen)
		print("PROBE dropdown_shot=%s tool=%s option=%s value=%s declared_default=%s" % [
			file_name, str(tool_id), str(control_id), shown_text,
			default_value if not default_value.is_empty() else "none"
		])
		await _capture(file_name)
		return
	_fail("no dropdown to capture for %s" % str(tool_id))


## A published select: an explicit kind wins, otherwise a legacy descriptor with
## an option list is one (the Door's Trim, Frame and Glass).
func _is_select(control: Dictionary) -> bool:
	var declared := str(control.get("kind", ""))
	if not declared.is_empty():
		return declared == "select"
	var raw: Variant = control.get("options", null)
	return raw is Array or raw is PackedStringArray


func _option_texts(raw: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if raw is PackedStringArray:
		return raw as PackedStringArray
	if raw is Array:
		for option in raw as Array:
			out.append(str(option))
	return out


## The last item whose text differs from the current value, or -1 when the list
## has no other choice.
func _non_default_index(node: OptionButton, current: String) -> int:
	for offset in node.item_count:
		var index := node.item_count - 1 - offset
		if node.get_item_text(index) != current:
			return index
	return -1


## Tool ids for one tab, in catalog order. feature_catalog fills the feature tabs;
## catalog supplies a legacy session.
func _catalog_ids(snapshot: Dictionary, tab: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for key in ["feature_catalog", "catalog"]:
		var raw: Variant = snapshot.get(key, {})
		if not (raw is Dictionary):
			continue
		var rows: Variant = (raw as Dictionary).get(tab, [])
		if not (rows is Array):
			continue
		for row in rows as Array:
			if not (row is Dictionary):
				continue
			var tool_id := StringName(str((row as Dictionary).get("id", &"")))
			if tool_id != &"" and not out.has(tool_id):
				out.append(tool_id)
	return out


func _control_values(snapshot: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in snapshot.get("feature_controls", []):
		if raw is Dictionary:
			var row: Dictionary = raw
			out[str(row.get("id", ""))] = row.get("value", null)
	return out


func _find_studio():
	var found := find_children("*", "BuildingStudio", true, false)
	if found.is_empty():
		return null
	return found[0]


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(SHOT_DIR + file_name)
	var error := image.save_png(path)
	print("PROBE shot=%s size=%s error=%d" % [path, str(image.get_size()), error])
	_check(error == OK, "saved %s" % file_name)


func _check(ok: bool, label: String) -> void:
	print("PROBE %s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_failed += 1


func _fail(label: String) -> void:
	_check(false, label)


func _finish() -> void:
	print("PROBE done failures=%d" % _failed)
	await _frames(3)
	get_tree().quit(0 if _failed == 0 else 1)
