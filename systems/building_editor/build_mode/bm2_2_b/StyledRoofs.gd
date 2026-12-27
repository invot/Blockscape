extends RefCounted
## Build mode BM2.2: roofs of the ten families with everything that hangs on them:
## soffits, fascias, gutters and downspouts, bargeboards and brackets, dormers and
## chimneys, and on level roofs the parapet, coping and plant. The joins of L and T
## shapes follow BlockMeshBuilder: one roof per largest rectangle, overlapping.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Mesher := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledMesher.gd")
const Entrances := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledEntrances.gd")
const Dormers := preload("res://systems/building_editor/build_mode/bm6_1_b/RoofDormers.gd")
const THICK := 0.14
const MAX_RISE := 3.6


## `members` are the open top columns of the part.
static func roof(plan: BlockPlan, sink: RefCounted, origin: Vector2, mass: Dictionary, level: int, members: Dictionary) -> void:
	var look := plan.look_of(mass)
	if not look["roof"] in BlockPlan.PITCHED:
		_level(plan, sink, origin, mass, look, level, members)
		return
	var rects := BlockMeshBuilder.maximal_rects(members)
	var largest := 0
	for rect in rects:
		largest = maxi(largest, rect.get_area())
	var dressed := false
	for rect in rects:
		var main: bool = not dressed and rect.get_area() == largest
		dressed = dressed or main
		_pitched(plan, sink, origin, rect, level, members, look, main)


## A roof plane with an underside. `a`-`b` is the eave, `d`-`c` the top.
static func _plane(sink: RefCounted, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tiles: StringName, soffit: StringName) -> void:
	var normal := (b - a).cross(d - a)
	if normal.length_squared() < 0.000001:
		normal = (c - a).cross(d - a)
	if normal.y < 0.0:
		normal = -normal
	normal = normal.normalized()
	sink.quad(a, b, c, d, normal, tiles)
	var down := Vector3.DOWN * THICK
	sink.quad(a + down, b + down, c + down, d + down, -normal, soffit)


## Fascia along an eave with a gutter on it.
static func _eave(sink: RefCounted, a: Vector3, b: Vector3, out: Vector3, look: Dictionary) -> void:
	BlockMeshBuilder.add_board(sink, a + Vector3.UP * 0.01, b + Vector3.UP * 0.01, 0.18, look["trim"])
	if not look["drainage"]:
		return
	var along := (b - a)
	if along.length() < 0.5:
		return
	var x := along.normalized()
	var z := out.normalized()
	var frame := Transform3D(Basis(x, Vector3.UP, z), (a + b) * 0.5)
	sink.box(frame, Vector3(0, -0.06, 0.1), Vector3(along.length() + 0.04, 0.11, 0.12), _pipe(look))


static func _pipe(look: Dictionary) -> StringName:
	match StringName(look["family"]):
		&"brick", &"contemporary", &"urban", &"industrial":
			return look["frame"] if look["family"] != &"brick" else &"trim"
		&"civic":
			return look["roof_finish"]
	return look["trim"]


## From the gutter back to the wall and down to the ground (or the roof below).
static func _downspout(sink: RefCounted, wall: Vector3, gutter: Vector3, foot: float, out: Vector3, look: Dictionary) -> void:
	var pipe := _pipe(look)
	var x := Vector3.UP.cross(out).normalized()
	var frame := Transform3D(Basis(x, Vector3.UP, out), Vector3(wall.x, 0, wall.z))
	var z := 0.09
	var top := gutter.y - 0.42
	BlockMeshBuilder.add_board(sink, gutter + Vector3.DOWN * 0.1, frame * Vector3(0, top + 0.04, z), 0.08, pipe)
	sink.box(frame, Vector3(0, (top + foot) * 0.5, z), Vector3(0.09, top - foot, 0.09), pipe)
	for y: float in [foot + 0.5, top - 0.3]:
		sink.box(frame, Vector3(0, y, 0.06), Vector3(0.14, 0.05, 0.1), pipe)
	if foot < 0.1:
		sink.box(frame, Vector3(0, 0.1, z + 0.12), Vector3(0.1, 0.09, 0.24), pipe)


## True when the player set the overhang; the automatic one keeps the family's own limits.
static func _pulled(look: Dictionary) -> bool:
	return (look.get("states", {}) as Dictionary).get(&"overhang", "auto") != "auto"


static func _pitched(plan: BlockPlan, sink: RefCounted, origin: Vector2, rect: Rect2i, level: int, members: Dictionary, look: Dictionary, main: bool) -> void:
	var family: StringName = look["family"]
	var kind: StringName = look["roof"]
	var tiles: StringName = look["roof_finish"]
	var trim: StringName = look["trim"]
	var gables: int = look["gables"]
	var full: bool = look["extras"] == &"full"
	var x0 := BlockPlan.line(plan.xs, rect.position.x) - origin.x
	var x1 := BlockPlan.line(plan.xs, rect.end.x) - origin.x
	var z0 := BlockPlan.line(plan.zs, rect.position.y) - origin.y
	var z1 := BlockPlan.line(plan.zs, rect.end.y) - origin.y
	var y := plan.level_base(level + 1)
	var slope := tan(deg_to_rad(float(look["pitch"])))
	var along_x := (x1 - x0) >= (z1 - z0)
	if gables >= 0:
		var front_back := gables & 5 != 0
		var sides_too := gables & 10 != 0
		if front_back != sides_too:
			along_x = sides_too
	var a0 := x0 if along_x else z0
	var a1 := x1 if along_x else z1
	var b0 := z0 if along_x else x0
	var b1 := z1 if along_x else x1
	var point := func(a: float, b: float, h: float) -> Vector3:
		return Vector3(a, h, b) if along_x else Vector3(b, h, a)
	var dirs := [3, 1, 0, 2] if along_x else [0, 2, 3, 1]  # a-min, a-max, b-min, b-max
	var sides: Array[Dictionary] = []
	var over: Array[float] = []
	# The eave must not come down in front of the windows under it.
	var eave := minf(float(Styles.form(family)["eave"]), 0.38 / maxf(slope, 0.2))
	var rake := minf(float(Styles.form(family)["eave"]), 0.6)
	if _pulled(look):
		# Set by hand: out as far as asked, short of hiding the windows altogether.
		rake = look["overhang"]
		eave = minf(rake, 0.9 / maxf(slope, 0.2))
	for i in 4:
		var side := BlockMeshBuilder.roof_side(plan, rect, dirs[i], level, members)
		sides.append(side)
		over.append((rake if i < 2 else eave) if side["open"] else 0.0)
	var half := (b1 - b0) * 0.5
	var mid := (b0 + b1) * 0.5
	var wall := plan.wall_material_of(Vector3i(rect.position.x, level, rect.position.y))
	var soffit: StringName = trim if family != &"craftsman" else &"timber"
	var out_a := [point.call(-1.0, 0.0, 0.0), point.call(1.0, 0.0, 0.0)]
	var out_b := [point.call(0.0, -1.0, 0.0), point.call(0.0, 1.0, 0.0)]

	# One long side against a taller wall: a lean-to rising into it.
	if kind != &"mansard" and gables < 0 and sides[2]["abut"] != sides[3]["abut"]:
		var high_is_b1: bool = sides[3]["abut"]
		var low := b0 if high_is_b1 else b1
		var high := b1 if high_is_b1 else b0
		var out := -1.0 if high_is_b1 else 1.0
		var reach: float = over[2] if high_is_b1 else over[3]
		var rise := minf((b1 - b0) * slope * 0.6, 1.9)
		var drop := reach * rise / (b1 - b0)
		var e0: Vector3 = point.call(a0 - over[0], low + out * reach, y - drop + THICK)
		var e1: Vector3 = point.call(a1 + over[1], low + out * reach, y - drop + THICK)
		var t1: Vector3 = point.call(a1 + over[1], high, y + rise + THICK)
		var t0: Vector3 = point.call(a0 - over[0], high, y + rise + THICK)
		_plane(sink, e0, e1, t1, t0, tiles, soffit)
		_eave(sink, e0, e1, out_b[0 if high_is_b1 else 1], look)
		for i in 2:
			if sides[i]["abut"] or sides[i]["covered"]:
				continue
			var a := a0 if i == 0 else a1
			BlockMeshBuilder.add_board(sink, e0 if i == 0 else e1, t0 if i == 0 else t1, 0.18, trim)
			sink.tri(point.call(a, low, y), point.call(a, high, y), point.call(a, high, y + rise), out_a[i], wall)
		return

	if kind == &"mansard":
		_mansard(plan, sink, point, [a0, a1, b0, b1], y, over, sides, look, main, half)
		return

	var rise := minf(half * slope, MAX_RISE * maxf(1.0, slope / 0.78))
	var run := rise / slope  # distance from each eave to the top line
	var gabled: Array[bool] = []
	for i in 2:
		gabled.append(kind != &"hip" and (gables < 0 or gables & (1 << dirs[i]) != 0))
		if not gabled[i] and sides[i]["open"]:
			over[i] = eave
	var from := a0 - over[0]
	var to := a1 + over[1]
	var inset := minf(run, (a1 - a0) * 0.5)
	var lift := THICK
	var top := y + rise + lift
	if not gabled[0] or not gabled[1]:
		top = y + lift + minf(rise, inset * slope)
		run = (top - y - lift) / slope
	var near := b0 + run
	var far := b1 - run
	var lean := float(plan.mass_of(Vector3i(rect.position.x, level, rect.position.y)).get("lean", 0.0)) * (b1 - b0) * 0.3
	near = clampf(near + lean, b0, b1)
	far = clampf(far + lean, b0, b1)
	var ridge0 := from if gabled[0] else a0 + inset
	var ridge1 := to if gabled[1] else a1 - inset
	var y_near := y + lift - over[2] * slope
	var y_far := y + lift - over[3] * slope
	var e0: Vector3 = point.call(from, b0 - over[2], y_near)
	var e1: Vector3 = point.call(to, b0 - over[2], y_near)
	var e2: Vector3 = point.call(to, b1 + over[3], y_far)
	var e3: Vector3 = point.call(from, b1 + over[3], y_far)
	var r0: Vector3 = point.call(ridge0, near, top)
	var r1: Vector3 = point.call(ridge1, near, top)
	var r2: Vector3 = point.call(ridge1, far, top)
	var r3: Vector3 = point.call(ridge0, far, top)
	_plane(sink, e0, e1, r1, r0, tiles, soffit)
	_plane(sink, e2, e3, r3, r2, tiles, soffit)
	_eave(sink, e0, e1, out_b[0], look)
	_eave(sink, e3, e2, out_b[1], look)
	if far - near > 0.05 and ridge1 - ridge0 > 0.05:
		sink.quad(r0, r1, r2, r3, Vector3.UP, tiles)
	for line: Array in ([[r0, r1]] if far - near <= 0.05 else [[r0, r1], [r3, r2]]):
		BlockMeshBuilder.add_board(sink, (line[0] as Vector3) + Vector3.UP * 0.07, (line[1] as Vector3) + Vector3.UP * 0.07, 0.12, tiles)
	for i in 2:
		if not gabled[i]:
			var low_near := e0 if i == 0 else e2
			var low_far := e3 if i == 0 else e1
			var high_near := r0 if i == 0 else r2
			var high_far := r3 if i == 0 else r1
			_plane(sink, low_far, low_near, high_near, high_far, tiles, soffit)
			_eave(sink, low_far, low_near, out_a[i], look)
			BlockMeshBuilder.add_board(sink, low_near + Vector3.UP * 0.05, high_near + Vector3.UP * 0.07, 0.1, tiles)
			BlockMeshBuilder.add_board(sink, low_far + Vector3.UP * 0.05, high_far + Vector3.UP * 0.07, 0.1, tiles)
			continue
		if sides[i]["abut"] or sides[i]["covered"]:
			continue
		var a := a0 if i == 0 else a1
		var edge := from if i == 0 else to
		var normal: Vector3 = out_a[i]
		var left: Vector3 = point.call(a, b0, y)
		var right: Vector3 = point.call(a, b1, y)
		var upper_right: Vector3 = point.call(a, far, top - lift)
		var upper_left: Vector3 = point.call(a, near, top - lift)
		sink.tri(left, right, upper_right, normal, wall)
		sink.tri(left, upper_right, upper_left, normal, wall)
		var board := 0.24 if family in [&"craftsman", &"victorian"] else 0.19
		BlockMeshBuilder.add_board(sink, point.call(edge, b0 - over[2], y_near + 0.02), point.call(edge, near, top + 0.02), board, trim)
		BlockMeshBuilder.add_board(sink, point.call(edge, far, top + 0.02), point.call(edge, b1 + over[3], y_far + 0.02), board, trim)
		var frame := Transform3D(Basis(Vector3.UP.cross(normal), Vector3.UP, normal), point.call(a, mid + lean, y))
		_gable_end(sink, frame, look, minf(half, run), top - lift - y, over[i], slope, full)

	if family == &"craftsman" and full:
		for i in 2:
			if sides[i + 2]["open"]:
				_rafter_tails(sink, point, from, to, b0 - over[2] if i == 0 else b1 + over[3], -1.0 if i == 0 else 1.0, over[i + 2], y_near if i == 0 else y_far, slope, trim)
	if look["drainage"]:
		_spouts(plan, sink, point, [a0, a1, b0, b1], over, sides, [y_near, y_far], look, level, origin)
	var own := _own_dormers(plan, sink, point, rect, dirs, level, origin, [b0, b1], y + lift, top, slope, sides, look) if kind != &"mansard" else []
	if not main:
		return
	_dress(plan, sink, point, [a0, a1, b0, b1], y + lift, top, slope, along_x, over, sides, look, gabled, own)


## The dormers the player put on the two slopes. Returns where those on the front one are.
static func _own_dormers(plan: BlockPlan, sink: RefCounted, point: Callable, rect: Rect2i, dirs: Array, level: int, origin: Vector2,
		edge: Array, y: float, top: float, slope: float, sides: Array, look: Dictionary) -> Array:
	var front: Array = []
	for i in 2:
		if not sides[2 + i]["open"]:
			continue
		var turned := func(a: float, b: float, h: float) -> Vector3:
			return point.call(a, b, h) if i == 0 else point.call(-a, float(edge[0]) + float(edge[1]) - b, h)
		for a in Dormers.on(plan, rect, dirs[2 + i], level, origin):
			_dormer(plan, sink, turned, a if i == 0 else -a, float(edge[0]) + Dormers.BACK, y + Dormers.BACK * slope, Dormers.WIDE, top, slope, look, true)
			if i == 0:
				front.append(a)
	return front


## The two downspouts at opposite corners, where the wall below runs to the ground.
static func _spouts(plan: BlockPlan, sink: RefCounted, point: Callable, box: Array, over: Array, sides: Array, heights: Array,
		look: Dictionary, level: int, origin: Vector2) -> void:
	for i in 2:
		if not sides[i + 2]["open"]:
			continue
		# The far end of the front and the other end of the back.
		var a: float = float(box[1]) - 0.13 if i == 0 else float(box[0]) + 0.13
		var b: float = box[2 + i]
		var out: Vector3 = point.call(0.0, -1.0 if i == 0 else 1.0, 0.0)
		var wall: Vector3 = point.call(a, b, 0.0)
		var under := plan.cell_at(Vector2(wall.x, wall.z) + origin - Vector2(out.x, out.z) * 0.3)
		var beyond := plan.cell_at(Vector2(wall.x, wall.z) + origin + Vector2(out.x, out.z) * 0.3)
		var clear := true
		for y in level + 1:
			clear = clear and plan.has(Vector3i(under.x, y, under.y)) and not plan.has(Vector3i(beyond.x, y, beyond.y))
		if not clear:
			continue
		_downspout(sink, wall, point.call(a, b + (-1.0 if i == 0 else 1.0) * (float(over[i + 2]) + 0.1), heights[i]), 0.0, out, look)


static func _rafter_tails(sink: RefCounted, point: Callable, from: float, to: float, edge: float, sign_out: float, over: float, eave: float, slope: float, material: StringName) -> void:
	var count := maxi(2, roundi((to - from) / 0.62))
	for i in count + 1:
		var a := from + 0.12 + (to - from - 0.24) * i / count
		BlockMeshBuilder.add_board(sink, point.call(a, edge - sign_out * 0.02, eave - THICK), point.call(a, edge - sign_out * (over + 0.02), eave - THICK + over * slope), 0.13, material)


## What fills the triangle of a gable: a window or vent, brackets, carved boards.
static func _gable_end(sink: RefCounted, frame: Transform3D, look: Dictionary, half: float, rise: float, reach: float, slope: float, full: bool) -> void:
	var trim: StringName = look["trim"]
	var family: StringName = look["family"]
	if rise < 0.9:
		return
	var y := rise * 0.36
	match family:
		&"industrial":
			Mesher.add_vent(sink, frame, 0.0, y + 0.1, 1.1, 0.7, look["frame"])
		&"suburban":
			Mesher.add_vent(sink, frame, 0.0, y + 0.15, 0.6, 0.75, trim)
		&"craftsman":
			var wide := minf(half * 0.7, 1.5)
			var tall := clampf(rise * 0.34, 0.4, 0.7)
			_attic_window(sink, frame, Rect2(-wide * 0.5, y - 0.1, wide, tall), look, 3)
			if full:
				# Knee braces under the wide verge.
				for at: float in [-half + 0.25, 0.0, half - 0.25]:
					var head := (half - absf(at)) * slope - 0.12
					sink.box(frame, Vector3(at, head - 0.1, reach * 0.5), Vector3(0.13, 0.13, reach), trim, true)
					sink.box(frame, Vector3(at, head - 0.42, 0.06), Vector3(0.13, 0.6, 0.12), trim)
					BlockMeshBuilder.add_board(sink, frame * Vector3(at, head - 0.6, 0.08), frame * Vector3(at, head - 0.12, reach - 0.12), 0.11, trim)
		&"cottage", &"victorian", &"brick", &"civic":
			if rise > 1.9:
				var wide := 0.75 if family != &"victorian" else 0.8
				_attic_window(sink, frame, Rect2(-wide * 0.5, rise * 0.2, wide, minf(1.15, rise * 0.42)), look, 2)
			else:
				Mesher.porthole(sink, frame, Vector2(0, y + 0.1), 0.28, trim, look["frame"])
			if family == &"victorian" and full:
				_gingerbread(sink, frame, half, rise, reach, slope, trim)


static func _attic_window(sink: RefCounted, frame: Transform3D, hole: Rect2, look: Dictionary, columns: int) -> void:
	# Sits on the wall: the gable behind it stays whole.
	var out := frame * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.05))
	Mesher.sash(sink, out, hole, 0.03, look["frame"], &"glazing", [columns, 2])
	Mesher.add_casing(sink, frame, hole, look["trim"], &"cottage", false)


## A scalloped bargeboard, a king post and a collar in the head of a steep gable.
static func _gingerbread(sink: RefCounted, frame: Transform3D, half: float, rise: float, reach: float, slope: float, trim: StringName) -> void:
	var z := reach - 0.02
	var teeth := maxi(4, roundi(half / 0.3))
	for side: float in [-1.0, 1.0]:
		for i in teeth:
			var t := (i + 0.5) / teeth
			var u := side * half * (1.0 - t)
			var y := rise * t - 0.12
			var w := half / teeth * 0.42
			sink.tri(frame * Vector3(u - w, y - side * -w * slope * 0.0 - 0.02, z), frame * Vector3(u + w, y - 0.02, z), frame * Vector3(u, y - 0.27, z), frame.basis.z, trim)
			sink.tri(frame * Vector3(u - w, y - 0.02, z), frame * Vector3(u + w, y - 0.02, z), frame * Vector3(u, y - 0.27, z), -frame.basis.z, trim)
	var low := rise * 0.72
	var arm := half * 0.28
	sink.box(frame, Vector3(0, low, z - 0.02), Vector3(arm * 2.0, 0.1, 0.07), trim, true)
	sink.box(frame, Vector3(0, (low + rise) * 0.5 - 0.1, z - 0.02), Vector3(0.1, rise - low + 0.5, 0.08), trim, true)
	sink.box(frame, Vector3(0, rise + 0.55, z - 0.05), Vector3(0.07, 0.9, 0.07), trim, true)


## Chimneys and dormers on the largest roof of a part.
static func _dress(plan: BlockPlan, sink: RefCounted, point: Callable, box: Array, y: float, top: float, slope: float, along_x: bool,
		over: Array, sides: Array, look: Dictionary, gabled: Array[bool], taken: Array = []) -> void:
	var family: StringName = look["family"]
	var a0: float = box[0]
	var a1: float = box[1]
	var b0: float = box[2]
	var b1: float = box[3]
	var length := a1 - a0
	var depth := b1 - b0
	var seed_here: int = look["seed"]
	var surface := func(b: float) -> float:
		return minf(top, y + minf(b - b0, b1 - b) * slope)
	if length * depth < 20.0:
		return
	var ends: Array[float] = []
	match family:
		&"cottage", &"victorian", &"craftsman":
			ends = [a0 + length * (0.2 if seed_here % 2 == 0 else 0.8)]
		&"brick":
			ends = [a0 + length * 0.75]
			if length > 7.0 and gabled[0] and gabled[1]:
				ends = [a0 + 0.55, a1 - 0.55]
		&"suburban":
			if seed_here % 3 != 0:
				ends = [a0 + length * 0.78]
	for a in ends:
		var b := (b0 + b1) * 0.5 + depth * (0.0 if family == &"brick" else 0.16)
		var tall := top - float(surface.call(b)) + (1.35 if family != &"suburban" else 0.7)
		_chimney(sink, point.call(a, b, float(surface.call(b)) - 0.4), tall + 0.4, look)
	# Dormers look out over a long front.
	if not along_x or not sides[2]["open"] or length < 6.5 or top - y < 1.7 or look["extras"] != &"full" or plan.extra.get("by_hand", false):
		return
	var count := 0
	match family:
		&"cottage", &"brick":
			count = clampi(floori(length / 3.6), 2, 5)
		&"suburban":
			count = 1
		&"victorian":
			count = clampi(floori(length / 4.5), 1, 3)
		&"craftsman":
			count = 1
	var margin := 0.0 if gabled[0] else (top - y) / slope * 0.6
	for i in count:
		var a := a0 + margin + (length - margin * 2.0) * (i + 0.5) / count
		var wide := 1.25
		var back := 0.75
		match family:
			&"suburban":
				wide = minf(3.2, length * 0.34)
				back = -0.02
			&"craftsman":
				wide = minf(3.4, length * 0.4)
				back = 0.9
			&"victorian":
				wide = 1.5
				back = 0.45
		if taken.any(func(there: float) -> bool: return absf(there - a) < (wide + Dormers.WIDE) * 0.5 + 0.3):
			continue
		_dormer(plan, sink, point, a, b0 + back, y + back * slope, wide, top, slope, look)


static func _chimney(sink: RefCounted, foot: Vector3, tall: float, look: Dictionary) -> void:
	var frame := Transform3D(Basis.IDENTITY, foot)
	var body: StringName = &"bm_brick_red"
	match StringName(look["family"]):
		&"cottage", &"craftsman":
			body = look["foundation"]
		&"brick":
			body = look["wall"]
	sink.box(frame, Vector3(0, tall * 0.5, 0), Vector3(0.66, tall, 0.55), body, true)
	sink.box(frame, Vector3(0, tall - 0.16, 0), Vector3(0.76, 0.09, 0.65), body, true)
	sink.box(frame, Vector3(0, tall + 0.04, 0), Vector3(0.84, 0.1, 0.73), &"limestone", true)
	for side: float in [-0.16, 0.16]:
		sink.box(frame, Vector3(side, tall + 0.24, 0), Vector3(0.19, 0.32, 0.19), &"terracotta", true)


## A gabled dormer whose front stands at `b` on the front slope (facing -b).
static func _dormer(plan: BlockPlan, sink: RefCounted, point: Callable, a: float, b: float, foot: float, wide: float, top: float,
		slope: float, look: Dictionary, glazed: bool = false) -> void:
	var out: Vector3 = (point.call(0.0, -1.0, 0.0) as Vector3) - (point.call(0.0, 0.0, 0.0) as Vector3)
	var frame := Transform3D(Basis(Vector3.UP.cross(out), Vector3.UP, out), point.call(a, b, 0.0))
	var family: StringName = look["family"]
	var half := wide * 0.5
	var pitch := 0.95 if family == &"victorian" else (0.45 if family == &"craftsman" else 0.72)
	if family == &"suburban":
		pitch = minf(slope, 0.8)
	var tall := minf(1.35 if family != &"suburban" else (1.15 if glazed else 0.75), top - foot - half * pitch - 0.1)
	if tall < 0.45:
		return
	var eave := foot + tall
	var apex := eave + half * pitch
	var deep := (eave - foot) / slope
	var ridge := (apex - foot) / slope
	var wall := StringName(look["wall"])
	# Front and cheeks, closed at the back by the main roof.
	sink.face(frame, -half, half, foot - 0.3, eave, 0.0, wall)
	sink.tri(frame * Vector3(-half, eave, 0), frame * Vector3(half, eave, 0), frame * Vector3(0, apex, 0), out, wall)
	for side: float in [-1.0, 1.0]:
		sink.tri(frame * Vector3(side * half, foot - 0.02, 0), frame * Vector3(side * half, eave, 0), frame * Vector3(side * half, eave, -deep),
			frame.basis.x * side, wall)
		var lap := 0.16
		var drop := lap * pitch
		var p := frame * Vector3(0, apex + 0.08, 0.22)
		var q := frame * Vector3(side * (half + lap), eave - drop + 0.08, 0.22)
		var r := frame * Vector3(side * (half + lap), eave - drop + 0.08, -deep)
		var s := frame * Vector3(0, apex + 0.08, -ridge)
		var normal := (frame.basis.x * side * pitch + Vector3.UP).normalized()
		sink.quad(p, q, r, s, normal, look["roof_finish"])
		sink.quad(p + Vector3.DOWN * 0.08, q + Vector3.DOWN * 0.08, r + Vector3.DOWN * 0.08, s + Vector3.DOWN * 0.08, -normal, look["trim"])
		BlockMeshBuilder.add_board(sink, p + Vector3.UP * 0.02, q + Vector3.UP * 0.02, 0.15, look["trim"])
		sink.box(frame, Vector3(side * (half - 0.05), (foot + eave) * 0.5, 0.02), Vector3(0.11, tall, 0.05), look["trim"])
	if family == &"suburban" and not glazed:
		Mesher.add_vent(sink, frame, 0.0, eave + half * pitch * 0.32, 0.5, 0.45, look["trim"])
		return
	var pane := Rect2(-half + 0.24, foot + 0.2, wide - 0.48, tall - 0.3)
	var near := frame * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.05))
	Mesher.sash(sink, near, pane, 0.03, look["frame"], &"glazing", [maxi(2, roundi(pane.size.x / 0.55)), 2])
	Mesher.add_casing(sink, frame, pane, look["trim"], &"cottage", false)


static func _mansard(plan: BlockPlan, sink: RefCounted, point: Callable, box: Array, y: float, over: Array, sides: Array,
		look: Dictionary, main: bool, half: float) -> void:
	var a0: float = box[0]
	var a1: float = box[1]
	var b0: float = box[2]
	var b1: float = box[3]
	var tiles: StringName = look["roof_finish"]
	var trim: StringName = look["trim"]
	var step := minf(0.75, half * 0.4)
	var knee := y + minf(2.1, half * 1.1)
	var crown := knee + minf((half - step) * 0.32, 0.9)
	var lip := [0.0, 0.0, 0.0, 0.0]
	for i in 4:
		lip[i] = (0.26 if not _pulled(look) else minf(look["overhang"], 0.7)) if sides[i]["open"] else 0.0
	var lower := [point.call(a0 - lip[0], b0 - lip[2], y + 0.06), point.call(a1 + lip[1], b0 - lip[2], y + 0.06),
		point.call(a1 + lip[1], b1 + lip[3], y + 0.06), point.call(a0 - lip[0], b1 + lip[3], y + 0.06)]
	var upper := [point.call(a0 + step, b0 + step, knee), point.call(a1 - step, b0 + step, knee),
		point.call(a1 - step, b1 - step, knee), point.call(a0 + step, b1 - step, knee)]
	var outs := [point.call(0.0, -1.0, 0.0), point.call(1.0, 0.0, 0.0), point.call(0.0, 1.0, 0.0), point.call(-1.0, 0.0, 0.0)]
	for i in 4:
		var j := (i + 1) % 4
		_plane(sink, lower[i], lower[j], upper[j], upper[i], tiles, trim)
		_eave(sink, lower[i], lower[j], outs[i], look)
		BlockMeshBuilder.add_board(sink, (upper[i] as Vector3) + Vector3.UP * 0.1, (upper[j] as Vector3) + Vector3.UP * 0.1, 0.16, trim)
	BlockMeshBuilder.add_hip(sink, point, a0 + step, a1 - step, b0 + step, b1 - step, knee + 0.04, crown, tiles)
	if not main:
		return
	# One dormer over each bay of an open side.
	var slope := (knee - y) / (step + 0.26)
	for i in 2:
		if not sides[2 + i]["open"]:
			continue
		var turned := func(a: float, b: float, h: float) -> Vector3:
			return point.call(a, b, h) if i == 0 else point.call(-a, b0 + b1 - b, h)
		var bays := clampi(roundi((a1 - a0) / 2.6), 1, 8)
		for k in bays:
			var a := a0 + (a1 - a0) * (k + 0.5) / bays
			_mansard_dormer(sink, turned, a if i == 0 else -a, b0, y + 0.16, knee - 0.12, slope, look)
	for i in 2:
		if not sides[i]["open"]:
			continue
		var across := func(a: float, b: float, h: float) -> Vector3:
			return point.call(b - b0 + a0, -a, h) if i == 0 else point.call(a1 + b0 - b, a, h)
		var bays := clampi(roundi((b1 - b0) / 2.8), 1, 8)
		for k in bays:
			var b := b0 + (b1 - b0) * (k + 0.5) / bays
			_mansard_dormer(sink, across, -b if i == 0 else b, b0, y + 0.16, knee - 0.12, slope, look)
	var frame := Transform3D(Basis.IDENTITY, point.call(a0 + (a1 - a0) * 0.8, (b0 + b1) * 0.5, crown - 0.3))
	_chimney(sink, frame.origin, 1.5, look)


## An upright window box in the steep part of a mansard.
static func _mansard_dormer(sink: RefCounted, point: Callable, a: float, b: float, foot: float, head: float, slope: float, look: Dictionary) -> void:
	var out: Vector3 = (point.call(0.0, -1.0, 0.0) as Vector3) - (point.call(0.0, 0.0, 0.0) as Vector3)
	var frame := Transform3D(Basis(Vector3.UP.cross(out), Vector3.UP, out), point.call(a, b, 0.0))
	var tall := minf(1.45, head - foot)
	if tall < 0.8:
		return
	var half := 0.52
	var deep := tall / slope + 0.25
	var trim: StringName = look["trim"]
	sink.box(frame, Vector3(0, foot + tall * 0.5, 0.04 - deep * 0.5), Vector3(half * 2.0, tall, deep), trim)
	var pane := Rect2(-half + 0.14, foot + 0.12, half * 2.0 - 0.28, tall - 0.24)
	var near := frame * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.09))
	Mesher.sash(sink, near, pane, 0.03, look["frame"], &"glazing", [2, 2], 0.05)
	Entrances.add_gablet(sink, frame * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.3 - deep)), 0.0, half + 0.03, foot + tall, 0.36, deep, look["roof_finish"], trim)


# --- level roofs --------------------------------------------------------------


static func _level(plan: BlockPlan, sink: RefCounted, origin: Vector2, mass: Dictionary, look: Dictionary, level: int, members: Dictionary) -> void:
	var family: StringName = look["family"]
	var kind: StringName = look["roof"]
	var y := plan.level_base(level + 1)
	var trim: StringName = look["trim"]
	var slab: bool = kind == &"flat" and family in [&"contemporary", &"urban"]
	var tall := PARAPETS.get(family, 0.7) as float
	if kind == &"flat":
		tall = 0.3
	if kind == &"terrace":
		tall = 0.12
	for column: Vector2i in members:
		var cell := Vector3i(column.x, level, column.y)
		var r := plan.rect_of(column.x, column.y)
		var a := Vector3(r.position.x - origin.x, y + (0.34 if slab else 0.03), r.position.y - origin.y)
		sink.quad(a, a + Vector3(r.size.x, 0, 0), a + Vector3(r.size.x, 0, r.size.y), a + Vector3(0, 0, r.size.y),
			Vector3.UP, look["roof_finish"] if kind != &"terrace" else &"timber")
		for dir in 4:
			var offset := BlockPlan.DIRS[dir]
			if members.has(column + offset) or plan.has(Vector3i(column.x + offset.x, level, column.y + offset.y)):
				continue
			var frame := BlockMeshBuilder.wall_frame(plan, origin, cell, dir) * Transform3D(Basis.IDENTITY, Vector3(0, plan.level_height(level), 0))
			var width := BlockMeshBuilder.face_width(plan, cell, dir)
			var right := Mesher.run_continues(plan, cell, dir, 1)
			var left := Mesher.run_continues(plan, cell, dir, -1)
			if slab:
				# A thin roof plate that floats past the walls.
				var out: float = look["overhang"]
				_edge(sink, frame, width, left, right, 0.12, 0.36, -0.1, out, trim, true)
				_edge(sink, frame, width, left, right, 0.0, 0.12, -0.1, 0.02, look["frame"], false)
				continue
			_edge(sink, frame, width, left, right, 0.0, tall, -0.22, 0.0, plan.wall_material_of(cell, dir), true)
			var cap := 0.12
			_edge(sink, frame, width, left, right, tall, tall + cap, -0.3, 0.09, trim, true)
			if kind == &"terrace":
				Mesher.add_rail(sink, frame, 0.0, width, tall, 0.95, -0.08, look["frame"], 0)
			elif kind == &"parapet" and family in [&"brick", &"commercial", &"civic", &"victorian"] and dir == 0:
				# A raised panel over each front bay.
				sink.box(frame, Vector3(width * 0.5, tall * 0.52, 0.02), Vector3(width * 0.62, tall * 0.5, 0.05), trim)
	if kind == &"terrace":
		_terrace(plan, sink, origin, mass, look, level, members)
		return
	var area := BlockMass.area(mass)
	var whole := members.size() == (plan.mass_cells(mass)[1] - plan.mass_cells(mass)[0] + 1) * (plan.mass_cells(mass)[3] - plan.mass_cells(mass)[2] + 1)
	var middle := Vector3(area.get_center().x - origin.x, y + (0.34 if slab else 0.03), area.get_center().y - origin.y)
	if whole and not plan.extra.get("by_hand", false):
		if kind == &"parapet" and tall > 0.4 and area.size.x >= 6.0 and family in [&"brick", &"commercial", &"civic", &"industrial"]:
			_crest(sink, Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD), Vector3(middle.x, y + tall, area.position.y - origin.y)), look, minf(area.size.x * 0.34, 4.6))
		add_plant(sink, middle, area.size, look, decked(plan, level, area.get_center()))
	if look["drainage"] and not plan.extra.get("by_hand", false):
		_hoppers(plan, sink, origin, area, look, level, y)


const PARAPETS := {&"brick": 0.85, &"commercial": 1.0, &"civic": 0.95, &"industrial": 0.8, &"victorian": 0.8}


## A kerb along one open side, mitred by letting each wall's right end run on.
static func _edge(sink: RefCounted, frame: Transform3D, width: float, left: bool, right: bool, y0: float, y1: float, z0: float, z1: float, material: StringName, back: bool) -> void:
	var u0 := 0.0 if left else -minf(z1, 0.0)
	var u1 := width + (0.0 if right else z1)
	sink.box(frame, Vector3((u0 + u1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(u1 - u0, y1 - y0, z1 - z0), material, back)


## A stepped or pointed crown in the middle of a street parapet.
static func _crest(sink: RefCounted, frame: Transform3D, look: Dictionary, wide: float) -> void:
	var trim: StringName = look["trim"]
	var wall: StringName = look["wall"]
	match StringName(look["family"]):
		&"civic":
			Entrances.add_pediment(sink, frame * Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.24)), 0.0, wide * 0.6, 0.12, wide * 0.17, 0.34, wall, trim)
			sink.box(frame, Vector3(0, 0.8 + wide * 0.17, -0.1), Vector3(0.09, 1.9, 0.09), &"trim", true)
			sink.box(frame, Vector3(0.45, 1.45 + wide * 0.17, -0.1), Vector3(0.8, 0.5, 0.03), look["accent"], true)
		&"industrial":
			sink.box(frame, Vector3(0, 0.4, -0.1), Vector3(wide, 0.8, 0.22), wall, true)
			sink.box(frame, Vector3(0, 0.84, -0.1), Vector3(wide + 0.12, 0.1, 0.34), trim, true)
			sink.box(frame, Vector3(0, 0.36, 0.03), Vector3(wide * 0.78, 0.4, 0.05), look["accent"])
		_:
			sink.box(frame, Vector3(0, 0.3, -0.1), Vector3(wide, 0.6, 0.22), wall, true)
			sink.box(frame, Vector3(0, 0.64, -0.1), Vector3(wide + 0.14, 0.1, 0.36), trim, true)
			sink.box(frame, Vector3(0, 0.84, -0.1), Vector3(wide * 0.45, 0.34, 0.22), wall, true)
			sink.box(frame, Vector3(0, 1.04, -0.1), Vector3(wide * 0.45 + 0.14, 0.1, 0.36), trim, true)
			sink.box(frame, Vector3(0, 0.3, 0.03), Vector3(wide * 0.6, 0.3, 0.05), trim)


## Skylights and plant towards the back of a level roof, where the street hardly sees them.
## Whatever would stand on a rooftop deck makes room for it.
static func add_plant(sink: RefCounted, middle: Vector3, size: Vector2, look: Dictionary, taken: Array[Rect2]) -> void:
	if minf(size.x, size.y) < 5.0:
		return
	var family: StringName = look["family"]
	var frame := Transform3D(Basis.IDENTITY, middle)
	var back := size.y * 0.18
	if family == &"contemporary":
		for i in 2:
			if not _is_free(taken, Vector2(size.x * (-0.18 + 0.3 * i), back), Vector2(1.3, 1.6)):
				continue
			sink.box(frame, Vector3(size.x * (-0.18 + 0.3 * i), 0.12, back), Vector3(1.3, 0.24, 1.6), look["frame"], true)
			sink.box(frame, Vector3(size.x * (-0.18 + 0.3 * i), 0.25, back), Vector3(1.1, 0.03, 1.4), &"sky_glazing", true)
		return
	if family == &"civic" and size.x < 9.0:
		return
	# The lift head or stair house, then a cooling unit.
	if size.x * size.y > 70.0 and _is_free(taken, Vector2(-size.x * 0.2, back), Vector2(2.8, 2.6)):
		sink.box(frame, Vector3(-size.x * 0.2, 1.05, back), Vector3(2.6, 2.1, 2.4), look["wall"], true)
		sink.box(frame, Vector3(-size.x * 0.2, 2.16, back), Vector3(2.8, 0.12, 2.6), look["trim"], true)
	if _is_free(taken, Vector2(size.x * 0.2, back), Vector2(1.5, 1.2)):
		sink.box(frame, Vector3(size.x * 0.2, 0.5, back), Vector3(1.5, 0.9, 1.1), &"bm_corrugated_grey", true)
		for i in 3:
			sink.box(frame, Vector3(size.x * 0.2, 0.26 + 0.22 * i, back - 0.57), Vector3(1.3, 0.07, 0.04), look["frame"], true)
	if family == &"industrial":
		for i in 2:
			if not _is_free(taken, Vector2(size.x * (-0.3 + 0.18 * i), -back * 0.4), Vector2(0.62, 0.62)):
				continue
			sink.box(frame, Vector3(size.x * (-0.3 + 0.18 * i), 0.8, -back * 0.4), Vector3(0.42, 1.6, 0.42), look["frame"], true)
			sink.box(frame, Vector3(size.x * (-0.3 + 0.18 * i), 1.66, -back * 0.4), Vector3(0.62, 0.1, 0.62), look["trim"], true)


## The rooftop decks of a level roof with their stair heads, measured from `middle`.
static func decked(plan: BlockPlan, level: int, middle: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if plan.attachments.is_empty():
		return out
	for shape in plan.platforms():
		if shape["kind"] != AttachmentRules.ROOF or shape["status"] == AttachmentRules.LOST or int(shape["level"]) != level + 1:
			continue
		var taken: Array = shape["rects"].duplicate()
		if (shape["access"] as Dictionary).has("house"):
			taken.append(shape["access"]["house"])
		for rect: Rect2 in taken:
			out.append(Rect2(rect.position - middle, rect.size).grow(0.15))
	return out


static func _is_free(taken: Array[Rect2], at: Vector2, size: Vector2) -> bool:
	return not taken.any(func(rect: Rect2) -> bool: return rect.intersects(Rect2(at - size * 0.5, size)))


static func _terrace(plan: BlockPlan, sink: RefCounted, origin: Vector2, mass: Dictionary, look: Dictionary, level: int, members: Dictionary) -> void:
	var taken := decked(plan, level, Vector2.ZERO)
	for column: Vector2i in members:
		var cell := Vector3i(column.x, level, column.y)
		var r := plan.rect_of(column.x, column.y)
		if minf(r.size.x, r.size.y) < 1.4 or not _is_free(taken, r.get_center(), Vector2(1.95, 0.75)):
			continue
		var centre := Vector3(r.get_center().x - origin.x, plan.level_base(level + 1) + 0.03, r.get_center().y - origin.y)
		var at := Transform3D(Basis.IDENTITY, centre)
		match BuildDetail.roll(look["seed"], int(mass["id"]), 4, column.y, column.x, &"terrace") % 4:
			0:
				sink.box(at, Vector3(0, 0.24, 0), Vector3(1.2, 0.44, 0.5), look["frame"], true)
				for i in 3:
					sink.blob(centre + Vector3(-0.38 + 0.38 * i, 0.6, 0), Vector3(0.28, 0.27, 0.25), &"leaf" if i != 1 else &"leaf_dark", i * 1.3)
			1:
				sink.box(at, Vector3(0, 0.36, 0), Vector3(0.75, 0.06, 0.75), look["accent"], true)
				sink.box(at, Vector3(0, 0.18, 0), Vector3(0.1, 0.34, 0.1), look["frame"], true)
				for side: float in [-0.75, 0.75]:
					sink.box(at, Vector3(side, 0.24, 0), Vector3(0.45, 0.4, 0.5), look["frame"], true)


## Level roofs drain at the back corners through a hopper and a pipe.
static func _hoppers(plan: BlockPlan, sink: RefCounted, origin: Vector2, area: Rect2, look: Dictionary, level: int, y: float) -> void:
	for side in 2:
		var x := area.position.x + 0.13 if side == 0 else area.end.x - 0.13
		var inside := plan.cell_at(Vector2(x, area.end.y - 0.3))
		var beyond := plan.cell_at(Vector2(x, area.end.y + 0.3))
		var clear := true
		for storey in level + 1:
			clear = clear and plan.has(Vector3i(inside.x, storey, inside.y)) and not plan.has(Vector3i(beyond.x, storey, beyond.y))
		if not clear:
			continue
		var frame := Transform3D(Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK), Vector3(x - origin.x, 0, area.end.y - origin.y))
		var pipe := _pipe(look)
		sink.box(frame, Vector3(0, y - 0.42, 0.15), Vector3(0.3, 0.3, 0.26), pipe, true)
		sink.box(frame, Vector3(0, (y - 0.5) * 0.5, 0.13), Vector3(0.1, y - 0.5, 0.1), pipe)
