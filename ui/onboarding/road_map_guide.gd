class_name RoadMapGuide
extends PanelContainer
## RB3.4 first-run teaching card for the road map. It shows only while the plan
## is clean and no bend is pending, and stays hidden for the rest of the session
## after the player dismisses it. It never edits the plan or the graph.

signal dismissed

const CARD_WIDTH := 304.0
const STEPS: Array[String] = [
	"1 · Click the ground to start a road.",
	"2 · Click again to add a bend. Drag the middle dot to curve it.",
	"3 · Free, Grid, Angle and Road control snapping. Guides show nearby lines.",
	"4 · Curve (C), Straighten (S), Finish (Enter). Esc cancels a drag.",
]

static var _session_dismissed := false

var _body: VBoxContainer = null
var _dismiss_button: Button = null
var _built := false


static func reset_memory() -> void:
	_session_dismissed = false


static func is_dismissed() -> bool:
	return _session_dismissed


static func dismiss_for_session() -> void:
	_session_dismissed = true


static func should_show(snapshot: Dictionary) -> bool:
	if snapshot.is_empty() or not bool(snapshot.get("active", true)):
		return false
	if _session_dismissed:
		return false
	if bool(snapshot.get("dirty", false)) or bool(snapshot.get("inspecting", false)):
		return false
	var pending: Variant = snapshot.get("pending_nodes", [])
	if pending is Array and not (pending as Array).is_empty():
		return false
	return true


static func step_lines() -> Array[String]:
	var out: Array[String] = []
	out.assign(STEPS)
	return out


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme_type_variation = &"CardPanel"
	custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	_ensure_built()


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_body = VBoxContainer.new()
	_body.name = "GuideBody"
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_theme_constant_override("separation", 4)
	add_child(_body)
	var title := Label.new()
	title.name = "GuideTitle"
	title.text = "First time drawing a road?"
	title.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	title.add_theme_color_override("font_color", Tokens.TEXT_900)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(title)
	for line in STEPS:
		var row := Label.new()
		row.text = line
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size.x = CARD_WIDTH - 16.0
		row.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
		row.add_theme_color_override("font_color", Tokens.TEXT_500)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_body.add_child(row)
	_dismiss_button = Button.new()
	_dismiss_button.name = "GuideDismiss"
	_dismiss_button.text = "Got it"
	_dismiss_button.theme_type_variation = &"PillButton"
	_dismiss_button.focus_mode = Control.FOCUS_ALL
	_dismiss_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dismiss_button.tooltip_text = "Hide this guide until the next session."
	_dismiss_button.pressed.connect(_on_dismiss_pressed)
	_body.add_child(_dismiss_button)


func refresh(snapshot: Dictionary) -> void:
	_ensure_built()
	visible = should_show(snapshot)


func dismiss() -> void:
	_session_dismissed = true
	visible = false
	dismissed.emit()


func get_dismiss_button() -> Button:
	_ensure_built()
	return _dismiss_button


func get_steps() -> Array[String]:
	_ensure_built()
	var out: Array[String] = []
	for child in _body.get_children():
		if child is Label and child.name != "GuideTitle":
			out.append((child as Label).text)
	return out


func _on_dismiss_pressed() -> void:
	dismiss()
