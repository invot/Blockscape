extends RefCounted
## Build mode BM2.2: draws the parts of a block building that wear one of the ten
## families. BlockMeshBuilder walks the plan and hands them over; parts in an old style
## stay with it, unchanged.
##
## A wall frame is +X along the wall, +Y up, +Z out, with its origin at the foot of the
## bay's left end. Everything is flat boxes and quads in metres; the materials carry
## the brick, siding and tile.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Entrances := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledEntrances.gd")
const Openings := preload("res://systems/building_editor/build_mode/bm6_1_b/OpeningMesher.gd")
const PARAPET := 0.75
## How deep glass sits in the wall.
const REVEAL := {&"brick": 0.17, &"civic": 0.24, &"contemporary": 0.24, &"urban": 0.2, &"commercial": 0.18, &"industrial": 0.16}
## Upright and level bars of a window: [columns, rows] for one about a metre wide.
const BARS := {
	&"cottage": [2, 3], &"suburban": [2, 2], &"craftsman": [1, 1], &"victorian": [1, 2], &"brick": [3, 4],
	&"contemporary": [1, 1], &"urban": [1, 1], &"commercial": [1, 1], &"industrial": [4, 4], &"civic": [2, 4],
}
const ROUND_STEPS := 8


# --- walls --------------------------------------------------------------------


static func cell_walls(plan: BlockPlan, sink: RefCounted, origin: Vector2, cell: Vector3i, door: Vector4i) -> void:
	var mass := plan.mass_of(cell)
	var look := plan.look_of(mass)
	var height := plan.level_height(cell.y)
	var number: int = sink.book.number_of(look) if sink.book != null else 0
	for dir in 4:
		if not plan.shows_wall(cell, dir):
			continue
		var frame := BlockMeshBuilder.wall_frame(plan, origin, cell, dir)
		var width := BlockMeshBuilder.face_width(plan, cell, dir)
		var detail := plan.detail_at(cell, dir, door)
		var opening := plan.opening_at(cell, dir, detail)
		var wall := plan.wall_material_of(cell, dir)
		if sink.recording:
			sink.mark(&"wall", BlockMeshBuilder.owner_of(mass), frame, wall)
		var bay := {"cell": cell, "dir": dir, "width": width, "height": height, "wall": wall, "detail": detail,
			"left": run_continues(plan, cell, dir, -1), "right": run_continues(plan, cell, dir, 1),
			"accent": _own(plan, cell, dir, &"accent", look["accent"])}
		var joined := plan.set_at(cell, dir)
		var free := plan.free_at(cell, dir)
		if not free.is_empty():
			free_bay(plan, sink, frame, free, look, bay)
			_bands(plan, sink, frame, look, bay)
			_corner(plan, sink, frame, look, bay)
			continue
		var key := []
		if number != 0 and joined.is_empty() and not detail in [&"door", &"garden_door", &"shop"]:
			# Everything the rest of this bay reads.
			key = [&"bay", frame.origin, dir, cell.y, width, height, detail, opening, wall, number, bay["left"], bay["right"], bay["accent"],
				plan.has(cell + Vector3i.UP), plan.exposed(cell, (dir + 1) % 4), plan.stood_on(cell, dir).is_empty(), plan.roll_inputs(cell, dir)]
			if sink.book.take(sink, key):
				continue
		if not joined.is_empty():
			if detail == &"garden_door":
				var cut := Openings.Sets.slice(joined, width)
				bay["gap"] = Vector2(cut.position.x, cut.end.x)
			Openings.joined_bay(plan, sink, frame, joined, look, bay)
		elif opening.is_empty():
			sink.face(frame, 0.0, width, 0.0, height, 0.0, wall)
			if detail == &"blank" and look["family"] == &"industrial" and cell.y == 0 and width > 1.4:
				add_vent(sink, frame, width * 0.5, height * 0.55, 0.9, 0.7, look["frame"])
		else:
			var u: float = opening.get("at", width * 0.5)
			var hole := Rect2(u - float(opening["width"]) * 0.5, opening["sill"], opening["width"], opening["height"])
			_pierced(sink, frame, width, height, hole, wall)
			if detail == &"garden_door" or (detail == &"door" and opening.has("at")):
				bay["gap"] = Vector2(hole.position.x, hole.end.x)
			match detail:
				&"garden_door":
					Openings.garden_door(plan, sink, frame, hole, 1, look, bay)
				&"door":
					Entrances.door(plan, sink, frame, hole, look, bay, door)
				&"shop":
					Entrances.shop(plan, sink, frame, hole, look, bay)
				&"balcony":
					_balcony(plan, sink, frame, hole, look, bay)
				&"round":
					_round(sink, frame, hole, look, wall)
				_:
					_window(plan, sink, frame, hole, look, bay, detail == &"arch")
		_bands(plan, sink, frame, look, bay)
		_corner(plan, sink, frame, look, bay)
		if not key.is_empty():
			sink.book.done(sink, key)


## A bay with the player's own openings: the wall round every hole, then the joinery of
## those whose middle is here (it may reach over the neighbouring bays).
static func free_bay(plan: BlockPlan, sink: RefCounted, frame: Transform3D, holes: Array, look: Dictionary, bay: Dictionary) -> void:
	var width: float = bay["width"]
	var cuts: Array[Rect2] = []
	for hole: Dictionary in holes:
		cuts.append(hole["rect"])
	wall_round(sink, frame, width, bay["height"], cuts, bay["wall"])
	for hole: Dictionary in holes:
		var rect: Rect2 = hole["rect"]
		if BlockPlan.Free.is_door(rect):
			# Each bay leaves its own part of the plinth open.
			bay["gap"] = Vector2(clampf(rect.position.x, 0.0, width), clampf(rect.end.x, 0.0, width))
		if not hole["mine"]:
			continue
		var deep: float = REVEAL.get(look["family"], 0.1)
		reveal(sink, frame, rect, deep, look["trim"])
		if BlockPlan.Free.is_door(rect):
			var leaves := 2 if rect.size.x > 1.4 else 1
			for i in leaves:
				var leaf := rect.size.x / leaves
				var x := rect.position.x + leaf * (i + 0.5)
				sink.box(frame, Vector3(x, rect.size.y * 0.5, -deep * 0.6), Vector3(leaf - 0.03, rect.size.y - 0.02, 0.06), bay["accent"])
				sink.box(frame, Vector3(x + leaf * (0.3 if i == 0 else -0.3), 1.05, -deep * 0.6 + 0.05), Vector3(0.06, 0.06, 0.05), look["frame"])
		else:
			sash(sink, frame, rect, deep, look["frame"], _glass(look["family"], plan.roll_at(bay["cell"], bay["dir"], &"glass")), _bars(look, rect))
			sink.box(frame, Vector3(rect.get_center().x, rect.position.y - 0.05, 0.06), Vector3(rect.size.x + 0.2, 0.1, 0.16), look["trim"])
		add_casing(sink, frame, rect, look["trim"], look["family"], false)


## The face of one bay with any number of holes, in columns between their edges.
static func wall_round(sink: RefCounted, frame: Transform3D, width: float, height: float, holes: Array[Rect2], wall: StringName) -> void:
	var edges: Array[float] = [0.0, width]
	for hole in holes:
		for x: float in [hole.position.x, hole.end.x]:
			if x > 0.001 and x < width - 0.001:
				edges.append(x)
	edges.sort()
	for i in edges.size() - 1:
		var from := edges[i]
		var to := edges[i + 1]
		if to - from < 0.001:
			continue
		var over: Array[Rect2] = []
		for hole in holes:
			if hole.position.x < to - 0.001 and hole.end.x > from + 0.001:
				over.append(hole)
		over.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y)
		var y := 0.0
		for hole in over:
			if hole.position.y > y + 0.001:
				sink.face(frame, from, to, y, hole.position.y, 0.0, wall)
			y = maxf(y, hole.end.y)
		if height > y + 0.001:
			sink.face(frame, from, to, y, height, 0.0, wall)


static func _own(plan: BlockPlan, cell: Vector3i, dir: int, field: StringName, fallback: StringName) -> StringName:
	var row: Dictionary = plan.placed_at(cell, dir).get(String(field), {})
	return fallback if row.is_empty() or row.get("state") == BuildDetail.OFF else StringName(str(row["value"]))


## True when the wall runs on past this bay: `side` -1 is its left end in the frame.
static func run_continues(plan: BlockPlan, cell: Vector3i, dir: int, side: int) -> bool:
	var next := beside(cell, dir, side)
	return plan.has(next) and plan.shows_wall(next, dir)


## The next bay along a wall, to the frame's left (-1) or right (1).
static func beside(cell: Vector3i, dir: int, side: int) -> Vector3i:
	match dir:
		0:
			return cell + Vector3i(side, 0, 0)
		1:
			return cell + Vector3i(0, 0, side)
		2:
			return cell - Vector3i(side, 0, 0)
	return cell - Vector3i(0, 0, side)


## The wall around one opening.
static func _pierced(sink: RefCounted, frame: Transform3D, width: float, height: float, hole: Rect2, wall: StringName) -> void:
	sink.face(frame, 0.0, hole.position.x, 0.0, height, 0.0, wall)
	sink.face(frame, hole.end.x, width, 0.0, height, 0.0, wall)
	if hole.position.y > 0.01:
		sink.face(frame, hole.position.x, hole.end.x, 0.0, hole.position.y, 0.0, wall)
	sink.face(frame, hole.position.x, hole.end.x, hole.end.y, height, 0.0, wall)


## The four sides of a hole, `deep` into the wall.
static func reveal(sink: RefCounted, frame: Transform3D, hole: Rect2, deep: float, material: StringName) -> void:
	var a := hole.position
	var b := hole.end
	var x := frame.basis.x
	var y := frame.basis.y
	sink.quad(frame * Vector3(a.x, a.y, 0), frame * Vector3(a.x, b.y, 0), frame * Vector3(a.x, b.y, -deep), frame * Vector3(a.x, a.y, -deep), x, material)
	sink.quad(frame * Vector3(b.x, a.y, 0), frame * Vector3(b.x, b.y, 0), frame * Vector3(b.x, b.y, -deep), frame * Vector3(b.x, a.y, -deep), -x, material)
	sink.quad(frame * Vector3(a.x, b.y, 0), frame * Vector3(b.x, b.y, 0), frame * Vector3(b.x, b.y, -deep), frame * Vector3(a.x, b.y, -deep), -y, material)
	sink.quad(frame * Vector3(a.x, a.y, 0), frame * Vector3(b.x, a.y, 0), frame * Vector3(b.x, a.y, -deep), frame * Vector3(a.x, a.y, -deep), y, material)


## A bar seen from the front only: glazing bars and sash edges inside a reveal.
static func strip(sink: RefCounted, frame: Transform3D, u: float, y: float, w: float, h: float, z: float, material: StringName) -> void:
	sink.face(frame, u - w * 0.5, u + w * 0.5, y - h * 0.5, y + h * 0.5, z, material)


## Glass and sash inside a hole that is already cut. `bars` is [columns, rows].
static func sash(sink: RefCounted, frame: Transform3D, hole: Rect2, deep: float, frame_material: StringName,
		glass: StringName, bars: Array, edge: float = 0.07) -> void:
	var z := -deep
	var mid := hole.get_center()
	sink.face(frame, hole.position.x, hole.end.x, hole.position.y, hole.end.y, z, glass)
	var near := z + 0.05
	strip(sink, frame, hole.position.x + edge * 0.5, mid.y, edge, hole.size.y, near, frame_material)
	strip(sink, frame, hole.end.x - edge * 0.5, mid.y, edge, hole.size.y, near, frame_material)
	strip(sink, frame, mid.x, hole.position.y + edge * 0.5, hole.size.x, edge, near, frame_material)
	strip(sink, frame, mid.x, hole.end.y - edge * 0.5, hole.size.x, edge, near, frame_material)
	for i in range(1, int(bars[0])):
		strip(sink, frame, hole.position.x + hole.size.x * i / float(bars[0]), mid.y, 0.045, hole.size.y, near - 0.01, frame_material)
	for i in range(1, int(bars[1])):
		strip(sink, frame, mid.x, hole.position.y + hole.size.y * i / float(bars[1]), hole.size.x, 0.045, near - 0.01, frame_material)


static func _bars(look: Dictionary, hole: Rect2) -> Array:
	var base: Array = BARS[look["family"]]
	var columns: int = base[0]
	var rows: int = base[1]
	match StringName(look["family"]):
		&"craftsman", &"commercial":
			columns = maxi(1, roundi(hole.size.x / 0.72))
		&"contemporary", &"urban":
			columns = maxi(1, roundi(hole.size.x / 1.1))
		_:
			columns = maxi(1, roundi(columns * clampf(hole.size.x / 1.1, 0.5, 2.2)))
			rows = maxi(1, roundi(rows * clampf(hole.size.y / 1.6, 0.5, 1.6)))
	return [columns, rows]


static func _window(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, look: Dictionary, bay: Dictionary, arched: bool, count: int = 1) -> void:
	var family: StringName = look["family"]
	var trim: StringName = look["trim"]
	var cell: Vector3i = bay["cell"]
	var full: bool = look["extras"] == &"full"
	var deep: float = REVEAL.get(family, 0.1)
	var stone: bool = family in [&"brick", &"civic", &"commercial", &"industrial"]
	reveal(sink, frame, hole, deep, bay["wall"] if stone or family == &"contemporary" else trim)
	var roll := plan.roll_at(cell, bay["dir"], &"glass")
	var glass := _glass(family, roll)
	for i in count:
		var pane := Openings.unit(hole, count, i) if count > 1 else hole
		sash(sink, frame, pane, deep, look["frame"], glass, _bars(look, pane))
	if count > 1:
		Openings.posts(sink, frame, hole, count, deep, look["frame"])
	var u := hole.get_center().x
	var w := hole.size.x
	var top := hole.end.y
	_curtain(sink, frame, hole, deep, family, roll)
	if arched:
		_arch_head(sink, frame, hole, deep, look, bay["wall"])
	match family:
		&"cottage", &"suburban", &"victorian", &"craftsman":
			add_casing(sink, frame, hole, trim, family, arched)
		&"brick":
			if not arched:
				# A flat arch of gauged brick with a keystone.
				sink.box(frame, Vector3(u, top + 0.13, 0.02), Vector3(w + 0.3, 0.26, 0.05), look["foundation"])
				sink.box(frame, Vector3(u, top + 0.15, 0.045), Vector3(0.17, 0.32, 0.1), trim)
			sink.box(frame, Vector3(u, hole.position.y - 0.06, 0.06), Vector3(w + 0.26, 0.12, 0.16), look["foundation"])
		&"civic":
			for side: float in [-1.0, 1.0]:
				sink.box(frame, Vector3(u + side * (w * 0.5 + 0.1), hole.get_center().y, 0.04), Vector3(0.2, hole.size.y, 0.09), trim)
			sink.box(frame, Vector3(u, hole.position.y - 0.08, 0.07), Vector3(w + 0.5, 0.16, 0.18), trim)
			if not arched:
				sink.box(frame, Vector3(u, top + 0.11, 0.05), Vector3(w + 0.4, 0.22, 0.11), trim)
				sink.box(frame, Vector3(u, top + 0.27, 0.11), Vector3(w + 0.62, 0.1, 0.24), trim)
		&"commercial":
			if not arched:
				sink.box(frame, Vector3(u, top + 0.12, 0.03), Vector3(w + 0.24, 0.24, 0.07), trim)
			sink.box(frame, Vector3(u, hole.position.y - 0.07, 0.06), Vector3(w + 0.24, 0.14, 0.15), trim)
		&"industrial":
			sink.box(frame, Vector3(u, top + 0.1, 0.03), Vector3(w + 0.3, 0.2, 0.08), look["foundation"])
			sink.box(frame, Vector3(u, hole.position.y - 0.05, 0.05), Vector3(w + 0.2, 0.1, 0.14), look["foundation"])
		&"urban", &"contemporary":
			for side: float in [-1.0, 1.0]:
				sink.box(frame, Vector3(u + side * (w * 0.5 + 0.02), hole.get_center().y, 0.02), Vector3(0.05, hole.size.y + 0.05, 0.06), look["frame"])
			for y: float in [hole.position.y, top]:
				sink.box(frame, Vector3(u, y, 0.03), Vector3(w + 0.09, 0.05, 0.08), look["frame"])
	if not full:
		return
	var slotted: bool = look.get("slotted", false) # DetailRules decides about the small things.
	if (family == &"cottage" or (family == &"suburban" and bay["dir"] == 0)) and not arched and not slotted:
		_shutters(sink, frame, hole, bay)
	if family == &"cottage" and not slotted and int(cell.y) < 3 and plan.roll_at(cell, bay["dir"], &"box") % 3 == 0:
		BlockMeshBuilder.add_flower_box(sink, frame, u, hole.position.y - 0.2, w, roll)
	elif family == &"urban" and hole.position.y < 0.7:
		add_rail(sink, frame, hole.position.x, hole.end.x, hole.position.y, 0.62, 0.05, look["frame"], 0)


static func _glass(family: StringName, roll: int) -> StringName:
	if family == &"contemporary" or family == &"urban":
		return &"sky_glazing" if roll % 3 != 0 else &"glazing"
	if family == &"industrial":
		return &"glazing" if roll % 4 != 0 else &"sky_glazing"
	return &"glazing"


## Curtains or a half-drawn blind behind the glass bring a front to life.
static func _curtain(sink: RefCounted, frame: Transform3D, hole: Rect2, deep: float, family: StringName, roll: int) -> void:
	if family in [&"industrial", &"civic"]:
		return
	var z := -deep + 0.012
	var pick := (roll >> 4) % 6
	if pick == 0:
		sink.face(frame, hole.position.x, hole.end.x, hole.end.y - hole.size.y * (0.25 + 0.1 * ((roll >> 8) % 3)), hole.end.y, z, &"porcelain")
	elif pick < 4 and not family in [&"contemporary", &"urban", &"commercial"]:
		var part := hole.size.x * 0.2
		sink.face(frame, hole.position.x, hole.position.x + part, hole.position.y, hole.end.y, z, &"porcelain")
		sink.face(frame, hole.end.x - part, hole.end.x, hole.position.y, hole.end.y, z, &"porcelain")


## Painted boards around a window, with a head and a sill.
static func add_casing(sink: RefCounted, frame: Transform3D, hole: Rect2, trim: StringName, family: StringName, arched: bool) -> void:
	var u := hole.get_center().x
	var w := hole.size.x
	var board := 0.1 if family == &"cottage" else 0.13
	for side: float in [-1.0, 1.0]:
		sink.box(frame, Vector3(u + side * (w + board) * 0.5, hole.get_center().y, 0.025), Vector3(board, hole.size.y, 0.05), trim)
	sink.box(frame, Vector3(u, hole.position.y - 0.05, 0.06), Vector3(w + board * 2.0 + 0.12, 0.09, 0.14), trim)
	if arched:
		return
	match family:
		&"victorian":
			# A hood mould on two little corbels.
			sink.box(frame, Vector3(u, hole.end.y + 0.09, 0.03), Vector3(w + board * 2.0, 0.18, 0.06), trim)
			sink.box(frame, Vector3(u, hole.end.y + 0.23, 0.09), Vector3(w + board * 2.0 + 0.16, 0.1, 0.2), trim)
			sink.box(frame, Vector3(u, hole.end.y + 0.31, 0.06), Vector3(w * 0.5, 0.08, 0.13), trim)
		&"craftsman":
			# The head board runs past the jambs.
			sink.box(frame, Vector3(u, hole.end.y + 0.1, 0.035), Vector3(w + board * 2.0 + 0.2, 0.2, 0.07), trim)
			sink.box(frame, Vector3(u, hole.end.y + 0.22, 0.05), Vector3(w + board * 2.0 + 0.3, 0.05, 0.12), trim)
		_:
			sink.box(frame, Vector3(u, hole.end.y + 0.06, 0.03), Vector3(w + board * 2.0 + 0.06, 0.12, 0.07), trim)


## Fills the corners above a round or segmental arch and lays a ring of stones on it.
static func _arch_head(sink: RefCounted, frame: Transform3D, hole: Rect2, deep: float, look: Dictionary, wall: StringName) -> void:
	var half := hole.size.x * 0.5
	var rise := minf(half, hole.size.y * 0.32)
	var spring := hole.end.y - rise
	var u := hole.get_center().x
	var ring := 0.16
	var stone: StringName = look["trim"] if look["family"] != &"industrial" else look["foundation"]
	var normal := frame.basis.z
	for i in ROUND_STEPS:
		var a := PI * (1.0 - float(i) / ROUND_STEPS)
		var b := PI * (1.0 - float(i + 1) / ROUND_STEPS)
		var p := Vector2(u + cos(a) * half, spring + sin(a) * rise)
		var q := Vector2(u + cos(b) * half, spring + sin(b) * rise)
		sink.quad(frame * Vector3(p.x, p.y, 0), frame * Vector3(q.x, q.y, 0), frame * Vector3(q.x, hole.end.y, 0),
			frame * Vector3(p.x, hole.end.y, 0), normal, wall)
		sink.quad(frame * Vector3(p.x, p.y, 0), frame * Vector3(q.x, q.y, 0), frame * Vector3(q.x, q.y, -deep),
			frame * Vector3(p.x, p.y, -deep), -frame.basis.y, stone)
		var po := Vector2(u + cos(a) * (half + ring), spring + sin(a) * (rise + ring))
		var qo := Vector2(u + cos(b) * (half + ring), spring + sin(b) * (rise + ring))
		sink.quad(frame * Vector3(p.x, p.y, 0.05), frame * Vector3(q.x, q.y, 0.05), frame * Vector3(qo.x, qo.y, 0.05),
			frame * Vector3(po.x, po.y, 0.05), normal, stone)
		sink.quad(frame * Vector3(po.x, po.y, 0.0), frame * Vector3(qo.x, qo.y, 0.0), frame * Vector3(qo.x, qo.y, 0.05),
			frame * Vector3(po.x, po.y, 0.05), frame.basis * Vector3(cos((a + b) * 0.5), sin((a + b) * 0.5), 0), stone)
	sink.box(frame, Vector3(u, hole.end.y + ring * 0.4, 0.05), Vector3(0.17, 0.32, 0.12), stone)


static func _round(sink: RefCounted, frame: Transform3D, hole: Rect2, look: Dictionary, wall: StringName) -> void:
	# The square hole is closed again: a porthole is a ring on the wall.
	sink.face(frame, hole.position.x, hole.end.x, hole.position.y, hole.end.y, 0.0, wall)
	porthole(sink, frame, hole.get_center(), hole.size.x * 0.5, look["trim"], look["frame"])


static func porthole(sink: RefCounted, frame: Transform3D, at: Vector2, radius: float, ring: StringName, bar: StringName) -> void:
	BlockMeshBuilder.add_fan(sink, frame, at.x, at.y, radius, &"glazing", ring)
	var flip := frame * Transform3D(Basis.from_scale(Vector3(1, -1, 1)), Vector3(0, at.y * 2.0, 0))
	BlockMeshBuilder.add_fan(sink, flip, at.x, at.y, radius, &"glazing", ring)
	strip(sink, frame, at.x, at.y, 0.045, radius * 2.0, 0.035, bar)
	strip(sink, frame, at.x, at.y, radius * 2.0, 0.045, 0.036, bar)


static func _shutters(sink: RefCounted, frame: Transform3D, hole: Rect2, bay: Dictionary) -> void:
	var room := minf(hole.position.x, float(bay["width"]) - hole.end.x) - 0.12
	if room < 0.24:
		return
	var leaf := minf(minf(0.42, hole.size.x * 0.5), room - 0.02)
	for side: float in [-1.0, 1.0]:
		var at := hole.get_center().x + side * (hole.size.x * 0.5 + 0.11 + leaf * 0.5)
		sink.box(frame, Vector3(at, hole.get_center().y, 0.05), Vector3(leaf, hole.size.y + 0.04, 0.07), bay["accent"])
		for half in 2:
			strip(sink, frame, at, hole.position.y + hole.size.y * (0.27 + 0.46 * half), leaf - 0.1, hole.size.y * 0.36, 0.089, bay["accent"])
			sink.box(frame, Vector3(at, hole.position.y + hole.size.y * (0.27 + 0.46 * half), 0.09), Vector3(leaf - 0.14, hole.size.y * 0.32, 0.02), bay["accent"])


static func _balcony(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, look: Dictionary, bay: Dictionary) -> void:
	var family: StringName = look["family"]
	var modern: bool = family in [&"urban", &"contemporary", &"industrial"]
	var deep: float = REVEAL.get(family, 0.1)
	reveal(sink, frame, hole, deep, bay["wall"] if modern else look["trim"])
	sash(sink, frame, hole, deep, look["frame"], _glass(family, plan.roll_at(bay["cell"], bay["dir"], &"glass")), [2, 1])
	var width: float = bay["width"]
	var u := width * 0.5
	var span := width - (0.3 if modern else 0.4)
	var reach := 1.1 if modern else 0.85
	if not modern:
		add_casing(sink, frame, Rect2(hole.position + Vector2(0, 0.1), hole.size - Vector2(0, 0.1)), look["trim"], family, false)
	if not plan.stood_on(bay["cell"], bay["dir"]).is_empty():
		return # The player's own balcony stands here.
	sink.box(frame, Vector3(u, -0.04, reach * 0.5), Vector3(span, 0.16, reach), look["trim"], true)
	if not modern:
		for side: float in [-1.0, 1.0]:
			sink.box(frame, Vector3(u + side * (span * 0.5 - 0.16), -0.27, 0.16), Vector3(0.12, 0.32, 0.32), look["trim"])
	_guard(sink, frame, u - span * 0.5, u + span * 0.5, 0.04, reach, look, modern)
	if look["extras"] == &"full" and not look.get("slotted", false) and plan.roll_at(bay["cell"], bay["dir"], &"pot") % 2 == 0:
		var pot := u + span * 0.5 - 0.32
		sink.box(frame, Vector3(pot, 0.22, reach - 0.35), Vector3(0.28, 0.34, 0.28), &"terracotta")
		sink.blob(frame * Vector3(pot, 0.56, reach - 0.35), Vector3(0.24, 0.28, 0.24), &"leaf")


## Rail around the three open sides of a balcony or deck.
static func _guard(sink: RefCounted, frame: Transform3D, u0: float, u1: float, y: float, reach: float, look: Dictionary, modern: bool) -> void:
	var rail: StringName = look["frame"] if modern else look["trim"]
	add_rail(sink, frame, u0, u1, y, 1.0, reach - 0.05, rail, 0 if modern else 1)
	for u: float in [u0, u1]:
		var side := Transform3D(Basis(frame.basis.z, frame.basis.y, -frame.basis.x), frame * Vector3(u, 0, 0))
		add_rail(sink, side, 0.0, reach - 0.05, y, 1.0, 0.0, rail, 0 if modern else 1)


## A handrail from u0 to u1. `kind` 0 has slim uprights, 1 square balusters.
static func add_rail(sink: RefCounted, frame: Transform3D, u0: float, u1: float, y: float, tall: float, z: float, material: StringName, kind: int) -> void:
	var span := u1 - u0
	if span < 0.1:
		return
	sink.box(frame, Vector3((u0 + u1) * 0.5, y + tall, z), Vector3(span, 0.06, 0.06), material, true)
	sink.box(frame, Vector3((u0 + u1) * 0.5, y + 0.09, z), Vector3(span, 0.045, 0.045), material, true)
	var count := maxi(1, roundi(span / (0.16 if kind == 0 else 0.2)))
	var thick := 0.022 if kind == 0 else 0.05
	for i in count + 1:
		var at := u0 + span * i / count
		sink.face(frame, at - thick * 0.5, at + thick * 0.5, y + 0.08, y + tall, z + thick * 0.5, material)
		sink.quad(frame * Vector3(at - thick * 0.5, y + 0.08, z - thick * 0.5), frame * Vector3(at + thick * 0.5, y + 0.08, z - thick * 0.5),
			frame * Vector3(at + thick * 0.5, y + tall, z - thick * 0.5), frame * Vector3(at - thick * 0.5, y + tall, z - thick * 0.5), -frame.basis.z, material)


static func add_vent(sink: RefCounted, frame: Transform3D, u: float, y: float, w: float, h: float, material: StringName) -> void:
	sink.box(frame, Vector3(u, y, 0.03), Vector3(w, h, 0.06), material)
	for i in 4:
		sink.box(frame, Vector3(u, y - h * 0.5 + h * (i + 0.5) / 4.0, 0.075), Vector3(w - 0.1, 0.05, 0.04), &"bm_corrugated_grey")


# --- foundation, bands and corners --------------------------------------------


static func _bands(plan: BlockPlan, sink: RefCounted, frame: Transform3D, look: Dictionary, bay: Dictionary) -> void:
	var family: StringName = look["family"]
	var cell: Vector3i = bay["cell"]
	var width: float = bay["width"]
	var height: float = bay["height"]
	var trim: StringName = look["trim"]
	var shape := Styles.form(family)
	if cell.y == 0 and not bay["detail"] in [&"door", &"garden_door", &"shop"]:
		var plinth: float = shape["plinth"]
		_band(sink, frame, bay, -0.35, plinth, 0.08, look["foundation"])
		if family in [&"civic", &"brick", &"craftsman", &"victorian"]:
			_band(sink, frame, bay, plinth, plinth + 0.08, 0.12, trim)
	elif cell.y == 0 and bay.has("gap"):
		var gap: Vector2 = bay["gap"]
		var plinth: float = shape["plinth"]
		for piece: Vector2 in [Vector2(0.0, gap.x - 0.14), Vector2(gap.y + 0.14, width)]:
			if piece.y - piece.x > 0.05:
				sink.box(frame, Vector3((piece.x + piece.y) * 0.5, plinth * 0.5 - 0.15, 0.04), Vector3(piece.y - piece.x, plinth + 0.3, 0.08), look["foundation"])
	elif cell.y == 0 and bay["detail"] == &"door":
		var hole := plan.opening_at(cell, bay["dir"], &"door")
		var side := (width - float(hole.get("width", 1.0))) * 0.5 - 0.14
		if side > 0.05:
			var plinth: float = shape["plinth"]
			sink.box(frame, Vector3(side * 0.5, plinth * 0.5 - 0.15, 0.04), Vector3(side, plinth + 0.3, 0.08), look["foundation"])
			sink.box(frame, Vector3(width - side * 0.5, plinth * 0.5 - 0.15, 0.04), Vector3(side, plinth + 0.3, 0.08), look["foundation"])
	var above := plan.has(cell + Vector3i.UP)
	if above and bay["detail"] != &"shop":
		match family:
			&"brick", &"civic", &"victorian", &"commercial":
				_band(sink, frame, bay, height - 0.12, height + 0.08, 0.07, trim)
			&"craftsman":
				if cell.y == 0:
					_band(sink, frame, bay, height - 0.14, height + 0.1, 0.06, trim)
			&"urban":
				_band(sink, frame, bay, height - 0.16, height + 0.12, 0.05, trim)
			&"industrial":
				_band(sink, frame, bay, height - 0.1, height + 0.15, 0.06, look["foundation"])
			&"contemporary":
				_band(sink, frame, bay, height - 0.06, height + 0.02, 0.025, look["frame"])
	if above:
		return
	var level_roof: bool = not look["roof"] in BlockPlan.PITCHED
	match family:
		&"contemporary", &"urban":
			pass
		&"cottage", &"suburban", &"craftsman", &"industrial":
			_band(sink, frame, bay, height - 0.22, height, 0.05, trim)
		_:
			_band(sink, frame, bay, height - 0.36, height - 0.1, 0.06, trim)
			_band(sink, frame, bay, height - 0.1, height + 0.02, 0.2 if level_roof else 0.12, trim)
			if look["extras"] == &"full" or level_roof:
				var count := maxi(1, roundi(width / (0.6 if family == &"victorian" or family == &"commercial" else 0.34)))
				var size := Vector3(0.11, 0.24, 0.15) if family == &"victorian" or family == &"commercial" else Vector3(0.15, 0.11, 0.11)
				for i in count:
					sink.box(frame, Vector3(width * (i + 0.5) / count, height - 0.1 - size.y * 0.5, 0.06 + size.z * 0.5), size, trim)


static func _band(sink: RefCounted, frame: Transform3D, bay: Dictionary, y0: float, y1: float, out: float, material: StringName) -> void:
	# Two walls share each corner: the one to its left fills it.
	var u1 := float(bay["width"]) + (0.0 if bay["right"] else out)
	sink.box(frame, Vector3(u1 * 0.5, (y0 + y1) * 0.5, out * 0.5), Vector3(u1, y1 - y0, out), material)


static func _corner(plan: BlockPlan, sink: RefCounted, frame: Transform3D, look: Dictionary, bay: Dictionary) -> void:
	var family: StringName = look["family"]
	var width: float = bay["width"]
	var height: float = bay["height"]
	var cell: Vector3i = bay["cell"]
	var dir: int = bay["dir"]
	var trim: StringName = look["trim"]
	var plinth: float = Styles.form(family)["plinth"] if cell.y == 0 else 0.0
	# In a wall frame the right end always meets the next side round the building.
	var turns: bool = not bay["right"] and plan.exposed(cell, (dir + 1) % 4)
	if family in [&"industrial", &"civic", &"commercial"] and (cell.y > 0 or not bay["detail"] in [&"shop"]):
		# Piers between the bays carry these fronts.
		var wide := 0.34 if family != &"civic" else 0.42
		var out := 0.12 if family != &"civic" else 0.1
		var material: StringName = trim if family != &"industrial" else look["frame"]
		if family == &"commercial":
			material = bay["wall"]
		if family != &"industrial" or not bay["left"] or not bay["right"]:
			for end in 2:
				if (bay["left"] if end == 0 else bay["right"]):
					continue
				var at := wide * 0.5 if end == 0 else width - wide * 0.5
				sink.box(frame, Vector3(at, (plinth + height) * 0.5, out * 0.5), Vector3(wide, height - plinth, out), material)
		if family == &"civic" and width > 1.9:
			var joined := plan.set_at(cell, dir)
			for end in 2:
				# Joined windows are one opening: no pilaster stands in it.
				var inside: bool = not joined.is_empty() and (int(joined["index"]) > 0 if end == 0 \
					else int(joined["index"]) < (joined["keys"] as Array).size() - 1)
				if (bay["left"] if end == 0 else bay["right"]) and not inside:
					sink.box(frame, Vector3(0.0 if end == 0 else width, (plinth + height) * 0.5, out * 0.4), Vector3(wide * 0.5, height - plinth, out * 0.8), trim)
		return
	if not turns:
		return
	match family:
		&"suburban", &"victorian", &"craftsman":
			sink.box(frame, Vector3(width - 0.05, (plinth + height) * 0.5, -0.05), Vector3(0.2, height - plinth, 0.2), trim, true)
		&"brick":
			if look["extras"] == &"full":
				var stones := maxi(2, roundi((height - plinth) / 0.42))
				var tall := (height - plinth) / stones
				for i in stones:
					var long := 0.46 if i % 2 == 0 else 0.3
					var other := 0.76 - long
					sink.box(frame, Vector3(width - long * 0.5 + 0.03, plinth + tall * (i + 0.5), 0.015), Vector3(long, tall - 0.035, 0.05), look["foundation"])
					var round_side := Transform3D(Basis(-frame.basis.z, frame.basis.y, frame.basis.x), frame * Vector3(width, 0, 0))
					sink.box(round_side, Vector3(other * 0.5, plinth + tall * (i + 0.5), 0.015), Vector3(other, tall - 0.035, 0.05), look["foundation"])
			else:
				sink.box(frame, Vector3(width - 0.12, (plinth + height) * 0.5, -0.09), Vector3(0.3, height - plinth, 0.24), look["foundation"], true)

