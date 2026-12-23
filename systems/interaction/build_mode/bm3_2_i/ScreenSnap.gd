class_name ScreenSnap
extends RefCounted
## Snapping measured in screen pixels, with hysteresis and Shift release (BM3.2).
##
## One instance lives as long as one tool or one drag. Feed every pointer event to
## `update()`, then ask `solve()` once per axis. A guide pulls from ACQUIRE_PX, holds to
## RELEASE_PX, and gives way to a neighbour only when that one is clearly nearer.
##
## Shift frees the value. Letting go of Shift changes nothing by itself: an axis snaps
## again only after the pointer has carried it RESUME_PX further, so a gap set with Shift
## survives the release of the button and a slide along the other axis.
##
## Pixels are those of the camera's viewport: scale a Control's pointer first when the
## two differ.

const ACQUIRE_PX := 8.0
const RELEASE_PX := 14.0
const SWITCH_PX := 4.0
const RESUME_PX := 14.0
## Zoomed far out a few pixels are many metres; a guide never pulls further than this.
const MAX_PULL_M := 1.5
const SAME_M := 0.001

## What a freed value still rounds to. 0 leaves it exactly under the pointer.
var free_step := 0.0

var _shift := false
var _free := false
var _free_at := Vector2.ZERO
var _free_axis: Dictionary = {} ## axis -> raw value while Shift was last down
var _held: Dictionary = {} ## axis -> the guide value that holds it
var _cell: Dictionary = {} ## axis -> the grid value that holds it


func reset() -> void:
	_shift = false
	_free = false
	_free_axis.clear()
	_held.clear()
	_cell.clear()


## Call for every pointer event. True while a snap must not move the value: Shift is down,
## or it went up and the pointer has not travelled RESUME_PX since.
func update(pointer: Vector2, shift: bool) -> bool:
	_shift = shift
	if shift:
		_free = true
		_free_at = pointer
	elif _free and pointer.distance_to(_free_at) > RESUME_PX:
		_free = false
	return _free


func is_free() -> bool:
	return _free


## The snapped value of one axis.
## `guides`: `{"at": float, ...}`, the values this axis may take, best first when equal.
## `step`: the grid to fall back to, 0 for none.
## Returns `{"value": float, "source": &"guide" / &"grid" / &"free", "guide": Dictionary}`.
func solve(
	axis: StringName, raw: float, guides: Array[Dictionary], m_per_px: float, step: float = 0.0
) -> Dictionary:
	if _shift:
		_free_axis[axis] = raw
		_held.erase(axis)
		_cell.erase(axis)
		return _freed(raw)
	if _free_axis.has(axis):
		if absf(raw - float(_free_axis[axis])) <= RESUME_PX * m_per_px:
			return _freed(raw)
		_free_axis.erase(axis)
	var guide := _guide_for(axis, raw, guides, m_per_px)
	if not guide.is_empty():
		_held[axis] = float(guide["at"])
		_cell.erase(axis)
		return {"value": float(guide["at"]), "source": &"guide", "guide": guide}
	_held.erase(axis)
	if step <= 0.0:
		return {"value": raw, "source": &"free", "guide": {}}
	var value := snappedf(raw, step)
	if _cell.has(axis):
		# A pointer resting on the line between two cells must not flicker.
		var kept := float(_cell[axis])
		if absf(raw - kept) <= step * 0.5 + minf(SWITCH_PX * m_per_px, step * 0.25):
			value = kept
	_cell[axis] = value
	return {"value": value, "source": &"grid", "guide": {}}


## Both axes of a moving plan rectangle against its neighbours.
## `m_per_px`: metres per pixel along x and z, see `metres_per_pixel()`.
## Returns `{"rect": Rect2, "guides": Array[PackedVector2Array]}`: the moved rectangle and
## one two-point plan line for each axis that a guide holds.
func solve_rect(raw: Rect2, others: Array[Rect2], m_per_px: Vector2, step: float = 0.0) -> Dictionary:
	var along_x := solve(&"x", raw.position.x, SnapGuides.candidates(raw, others, 0), m_per_px.x, step)
	var along_z := solve(&"z", raw.position.y, SnapGuides.candidates(raw, others, 1), m_per_px.y, step)
	var rect := Rect2(Vector2(float(along_x["value"]), float(along_z["value"])), raw.size)
	var lines: Array[PackedVector2Array] = []
	if along_x["source"] == &"guide":
		lines.append(SnapGuides.line(along_x["guide"], rect, 0))
	if along_z["source"] == &"guide":
		lines.append(SnapGuides.line(along_z["guide"], rect, 1))
	return {"rect": rect, "guides": lines}


## The same for a thing placed by its centre, whose grid is that of the centre.
## Returns `{"centre": Vector2, "guides": Array[PackedVector2Array]}`.
func solve_centre(
	centre: Vector2, size: Vector2, others: Array[Rect2], m_per_px: Vector2, step: float = 0.0
) -> Dictionary:
	var raw := Rect2(centre - size * 0.5, size)
	var held: Array[Dictionary] = []
	var out := Vector2.ZERO
	for axis in 2:
		var guides: Array[Dictionary] = []
		for guide in SnapGuides.candidates(raw, others, axis, true):
			var shifted := guide.duplicate()
			shifted["at"] = float(guide["at"]) + size[axis] * 0.5
			guides.append(shifted)
		var solved := solve(&"x" if axis == 0 else &"z", centre[axis], guides, m_per_px[axis], step)
		out[axis] = float(solved["value"])
		held.append(solved["guide"])
	var moved := Rect2(out - size * 0.5, size)
	var lines: Array[PackedVector2Array] = []
	for axis in 2:
		if not held[axis].is_empty():
			lines.append(SnapGuides.line(held[axis], moved, axis))
	return {"centre": out, "guides": lines}


## Metres that one screen pixel covers at `at`, along `axis`. 0 without a usable camera.
static func metres_per_pixel(camera: Camera3D, at: Vector3, axis: Vector3) -> float:
	if camera == null or not camera.is_inside_tree() or camera.is_position_behind(at):
		return 0.0
	var pixels := camera.unproject_position(at).distance_to(
		camera.unproject_position(at + axis.normalized()))
	return 1.0 / maxf(pixels, 0.001)


func _freed(raw: float) -> Dictionary:
	return {
		"value": snappedf(raw, free_step) if free_step > 0.0 else raw,
		"source": &"free", "guide": {},
	}


func _guide_for(axis: StringName, raw: float, guides: Array[Dictionary], m_per_px: float) -> Dictionary:
	var acquire := minf(ACQUIRE_PX * m_per_px, MAX_PULL_M)
	var release := acquire * RELEASE_PX / ACQUIRE_PX
	var near: Dictionary = {}
	var near_by := acquire
	var held: Dictionary = {}
	for guide in guides:
		var away := absf(raw - float(guide["at"]))
		if away < near_by or (near.is_empty() and away <= near_by):
			near_by = away
			near = guide
		if held.is_empty() and _held.has(axis) and absf(float(guide["at"]) - float(_held[axis])) <= SAME_M:
			held = guide
	if held.is_empty():
		return near
	var held_by := absf(raw - float(held["at"]))
	if held_by > release:
		return near
	if near.is_empty():
		return held
	# Two guides closer together than the margin must both stay reachable.
	var gap := absf(float(near["at"]) - float(held["at"]))
	var margin := minf(acquire * SWITCH_PX / ACQUIRE_PX, gap * 0.5)
	return near if held_by - near_by > margin else held
