class_name OverlayRampBar
extends Control
## The low / middle / high colour key of an overlay (lane H, UX2.5).
##
## Its three colours come from `GameSettings.palette_colors()` for the active
## `access/palette` (through `OverlayCatalog.ramp_colors()`), so the map legend
## follows every colour-blind palette. The low and high ends also carry a pattern
## (vertical stripes low, dots high) so the key never depends on colour alone.

const WIDTH := 36.0
const HEIGHT := 10.0
const PATTERN_INK := Color(0.04, 0.09, 0.16, 0.42)

var _colors: Array[Color] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	_colors = OverlayCatalog.ramp_colors()


func _ready() -> void:
	if _colors.is_empty():
		_colors = OverlayCatalog.ramp_colors()
	queue_redraw()


func set_colors(colors: Array[Color]) -> void:
	var next: Array[Color] = []
	for color in colors:
		next.append(color)
	if next == _colors:
		return
	_colors = next
	queue_redraw()


func get_colors() -> Array[Color]:
	return _colors.duplicate()


func get_segment_color(index: int) -> Color:
	if index < 0 or index >= _colors.size():
		return Color(0.5, 0.5, 0.5)
	return _colors[index]


## The non-colour cue for each end: `hatch` marks the low end, `dots` marks the high.
func get_patterns() -> Array[StringName]:
	return OverlayCatalog.ramp_patterns()


func _draw() -> void:
	if _colors.is_empty():
		return
	var width := size.x
	var height := size.y
	var segment := width / 3.0
	for index in 3:
		var left := segment * float(index)
		var rect := Rect2(left, 0.0, segment, height)
		var color := _colors[index] if index < _colors.size() else Color(0.5, 0.5, 0.5)
		draw_rect(rect, color)
		if index == 0:
			_draw_hatch(rect)
		elif index == 2:
			_draw_dots(rect)
	draw_rect(Rect2(Vector2.ZERO, size), Tokens.LINE_STRONG, false, 1.0)


func _draw_hatch(rect: Rect2) -> void:
	for stripe in 3:
		var x := rect.position.x + rect.size.x * (0.2 + 0.3 * float(stripe))
		draw_line(
			Vector2(x, rect.position.y + 1.0),
			Vector2(x, rect.end.y - 1.0),
			PATTERN_INK,
			1.0
		)


func _draw_dots(rect: Rect2) -> void:
	var y := rect.position.y + rect.size.y * 0.5
	for dot in 3:
		var x := rect.position.x + rect.size.x * (0.2 + 0.3 * float(dot))
		draw_circle(Vector2(x, y), 1.1, PATTERN_INK)
