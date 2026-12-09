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
	var visible_now := GameState.mode == GameState.Mode.BUILD \
		and GameState.play_state != GameState.PlayState.MODAL
	var refs := WorldRefs.current
	if visible_now and refs == null:
		visible_now = false
	if visible_now and refs != null and refs.world_viewport == null:
		visible_now = false
	if visible_now:
		var tool := ToolService.get_active_tool()
		if tool != null and tool.is_armed():
			visible_now = false
	if not visible_now:
		visible = false
		return
	var viewport := refs.world_viewport
	var host := viewport.get_parent() as Control
	if host == null:
		visible = false
		return
	var mouse := viewport.get_mouse_position()
	var world_size := Vector2(viewport.size)
	if world_size.x <= 0.0 or world_size.y <= 0.0:
		visible = false
		return
	if not Rect2(Vector2.ZERO, world_size).has_point(mouse):
		visible = false
		return
	var host_rect := host.get_global_rect()
	var screen_scale := host_rect.size / world_size
	var point := host_rect.position + mouse * screen_scale
	var parent := get_parent_control()
	if parent != null:
		point -= parent.global_position
	# The root is a bare Control, so its own minimum size ignores the panel child.
	# Without the panel's extent the clamp lets the toolbar run off the right or bottom
	# edge, which is exactly what the edge clamp exists to prevent.
	var wanted := _panel.get_combined_minimum_size()
	var limit := host_rect.size - wanted - Vector2(EDGE, EDGE)
	size = wanted
	position = Vector2(
		clampf(point.x + GAP, EDGE, maxf(limit.x, EDGE)),
		clampf(point.y + GAP, EDGE, maxf(limit.y, EDGE))
	)
	visible = true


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
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.theme_type_variation = &"CardPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	_panel.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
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
		var tool_id: StringName = entry["id"]
		button.pressed.connect(func() -> void: _request(tool_id))
		row.add_child(button)
		_buttons[tool_id] = button


func _icon(key: StringName) -> Texture2D:
	var path := ICON_DIR + String(key) + ".svg"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _request(tool_id: StringName) -> void:
	EventBus.action_requested.emit(StringName(TOOL_ACTION_PREFIX + String(tool_id)), null)


func _on_tool_changed(tool_id: StringName) -> void:
	for id in _buttons:
		var button: Button = _buttons[id]
		if button == null:
			continue
		button.set_pressed_no_signal(id == tool_id)
