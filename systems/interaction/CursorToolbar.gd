class_name CursorToolbar
extends Control
## The floating cursor toolbar (skills/07 §3, skills/11 §9): Select, Eyedropper,
## Demolish, Paint. It follows the pointer in Build mode with screen-edge clamping,
## hides while a stroke is armed or a modal is open, and asks for a tool through
## EventBus.action_requested("tool:<id>") — the same channel the Build sheet uses, so
## no lane imports another and the id is derivable from ToolBase.tool_id.
##
## Paint is present and disabled until 0.4: a missing entry point is a worse lie than
## a greyed-out one.

const TOOL_ACTION_PREFIX := "tool:"
const GAP := 24.0
const EDGE := 12.0
## Keep clear of the district chip and the scenario card in the top-left corner.
const TOP_CLEAR := 110.0
const ICON_DIR := "res://assets/icons/"

const TOOLS := [
	{"id": &"select", "label": "Select", "icon": &"ti-pointer", "enabled": true,
		"tooltip": "Inspect what is under the pointer"},
	{"id": &"eyedropper", "label": "Sample", "icon": &"ti-color-picker", "enabled": true,
		"tooltip": "Copy a shell, road profile, lot or prop"},
	{"id": &"demolish", "label": "Demolish", "icon": &"ti-bulldozer", "enabled": true,
		"tooltip": "Click or drag to remove"},
	{"id": &"paint", "label": "Paint", "icon": &"ti-brush", "enabled": false,
		"tooltip": "Materials arrive with 0.4"},
]

var _panel: PanelContainer = null
var _buttons: Dictionary = {} ## StringName -> Button


func _ready() -> void:
	name = "CursorToolbar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if not EventBus.tool_activated.is_connected(_on_tool_changed):
		EventBus.tool_activated.connect(_on_tool_changed)
	if not EventBus.tool_deactivated.is_connected(_on_tool_changed):
		EventBus.tool_deactivated.connect(_on_tool_changed)
	visible = false


func _exit_tree() -> void:
	if EventBus.tool_activated.is_connected(_on_tool_changed):
		EventBus.tool_activated.disconnect(_on_tool_changed)
	if EventBus.tool_deactivated.is_connected(_on_tool_changed):
		EventBus.tool_deactivated.disconnect(_on_tool_changed)


func _process(_delta: float) -> void:
	# Docked, not pointer-following: a menu that chases the pointer can never be
	# clicked. It sits on the left screen edge, centred between the top-left chips
	# and the bottom drawer, in the two authoring modes.
	var visible_now := is_mode_shown(GameState.mode) \
		and GameState.play_state != GameState.PlayState.MODAL
	if visible_now and WorldRefs.current == null:
		visible_now = false
	if not visible_now:
		visible = false
		return
	var parent := get_parent_control()
	var area := parent.size if parent != null else get_viewport_rect().size
	var wanted := _panel.get_combined_minimum_size()
	size = wanted
	position = dock_position(area, wanted)
	_panel.position = Vector2.ZERO
	_panel.size = wanted
	visible = true


## Modes that author the world and so get the toolbar.
static func is_mode_shown(mode: int) -> bool:
	return mode == GameState.Mode.BUILD or mode == GameState.Mode.LANDSCAPE


## Flush with the left edge, vertically centred in `area`, never above TOP_CLEAR.
static func dock_position(area: Vector2, wanted: Vector2) -> Vector2:
	var y := roundf((area.y - wanted.y) * 0.5)
	return Vector2(0.0, maxf(y, TOP_CLEAR))


# --- public surface ---------------------------------------------------------

func get_tool_button(id: StringName) -> Button:
	return _buttons.get(id) as Button


func get_tool_count() -> int:
	return _buttons.size()


func is_tool_enabled(id: StringName) -> bool:
	var button := get_tool_button(id)
	return button != null and not button.disabled


# --- build ------------------------------------------------------------------

func _build() -> void:
	var glass := GlassPanel.new()
	glass.name = "Panel"
	glass.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(glass)
	# Docked into the left edge: square where it touches the edge, round facing the world.
	glass.set_corner_radii(0, Tokens.DOCK_RADIUS, Tokens.DOCK_RADIUS, 0)
	_panel = glass
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	margin.add_child(row)
	for entry in TOOLS:
		var button := Button.new()
		button.name = String(entry["id"])
		button.text = str(entry["label"])
		button.tooltip_text = str(entry["tooltip"])
		button.theme_type_variation = &"PillButton"
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.disabled = not bool(entry["enabled"])
		button.icon = _icon(StringName(entry["icon"]))
		button.add_theme_font_size_override("font_size", 11)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_constant_override("icon_max_width", 16)
		button.custom_minimum_size = Vector2(104.0, 30.0)
		var tool_id: StringName = entry["id"]
		button.pressed.connect(func() -> void: _request(tool_id))
		row.add_child(button)
		_buttons[tool_id] = button


func _icon(key: StringName) -> Texture2D:
	return Icons.get_icon(key)


func _request(tool_id: StringName) -> void:
	EventBus.action_requested.emit(StringName(TOOL_ACTION_PREFIX + String(tool_id)), null)


func _on_tool_changed(tool_id: StringName) -> void:
	for id in _buttons:
		var button: Button = _buttons[id]
		if button == null:
			continue
		button.set_pressed_no_signal(id == tool_id)
