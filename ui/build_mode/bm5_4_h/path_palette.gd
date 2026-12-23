extends PanelContainer
## The path choices beside the block builder's tool rail: the drawer's list, so
## Build, Terrain and the builder offer the same surfaces, names, prices and modes.

signal chosen(action: StringName)

const WIDTH := 320.0

## Action id -> Button.
var buttons: Dictionary = {}
var _scroll: ScrollContainer
var _column: VBoxContainer


func _init() -> void:
	theme_type_variation = &"CardPanel"
	visible = false
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_column = VBoxContainer.new()
	_column.custom_minimum_size.x = WIDTH
	_column.add_theme_constant_override("separation", 6)
	_scroll.add_child(_column)
	var note := Label.new()
	note.text = BuilderPathChoices.DRAFT_KEPT
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = WIDTH
	note.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_column.add_child(note)
	var grid := GridContainer.new()
	grid.columns = 2
	_column.add_child(grid)
	for choice in BuilderPathChoices.choices():
		var button := Button.new()
		button.theme_type_variation = &"PillButton"
		button.text = str(choice["label"])
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 34.0
		button.add_theme_constant_override("icon_max_width", 28)
		var action: StringName = choice["action"]
		button.pressed.connect(func() -> void: chosen.emit(action))
		grid.add_child(button)
		buttons[action] = button


## Shows the list at `at`, inside a room of `room`, with current prices and reasons.
func open(at: Vector2, room: Vector2) -> void:
	visible = true
	for choice in BuilderPathChoices.choices(BuilderPathChoices.path_count() > 0):
		var button: Button = buttons[choice["action"]]
		var surface: StringName = choice["surface"]
		button.icon = BuilderPathChoices.swatch(surface) if surface != &"" else Icons.get_icon(choice["icon"])
		button.tooltip_text = str(choice["description"])
		button.modulate.a = 0.5 if choice.has("blocked") else 1.0
	position = at
	var wanted := _column.get_combined_minimum_size()
	_scroll.custom_minimum_size = Vector2(wanted.x, minf(wanted.y, room.y - at.y - 32.0))
	reset_size()
