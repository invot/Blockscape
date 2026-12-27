extends RefCounted
## Build mode BM8.1: what keeps a lattice or a plant off a wall: openings with their
## surrounds, other parts that stand against it, floors and covers that meet it.
##
## Rectangles are in metres along the wall from its start (as BuildDetail measures) and plan
## height: [{kind: door | window | covered | floor, rect}]. Pure functions over a plan.

const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Entrances := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledEntrances.gd")
## Room round an opening: beside, above and below it.
const DOOR := [0.3, 0.35, 0.0]
const WINDOW := [0.2, 0.3, 0.2]


## `along`: the floors() of this wall and `door`: the plan's front door, when they are known.
static func of_wall(plan: BlockPlan, frame: Dictionary, dir: int, along: Variant = null, door: Vector4i = BlockPlan.NO_FACE) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if door == BlockPlan.NO_FACE:
		door = plan.auto_door()
	for level in range(int(frame["base"]), int(frame["base"]) + int(frame["floors"])):
		var base := plan.level_base(level)
		var tall := plan.level_height(level)
		var covered := Vector2(-1.0, -1.0)
		for cell in plan.wall_cells(frame, dir, level):
			var bay := plan.bay_on(frame, cell, dir)
			if not plan.has(cell) or not plan.exposed(cell, dir) or int(plan.frame_at(cell, dir).get("id", 0)) != int(frame["id"]):
				if covered.x < 0.0:
					covered = bay
				covered.y = bay.y
				continue
			if covered.x >= 0.0:
				out.append({"kind": &"covered", "rect": Rect2(covered.x, base, covered.y - covered.x, tall)})
				covered = Vector2(-1.0, -1.0)
			_opening(out, plan, cell, dir, bay, base, tall, door)
		if covered.x >= 0.0:
			out.append({"kind": &"covered", "rect": Rect2(covered.x, base, covered.y - covered.x, tall)})
	for row: Dictionary in BlockPlan.Free.rows(plan):
		var on := BlockPlan.Free.wall(plan, int(row["sid"]), int(row["face"]), int(row["storey"]))
		if on.is_empty() or int(on["sid"]) != int(frame["id"]) or int(on["dir"]) != dir:
			continue
		var rect := BlockPlan.Free.rect_of(row, on["length"])
		rect.position.y += plan.level_base(on["level"])
		out.append({"kind": &"window", "rect": rect.grow(0.15), "free": true})
	for floor: Dictionary in along if along != null else floors(plan, frame, dir):
		out.append({"kind": &"floor", "rect": Rect2(floor["from"], float(floor["y"]) - 0.35, float(floor["to"]) - float(floor["from"]), 0.38), "level": floor["level"]})
		if floor.has("cover"):
			out.append({"kind": &"covered", "rect": Rect2(floor["from"], float(floor["cover"]) - 0.1, float(floor["to"]) - float(floor["from"]), 0.9)})
	return out


static func _opening(out: Array[Dictionary], plan: BlockPlan, cell: Vector3i, dir: int, bay: Vector2, base: float, tall: float, door: Vector4i) -> void:
	var detail := plan.detail_at(cell, dir, door)
	var width := bay.y - bay.x
	var joined := plan.set_at(cell, dir)
	var hole := Rect2()
	var kind := &"window"
	if not joined.is_empty():
		if int(joined["index"]) != 0:
			return
		hole = Rect2(joined["from"], joined["sill"], joined["all"], joined["height"])
		kind = &"door" if str(joined["kind"]) == "door" else &"window"
	else:
		var opening := plan.opening_at(cell, dir, detail)
		if opening.is_empty():
			return
		hole = Rect2(float(opening.get("at", width * 0.5)) - float(opening["width"]) * 0.5, opening["sill"], opening["width"], opening["height"])
		kind = &"door" if str(opening["kind"]) == "door" else &"window"
	var stood := not plan.stood_on(cell, dir).is_empty()
	if detail == &"shop" or (detail == &"balcony" and not stood):
		# A shopfront, or a small balcony of its own, takes the whole bay.
		out.append({"kind": kind, "rect": Rect2(bay.x, base, width, tall)})
		return
	var mass := plan.mass_of(cell)
	var look := plan.look_of(mass) if plan.is_styled(mass) else {}
	var room: Array = DOOR if kind == &"door" else WINDOW
	var beside: float = room[0]
	var above: float = room[1]
	var below: float = room[2]
	if kind == &"door" and not stood and detail == &"door":
		# What a front door has over it and beside it.
		beside = 0.45
		above = 1.1
		if cell.y == 0 and str(look.get("entrance", "")) in ["porch", "portico"] and Vector4i(cell.x, cell.y, cell.z, dir) == door:
			var span: Vector2 = Entrances.porch_span(plan, cell, {"dir": dir, "width": width}, look)
			hole = Rect2(span.x, 0.0, span.y - span.x, tall)
			beside = 0.1
			above = 0.3
	elif kind == &"window" and str(look.get("extras", "")) == "full":
		var family := str(look.get("family", ""))
		if family == "cottage" or (family == "suburban" and dir == 0):
			var free := minf(hole.position.x, width - hole.end.x) - 0.12
			if free >= 0.24:
				beside = 0.16 + minf(minf(0.42, hole.size.x * 0.5), free - 0.02) # shutters
		if family == "cottage":
			below = 0.45 # a flower box
	hole = Rect2(hole.position - Vector2(beside, below), hole.size + Vector2(beside * 2.0, above + below))
	# A wall frame runs with the wall's start on the front and the right side, else against it.
	var from := bay.x + hole.position.x if dir < 2 else bay.y - hole.end.x
	out.append({"kind": kind, "rect": Rect2(from, base + maxf(hole.position.y, 0.0), hole.size.x, hole.end.y - maxf(hole.position.y, 0.0))})


## The floors there are, each with its pieces: [[shape, pieces]].
static func parts_of(plan: BlockPlan) -> Array:
	var out: Array = []
	for shape in plan.platforms():
		if shape["status"] != AttachmentRules.LOST and shape["type"] != "awning":
			out.append([shape, Layout.pieces(shape)])
	return out


## Decks, porches and balconies along a wall: [{id, from, to, y, level, cover?}].
## `parts`: parts_of() the plan, when it is known.
static func floors(plan: BlockPlan, frame: Dictionary, dir: int, parts: Variant = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var axis := dir % 2
	var line := Layout.Rules.wall_line(frame, dir) + Layout.way_of(dir) * 0.15
	var start := float(frame["x"] if axis == 0 else frame["z"])
	var length := BlockPlan.side_length(frame, dir)
	for part: Array in parts if parts != null else parts_of(plan):
		var shape: Dictionary = part[0]
		for piece: Dictionary in part[1]:
			var rect: Rect2 = piece["rect"]
			if line < rect.position[1 - axis] or line > rect.end[1 - axis]:
				continue
			var from := maxf(rect.position[axis] - start, 0.0)
			var to := minf(rect.end[axis] - start, length)
			if to - from < 0.05:
				continue
			var row := {"id": shape["id"], "from": from, "to": to, "y": Layout.tier_y(shape, piece["tier"]), "level": shape["level"]}
			if shape.has("eaves") and str(Layout.Rules.param(shape["row"], "cover")) != "none":
				row["cover"] = shape["eaves"]
			out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["from"]) < float(b["from"]))
	return out
