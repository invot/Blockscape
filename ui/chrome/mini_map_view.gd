class_name MiniMapView
extends Control
## 76 x 76 placeholder minimap: pearl card, 8 px grid, inset white ring.
## P1.5 replaces the body of _draw with parcels, roads and the camera frustum.

const GRID_STEP := 9.5
const INSET := 6.0

var _background := StyleBoxFlat.new()
var _ring := StyleBoxFlat.new()


func _ready() -> void:
	custom_minimum_size = Vector2(Tokens.MINIMAP_SIZE, Tokens.MINIMAP_SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background.bg_color = Tokens.PEARL_100
	_background.set_corner_radius_all(Tokens.MINIMAP_RADIUS)
	_ring.bg_color = Color(1, 1, 1, 0)
	_ring.border_color = Color(1, 1, 1, 0.6)
	_ring.set_border_width_all(Tokens.MINIMAP_RING)
	_ring.set_corner_radius_all(Tokens.MINIMAP_RADIUS - 4)
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_style_box(_background, rect)
	var inner := rect.grow(-INSET)
	var x := inner.position.x
	while x <= inner.end.x:
		draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), Tokens.LINE, 1.0)
		x += GRID_STEP
	var y := inner.position.y
	while y <= inner.end.y:
		draw_line(Vector2(inner.position.x, y), Vector2(inner.end.x, y), Tokens.LINE, 1.0)
		y += GRID_STEP
	draw_style_box(_ring, rect.grow(-1.5))
	draw_circle(size * 0.5, 2.0, Tokens.BLUE_500)
