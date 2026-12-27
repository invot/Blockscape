extends RefCounted
## Build mode BM3.1: where the grab points of a selected part or cut-out sit, and what a
## drag of one means in metres. BlockBuilder draws them, picks them and runs the trial.
##
## A handle is {key, kind, dir, out: Vector2, at: Vector3 in plan space}. Kinds: side,
## corner, top (storeys), pitch, eave, move, and for a cut-out side, corner, floor, move.

const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")
const GAP := 0.45
## A pointer drag of the pitch lands on whole steps; Shift gives the finer ones.
const PITCH_STEP := 2.5
const PITCH_FINE := 0.5
const EAVE_STEP := 0.05
const EAVE_FINE := 0.01
## How deep a new recess goes into the wall, in metres. Its handles change it.
const DEPTH := 1.5


## `facing` is the side nearest the camera; the eave handle sits there.
static func of_part(session: BlockSession, mass: Dictionary, facing: int) -> Array[Dictionary]:
	var plan := session.plan
	var out: Array[Dictionary] = []
	var area := BlockMass.area(mass)
	var top := int(mass["base"]) + int(mass["floors"])
	var low := plan.level_base(int(mass["base"]))
	var high := plan.level_base(top)
	var mid := low + minf(1.5, (high - low) * 0.5)
	_add_edges(out, area.grow(GAP), mid, low + 0.2)
	for handle in out:
		if handle["kind"] == &"side":
			handle["at"].y = _clear_height(plan, mass, area, handle["out"], mid)
	var peak := high
	var open := _is_open_above(plan, area, top)
	if open and mass["shape"] != "tower":
		# A flat top takes the same dot: pulling it up raises a roof out of it.
		if _roof_of(plan, mass) in BlockPlan.PITCHED:
			peak = high + rise_of(plan, mass)
		out.append(_handle(&"pitch", BlockPlan.DIR_UP, Vector2.ZERO, _above(area, peak + 0.25)))
	if int(mass["base"]) == 0:
		# Pulling this one lifts the house onto posts.
		var front := Vector2(BlockPlan.DIRS[facing])
		var corner := area.get_center() + (front + Vector2(-front.y, front.x)) * (area.size * 0.5 + Vector2.ONE * 0.35)
		out.append(_handle(&"lift", -1, Vector2.ZERO, Vector3(corner.x, plan.level_base(0) + 0.25, corner.y)))
	var reach := session.overhang_of(mass)
	if open and reach >= 0.0:
		var side := Vector2(BlockPlan.DIRS[facing])
		var along := Vector2(absf(side.y), absf(side.x)) * area.size * 0.25
		var at := area.get_center() + side * (area.size * 0.5 + Vector2.ONE * (reach + 0.1)) + along
		out.append(_handle(&"eave", facing, side, Vector3(at.x, high + 0.1, at.y)))
	var move_at := maxf(high + 1.0, peak + 1.3)
	out.append(_handle(&"move", -1, Vector2.ZERO, _above(area, move_at)))
	out.append(_handle(&"top", BlockPlan.DIR_UP, Vector2.ZERO, _above(area, maxf(high + 2.6, move_at + 1.3))))
	return out


static func of_cut(plan: BlockPlan, box: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var area := Cuts.area_of(box)
	var top := int(box["base"]) + int(box["floors"])
	var low := plan.level_base(int(box["base"]))
	var high := plan.level_base(top)
	var covered := not _is_open_above(plan, area, top)
	var y := lerpf(low, high, 0.5) if covered else high + 0.2
	_add_edges(out, area, y, y)
	out.append(_handle(&"move", -1, Vector2.ZERO, _above(area, low + 0.4 if covered else high + 1.0)))
	out.append(_handle(&"floor", BlockPlan.DIR_UP, Vector2.ZERO, _above(area, high - 0.3 if covered else high + 2.2)))
	return out


static func _add_edges(out: Array[Dictionary], area: Rect2, side_y: float, corner_y: float) -> void:
	var centre := area.get_center()
	for dir in 4:
		var way := Vector2(BlockPlan.DIRS[dir])
		var at := centre + way * area.size * 0.5
		out.append(_handle(&"side", dir, way, Vector3(at.x, side_y, at.y)))
	for way: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var at := centre + way * area.size * 0.5
		out.append(_handle(&"corner", -1, way, Vector3(at.x, corner_y, at.y)))


static func _handle(kind: StringName, dir: int, out: Vector2, at: Vector3) -> Dictionary:
	return {"key": StringName("%s_%d_%d" % [kind, int(out.x), int(out.y)]), "kind": kind, "dir": dir, "out": out, "at": at}


## The height of a side dot: beside the lowest storey no other part stands against, or
## `usual` when the wall is open at its foot or covered to the top.
static func _clear_height(plan: BlockPlan, mass: Dictionary, area: Rect2, out: Vector2, usual: float) -> float:
	var spot := plan.cell_at(area.get_center() + out * (area.size * 0.5 + Vector2.ONE * 0.05))
	var base := int(mass["base"])
	for level in range(base, base + int(mass["floors"])):
		if not plan.has(Vector3i(spot.x, level, spot.y)):
			return usual if level == base else lerpf(plan.level_base(level), plan.level_base(level + 1), 0.75)
	return usual


static func _above(area: Rect2, y: float) -> Vector3:
	return Vector3(area.get_center().x, y, area.get_center().y)


static func _is_open_above(plan: BlockPlan, area: Rect2, level: int) -> bool:
	var middle := plan.cell_at(area.get_center())
	return not plan.has(Vector3i(middle.x, level, middle.y))


static func _roof_of(plan: BlockPlan, mass: Dictionary) -> StringName:
	return plan.look_of(mass)["roof"] if plan.is_styled(mass) else StringName(mass["roof"])


static func pitch_of(plan: BlockPlan, mass: Dictionary) -> float:
	return float(plan.look_of(mass)["pitch"]) if plan.is_styled(mass) else float(mass["pitch"])


## How high the ridge stands over the eaves; the same rule the roofs are drawn by.
static func rise_of(plan: BlockPlan, mass: Dictionary) -> float:
	var slope := tan(deg_to_rad(pitch_of(plan, mass)))
	var half := minf(float(mass["w"]), float(mass["d"])) * 0.5
	return maxf(0.3, minf(half * slope, BlockMeshBuilder.MAX_RISE * maxf(1.0, slope / BlockMeshBuilder.PITCH)))


## The pitch that puts the ridge `metres` higher than it was.
static func roof_kind(plan: BlockPlan, mass: Dictionary) -> StringName:
	return _roof_of(plan, mass)


static func pitch_after(plan: BlockPlan, mass: Dictionary, metres: float, fine: bool) -> float:
	var rise := rise_of(plan, mass)
	var slope := tan(deg_to_rad(pitch_of(plan, mass))) * maxf(0.05, rise + metres) / rise
	return clampf(snappedf(rad_to_deg(atan(slope)), PITCH_FINE if fine else PITCH_STEP), BlockMass.PITCH_MIN, BlockMass.PITCH_MAX)


## `rect` with the edges `out` points at moved to `to`; no side gets smaller than `least`.
static func resized(rect: Rect2, out: Vector2, to: Vector2, least: Vector2) -> Rect2:
	for axis in 2:
		var low := rect.position[axis]
		var high := rect.end[axis]
		if out[axis] > 0.0:
			high = clampf(to[axis], low + least[axis], low + BlockMass.MAX_SIZE)
		elif out[axis] < 0.0:
			low = clampf(to[axis], high - BlockMass.MAX_SIZE, high - least[axis])
		rect.position[axis] = low
		rect.size[axis] = high - low
	return rect


## What the cut tool takes for a press on a wall or roof and a pointer that is now at `to`
## (both plan points on that face): {rect, base, floors}. `to` equal to `from` is a click.
static func cut_area(session: BlockSession, hit: Dictionary, from: Vector3, to: Vector3, step: float) -> Dictionary:
	var plan := session.plan
	var mass := plan.mass_of(hit["cell"])
	if mass.is_empty():
		return {}
	var cell: Vector3i = hit["cell"]
	var dir: int = hit["dir"]
	var area := BlockMass.area(mass)
	var clicked := from.distance_to(to) < 0.3
	if dir == BlockPlan.DIR_UP:
		var a := Vector2(from.x, from.z)
		var rect := Rect2(a, Vector2(to.x, to.z) - a).abs()
		if clicked:
			var room := (area.size - Vector2.ONE * Cuts.MIN_REST * 2.0).min(Vector2.ONE * 4.0).max(Vector2.ONE * Cuts.MIN_CUT)
			rect = Rect2((a - room * 0.5).clamp(area.position + Vector2.ONE, (area.end - room - Vector2.ONE).max(area.position + Vector2.ONE)), room)
		rect = Rect2(rect.position.snapped(Vector2.ONE * step), rect.size.snapped(Vector2.ONE * step).max(Vector2.ONE * Cuts.MIN_CUT))
		var top := cell.y + 1
		var inside := area.grow(-Cuts.MIN_REST * 0.5 - 0.02).encloses(rect)
		var floors := session.cut_floors
		if floors == 0:
			# Inside the roof it is a courtyard, all the way down; over an edge a setback.
			floors = top - int(mass["base"]) if inside else 1
		floors = mini(floors, top - int(mass["base"]))
		return {"rect": rect, "base": top - floors, "floors": floors}
	if dir > 3:
		return {}
	var way := Vector2(BlockPlan.DIRS[dir])
	var axis := 0 if dir % 2 == 0 else 1
	var low := minf(from.x if axis == 0 else from.z, to.x if axis == 0 else to.z)
	var high := maxf(from.x if axis == 0 else from.z, to.x if axis == 0 else to.z)
	if clicked:
		low -= 1.25
		high += 1.25
	low = snappedf(low, step)
	high = maxf(low + Cuts.MIN_CUT, snappedf(high, step))
	var bay := plan.rect_of(cell.x, cell.z)
	var face := bay.position[1 - axis] if way[1 - axis] < 0.0 else bay.end[1 - axis]
	var rect := Rect2()
	rect.position[axis] = low
	rect.size[axis] = high - low
	rect.position[1 - axis] = face - (0.0 if way[1 - axis] < 0.0 else DEPTH)
	rect.size[1 - axis] = DEPTH
	var base := cell.y
	var floors := session.cut_floors
	if floors == 0:
		var level := base
		while level + 1 < int(mass["base"]) + int(mass["floors"]) and to.y > plan.level_base(level + 1) + 0.6:
			level += 1
		while level > int(mass["base"]) and to.y < plan.level_base(level) - 0.6:
			level -= 1
		base = mini(base, level)
		floors = maxi(cell.y, level) - base + 1
	return {"rect": rect, "base": base, "floors": floors}
