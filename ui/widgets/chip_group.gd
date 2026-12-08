class_name ChipGroup
extends HBoxContainer
## Single- or multi-select pill chips. Each chip is a toggle Button with an optional
## icon (tinted by shader, because the Tabler SVGs are black).

signal selection_changed(selected: Array[StringName])

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

var multi: bool = false

var _selected: Array[StringName] = []
var _buttons: Dictionary = {}
var _labels: Dictionary = {}
var _icon_materials: Dictionary = {}


func _ready() -> void:
	add_theme_constant_override("separation", 6)


func setup(options: Array[Dictionary], is_multi: bool = false) -> void:
	multi = is_multi
	_selected.clear()
	_buttons.clear()
	_labels.clear()
	_icon_materials.clear()
	for child in get_children():
		child.free()
	for option in options:
		_add_chip(option)


func select(id: StringName) -> void:
	var button := _buttons.get(id) as Button
	if button == null:
		return
	button.button_pressed = true


func get_selected() -> Array[StringName]:
	return _selected.duplicate()


func _add_chip(option: Dictionary) -> void:
	var id: StringName = option.get("id", &"")
	var button := Button.new()
	button.toggle_mode = true
	button.button_pressed = _selected.has(id)
	button.custom_minimum_size.y = 30
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	button.add_theme_stylebox_override("normal", _pill(Tokens.PEARL_100))
	button.add_theme_stylebox_override("hover", _pill(Tokens.PEARL_0))
	button.add_theme_stylebox_override("pressed", _pill(Tokens.INK_900))
	button.add_theme_stylebox_override("focus", _focus_pill())
	button.toggled.connect(_on_toggled.bind(id))
	add_child(button)
	_buttons[id] = button

	var label_text := str(option.get("label", id))
	var icon_name := StringName(option.get("icon", &""))
	var font := get_theme_default_font()
	var text_width := float(label_text.length()) * 6.5
	if font != null:
		text_width = font.get_string_size(
			label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.FS_CAPTION
		).x
	button.custom_minimum_size.x = 34.0 + text_width + (20.0 if icon_name != &"" else 0.0)
	if icon_name != &"":
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 13
		row.offset_right = -13
		button.add_child(row)

		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.texture = Icons.get_icon(icon_name)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(14, 14)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var material := ShaderMaterial.new()
		material.shader = ICON_TINT
		material.set_shader_parameter("tint", Tokens.TEXT_900)
		icon.material = material
		row.add_child(icon)
		_icon_materials[id] = material

		var label := Label.new()
		label.text = label_text
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		label.add_theme_color_override("font_color", Tokens.TEXT_900)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(label)
		_labels[id] = label
	else:
		button.text = label_text
		button.add_theme_color_override("font_color", Tokens.TEXT_900)
		button.add_theme_color_override("font_pressed_color", Tokens.PEARL_0)


func _on_toggled(is_pressed: bool, id: StringName) -> void:
	if is_pressed:
		if not multi:
			for previous in _selected:
				if previous != id:
					var other := _buttons.get(previous) as Button
					if other != null:
						other.set_pressed_no_signal(false)
			_selected = [id]
		elif not _selected.has(id):
			_selected.append(id)
	else:
		if multi:
			_selected.erase(id)
		elif _selected.has(id):
			var button := _buttons.get(id) as Button
			if button != null:
				button.set_pressed_no_signal(true)
			return
	_apply_tint()
	selection_changed.emit(_selected.duplicate())


func _apply_tint() -> void:
	for id in _buttons:
		var active := _selected.has(id)
		var button := _buttons[id] as Button
		if button.text != "":
			button.add_theme_color_override("font_color", Tokens.TEXT_900 if not active else Tokens.PEARL_0)
		var label := _labels.get(id) as Label
		if label != null:
			label.add_theme_color_override("font_color", Tokens.PEARL_0 if active else Tokens.TEXT_900)
		var material := _icon_materials.get(id) as ShaderMaterial
		if material != null:
			material.set_shader_parameter("tint", Tokens.PEARL_0 if active else Tokens.TEXT_900)


func _pill(bg: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(Tokens.R_PILL)
	box.border_color = Tokens.LINE
	box.set_border_width_all(1)
	box.content_margin_left = Tokens.TAB_PILL_PAD_H
	box.content_margin_right = Tokens.TAB_PILL_PAD_H
	box.content_margin_top = Tokens.TAB_PILL_PAD_V
	box.content_margin_bottom = Tokens.TAB_PILL_PAD_V
	return box


func _focus_pill() -> StyleBoxFlat:
	var box := _pill(Color(1, 1, 1, 0))
	box.border_color = Tokens.BLUE_500
	box.set_border_width_all(2)
	return box
