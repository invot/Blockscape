class_name BlockBuilderHud
extends CanvasLayer
## The Block Builder's toolbar, shape palette, part inspector and template shelf. It knows the session
## only by shape: get_snapshot(), request_action(action, payload), list_designs(),
## signals `changed` and `message_posted`. Mounted once outside the district HUD,
## hidden while no session is bound.

const SERVICE_KEY := &"block_builder_hud"
const HUD_LAYER := 41
const TOOLS := [
	[&"select", "Select", "ti-pointer", "V", "Click a part; drag its handles"],
	[&"box", "Block", "ti-square", "B", "Drag out a house block"],
	[&"l", "L-shape", "ti-corner-down-right", "L", "Drag out an L-shaped wing"],
	[&"u", "U-shape", "ti-layout-bottombar", "U", "Drag out a U-shaped block"],
	[&"tower", "Tower", "ti-circle-dot", "O", "Drag out a round tower"],
	[&"garden", "Garden", "ti-tree", "G", "Trees, fences and benches"],
]
const WINDOW_NAMES := {
	&"auto": "Mixed", &"window": "Paned", &"arch": "Arched", &"tall": "Tall",
	&"round": "Round", &"balcony": "Balconies", &"shop": "Shopfront", &"blank": "None",
}
const MATERIAL_NAMES := {
	&"paint": "Smooth render", &"siding": "Timber siding", &"brick": "Brick", &"stone": "Stone",
}
const TRIMS: Array[StringName] = [
	&"", &"paint_white", &"paint_cream", &"paint_charcoal", &"paint_brick", &"paint_blue", &"paint_sage",
]
const FACE_NAMES: Array[String] = ["Front", "Right", "Back", "Left"]
const PANEL_WIDTH := 292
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
var _roof_color_buttons: Dictionary = {}
var _paint_buttons: Dictionary = {}
var _trim_buttons: Dictionary = {}
var _accent_buttons: Dictionary = {}
var _decor_buttons: Dictionary = {}
var _decor_row: Control = null
## The selected part's panel and its controls.
var _inspector: PanelContainer = null
var _part_title: Label = null
var _floors: Label = null
var _window_menu: OptionButton = null
var _alternate: CheckButton = null
var _style_menu: OptionButton = null
var _material_menu: OptionButton = null
var _roof_menu: OptionButton = null
var _pitch_label: Label = null
var _pitch: HSlider = null
var _gable_box: Control = null
var _gable_buttons: Array[Button] = []
var _gable_auto: Button = null
var _part: Dictionary = {}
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
	_build_inspector(snapshot)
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
	_name_edit.custom_minimum_size.x = 180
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
	_primary = _button("Build it", "Enter", func() -> void: _send(&"build"), "ti-hammer")
	_primary.theme_type_variation = &"PrimaryButton"
	row.add_child(_primary)
	row.add_child(_button("", "Close (Esc)", func() -> void: _send(&"close"), "ti-x"))


func _build_tools() -> void:
	var panel := _panel(Control.PRESET_CENTER_LEFT, 12)
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	for spec: Array in TOOLS:
		var id: StringName = spec[0]
		var button := _button(spec[1], "%s (%s)" % [spec[4], spec[3]],
			func() -> void: _send(&"set_tool", id), spec[2])
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(108, 36)
		column.add_child(button)
		_tool_buttons[id] = button
	column.add_child(HSeparator.new())
	for spec: Array in [
		["Shuffle", "New window mix and flower boxes (X)", &"shuffle", "ti-sparkles"],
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
	panel.offset_right = -(PANEL_WIDTH + 36)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)

	_site = Label.new()
	_site.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_site.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_site)
	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", Tokens.RED_500)
	column.add_child(_message)
	_hint = Label.new()
	_hint.theme_type_variation = &"NumericLabel"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 200
	column.add_child(_hint)

	_decor_row = _flow(column)
	for id: StringName in snapshot.get("decor_items", []):
		var button := _button(DECOR_NAMES.get(id, String(id)), "R turns it", func() -> void:
			_send(&"set_decor", id))
		button.toggle_mode = true
		_decor_row.add_child(button)
		_decor_buttons[id] = button


# --- the selected part --------------------------------------------------------


## Everything about the selected part, in a panel that scrolls rather than grows.
func _build_inspector(snapshot: Dictionary) -> void:
	_inspector = PanelContainer.new()
	_inspector.theme_type_variation = &"CardPanel"
	_root.add_child(_inspector)
	_inspector.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_inspector.offset_left = -(PANEL_WIDTH + 12)
	_inspector.offset_right = -12
	_inspector.offset_top = 76
	_inspector.offset_bottom = -12
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	_inspector.add_child(outer)

	_part_title = Label.new()
	_part_title.theme_type_variation = &"DisplayLabel"
	_part_title.clip_text = true
	outer.add_child(_part_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)

	var storeys := HBoxContainer.new()
	column.add_child(storeys)
	_floors = Label.new()
	_floors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storeys.add_child(_floors)
	storeys.add_child(_button("", "One storey fewer", func() -> void: _step_floors(-1), "ti-minus"))
	storeys.add_child(_button("", "One storey more", func() -> void: _step_floors(1), "ti-plus"))

	_heading(column, "Windows")
	_window_menu = _menu(column, "windows", snapshot.get("windows", []), WINDOW_NAMES)
	_alternate = CheckButton.new()
	_alternate.text = "Every other bay"
	_alternate.focus_mode = Control.FOCUS_NONE
	_alternate.toggled.connect(func(on: bool) -> void: _set_part("spacing", &"alternate" if on else &"every"))
	column.add_child(_alternate)

	_heading(column, "Style")
	_style_menu = _menu(column, "style", snapshot.get("styles", []), STYLE_NAMES)

	_heading(column, "Walls")
	_material_menu = _menu(column, "material", snapshot.get("materials", []), MATERIAL_NAMES)
	_paint_buttons = _swatch_row(column, "paint", snapshot.get("paints", []))
	_heading(column, "Trim")
	var trims: Array = []
	for id in TRIMS:
		trims.append({"id": id, "color": _paint_color(snapshot, id)})
	_trim_buttons = _swatch_row(column, "trim", trims)
	_heading(column, "Doors and shutters")
	_accent_buttons = _swatch_row(column, "accent", snapshot.get("paints", []))

	_heading(column, "Roof")
	_roof_menu = _menu(column, "roof", snapshot.get("roofs", []), ROOF_NAMES)
	_pitch_label = Label.new()
	column.add_child(_pitch_label)
	_pitch = HSlider.new()
	_pitch.min_value = float(snapshot.get("pitch_min", 15.0))
	_pitch.max_value = float(snapshot.get("pitch_max", 60.0))
	_pitch.step = 1.0
	_pitch.focus_mode = Control.FOCUS_NONE
	_pitch.value_changed.connect(func(value: float) -> void: _set_part("pitch", value))
	_pitch.drag_started.connect(func() -> void: _send(&"begin_stroke"))
	_pitch.drag_ended.connect(func(_changed: bool) -> void: _send(&"end_stroke"))
	column.add_child(_pitch)
	_gable_box = VBoxContainer.new()
	column.add_child(_gable_box)
	var label := Label.new()
	label.text = "Gable ends"
	_gable_box.add_child(label)
	var faces := _flow(_gable_box)
	faces.alignment = FlowContainer.ALIGNMENT_BEGIN
	_gable_auto = _button("Auto", "Let the shape of the roof decide", func() -> void: _set_part("gables", -1))
	_gable_auto.toggle_mode = true
	faces.add_child(_gable_auto)
	for i in FACE_NAMES.size():
		var bit := i
		var button := _button(FACE_NAMES[i], "A gable on this face", func() -> void: _toggle_gable(bit))
		button.toggle_mode = true
		faces.add_child(button)
		_gable_buttons.append(button)
	var colours := _flow(column)
	colours.alignment = FlowContainer.ALIGNMENT_BEGIN
	for swatch: Dictionary in snapshot.get("roof_colors", []):
		var id: StringName = swatch["id"]
		var button := _swatch(swatch["color"], String(id).trim_prefix("roof_").capitalize() + " roof",
			func() -> void: _set_part("roof_color", id))
		colours.add_child(button)
		_roof_color_buttons[id] = button

	var actions := _flow(outer)
	actions.add_child(_button("Copy", "Another one beside it (Ctrl+D)",
		func() -> void: _send(&"duplicate_mass"), "ti-plus"))
	actions.add_child(_button("Delete", "Remove this part (Del)",
		func() -> void: _send(&"remove_mass"), "ti-trash"))
	actions.add_child(_button("Match all", "Give every part this look",
		func() -> void: _send(&"apply_look_to_all")))


func _heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.theme_type_variation = &"TrackedLabel"
	label.text = text.to_upper()
	parent.add_child(label)


func _menu(parent: Control, key: String, ids: Array, names: Dictionary) -> OptionButton:
	var menu := OptionButton.new()
	menu.theme_type_variation = &"PillButton"
	menu.focus_mode = Control.FOCUS_NONE
	for id: StringName in ids:
		menu.add_item(names.get(id, String(id)))
		menu.set_item_metadata(menu.item_count - 1, id)
	menu.item_selected.connect(func(index: int) -> void: _set_part(key, menu.get_item_metadata(index)))
	parent.add_child(menu)
	return menu


func _swatch_row(parent: Control, key: String, swatches: Array) -> Dictionary:
	var row := _flow(parent)
	row.alignment = FlowContainer.ALIGNMENT_BEGIN
	var buttons: Dictionary = {}
	for swatch: Dictionary in swatches:
		var id: StringName = swatch["id"]
		var tip := "Automatic" if id == &"" else String(id).trim_prefix("paint_").capitalize()
		var button := _swatch(swatch["color"], tip, func() -> void: _set_part(key, id))
		if id == &"":
			button.text = "A"
		row.add_child(button)
		buttons[id] = button
	return buttons


func _paint_color(snapshot: Dictionary, id: StringName) -> Color:
	for swatch: Dictionary in snapshot.get("paints", []):
		if swatch["id"] == id:
			return swatch["color"]
	return Color(0.9, 0.9, 0.88)


func _set_part(key: String, value: Variant) -> void:
	if _session != null and not _part.is_empty():
		_session.call("request_action", &"set_mass", {"key": key, "value": value})


func _step_floors(step: int) -> void:
	_set_part("floors", int(_part.get("floors", 1)) + step)


func _toggle_gable(face: int) -> void:
	var bits := maxi(0, int(_part.get("gables", -1)))
	bits ^= 1 << face
	_set_part("gables", bits if bits != 0 else -1)


func _show_part(state: Dictionary) -> void:
	_part = state.get("selected", {})
	_inspector.visible = not _part.is_empty() and state.get("tool") != &"garden" \
		and not bool(state.get("templates_open", false))
	if _part.is_empty():
		return
	var tower: bool = _part.get("shape") == "tower"
	var floors := int(_part.get("floors", 1))
	_part_title.text = "%s  ·  %.1f × %.1f m" % [
		"Tower" if tower else "Block", float(_part.get("w", 0.0)), float(_part.get("d", 0.0))]
	_floors.text = "%d storey%s" % [floors, "" if floors == 1 else "s"]
	_choose(_window_menu, _part.get("windows"))
	_choose(_style_menu, _part.get("style"))
	_choose(_material_menu, _part.get("material"))
	_choose(_roof_menu, _part.get("roof"))
	_alternate.set_pressed_no_signal(_part.get("spacing") == "alternate")
	_alternate.visible = not tower
	var roof := str(_part.get("roof", ""))
	var pitched: bool = roof in ["gable", "hip", "mansard"]
	_pitch.visible = pitched and roof != "mansard"
	_pitch_label.visible = _pitch.visible
	_pitch_label.text = "Roof pitch %d°" % roundi(float(_part.get("pitch", 38.0)))
	_pitch.set_value_no_signal(float(_part.get("pitch", 38.0)))
	_gable_box.visible = not tower and roof in ["gable", "mansard"]
	var gables := int(_part.get("gables", -1))
	_gable_auto.set_pressed_no_signal(gables < 0)
	for i in _gable_buttons.size():
		_gable_buttons[i].set_pressed_no_signal(gables >= 0 and gables & (1 << i) != 0)
	for pair: Array in [[_paint_buttons, "paint"], [_trim_buttons, "trim"],
			[_accent_buttons, "accent"], [_roof_color_buttons, "roof_color"]]:
		for id: StringName in pair[0]:
			_style_swatch(pair[0][id], String(id) == str(_part.get(pair[1], "")))


func _choose(menu: OptionButton, id: Variant) -> void:
	for i in menu.item_count:
		if String(menu.get_item_metadata(i)) == str(id):
			menu.select(i)
			return


func _flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	parent.add_child(row)
	return row


func _swatch(color: Color, tip: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(26, 26)
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.set_meta("color", color)
	_style_swatch(button, false)
	button.pressed.connect(pressed)
	return button


func _style_swatch(button: Button, chosen: bool) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = button.get_meta("color")
	box.set_corner_radius_all(13)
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
	var tool: StringName = state.get("tool", &"select")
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
	for id: StringName in _decor_buttons:
		(_decor_buttons[id] as Button).set_pressed_no_signal(id == state.get("decor"))
	_decor_row.visible = tool == &"garden"
	_show_part(state)
	var open := bool(state.get("templates_open", false))
	if open and not _shelf.visible:
		_fill_shelf()
	_shelf.visible = open
