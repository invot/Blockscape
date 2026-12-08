class_name StatusDot
extends Control
## The mock's 9 px status dot with a soft glow, drawn in _draw with no children.

@export var color: Color = Tokens.GREEN_500:
	set(new_color):
		color = new_color
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(Tokens.CHIP_DOT, Tokens.CHIP_DOT)
	queue_redraw()


func _draw() -> void:
	var diameter := minf(size.x, size.y)
	var radius := diameter * 0.5
	var center := size * 0.5
	draw_circle(center, radius + 3.0, Color(color.r, color.g, color.b, 0.18))
	draw_circle(center, radius, color)
