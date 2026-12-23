class_name SnapGuides
extends RefCounted
## Where a moving plan rectangle lines up with its neighbours, and the line that shows it
## (BM3.2). Pure: x is axis 0, z is axis 1. Pair it with ScreenSnap.

## Neighbours further away than this give no guide.
const REACH_M := 30.0
const OVERHANG_M := 0.6
const SAME_M := 0.001


## Every value `moving.position[axis]` could take to line up with one of `others`: flush
## edges, then centres, then edge to edge. `{"at": float, "line": float, "other": Rect2}`,
## `line` being the coordinate of the guide itself.
## `centre_first`: for things placed by their centre, whose edges nobody sees.
static func candidates(
	moving: Rect2, others: Array[Rect2], axis: int, centre_first: bool = false
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var size := moving.size[axis]
	for other in others:
		if not moving.grow(REACH_M).intersects(other, true):
			continue
		var low := other.position[axis]
		var high := other.end[axis]
		var middle := (low + high) * 0.5
		if centre_first:
			_add(out, middle - size * 0.5, middle, other)
		_add(out, low, low, other)
		_add(out, high - size, high, other)
		_add(out, middle - size * 0.5, middle, other)
		_add(out, high, high, other)
		_add(out, low - size, low, other)
	return out


## The guide as two plan points, long enough to touch both rectangles.
static func line(guide: Dictionary, moved: Rect2, axis: int) -> PackedVector2Array:
	var other: Rect2 = guide["other"]
	var across := 1 - axis
	var from := Vector2.ZERO
	var to := Vector2.ZERO
	from[axis] = float(guide["line"])
	to[axis] = float(guide["line"])
	from[across] = minf(other.position[across], moved.position[across]) - OVERHANG_M
	to[across] = maxf(other.end[across], moved.end[across]) + OVERHANG_M
	return PackedVector2Array([from, to])


static func _add(out: Array[Dictionary], at: float, line_at: float, other: Rect2) -> void:
	for known in out:
		if absf(float(known["at"]) - at) <= SAME_M:
			return
	out.append({"at": at, "line": line_at, "other": other})
