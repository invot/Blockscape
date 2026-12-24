extends RefCounted
## Build mode BM2.2: front doors, hoods, porches, porticoes and shopfronts of the ten
## families, with the lights that belong to them. Same wall frames as StyledMesher.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const PORCH_DEPTH := 1.55
## How much of an arched entrance the curve takes, from the top.
const ARCH_PART := 1.6


static func _mesher() -> GDScript:
	return load("res://systems/building_editor/build_mode/bm2_2_b/StyledMesher.gd")


static func door(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, look: Dictionary, bay: Dictionary, front: Vector4i) -> void:
	var family: StringName = look["family"]
	var cell: Vector3i = bay["cell"]
	var kit := _mesher()
	var trim: StringName = look["trim"]
	var deep: float = kit.REVEAL.get(family, 0.12)
	var u := hole.get_center().x
	var w := hole.size.x
	var h := hole.size.y
	kit.reveal(sink, frame, hole, deep, trim)
	var arched := plan.entry_at(cell, bay["dir"]) == &"arch"
	# Some of the hole is a light over the door.
	var light := 0.36 if h > 2.25 else 0.0
	if arched:
		light = minf(0.56, h - 1.85)
	var leaf := h - light
	var double := w > 1.35
	if light > 0.0:
		kit.sash(sink, frame, Rect2(hole.position.x, leaf, w, light), deep, look["frame"], &"window_warm", [3 if double else 2, 1], 0.05)
	_leaves(kit, sink, frame, Rect2(hole.position.x, 0.0, w, leaf), deep, look, bay["accent"], double)
	if arched:
		kit._arch_head(sink, frame, Rect2(hole.position.x, h - ARCH_PART, w, ARCH_PART), deep, look, bay["wall"])
		for side: float in [-1.0, 1.0]:
			var tall := h - ARCH_PART * 0.32
			sink.box(frame, Vector3(u + side * (w * 0.5 + 0.08), tall * 0.5, 0.03), Vector3(0.16, tall, 0.06), trim)
	match &"" if arched else family:
		&"":
			pass
		&"contemporary", &"urban", &"industrial":
			for side: float in [-1.0, 1.0]:
				sink.box(frame, Vector3(u + side * (w * 0.5 + 0.03), h * 0.5, 0.02), Vector3(0.06, h, 0.06), look["frame"])
			sink.box(frame, Vector3(u, h + 0.03, 0.02), Vector3(w + 0.12, 0.06, 0.06), look["frame"])
		&"brick", &"civic":
			# Pilasters and an entablature.
			for side: float in [-1.0, 1.0]:
				sink.box(frame, Vector3(u + side * (w * 0.5 + 0.13), h * 0.5, 0.06), Vector3(0.24, h, 0.12), trim)
				sink.box(frame, Vector3(u + side * (w * 0.5 + 0.13), 0.12, 0.08), Vector3(0.3, 0.24, 0.17), trim)
			sink.box(frame, Vector3(u, h + 0.13, 0.07), Vector3(w + 0.54, 0.26, 0.15), trim)
		_:
			for side: float in [-1.0, 1.0]:
				sink.box(frame, Vector3(u + side * (w * 0.5 + 0.08), h * 0.5, 0.03), Vector3(0.16, h, 0.06), trim)
			sink.box(frame, Vector3(u, h + 0.09, 0.04), Vector3(w + 0.34, 0.18, 0.08), trim)
	if not plan.stood_on(cell, bay["dir"]).is_empty():
		# A porch, deck or balcony of the player's own has the floor, the cover and the steps.
		if look["lights"] and not look.get("slotted", false) and cell.y == 0:
			_wall_lamps(sink, frame, u, w, h, look, bay)
		return
	if cell.y > 0:
		# An upper door opens onto a small balcony.
		kit._guard(sink, frame, u - w * 0.5 - 0.35, u + w * 0.5 + 0.35, 0.04, 0.85, look, false)
		sink.box(frame, Vector3(u, -0.04, 0.42), Vector3(w + 0.7, 0.16, 0.85), trim, true)
		return
	var main: bool = Vector4i(cell.x, cell.y, cell.z, bay["dir"]) == front or front.y < 0
	var way := plan.access_at(cell, bay["dir"])
	var made := shape_at(plan, cell, bay, look, u, w, main)
	var kind: StringName = made["kind"]
	var lamps: bool = look["lights"] and not look.get("slotted", false)
	if kind == &"portico":
		_portico(sink, frame, u, made["span"], look, plan.level_height(0), lamps, bay)
		kit.Openings.approach(sink, frame, u, w + 1.2, 2.35, 0.1, way, look["foundation"], trim)
		return
	if kind == &"porch":
		_porch(kit, sink, frame, u, made["span"], look, plan.level_height(0), lamps, bay)
		kit.Openings.approach(sink, frame, u, maxf(1.7, w + 0.3), PORCH_DEPTH if family != &"suburban" else 1.35, 0.16, way, look["foundation"], trim)
		return
	if way["access"] == &"level":
		_steps(sink, frame, u, w, look, 0.0)
	else:
		sink.box(frame, Vector3(u, 0.075, 0.5), Vector3(w + 0.62, 0.15, 1.0), look["foundation"])
		kit.Openings.approach(sink, frame, u, w + 0.62, 1.0, 0.15, way, look["foundation"], trim)
	if kind == &"hood":
		_hood(sink, frame, u, w, h, look, bay)
	elif family == &"commercial":
		BlockMeshBuilder.add_awning(plan, sink, frame, u - w * 0.5 - 0.2, u + w * 0.5 + 0.2, h + 0.62, 0.95)
	if lamps:
		_wall_lamps(sink, frame, u, w, h, look, bay)
	if look["extras"] == &"full" and not look.get("slotted", false) and family in [&"cottage", &"brick", &"suburban", &"victorian", &"craftsman"]:
		_planters(sink, frame, u, w, bay, &"terracotta")


## What stands in front of a door on the ground: {kind: plain, hood, porch or portico, span}.
## `u` and `w` are the middle and width of the door in its bay.
static func shape_at(plan: BlockPlan, cell: Vector3i, bay: Dictionary, look: Dictionary, u: float, w: float, main: bool) -> Dictionary:
	var kind: StringName = look["entrance"] if main else &"hood"
	if kind == &"hood" and plan.entry_at(cell, bay["dir"]) == &"arch":
		kind = &"plain" # The arch is the ornament; a hood would hide it.
	if kind == &"plain":
		return {"kind": kind, "span": Vector2.ZERO}
	var span := Vector2.ZERO
	var under := Vector2(u - w * 0.5 - 0.4, u + w * 0.5 + 0.4)
	if kind == &"porch" or kind == &"portico":
		span = porch_span(plan, cell, bay, look)
		under = span
	if plan.hung_over(cell, bay["dir"], under.x, under.y):
		kind = &"plain" # Its roof would come up through the floor above.
	elif kind != &"hood" and span.y - span.x < 1.9:
		kind = &"hood"
	return {"kind": kind, "span": span}


static func _leaves(kit: GDScript, sink: RefCounted, frame: Transform3D, hole: Rect2, deep: float, look: Dictionary, paint: StringName, double: bool) -> void:
	var family: StringName = look["family"]
	var z := -deep + 0.03
	var count := 2 if double else 1
	var wide := hole.size.x / count
	for i in count:
		var mid := hole.position.x + wide * (i + 0.5)
		if family in [&"commercial", &"urban"] or (family == &"contemporary" and double):
			# A glazed leaf in a slim frame.
			kit.sash(sink, frame, Rect2(mid - wide * 0.5 + 0.02, 0.02, wide - 0.04, hole.size.y - 0.04), deep - 0.03, look["frame"], &"sky_glazing", [1, 1], 0.1)
			kit.strip(sink, frame, mid, 0.16, wide - 0.06, 0.28, z + 0.06, look["frame"])
		else:
			sink.face(frame, mid - wide * 0.5 + 0.012, mid + wide * 0.5 - 0.012, 0.0, hole.size.y, z, paint)
			match family:
				&"contemporary":
					# One tall slot of glass beside plain boards.
					sink.face(frame, mid + wide * 0.2, mid + wide * 0.32, 0.25, hole.size.y - 0.25, z + 0.012, &"window_warm")
				&"industrial":
					sink.face(frame, mid - wide * 0.3, mid + wide * 0.3, hole.size.y * 0.58, hole.size.y * 0.86, z + 0.012, &"window_warm")
					for y: float in [0.18, 0.5, 0.94]:
						kit.strip(sink, frame, mid, hole.size.y * y, wide - 0.08, 0.07, z + 0.014, look["frame"])
				&"cottage":
					for k in 4:
						kit.strip(sink, frame, mid - wide * 0.5 + wide * (k + 0.5) / 4.0, hole.size.y * 0.5, 0.02, hole.size.y - 0.1, z + 0.01, look["frame"])
					sink.face(frame, mid - wide * 0.24, mid + wide * 0.24, hole.size.y * 0.62, hole.size.y * 0.84, z + 0.015, &"window_warm")
				_:
					# Two glazed and two solid panels.
					sink.face(frame, mid - wide * 0.34, mid + wide * 0.34, hole.size.y * 0.56, hole.size.y * 0.9, z + 0.012,
						&"window_warm" if family != &"civic" else paint)
					for k in 2:
						sink.box(frame, Vector3(mid, hole.size.y * (0.15 + 0.21 * k), z + 0.012), Vector3(wide * 0.68, hole.size.y * 0.15, 0.03), paint)
					kit.strip(sink, frame, mid, hole.size.y * 0.73, 0.04, hole.size.y * 0.34, z + 0.02, look["trim"])
		var hand := mid + wide * (0.36 if i == 0 else -0.36)
		var tall := 0.5 if family in [&"commercial", &"urban", &"contemporary"] else 0.09
		sink.box(frame, Vector3(hand, 1.02, z + 0.09), Vector3(0.05, tall, 0.06), &"bronze")


static func _steps(sink: RefCounted, frame: Transform3D, u: float, w: float, look: Dictionary, out: float) -> void:
	sink.box(frame, Vector3(u, 0.075, out + 0.32), Vector3(w + 0.62, 0.15, 0.64), look["foundation"])
	sink.box(frame, Vector3(u, 0.03, out + 0.78), Vector3(w + 0.86, 0.06, 0.3), look["foundation"])


static func _planters(sink: RefCounted, frame: Transform3D, u: float, w: float, bay: Dictionary, pot: StringName) -> void:
	for side: float in [-1.0, 1.0]:
		var at := u + side * (w * 0.5 + 0.44)
		if at < 0.15 or at > float(bay["width"]) - 0.15:
			continue
		sink.box(frame, Vector3(at, 0.36, 0.3), Vector3(0.32, 0.42, 0.32), pot)
		sink.box(frame, Vector3(at, 0.08, 0.3), Vector3(0.24, 0.16, 0.24), pot)
		sink.blob(frame * Vector3(at, 0.8, 0.3), Vector3(0.22, 0.32, 0.22), &"leaf", side)


## The covered bit over a door that has no porch.
static func _hood(sink: RefCounted, frame: Transform3D, u: float, w: float, h: float, look: Dictionary, bay: Dictionary) -> void:
	var trim: StringName = look["trim"]
	var half := minf(w * 0.5 + 0.38, float(bay["width"]) * 0.5)
	match StringName(look["family"]):
		&"contemporary", &"urban":
			sink.box(frame, Vector3(u, h + 0.24, 0.6), Vector3(half * 2.0 + 0.3, 0.12, 1.2), look["trim"], true)
			sink.box(frame, Vector3(u, h + 0.17, 0.6), Vector3(half * 2.0, 0.03, 1.0), &"lamp_glow" if look["lights"] else look["accent"], true)
		&"industrial":
			var a := frame * Vector3(u - half, h + 0.75, 0.0)
			var b := frame * Vector3(u + half, h + 0.75, 0.0)
			var c := frame * Vector3(u + half, h + 0.35, 1.15)
			var d := frame * Vector3(u - half, h + 0.35, 1.15)
			_sheet(sink, a, b, c, d, look["roof_finish"], look["frame"])
			for side: float in [-1.0, 1.0]:
				BlockMeshBuilder.add_board(sink, frame * Vector3(u + side * (half - 0.06), h - 0.1, 0.03), frame * Vector3(u + side * (half - 0.06), h + 0.38, 1.05), 0.07, look["frame"])
		&"brick", &"civic":
			sink.box(frame, Vector3(u, h + 0.33, 0.28), Vector3(half * 2.0 - 0.06, 0.14, 0.56), trim, true)
			for side: float in [-1.0, 1.0]:
				sink.box(frame, Vector3(u + side * (half - 0.2), h + 0.12, 0.2), Vector3(0.12, 0.28, 0.32), trim)
			add_pediment(sink, frame, u, half - 0.03, h + 0.4, 0.42, 0.56, trim, trim)
		_:
			var rise := half * (0.8 if look["family"] != &"craftsman" else 0.5)
			add_gablet(sink, frame, u, half, h + 0.3, rise, 0.78, look["roof_finish"], trim)
			for side: float in [-1.0, 1.0]:
				BlockMeshBuilder.add_board(sink, frame * Vector3(u + side * (half - 0.1), h - 0.28, 0.04), frame * Vector3(u + side * (half - 0.1), h + 0.26, 0.62), 0.09, trim)
				sink.box(frame, Vector3(u + side * (half - 0.1), h + 0.0, 0.05), Vector3(0.09, 0.62, 0.09), trim)


## A thin sheet with an underside: `a`-`b` high at the wall, `d`-`c` low.
static func _sheet(sink: RefCounted, a: Vector3, b: Vector3, c: Vector3, d: Vector3, top: StringName, under: StringName, thick: float = 0.07) -> void:
	var normal := (b - a).cross(d - a).normalized()
	if normal.y < 0.0:
		normal = -normal
	var down := Vector3.DOWN * thick
	sink.quad(a, b, c, d, normal, top)
	sink.quad(a + down, b + down, c + down, d + down, -normal, under)
	var out := ((c + d) - (a + b)).normalized()
	sink.quad(d, c, c + down, d + down, Vector3(out.x, 0.0, out.z), under)
	var side := (b - a).normalized()
	sink.quad(a, d, d + down, a + down, -side, under)
	sink.quad(b, c, c + down, b + down, side, under)


## A little gabled roof standing out from the wall by `reach`, with a filled front.
static func add_gablet(sink: RefCounted, frame: Transform3D, u: float, half: float, eave: float, rise: float, reach: float,
		roof: StringName, trim: StringName, fill: StringName = &"") -> void:
	var apex := eave + rise
	var over := 0.1
	var drop := over * rise / half
	for side: float in [-1.0, 1.0]:
		var a := frame * Vector3(u, apex + 0.06, 0.0)
		var b := frame * Vector3(u + side * (half + over), eave - drop + 0.06, 0.0)
		var c := frame * Vector3(u + side * (half + over), eave - drop + 0.06, reach)
		var d := frame * Vector3(u, apex + 0.06, reach)
		var normal := (frame.basis.x * side * rise + Vector3.UP * half).normalized()
		sink.quad(a, b, c, d, normal, roof)
		sink.quad(a + Vector3.DOWN * 0.09, b + Vector3.DOWN * 0.09, c + Vector3.DOWN * 0.09, d + Vector3.DOWN * 0.09, -normal, trim)
		BlockMeshBuilder.add_board(sink, d + Vector3.UP * 0.03, c + Vector3.UP * 0.03, 0.16, trim)
		sink.quad(b, c, c + Vector3.DOWN * 0.09, b + Vector3.DOWN * 0.09, frame.basis.x * side, trim)
	var z := reach - 0.12
	sink.tri(frame * Vector3(u - half, eave, z), frame * Vector3(u + half, eave, z), frame * Vector3(u, apex, z),
		frame.basis.z, trim if fill == &"" else fill)


static func add_pediment(sink: RefCounted, frame: Transform3D, u: float, half: float, y: float, rise: float, reach: float, face: StringName, trim: StringName) -> void:
	for side: float in [-1.0, 1.0]:
		var a := frame * Vector3(u, y + rise, 0.0)
		var b := frame * Vector3(u + side * half, y, 0.0)
		var c := frame * Vector3(u + side * half, y, reach)
		var d := frame * Vector3(u, y + rise, reach)
		sink.quad(a, b, c, d, (frame.basis.x * side * rise + Vector3.UP * half).normalized(), trim)
		BlockMeshBuilder.add_board(sink, frame * Vector3(u, y + rise + 0.04, reach), frame * Vector3(u + side * (half + 0.03), y + 0.04, reach), 0.13, trim)
	sink.tri(frame * Vector3(u - half, y, reach - 0.06), frame * Vector3(u + half, y, reach - 0.06), frame * Vector3(u, y + rise, reach - 0.06), frame.basis.z, face)


# --- porches ------------------------------------------------------------------


## [from, to] of the porch in the door bay's frame: whole bays of the same straight wall.
static func porch_span(plan: BlockPlan, cell: Vector3i, bay: Dictionary, look: Dictionary) -> Vector2:
	var mass := plan.mass_of(cell)
	var dir: int = bay["dir"]
	var kit := _mesher()
	var most: float = {&"craftsman": 9.5, &"victorian": 8.0, &"suburban": 4.2, &"civic": 8.5}.get(look["family"], 4.2)
	var reach := [0.0, float(bay["width"])]
	var ends := [cell, cell]
	var open := [true, true]
	while open[0] or open[1]:
		for side in 2:
			if not open[side]:
				continue
			var next: Vector3i = kit.beside(ends[side], dir, -1 if side == 0 else 1)
			open[side] = false
			if not plan.has(next) or not plan.shows_wall(next, dir) or plan.mass_of(next) != mass \
					or (plan.faces.get(Vector4i(next.x, 0, next.z, dir), &"") in [&"shop", &"door", &"garden_door"]) \
					or not plan.link_at(Vector3i(next.x, 0, next.z), dir).is_empty():
				continue
			var step := BlockMeshBuilder.face_width(plan, next, dir)
			if float(reach[1]) - float(reach[0]) + step > most + 0.01:
				continue
			ends[side] = next
			reach[side] = float(reach[side]) + (step if side == 1 else -step)
			open[side] = true
	return Vector2(reach[0], reach[1])


static func _posts(from: float, to: float, u: float, clear: float, spacing: float) -> Array[float]:
	var out: Array[float] = []
	var count := maxi(1, roundi((to - from) / spacing))
	for i in count + 1:
		var at := from + (to - from) * i / count
		# Never a post in front of the door.
		if absf(at - u) < clear:
			continue
		out.append(at)
	return out


static func _porch(kit: GDScript, sink: RefCounted, frame: Transform3D, u: float, span: Vector2, look: Dictionary, storey: float, lamps: bool, bay: Dictionary) -> void:
	var family: StringName = look["family"]
	var trim: StringName = look["trim"]
	var floor_y := 0.16
	var wide := family != &"suburban"
	var from := span.x + (0.0 if wide else 0.05)
	var to := span.y - (0.0 if wide else 0.05)
	if span.y - span.x > 3.4 and not wide:
		# Hug the door bay and half of each neighbour.
		from = maxf(from, u - 1.9)
		to = minf(to, u + 1.9)
	var reach := PORCH_DEPTH if wide else 1.35
	var eave := storey - 0.45
	var mid := (from + to) * 0.5
	sink.box(frame, Vector3(mid, floor_y * 0.5 - 0.1, reach * 0.5), Vector3(to - from, floor_y + 0.2, reach), look["foundation"])
	sink.box(frame, Vector3(mid, floor_y + 0.02, reach * 0.5), Vector3(to - from + 0.08, 0.05, reach + 0.06), &"timber" if family != &"craftsman" else look["foundation"])
	sink.box(frame, Vector3(u, floor_y * 0.5, reach + 0.17), Vector3(1.7, floor_y * 0.9, 0.34), look["foundation"])
	sink.box(frame, Vector3(u, 0.03, reach + 0.46), Vector3(1.9, 0.06, 0.28), look["foundation"])
	var z := reach - 0.16
	var beam := eave - 0.14
	sink.box(frame, Vector3(mid, beam, z), Vector3(to - from, 0.24, 0.16), trim, true)
	for at: float in [from + 0.08, to - 0.08]:
		sink.box(frame, Vector3(at, beam, z * 0.5), Vector3(0.14, 0.24, z), trim)
	var posts := _posts(from + 0.17, to - 0.17, u, 0.72, 2.3)
	for at in posts:
		match family:
			&"craftsman":
				# A tapered timber post on a stone pier.
				sink.box(frame, Vector3(at, floor_y + 0.5, z), Vector3(0.46, 1.0, 0.46), look["foundation"], true)
				sink.box(frame, Vector3(at, floor_y + 1.04, z), Vector3(0.54, 0.08, 0.54), trim, true)
				_taper(sink, frame, Vector3(at, floor_y + 1.08, z), 0.17, 0.11, beam - 0.12 - floor_y - 1.08, trim)
			&"victorian":
				sink.box(frame, Vector3(at, floor_y + 0.45, z), Vector3(0.16, 0.9, 0.16), trim, true)
				sink.box(frame, Vector3(at, floor_y + 0.95, z), Vector3(0.2, 0.08, 0.2), trim, true)
				_taper(sink, frame, Vector3(at, floor_y + 0.99, z), 0.06, 0.06, beam - 0.12 - floor_y - 0.99, trim)
				# Curved brackets either side of the post head.
				for side: float in [-1.0, 1.0]:
					if at + side * 0.4 > from and at + side * 0.4 < to:
						var p := frame * Vector3(at + side * 0.06, beam - 0.6, z)
						var q := frame * Vector3(at + side * 0.17, beam - 0.27, z)
						var r := frame * Vector3(at + side * 0.48, beam - 0.12, z)
						var s := frame * Vector3(at + side * 0.06, beam - 0.12, z)
						sink.quad(p, q, r, s, frame.basis.z, trim)
						sink.quad(p, q, r, s, -frame.basis.z, trim)
			_:
				sink.box(frame, Vector3(at, (floor_y + beam) * 0.5, z), Vector3(0.17, beam - floor_y, 0.17), trim, true)
				sink.box(frame, Vector3(at, floor_y + 0.14, z), Vector3(0.25, 0.24, 0.25), trim, true)
				sink.box(frame, Vector3(at, beam - 0.16, z), Vector3(0.25, 0.1, 0.25), trim, true)
	# Railings between the posts, open in front of the door.
	if wide:
		var ends: Array[float] = posts.duplicate()
		for i in ends.size() - 1:
			if ends[i] < u and ends[i + 1] > u:
				continue
			kit.add_rail(sink, frame, ends[i] + 0.1, ends[i + 1] - 0.1, floor_y + 0.03, 0.82, z, trim, 1)
		for at: float in [from + 0.17, to - 0.17]:
			var side := Transform3D(Basis(frame.basis.z, frame.basis.y, -frame.basis.x), frame * Vector3(at, 0, 0))
			kit.add_rail(sink, side, 0.05, z - 0.1, floor_y + 0.03, 0.82, 0.0, trim, 1)
	var over := 0.22
	if family == &"suburban":
		add_gablet(sink, frame, mid, (to - from) * 0.5 + 0.08, eave - 0.02, (to - from) * 0.27, reach + 0.16, look["roof_finish"], trim)
	else:
		# A lean-to roof up to just under the sills above.
		var high := storey + 0.42
		_sheet(sink, frame * Vector3(from - over, high, 0.0), frame * Vector3(to + over, high, 0.0),
			frame * Vector3(to + over, eave - 0.03, reach + over), frame * Vector3(from - over, eave - 0.03, reach + over), look["roof_finish"], trim, 0.12)
		for at: float in [from + 0.03, to - 0.03]:
			var out := frame.basis.x * (-1.0 if at < mid else 1.0)
			sink.tri(frame * Vector3(at, eave - 0.03, 0.0), frame * Vector3(at, eave - 0.03, reach), frame * Vector3(at, high - 0.13, 0.0), out, trim)
		if family == &"craftsman" or family == &"victorian":
			# A gablet marks the way in.
			add_gablet(sink, frame, u, 1.0, eave + 0.12, 0.52 if family == &"craftsman" else 0.85, reach + over + 0.06, look["roof_finish"], trim,
				bay["wall"] if family == &"craftsman" else look["accent"])
	if lamps:
		var lamp := frame * Transform3D(Basis.IDENTITY, Vector3(u, eave - 0.5, reach * 0.5))
		sink.box(lamp, Vector3(0, 0.2, 0), Vector3(0.03, 0.4, 0.03), &"trim", true)
		sink.box(lamp, Vector3(0, -0.06, 0), Vector3(0.17, 0.22, 0.17), &"lamp_glow", true)
		sink.box(lamp, Vector3(0, 0.07, 0), Vector3(0.24, 0.05, 0.24), &"trim", true)
	if look["extras"] == &"full" and not look.get("slotted", false) and to - from > 3.0:
		for side: float in [-1.0, 1.0]:
			var at := u + side * 0.98
			sink.box(frame, Vector3(at, floor_y + 0.22, 0.34), Vector3(0.3, 0.36, 0.3), &"terracotta")
			sink.blob(frame * Vector3(at, floor_y + 0.6, 0.34), Vector3(0.24, 0.3, 0.24), &"leaf", side)


## Four sloping sides from a half-width `low` at the foot to `high` at the head.
static func _taper(sink: RefCounted, frame: Transform3D, foot: Vector3, low: float, high: float, tall: float, material: StringName) -> void:
	var dirs := [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)]
	for d: Vector2 in dirs:
		var s := Vector2(d.y, -d.x)
		var a := foot + Vector3(d.x * low - s.x * low, 0, d.y * low - s.y * low)
		var b := foot + Vector3(d.x * low + s.x * low, 0, d.y * low + s.y * low)
		var c := foot + Vector3(d.x * high + s.x * high, tall, d.y * high + s.y * high)
		var e := foot + Vector3(d.x * high - s.x * high, tall, d.y * high - s.y * high)
		sink.quad(frame * a, frame * b, frame * c, frame * e, frame.basis * Vector3(d.x, 0, d.y), material)


static func _portico(sink: RefCounted, frame: Transform3D, u: float, span: Vector2, look: Dictionary, storey: float, lamps: bool, bay: Dictionary) -> void:
	var half := minf(minf(u - span.x, span.y - u), 3.4)
	if half < 1.3:
		half = 1.3
	var trim: StringName = look["trim"]
	var reach := 1.7
	var top := storey - 0.55
	var base := 0.32
	for i in 3:
		sink.box(frame, Vector3(u, base * (1.0 - i / 3.0) * 0.5, (reach + 0.3 * i) * 0.5 + 0.05), Vector3(half * 2.0 + 0.3 * i, base * (1.0 - i / 3.0), reach + 0.3 * i + 0.1), look["foundation"])
	var z := reach - 0.32
	var columns := 4 if half > 2.0 else 2
	for i in columns:
		var at := u - half + 0.3 + (half * 2.0 - 0.6) * i / (columns - 1)
		_column(sink, frame * Vector3(at, base, z), 0.21, top - base, trim, frame.basis)
		sink.box(frame, Vector3(at, (base + top) * 0.5, 0.05), Vector3(0.36, top - base, 0.1), trim)
	sink.box(frame, Vector3(u, top + 0.22, reach * 0.5), Vector3(half * 2.0, 0.44, reach), trim, true)
	sink.box(frame, Vector3(u, top + 0.5, reach * 0.5 + 0.06), Vector3(half * 2.0 + 0.3, 0.12, reach + 0.2), trim, true)
	add_pediment(sink, frame, u, half + 0.12, top + 0.56, half * 0.36, reach + 0.12, bay["wall"], trim)
	if lamps:
		for side: float in [-1.0, 1.0]:
			_lantern(sink, frame, u + side * (half * 0.52), 2.1, 0.14, 0.2)


## An eight-sided column with a base and a capital, standing on `foot`.
static func _column(sink: RefCounted, foot: Vector3, radius: float, tall: float, material: StringName, basis: Basis) -> void:
	for i in 8:
		var a := Vector3(cos(TAU * i / 8.0), 0, sin(TAU * i / 8.0))
		var b := Vector3(cos(TAU * (i + 1) / 8.0), 0, sin(TAU * (i + 1) / 8.0))
		sink.quad(foot + a * radius, foot + b * radius, foot + b * radius * 0.85 + Vector3.UP * tall,
			foot + a * radius * 0.85 + Vector3.UP * tall, a + b, material)
	var frame := Transform3D(basis, foot)
	sink.box(frame, Vector3(0, 0.09, 0), Vector3(radius * 2.5, 0.18, radius * 2.5), material, true)
	sink.box(frame, Vector3(0, tall - 0.08, 0), Vector3(radius * 2.5, 0.16, radius * 2.5), material, true)


# --- lights -------------------------------------------------------------------


static func _lantern(sink: RefCounted, frame: Transform3D, u: float, y: float, z: float, size: float) -> void:
	sink.box(frame, Vector3(u, y, z), Vector3(size * 0.75, size * 1.25, size * 0.75), &"lamp_glow", true)
	sink.box(frame, Vector3(u, y + size * 0.75, z), Vector3(size * 1.1, size * 0.28, size * 1.1), &"trim", true)
	sink.box(frame, Vector3(u, y - size * 0.7, z), Vector3(size * 0.8, size * 0.14, size * 0.8), &"trim", true)
	sink.box(frame, Vector3(u, y + size * 0.9, z * 0.5), Vector3(0.04, 0.04, z), &"trim")


static func _wall_lamps(sink: RefCounted, frame: Transform3D, u: float, w: float, h: float, look: Dictionary, bay: Dictionary) -> void:
	var at := w * 0.5 + 0.32
	if u + at > float(bay["width"]) - 0.05:
		return
	match StringName(look["family"]):
		&"contemporary", &"urban":
			sink.box(frame, Vector3(u + at, h * 0.78, 0.06), Vector3(0.1, 0.34, 0.12), &"lamp_glow")
			sink.box(frame, Vector3(u + at, h * 0.78, 0.09), Vector3(0.13, 0.12, 0.14), look["frame"])
		&"civic", &"brick":
			for side: float in [-1.0, 1.0]:
				_lantern(sink, frame, u + side * at, 1.85, 0.16, 0.18)
		&"industrial":
			sink.box(frame, Vector3(u + at, h + 0.1, 0.2), Vector3(0.05, 0.05, 0.4), &"trim")
			sink.box(frame, Vector3(u + at, h, 0.4), Vector3(0.3, 0.12, 0.3), look["frame"], true)
			sink.box(frame, Vector3(u + at, h - 0.08, 0.4), Vector3(0.16, 0.08, 0.16), &"lamp_glow", true)
		_:
			_lantern(sink, frame, u + at, 1.8, 0.14, 0.17)


# --- shopfronts ---------------------------------------------------------------


static func shop(plan: BlockPlan, sink: RefCounted, frame: Transform3D, hole: Rect2, look: Dictionary, bay: Dictionary) -> void:
	var family: StringName = look["family"]
	var kit := _mesher()
	var deep := 0.2
	var u := hole.get_center().x
	var w := hole.size.x
	var width: float = bay["width"]
	var top := hole.end.y
	var roll := plan.roll_at(bay["cell"], bay["dir"], &"shop")
	if family == &"industrial":
		# A roller door.
		kit.reveal(sink, frame, hole, deep, look["frame"])
		sink.face(frame, hole.position.x, hole.end.x, 0.0, top, -deep, bay["accent"])
		for i in int(top / 0.28):
			kit.strip(sink, frame, u, 0.14 + i * 0.28, w, 0.05, -deep + 0.03, look["trim"])
		sink.box(frame, Vector3(u, top + 0.14, 0.12), Vector3(w + 0.3, 0.3, 0.26), look["frame"])
		return
	kit.reveal(sink, frame, hole, deep, look["frame"])
	var glass: StringName = &"window_warm" if roll % 3 == 0 and family != &"urban" else &"sky_glazing"
	var split := minf(0.55, hole.size.y * 0.24)
	kit.sash(sink, frame, Rect2(hole.position, Vector2(w, hole.size.y - split)), deep, look["frame"], glass, [maxi(1, roundi(w / 1.15)), 1])
	kit.sash(sink, frame, Rect2(hole.position.x, top - split, w, split), deep, look["frame"], glass, [maxi(1, roundi(w / 0.58)), 1], 0.05)
	if family == &"urban" or family == &"contemporary":
		sink.box(frame, Vector3(u, hole.position.y * 0.5, 0.02), Vector3(width, hole.position.y, 0.05), look["foundation"])
		sink.box(frame, Vector3(u, top + 0.16, 0.05), Vector3(width, 0.26, 0.12), look["frame"])
		return
	# Goods on the shelf behind the glass.
	for i in 3:
		var at := hole.position.x + w * (i + 0.5) / 3.0
		var tall := 0.22 + 0.09 * ((roll >> (i * 2)) % 3)
		sink.face(frame, at - 0.17, at + 0.17, hole.position.y + 0.08, hole.position.y + 0.08 + tall, -deep + 0.02,
			[&"cream", bay["accent"], &"terracotta"][(roll >> i) % 3])
	sink.box(frame, Vector3(u, hole.position.y * 0.5, 0.05), Vector3(width, hole.position.y, 0.1), look["foundation"])
	for side: float in [-1.0, 1.0]:
		sink.box(frame, Vector3(u + side * (width * 0.5 - 0.09), (hole.position.y + top) * 0.5 + 0.1, 0.05), Vector3(0.2, top - hole.position.y + 0.2, 0.1), look["trim"])
	var storey := plan.level_height(0)
	var sign_y := minf(top + 0.5, storey - 0.28)
	sink.box(frame, Vector3(u, sign_y, 0.08), Vector3(width, 0.52, 0.16), look["trim"])
	sink.box(frame, Vector3(u, sign_y + 0.31, 0.14), Vector3(width, 0.1, 0.3), look["trim"])
	sink.box(frame, Vector3(u, sign_y, 0.165), Vector3(width - 0.3, 0.36, 0.02), look["frame"])
	var letters := 4 + roll % 4
	for i in letters:
		var tall := 0.13 + 0.06 * ((roll >> i) & 1)
		sink.box(frame, Vector3(u + (i - (letters - 1) * 0.5) * 0.21, sign_y, 0.185), Vector3(0.12, tall, 0.02), &"cream")
	plan.accent = bay["accent"]
	BlockMeshBuilder.add_awning(plan, sink, frame, 0.1, width - 0.1, top + 0.14, 1.0)
	if look["lights"] and not look.get("slotted", false) and width > 1.6:
		sink.box(frame, Vector3(u, sign_y + 0.5, 0.3), Vector3(0.04, 0.04, 0.5), look["frame"])
		sink.box(frame, Vector3(u, sign_y + 0.43, 0.55), Vector3(0.26, 0.1, 0.2), look["frame"], true)
		sink.box(frame, Vector3(u, sign_y + 0.37, 0.55), Vector3(0.18, 0.04, 0.14), &"lamp_glow", true)
