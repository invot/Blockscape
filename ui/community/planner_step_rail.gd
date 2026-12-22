class_name PlannerStepRail
extends VBoxContainer
## The planner's step rail: one chip per step, each with its number, icon and label.
## Chips are Buttons, so the rail is keyboard reachable in tree order; a chip that the
## session has not enabled is disabled and takes no focus. Every state is carried by
## shape, glyph and words as well as colour (DESIGN.md §2.5).

signal step_selected(step: StringName)

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const STEP_WIDTH := 168.0
const STEP_HEIGHT := 40.0
const ICON_SIZE := 16.0
const ICON_LEFT := 10.0
const TEXT_INSET := 34

## The six authoring steps (DESIGN.md §3). Review is the commit surface, not a step.
const DEFAULT_STEPS: Array[Dictionary] = [
	{"id": &"area", "label": "Area", "icon": &"ti-vector-bezier-2"},
	{"id": &"access", "label": "Access", "icon": &"ti-sign-right"},
	{"id": &"streets", "label": "Streets", "icon": &"ti-road"},
	{"id": &"lots", "label": "Lots", "icon": &"ti-layout-grid"},
	{"id": &"gaps_alleys", "label": "Gaps & Alleys", "icon": &"ti-fence"},
	{"id": &"zones", "label": "Zones", "icon": &"ti-building-community"},
]

var _specs: Array = []
var _buttons: Dictionary = {}
var _icons: Dictionary = {}
var _states: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)


## Rebuild the rail from snapshot step rows (`{id, label, enabled, done}`). A bare
## id or label is accepted; an empty list falls back to the six design steps.
func setup(steps: Array, active: StringName = &"") -> void:
	_specs = _normalise(steps)
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_buttons.clear()
	_icons.clear()
	_states.clear()
	for index in _specs.size():
		_add_chip(index, _specs[index])
	set_states(_specs, active)


## Update enabled/done/active without rebuilding, so a snapshot refresh keeps focus.
func set_states(steps: Array, active: StringName) -> void:
	_specs = _normalise(steps)
	for index in _specs.size():
		var spec: Dictionary = _specs[index]
		var id: StringName = spec.get("id", &"")
		if not _buttons.has(id):
			continue
		_states[id] = _state_of(spec, id, active)
		_apply_chip(index, spec, _states[id])


func get_step_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for spec in _specs:
		out.append(StringName(str(spec.get("id", &""))))
	return out


func get_step_button(id: StringName) -> Button:
	return _buttons.get(id) as Button


func get_step_state(id: StringName) -> StringName:
	return StringName(str(_states.get(id, &"")))


func get_step_icon(id: StringName) -> Texture2D:
	var rect := _icons.get(id) as TextureRect
	return rect.texture if rect != null else null


func get_visible_steps() -> int:
	var count := 0
	for id in _buttons:
		var button := _buttons[id] as Button
		if button != null and button.visible:
			count += 1
	return count


func _normalise(steps: Array) -> Array:
	var out: Array = []
	if steps.is_empty():
		out.assign(DEFAULT_STEPS)
	else:
		for entry in steps:
			if entry is Dictionary:
				var row: Dictionary = entry
				if String(str(row.get("id", ""))).is_empty():
					continue
				out.append(row)
			elif entry is String or entry is StringName:
				var id := StringName(str(entry))
				out.append({"id": id, "label": _title_case(String(id))})
	return out


func _title_case(value: String) -> String:
	var words := value.replace("_", " ").split(" ", false)
	var out: Array[String] = []
	for word in words:
		out.append(word.substr(0, 1).to_upper() + word.substr(1))
	return " ".join(out)


func _add_chip(index: int, spec: Dictionary) -> void:
	var id: StringName = spec.get("id", &"")
	var button := Button.new()
	button.name = "Step_%s" % String(id)
	button.text = "%d  %s" % [index + 1, str(spec.get("label", id))]
	button.custom_minimum_size = Vector2(STEP_WIDTH, STEP_HEIGHT)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.tooltip_text = "Step %d: %s" % [index + 1, str(spec.get("label", id))]
	button.pressed.connect(_on_chip_pressed.bind(id))
	add_child(button)
	_buttons[id] = button

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = Icons.get_icon(StringName(str(spec.get("icon", &"ti-circle-dot"))))
	var material := ShaderMaterial.new()
	material.shader = ICON_TINT
	icon.material = material
	button.add_child(icon)
	_icons[id] = icon
	button.resized.connect(_layout_icon.bind(id))


func _layout_icon(id: StringName) -> void:
	var button := _buttons.get(id) as Button
	var icon := _icons.get(id) as TextureRect
	if button == null or icon == null:
		return
	icon.size = Vector2(ICON_SIZE, ICON_SIZE)
	icon.position = Vector2(ICON_LEFT, floorf((button.size.y - ICON_SIZE) * 0.5))


func _state_of(spec: Dictionary, id: StringName, active: StringName) -> StringName:
	if id == active:
		return &"active"
	if not bool(spec.get("enabled", true)):
		return &"disabled"
	if bool(spec.get("done", false)):
		return &"done"
	return &"enabled"


func _apply_chip(index: int, spec: Dictionary, state: StringName) -> void:
	var id: StringName = spec.get("id", &"")
	var button := _buttons.get(id) as Button
	var icon := _icons.get(id) as TextureRect
	if button == null or icon == null:
		return
	var material := icon.material as ShaderMaterial
	var label := str(spec.get("label", id))
	button.disabled = state == &"disabled"
	button.focus_mode = Control.FOCUS_NONE if state == &"disabled" else Control.FOCUS_ALL
	button.set_meta("state", state)

	var bg := Tokens.PEARL_50
	var ink := Tokens.TEXT_900
	var tint := Tokens.BLUE_600
	var done := state == &"done"
	if state == &"active":
		bg = Tokens.INK_900
		ink = Tokens.PEARL_0
		tint = Tokens.PEARL_0
	elif done:
		bg = Tokens.PEARL_100
		ink = Tokens.INK_800
		tint = Tokens.GREEN_500
	elif state == &"disabled":
		bg = Color(1, 1, 1, 0)
		ink = Tokens.TEXT_400
		tint = Tokens.TEXT_400

	button.text = ("      %s" % label) if done else ("%d  %s" % [index + 1, label])
	button.add_theme_stylebox_override("normal", _chip_box(bg))
	button.add_theme_stylebox_override("hover", _chip_box(bg.lightened(0.06) if state != &"active" else Tokens.INK_800))
	button.add_theme_stylebox_override("pressed", _chip_box(Tokens.INK_900))
	button.add_theme_stylebox_override("hover_pressed", _chip_box(Tokens.INK_900))
	button.add_theme_stylebox_override("disabled", _chip_box(Color(1, 1, 1, 0)))
	for key in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(key, ink)
	button.add_theme_color_override("font_pressed_color", Tokens.PEARL_0)
	button.add_theme_color_override("font_disabled_color", Tokens.TEXT_400)
	icon.texture = Icons.get_icon(&"ti-check") if done else Icons.get_icon(
		StringName(str(spec.get("icon", &"ti-circle-dot")))
	)
	if material != null:
		material.set_shader_parameter("tint", tint)
	_layout_icon(id)
	button.queue_redraw()


func _chip_box(bg: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(Tokens.R_SM)
	box.border_color = Tokens.LINE
	box.set_border_width_all(1)
	box.content_margin_left = TEXT_INSET
	box.content_margin_right = 10
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box


func _on_chip_pressed(id: StringName) -> void:
	step_selected.emit(id)
