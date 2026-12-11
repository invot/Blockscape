class_name RuntimeOcclusion
extends RefCounted
## BC5.4 — safe occlusion volumes for a baked shell.
##
## A single bounding box is wrong for two reasons: it covers a courtyard or a
## concave notch, and it puts an occluder plane on the exterior wall face where the
## windows are. A slab is boxed only when it is convex and has no hole; every other
## plan is decomposed into horizontal bands outside its courtyard loops, and every
## band is inset by the wall thickness, so:
##   - a courtyard or notch stays open (no box crosses it),
##   - no occluder touches the outer wall plane, so a window is never "inside" it.
##
## The result is a list of bake-local AABBs. A caller that cannot afford occluders
## asks for &"none" and gets an empty plan, never a wrong one.

const MODE_NONE := &"none"
const MODE_BOX := &"box"
const MODE_SAFE_BANDS := &"safe_bands"

const MIN_BOX_SIDE := 0.25
const MIN_BOX_HEIGHT := 0.25
const INSET_PAD := 0.05


## Plan for one blueprint. `views` are ExteriorAssembly.authoring_story_views() rows;
## their courtyard loops are the holes the slab mesh already leaves open.
static func plan(
	blueprint: BuildingBlueprint,
	views: Array[Dictionary],
	origin: Vector2,
	options: Dictionary = {}
) -> Dictionary:
	var mode := StringName(str(options.get("occlusion", MODE_SAFE_BANDS)))
	if mode == MODE_NONE or mode != MODE_BOX and mode != MODE_SAFE_BANDS:
		return {"mode": MODE_NONE, "reason": "disabled", "boxes": []}
	if blueprint == null or blueprint.floors.is_empty():
		return {"mode": MODE_NONE, "reason": "no_floors", "boxes": []}
	var thickness := _wall_thickness(blueprint)
	var inset := thickness + INSET_PAD
	var boxes: Array[AABB] = []
	var skipped := 0
	for index in blueprint.floors.size():
		var floor := blueprint.floors[index]
		if floor == null:
			continue
		var slab := blueprint.get_floor_slab(index)
		if slab.size() < 3:
			continue
		var holes: Array[PackedVector2Array] = []
		if index < views.size():
			holes = _loops(views[index].get("courtyard_loops", []))
		var base := blueprint.floor_base_y(index)
		# Full storey height: the footprint is already inset inside the wall face, so
		# the volume never reaches a window, and stacked floors merge into one.
		var height := floor.ceiling_height
		if height < MIN_BOX_HEIGHT:
			continue
		# One box is exact only for a convex, hole-free slab. A courtyard or a
		# concave notch would put the volume where the building is not.
		if holes.is_empty() and _is_convex(slab):
			var rect := _bounds(slab).grow(-inset)
			_append_box(boxes, rect, base + inset, height, origin)
			continue
		# A plan that needs bands, not one box. A caller that insisted on a single
		# box gets no occluder for this floor rather than an occluder over the notch.
		if mode == MODE_BOX:
			skipped += 1
			continue
		var bands := _band_rects(slab, holes)
		if bands.is_empty():
			skipped += 1
			continue
		for band in bands:
			_append_box(boxes, band.grow(-inset), base + inset, height, origin)
	var reason := ""
	if boxes.is_empty():
		reason = "unsafe_plan_skipped" if skipped > 0 else "no_solid_slab"
	return {"mode": mode, "reason": reason, "boxes": _merge_vertical(boxes)}


# --- internals ---------------------------------------------------------------


static func _wall_thickness(blueprint: BuildingBlueprint) -> float:
	for floor in blueprint.floors:
		if floor == null:
			continue
		for wall in floor.walls:
			if wall != null:
				return clampf(wall.thickness, ExteriorAssembly.MIN_WALL_THICKNESS,
					ExteriorAssembly.MAX_WALL_THICKNESS)
	return ExteriorAssembly.DEFAULT_WALL_THICKNESS


static func _append_box(
	boxes: Array[AABB],
	rect: Rect2,
	base: float,
	height: float,
	origin: Vector2
) -> void:
	if rect.size.x < MIN_BOX_SIDE or rect.size.y < MIN_BOX_SIDE:
		return
	boxes.append(AABB(
		Vector3(rect.position.x - origin.x, base, rect.position.y - origin.y),
		Vector3(rect.size.x, height, rect.size.y)
	))


## Horizontal bands of the slab ring: every edge crossing a band pairs with the
## next crossing, so a courtyard is excluded by construction and no band overlaps
## another. The same decomposition the slab mesh uses.
static func _band_rects(slab: PackedVector2Array, holes: Array[PackedVector2Array]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var loops: Array[PackedVector2Array] = [slab]
	for hole in holes:
		loops.append(hole)
	var levels: Array[float] = []
	for loop in loops:
		for point in loop:
			levels.append(point.y)
	levels.sort()
	var unique: Array[float] = []
	for level in levels:
		if unique.is_empty() or absf(unique[unique.size() - 1] - level) > 0.0001:
			unique.append(level)
	for band in range(unique.size() - 1):
		var y0 := unique[band]
		var y1 := unique[band + 1]
		if y1 - y0 <= 0.0001:
			continue
		var mid := (y0 + y1) * 0.5
		var crossings: Array[float] = []
		for loop in loops:
			var count := loop.size()
			for i in count:
				var a := loop[i]
				var b := loop[(i + 1) % count]
				if (a.y <= mid and b.y > mid) or (b.y <= mid and a.y > mid):
					crossings.append(a.x + (mid - a.y) * (b.x - a.x) / (b.y - a.y))
		crossings.sort()
		for i in range(0, crossings.size() - 1, 2):
			var x0 := crossings[i]
			var x1 := crossings[i + 1]
			if x1 - x0 <= 0.0001:
				continue
			out.append(Rect2(x0, y0, x1 - x0, y1 - y0))
	return out


## Floor boxes with the same footprint stack into one: a solid tower pays one
## occluder, not one per floor, with the same volume.
static func _merge_vertical(boxes: Array[AABB]) -> Array[AABB]:
	if boxes.size() < 2:
		return boxes
	var sorted := boxes.duplicate()
	sorted.sort_custom(func(a: AABB, b: AABB) -> bool:
		if absf(a.position.x - b.position.x) > 0.0001:
			return a.position.x < b.position.x
		if absf(a.position.z - b.position.z) > 0.0001:
			return a.position.z < b.position.z
		return a.position.y < b.position.y)
	var out: Array[AABB] = []
	for box in sorted:
		if out.is_empty():
			out.append(box)
			continue
		var last: AABB = out[out.size() - 1]
		if (absf(last.position.x - box.position.x) <= 0.0001
				and absf(last.position.z - box.position.z) <= 0.0001
				and absf(last.size.x - box.size.x) <= 0.0001
				and absf(last.size.z - box.size.z) <= 0.0001
				and absf(last.position.y + last.size.y - box.position.y) <= 0.0001):
			out[out.size() - 1] = AABB(last.position,
				Vector3(last.size.x, last.size.y + box.size.y, last.size.z))
		else:
			out.append(box)
	return out


## True when the outline turns the same way at every vertex. A notch makes it turn
## both ways, so an L-shaped plan is not convex and must not become one box.
static func _is_convex(points: PackedVector2Array) -> bool:
	var count := points.size()
	if count < 4:
		return true
	var turn := 0.0
	for i in count:
		var a := points[i]
		var b := points[(i + 1) % count]
		var c := points[(i + 2) % count]
		var cross := (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
		if absf(cross) <= 0.000001:
			continue
		if turn == 0.0:
			turn = signf(cross)
		elif signf(cross) != turn:
			return false
	return true


static func _bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var low := points[0]
	var high := points[0]
	for point in points:
		low.x = minf(low.x, point.x)
		low.y = minf(low.y, point.y)
		high.x = maxf(high.x, point.x)
		high.y = maxf(high.y, point.y)
	return Rect2(low, high - low)


static func _loops(value: Variant) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if value is Array:
		for raw in value as Array:
			if raw is PackedVector2Array and (raw as PackedVector2Array).size() >= 3:
				out.append(raw as PackedVector2Array)
	return out
