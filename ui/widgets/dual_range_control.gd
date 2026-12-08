class_name DualRangeControl
extends Control
## Two handles on one stepped track (skill 07 §5); lo never crosses hi.

signal changed(lo: float, hi: float)

const KNOB_SIZE := 16.0
const TRACK_HEIGHT := 6.0

@export var min_value := 0.0
@export var max_value := 1.0
@export var step := 0.05

var _lo := 0.0
var _hi := 1.0
var lo: float:
	get:
		return _lo
	set(value):
		var next := clampf(value, min_value, _hi)
		if is_equal_approx(next, _lo):
			return
		_lo = next
		queue_redraw()
		changed.emit(_lo, _hi)
var hi: float:
	get:
		return _hi
	set(value):
		var next := clampf(value, _lo, max_value)
		if is_equal_approx(next, _hi):
			return
		_hi = next
		queue_redraw()
		changed.emit(_lo, _hi)

var _dragging := -1


func _ready() -> void:
	custom_minimum_size = Vector2(180, 24)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_lo = clampf(_lo, min_value, max_value)
	_hi = clampf(_hi, _lo, max_value)
	queue_redraw()


func set_range(new_lo: float, new_hi: float) -> void:
	var a := _snap(new_lo)
	var b := _snap(new_hi)
	var next_lo := minf(a, b)
	var next_hi := maxf(a, b)
	if is_equal_approx(next_lo, lo) and is_equal_approx(next_hi, hi):
		return
	_lo = next_lo
	_hi = next_hi
	queue_redraw()
	changed.emit(_lo, _hi)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse.pressed:
			_dragging = _nearest_handle(mouse.position.x)
			_drag_to(mouse.position.x)
		else:
			_dragging = -1
		accept_event()
	elif event is InputEventMouseMotion and _dragging >= 0:
		_drag_to((event as InputEventMouseMotion).position.x)
		accept_event()


func _drag_to(x: float) -> void:
	var value := _value_for(x)
	var next_lo := lo
	var next_hi := hi
	if _dragging == 0:
		next_lo = minf(value, hi)
	else:
		next_hi = maxf(value, lo)
	if is_equal_approx(next_lo, lo) and is_equal_approx(next_hi, hi):
		return
	_lo = next_lo
	_hi = next_hi
	queue_redraw()
	changed.emit(_lo, _hi)


func _nearest_handle(x: float) -> int:
	var x_lo := _x_for(lo)
	var x_hi := _x_for(hi)
	# Collapsed range: right of the shared knob expands hi, left expands lo.
	if absf(x_lo - x_hi) < 0.5:
		return 0 if x < x_lo else 1
	return 0 if absf(x - x_lo) <= absf(x - x_hi) else 1


func _x_for(value: float) -> float:
	var span := maxf(max_value - min_value, 0.0001)
	var usable := maxf(size.x - KNOB_SIZE, 1.0)
	return KNOB_SIZE * 0.5 + (clampf(value, min_value, max_value) - min_value) / span * usable


func _value_for(x: float) -> float:
	var span := maxf(max_value - min_value, 0.0001)
	var usable := maxf(size.x - KNOB_SIZE, 1.0)
	return _snap(min_value + clampf((x - KNOB_SIZE * 0.5) / usable, 0.0, 1.0) * span)


func _snap(value: float) -> float:
	var clamped := clampf(value, min_value, max_value)
	if step <= 0.0:
		return clamped
	var steps := roundf((clamped - min_value) / step)
	return clampf(min_value + steps * step, min_value, max_value)


func _draw() -> void:
	var mid := size.y * 0.5
	var track := Rect2(
		KNOB_SIZE * 0.5,
		mid - TRACK_HEIGHT * 0.5,
		maxf(size.x - KNOB_SIZE, 1.0),
		TRACK_HEIGHT
	)
	draw_rect(track, Tokens.PEARL_200)

	var x_lo := _x_for(lo)
	var x_hi := _x_for(hi)
	if x_hi > x_lo:
		draw_rect(Rect2(x_lo, mid - TRACK_HEIGHT * 0.5, x_hi - x_lo, TRACK_HEIGHT), Tokens.BLUE_500)
	for x in [x_lo, x_hi]:
		draw_circle(Vector2(x, mid), KNOB_SIZE * 0.5, Tokens.PEARL_0)
		draw_circle(Vector2(x, mid), KNOB_SIZE * 0.5, Tokens.BLUE_500, false, 2.0)
