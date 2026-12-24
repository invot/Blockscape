extends RefCounted
## Build mode BM6.1: two or three equal windows side by side joined into one, and windows
## let down to the floor as garden doors.
##
## A set is one `overrides` row {field "join", value 2 or 3} on the bay nearest the start
## of its wall. The windows keep their own bays and choices, so taking the set apart or
## changing one of them shows exactly what was there. A set whose windows no longer match
## rests until they do.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const JOINABLE: Array[StringName] = [&"window", &"tall", &"garden_door"]
const MOST := 3
## The post between two joined windows.
const POST := 0.08
## Wall left at either end of the bays.
const MARGIN := 0.15


static func _next(key: Vector4i, steps: int) -> Vector4i:
	return key + (Vector4i(steps, 0, 0, 0) if key.w % 2 == 0 else Vector4i(0, 0, steps, 0))


static func cell_of(key: Vector4i) -> Vector3i:
	return Vector3i(key.x, key.y, key.z)


## Every set of the plan: {face: {keys: from the left as seen from outside, index, kind,
## detail, unit, height, sill, from, span, offset, id}}. `from` is where the first window
## begins and `offset` where this bay begins, both from the left end of the bays.
static func find(plan: BlockPlan) -> Dictionary:
	var out: Dictionary = {}
	var door := BlockPlan.NO_FACE
	var asked := false
	for row: Variant in plan.overrides:
		if not BuildDetail.is_usable(row) or str(row["field"]) != "join" or row.get("state") == BuildDetail.OFF:
			continue
		var first := plan.face_of(row)
		var count := clampi(int(row["value"]), 0, MOST)
		if first.y < 0 or count < 2:
			continue
		if not asked:
			asked = true
			door = plan.auto_door()
		var keys: Array[Vector4i] = []
		for i in count:
			keys.append(_next(first, i))
		if keys.any(func(key: Vector4i) -> bool: return out.has(key)) or not why_not(plan, keys, door).is_empty():
			continue
		if first.w >= 2:
			keys.reverse()
		var made := _measure(plan, keys, door)
		if made.is_empty():
			continue
		var offset := 0.0
		for i in count:
			var mine := made.duplicate()
			mine["index"] = i
			mine["offset"] = offset
			offset += _width(plan, keys[i])
			out[keys[i]] = mine
	return out


static func _width(plan: BlockPlan, key: Vector4i) -> float:
	var rect := plan.rect_of(key.x, key.z)
	return rect.size.x if key.w % 2 == 0 else rect.size.y


static func _measure(plan: BlockPlan, keys: Array[Vector4i], door: Vector4i) -> Dictionary:
	var detail := plan.detail_at(cell_of(keys[0]), keys[0].w, door)
	var hole := plan.opening_at(cell_of(keys[0]), keys[0].w, detail)
	if hole.is_empty():
		return {}
	var span := 0.0
	for key in keys:
		span += _width(plan, key)
	var unit := minf(float(hole["width"]), (span - MARGIN * 2.0 - POST * (keys.size() - 1)) / keys.size())
	var all := unit * keys.size() + POST * (keys.size() - 1)
	return {"keys": keys, "kind": str(hole["kind"]), "detail": detail, "unit": unit, "height": float(hole["height"]),
		"sill": float(hole["sill"]), "from": (span - all) * 0.5, "span": span, "all": all}


## Why these bays can't be one window, or "".
static func why_not(plan: BlockPlan, keys: Array[Vector4i], door: Vector4i) -> String:
	var like := &""
	var size: Dictionary = {}
	var frame := 0
	for i in keys.size():
		var key := keys[i]
		var cell := cell_of(key)
		if not plan.has(cell) or not plan.shows_wall(cell, key.w) or plan.in_tower(cell):
			return "There is no window beside this one to join."
		var shown := plan.detail_at(cell, key.w, door)
		if not shown in JOINABLE:
			return "Only plain windows, tall windows and garden doors can be joined." if i == 0 \
				else "The opening beside it is not a window."
		var hole := plan.opening_at(cell, key.w, shown)
		var part := int(plan.frame_at(cell, key.w).get("id", 0))
		if hole.is_empty():
			return "There is no window beside this one to join."
		if i == 0:
			like = shown
			size = hole
			frame = part
			continue
		if part != frame:
			return "The window beside it belongs to another part of the building."
		if shown != like:
			return "The windows don't match. Give them the same shape first."
		for field: String in ["height", "sill"]:
			if absf(float(hole[field]) - float(size[field])) > 0.01:
				return "The windows don't match. Give them the same size first."
		if hole.has("at") != size.has("at") or absf(float(hole["width"]) - float(size["width"])) > 0.3:
			return "The windows don't match. Give them the same size first."
	return ""


## The bays a selected one would be joined with: as many on both sides as there are, the
## start side first. Empty, with the reason, when it can't be done.
static func partners(plan: BlockPlan, key: Vector4i, count: int, why: Array = []) -> Array[Vector4i]:
	var door := plan.auto_door()
	var none: Array[Vector4i] = []
	var reason := ""
	# With the next one first; three close round the selected one.
	var firsts := [0, -1] if count == 2 else [-1, -2, 0]
	for first: int in firsts:
		var keys: Array[Vector4i] = []
		for i in count:
			keys.append(_next(key, first + i))
		var problem := why_not(plan, keys, door)
		for other in keys:
			var held := plan.set_at(cell_of(other), other.w)
			if problem.is_empty() and not held.is_empty() and not (held["keys"] as Array).has(key):
				problem = "The window beside it is part of another set."
		if problem.is_empty():
			return keys
		if reason.is_empty() or problem.contains("match"):
			reason = problem
	# The selected window itself is the clearer reason.
	var alone: Array[Vector4i] = [key]
	var own := why_not(plan, alone, door)
	why.append(own if not own.is_empty() else reason)
	return none


## The windows of a set whose middle lies on one bay, `width` metres wide:
## [{kind, at: from the bay's left end, width, height, sill}].
static func openings(joined: Dictionary, width: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in (joined["keys"] as Array).size():
		var middle := float(joined["from"]) + (float(joined["unit"]) + POST) * i + float(joined["unit"]) * 0.5
		var here := middle - float(joined["offset"])
		var last: bool = int(joined["index"]) == (joined["keys"] as Array).size() - 1
		if here >= 0.0 and (here < width or (last and here <= width + 0.001)):
			out.append({"kind": joined["kind"], "at": here, "width": joined["unit"], "height": joined["height"], "sill": joined["sill"]})
	return out


## What of the set one bay cuts out of its wall, in the bay's own frame.
static func slice(joined: Dictionary, width: float) -> Rect2:
	var from := clampf(float(joined["from"]) - float(joined["offset"]), 0.0, width)
	var to := clampf(float(joined["from"]) + float(joined["all"]) - float(joined["offset"]), 0.0, width)
	return Rect2(from, float(joined["sill"]), to - from, float(joined["height"]))


# --- down to the floor --------------------------------------------------------


## Whether somebody can step out of this bay: onto the ground, or onto a level roof or
## terrace right outside.
static func can_step_out(plan: BlockPlan, key: Vector4i) -> bool:
	var cell := cell_of(key)
	if key.y == 0:
		return plan.leads_outside(cell, key.w)
	if not plan.stood_on(cell, key.w).is_empty():
		return true
	var step := BlockPlan.DIRS[key.w]
	var beyond := Vector3i(cell.x + step.x, cell.y - 1, cell.z + step.y)
	if not plan.has(beyond) or plan.has(beyond + Vector3i.UP) or plan.in_tower(beyond):
		return false
	var mass := plan.mass_of(beyond)
	if mass.is_empty():
		return not plan.roof_of(beyond) in BlockPlan.PITCHED
	# The floor a setback opens is level whatever the roof of the part is.
	if int(mass["base"]) + int(mass["floors"]) - 1 > beyond.y:
		return true
	var look := plan.look_of(mass)
	return not StringName(str(look.get("roof", mass["roof"]))) in BlockPlan.PITCHED


const NO_FLOOR := "There is nothing to step out onto here. Put a terrace or a level roof outside first, or choose a balcony."
const NO_WAY := "There is no way out here: another part stands right in front."


## Why the opening on this bay, with its set, can't go down to the floor, or "".
static func why_not_lower(plan: BlockPlan, key: Vector4i) -> String:
	var door := plan.auto_door()
	for member in members(plan, key):
		var shown := plan.detail_at(cell_of(member), member.w, door)
		if shown in [&"door", &"garden_door", &"shop", &"balcony"]:
			return "This opening goes down to the floor already."
		if not can_step_out(plan, member):
			return NO_WAY if key.y == 0 else NO_FLOOR
		if BlockPlan.opening_for(&"garden_door", _width(plan, member), plan.level_height(member.y)).is_empty():
			return "The wall is too narrow for a door here."
	return ""


## The bay, or all bays of the set it belongs to.
static func members(plan: BlockPlan, key: Vector4i) -> Array[Vector4i]:
	var joined := plan.set_at(cell_of(key), key.w)
	if joined.is_empty():
		return [key] as Array[Vector4i]
	return joined["keys"]
