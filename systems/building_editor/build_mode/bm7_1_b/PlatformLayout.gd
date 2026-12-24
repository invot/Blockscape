extends RefCounted
## Build mode BM7.1: the shape of every deck, porch and balcony of a block plan. Reuses the
## limits, rates and the stair and ramp rules of DetailsSolver; the plan supplies walls,
## roofs and doors, `attachment_ground` the ground. Deterministic and free of the scene.
##
## shapes() is the first half, worked out whenever the plan is laid out: where a platform is
## and which walls it stands in front of. solve() adds what depends on the doors: the way
## down, rails, posts, cover, price and what is wrong with it.
##
## Everything is built from rectangles along the plan's axes, in plan metres.

const Rules := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const THICK := DetailsSolver.DECK_THICKNESS
const RIM := 0.2
const TIER_DROP := 0.34
## Two floors this close in height are walked across.
const FLUSH := 0.25
const STEP_DOWN_MOST := 1.2
## How far posts and skirts go into the ground: the lawn there is never quite level.
const BURIED := 0.4
const LOW := 0.45
const SKIRT_MOST := 1.5
const SPAN_MOST := 6.0
const EDGE := 0.1
const EAVES := 0.25
const FAR := 14.0
const FLIGHT := 16
const REST := 1.0
const LANDING := 0.6
const WALL := AttachmentRules.WALL
const ROOF := AttachmentRules.ROOF
const GROUND := AttachmentRules.GROUND
const ATTACHMENT := AttachmentRules.ATTACHMENT
const DOORS: Array[StringName] = [&"door", &"garden_door"]
const SCREEN := &"bx_glass:2c3438"

const ROOF_CENTS_PER_M2 := 19_000
const PERGOLA_CENTS_PER_M2 := 9_500
const SCREEN_CENTS_PER_M2 := 6_000
const HATCH_CENTS := 120_000
const HATCH := Vector2(1.2, 1.9) ## the stair head: along the edge, and away from it


# --- where they are -----------------------------------------------------------


## One entry for every row of a type this lane draws, in order of id.
static func shapes(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var left: Array[Dictionary] = []
	for row: Variant in plan.attachments:
		if Rules.is_mine(row) and left.size() < Rules.MOST:
			left.append(row)
	left.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	var by_id: Dictionary = {}
	var going := true
	while going and not left.is_empty():
		going = false
		for row: Dictionary in left.duplicate():
			var host: Dictionary = row["host"]
			var on := int(host.get("sid", 0))
			if host["kind"] == ATTACHMENT and not by_id.has(on) and left.any(func(other: Dictionary) -> bool: return int(other["id"]) == on):
				continue
			var shape := _shape(plan, row, by_id)
			by_id[int(row["id"])] = shape
			out.append(shape)
			left.erase(row)
			going = true
	for row in left:
		out.append(_blank(row)) # They hang on each other.
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	return out


static func _blank(row: Dictionary) -> Dictionary:
	return {"id": int(row["id"]), "row": row, "type": str(row["type"]), "kind": str(row["host"]["kind"]), "label": Rules.name_of(row),
		"status": AttachmentRules.LOST, "why": "", "dir": 0, "level": 0, "y": 0.0, "base": 0.0, "length": 0.0, "from": 0.0, "to": 0.0,
		"depth": 0.0, "wraps": [0.0, 0.0], "rects": [] as Array[Rect2], "grid": {}, "edges": [] as Array[Dictionary],
		"faces": {}, "anchor": Vector2.ZERO, "line": 0.0, "start": 0.0, "tiers": 1}


static func _shape(plan: BlockPlan, row: Dictionary, others: Dictionary) -> Dictionary:
	var out := _blank(row)
	var host: Dictionary = row["host"]
	var depth := Rules.depth_of(row)
	var width := Rules.width_of(row)
	var lift := float(row.get("lift_m", 0.0))
	var taken: Array[Rect2] = []
	var bounds := Rect2()
	match str(host["kind"]):
		WALL:
			var frame := plan.frame_of(int(host["sid"]))
			var dir := int(host["face"])
			if frame.is_empty() or int(host["storey"]) < 0 or int(host["storey"]) >= int(frame["floors"]):
				return out
			if plan.masses[int(frame["index"])]["shape"] == "tower":
				out["why"] = "A round tower has no straight wall to hold it."
				return out
			var length := BlockPlan.side_length(frame, dir)
			if out["type"] == "loggia" and frame["cut"]:
				# It fills the recess it was made with, whatever becomes of that.
				depth = float(frame["d"] if dir % 2 == 0 else frame["w"])
				width = length
			var fit := AttachmentRules.fit_on(row, length, 0.8, width)
			if fit["status"] == AttachmentRules.LOST:
				return out
			var middle: float = fit["at_m"]
			width = fit["width_m"]
			if bool(Rules.param(row, "full_width")) or (out["type"] == "loggia" and frame["cut"]):
				middle = length * 0.5
				width = length
				fit["status"] = AttachmentRules.OK
			var side := float(frame["d"] if dir % 2 == 0 else frame["w"])
			var wraps := [0.0, 0.0]
			if not frame["cut"]:
				for i in 2:
					wraps[i] = clampf(float(host.get(Rules.WRAP_KEYS[i], 0.0)), 0.0, side)
			out.merge({"status": fit["status"], "dir": dir, "level": int(frame["base"]) + int(host["storey"]), "length": length,
				"from": middle - width * 0.5, "to": middle + width * 0.5, "wraps": wraps, "line": Rules.wall_line(frame, dir),
				"start": float(frame["x"] if dir % 2 == 0 else frame["z"])}, true)
			out["base"] = plan.level_base(out["level"])
			out["y"] = out["base"] + lift
		ROOF:
			var frame := plan.frame_of(int(host["sid"]))
			if frame.is_empty() or frame["cut"]:
				return out
			var level := int(frame["base"]) + int(host["storey"]) + 1
			var room := BlockMass.area(frame)
			bounds = room.grow(-0.35)
			var at := Vector2(room.position.x + BuildDetail.resolve(host, room.size.x), room.position.y + float(host["across_m"]))
			width = minf(width, bounds.size.x)
			depth = minf(depth, bounds.size.y)
			at = at.clamp(bounds.position + Vector2(width, depth) * 0.5, bounds.end - Vector2(width, depth) * 0.5)
			out.merge({"status": AttachmentRules.OK, "dir": 0, "level": level, "length": width, "to": width,
				"line": at.y + depth * 0.5, "start": at.x - width * 0.5}, true)
			out["base"] = plan.level_base(level) + _roof_top(plan, plan.masses[int(frame["index"])])
			out["y"] = out["base"] + maxf(lift, 0.05)
		GROUND:
			var dir := int(host.get("turn", 0))
			var at := Vector2(float(host["x_m"]), float(host["z_m"]))
			var way := way_of(dir)
			out.merge({"status": AttachmentRules.OK, "dir": dir, "length": width, "to": width,
				"line": at[1 - dir % 2] - way * depth * 0.5, "start": at[dir % 2] - width * 0.5}, true)
			var top := -INF
			var under := area_of(out, 0.0, width, 0.0, depth)
			for i in 5:
				for k in 5:
					top = maxf(top, ground_at(plan, under.position + under.size * Vector2(i, k) / 4.0))
			out["base"] = snappedf(top, AttachmentRules.SNAP_M)
			out["y"] = out["base"] + lift
		ATTACHMENT:
			var on: Dictionary = others.get(int(host["sid"]), {})
			if on.is_empty() or on["status"] == AttachmentRules.LOST or (on["rects"] as Array).is_empty() or on["type"] == "awning":
				return out
			var rect: Rect2 = on["rects"][0]
			var dir := int(host["face"])
			var length := rect.size[dir % 2]
			var fit := AttachmentRules.fit_on(row, length, 0.8, width)
			if fit["status"] == AttachmentRules.LOST:
				return out
			width = fit["width_m"]
			out.merge({"status": fit["status"], "dir": dir, "level": on["level"], "length": length, "from": float(fit["at_m"]) - width * 0.5,
				"to": float(fit["at_m"]) + width * 0.5, "line": rect.position[1 - dir % 2] if way_of(dir) < 0.0 else rect.end[1 - dir % 2],
				"start": rect.position[dir % 2], "base": on["y"], "y": float(on["y"]) + lift}, true)
	out["depth"] = depth
	var anchor := area_of(out, (float(out["from"]) + float(out["to"])) * 0.5, (float(out["from"]) + float(out["to"])) * 0.5, 0.0, 0.0)
	out["anchor"] = anchor.position
	for id: int in others:
		var other: Dictionary = others[id]
		if other["type"] != "awning" and absf(float(other["y"]) - float(out["y"])) < 0.5:
			for piece: Dictionary in pieces(other):
				taken.append(piece["rect"])
	var rects := _rects(out, 0.0)
	var tiers := int(Rules.param(row, "levels")) if out["type"] == "deck" and rects.size() == 1 and out["kind"] != ROOF else 1
	out["tiers"] = tiers
	out["rects"] = rects
	out["grid"] = _grid(plan, out, rects, out["level"], taken, bounds)
	if (out["grid"]["cells"] as Dictionary).is_empty():
		var roof: bool = out["kind"] == ROOF
		out["status"] = AttachmentRules.LOST
		out["why"] = "It needs a flat roof or a terrace that is open to the sky." if roof else "Another part of the building stands there."
		out["flat"] = roof
		return out
	if tiers > 1:
		# The levels share the height there is above the ground.
		var highest := -INF
		for piece in pieces(out):
			var rect: Rect2 = piece["rect"]
			for i in 9:
				highest = maxf(highest, ground_at(plan, rect.position + rect.size * Vector2(i % 3, i / 3) * 0.5) if piece["tier"] > 0 else -INF)
		out["drop"] = clampf((float(out["y"]) - highest - 0.06) / (tiers - 1), 0.05, TIER_DROP)
	out["edges"] = _edges(out)
	_note_faces(plan, out)
	return out


## The floor itself, and the strips round its corners, grown by `more` at the open sides.
static func _rects(shape: Dictionary, more: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var depth: float = shape["depth"]
	var wraps: Array = shape["wraps"]
	out.append(area_of(shape, float(shape["from"]) - (0.0 if wraps[0] > 0.0 else more), float(shape["to"]) + (0.0 if wraps[1] > 0.0 else more), 0.0, depth + more))
	if wraps[0] > 0.0:
		out.append(area_of(shape, -depth - more, 0.0, -float(wraps[0]) - more, depth + more))
	if wraps[1] > 0.0:
		out.append(area_of(shape, shape["length"], float(shape["length"]) + depth + more, -float(wraps[1]) - more, depth + more))
	return out


static func way_of(dir: int) -> float:
	return 1.0 if dir == 1 or dir == 2 else -1.0


## A rectangle from metres along the host (`u`) and out from it (`v`).
static func area_of(shape: Dictionary, u0: float, u1: float, v0: float, v1: float) -> Rect2:
	var way := way_of(shape["dir"])
	var a: float = float(shape["line"]) + way * v0
	var b: float = float(shape["line"]) + way * v1
	var u: float = float(shape["start"]) + u0
	if int(shape["dir"]) % 2 == 0:
		return Rect2(u, minf(a, b), u1 - u0, absf(b - a))
	return Rect2(minf(a, b), u, absf(b - a), u1 - u0)


## A plan point as (along, out).
static func local(shape: Dictionary, point: Vector2) -> Vector2:
	var axis := int(shape["dir"]) % 2
	return Vector2(point[axis] - float(shape["start"]), (point[1 - axis] - float(shape["line"])) * way_of(shape["dir"]))


static func _roof_top(plan: BlockPlan, mass: Dictionary) -> float:
	var look := plan.look_of(mass)
	return 0.34 if not look.is_empty() and look["roof"] == &"flat" and look["family"] in [&"contemporary", &"urban"] else 0.03


## AttachmentRules.ground_at() without checking the whole grid each time: the plan did when it loaded.
static func ground_at(plan: BlockPlan, point: Vector2) -> float:
	var grid := plan.attachment_ground
	if grid.is_empty():
		return 0.0
	var heights: Array = grid["heights"]
	var columns := int(grid["columns"])
	var last := Vector2(columns - 1, heights.size() / columns - 1)
	var at := ((point - Vector2(float(grid["x_m"]), float(grid["z_m"]))) / float(grid["step_m"])).clamp(Vector2.ZERO, last)
	var x := mini(int(at.x), maxi(columns - 2, 0))
	var z := mini(int(at.y), maxi(int(last.y) - 1, 0))
	var x1 := mini(x + 1, columns - 1)
	var z1 := mini(z + 1, int(last.y))
	return lerpf(lerpf(float(heights[z * columns + x]), float(heights[z * columns + x1]), at.x - x),
		lerpf(float(heights[z1 * columns + x]), float(heights[z1 * columns + x1]), at.x - x), at.y - z)


## Cut `rects` along every edge that matters and keep the pieces that are free:
## {xs, zs, cells: {Vector2i: step of the deck}}.
static func _grid(plan: BlockPlan, shape: Dictionary, rects: Array[Rect2], level: int, taken: Array[Rect2], bounds: Rect2 = Rect2()) -> Dictionary:
	var whole := rects[0]
	for rect in rects:
		whole = whole.merge(rect)
	var xs: Array[float] = []
	var zs: Array[float] = []
	for rect: Rect2 in rects + taken:
		xs.append_array([rect.position.x, rect.end.x])
		zs.append_array([rect.position.y, rect.end.y])
	for x in plan.xs:
		xs.append(x)
	for z in plan.zs:
		zs.append(z)
	var tiers: int = shape.get("tiers", 1)
	for tier in range(1, tiers):
		var line := area_of(shape, 0.0, 1.0, 0.0, float(shape["depth"]) * tier / tiers)
		xs.append_array([line.position.x, line.end.x])
		zs.append_array([line.position.y, line.end.y])
	xs = _lines(xs, whole.position.x, whole.end.x)
	zs = _lines(zs, whole.position.y, whole.end.y)
	var cells: Dictionary = {}
	for i in xs.size() - 1:
		for k in zs.size() - 1:
			var middle := Vector2(xs[i] + xs[i + 1], zs[k] + zs[k + 1]) * 0.5
			if not rects.any(func(rect: Rect2) -> bool: return rect.has_point(middle)) \
					or taken.any(func(rect: Rect2) -> bool: return rect.has_point(middle)):
				continue
			var at := plan.cell_at(middle)
			if plan.has(Vector3i(at.x, level, at.y)):
				continue
			if bounds.has_area() and not (bounds.has_point(middle) and Rules.is_level_roof(plan, Vector3i(at.x, level - 1, at.y))):
				continue
			var out := local(shape, middle).y
			cells[Vector2i(i, k)] = clampi(int(out / maxf(float(shape["depth"]), 0.01) * tiers), 0, tiers - 1)
	_keep_joined(shape, xs, zs, cells)
	return {"xs": xs, "zs": zs, "cells": cells}


static func _lines(values: Array[float], from: float, to: float) -> Array[float]:
	values.sort()
	var out: Array[float] = [from]
	for value in values:
		if value > out[-1] + 0.02 and value < to - 0.02:
			out.append(value)
	out.append(to)
	return out


## Only what hangs together with the piece nearest the anchor: a wing cuts off the rest.
static func _keep_joined(shape: Dictionary, xs: Array[float], zs: Array[float], cells: Dictionary) -> void:
	if cells.is_empty():
		return
	var anchor: Vector2 = shape["anchor"]
	var first: Vector2i = cells.keys()[0]
	var nearest := INF
	for cell: Vector2i in cells:
		var rect := Rect2(xs[cell.x], zs[cell.y], xs[cell.x + 1] - xs[cell.x], zs[cell.y + 1] - zs[cell.y])
		var off := anchor.distance_to(anchor.clamp(rect.position, rect.end)) - rect.size[int(shape["dir"]) % 2] * 0.001
		if off < nearest:
			nearest = off
			first = cell
	var seen := {first: true}
	var open: Array[Vector2i] = [first]
	while not open.is_empty():
		var at: Vector2i = open.pop_back()
		for step in BlockPlan.DIRS:
			if cells.has(at + step) and not seen.has(at + step):
				seen[at + step] = true
				open.append(at + step)
	for cell: Vector2i in cells.keys():
		if not seen.has(cell):
			cells.erase(cell)


static func pieces(shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var grid: Dictionary = shape["grid"]
	for cell: Vector2i in grid.get("cells", {}):
		out.append({"rect": _cell_rect(grid, cell), "tier": grid["cells"][cell]})
	return out


static func _cell_rect(grid: Dictionary, cell: Vector2i) -> Rect2:
	var from := Vector2(grid["xs"][cell.x], grid["zs"][cell.y])
	return Rect2(from, Vector2(grid["xs"][cell.x + 1], grid["zs"][cell.y + 1]) - from)


## The step of the deck at a point, or -1 beside it.
static func tier_at(shape: Dictionary, point: Vector2) -> int:
	var grid: Dictionary = shape["grid"]
	for cell: Vector2i in grid.get("cells", {}):
		if _cell_rect(grid, cell).has_point(point):
			return grid["cells"][cell]
	return -1


static func tier_y(shape: Dictionary, tier: int) -> float:
	return float(shape["y"]) - float(shape.get("drop", TIER_DROP)) * tier


## The outline in straight stretches: {dir, line, from, to, tier, next: the step beyond or -1}.
static func _edges(shape: Dictionary) -> Array[Dictionary]:
	var grid: Dictionary = shape["grid"]
	var cells: Dictionary = grid["cells"]
	var found: Array[Dictionary] = []
	for cell: Vector2i in cells:
		var rect := _cell_rect(grid, cell)
		for dir in 4:
			var beyond: int = cells.get(cell + BlockPlan.DIRS[dir], -1)
			if beyond == cells[cell]:
				continue
			var line: float = [rect.position.y, rect.end.x, rect.end.y, rect.position.x][dir]
			found.append({"dir": dir, "line": line, "from": rect.position[dir % 2], "to": rect.end[dir % 2], "tier": cells[cell], "next": beyond})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		for key: String in ["dir", "tier", "next", "line", "from"]:
			if a[key] != b[key]:
				return a[key] < b[key]
		return false)
	var out: Array[Dictionary] = []
	for edge in found:
		var last: Dictionary = out[-1] if not out.is_empty() else {}
		if not last.is_empty() and ["dir", "tier", "next", "line"].all(func(key: String) -> bool: return last[key] == edge[key]) \
				and absf(float(last["to"]) - float(edge["from"])) < 0.001:
			last["to"] = edge["to"]
		else:
			out.append(edge)
	return out


static func edge_point(edge: Dictionary, at: float, inward: float = 0.0) -> Vector2:
	var line: float = float(edge["line"]) - way_of(edge["dir"]) * inward
	return Vector2(at, line) if int(edge["dir"]) % 2 == 0 else Vector2(line, at)


## The wall bays a platform stands in front of, and which stretches of its outline they are.
static func _note_faces(plan: BlockPlan, shape: Dictionary) -> void:
	var level: int = shape["level"]
	var walls: Array[Dictionary] = []
	var whole: Rect2 = shape["rects"][0]
	for rect: Rect2 in shape["rects"]:
		whole = whole.merge(rect)
	whole = whole.grow(0.1)
	for cell: Vector3i in plan.cells:
		if cell.y != level or not whole.intersects(plan.rect_of(cell.x, cell.z)):
			continue
		var rect := plan.rect_of(cell.x, cell.z)
		for dir in 4:
			if not plan.exposed(cell, dir):
				continue
			var line: float = [rect.position.y, rect.end.x, rect.end.y, rect.position.x][dir]
			walls.append({"dir": (dir + 2) % 4, "line": line, "from": rect.position[dir % 2], "to": rect.end[dir % 2]})
			if plan.in_tower(cell):
				continue
			for part: float in [0.5, 0.25, 0.75]:
				if tier_at(shape, edge_point({"dir": dir, "line": line}, lerpf(rect.position[dir % 2], rect.end[dir % 2], part), -0.08)) >= 0:
					shape["faces"][Vector4i(cell.x, cell.y, cell.z, dir)] = true
					break
	# Split the outline into what lies against a wall and what is open.
	var out: Array[Dictionary] = []
	for edge: Dictionary in shape["edges"]:
		if int(edge["next"]) >= 0:
			edge["wall"] = false
			out.append(edge)
			continue
		var covered: Array[Vector2] = []
		for wall in walls:
			if wall["dir"] == edge["dir"] and absf(float(wall["line"]) - float(edge["line"])) < 0.03:
				covered.append(Vector2(wall["from"], wall["to"]))
		for stretch: Vector2 in without(Vector2(edge["from"], edge["to"]), covered):
			var open := edge.duplicate()
			open.merge({"from": stretch.x, "to": stretch.y, "wall": false}, true)
			out.append(open)
		for stretch: Vector2 in without(Vector2(edge["from"], edge["to"]), without(Vector2(edge["from"], edge["to"]), covered)):
			var shut := edge.duplicate()
			shut.merge({"from": stretch.x, "to": stretch.y, "wall": true}, true)
			out.append(shut)
	shape["edges"] = out


## What is left of a stretch [from, to] without the given ones.
static func without(whole: Vector2, gaps: Array, least: float = 0.03) -> Array[Vector2]:
	var out: Array[Vector2] = [whole]
	for gap: Vector2 in gaps:
		var next: Array[Vector2] = []
		for piece in out:
			if gap.y <= piece.x or gap.x >= piece.y:
				next.append(piece)
				continue
			next.append(Vector2(piece.x, gap.x))
			next.append(Vector2(gap.y, piece.y))
		out = next.filter(func(piece: Vector2) -> bool: return piece.y - piece.x > least)
	return out


## The bay that opens onto a platform nobody has given a door, or NO_FACE: an automatic one,
## nearest the middle, first on the wall it hangs on.
static func door_for(plan: BlockPlan, shape: Dictionary, door: Vector4i) -> Vector4i:
	if shape["kind"] in [GROUND, ATTACHMENT] or shape["type"] == "awning" or str(Rules.param(shape["row"], "door")) != "auto":
		return BlockPlan.NO_FACE
	var best := BlockPlan.NO_FACE
	var score := INF
	var middle: Vector2 = (shape["rects"][0] as Rect2).get_center()
	for key: Vector4i in shape["faces"]:
		var cell := Vector3i(key.x, key.y, key.z)
		var shown := plan.detail_at(cell, key.w, door)
		if shown in DOORS or (shown == &"balcony" and plan.faces.has(key)):
			return BlockPlan.NO_FACE
		if plan.faces.has(key) or not plan.set_at(cell, key.w).is_empty() or absf(float(shape["y"]) - plan.level_base(key.y)) > FLUSH + 0.02:
			continue
		var width := BlockMeshBuilder.face_width(plan, cell, key.w)
		if width < BlockPlan.DOOR_LEAST + 0.4:
			continue
		var at := face_point(plan, key, width * 0.5)
		if tier_at(shape, at + Vector2(BlockPlan.DIRS[key.w]) * minf(0.3, float(shape["depth"]) * 0.5)) < 0:
			continue
		var value := absf((at - middle)[key.w % 2]) + (0.0 if key.w == int(shape["dir"]) else 40.0)
		if value < score:
			score = value
			best = key
	return best


## A plan point `at` metres from the left end of a face, as a wall frame counts.
static func face_point(plan: BlockPlan, key: Vector4i, at: float) -> Vector2:
	var there := BlockMeshBuilder.wall_frame(plan, Vector2.ZERO, Vector3i(key.x, 0, key.z), key.w) * Vector3(at, 0.0, 0.0)
	return Vector2(there.x, there.z)


# --- what they are made of ----------------------------------------------------


## Finish every shape: {doors, access, parts, cents, issues, outlines, posts} are added.
static func solve(plan: BlockPlan, found: Array[Dictionary]) -> void:
	var door := plan.auto_door()
	var fronts := ground_doors(plan, door)
	for shape in found:
		shape.merge({"parts": [] as Array[Dictionary], "cents": 0, "issues": [] as Array[Dictionary], "access": {}, "doors": [] as Array[Dictionary],
			"outlines": [] as Array[PackedVector2Array], "posts": [] as Array[Dictionary], "rails": [] as Array[Dictionary], "used": {}, "gaps": []}, true)
		if shape["status"] == AttachmentRules.LOST:
			var lost := AttachmentRules.lost_issue(shape["row"], shape["label"])
			if not str(shape["why"]).is_empty():
				lost["reason"] = "The %s can't be built here. %s" % [str(shape["label"]).to_lower(), shape["why"]]
			if shape.get("flat", false):
				lost["code"] = &"needs_flat_roof"
			(shape["issues"] as Array).append(lost)
			continue
		_find_doors(plan, shape, door)
	for shape in found:
		if shape["status"] != AttachmentRules.LOST:
			_find_access(plan, shape, found, fronts)
	for shape in found:
		if shape["status"] == AttachmentRules.LOST:
			continue
		if shape["type"] != "awning":
			_meet(shape, found)
			_floor(plan, shape)
			_supports(plan, shape, fronts)
			_rails(plan, shape)
			_access_parts(plan, shape)
		_cover(plan, shape)
		_check(plan, shape, door)
		for piece in pieces(shape):
			(shape["outlines"] as Array).append(corners_of(piece["rect"]))
		if (shape["access"] as Dictionary).has("area"):
			(shape["outlines"] as Array).append(corners_of(shape["access"]["area"]))


static func corners_of(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


static func _find_doors(plan: BlockPlan, shape: Dictionary, door: Vector4i) -> void:
	for key: Vector4i in shape["faces"]:
		var cell := Vector3i(key.x, key.y, key.z)
		var detail := plan.detail_at(cell, key.w, door)
		if not detail in DOORS and detail != &"balcony":
			continue
		var width := BlockMeshBuilder.face_width(plan, cell, key.w)
		var hole := plan.opening_at(cell, key.w, detail)
		if hole.is_empty():
			continue
		var at := face_point(plan, key, float(hole.get("at", width * 0.5)))
		if tier_at(shape, at + Vector2(BlockPlan.DIRS[key.w]) * minf(0.2, float(shape["depth"]) * 0.5)) < 0:
			continue
		(shape["doors"] as Array).append({"key": key, "at": at, "width": float(hole["width"]), "main": key == door,
			"linked": not plan.link_at(cell, key.w).is_empty(), "way": plan.access_at(cell, key.w), "sill": plan.level_base(key.y)})
	(shape["doors"] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["linked"] != b["linked"]:
			return a["linked"]
		if a["main"] != b["main"]:
			return a["main"]
		return a["key"] < b["key"])


## The free ground in front of every door and shopfront downstairs: [{area, key}].
static func ground_doors(plan: BlockPlan, door: Vector4i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cell: Vector3i in plan.cells:
		if cell.y != 0 or plan.in_tower(cell):
			continue
		for dir in 4:
			if not plan.exposed(cell, dir):
				continue
			var detail := plan.detail_at(cell, dir, door)
			if not detail in DOORS and detail != &"shop":
				continue
			var hole := plan.opening_at(cell, dir, detail)
			if hole.is_empty():
				continue
			var key := Vector4i(cell.x, 0, cell.z, dir)
			var at := face_point(plan, key, float(hole.get("at", BlockMeshBuilder.face_width(plan, cell, dir) * 0.5)))
			var half := float(hole["width"]) * 0.5 + 0.1
			var way := Vector2(BlockPlan.DIRS[dir])
			var side := Vector2(absf(way.y), absf(way.x))
			var area := Rect2(at - side * half, side * half * 2.0).expand(at + side * half + way * 1.2).expand(at - side * half + way * 1.2)
			out.append({"area": area, "key": key, "top": float(hole["height"]) + float(hole["sill"])})
	return out


# --- the way down -------------------------------------------------------------


static func _find_access(plan: BlockPlan, shape: Dictionary, found: Array[Dictionary], fronts: Array[Dictionary]) -> void:
	var row: Dictionary = shape["row"]
	var wish := str(Rules.param(row, "connection"))
	if shape["type"] in ["awning", "loggia"] or Rules.is_juliet(row) or wish == "none":
		return
	if wish == "auto":
		if shape["kind"] == ROOF:
			if (shape["doors"] as Array).is_empty():
				shape["access"] = _stair_head(plan, shape, found)
			return
		if int(shape["level"]) > 0 and shape["type"] != "deck":
			return
		# The platform that hangs on this one leads on to the garden.
		if found.any(func(other: Dictionary) -> bool:
				return other["kind"] == ATTACHMENT and int(other["row"]["host"]["sid"]) == int(shape["id"]) and other["status"] != AttachmentRules.LOST \
					and other["type"] != "awning" and str(Rules.param(other["row"], "connection")) != "none"):
			return
	var tier: int = int(shape["tiers"]) - 1
	var front: int = shape["dir"]
	var sides: Array[int] = [front, 3 if front % 2 == 0 else 0, 1 if front % 2 == 0 else 2]
	var asked := ["front", "start", "end"].find(str(Rules.param(row, "connection_side")))
	if asked >= 0:
		sides = [sides[asked]]
	elif int(shape["level"]) > 0:
		sides = [sides[1], sides[2], sides[0]] # Tall flights go along the house, not into the garden.
	var params: Dictionary = row.get("params", {})
	var width := float(Rules.param(row, "connection_width"))
	if not params.has("connection_width") and not (shape["doors"] as Array).is_empty():
		width = maxf(width, float(shape["doors"][0]["width"]) + 0.2)
	var why := ""
	for dir in sides:
		var edges: Array = (shape["edges"] as Array).filter(func(edge: Dictionary) -> bool:
			return edge["dir"] == dir and edge["tier"] == tier and int(edge["next"]) < 0 and not edge["wall"] and float(edge["to"]) - float(edge["from"]) >= 0.9)
		edges.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["to"]) - float(a["from"]) > float(b["to"]) - float(b["from"]))
		for edge: Dictionary in edges:
			var from: float = edge["from"]
			var to: float = edge["to"]
			var wide := minf(width, to - from - 0.02)
			var spots: Array[float] = []
			if params.has("connection_at"):
				spots.append(lerpf(from, to, float(Rules.param(row, "connection_at"))))
			else:
				for item: Dictionary in shape["doors"]:
					if int((item["key"] as Vector4i).w) == dir:
						spots.append((item["at"] as Vector2)[dir % 2])
				spots.append_array([lerpf(from, to, 0.5), lerpf(from, to, 0.2), lerpf(from, to, 0.8)])
			for spot in spots:
				var at := clampf(spot, from + wide * 0.5, to - wide * 0.5)
				var way := _try_way(plan, shape, found, fronts, edge, at, wide, wish)
				if way["valid"]:
					way.merge({"edge": edge, "at": at, "width": wide})
					shape["access"] = way
					return
				if why.is_empty():
					why = way["why"]
	if why.is_empty():
		why = "There is no open edge on that side."
	_issue(shape, &"blocked_access", AttachmentRules.ADVISORY, "There is no room for %s here. %s" % ["a ramp" if wish == "ramp" else "steps", why],
		"Choose another side, or make the platform smaller.")


static func _try_way(plan: BlockPlan, shape: Dictionary, found: Array[Dictionary], fronts: Array[Dictionary], edge: Dictionary, at: float, wide: float, wish: String) -> Dictionary:
	var dir: int = edge["dir"]
	var way := Vector2(BlockPlan.DIRS[dir])
	var origin := edge_point(edge, at)
	var y := tier_y(shape, edge["tier"])
	var clear := _clear_run(plan, shape, found, origin, way, wide, y)
	var run := 0.6
	var foot := 0.0
	var picked: Dictionary = {}
	for i in 5:
		foot = _lowest(plan, origin + way * run, origin + way * (run + LANDING), wide)
		var rise := y - foot
		if rise < DetailsSolver.MIN_RISE:
			return {"valid": clear >= 0.5 and rise > -0.35, "kind": &"level", "why": "The ground there is higher than the floor." if rise <= -0.35 else "Something stands in front of it."}
		var options := DetailsSolver.suggest_connections(rise, 0.0, wide, DetailsSolver.DEFAULT_MAX_RISER, DetailsSolver.DEFAULT_TREAD, LANDING)
		var stair: Dictionary = options[0]
		var rests := (int(stair["steps"]) - 1) / FLIGHT
		stair["run_m"] = float(stair["run_m"]) + rests * REST
		stair["rests"] = rests
		stair["valid"] = float(stair["run_m"]) + 0.3 <= clear and rests <= 1
		var ramp: Dictionary = options[1]
		ramp["valid"] = bool(ramp["valid"]) and float(ramp["run_m"]) + LANDING <= clear
		var linked := (shape["doors"] as Array).any(func(item: Dictionary) -> bool: return item["linked"] and item["way"]["access"] == &"ramp")
		picked = stair
		if wish == "ramp" or (wish == "auto" and ramp["valid"] and (linked or not stair["valid"])):
			picked = ramp
		if absf(float(picked["run_m"]) - run) < 0.02:
			break
		run = picked["run_m"]
	var out := picked.duplicate()
	out["foot"] = foot
	out["why"] = "It needs %.1f m and has %.1f m." % [float(picked["run_m"]) + LANDING, clear] if clear < FAR else str((picked["reasons"] as Array)[0] if not (picked["reasons"] as Array).is_empty() else "It is too high.")
	var side := Vector2(absf(way.y), absf(way.x)) * wide * 0.5
	var area := Rect2(origin - side, side * 2.0).expand(origin + side + way * (run + LANDING)).expand(origin - side + way * (run + LANDING))
	out["area"] = area
	for front in fronts:
		if not (shape["faces"] as Dictionary).has(front["key"]) and (front["area"] as Rect2).intersects(area):
			out["valid"] = false
			out["why"] = "It would stand in front of a door."
	return out


static func _lowest(plan: BlockPlan, a: Vector2, b: Vector2, wide: float) -> float:
	var side := (b - a).normalized().orthogonal() * wide * 0.5
	var out := INF
	for point: Vector2 in [a - side, a + side, b - side, b + side]:
		out = minf(out, ground_at(plan, point))
	return out


## Metres straight on from an edge until a wall or another platform, at most FAR.
static func _clear_run(plan: BlockPlan, shape: Dictionary, found: Array[Dictionary], origin: Vector2, way: Vector2, wide: float, y: float) -> float:
	var side := way.orthogonal() * (wide * 0.5 - 0.05)
	var out := 0.1
	while out < FAR:
		if _runs_into(plan, shape, found, origin + way * out, side, y):
			return (out - 0.3 if out > 0.3 and _runs_into(plan, shape, found, origin + way * (out - 0.2), side, y) else out - 0.1)
		out += 0.4
	return FAR


static func _runs_into(plan: BlockPlan, shape: Dictionary, found: Array[Dictionary], middle: Vector2, side: Vector2, y: float) -> bool:
	for part: float in [-1.0, 0.0, 1.0]:
		var point := middle + side * part
		var cell := plan.cell_at(point)
		for level in int(shape["level"]) + 1:
			if plan.has(Vector3i(cell.x, level, cell.y)) and plan.level_base(level) < y + 2.0:
				return true
		if tier_at(shape, point) >= 0:
			return true
		for other in found:
			if other["id"] != shape["id"] and other["status"] != AttachmentRules.LOST and other["type"] != "awning" \
					and float(other["y"]) < y + 2.0 and tier_at(other, point) >= 0:
				return true
	return false


# --- where platforms touch ----------------------------------------------------


## Open stretches where a neighbour's floor goes on, and steps where it lies a little lower.
static func _meet(shape: Dictionary, found: Array[Dictionary]) -> void:
	var gaps: Array = shape["gaps"]
	for edge: Dictionary in shape["edges"]:
		if edge["wall"] or int(edge["next"]) >= 0:
			continue
		var y := tier_y(shape, edge["tier"])
		for other in found:
			if other["id"] == shape["id"] or other["status"] == AttachmentRules.LOST or other["type"] == "awning":
				continue
			for piece in pieces(other):
				var rect: Rect2 = piece["rect"]
				var beside := edge_point(edge, rect.get_center()[int(edge["dir"]) % 2], -0.05)
				var axis := 1 - int(edge["dir"]) % 2
				if beside[axis] < rect.position[axis] or beside[axis] > rect.end[axis]:
					continue
				var from := maxf(edge["from"], rect.position[1 - axis])
				var to := minf(edge["to"], rect.end[1 - axis])
				if to - from < 0.5:
					continue
				var drop := y - tier_y(other, piece["tier"])
				if absf(drop) <= FLUSH:
					gaps.append({"edge": edge, "from": from, "to": to})
					continue
				var related: bool = int(other["row"]["host"].get("sid", 0)) == int(shape["id"]) and other["kind"] == ATTACHMENT \
					or int(shape["row"]["host"].get("sid", 0)) == int(other["id"]) and shape["kind"] == ATTACHMENT
				if not related or absf(drop) > STEP_DOWN_MOST:
					continue
				var wide := minf(1.5, to - from)
				var middle := (from + to) * 0.5
				gaps.append({"edge": edge, "from": middle - wide * 0.5, "to": middle + wide * 0.5})
				if drop > 0.0:
					_small_steps(shape, edge, middle, wide, y, drop)


## A few solid steps that stand on a lower floor.
static func _small_steps(shape: Dictionary, edge: Dictionary, at: float, wide: float, y: float, drop: float) -> void:
	var count := maxi(1, ceili(drop / DetailsSolver.DEFAULT_MAX_RISER - 0.01))
	for i in range(1, count):
		var top := y - drop * i / count
		_slab(shape, &"stair", edge, at - wide * 0.5, at + wide * 0.5, 0.28 * (i - 1), 0.28 * i, y - drop, top)
	_cost(shape, DetailsSolver.STEP_CENTS * (count - 1))


# --- parts --------------------------------------------------------------------


static func _key(shape: Dictionary, slot: StringName) -> StringName:
	(shape["used"] as Dictionary)[slot] = true
	return Rules.finish(shape["row"], slot)


static func _cost(shape: Dictionary, cents: float) -> void:
	shape["cents"] = int(shape["cents"]) + roundi(cents)


static func _issue(shape: Dictionary, code: StringName, severity: StringName, reason: String, remedy: String) -> void:
	(shape["issues"] as Array).append({"code": code, "severity": severity, "reason": reason, "remedy": remedy, "target": shape["id"]})


static func _box(shape: Dictionary, slot: StringName, rect: Rect2, base: float, top: float) -> void:
	if top - base < 0.005 or rect.size.x < 0.005 or rect.size.y < 0.005:
		return
	(shape["parts"] as Array).append({"kind": &"box", "slot": slot, "key": _key(shape, slot),
		"at": Vector3(rect.get_center().x, (base + top) * 0.5, rect.get_center().y), "size": Vector3(rect.size.x, top - base, rect.size.y)})


## A box in front of an edge, from `out0` to `out1` metres beyond it (negative is inside).
static func _slab(shape: Dictionary, slot: StringName, edge: Dictionary, from: float, to: float, out0: float, out1: float, base: float, top: float) -> void:
	var a := edge_point(edge, from, -out0)
	var b := edge_point(edge, to, -out1)
	_box(shape, slot, Rect2(a, b - a).abs(), base, top)


static func _beam(shape: Dictionary, slot: StringName, a: Vector3, b: Vector3, thickness: float, height: float) -> void:
	(shape["parts"] as Array).append({"kind": &"sloped_beam", "slot": slot, "material": _key(shape, slot), "a": a, "b": b, "thickness": thickness, "height": height})


static func _poly(shape: Dictionary, slot: StringName, points: PackedVector3Array, normal: Vector3) -> void:
	(shape["parts"] as Array).append({"kind": &"poly", "slot": slot, "key": _key(shape, slot), "points": points, "normal": normal})


static func _kit(shape: Dictionary, slot: StringName, kind: StringName, frame: Transform3D, more: Dictionary) -> void:
	var part := {"kind": kind, "slot": slot, "key": more.get("key", &""), "frame": frame}
	if part["key"] == &"":
		part["key"] = _key(shape, slot)
	part.merge(more)
	(shape["parts"] as Array).append(part)


## A frame on an edge: +x along it, +y up, +z out. Runs from the end returned with it.
static func edge_frame(edge: Dictionary, from: float, to: float, inward: float, y: float) -> Transform3D:
	var out := Vector3(BlockPlan.DIRS[edge["dir"]].x, 0.0, BlockPlan.DIRS[edge["dir"]].y)
	var along := Vector3.UP.cross(out)
	var start := edge_point(edge, from if along[0 if int(edge["dir"]) % 2 == 0 else 2] > 0.0 else to, inward)
	return Transform3D(Basis(along, Vector3.UP, out), Vector3(start.x, y, start.y))


static func open_edges(shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for edge: Dictionary in shape["edges"]:
		if not edge["wall"] and int(edge["next"]) < 0:
			out.append(edge)
	return out


static func _floor(plan: BlockPlan, shape: Dictionary) -> void:
	var area := 0.0
	for piece in pieces(shape):
		var rect: Rect2 = piece["rect"]
		var y := tier_y(shape, piece["tier"])
		area += rect.get_area()
		var a := Vector3(rect.position.x, y, rect.position.y)
		var b := Vector3(rect.end.x, y, rect.end.y)
		_poly(shape, &"floor", PackedVector3Array([a, Vector3(b.x, y, a.z), b, Vector3(a.x, y, b.z)]), Vector3.UP)
		var low := y - THICK
		_poly(shape, &"underside", PackedVector3Array([Vector3(a.x, low, a.z), Vector3(b.x, low, a.z), Vector3(b.x, low, b.z), Vector3(a.x, low, b.z)]), Vector3.DOWN)
	shape["area"] = area
	_cost(shape, area * DetailsSolver.DECK_CENTS_PER_M2)
	for edge: Dictionary in shape["edges"]:
		var y := tier_y(shape, edge["tier"])
		var next := int(edge["next"])
		if edge["wall"] or (next >= 0 and next < int(edge["tier"])):
			continue
		_slab(shape, &"trim", edge, float(edge["from"]), float(edge["to"]), -0.03, 0.03, y - RIM, y - 0.012)
		if next >= 0:
			# Between two levels one step runs the whole length.
			var low := tier_y(shape, next)
			_slab(shape, &"trim", edge, edge["from"], edge["to"], -0.03, 0.0, low, y - RIM)
			if y - low > DetailsSolver.DEFAULT_MAX_RISER + 0.02:
				_slab(shape, &"stair", edge, edge["from"], edge["to"], 0.0, 0.3, low, (y + low) * 0.5)
				_cost(shape, DetailsSolver.STEP_CENTS * 2.0)
	# A door that is higher than the floor gets steps down to it.
	for door: Dictionary in shape["doors"]:
		var key: Vector4i = door["key"]
		var drop := float(door["sill"]) - float(shape["y"])
		if drop > FLUSH:
			var at: Vector2 = door["at"]
			var edge := {"dir": key.w, "line": at[1 - key.w % 2], "tier": 0}
			_small_steps(shape, edge, at[key.w % 2], float(door["width"]) + 0.3, door["sill"], drop)


## What is right under a point: a roof of the building or the ground.
static func below(plan: BlockPlan, point: Vector2, y: float) -> float:
	var cell := plan.cell_at(point)
	for level in range(plan.level_count(), 0, -1):
		if plan.has(Vector3i(cell.x, level - 1, cell.y)) and plan.level_base(level) < y + 0.05:
			return plan.level_base(level)
	return ground_at(plan, point)


## Places for posts along the open outline: {at, edge}, none at a wall that already carries.
static func post_points(shape: Dictionary, mode: String, spacing: float, keep_clear: Array[Rect2] = []) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if mode == "none":
		return out
	var walls: Array = (shape["edges"] as Array).filter(func(edge: Dictionary) -> bool: return edge["wall"])
	for edge in open_edges(shape):
		var from := float(edge["from"]) + EDGE
		var to := float(edge["to"]) - EDGE
		if to - from < 0.05:
			continue
		var count := 1 if mode == "corners" else maxi(1, ceili((to - from) / spacing - 0.05))
		for i in count + 1:
			var at := lerpf(from, to, float(i) / count)
			var point := edge_point(edge, at, EDGE)
			if walls.any(func(wall: Dictionary) -> bool: return _off_edge(wall, point) < 0.3):
				continue
			var access: Dictionary = shape["access"]
			if access.has("edge") and access["edge"] == edge:
				var half := float(access["width"]) * 0.5 + 0.08
				if absf(at - float(access["at"])) < half:
					at = float(access["at"]) + (half if at >= float(access["at"]) else -half)
					if at < from - 0.02 or at > to + 0.02:
						continue
					point = edge_point(edge, at, EDGE)
			for area in keep_clear:
				if area.grow(0.12).has_point(point):
					var axis := int(edge["dir"]) % 2
					at = area.position[axis] - 0.15 if at < area.get_center()[axis] else area.end[axis] + 0.15
					point = edge_point(edge, clampf(at, from, to), EDGE)
			if not out.any(func(other: Vector2) -> bool: return other.distance_to(point) < 0.35):
				out.append(point)
	return out


static func _off_edge(edge: Dictionary, point: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, edge_point(edge, edge["from"]), edge_point(edge, edge["to"])))


static func _supports(plan: BlockPlan, shape: Dictionary, fronts: Array[Dictionary]) -> void:
	var row: Dictionary = shape["row"]
	if Rules.is_juliet(row) or shape["type"] == "loggia":
		return
	var mode := str(Rules.param(row, "columns"))
	var skirt := str(Rules.param(row, "skirt"))
	var hangs: bool = shape["kind"] == WALL
	var reach := float(shape["depth"])
	var tallest := 0.0
	for edge in open_edges(shape):
		for part: float in [0.0, 0.5, 1.0]:
			var y := tier_y(shape, edge["tier"]) - THICK
			tallest = maxf(tallest, y - below(plan, edge_point(edge, lerpf(edge["from"], edge["to"], part), 0.05), y))
	var on_ground: bool = int(shape["level"]) == 0 or shape["kind"] == ROOF
	var masonry: bool = skirt == "brick" and on_ground and tallest <= SKIRT_MOST
	var stands: bool = tallest > LOW and not masonry and shape["kind"] != ROOF
	var posts: bool = stands
	if mode == "none":
		posts = false
	elif mode == "auto" and hangs and shape["type"] == "balcony":
		posts = stands and reach > DetailsSolver.MAX_CANTILEVER
	if stands and not posts and (reach > DetailsSolver.MAX_CANTILEVER or not hangs):
		_issue(shape, DetailsSolver.ISSUE_SUPPORT_REQUIRED, AttachmentRules.BLOCKING,
			"The %s reaches %.1f m out with nothing under it." % [str(shape["label"]).to_lower(), reach], "Give it posts, or make it at most %.0f m deep." % DetailsSolver.MAX_CANTILEVER)
	if posts:
		var spacing := float(Rules.param(row, "column_spacing"))
		var clear: Array[Rect2] = []
		for front in fronts:
			if int(shape["level"]) > 0:
				clear.append(front["area"])
		var points := post_points(shape, "evenly" if mode == "auto" else mode, spacing, clear)
		_check_span(shape, points)
		for point in points:
			var tier := maxi(0, tier_at(shape, point))
			var top := tier_y(shape, tier) - THICK
			var foot := below(plan, point, top)
			var in_ground := foot == ground_at(plan, point)
			if top - foot < 0.1:
				continue
			var base := foot - (BURIED if in_ground else 0.0)
			_post(shape, point, base, top, foot)
			_cost(shape, (top - foot) * DetailsSolver.COLUMN_CENTS_PER_M)
		if points.is_empty() and reach > DetailsSolver.MAX_CANTILEVER:
			_issue(shape, DetailsSolver.ISSUE_SUPPORT_REQUIRED, AttachmentRules.BLOCKING, "There is no place for posts under it.", "Make it smaller or move it.")
	elif hangs and stands and bool(Rules.param(row, "brackets")):
		_brackets(shape)
	if on_ground and skirt != "none":
		_skirt(plan, shape, skirt)


static func _check_span(shape: Dictionary, points: Array[Vector2]) -> void:
	for edge in open_edges(shape):
		var along: Array[float] = [edge["from"], edge["to"]]
		for point in points:
			if _off_edge(edge, point) < 0.2:
				along.append(point[int(edge["dir"]) % 2])
		along.sort()
		for i in along.size() - 1:
			if along[i + 1] - along[i] > SPAN_MOST:
				_issue(shape, DetailsSolver.ISSUE_IMPOSSIBLE_SPAN, AttachmentRules.BLOCKING,
					"%.1f m is too far from one post to the next." % (along[i + 1] - along[i]), "Choose posts evenly spaced.")
				return


static func _post(shape: Dictionary, point: Vector2, base: float, top: float, foot: float, role: StringName = &"support") -> void:
	var style := StringName(str(Rules.param(shape["row"], "post_style")))
	_kit(shape, &"post", &"post", Transform3D(Basis.IDENTITY, Vector3(point.x, base, point.y)), {"height": top - base, "style": style, "size": 0.14})
	(shape["posts"] as Array).append({"at": point, "base": base, "top": top, "foot": foot, "role": role})


static func _brackets(shape: Dictionary) -> void:
	var style := StringName(str(Rules.param(shape["row"], "bracket_style")))
	var reach := minf(float(shape["depth"]) * 0.7, 0.9)
	var count := 0
	for edge: Dictionary in shape["edges"]:
		if not edge["wall"] or float(edge["to"]) - float(edge["from"]) < 0.8:
			continue
		var out := -Vector3(BlockPlan.DIRS[edge["dir"]].x, 0.0, BlockPlan.DIRS[edge["dir"]].y)
		var from := float(edge["from"]) + 0.2
		var to := float(edge["to"]) - 0.2
		var gaps := maxi(1, ceili((to - from) / 1.8))
		for i in gaps + 1:
			var at := edge_point(edge, lerpf(from, to, float(i) / gaps))
			_kit(shape, &"bracket", &"bracket", Transform3D(Basis(out, Vector3.UP, out.cross(Vector3.UP)),
				Vector3(at.x, float(shape["y"]) - THICK, at.y)), {"reach": reach, "style": style})
			count += 1
	_cost(shape, DetailsSolver.BRACKET_CENTS * count)


static func _skirt(plan: BlockPlan, shape: Dictionary, style: String) -> void:
	var area := 0.0
	for edge in open_edges(shape):
		var top := tier_y(shape, edge["tier"]) - RIM + 0.02
		var length := float(edge["to"]) - float(edge["from"])
		var count := maxi(1, ceili(length / 1.0))
		for i in count:
			var from := lerpf(edge["from"], edge["to"], float(i) / count)
			var to := lerpf(edge["from"], edge["to"], float(i + 1) / count)
			var low := minf(below(plan, edge_point(edge, from, 0.02), top), below(plan, edge_point(edge, to, 0.02), top))
			if shape["kind"] == ROOF:
				low = shape["base"]
			var tall := top - low
			if tall < 0.03 or tall > SKIRT_MOST:
				continue
			var buried := 0.02 if shape["kind"] == ROOF else 0.25
			_kit(shape, &"skirt", &"skirt", edge_frame(edge, from, to, 0.05, top), {"length": to - from, "height": tall + buried, "style": StringName(style)})
			area += tall * (to - from)
	_cost(shape, area * DetailsSolver.SKIRT_CENTS_PER_M2)


# --- rails --------------------------------------------------------------------


## The stretches of an edge that may carry a rail or a screen.
static func closed_runs(shape: Dictionary, edge: Dictionary) -> Array[Vector2]:
	var gaps: Array[Vector2] = []
	var access: Dictionary = shape["access"]
	if access.has("edge") and access["edge"] == edge:
		var half := float(access["width"]) * 0.5
		gaps.append(Vector2(float(access["at"]) - half, float(access["at"]) + half))
	if access.has("beside") and access["beside"] == edge:
		gaps.append(Vector2(access["from"], access["to"]))
	for gap: Dictionary in shape["gaps"]:
		if gap["edge"] == edge:
			gaps.append(Vector2(gap["from"], gap["to"]))
	return without(Vector2(edge["from"], edge["to"]), gaps, 0.2)


static func _is_side(shape: Dictionary, edge: Dictionary) -> bool:
	var wraps: Array = shape["wraps"]
	if edge["dir"] == shape["dir"]:
		return false
	var starts: bool = edge["dir"] == (3 if int(shape["dir"]) % 2 == 0 else 0)
	if edge["dir"] == (int(shape["dir"]) + 2) % 4:
		return shape["kind"] == WALL
	return not (wraps[0] > 0.0 if starts else wraps[1] > 0.0)


static func _rails(plan: BlockPlan, shape: Dictionary) -> void:
	var row: Dictionary = shape["row"]
	var sides := str(Rules.param(row, "rail_sides"))
	var height := float(Rules.param(row, "rail_height"))
	var style := StringName(str(Rules.param(row, "rail_infill")))
	var total := 0.0
	var posts := 0
	var highest := 0.0
	for edge in open_edges(shape):
		var y := tier_y(shape, edge["tier"])
		for run in closed_runs(shape, edge):
			if sides == "none" or (sides == "outer" and _is_side(shape, edge)):
				highest = maxf(highest, y - below(plan, edge_point(edge, (run.x + run.y) * 0.5, -0.4), y))
				continue
			var length := run.y - run.x
			var frame := edge_frame(edge, run.x, run.y, 0.06, y)
			_kit(shape, &"infill", &"infill", frame, {"length": length, "height": height - 0.05, "style": style})
			_kit(shape, &"rail", &"rail", frame * Transform3D(Basis.IDENTITY, Vector3(0, height, 0)), {"length": length})
			var gaps := maxi(1, ceili(length / 1.8))
			for i in gaps + 1:
				var at := frame.origin + frame.basis.x * clampf(length * i / gaps, 0.045, maxf(0.045, length - 0.045))
				_kit(shape, &"rail", &"post", Transform3D(Basis.IDENTITY, at), {"height": height - 0.03, "style": &"rail", "size": 0.08})
			total += length
			posts += gaps + 1
			(shape["rails"] as Array).append({"edge": edge, "from": run.x, "to": run.y, "y": y, "height": height})
	_cost(shape, total * DetailsSolver.RAIL_CENTS_PER_M)
	_cost(shape, posts * DetailsSolver.POST_CENTS)
	if highest > 1.0:
		_issue(shape, &"no_rail", AttachmentRules.ADVISORY, "The floor is %.1f m up and has an open edge." % highest, "Put rails on all sides.")


# --- steps and ramps ----------------------------------------------------------


static func _access_parts(plan: BlockPlan, shape: Dictionary) -> void:
	var access: Dictionary = shape["access"]
	match access.get("kind", &""):
		&"hatch":
			_hatch(shape)
		&"stair":
			_stairs(plan, shape, access)
		&"ramp":
			_ramp(plan, shape, access)


static func _stairs(plan: BlockPlan, shape: Dictionary, access: Dictionary) -> void:
	var edge: Dictionary = access["edge"]
	var y := tier_y(shape, edge["tier"])
	var wide: float = access["width"]
	var from: float = float(access["at"]) - wide * 0.5
	var to := from + wide
	var steps: int = access["steps"]
	var riser: float = access["riser_m"]
	var tread: float = access["tread_m"]
	var foot: float = access["foot"]
	var solid := float(access["rise_m"]) <= 1.2
	var half := steps - 1
	if int(access["rests"]) > 0:
		half = steps / 2
	var out := 0.0
	for i in range(1, steps + 1):
		var top := y - riser * i
		var deep := tread + (REST if int(access["rests"]) > 0 and i == half else 0.0)
		var low := minf(below(plan, edge_point(edge, from, -out - deep), top), below(plan, edge_point(edge, to, -out - deep), top))
		if solid or i == steps:
			_slab(shape, &"stair", edge, from, to, out, out + deep, minf(low, foot) - 0.25, top + (0.012 if i == steps else 0.0))
		else:
			_slab(shape, &"stair", edge, from, to, out - 0.02, out + deep, top - 0.05, top)
		out += deep
	_slab(shape, &"stair", edge, from, to, out, out + LANDING - tread, foot - 0.3, foot + 0.012)
	_cost(shape, steps * DetailsSolver.STEP_CENTS)
	var flights: Array = []
	var run := out - tread
	if int(access["rests"]) > 0:
		var first := tread * half
		flights = [[0.0, y, first, y - riser * half], [first + REST, y - riser * half, run, foot + riser]]
	else:
		flights = [[0.0, y, run, foot + riser]]
	for flight: Array in flights:
		for at: float in [from + 0.05, to - 0.05]:
			var a := edge_point(edge, at, -float(flight[0]))
			var b := edge_point(edge, at, -float(flight[2]))
			var top := Vector3(a.x, flight[1], a.y)
			var end := Vector3(b.x, flight[3], b.y)
			if not solid:
				_beam(shape, &"trim", top - Vector3.UP * 0.22, end - Vector3.UP * 0.22, 0.05, 0.28)
			if float(access["rise_m"]) > 0.55:
				_handrail(shape, top, end)
	if not solid and int(access["rests"]) > 0:
		# The landing half way down stands on posts of its own.
		for at: float in [from + 0.1, to - 0.1]:
			var point := edge_point(edge, at, -(tread * half + REST * 0.5))
			var low := below(plan, point, y - riser * half - 0.1)
			_post(shape, point, low - BURIED, y - riser * half - 0.05, low)


static func _handrail(shape: Dictionary, top: Vector3, end: Vector3) -> void:
	var up := Vector3.UP * DetailsSolver.HANDRAIL_HEIGHT
	_beam(shape, &"rail", top + up, end + up, DetailsSolver.HANDRAIL_THICKNESS, DetailsSolver.HANDRAIL_DEPTH)
	var count := maxi(1, ceili(top.distance_to(end) / 1.6))
	for i in count + 1:
		var at := top.lerp(end, float(i) / count)
		_kit(shape, &"rail", &"post", Transform3D(Basis.IDENTITY, at - Vector3.UP * 0.1), {"height": DetailsSolver.HANDRAIL_HEIGHT + 0.08, "style": &"rail", "size": 0.06})
	_cost(shape, top.distance_to(end) * DetailsSolver.RAIL_CENTS_PER_M)


static func _ramp(plan: BlockPlan, shape: Dictionary, access: Dictionary) -> void:
	var edge: Dictionary = access["edge"]
	var y := tier_y(shape, edge["tier"])
	var wide: float = access["width"]
	var from: float = float(access["at"]) - wide * 0.5
	var to := from + wide
	var run: float = access["run_m"]
	var foot: float = access["foot"]
	var corners := PackedVector3Array()
	for spot: Array in [[from, 0.0, y], [to, 0.0, y], [to, run, foot + 0.01], [from, run, foot + 0.01]]:
		var at := edge_point(edge, spot[0], -float(spot[1]))
		corners.append(Vector3(at.x, spot[2], at.y))
	(shape["parts"] as Array).append({"kind": &"sloped_slab", "slot": &"stair", "material": _key(shape, &"stair"), "corners": corners, "thickness": 0.12})
	_slab(shape, &"stair", edge, from, to, run, run + LANDING, foot - 0.3, foot + 0.012)
	# Its cheeks close the space under it down to the ground.
	var count := maxi(1, ceili(run / 1.0))
	for i in count:
		var a := run * i / count
		var b := run * (i + 1) / count
		var top := lerpf(y, foot, a / run) - 0.13
		var low := minf(ground_at(plan, edge_point(edge, from, -b)), ground_at(plan, edge_point(edge, to, -b)))
		for at: float in [from, to - 0.08]:
			var p := edge_point(edge, at, -a)
			var q := edge_point(edge, at + 0.08, -b)
			_box(shape, &"stair", Rect2(p, q - p).abs(), low - 0.2, maxf(low - 0.19, minf(top, lerpf(y, foot, b / run) - 0.02)))
	_cost(shape, run * wide * DetailsSolver.RAMP_CENTS_PER_M2)
	if float(access["rise_m"]) > 0.3:
		_handrail(shape, corners[0].lerp(corners[1], 0.05 / wide), corners[3].lerp(corners[2], 0.05 / wide))
		_handrail(shape, corners[1].lerp(corners[0], 0.05 / wide), corners[2].lerp(corners[3], 0.05 / wide))


## A little stair head, so somebody can get onto a roof that no door leads to: beside the
## floor, with a gap in the rails, or in a corner of it when the roof has no more room.
static func _stair_head(plan: BlockPlan, shape: Dictionary, found: Array[Dictionary]) -> Dictionary:
	var out := {"kind": &"hatch"}
	var rect: Rect2 = shape["rects"][0]
	var frame := plan.frame_of(int(shape["row"]["host"]["sid"]))
	var room := BlockMass.area(frame).grow(-0.3)
	var level: int = shape["level"]
	for dir: int in [2, 3, 1, 0]:
		for edge: Dictionary in shape["edges"]:
			if edge["dir"] != dir or edge["wall"] or int(edge["next"]) >= 0 or float(edge["to"]) - float(edge["from"]) < HATCH.x:
				continue
			for part: float in [0.0, 1.0, 0.5]:
				var from := lerpf(edge["from"], float(edge["to"]) - HATCH.x, part)
				var a := edge_point(edge, from, -0.04)
				var house := Rect2(a, Vector2.ZERO).expand(edge_point(edge, from + HATCH.x, -0.04 - HATCH.y))
				if not room.encloses(house):
					continue
				var free := true
				for i in 9:
					var column := plan.cell_at(house.position + house.size * Vector2(i % 3, i / 3) * 0.5)
					free = free and plan.has(Vector3i(column.x, level - 1, column.y)) and not plan.has(Vector3i(column.x, level, column.y))
				for other in found:
					if other != shape and other["kind"] == ROOF and int(other["level"]) == level and not (other["rects"] as Array).is_empty():
						free = free and not (other["rects"][0] as Rect2).grow(0.1).intersects(house)
				if free:
					out.merge({"beside": edge, "from": from, "to": from + HATCH.x, "house": house})
					return out
	if minf(rect.size.x, rect.size.y) >= 2.2:
		out["house"] = Rect2(rect.position.x + 0.15, rect.end.y - HATCH.y - 0.15, HATCH.x, HATCH.y)
	return out


static func _hatch(shape: Dictionary) -> void:
	var access: Dictionary = shape["access"]
	if not access.has("house"):
		return
	var y := float(shape["y"])
	var area: Rect2 = access["house"]
	var foot := y
	var way := Vector2.UP
	if access.has("beside"):
		foot = float(shape["base"]) - 0.02
		way = -Vector2(BlockPlan.DIRS[int(access["beside"]["dir"])])
	_box(shape, &"skirt" if str(Rules.param(shape["row"], "skirt")) != "none" else &"trim", area, foot, y + 2.15)
	_box(shape, &"trim", area.grow(0.08), y + 2.15, y + 2.25)
	# The door, on the side of the floor.
	var middle := area.get_center() + way * area.size * 0.5
	var side := Vector2(absf(way.y), absf(way.x)) * 0.43 + way.abs() * 0.03
	_box(shape, &"post", Rect2(middle - side, side * 2.0), y + 0.02, y + 2.0)
	_cost(shape, HATCH_CENTS)


# --- cover --------------------------------------------------------------------


static func _cover(plan: BlockPlan, shape: Dictionary) -> void:
	var row: Dictionary = shape["row"]
	var cover := str(Rules.param(row, "cover"))
	var screen := str(Rules.param(row, "screen"))
	var hangs: bool = shape["kind"] == WALL
	if shape["type"] == "loggia" or Rules.is_juliet(row):
		return
	var y := float(shape["y"])
	var tall := float(Rules.param(row, "column_height"))
	var room := INF
	if hangs:
		room = plan.level_height(shape["level"]) - float(row.get("lift_m", 0.0))
		tall = clampf(tall, 2.0, maxf(2.0, room - 0.5))
	var eaves := y + tall
	shape["eaves"] = eaves
	if cover == "awning":
		_awning(shape, minf(eaves + 0.3, y + room - 0.12))
	elif cover != "none":
		var mode := str(Rules.param(row, "columns"))
		var points := post_points(shape, "evenly" if mode == "auto" else mode, float(Rules.param(row, "column_spacing")))
		if points.is_empty() and (not hangs or float(shape["depth"]) > 1.5):
			_issue(shape, DetailsSolver.ISSUE_SUPPORT_REQUIRED, AttachmentRules.BLOCKING, "The cover has nothing to stand on.", "Give it posts, or make it at most 1.5 m deep.")
		_check_span(shape, points)
		for point in points:
			var floor_y := tier_y(shape, maxi(0, tier_at(shape, point)))
			_post(shape, point, floor_y, eaves, floor_y, &"cover")
			_cost(shape, tall * DetailsSolver.COLUMN_CENTS_PER_M)
		for edge in open_edges(shape):
			_slab(shape, &"trim", edge, edge["from"], edge["to"], -EDGE - 0.06, -EDGE + 0.06, eaves, eaves + 0.18)
		match cover:
			"roof":
				_shed(plan, shape, eaves + 0.18, clampf(float(shape["depth"]) * 0.28, 0.15, maxf(0.15, y + room - eaves - 0.3)))
			"flat":
				_flat(plan, shape, eaves + 0.18)
			"pergola":
				_pergola(shape, eaves + 0.18)
	_screens(shape, screen, cover, tall)


static func _cover_grid(plan: BlockPlan, shape: Dictionary) -> Dictionary:
	var over := shape.duplicate()
	over["tiers"] = 1
	return _grid(plan, over, _rects(shape, EAVES), shape["level"], [] as Array[Rect2])


## A roof that falls away from the house and turns its corners with a hip; over a platform
## that stands free, one with four slopes.
static func _shed(plan: BlockPlan, shape: Dictionary, low: float, rise: float) -> void:
	var grid := _cover_grid(plan, shape)
	var area := 0.0
	var depth := maxf(float(shape["depth"]), 0.5)
	var length := float(shape["length"])
	var wraps: Array = shape["wraps"]
	if shape["kind"] != WALL:
		var rect: Rect2 = (shape["rects"][0] as Rect2).grow(EAVES)
		_hipped(shape, rect, low, minf(rect.size.x, rect.size.y) * 0.22)
		_cost(shape, rect.get_area() * ROOF_CENTS_PER_M2)
		return
	var height := func(point: Vector2) -> float:
		var at := local(shape, point)
		var out := at.y
		if wraps[0] > 0.0:
			out = maxf(out, -at.x)
		if wraps[1] > 0.0:
			out = maxf(out, at.x - length)
		return low + rise * (1.0 - out / depth)
	for cell: Vector2i in grid["cells"]:
		var rect := _cell_rect(grid, cell)
		area += rect.get_area()
		var parts: Array = [corners_of(rect)]
		var middle := local(shape, rect.get_center())
		if middle.y > 0.0 and ((wraps[0] > 0.0 and middle.x < 0.0) or (wraps[1] > 0.0 and middle.x > length)):
			parts = _split_corner(shape, rect, 0.0 if middle.x < 0.0 else length)
		for points: PackedVector2Array in parts:
			_roof_plane(shape, points, height)
	for edge in _edges({"grid": grid}):
		var a := edge_point(edge, edge["from"])
		var b := edge_point(edge, edge["to"])
		if _faces_wall(plan, shape, edge):
			continue
		_roof_edge(shape, edge, a, b, height)
	_cost(shape, area * ROOF_CENTS_PER_M2)


## The square outside a corner, in the two halves on either side of its hip.
static func _split_corner(shape: Dictionary, rect: Rect2, corner: float) -> Array:
	var origin := area_of(shape, corner, corner, 0.0, 0.0).position
	var out := area_of(shape, corner, corner, 1.0, 1.0).position - origin
	var aside := (area_of(shape, corner + 1.0, corner + 1.0, 0.0, 0.0).position - origin) * (-1.0 if corner <= 0.0 else 1.0)
	var far := (out + aside) * 60.0
	var parts: Array = []
	for half: Vector2 in [out, aside]:
		parts.append_array(Geometry2D.intersect_polygons(Geom2D.to_ccw(corners_of(rect)),
			Geom2D.to_ccw(PackedVector2Array([origin, origin + half * 60.0, origin + far]))))
	return parts


static func _roof_plane(shape: Dictionary, points: PackedVector2Array, height: Callable) -> void:
	var top := PackedVector3Array()
	var under := PackedVector3Array()
	for point in points:
		var y: float = height.call(point)
		top.append(Vector3(point.x, y + 0.07, point.y))
		under.append(Vector3(point.x, y, point.y))
	var normal := (top[1] - top[0]).cross(top[2] - top[0]).normalized()
	if normal.y < 0.0:
		normal = -normal
	_poly(shape, &"roof", top, normal)
	_poly(shape, &"underside", under, -normal)


static func _roof_edge(shape: Dictionary, edge: Dictionary, a: Vector2, b: Vector2, height: Callable) -> void:
	var top_a: float = height.call(a)
	var top_b: float = height.call(b)
	# A hip in the middle of an edge would show a gap: split it there.
	var middle := (a + b) * 0.5
	if absf(float(height.call(middle)) - (top_a + top_b) * 0.5) > 0.01:
		var wraps := [area_of(shape, 0.0, 0.0, 0.0, 0.0).position, area_of(shape, shape["length"], shape["length"], 0.0, 0.0).position]
		for corner: Vector2 in wraps:
			var at: float = corner[int(edge["dir"]) % 2]
			var from := a[int(edge["dir"]) % 2]
			var to := b[int(edge["dir"]) % 2]
			if at > from + 0.05 and at < to - 0.05:
				var spot := edge_point(edge, at)
				_roof_edge(shape, edge, a, spot, height)
				_roof_edge(shape, edge, spot, b, height)
				return
	_beam(shape, &"trim", Vector3(a.x, top_a - 0.02, a.y), Vector3(b.x, top_b - 0.02, b.y), 0.05, 0.19)


static func _faces_wall(plan: BlockPlan, shape: Dictionary, edge: Dictionary) -> bool:
	var spot := edge_point(edge, (float(edge["from"]) + float(edge["to"])) * 0.5, -0.05)
	var cell := plan.cell_at(spot)
	return plan.has(Vector3i(cell.x, shape["level"], cell.y))


static func _hipped(shape: Dictionary, rect: Rect2, low: float, rise: float) -> void:
	var half := minf(rect.size.x, rect.size.y) * 0.5
	var long := rect.size.x >= rect.size.y
	var middle := rect.get_center()
	var reach := (rect.size.x if long else rect.size.y) * 0.5 - half
	var a := middle - (Vector2(reach, 0) if long else Vector2(0, reach))
	var b := middle + (Vector2(reach, 0) if long else Vector2(0, reach))
	var corners := corners_of(rect)
	var height := func(point: Vector2) -> float:
		var off := minf(minf(point.x - rect.position.x, rect.end.x - point.x), minf(point.y - rect.position.y, rect.end.y - point.y))
		return low + rise * clampf(off / half, 0.0, 1.0)
	var tops := [a, b] if long else [a, b]
	for i in 4:
		var p := corners[i]
		var q := corners[(i + 1) % 4]
		var points := PackedVector2Array([p, q])
		var near_q: Vector2 = tops[0] if q.distance_to(tops[0]) < q.distance_to(tops[1]) - 0.001 else tops[1]
		var near_p: Vector2 = tops[0] if p.distance_to(tops[0]) < p.distance_to(tops[1]) - 0.001 else tops[1]
		points.append(near_q)
		if near_p.distance_to(near_q) > 0.01:
			points.append(near_p)
		_roof_plane(shape, points, height)
		_beam(shape, &"trim", Vector3(p.x, low - 0.02, p.y), Vector3(q.x, low - 0.02, q.y), 0.05, 0.19)


static func _flat(plan: BlockPlan, shape: Dictionary, low: float) -> void:
	var grid := _cover_grid(plan, shape)
	var area := 0.0
	var height := func(_point: Vector2) -> float: return low + 0.08
	for cell: Vector2i in grid["cells"]:
		var rect := _cell_rect(grid, cell)
		area += rect.get_area()
		_roof_plane(shape, corners_of(rect), height)
	for edge in _edges({"grid": grid}):
		if not _faces_wall(plan, shape, edge):
			_slab(shape, &"trim", edge, edge["from"], edge["to"], -0.03, 0.02, low - 0.02, low + 0.18)
	_cost(shape, area * ROOF_CENTS_PER_M2)


static func _pergola(shape: Dictionary, low: float) -> void:
	var area := 0.0
	var rects: Array[Rect2] = shape["rects"]
	for i in rects.size():
		# Round a corner the slats run out from that side of the house.
		var across := (int(shape["dir"]) % 2 == 0) == (i == 0)
		for piece in pieces(shape):
			var rect: Rect2 = (piece["rect"] as Rect2).intersection(rects[i])
			if not rect.has_area() or (i > 0 and rects[0].encloses(rect)):
				continue
			area += rect.get_area()
			var axis := 0 if across else 1
			var count := maxi(1, roundi(rect.size[axis] / 0.45))
			for k in count:
				var slat := Rect2(rect)
				slat.position[axis] = rect.position[axis] + rect.size[axis] * (k + 0.5) / count - 0.025
				slat.size[axis] = 0.05
				_box(shape, &"roof", slat, low, low + 0.14)
	_cost(shape, area * PERGOLA_CENTS_PER_M2)


static func _awning(shape: Dictionary, top: float) -> void:
	var reach := minf(maxf(float(shape["depth"]), 0.6), 3.0)
	var drop := clampf(reach * 0.28, 0.2, 0.7)
	var rect := area_of(shape, shape["from"], shape["to"], 0.0, reach)
	var out := Vector3(BlockPlan.DIRS[shape["dir"]].x, 0.0, BlockPlan.DIRS[shape["dir"]].y)
	var edge := {"dir": shape["dir"], "line": area_of(shape, 0.0, 0.0, reach, reach).position[1 - int(shape["dir"]) % 2]}
	var from := rect.position[int(shape["dir"]) % 2]
	var to := rect.end[int(shape["dir"]) % 2]
	var points := PackedVector3Array()
	for spot: Array in [[from, reach, top], [to, reach, top], [to, 0.0, top - drop], [from, 0.0, top - drop]]:
		var at := edge_point(edge, spot[0], spot[1])
		points.append(Vector3(at.x, spot[2], at.y))
	var normal := (out * drop + Vector3.UP * reach).normalized()
	_poly(shape, &"roof", points, normal)
	_poly(shape, &"roof", points, -normal)
	_slab(shape, &"roof", edge, from, to, -0.015, 0.0, top - drop - 0.22, top - drop)
	for at: float in [from + 0.04, to - 0.04]:
		var a := edge_point(edge, at, reach)
		var b := edge_point(edge, at, 0.03)
		_beam(shape, &"trim", Vector3(a.x, top - drop - 0.35, a.y), Vector3(b.x, top - drop - 0.03, b.y), 0.035, 0.035)
		_beam(shape, &"trim", Vector3(a.x, top - 0.02, a.y), Vector3(b.x, top - drop - 0.02, b.y), 0.035, 0.035)
	_cost(shape, reach * (to - from) * DetailsSolver.AWNING_CENTS_PER_M2)


static func _screens(shape: Dictionary, screen: String, cover: String, tall: float) -> void:
	if screen == "none" or shape["type"] == "awning":
		return
	var area := 0.0
	for edge in open_edges(shape):
		var y := tier_y(shape, edge["tier"])
		if screen == "privacy" and not (edge["dir"] != shape["dir"] and _is_side(shape, edge) or shape["kind"] in [GROUND, ROOF] and edge["dir"] == (int(shape["dir"]) + 2) % 4):
			continue
		var top := tall if cover in ["roof", "flat", "pergola"] else (1.9 if screen == "privacy" else tall)
		for run in closed_runs(shape, edge):
			var length := run.y - run.x
			area += length * top
			var frame := edge_frame(edge, run.x, run.y, 0.1, y)
			if screen == "privacy":
				_kit(shape, &"trim", &"infill", frame, {"length": length, "height": minf(top, 1.9), "style": &"boards"})
				_kit(shape, &"trim", &"rail", frame * Transform3D(Basis.IDENTITY, Vector3(0, minf(top, 1.9) + 0.04, 0)), {"length": length})
				continue
			_kit(shape, &"trim", &"infill", frame, {"length": length, "height": top + 0.03, "style": &"glass", "key": SCREEN})
			var count := maxi(1, ceili(length / 1.2))
			for i in count + 1:
				var at := frame.origin + frame.basis.x * clampf(length * i / count, 0.03, maxf(0.03, length - 0.03))
				_box(shape, &"trim", Rect2(Vector2(at.x, at.z) - Vector2.ONE * 0.03, Vector2.ONE * 0.06), y, y + top)
			_slab(shape, &"trim", edge, run.x, run.y, -0.13, -0.07, y + top - 0.07, y + top)
		var access: Dictionary = shape["access"]
		if screen == "insect" and access.has("edge") and access["edge"] == edge:
			# The way in is a screen door.
			var half := float(access["width"]) * 0.5
			var from := float(access["at"]) - half
			_slab(shape, &"trim", edge, from, from + half * 2.0, -0.13, -0.07, y + 2.05, y + top)
			for at: float in [from, from + half - 0.03, from + half * 2.0 - 0.06]:
				_slab(shape, &"trim", edge, at, at + 0.06, -0.12, -0.08, y + 0.02, y + 2.05)
			_slab(shape, &"trim", edge, from, from + half * 2.0, -0.12, -0.08, y + 0.02, y + 0.3)
			_kit(shape, &"trim", &"infill", edge_frame(edge, from, from + half * 2.0, 0.1, y + 0.2), {"length": half * 2.0, "height": 1.85, "style": &"glass", "key": SCREEN})
	_cost(shape, area * SCREEN_CENTS_PER_M2)


# --- what is wrong ------------------------------------------------------------


static func _check(plan: BlockPlan, shape: Dictionary, door: Vector4i) -> void:
	if shape["type"] == "awning":
		return
	var y := float(shape["y"])
	var name := str(shape["label"]).to_lower()
	for item: Dictionary in shape["doors"]:
		if y - float(item["sill"]) > FLUSH:
			_issue(shape, &"door_step", AttachmentRules.BLOCKING, "The floor is %.1f m above the door sill, so the door can't open." % (y - float(item["sill"])), "Lower the floor.")
			break
	# Doors downstairs that it would cover from above.
	if int(shape["level"]) > 0 and shape["kind"] == WALL:
		for front in ground_doors(plan, door):
			var top := plan.level_base(0) + float(front["top"])
			var middle: Vector2 = (front["area"] as Rect2).get_center()
			if y - THICK < top + 0.02 and tier_at(shape, middle) >= 0:
				_issue(shape, &"blocked_access", AttachmentRules.BLOCKING, "It hangs too low over a door.", "Raise the floor.")
				break
	var hosted: bool = shape["kind"] in [WALL, ROOF]
	if hosted and (shape["doors"] as Array).is_empty():
		if shape["kind"] == WALL and str(Rules.param(shape["row"], "door")) == "auto" and absf(y - float(shape["base"])) <= FLUSH + 0.02:
			_issue(shape, &"no_door", AttachmentRules.ADVISORY, "No door leads onto the %s." % name, "Put a door on this wall, or set one of its windows back to automatic.")
		elif shape["kind"] == WALL and int(shape["level"]) > 0 and (shape["access"] as Dictionary).is_empty():
			_issue(shape, &"no_door", AttachmentRules.ADVISORY, "Nothing leads onto the %s." % name, "Give it a door or steps.")
	elif not hosted and (shape["access"] as Dictionary).is_empty() and (shape["gaps"] as Array).is_empty() \
			and y - float(shape["base"]) > 0.35 and not (shape["issues"] as Array).any(func(issue: Dictionary) -> bool: return issue["code"] == &"blocked_access"):
		_issue(shape, &"no_way_down", AttachmentRules.ADVISORY, "There is no way up to the %s." % name, "Give it steps.")
	if int(shape["level"]) == 0 and shape["kind"] in [WALL, ATTACHMENT]:
		var over := 0.0
		for piece in pieces(shape):
			var rect: Rect2 = piece["rect"]
			for i in 4:
				for k in 4:
					over = maxf(over, ground_at(plan, rect.position + rect.size * Vector2(i, k) / 3.0) - tier_y(shape, piece["tier"]))
		if over > 0.08:
			_issue(shape, &"ground_above", AttachmentRules.ADVISORY, "The ground is up to %.1f m higher than the floor." % maxf(over, 0.1),
				"Raise the floor or move it to the lower side." if can_rise(shape, over) else "Move it to the lower side.")


## Whether the floor can go up by this much without shutting a door that opens onto it.
static func can_rise(shape: Dictionary, by: float) -> bool:
	return not (shape["doors"] as Array).any(func(door: Dictionary) -> bool:
		return float(shape["y"]) + by - float(door["sill"]) > FLUSH)
