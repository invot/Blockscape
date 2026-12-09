extends SceneTree
## FU5 windowed QA driver. Lives outside the project on purpose: this run is
## read-only and the file is deleted after the captures.

var _gs: GDScript = null
var _world_refs: GDScript = null
var _stock: GDScript = null
var _schedule: GDScript = null
var _ghost_script: GDScript = null

var _scene: Control = null
var _bus: Node = null
var _locator: Node = null
var _overlays: Node = null
var _state: Node = null


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_bus = root.get_node_or_null("EventBus")
	_locator = root.get_node_or_null("ServiceLocator")
	_overlays = root.get_node_or_null("OverlayService")
	_state = root.get_node_or_null("GameState")
	_gs = load("res://core/GameState.gd") as GDScript
	_world_refs = load("res://scenes/WorldRefs.gd") as GDScript
	_stock = load("res://systems/building_editor/StockBlueprints.gd") as GDScript
	_schedule = load("res://data/ScheduleTable.gd") as GDScript
	_ghost_script = load("res://systems/building_editor/BuildingGhost.gd") as GDScript
	if _bus == null or _locator == null or _overlays == null or _state == null:
		print("DRIVER: autoloads missing")
		quit(1)
		return
	var opts := _opts()
	var mode := String(opts.get("mode", "layout"))
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("DRIVER: Main.tscn failed to load")
		quit(1)
		return
	_scene = packed.instantiate() as Control
	root.add_child(_scene)
	await _frames(50)
	var hud := _node("HUDRoot")
	if hud == null:
		print("DRIVER: no HUDRoot")
		quit(1)
		return
	match mode:
		"layout":
			await _layout(hud)
		"scale":
			await _scale(hud, int(opts.get("percent", "100")))
		"ghost":
			await _ghost()
		"citizen":
			await _citizen(hud)
		"economy":
			await _economy()
		"demo":
			await _demo(hud, opts)
		"mins":
			_mins(hud)
		"flyouts":
			await _flyouts(hud)
		"chipmin":
			await _chipmin(hud)
		_:
			await _shot("unexpected")
	quit(0)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _shot(short: String) -> void:
	await _frames(3)
	var texture := root.get_texture()
	if texture == null:
		print("SHOT %s: no root texture" % short)
		return
	var image := texture.get_image()
	if image == null:
		print("SHOT %s: no image" % short)
		return
	var path := "res://agent-runs/followups/FU5/%s.png" % short
	var error := image.save_png(path)
	print("SHOT %s %dx%d err=%d scale=%.2f" % [
		path, image.get_width(), image.get_height(), error, root.content_scale_factor
	])


# --- layout -----------------------------------------------------------------

func _layout(hud: Control) -> void:
	_report_rects(hud, "boot")
	await _shot("layout_boot")
	hud.get_chip().overview_requested.emit()
	await _frames(12)
	await _shot("modal_district_overview")
	var modal: Object = hud.get_modal_host()
	if modal != null:
		modal.call("close")
	await _frames(8)
	var scenario: Object = hud.get_scenario_hud()
	if scenario != null:
		scenario.call("open_picker")
		await _frames(12)
		await _shot("modal_scenario_picker")
		var picker: Variant = scenario.get("_picker")
		if picker is CanvasItem:
			(picker as CanvasItem).visible = false
	_state.call("set_mode", _gs.Mode.DATA)
	await _frames(20)
	await _shot("data_mode_boot")
	_overlays.call("toggle_overlay", &"noise")
	await _frames(40)
	_report_legend(hud, &"noise")
	await _shot("data_noise")
	_overlays.call("toggle_overlay", &"land_value")
	await _frames(40)
	_report_legend(hud, &"land_value")
	await _shot("data_land_value")


func _scale(hud: Control, percent: int) -> void:
	var settings: Object = hud.call("get_settings")
	settings.set("settings_path", "user://fu5_scale_tmp.cfg")
	settings.call("set_ui_scale", percent)
	await _frames(30)
	print("SCALE requested=%d chosen=%d effective=%d factor=%.3f hud=%dx%d" % [
		percent,
		int(settings.call("get_ui_scale")),
		int(settings.call("get_effective_ui_scale")),
		root.content_scale_factor,
		int(hud.size.x),
		int(hud.size.y),
	])
	_report_rects(hud, "scale_%d" % percent)
	await _shot("scale_%d" % percent)
	settings.call("set_ui_scale", 100)


func _report_rects(hud: Control, label: String) -> void:
	var names := [
		"DistrictStatusChip", "UtilityBar", "FlyoutDrawer", "BottomBar",
	]
	var rects: Dictionary = {}
	for node_name in names:
		var node := hud.get_node_or_null(NodePath(String(node_name)))
		if node is Control and (node as Control).is_visible_in_tree():
			rects[node_name] = (node as Control).get_global_rect()
	var bar := hud.get_node_or_null(^"ToolOptionsBar")
	if bar != null and bar.has_method("get_bar_rect"):
		var bar_rect: Rect2 = bar.call("get_bar_rect")
		if bar_rect.size.x > 0.0:
			rects["ToolOptionsBar"] = bar_rect
	var scenario: Object = hud.call("get_scenario_hud")
	if scenario != null:
		var panel: Node = scenario.get_node_or_null(^"ScenarioPanel")
		if panel is Control and (panel as Control).is_visible_in_tree():
			rects["ScenarioPanel"] = (panel as Control).get_global_rect()
	var parts := PackedStringArray()
	for key in rects.keys():
		var r: Rect2 = rects[key]
		parts.append("%s=(%d,%d %dx%d)" % [
			key, int(r.position.x), int(r.position.y), int(r.size.x), int(r.size.y)
		])
	print("RECTS %s %s" % [label, " ".join(parts)])
	if rects.has("ToolOptionsBar"):
		for other in ["FlyoutDrawer", "BottomBar"]:
			if rects.has(other):
				var overlap: Rect2 = (rects["ToolOptionsBar"] as Rect2).intersection(
					rects[other] as Rect2
				)
				print("OVERLAP ToolOptionsBar vs %s = %d px2" % [
					other, int(overlap.get_area())
				])


func _report_legend(hud: Control, id: StringName) -> void:
	var mini: Object = hud.call("get_mini_map")
	if mini == null:
		print("LEGEND %s: no minimap" % id)
		return
	var legend: Object = mini.call("get_legend_chip")
	if legend == null:
		print("LEGEND %s: no chip" % id)
		return
	print("LEGEND id=%s text=%s state=%s showing=%s swatch=%s" % [
		id, legend.call("get_legend_text"), legend.call("get_state_text"),
		str(legend.call("is_showing_data")), str(legend.call("get_swatch_texture") != null)
	])


# --- ghost ------------------------------------------------------------------

func _ghost() -> void:
	var refs: Object = _world_refs.get("current")
	if refs == null or refs.get("camera") == null or refs.get("world") == null:
		print("GHOST: no world refs")
		return
	var camera: Node3D = refs.get("camera")
	camera.call("set_view", Vector3(0.0, 0.0, 0.0), 0.0, 28.0, 26.0)
	await _frames(20)
	var blueprint: Object = _stock.default_blueprint()
	var registry: Variant = _locator.call("get_service", &"buildings")
	var ghost: Node3D = _ghost_script.new()
	ghost.name = "FU5Ghost"
	(refs.get("world") as Node3D).add_child(ghost)
	ghost.call("setup", refs.get("world"), blueprint, registry)
	ghost.call("update", {"valid": true, "transform": Transform3D(Basis(), Vector3.ZERO)})
	await _frames(10)
	await _shot("ghost_valid")
	ghost.call("update", {"valid": false, "transform": Transform3D(Basis(), Vector3.ZERO)})
	await _frames(10)
	await _shot("ghost_invalid")
	print("GHOST blueprint=%s registry=%s" % [
		blueprint.get("id") if blueprint != null else "null",
		"yes" if registry != null else "no",
	])


# --- citizen ----------------------------------------------------------------

func _citizen(hud: Control) -> void:
	var refs: Object = _world_refs.get("current")
	if refs != null and refs.get("camera") != null:
		(refs.get("camera") as Node3D).call("set_view", Vector3.ZERO, 0.0, 55.0, 160.0)
	var sim: Variant = _locator.call("get_service", &"sim")
	if sim == null:
		print("CITIZEN: no sim service")
		return
	sim.call("configure", 64, 16)
	var household: int = sim.call("add_household", 0, 2)
	var index: int = sim.call(
		"add_agent", household, 0, 1, _schedule.AgeGroup.ADULT, 2, 7000
	)
	var inspector: Variant = sim.call("get_inspectable", index)
	print("CITIZEN index=%d valid=%s" % [
		index, str(inspector.call("is_valid")) if inspector != null else "null"
	])
	_bus.emit_signal("selection_changed", inspector)
	await _frames(25)
	var card: Control = hud.call("get_citizen_card")
	print("CITIZEN card_mounted=%s visible=%s rect=%s" % [
		str(card != null), str(card.visible if card != null else false),
		str(card.get_global_rect() if card != null else Rect2()),
	])
	await _shot("citizen_card")


# --- economy ----------------------------------------------------------------

func _economy() -> void:
	var economy: Variant = _locator.call("get_service", &"economy")
	if economy == null:
		print("ECONOMY: no service")
		return
	var hours := 0
	while hours < 720:
		hours += 1
		var hour := hours % 24
		var day := 1 + int(hours / 24) % 30
		var month := 1 + int(hours / 720) % 12
		var year := 1 + int(hours / 8640)
		economy.call("accrue_hour", hour, day, month, year)
	var report: Dictionary = economy.call("get_last_report")
	print("ECONOMY report label=%s revenue=%d expense=%d net=%d" % [
		str(report.get("label", "")), int(report.get("revenue_cents", 0)),
		int(report.get("expense_cents", 0)), int(report.get("net_cents", 0)),
	])
	_bus.emit_signal("action_requested", &"economy_report", null)
	await _frames(20)
	var card: Node = _node("MonthlyReportCard")
	if card != null:
		var fill: Control = card.call("get_fill_rect")
		var material: ShaderMaterial = card.call("get_glass_material")
		print("ECONOMY card=%s visible=%s size=%s min=%s fill=%s rect_size=%s" % [
			str(card != null), str(card.visible), str((card as Control).size),
			str((card as Control).get_combined_minimum_size()), str(fill.size),
			str(material.get_shader_parameter("rect_size")),
		])
	await _shot("economy_report")


# --- demos ------------------------------------------------------------------

func _demo(hud: Control, opts: Dictionary) -> void:
	var action := String(opts.get("action", ""))
	await _shot("demo_boot")
	if action == "traffic":
		_overlays.call("toggle_overlay", &"traffic")
		await _frames(60)
		_report_legend(hud, &"traffic")
		print("DEMO traffic heatmap=%s" % str(
			_overlays.call("get_heatmap", &"traffic") != null
		))
		await _shot("demo_traffic")
	elif action == "utilities":
		_report_legend(hud, &"grids")
		_state.call("set_mode", _gs.Mode.DATA)
		await _frames(25)
		await _shot("demo_utilities_data")
	elif action == "scenario":
		await _frames(30)
		await _shot("demo_scenario")
		var scenario: Object = hud.call("get_scenario_hud")
		if scenario != null:
			print("DEMO scenario title=%s summary=%s rows=%s" % [
				scenario.call("get_title_text"), scenario.call("get_summary_text"),
				str(scenario.call("get_objective_texts")),
			])
	elif action == "zoning":
		_report_legend(hud, &"zoning")
		await _shot("demo_zoning")


# --- helpers ----------------------------------------------------------------

func _chipmin(hud: Control) -> void:
	var bottom: Control = hud.call("get_bottom_bar")
	var mini: Object = hud.call("get_mini_map")
	var legend: Control = mini.call("get_legend_chip")
	print("CHIPMIN bar=%s mini=%s chip_visible=%s chip_min=%s" % [
		str(bottom.get_combined_minimum_size()), str((mini as Control).get_combined_minimum_size()),
		str(legend.visible), str(legend.get_combined_minimum_size()),
	])
	legend.visible = false
	await _frames(3)
	print("CHIPMIN bar_hidden=%s mini_hidden=%s" % [
		str(bottom.get_combined_minimum_size()), str((mini as Control).get_combined_minimum_size()),
	])
	legend.visible = true


func _flyouts(hud: Control) -> void:
	var names := ["community", "build", "data", "settings"]
	for index in 4:
		_state.call("set_mode", index)
		await _frames(25)
		await _shot("flyout_%s" % names[index])
	_report_rects(hud, "flyouts")


func _mins(hud: Control) -> void:
	var bottom: Object = hud.call("get_bottom_bar")
	var flyout: Object = hud.call("get_flyout")
	var vitals: Object = hud.call("get_vitals")
	var mini: Object = hud.call("get_mini_map")
	var modes: Object = hud.call("get_mode_switcher")
	var order := PackedStringArray()
	for index in hud.get_child_count():
		order.append("%d:%s" % [index, hud.get_child(index).name])
	print("ORDER %s" % " ".join(order))
	print("MINS hud=%s bottom=%s flyout=%s vitals=%s mini=%s modes=%s" % [
		str(hud.size),
		str((bottom as Control).get_combined_minimum_size()),
		str((flyout as Control).get_combined_minimum_size()),
		str((vitals as Control).get_combined_minimum_size()),
		str((mini as Control).get_combined_minimum_size()),
		str((modes as Control).get_combined_minimum_size()),
	])


func _node(node_name: String) -> Node:
	return _find(_scene, node_name)


func _find(node: Node, wanted: String) -> Node:
	if node.name == wanted:
		return node
	for child in node.get_children():
		var found := _find(child, wanted)
		if found != null:
			return found
	return null


func _opts() -> Dictionary:
	var out: Dictionary = {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var text := arg.trim_prefix("--")
		var eq := text.find("=")
		if eq < 0:
			out[text] = "1"
		else:
			out[text.substr(0, eq)] = text.substr(eq + 1)
	return out
