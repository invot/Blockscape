extends RefCounted
## Build mode BM6.1: draws window sets, garden doors, arched entrances and what bridges
## the height between a path and a door. Same wall frames as StyledMesher.

const Sets := preload("res://systems/building_editor/build_mode/bm6_1_b/WindowSets.gd")
const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")


static func _kit() -> GDScript:
	return load("res://systems/building_editor/build_mode/bm2_2_b/StyledMesher.gd")


## One bay of a set: its slice of the wall opening, and from the left bay the whole set.
static func joined_bay(plan: BlockPlan, sink: RefCounted, frame: Transform3D, joined: Dictionary, look: Dictionary, bay: Dictionary) -> void:
	var kit := _kit()
	kit._pierced(sink, frame, bay["width"], bay["height"], Sets.slice(joined, bay["width"]), bay["wall"])
	if int(joined["index"]) > 0:
		return
	var hole := Rect2(joined["from"], joined["sill"], joined["all"], joined["height"])
	var whole := bay.duplicate()
	whole["width"] = joined["span"]
	var count := (joined["keys"] as Array).size()
	if joined["detail"] == &"garden_door":
		garden_door(plan, sink, frame, hole, count, look, whole)
	else:
		kit._window(plan, sink, frame, hole, look, whole, false, count)


## The window or door leaf number `i` of `count` inside a hole.
static func unit(hole: Rect2, count: int, i: int) -> Rect2:
	var wide := (hole.size.x - Sets.POST * (count - 1)) / count
	return Rect2(hole.position.x + (wide + Sets.POST) * i, hole.position.y, wide, hole.size.y)


static func posts(sink: RefCounted, frame: Transform3D, hole: Rect2, count: int, deep: float, material: StringName) -> void:
	for i in range(1, count):
		var at := unit(hole, count, i).position.x - Sets.POST * 0.5
		sink.box(frame, Vector3(at, hole.get_center().y, -deep * 0.5), Vector3(Sets.POST + 0.02, hole.size.y, deep + 0.02), material)


## Glazed double leaves down to the floor, `count` side by side.
static func garden_door(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, count: int, look: Dictionary, bay: Dictionary) -> void:
	var kit := _kit()
	var family: StringName = look["family"]
	var modern: bool = family in [&"urban", &"contemporary", &"industrial"]
	var deep: float = kit.REVEAL.get(family, 0.1)
	var cell: Vector3i = bay["cell"]
	var paint: StringName = look["frame"]
	kit.reveal(sink, frame, hole, deep, bay["wall"] if modern else look["trim"])
	posts(sink, frame, hole, count, deep, paint)
	for i in count:
		var part := unit(hole, count, i)
		var leaves := 2 if part.size.x > 1.0 else 1
		var wide := part.size.x / leaves
		for k in leaves:
			var leaf := Rect2(part.position.x + wide * k + 0.012, 0.03, wide - 0.024, part.size.y - 0.03)
			kit.sash(sink, frame, leaf, deep, paint, &"sky_glazing" if modern else &"glazing", [1, 1 if modern else 3], 0.09)
			kit.strip(sink, frame, leaf.get_center().x, 0.17, leaf.size.x, 0.28, -deep + 0.055, paint)
			var hand := leaf.position.x + (0.05 if k == 1 else leaf.size.x - 0.05)
			sink.box(frame, Vector3(hand, 1.02, -deep + 0.09), Vector3(0.03, 0.18, 0.06), &"bronze")
	if modern:
		for side: float in [hole.position.x - 0.02, hole.end.x + 0.02]:
			sink.box(frame, Vector3(side, hole.size.y * 0.5, 0.02), Vector3(0.05, hole.size.y, 0.06), paint)
		sink.box(frame, Vector3(hole.get_center().x, hole.end.y + 0.02, 0.02), Vector3(hole.size.x + 0.09, 0.05, 0.06), paint)
	else:
		kit.add_casing(sink, frame, Rect2(hole.position + Vector2(0, 0.1), hole.size - Vector2(0, 0.1)), look["trim"], family, false)
	_sill(plan, sink, frame, hole, cell, bay["dir"], look["foundation"], look["trim"] if not modern else paint, modern)


## A step on the ground; a low rail upstairs when nothing is left outside to stand on.
static func _sill(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, cell: Vector3i, dir: int, stone: StringName, rail: StringName, modern: bool) -> void:
	var u := hole.get_center().x
	if cell.y == 0:
		sink.box(frame, Vector3(u, 0.0, 0.26), Vector3(hole.size.x + 0.3, 0.16, 0.52), stone)
	elif not Sets.can_step_out(plan, Vector4i(cell.x, cell.y, cell.z, dir)):
		_kit().add_rail(sink, frame, hole.position.x - 0.04, hole.end.x + 0.04, 0.04, 1.0, 0.07, rail, 0 if modern else 1)


## The same for a part in an old look, which draws on the closed wall.
static func plain_garden_door(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, count: int, cell: Vector3i, dir: int, trim: StringName) -> void:
	for i in count:
		var part := unit(hole, count, i)
		sink.face(frame, part.position.x, part.end.x, 0.0, part.size.y, 0.025, &"glazing")
		for x: float in [part.position.x, part.get_center().x, part.end.x]:
			sink.box(frame, Vector3(x, part.size.y * 0.5, 0.05), Vector3(0.09, part.size.y, 0.09), trim)
		for y: float in [0.14, part.size.y * 0.55, part.size.y]:
			sink.box(frame, Vector3(part.get_center().x, y, 0.045), Vector3(part.size.x, 0.09 if y > 0.2 else 0.28, 0.07), trim)
	_sill(plan, sink, frame, hole, cell, dir, &"stone", trim, false)


## What leads up from the path: from `z` on, in front of a landing whose top is `top`.
static func approach(sink: RefCounted, frame: Transform3D, u: float, wide: float, z: float, top: float, way: Dictionary, material: StringName, rail: StringName) -> void:
	var rise := float(way["rise_m"])
	if way["access"] == &"level" or rise <= 0.0:
		return
	var foot := -rise
	# The landing stands on the lower ground too.
	sink.box(frame, Vector3(u, foot * 0.5 - 0.05, z * 0.5), Vector3(wide, rise + 0.1, z), material)
	var high := top + rise
	var reach := 0.0
	if way["access"] == &"ramp":
		reach = high * Links.RAMP_SLOPE
		var tilt := atan2(high, reach)
		var slab := frame * Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(u, (top + foot) * 0.5, z + reach * 0.5))
		sink.box(slab, Vector3(0, -0.06, 0), Vector3(wide, 0.12, reach / cos(tilt)), material, true)
		for side: float in [-0.5, 0.5]:
			sink.tri(frame * Vector3(u + wide * side, foot, z), frame * Vector3(u + wide * side, top - 0.02, z),
				frame * Vector3(u + wide * side, foot, z + reach), frame.basis.x * side, material)
	else:
		var count := maxi(1, ceili(high / Links.RISER - 0.01))
		for i in count - 1:
			var tread := top - high * (i + 1) / count
			sink.box(frame, Vector3(u, (tread + foot) * 0.5 - 0.05, z + Links.TREAD * (i + 0.5)),
				Vector3(wide, tread - foot + 0.1, Links.TREAD), material)
		reach = Links.TREAD * (count - 1)
	if high < 0.6:
		return
	# A handrail on both sides of anything higher than a few steps.
	for side: float in [-0.5, 0.5]:
		var x := u + (wide - 0.1) * side
		var from := Vector3(x, top + 0.92, z)
		var to := Vector3(x, foot + 0.92, z + reach)
		BlockMeshBuilder.add_board(sink, frame * from, frame * to, 0.07, rail)
		for t: float in [0.0, 0.5, 1.0]:
			var post := from.lerp(to, t)
			sink.box(frame, Vector3(x, post.y - 0.48, post.z), Vector3(0.07, 0.96, 0.07), rail, true)
