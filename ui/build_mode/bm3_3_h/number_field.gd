extends HBoxContainer
## One exact measurement (BM3.3): a caption, a step down, a typed value and a step
## up. Enter or leaving the field commits, Esc takes the typing back. Typing is
## safe from map keys because the builder leaves every key to a focused LineEdit.

## The player asked for `value`, for whatever `target` was when they started.
signal committed(value: float, target: Variant)

var caption: Label = null
var line: LineEdit = null
var down: Button = null
var up: Button = null
## What is being measured, so a late commit never lands on something else.
var target: Variant = null

var _value := 0.0
var _step := 0.5
var _decimals := 1
var _shown := ""
var _typed_for: Variant = null


func setup(title: String, step: float, decimals: int, make_button: Callable) -> void:
	_step = step
	_decimals = decimals
	add_theme_constant_override("separation", 4)
	caption = Label.new()
	caption.text = title
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(caption)
	down = make_button.call("", "%s: less" % title, func() -> void: _nudge(-1), "ti-minus")
	add_child(down)
	line = LineEdit.new()
	line.custom_minimum_size.x = 64
	line.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.tooltip_text = "%s: type a value and press Enter" % title
	line.max_length = 8
	line.select_all_on_focus = true
	line.focus_entered.connect(func() -> void: _typed_for = target)
	line.text_submitted.connect(func(_text: String) -> void: line.release_focus())
	line.focus_exited.connect(_commit)
	line.gui_input.connect(_on_line_input)
	add_child(line)
	up = make_button.call("", "%s: more" % title, func() -> void: _nudge(1), "ti-plus")
	add_child(up)


## A field being typed into keeps the player's text until it is committed.
func show_value(value: float, of: Variant) -> void:
	var moved: bool = typeof(of) != typeof(target) or of != target
	target = of
	if line.has_focus() and not moved:
		return
	_value = value
	_shown = String.num(value, _decimals) if _decimals > 0 else str(roundi(value))
	line.text = _shown
	_typed_for = target


func value() -> float:
	return _value


func _nudge(direction: int) -> void:
	committed.emit(_value + _step * direction, target)


func _commit() -> void:
	var text := line.text.strip_edges().replace(",", ".")
	if text == _shown:
		return
	line.text = _shown
	if text.is_valid_float() and typeof(_typed_for) == typeof(target) and _typed_for == target:
		committed.emit(text.to_float(), target)


func _on_line_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		line.text = _shown
		line.release_focus()
		line.accept_event()
