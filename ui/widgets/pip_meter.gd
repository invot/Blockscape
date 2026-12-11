class_name PipMeter
extends Control
## Eight pips, drawn in _draw with no child nodes (skill 07 §5).
## Filled count follows the mock's `(value * segments) > i`, so 0.82 of 8 = 7.
## Horizontal: 8 x 8 squares left to right. Vertical: short wide pips filling
## bottom-up, the compact vitals column (Tokens.VPIP_*).

@export var value: float = 0.0:
	set(new_value):
		value = clampf(new_value, 0.0, 1.0)
		queue_redraw()

@export var color: Color = Tokens.BLUE_500:
	set(new_value):
		color = new_value
		queue_redraw()

@export var segments: int = 8:
	set(new_value):
		segments = maxi(1, new_value)
		_update_min_size()
		queue_redraw()

@export var vertical: bool = false:
	set(new_value):
		vertical = new_value
		_update_min_size()
		queue_redraw()

var _filled_style := StyleBoxFlat.new()
var _empty_style := StyleBoxFlat.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for style in [_filled_style, _empty_style]:
		style.set_corner_radius_all(1 if vertical else Tokens.PIP_RADIUS)
	_update_min_size()


func filled_pips() -> int:
	if value <= 0.0:
		return 0
	return clampi(ceili(value * float(segments)), 0, segments)


func _draw() -> void:
	var filled := filled_pips()
	_filled_style.bg_color = color
	_empty_style.bg_color = Tokens.PEARL_200
	for i in segments:
		draw_style_box(_filled_style if i < filled else _empty_style, _pip_rect(i))


func _pip_rect(i: int) -> Rect2:
	if vertical:
		# Pip 0 sits at the bottom, so the column fills upward.
		var y := size.y - float(i + 1) * Tokens.VPIP_HEIGHT - float(i) * Tokens.VPIP_GAP
		return Rect2(Vector2(0.0, y), Vector2(Tokens.VPIP_WIDTH, Tokens.VPIP_HEIGHT))
	return Rect2(
		Vector2(float(i) * float(Tokens.PIP_SIZE + Tokens.PIP_GAP), 0.0),
		Vector2(Tokens.PIP_SIZE, Tokens.PIP_SIZE)
	)


func _update_min_size() -> void:
	if vertical:
		var height := segments * Tokens.VPIP_HEIGHT + maxi(segments - 1, 0) * Tokens.VPIP_GAP
		custom_minimum_size = Vector2(float(Tokens.VPIP_WIDTH), float(height))
		return
	var width := segments * Tokens.PIP_SIZE + maxi(segments - 1, 0) * Tokens.PIP_GAP
	custom_minimum_size = Vector2(float(width), float(Tokens.PIP_SIZE))
