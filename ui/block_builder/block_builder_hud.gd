class_name BlockBuilderHud
extends CanvasLayer
## The Block Builder's toolbar, palettes and template shelf. It knows the session
## only by shape: get_snapshot(), request_action(action, payload), list_designs(),
## signals `changed` and `message_posted`. Mounted once outside the district HUD,
## hidden while no session is bound.

const SERVICE_KEY := &"block_builder_hud"
const HUD_LAYER := 41
const TOOLS := [
	[&"build", "Build", "ti-cube", "B"],
	[&"paint", "Paint", "ti-droplet", "C"],
	[&"details", "Details", "ti-window", "V"],
	[&"garden", "Garden", "ti-tree", "G"],
]
const STYLE_NAMES := {
	&"cottage": "Cottage", &"townhouse": "Townhouse", &"modern": "Modern",
	&"shop": "Shopfront", &"industrial": "Works",
}
const ROOF_NAMES := {
	&"gable": "Gable", &"hip": "Hip", &"mansard": "Mansard",
	&"parapet": "Parapet", &"flat": "Flat", &"terrace": "Terrace",
}
const DECOR_NAMES := {
	&"tree": "Tree", &"bush": "Bush", &"flowers": "Flowers",
	&"lamp": "Lamp", &"bench": "Bench", &"fence": "Fence",
}
const MESSAGE_SECONDS := 3.5
const PICTURE := Vector2i(192, 144)

## Design id -> Texture2D, kept for the whole run.
static var _pictures: Dictionary = {}

var _session: Object = null
var _root: Control = null
var _name_edit: LineEdit = null
var _stats: Label = null
var _cost: Label = null
var _hint: Label = null
var _message: Label = null
var _site: Label = null ## price-and-fit line while building on a lot
var _message_time := 0.0
var _primary: Button = null
var _undo: Button = null
var _redo: Button = null
var _tool_buttons: Dictionary = {}
var _paint_buttons: Dictionary = {}
var _roof_color_buttons: Dictionary = {}
var _style_buttons: Dictionary = {}
var _roof_buttons: Dictionary = {}
var _decor_buttons: Dictionary = {}
var _paint_row: Control = null
var _shape_row: Control = null
var _decor_row: Control = null
var _shelf: PanelContainer = null
var _shelf_list: VBoxContainer = null
## [button, design id] rows still waiting for their picture.
var _unpainted: Array = []
var _studio: SubViewport = null
var _studio_model: MeshInstance3D = null
var _studio_camera: Camera3D = null
var _painting := false


static func find_registered() -> BlockBuilderHud:
	return ServiceLocator.get_service(SERVICE_KEY) as BlockBuilderHud


static func ensure(anchor: Node) -> BlockBuilderHud:
	var existing := find_registered()
	if existing != null:
		return existing
	if anchor == null:
		return null
	var hud := BlockBuilderHud.new()
	hud.name = "BlockBuilderHud"
	anchor.add_child(hud)
	return hud


func _ready() -> void:
	layer = HUD_LAYER
	visible = false
	set_process(false)
	ServiceLocator.register(SERVICE_KEY, self)


func _exit_tree() -> void:
	unbind_session()
	ServiceLocator.unregister(SERVICE_KEY, self)


func bind_session(session: Object) -> bool:
	if session == null or not session.has_method("get_snapshot") \
			or not session.has_method("request_action") or not session.has_signal("changed"):
		return false
	unbind_session()
	_session = session
	if _root == null:
		_build(session.call("get_snapshot"))
	session.connect("changed", _refresh)
	session.connect("message_posted", _on_message)
	_message.visible = false
	visible = true
	set_process(true)
	_refresh()
	return true


func unbind_session() -> void:
	if _session != null and is_instance_valid(_session):
		if _session.is_connected("changed", _refresh):
			_session.disconnect("changed", _refresh)
		if _session.is_connected("message_posted", _on_message):
			_session.disconnect("message_posted", _on_message)
	_session = null
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	if _message_time > 0.0:
		_message_time -= delta
		if _message_time <= 0.0:
			_message.visible = false


func _on_message(text: String) -> void:
	_message.text = text
	_message.visible = true
	_message_time = MESSAGE_SECONDS


func _send(action: StringName, value: Variant = null) -> void:
	if _session != null:
		_session.call("request_action", action, {} if value == null else {"value": value})


# --- construction -------------------------------------------------------------


func _build(snapshot: Dictionary) -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = ThemeBuilder.build()
	add_child(_root)
	_build_top()
	_build_tools()
	_build_bottom(snapshot)
	_build_shelf()


func _panel(preset: Control.LayoutPreset, margin: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"CardPanel"
	_root.add_child(panel)
	panel.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, margin)
	return panel


func _button(text: String, tip: String, pressed: Callable, icon: String = "") -> Button:
	var button := Button.new()
	button.theme_type_variation = &"PillButton"
	button.text = text
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	if not icon.is_empty():
		button.icon = Icons.get_icon(StringName(icon))
		button.add_theme_constant_override("icon_max_width", 18)
	button.pressed.connect(pressed)
	return button


func _build_top() -> void:
	var panel := _panel(Control.PRESET_TOP_WIDE, 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)

	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size.x = 210
	_name_edit.tooltip_text = "Name this building"
	_name_edit.max_length = 48
	_name_edit.text_submitted.connect(func(text: String) -> void:
		_send(&"rename", text)
		_name_edit.release_focus())
	_name_edit.focus_exited.connect(func() -> void: _send(&"rename", _name_edit.text))
	row.add_child(_name_edit)

	_stats = Label.new()
	_stats.theme_type_variation = &"NumericLabel"
	row.add_child(_stats)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(space)
	_cost = Label.new()
	_cost.theme_type_variation = &"NumericStrong"
	row.add_child(_cost)

	_undo = _button("", "Undo (Ctrl+Z)", func() -> void: _send(&"undo"), "ti-arrow-back-up")
	row.add_child(_undo)
	_redo = _button("", "Redo (Ctrl+Y)", func() -> void: _send(&"redo"), "ti-arrow-forward-up")
	row.add_child(_redo)
	row.add_child(VSeparator.new())
	row.add_child(_button("Templates", "Start from a finished building (T)",
		func() -> void: _send(&"toggle_templates"), "ti-layout-grid"))
	row.add_child(_button("Save", "Keep in My designs (Ctrl+S)",
		func() -> void: _send(&"save"), "ti-device-floppy"))
	row.add_child(_button("Fine-tune", "Open this design in the detailed Studio",
		func() -> void: _send(&"advanced"), "ti-settings"))
	_primary = _button("Build it", "Enter", func() -> void: _send(&"build"), "ti-hammer")
	_primary.theme_type_variation = &"PrimaryButton"
	row.add_child(_primary)
	row.add_child(_button("", "Close (Esc)", func() -> void: _send(&"close"), "ti-x"))


func _build_tools() -> void:
	var panel := _panel(Control.PRESET_CENTER_LEFT, 12)
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	for spec: Array in TOOLS:
		var id: StringName = spec[0]
		var button := _button(spec[1], "%s (%s)" % [spec[1], spec[3]],
			func() -> void: _send(&"set_tool", id), spec[2])
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(104, 38)
		column.add_child(button)
		_tool_buttons[id] = button
	column.add_child(HSeparator.new())
	for spec: Array in [
		["Shuffle", "New windows and flower boxes (X)", &"shuffle", "ti-sparkles"],
		["Center", "Look at the whole building (F)", &"frame", "ti-focus-centered"],
		["New", "Start over with a small house (undoable)", &"new_building", "ti-plus"],
	]:
		var action: StringName = spec[2]
		var button := _button(spec[0], spec[1], func() -> void: _send(action), spec[3])
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		column.add_child(button)


func _build_bottom(snapshot: Dictionary) -> void:
	var panel := _panel(Control.PRESET_BOTTOM_WIDE, 12)
	panel.offset_left = 150
	panel.offset_right = -150
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	_site = Label.new()
	_site.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_site.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_site)
	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.add_theme_color_override("font_color", Tokens.RED_500)
	column.add_child(_message)
	_hint = Label.new()
	_hint.theme_type_variation = &"NumericLabel"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 200
	column.add_child(_hint)

	_paint_row = _flow(column)
	var number := 0
	for swatch: Dictionary in snapshot.get("paints", []):
		var id: StringName = swatch["id"]
		var tip := String(id).trim_prefix("paint_").capitalize()
		number += 1
		if number <= 10:
			tip += " (%d)" % (number % 10)
		var button := _swatch(swatch["color"], tip, func() -> void:
			_send(&"set_paint", id))
		_paint_row.add_child(button)
		_paint_buttons[id] = button
	_paint_row.add_child(_button("Paint all", "Every wall in the chosen colour",
		func() -> void: _send(&"paint_all")))

	_shape_row = _flow(column)
	for id: StringName in snapshot.get("styles", []):
		var button := _button(STYLE_NAMES.get(id, String(id)), "Windows and trim", func() -> void:
			_send(&"set_style", id))
		button.toggle_mode = true
		_shape_row.add_child(button)
		_style_buttons[id] = button
	_shape_row.add_child(VSeparator.new())
	for id: StringName in snapshot.get("roofs", []):
		var button := _button(ROOF_NAMES.get(id, String(id)), "Roof (R cycles)", func() -> void:
			_send(&"set_roof", id))
		button.toggle_mode = true
		_shape_row.add_child(button)
		_roof_buttons[id] = button
	_shape_row.add_child(VSeparator.new())
	for swatch: Dictionary in snapshot.get("roof_colors", []):
		var id: StringName = swatch["id"]
		var button := _swatch(swatch["color"], String(id).trim_prefix("roof_").capitalize() + " roof",
			func() -> void: _send(&"set_roof_color", id))
		_shape_row.add_child(button)
		_roof_color_buttons[id] = button

	_decor_row = _flow(column)
	for id: StringName in snapshot.get("decor_items", []):
		var button := _button(DECOR_NAMES.get(id, String(id)), "R turns it", func() -> void:
			_send(&"set_decor", id))
		button.toggle_mode = true
		_decor_row.add_child(button)
		_decor_buttons[id] = button


func _flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	parent.add_child(row)
	return row


func _swatch(color: Color, tip: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(30, 30)
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.set_meta("color", color)
	_style_swatch(button, false)
	button.pressed.connect(pressed)
	return button


func _style_swatch(button: Button, chosen: bool) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = button.get_meta("color")
	box.set_corner_radius_all(15)
	box.set_border_width_all(4 if chosen else 1)
	box.border_color = Tokens.INK_900 if chosen else Tokens.LINE_STRONG
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(state, box)


func _build_shelf() -> void:
	_shelf = PanelContainer.new()
	_shelf.theme_type_variation = &"CardPanel"
	_root.add_child(_shelf)
	_shelf.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shelf.offset_left = 150
	_shelf.offset_right = -150
	_shelf.offset_top = 80
	_shelf.offset_bottom = -60
	_shelf.visible = false
	var column := VBoxContainer.new()
	_shelf.add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	var title := Label.new()
	title.theme_type_variation = &"DisplayLabel"
	title.text = "Pick a starting point. Everything can be changed."
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("", "Close (Esc)", func() -> void: _send(&"toggle_templates"), "ti-x"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_shelf_list = VBoxContainer.new()
	_shelf_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_shelf_list)


func _fill_shelf() -> void:
	_unpainted.clear()
	for child in _shelf_list.get_children():
		_shelf_list.remove_child(child)
		child.queue_free()
	var groups: Dictionary = {}
	for design: Dictionary in _session.call("list_designs"):
		var group: String = design["group"]
		if not groups.has(group):
			groups[group] = []
		(groups[group] as Array).append(design)
	for group: String in groups:
		var heading := Label.new()
		heading.theme_type_variation = &"TrackedLabel"
		heading.text = group.to_upper()
		_shelf_list.add_child(heading)
		var grid := _flow(_shelf_list)
		grid.alignment = FlowContainer.ALIGNMENT_BEGIN
		for design: Dictionary in groups[group]:
			var id: StringName = design["id"]
			var floors: int = design["floors"]
			var button := _button("%s\n%d floor%s" % [design["name"], floors, "" if floors == 1 else "s"],
				"Open as blocks", func() -> void: _send(&"load_design", id),
				"ti-building" if floors > 3 else "ti-home")
			button.custom_minimum_size = Vector2(204, 196)
			button.clip_text = true
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			button.add_theme_constant_override("icon_max_width", PICTURE.x)
			grid.add_child(button)
			if _pictures.has(id):
				button.icon = _pictures[id]
			else:
				_unpainted.append([button, id])
	_paint_pictures()


# --- shelf pictures -----------------------------------------------------------


## One picture per frame, so the shelf opens at once and fills in.
func _paint_pictures() -> void:
	if _painting or DisplayServer.get_name() == "headless" or not _session.has_method("preview_mesh"):
		return
	_painting = true
	_build_picture_stage()
	while not _unpainted.is_empty() and _session != null and is_inside_tree():
		var row: Array = _unpainted.pop_front()
		if not is_instance_valid(row[0]):
			continue
		var id: StringName = row[1]
		var mesh: ArrayMesh = _session.call("preview_mesh", id)
		if mesh == null:
			continue
		_studio_model.mesh = mesh
		var box := mesh.get_aabb()
		var centre := box.get_center()
		var reach := box.size.length() * 1.45 + 1.0
		var from := centre + Vector3(0.55, 0.5, -0.68).normalized() * reach
		_studio_camera.look_at_from_position(from, centre, Vector3.UP)
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			break
		var texture := ImageTexture.create_from_image(_studio.get_texture().get_image())
		_pictures[id] = texture
		if is_instance_valid(row[0]):
			(row[0] as Button).icon = texture
	_painting = false


func _build_picture_stage() -> void:
	if _studio != null:
		return
	_studio = SubViewport.new()
	_studio.size = PICTURE
	_studio.own_world_3d = true
	_studio.transparent_bg = true
	_studio.msaa_3d = Viewport.MSAA_4X
	add_child(_studio)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0, 0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.72, 0.84)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	_studio.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.83)
	sun.rotation_degrees = Vector3(-46.0, 148.0, 0.0)
	_studio.add_child(sun)
	_studio_model = MeshInstance3D.new()
	_studio.add_child(_studio_model)
	_studio_camera = Camera3D.new()
	_studio_camera.fov = 34.0
	_studio.add_child(_studio_camera)


# --- state --------------------------------------------------------------------


func _refresh() -> void:
	if _session == null or _root == null:
		return
	var state: Dictionary = _session.call("get_snapshot")
	var tool: StringName = state.get("tool", &"build")
	if not _name_edit.has_focus():
		_name_edit.text = str(state.get("name", ""))
	var size: Vector2 = state.get("size", Vector2.ZERO)
	_stats.text = "%d floor%s  ·  %.0f × %.0f m" % [
		state.get("floors", 0), "" if state.get("floors", 0) == 1 else "s", size.x, size.y]
	_cost.text = HudFormat.format_money_whole(int(state.get("cost_cents", 0)))
	var site: Dictionary = state.get("site_status", {})
	_site.visible = not site.is_empty()
	if _site.visible:
		# What building here will actually charge, grading and all.
		_cost.text = HudFormat.format_money_whole(int(site.get("charge_cents", 0)))
		_site.text = str(site.get("text", ""))
		var fit: StringName = site.get("status", &"ok")
		_site.add_theme_color_override("font_color",
			Tokens.RED_500 if fit == &"blocked" else (Color("9a5b00") if fit == &"warning" else Color("1f7a3d")))
	_hint.text = str(state.get("hint", ""))
	_undo.disabled = not bool(state.get("can_undo", false))
	_redo.disabled = not bool(state.get("can_redo", false))
	var label := str(state.get("primary_label", "Build it"))
	_primary.visible = not label.is_empty()
	_primary.text = label
	_primary.disabled = not bool(state.get("can_build", false))
	for id: StringName in _tool_buttons:
		(_tool_buttons[id] as Button).set_pressed_no_signal(id == tool)
	for id: StringName in _paint_buttons:
		_style_swatch(_paint_buttons[id], id == state.get("paint"))
	for id: StringName in _roof_color_buttons:
		_style_swatch(_roof_color_buttons[id], id == state.get("roof_color"))
	for id: StringName in _style_buttons:
		(_style_buttons[id] as Button).set_pressed_no_signal(id == state.get("style"))
	for id: StringName in _roof_buttons:
		(_roof_buttons[id] as Button).set_pressed_no_signal(id == state.get("roof"))
	for id: StringName in _decor_buttons:
		(_decor_buttons[id] as Button).set_pressed_no_signal(id == state.get("decor"))
	_paint_row.visible = tool == &"build" or tool == &"paint"
	_shape_row.visible = tool != &"garden"
	_decor_row.visible = tool == &"garden"
	var open := bool(state.get("templates_open", false))
	if open and not _shelf.visible:
		_fill_shelf()
	_shelf.visible = open
