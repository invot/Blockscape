extends SceneTree
## FX2 windowed check for F2/F6: mount the real Main.tscn, arm the Terraform brush so
## the tool options bar is on screen, then open the scenario picker and the monthly
## report and capture each. Prints the bar rect, the surface rect, their overlap and
## the two z bands. Writes only under agent-runs/followups/FX2/.
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/followups/fx2_driver.gd

var _scene: Control = null
var _hud: Control = null
## Autoloads are not resolvable by name in a -s script (it is compiled before they
## exist), so the driver addresses them as nodes on `root`, like FU5's driver does.
var _bus: Node = null
var _tools: Node = null


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_bus = root.get_node_or_null("EventBus")
	_tools = root.get_node_or_null("ToolService")
	if _bus == null or _tools == null:
		print("FX2: autoloads missing")
		quit(1)
		return
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("FX2: Main.tscn failed to load")
		quit(1)
		return
	_scene = packed.instantiate() as Control
	root.add_child(_scene)
	await _frames(50)
	_hud = _find(_scene, "HUDRoot") as Control
	if _hud == null:
		print("FX2: no HUDRoot")
		quit(1)
		return

	# The Terraform brush carries sliders, so arming it shows the white options bar.
	_bus.emit_signal("action_requested", &"tool:terrain_brush", null)
	await _frames(25)
	var bar := _hud.get_node_or_null(^"ToolOptionsBar") as Control
	var tool: Variant = _tools.call("get_active_tool")
	print("FX2 tool=%s bar=%s bar_z=%d" % [
		str(tool.get("tool_id")) if tool != null else "none",
		str(bar != null and bar.visible),
		bar.z_index if bar != null else -1,
	])

	var scenario: Object = _hud.call("get_scenario_hud")
	if scenario != null:
		scenario.call("open_picker")
		await _frames(20)
		var picker := (scenario as Node).get_node_or_null(^"ScenarioPicker") as Control
		print("FX2 picker open=%s z=%d" % [
			str(scenario.call("is_picker_open")), (scenario as CanvasItem).z_index,
		])
		if picker != null:
			_report(bar, picker, "picker")
		await _shot("fx2_picker_over_bar")
		await _click_infinite_funds(scenario, "sorted")
		# Counter-check on the same click: the old order put the bar last in the tree,
		# which is what made the picker's controls unclickable. Reproduce it here.
		if bar != null:
			hud_restore_old_order(bar)
			await _click_infinite_funds(scenario, "old order (bar last)")
			_hud.call("apply_layer_order")
		if picker != null:
			picker.visible = false

	_bus.emit_signal("action_requested", &"economy_report", null)
	await _frames(25)
	var card := _hud.get_node_or_null(^"MonthlyReportCard") as Control
	print("FX2 report visible=%s z=%d" % [
		str(card != null and card.visible), card.z_index if card != null else -1,
	])
	if card != null:
		_report(bar, card, "report")
	await _shot("fx2_report_over_bar")
	quit(0)


## Everything the overlap finding needs: both rects, their intersection and the two
## z bands the engine sorts by.
func _report(bar: Control, surface: Control, label: String) -> void:
	if bar == null or surface == null:
		print("FX2 %s: a surface is missing" % label)
		return
	# The bar root is a bare Control at 0x0; its panel is the visible rect.
	var bar_rect: Rect2 = bar.call("get_bar_rect") if bar.has_method("get_bar_rect") else bar.get_global_rect()
	var surface_rect := surface.get_global_rect()
	if label == "picker":
		surface_rect = (surface.get_child(1).get_child(0) as Control).get_global_rect()
	var overlap := bar_rect.intersection(surface_rect)
	print(
		"FX2 %s bar_z=%d surface_z=%d bar=%s surface=%s overlap=%dpx2 above=%s"
		% [
			label,
			bar.z_index,
			surface.z_index,
			str(bar_rect),
			str(surface_rect),
			int(overlap.get_area()),
			str(bar.z_index > surface.z_index),
		]
	)


## The click half of F2: the "Infinite funds" checkbox sits over the Terraform bar, so
## a real mouse click there must reach the checkbox, not the slider under it. Godot
## picks GUI input by tree order (z_index is drawing only), which is why the HUD sorts
## its children by band as well.
func hud_restore_old_order(bar: Control) -> void:
	_hud.move_child(bar, _hud.get_child_count() - 1)


func _click_infinite_funds(scenario: Object, label: String) -> void:
	var check := (scenario as Node).get("_infinite_funds") as CheckBox
	if check == null:
		print("FX2 click: no checkbox")
		return
	var before := check.button_pressed
	var centre := check.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = centre
		event.global_position = centre
		root.push_input(event)
	await _frames(4)
	print("FX2 click [%s] at %s toggles the checkbox: before=%s after=%s" % [
		label, str(centre), str(before), str(check.button_pressed),
	])


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _shot(short: String) -> void:
	await _frames(4)
	var texture := root.get_texture()
	if texture == null:
		print("FX2 %s: no root texture" % short)
		return
	var image := texture.get_image()
	if image == null:
		print("FX2 %s: no image" % short)
		return
	var path := "res://agent-runs/followups/FX2/%s.png" % short
	print("FX2 SHOT %s %dx%d err=%d" % [
		path, image.get_width(), image.get_height(), image.save_png(path),
	])


func _find(node: Node, wanted: String) -> Node:
	if node.name == wanted:
		return node
	for child in node.get_children():
		var found := _find(child, wanted)
		if found != null:
			return found
	return null
