class_name PipMeter
extends Control
## Eight 8x8 pips, drawn in _draw with no child nodes (skill 07 §5).
## Filled count follows the mock's `(value * segments) > i`, so 0.82 of 8 = 7.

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


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_min_size()


func filled_pips() -> int:
	if value <= 0.0:
		return 0
	return clampi(ceili(value * float(segments)), 0, segments)


func _draw() -> void:
	var filled := filled_pips()
	for i in segments:
		var rect := Rect2(
			Vector2(float(i) * float(Tokens.PIP_SIZE + Tokens.PIP_GAP), 0.0),
			Vector2(Tokens.PIP_SIZE, Tokens.PIP_SIZE)
		)
		var box := StyleBoxFlat.new()
		box.bg_color = color if i < filled else Tokens.PEARL_200
		box.set_corner_radius_all(Tokens.PIP_RADIUS)
		draw_style_box(box, rect)


func _update_min_size() -> void:
	var width := segments * Tokens.PIP_SIZE + maxi(segments - 1, 0) * Tokens.PIP_GAP
	custom_minimum_size = Vector2(float(width), float(Tokens.PIP_SIZE))
