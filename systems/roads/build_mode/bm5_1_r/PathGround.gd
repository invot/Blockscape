class_name PathGround
extends RefCounted
## The grade around one path, copied so that its mesh can be built on another thread while
## the player goes on sculpting. The same triangles as TerrainCanvas.get_grade_at().

var _heights := PackedFloat32Array()
var _origin := Vector2.ZERO
var _step := 1.0
var _across := 0
var _down := 0


func _init(area: Rect2) -> void:
	var canvas := TerrainService.get_canvas()
	if canvas == null:
		return
	_step = canvas.get_quad_spacing()
	var half := canvas.config.district_size * 0.5
	var first := ((area.position + Vector2.ONE * half) / _step).floor()
	var last := ((area.end + Vector2.ONE * half) / _step).ceil()
	_origin = first * _step - Vector2.ONE * half
	_across = int(last.x - first.x) + 1
	_down = int(last.y - first.y) + 1
	for row in _down:
		for column in _across:
			_heights.append(canvas.get_height_at(_origin.x + column * _step, _origin.y + row * _step))


func print_of() -> int:
	return hash(_heights)


func height(x: float, z: float) -> float:
	if _across < 2 or _down < 2:
		return 0.0
	var u := clampf((x - _origin.x) / _step, 0.0, _across - 1.0)
	var v := clampf((z - _origin.y) / _step, 0.0, _down - 1.0)
	var column := mini(int(u), _across - 2)
	var row := mini(int(v), _down - 2)
	u -= column
	v -= row
	var at := row * _across + column
	var a := _heights[at]
	var c := _heights[at + _across + 1]
	if u >= v:
		var d := _heights[at + 1]
		return a + u * (d - a) + v * (c - d)
	var b := _heights[at + _across]
	return a + v * (b - a) + u * (c - b)


func at(plan: Vector2) -> float:
	return height(plan.x, plan.y)
