extends HFlowContainer
## A row of round colour buttons (BM9.3). The chosen one carries a thick ring and a
## tick, so it is not told apart by colour alone.

signal chosen(id: String)
signal hovered(id: String)
signal left

const SIZE := 26.0

var buttons: Dictionary = {} ## id -> Button


func _init() -> void:
	add_theme_constant_override("h_separation", 5)
	add_theme_constant_override("v_separation", 5)


## Rows: {id, color, label, text?}.
func show_swatches(rows: Array) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	buttons.clear()
	for row: Dictionary in rows:
		var id := str(row["id"])
		var button := Button.new()
		button.custom_minimum_size = Vector2(SIZE, SIZE)
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = str(row.get("label", id))
		button.name = "swatch_" + (id.validate_node_name() if not id.is_empty() else "auto")
		button.set_meta("colour", row.get("color", Color.GRAY))
		button.set_meta("text", str(row.get("text", "")))
		_ring(button, false)
		button.pressed.connect(func() -> void: chosen.emit(id))
		button.mouse_entered.connect(func() -> void: hovered.emit(id))
		button.mouse_exited.connect(func() -> void: left.emit())
		add_child(button)
		buttons[id] = button


func mark(id: String) -> void:
	for key: String in buttons:
		_ring(buttons[key], key == id)


static func _ring(button: Button, on: bool) -> void:
	var colour: Color = button.get_meta("colour")
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(13)
	box.set_border_width_all(3 if on else 1)
	box.border_color = Tokens.INK_900 if on else Tokens.LINE_STRONG
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(state, box)
	button.text = "✓" if on else str(button.get_meta("text", ""))
	var ink := Tokens.INK_900 if colour.get_luminance() > 0.45 else Tokens.PEARL_0
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, ink)
	button.set_meta("chosen", on)
