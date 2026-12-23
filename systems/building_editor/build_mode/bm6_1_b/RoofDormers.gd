extends RefCounted
## Build mode BM6.1: dormers a player puts on a roof. Each is an `overrides` row {field
## "dormer"} on the top-storey wall bay under it, so it follows that wall.

const WIDE := 1.4
const BACK := 0.45
## The lowest front that still holds a window.
const LEAST := 0.75


## How a pitched roof over `rect` runs: [along X, faces of its two level eaves].
static func eaves(plan: BlockPlan, rect: Rect2i, gables: int) -> Array:
	var wide := BlockPlan.line(plan.xs, rect.end.x) - BlockPlan.line(plan.xs, rect.position.x)
	var deep := BlockPlan.line(plan.zs, rect.end.y) - BlockPlan.line(plan.zs, rect.position.y)
	var along_x := wide >= deep
	if gables >= 0 and (gables & 5 != 0) != (gables & 10 != 0):
		along_x = gables & 10 != 0
	return [along_x, [0, 2] if along_x else [3, 1], deep if along_x else wide]


## Why no dormer can go on the roof over this bay, or "".
static func why_not(plan: BlockPlan, key: Vector4i) -> String:
	var cell := Vector3i(key.x, key.y, key.z)
	var mass := plan.mass_of(cell)
	if not plan.is_styled(mass) or plan.in_tower(cell):
		return "Choose a style for this part first."
	if cell.y != int(mass["base"]) + int(mass["floors"]) - 1 or plan.has(cell + Vector3i.UP):
		return "Choose a wall right under the roof."
	var look := plan.look_of(mass)
	if look["roof"] == &"mansard":
		return "This roof has its own windows already."
	if not look["roof"] in [&"gable", &"hip"]:
		return "A dormer needs a sloping roof."
	var members: Dictionary = {}
	var span := plan.mass_cells(mass)
	for x in range(span[0], span[1] + 1):
		for z in range(span[2], span[3] + 1):
			var top := Vector3i(x, cell.y, z)
			if plan.has(top) and not plan.has(top + Vector3i.UP):
				members[Vector2i(x, z)] = true
	var slope := tan(deg_to_rad(float(look["pitch"])))
	var out := "The roof slopes the other way here. Choose a wall under the eaves."
	for rect in BlockMeshBuilder.maximal_rects(members):
		if not rect.has_point(Vector2i(cell.x, cell.z)):
			continue
		var edge: bool = [cell.z == rect.position.y, cell.x == rect.end.x - 1, cell.z == rect.end.y - 1, cell.x == rect.position.x][key.w]
		var run := eaves(plan, rect, int(look["gables"]))
		if not edge or not key.w in run[1] or not BlockMeshBuilder.roof_side(plan, rect, key.w, cell.y, members)["open"]:
			continue
		if float(run[2]) * 0.5 * slope - BACK * slope - WIDE * 0.5 * 0.95 - 0.1 < LEAST:
			out = "This roof is too low for a dormer. Make it steeper first."
			continue
		return ""
	return out


## Where the player's dormers stand on one eave of a roof: metres along `a`.
static func on(plan: BlockPlan, rect: Rect2i, dir: int, level: int, origin: Vector2) -> Array[float]:
	var out: Array[float] = []
	if plan.overrides.is_empty():
		return out
	for i in range(rect.position.x, rect.end.x) if dir % 2 == 0 else range(rect.position.y, rect.end.y):
		var cell := Vector3i(i, level, rect.position.y if dir == 0 else rect.end.y - 1) if dir % 2 == 0 \
			else Vector3i(rect.end.x - 1 if dir == 1 else rect.position.x, level, i)
		if not plan.placed_at(cell, dir).has("dormer"):
			continue
		var middle := plan.rect_of(cell.x, cell.z).get_center() - origin
		out.append(middle.x if dir % 2 == 0 else middle.y)
	return out
