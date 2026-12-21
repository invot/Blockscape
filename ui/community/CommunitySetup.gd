class_name CommunitySetup
extends VBoxContainer
## Pick a district use and starting dimensions before arming the outline tool.

signal accepted(settings: Dictionary)

const USES := [
	[&"housing", "Housing", "Homes and gardens"],
	[&"commercial", "Commercial", "Shops and cafés"],
	[&"office", "Office", "Larger sites for offices"],
	[&"mixed", "Mixed", "Two homes per shop"],
	[&"public", "Public areas", "Civic buildings and parks"],
	[&"industrial", "Industrial", "Workshops and warehouses"],
]
const SIZES := [Vector2(12, 20), Vector2(18, 28), Vector2(26, 36)]
const PATTERNS := [&"grid", &"curving", &"courts", &"mixed"]
var _use := &"housing"
var _size_group := ButtonGroup.new()
var _pattern_group := ButtonGroup.new()
var _detail := Label.new()
var _growth := CheckButton.new()


func setup(shape: String, preset: bool) -> void:
	add_theme_constant_override("separation", 6)
	_heading("Community type")
	var uses := _grid(3)
	var group := ButtonGroup.new()
	for row in USES:
		var choice := _choice(uses, group, row[1])
		choice.tooltip_text = row[2]
		choice.pressed.connect(_choose_use.bind(row))
	_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_detail)
	_heading("Target lot size in metres")
	var sizes := _grid(3)
	for size_m in SIZES:
		_choice(sizes, _size_group, "%d × %d" % [size_m.x, size_m.y])
	if not preset:
		_heading("Street layout")
		var patterns := _grid(2)
		for pattern in PATTERNS:
			_choice(patterns, _pattern_group, String(pattern).capitalize())
	group.get_buttons()[0].button_pressed = true
	_choose_use(USES[0])
	_growth.text = "Grow buildings on vacant lots"
	_growth.button_pressed = true
	_growth.custom_minimum_size.y = 44
	_growth.tooltip_text = "Turn off to choose every lot design yourself."
	add_child(_growth)
	var help := Label.new()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.text = "Draw a generous area. Streets and lots fill it automatically. Review the layout and price before building."
	add_child(help)
	var start := Button.new()
	start.name = "DrawBoundary"
	start.text = "Draw " + ("boundary" if preset else shape)
	start.custom_minimum_size.y = 48
	start.pressed.connect(_submit)
	add_child(start)


func _choose_use(row: Array) -> void:
	_use = row[0]
	_detail.text = row[2]
	var default_size := SIZES.find(GridManager.lot_size)
	if _use in [&"industrial", &"office", &"public"]:
		default_size = 2
	_size_group.get_buttons()[default_size if default_size >= 0 else 1].button_pressed = true


func _submit() -> void:
	var layout := _pattern_group.get_pressed_button()
	var index := _pattern_group.get_buttons().find(layout)
	accepted.emit({
		"land_use": _use,
		"auto_grow": _growth.button_pressed,
		"size": SIZES[_size_group.get_buttons().find(_size_group.get_pressed_button())],
		"pattern": PATTERNS[maxi(index, 0)],
	})


func _heading(title: String) -> void:
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 16)
	add_child(heading)


func _grid(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	add_child(grid)
	return grid


func _choice(grid: GridContainer, group: ButtonGroup, title: String) -> Button:
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.button_group = group
	button.custom_minimum_size.y = 44
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(button)
	button.button_pressed = group.get_buttons().size() == 1
	return button
