class_name DistrictStatusChip
extends GlassPanel
## Docked into the top-left corner: status dot, district name, population, founded year.
## Clicking it is the only way to open the District Overview modal.

signal overview_requested()

var _dot: StatusDot = null
var _name: Label = null
var _population: Label = null
var _founded: Label = null


func _ready() -> void:
	super._ready()
	set_corner_radii(0, 0, Tokens.DOCK_RADIUS, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "District overview"
	_build()
	refresh()


func refresh() -> void:
	if _name == null:
		return
	_name.text = GameState.district_name
	_population.text = "Pop. %d" % GameState.population
	_founded.text = "Founded %d" % GameState.founded_year


func activate() -> void:
	overview_requested.emit()


func get_name_text() -> String:
	return _name.text if _name != null else ""


func get_population_text() -> String:
	return _population.text if _population != null else ""


func get_founded_text() -> String:
	return _founded.text if _founded != null else ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			activate()
			accept_event()


func _build() -> void:
	if _name != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", Tokens.CHIP_PADDING_H)
	margin.add_theme_constant_override("margin_top", Tokens.CHIP_PADDING_V)
	margin.add_theme_constant_override("margin_bottom", Tokens.CHIP_PADDING_V)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	margin.add_child(row)

	_dot = StatusDot.new()
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_dot)

	_name = Label.new()
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_name.add_theme_color_override("font_color", Tokens.TEXT_900)
	_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_name)

	row.add_child(_divider())

	_population = _meta_label()
	row.add_child(_population)

	_founded = _meta_label()
	row.add_child(_founded)


func _meta_label() -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	label.add_theme_color_override("font_color", Tokens.TEXT_500)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 12)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider
