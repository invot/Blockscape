extends SettingCard
## A setting card that still shows its control in an item band narrower than the
## card (BM4.4; the drawer at 150 %): the control drops under the title and the
## description stays in the tooltip.

var _row: BoxContainer = null
var _narrow := false


func _ensure_built() -> void:
	if _built:
		return
	super._ensure_built()
	# An HBoxContainer cannot turn; a plain BoxContainer holding the same can.
	var fixed := get_child(0) as HBoxContainer
	_row = BoxContainer.new()
	_row.add_theme_constant_override("separation", 10)
	for child in fixed.get_children():
		fixed.remove_child(child)
		_row.add_child(child)
	remove_child(fixed)
	fixed.free()
	add_child(_row)


## `room` is the width the card may take; the row's own width comes back with false.
func set_narrow(value: bool, room: float = 0.0) -> void:
	_narrow = value
	_apply()
	if not value:
		return
	_row.vertical = true
	_row.add_theme_constant_override("separation", 0)
	_description.visible = false
	tooltip_text = _description_text
	custom_minimum_size.x = minf(Tokens.SETTING_CARD_WIDTH, room)
	for label: Label in [_title]:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for option: Node in _control_host.find_children("*", "OptionButton", true, false) + [_control]:
		if option is OptionButton:
			(option as OptionButton).fit_to_longest_item = false
			(option as OptionButton).clip_text = true
			(option as OptionButton).custom_minimum_size.x = custom_minimum_size.x - 2 * Tokens.SETTING_CARD_PAD_H
	if _control is GridContainer:
		_stack_buttons(_control as GridContainer)


## A card of buttons only: they name themselves, so two rows of them take the
## title's place and the card's vertical padding.
func _stack_buttons(grid: GridContainer) -> void:
	_text_column.visible = false
	grid.columns = 2
	grid.add_theme_constant_override("v_separation", 2)
	var flat := get_theme_stylebox("panel").duplicate() as StyleBox
	flat.content_margin_top = 0.0
	flat.content_margin_bottom = 0.0
	add_theme_stylebox_override("panel", flat)


func is_narrow() -> bool:
	return _narrow


func _apply() -> void:
	if _row != null and not _narrow:
		_row.vertical = false
		_row.add_theme_constant_override("separation", 10)
		_title.clip_text = false
		_text_column.visible = true
		if _control is GridContainer:
			(_control as GridContainer).columns = maxi(_control.get_child_count(), 1)
			(_control as GridContainer).add_theme_constant_override("v_separation", 6)
	super._apply()
