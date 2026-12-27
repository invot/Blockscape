extends RefCounted
## The pointer side of hand-placed windows and doors, for BlockBuilder.
##
## Window tool: click a wall to drop one, or drag to draw its size. Any tool that selects:
## drag an opening to move it, its edge dots to size it (down to the floor makes a door)
## and the green dot to repeat it into a row, or up a storey into a grid.

const Free := preload("res://systems/building_editor/blocks/FreeOpenings.gd")
const DOOR_HEIGHT := 2.15
const REACH_PX := 16.0
const REFUSED := "No room for it there."


## Take the press if it is on an opening or one of its handles, or the window tool is armed.
static func press(builder: Control, event: InputEventMouseButton, hit: Dictionary) -> bool:
	var session: RefCounted = builder.session
	var tool: StringName = session.tool
	if tool != &"window" and tool != &"select":
		return false
	var handle := handle_at(builder, event.position)
	if handle != &"":
		var row := Free.find(session.plan, session.selected_opening)
		var on := _wall_of(session.plan, row)
		var start := Free.rect_of(row, on["length"])
		builder._drag = {"mode": &"opening", "op": handle, "id": session.selected_opening, "on": on, "start": start,
			"grab": _on_wall(builder, on, event.position), "press": event.position, "moved": false}
		return true
	if tool == &"window" and hit.get("kind", &"none") == &"block" and session.plan.in_tower(hit["cell"]) and hit["dir"] != 4:
		var place := _tower_place(session.plan, hit)
		var have := Free.tower_row(session.plan, place["sid"], place["storey"], place["facet"])
		var size := Vector2(Free.DEFAULT.x, Free.DEFAULT.y)
		var sill := Free.DEFAULT_SILL
		if float(place["y"]) < 0.55 and place["storey"] == 0:
			size = Vector2(1.0, DOOR_HEIGHT)
			sill = 0.0
		if have.is_empty():
			session.set_tower_opening(place["sid"], place["storey"], place["facet"], size, sill)
		elif event.shift_pressed:
			# The same window in every place round this storey.
			for facet in 8:
				session.set_tower_opening(place["sid"], place["storey"], facet, Vector2(have["value"]["w"], have["value"]["h"]), have["value"]["y"])
		else:
			# A second click steps through the sizes.
			var wide := float(have["value"]["w"])
			var next := 1.4 if wide < 1.2 else (0.6 if wide > 1.2 else 1.0)
			session.set_tower_opening(place["sid"], place["storey"], place["facet"], Vector2(next, have["value"]["h"]), have["value"]["y"])
		return true
	var on := {}
	if hit.get("kind", &"none") == &"block":
		on = Free.wall_at(session.plan, hit["cell"], hit["dir"], hit["point"])
	if on.is_empty():
		if tool == &"window" and hit.get("kind", &"none") == &"block":
			session.say("Windows go on a wall.", &"warning")
			return true
		session.selected_opening = 0
		return false
	var id := _under(session.plan, on, Vector2(on["u"], on["y"]))
	if id != 0:
		session.select_opening(id)
		var start := Free.rect_of(Free.find(session.plan, id), on["length"])
		builder._drag = {"mode": &"opening", "op": &"move", "id": id, "on": on, "start": start,
			"grab": Vector2(on["u"], on["y"]), "press": event.position, "moved": false}
		builder._refresh_ghosts()
		return true
	session.selected_opening = 0
	if tool != &"window":
		return false
	builder._drag = {"mode": &"opening", "op": &"new", "id": 0, "on": on, "grab": Vector2(on["u"], on["y"]),
		"press": event.position, "moved": false}
	builder._refresh_ghosts()
	return true


## Which flat of which tower storey a point of its wall is on.
static func _tower_place(plan: BlockPlan, hit: Dictionary) -> Dictionary:
	var mass := plan.mass_of(hit["cell"])
	var corners := BlockMeshBuilder.tower_corners(BlockMass.area(mass))
	var point := Vector2(hit["point"].x, hit["point"].z)
	var best := 0
	var near := INF
	for facet in 8:
		var away := point.distance_to(Geometry2D.get_closest_point_to_segment(point, corners[facet], corners[(facet + 1) % 8]))
		if away < near:
			near = away
			best = facet
	var level: int = (hit["cell"] as Vector3i).y
	return {"sid": int(mass["id"]), "storey": level - int(mass["base"]), "facet": best, "y": hit["point"].y - plan.level_base(level)}


## Right click with the window tool takes an opening away.
static func erase_at(builder: Control, hit: Dictionary) -> bool:
	var session: RefCounted = builder.session
	if hit.get("kind", &"none") != &"block":
		return false
	if session.plan.in_tower(hit["cell"]):
		var place := _tower_place(session.plan, hit)
		return session.set_tower_opening(place["sid"], place["storey"], place["facet"], Vector2.ZERO, 0.0)
	var on := Free.wall_at(session.plan, hit["cell"], hit["dir"], hit["point"])
	var id := 0 if on.is_empty() else _under(session.plan, on, Vector2(on["u"], on["y"]))
	return id != 0 and session.remove_opening(id)


static func release(builder: Control, drag: Dictionary) -> void:
	var session: RefCounted = builder.session
	var want := _wanted(builder, drag)
	builder._clear_preview()
	if drag["op"] == &"repeat":
		if not (want["copies"] as Array).is_empty():
			session.add_openings(want["copies"])
		return
	if drag["op"] != &"new" and not drag["moved"]:
		return
	if not want["ok"]:
		session.say(REFUSED, &"warning")
	elif drag["op"] == &"new":
		session.add_openings([[want["on"], want["rect"]]])
	else:
		session.set_opening(drag["id"], want["on"], want["rect"])


## What the held drag would make: {ok, on, rect, copies: [[on, rect]]}.
static func _wanted(builder: Control, drag: Dictionary) -> Dictionary:
	var plan: BlockPlan = builder.session.plan
	var op: StringName = drag["op"]
	var on: Dictionary = drag["on"]
	var free_hand: bool = builder._free
	var out := {"ok": false, "on": on, "rect": Rect2(), "copies": []}
	var at := _on_wall(builder, on, builder._mouse)
	if op == &"repeat":
		out["copies"] = _repeats(plan, on, drag["id"], drag["start"], at)
		out["ok"] = true
		out["rect"] = drag["start"]
		return out
	var rect: Rect2
	var skip: int = drag["id"]
	if op == &"new":
		var from: Vector2 = drag["grab"]
		if drag["moved"]:
			rect = Rect2(from, at - from).abs()
		elif from.y < 0.55:
			rect = Rect2(from.x - 0.5, 0.0, 1.0, DOOR_HEIGHT)
		else:
			rect = Rect2(from.x - Free.DEFAULT.x * 0.5, clampf(from.y - Free.DEFAULT.y * 0.5, Free.DEFAULT_SILL - 0.3, Free.DEFAULT_SILL + 0.3),
				Free.DEFAULT.x, Free.DEFAULT.y)
			rect.position.y = Free.DEFAULT_SILL if not free_hand else rect.position.y
	elif op == &"move":
		# Another wall under the pointer takes the opening over.
		var hit: Dictionary = builder._pick_at(builder._mouse)
		if hit.get("kind", &"none") == &"block":
			var other := Free.wall_at(plan, hit["cell"], hit["dir"], hit["point"])
			if not other.is_empty() and (other["sid"] != on["sid"] or other["dir"] != on["dir"] or other["storey"] != on["storey"]):
				on = other
				at = Vector2(other["u"], other["y"])
				var held: Rect2 = drag["start"]
				drag["grab"] = held.get_center()
				drag["on"] = other
				out["on"] = other
		var start: Rect2 = drag["start"]
		rect = Rect2(start.position + at - (drag["grab"] as Vector2), start.size)
		if Free.is_door(start) and rect.position.y >= Free.DOOR_SILL:
			rect.size.y = minf(rect.size.y, Free.DEFAULT.y)
		elif not Free.is_door(start) and rect.position.y < Free.DOOR_SILL:
			rect.size.y = DOOR_HEIGHT
	else:
		rect = drag["start"]
		var end := rect.end
		match op:
			&"l":
				rect.position.x = minf(at.x, end.x - Free.MIN_W)
				rect.size.x = end.x - rect.position.x
			&"r":
				rect.size.x = maxf(at.x - rect.position.x, Free.MIN_W)
			&"t":
				rect.size.y = maxf(at.y - rect.position.y, Free.MIN_H)
			&"b":
				rect.position.y = clampf(at.y, 0.0, end.y - Free.MIN_H)
				rect.size.y = end.y - rect.position.y
	if not free_hand and (op == &"new" or op == &"move"):
		rect = Free.snapped_rect(plan, on, rect, skip)
	rect = Free.tidy(on, rect)
	var blocked := Free.obstacles(plan, on, skip)
	if (op == &"move" or (op == &"new" and not drag["moved"])) and not Free.fits(on, rect, blocked):
		var slid := Free.nearest(on, rect, blocked)
		if slid.has_area():
			rect = slid
	out["rect"] = rect
	out["ok"] = Free.fits(on, rect, blocked)
	return out


## A row along the wall; dragged past the storey, the same row on every storey up to there.
static func _repeats(plan: BlockPlan, on: Dictionary, id: int, proto: Rect2, to: Vector2) -> Array:
	var out: Array = []
	var row_rects: Array[Rect2] = Free.array_to(on, proto, to.x, Free.obstacles(plan, on, id))
	for rect in row_rects:
		out.append([on, rect])
	var levels := int(floorf(to.y / float(on["height"])))
	var columns: Array[Rect2] = [proto]
	columns.append_array(row_rects)
	for i in range(1, absi(levels) + 1):
		var other := Free.wall(plan, on["sid"], on["dir"], int(on["storey"]) + i * signi(levels))
		if other.is_empty():
			break
		var blocked := Free.obstacles(plan, other)
		for rect in columns:
			var up := Free.tidy(other, rect if not Free.is_door(rect) else Rect2(rect.position.x, Free.DEFAULT_SILL, rect.size.x, Free.DEFAULT.y))
			if Free.fits(other, up, blocked):
				out.append([other, up])
	return out


static func preview(builder: Control) -> void:
	var drag: Dictionary = builder._drag
	if not drag["moved"] and drag["op"] != &"new":
		return
	var want := _wanted(builder, drag)
	drag["want"] = want
	var key := "opening:%s:%s:%s:%s" % [want["ok"], want["rect"], want["on"]["dir"], (want["copies"] as Array).size()]
	if key == builder._preview_key:
		return
	builder._preview_key = key
	var session: RefCounted = builder.session
	var trial: BlockPlan = session.opening_trial(drag["op"], drag["id"], want)
	builder._show_trial(trial)


## Outlines and grab dots, after the builder has cleared its overlay.
static func draw(builder: Control) -> void:
	var session: RefCounted = builder.session
	var plan: BlockPlan = session.plan
	if session.tool != &"window" and session.tool != &"select":
		return
	var drag: Dictionary = builder._drag
	if drag.get("mode", &"") == &"opening":
		var want: Dictionary = drag.get("want", {})
		if want.is_empty():
			return
		var color: Color = builder.NEW_LINE if want["ok"] else builder.BAD_LINE
		if drag["op"] == &"repeat":
			for copy: Array in want["copies"]:
				_outline(builder, copy[0], copy[1], color)
		else:
			_outline(builder, want["on"], want["rect"], color)
		return
	if session.tool == &"window" and drag.is_empty():
		var hit: Dictionary = builder._hover
		if hit.get("kind", &"none") == &"block":
			var on := Free.wall_at(plan, hit["cell"], hit["dir"], hit["point"])
			if not on.is_empty() and _under(plan, on, Vector2(on["u"], on["y"])) == 0:
				var fake := {"op": &"new", "id": 0, "on": on, "grab": Vector2(on["u"], on["y"]), "moved": false}
				var want := _wanted(builder, fake)
				_outline(builder, on, want["rect"], builder.NEW_LINE if want["ok"] else builder.BAD_LINE)
	var row := Free.find(plan, session.selected_opening)
	var wall := _wall_of(plan, row)
	if wall.is_empty():
		return
	_outline(builder, wall, Free.rect_of(row, wall["length"]), builder.SELECT_LINE)
	var wide := clampf(builder.distance * 0.014, 0.16, 0.6)
	for handle: Dictionary in _handles(plan, wall, row):
		var color: Color = builder.NEW_LINE if handle["op"] == &"repeat" else builder.SELECT_LINE
		var dot: MeshInstance3D = builder._ghost_box(handle["at"], Vector3.ONE * (wide * (1.4 if handle["op"] == &"repeat" else 1.0)), color)
		dot.mesh = builder._dot
		var material: StandardMaterial3D = builder._ghost_material(color)
		material.no_depth_test = true
		material.render_priority = 2
		dot.material_override = material


static func handle_at(builder: Control, screen: Vector2) -> StringName:
	var session: RefCounted = builder.session
	var row := Free.find(session.plan, session.selected_opening)
	var on := _wall_of(session.plan, row)
	if on.is_empty():
		return &""
	var best := &""
	var near := REACH_PX
	for handle: Dictionary in _handles(session.plan, on, row):
		var at: Vector3 = builder._world(handle["at"])
		if builder.camera.is_position_behind(at):
			continue
		var away: float = (builder.camera.unproject_position(at) / builder._stretch()).distance_to(screen)
		if away < near:
			near = away
			best = handle["op"]
	return best


static func _handles(plan: BlockPlan, on: Dictionary, row: Dictionary) -> Array[Dictionary]:
	var rect := Free.rect_of(row, on["length"])
	var mid := rect.get_center()
	var out: Array[Dictionary] = []
	for pair: Array in [[&"l", Vector2(rect.position.x, mid.y)], [&"r", Vector2(rect.end.x, mid.y)],
			[&"t", Vector2(mid.x, rect.end.y)], [&"b", Vector2(mid.x, rect.position.y)],
			[&"repeat", Vector2(rect.end.x + 0.4, rect.end.y)]]:
		out.append({"op": pair[0], "at": _point(plan, on, pair[1], 0.25)})
	return out


static func _wall_of(plan: BlockPlan, row: Dictionary) -> Dictionary:
	return {} if row.is_empty() else Free.wall(plan, int(row["sid"]), int(row["face"]), int(row["storey"]))


static func _under(plan: BlockPlan, on: Dictionary, at: Vector2) -> int:
	for row in Free.rows(plan):
		if int(row["sid"]) == int(on["sid"]) and int(row["face"]) == int(on["dir"]) and int(row["storey"]) == int(on["storey"]) \
				and Free.rect_of(row, on["length"]).grow(0.08).has_point(at):
			return Free.id_of(row)
	return 0


## The line of a wall across the plan: z on the front and back, x on the sides.
static func _line(on: Dictionary) -> float:
	var frame: Dictionary = on["frame"]
	match int(on["dir"]):
		0:
			return float(frame["z"])
		1:
			return float(frame["x"]) + float(frame["w"])
		2:
			return float(frame["z"]) + float(frame["d"])
	return float(frame["x"])


static func _point(plan: BlockPlan, on: Dictionary, at: Vector2, out: float) -> Vector3:
	var frame: Dictionary = on["frame"]
	var dir := int(on["dir"])
	var way := Vector2(BlockPlan.DIRS[dir])
	var y := plan.level_base(on["level"]) + at.y
	if dir % 2 == 0:
		return Vector3(float(frame["x"]) + at.x, y, _line(on) + way.y * out)
	return Vector3(_line(on) + way.x * out, y, float(frame["z"]) + at.x)


## Where the pointer's ray meets the wall's plane, in wall metres.
static func _on_wall(builder: Control, on: Dictionary, screen: Vector2) -> Vector2:
	var frame: Dictionary = on["frame"]
	var dir := int(on["dir"])
	var way := Vector2(BlockPlan.DIRS[dir])
	var origin := Vector3(0.0, 0.0, _line(on)) if dir % 2 == 0 else Vector3(_line(on), 0.0, 0.0)
	var ray: Array[Vector3] = builder._ray(screen)
	var hit: Variant = Plane(Vector3(way.x, 0.0, way.y), origin).intersects_ray(ray[0], ray[1])
	if hit == null:
		return Vector2(on.get("u", 0.0), on.get("y", 0.0))
	var at: Vector3 = hit
	var u: float = (at.x - float(frame["x"])) if dir % 2 == 0 else (at.z - float(frame["z"]))
	return Vector2(u, at.y - builder.session.plan.level_base(on["level"]))


static func _outline(builder: Control, on: Dictionary, rect: Rect2, color: Color) -> void:
	var plan: BlockPlan = builder.session.plan
	var thick := clampf(builder.distance * 0.0025, 0.025, 0.1)
	var corners := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	for i in 4:
		builder._ghost_line(_point(plan, on, corners[i], 0.2), _point(plan, on, corners[(i + 1) % 4], 0.2), thick, color)
