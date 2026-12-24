extends RefCounted
## Build mode BM5.3: the solid and loose pieces of a path at metre scale: slabs, pavers,
## cut stones, boards and pebbles. Preload this file; it has no class_name. Everything is
## derived from the line, its widths, the seed and the district position, never saved.
##
## Flags, stepping stones and pebbles are anchored to the district, not to the start of
## the line, so splitting a path at a crossing leaves them where they were.

const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")

const STEP_M := 0.25          ## spacing of the resampled centre line
const SKIRT_M := 0.08         ## sides reach at least this far below the grade
const CUT_M := 0.05           ## how closely a slab is cut along a covering path
const FLAG_CELL := 0.46
const STONE_STRIDE := 0.58
const PEBBLE_CELL := 0.5
const PEBBLE_FADE_M := 45.0
const CHUNK_M := 12.0
const GRID_M := 4.0             ## sample lookup; wider than any half width plus scatter
## Ground steeper than this (rise over run: a cliff dug with River or Lake) is too steep for
## separate pieces and flat slab cells. The way is laid there as one plain, finely cut ribbon.
const FACE_SLOPE := 0.6
const FACE_MARGIN := 2          ## samples the plain stretch runs on beyond the steep ground
const FACE_CELL_M := 0.085

static var _pebbles: Array[ArrayMesh] = []


static func walk_offset(id: StringName) -> float:
	return float(Finishes.finish(id)["offset"])


## A node with the children "Surface" (walkable), "Edge" (borders), "Supports" (boardwalk)
## and "Scatter" (cosmetic pebbles). `points`: the centre line on the original ground,
## PackedVector3Array or district PackedVector2Array. Options: see BM5.3.interface.md.
static func build(id: StringName, points: Variant, half_widths: PackedFloat32Array, seed_value := 0,
		options: Dictionary = {}) -> Node3D:
	var node := Node3D.new()
	node.name = "Path_%s" % id
	var line := _line(id, points, half_widths, options)
	if line.is_empty():
		return node
	var key := id if Finishes.has(id) else &"gravel"
	var finish := Finishes.finish(key)
	var edges: Array = PathSurfaces.row(key).get("edges", [])
	var edge: StringName = options.get("edge", &"")
	if not edges.has(edge):
		edge = edges[0]
	var surface := ArrayMesh.new()
	line["faces"] = [] as Array[Vector2i]
	if key != &"dirt" and key != &"gravel":
		line["faces"] = _faces(line)
	match key:
		&"dirt", &"gravel":
			line["loose"] = key
			_slab(surface, line, finish, options, edge != PathSurfaces.EDGE_CLEAN, false)
		&"brick", &"concrete":
			_slab(surface, line, finish, options, false, true)
			var kerb := 0.0 if edge != PathSurfaces.EDGE_BORDER else (0.012 if key == &"brick" else 0.09)
			_face(surface, line, "paver" if key == &"brick" else "concrete",
				Color("5e3127") if key == &"brick" else Color.WHITE, kerb, float(finish["thickness"]), options)
			if edge == PathSurfaces.EDGE_BORDER:
				var border := ArrayMesh.new()
				_border(border, line, key, options)
				_add(node, "Edge", border)
		&"flagstone":
			var bed := line.duplicate()
			bed["lift"] = float(line["lift"]) - 0.022
			_slab(surface, bed, finish, options, edge != PathSurfaces.EDGE_CLEAN, false, "bed")
			_flags(surface, line, seed_value, options, edge == PathSurfaces.EDGE_CLEAN)
			_face(surface, line, "stone", Color("988e7b"), 0.0, float(finish["thickness"]), options)
		&"stepping":
			_stepping(surface, line, seed_value, options)
			_face(surface, line, "stone", Color("8e897e"), 0.0, float(finish["thickness"]), options,
				clampf(float(line["half"][0]) * 0.62, 0.19, 0.29) * clampf(float(line["half"][0]) / 0.45, 1.0, 2.6))
		&"boardwalk":
			var supports := ArrayMesh.new()
			_boards(surface, supports, line, seed_value, options)
			_face(surface, line, "wood", Color("96704a"), 0.05, float(finish["thickness"]), options)
			_add(node, "Supports", supports)
			if edge == PathSurfaces.EDGE_BORDER:
				var rail := ArrayMesh.new()
				_toe_boards(rail, line, options)
				_add(node, "Edge", rail)
	_add(node, "Surface", surface)
	if (key == &"dirt" or key == &"gravel") and options.get("scatter", true):
		node.add_child(_scatter(key, line, seed_value, options, edge == PathSurfaces.EDGE_CLEAN))
	return node


static func _add(node: Node3D, name: String, mesh: ArrayMesh) -> void:
	if mesh.get_surface_count() == 0:
		return
	var instance := MeshInstance3D.new()
	instance.name = name
	instance.mesh = mesh
	node.add_child(instance)


# --- the line ------------------------------------------------------------------------------

## The centre line resampled every STEP_M: {plan, half, offset, level, arc, right, lift, height, ground}.
static func _line(id: StringName, points: Variant, half_widths: PackedFloat32Array, options: Dictionary) -> Dictionary:
	var plan := PackedVector2Array()
	var ground := PackedFloat32Array()
	for point: Variant in points:
		plan.append(Vector2(point.x, point.z) if point is Vector3 else point)
		ground.append(point.y if point is Vector3 else 0.0)
	if plan.size() < 2 or half_widths.is_empty():
		return {}
	var offsets: PackedFloat32Array = options.get("offsets", PackedFloat32Array())
	var levels: PackedFloat32Array = options.get("level_y", PackedFloat32Array())
	var sunk: bool = options.get("sunk", true)
	var halves := PackedFloat32Array()
	var drop := PackedFloat32Array()
	var tops := PackedFloat32Array()
	for i in plan.size():
		halves.append(maxf(half_widths[mini(i, half_widths.size() - 1)], 0.1))
		var offset := offsets[mini(i, offsets.size() - 1)] if not offsets.is_empty() else walk_offset(id)
		if id == &"boardwalk" and offsets.is_empty():
			offset = options.get("deck_height", offset)
		drop.append(offset if sunk or offset >= 0.0 else 0.006)
		if not levels.is_empty():
			tops.append(levels[mini(i, levels.size() - 1)])
	# A built surface runs on, a little lower, under the sidewalk it meets.
	for at_start: bool in [true, false]:
		var tuck: float = options.get("tuck_start" if at_start else "tuck_end", 0.0)
		if tuck <= 0.0:
			continue
		var end := 0 if at_start else plan.size() - 1
		var next := 1 if at_start else plan.size() - 2
		var out := (plan[end] - plan[next]).normalized()
		var at := 0 if at_start else plan.size()
		var beyond := plan[end] + out * tuck
		var values := [ground[end], halves[end], drop[end] - 0.01]
		var top := tops[end] - 0.01 if not tops.is_empty() else 0.0
		plan.insert(at, beyond)
		ground.insert(at, values[0])
		halves.insert(at, values[1])
		drop.insert(at, values[2])
		if not tops.is_empty():
			tops.insert(at, top)

	var samples := PackedVector2Array()
	var half := PackedFloat32Array()
	var offset_out := PackedFloat32Array()
	var level := PackedFloat32Array()
	var earth := PackedFloat32Array()
	var arcs := PackedFloat32Array()
	var arc := 0.0
	for i in plan.size() - 1:
		var length := plan[i].distance_to(plan[i + 1])
		if length < 0.001:
			continue
		var count := ceili(length / STEP_M)
		for k in count + (1 if i == plan.size() - 2 else 0):
			var t := float(k) / count
			samples.append(plan[i].lerp(plan[i + 1], t))
			half.append(lerpf(halves[i], halves[i + 1], t))
			offset_out.append(lerpf(drop[i], drop[i + 1], t))
			earth.append(lerpf(ground[i], ground[i + 1], t))
			if not tops.is_empty():
				level.append(lerpf(tops[i], tops[i + 1], t))
			arcs.append(arc + length * t)
		arc += length
	if samples.size() < 2:
		return {}
	var rights := PackedVector2Array()
	for i in samples.size():
		var tangent := (samples[mini(i + 1, samples.size() - 1)] - samples[maxi(i - 1, 0)]).normalized()
		rights.append(Vector2(-tangent.y, tangent.x))
	var grid := {}
	for i in samples.size():
		var cell := Vector2i((samples[i] / GRID_M).floor())
		if not grid.has(cell):
			grid[cell] = PackedInt32Array()
		grid[cell].append(i)
	return {"grid": grid, "plan": samples, "half": half, "offset": offset_out, "level": level, "ground": earth, "arc": arcs,
		"right": rights, "lift": float(options.get("lift", 0.0)), "height": options.get("height", Callable())}


static func _grade(line: Dictionary, plan: Vector2, i: int) -> float:
	var height: Callable = line["height"]
	return float(height.call(plan)) if height.is_valid() else float(line["ground"][i])


## Height of the walked surface at sample i of the line, at a district position beside it.
static func _top(line: Dictionary, plan: Vector2, i: int) -> float:
	if not (line["level"] as PackedFloat32Array).is_empty():
		return float(line["level"][i]) + float(line["lift"])
	return _grade(line, plan, i) + float(line["offset"][i]) + float(line["lift"])


## Where a district point lies along the line: {i (nearest sample), side (signed metres),
## past (metres beyond an end, 0 beside the line)}.
static func _locate(line: Dictionary, point: Vector2) -> Dictionary:
	var plan: PackedVector2Array = line["plan"]
	var best := -1
	var near := INF
	var cell := Vector2i((point / GRID_M).floor())
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for i: int in line["grid"].get(cell + Vector2i(dx, dz), PackedInt32Array()):
				var d := plan[i].distance_squared_to(point)
				if d < near:
					near = d
					best = i
	if best < 0:
		return {"i": 0, "side": INF, "past": INF}
	var right: Vector2 = line["right"][best]
	var along := Vector2(right.y, -right.x)
	var delta := point - plan[best]
	var past := 0.0
	if best == 0:
		past = maxf(-delta.dot(along), 0.0)
	elif best == plan.size() - 1:
		past = maxf(delta.dot(along), 0.0)
	return {"i": best, "side": delta.dot(right), "past": past}


static func _covered(options: Dictionary, point: Vector2) -> bool:
	var covered: Callable = options.get("covered", Callable())
	return covered.is_valid() and bool(covered.call(point))


# --- ribbons -------------------------------------------------------------------------------

## The ribbon of a loose or slab surface, with sides for a slab. Cut where a path covers it.
static func _slab(mesh: ArrayMesh, line: Dictionary, finish: Dictionary, options: Dictionary,
		ragged: bool, sides: bool, material := "") -> void:
	var out := float(finish["out"]) + float(finish["ragged"]) * 0.5 if ragged else 0.0
	var plan: PackedVector2Array = line["plan"]
	var width := 0.0
	for half: float in line["half"]:
		width = maxf(width, half)
	var columns := maxi(2, ceili((width + out) * 2.0 / 0.25))
	var soup := _soup()
	for i in plan.size() - 1:
		if _on_face(line, i):
			continue
		for c in columns:
			_cell(soup, line, options, i, Vector2(0.0, 1.0), Vector2(c, c + 1) / columns * 2.0 - Vector2.ONE, out)
	if sides:
		var down := float(finish["thickness"])
		for i in plan.size() - 1:
			if _on_face(line, i):
				continue
			for side: float in [-1.0, 1.0]:
				var a := plan[i] + (line["right"][i] as Vector2) * side * float(line["half"][i])
				var b := plan[i + 1] + (line["right"][i + 1] as Vector2) * side * float(line["half"][i + 1])
				if _covered(options, (a + b) * 0.5):
					continue
				var ya := _top(line, a, i)
				var yb := _top(line, b, i + 1)
				var low_a := minf(ya - down, _grade(line, a, i) - SKIRT_M)
				var low_b := minf(yb - down, _grade(line, b, i + 1) - SKIRT_M)
				_wall(soup, a, b, ya, yb, low_a, low_b, side > 0.0, line["arc"][i], line["arc"][i + 1])
		for end: int in [0, plan.size() - 1]:
			if _on_face(line, mini(end, plan.size() - 2)):
				continue
			var half := float(line["half"][end])
			var a := plan[end] - (line["right"][end] as Vector2) * half
			var b := plan[end] + (line["right"][end] as Vector2) * half
			var y := _top(line, plan[end], end)
			var low := minf(y - down, _grade(line, plan[end], end) - SKIRT_M)
			_wall(soup, a, b, _top(line, a, end), _top(line, b, end), low, low, end == 0, 0.0, half * 2.0)
	var name: String = material if material != "" else String(finish["material"])
	_commit(mesh, soup, Finishes.material(name))


## One quad of the ribbon between samples i and i + 1. `along` and `across` are its span in
## the sample step and in -1..1 across. Split until a covering path is followed closely.
static func _cell(soup: Dictionary, line: Dictionary, options: Dictionary, i: int, along: Vector2,
		across: Vector2, out: float) -> void:
	var corners: Array = []
	var hidden := 0
	for uv: Vector2 in [Vector2(along.x, across.x), Vector2(along.x, across.y),
			Vector2(along.y, across.y), Vector2(along.y, across.x)]:
		var half := lerpf(line["half"][i], line["half"][i + 1], uv.x)
		var side := uv.y * (half + out)
		var right := (line["right"][i] as Vector2).lerp(line["right"][i + 1], uv.x)
		var plan := (line["plan"][i] as Vector2).lerp(line["plan"][i + 1], uv.x) + right * side
		var y := lerpf(_top(line, plan, i), _top(line, plan, i + 1), uv.x)
		if line.has("loose"):
			# A loose surface follows the dug ground across; 4 mm keeps it off the lawn.
			var offset := lerpf(line["offset"][i], line["offset"][i + 1], uv.x)
			y += offset * (Finishes.grade_weight(line["loose"], side, half) - 1.0) + 0.004
		corners.append([Vector3(plan.x, y, plan.y), Vector2(side, lerpf(line["arc"][i], line["arc"][i + 1], uv.x)), half])
		hidden += 1 if _covered(options, plan) else 0
	if hidden == 4:
		return
	if hidden > 0:
		var longest := maxf((corners[0][0] as Vector3).distance_to(corners[1][0]),
			(corners[0][0] as Vector3).distance_to(corners[3][0]))
		if longest > CUT_M:
			var mid_a := (along.x + along.y) * 0.5
			var mid_c := (across.x + across.y) * 0.5
			for a: Vector2 in [Vector2(along.x, mid_a), Vector2(mid_a, along.y)]:
				for c: Vector2 in [Vector2(across.x, mid_c), Vector2(mid_c, across.y)]:
					_cell(soup, line, options, i, a, c, out)
			return
		if hidden > 2:
			return
	# Corners run left, right (same step), then right, left of the next: clockwise from above.
	for k: int in [0, 2, 1, 0, 3, 2]:
		_vertex(soup, corners[k][0], Vector3.UP, corners[k][1], Color.WHITE, Vector2(corners[k][2], 0.0))


# --- pieces --------------------------------------------------------------------------------

static func _soup() -> Dictionary:
	return {"v": [], "n": [], "uv": [], "uv2": [], "c": [], "t": []}


static func _vertex(soup: Dictionary, v: Vector3, n: Vector3, uv: Vector2, colour: Color,
		uv2 := Vector2.ZERO, tangent := Vector3.RIGHT) -> void:
	soup["v"].append(v)
	soup["n"].append(n)
	soup["uv"].append(uv)
	soup["uv2"].append(uv2)
	soup["c"].append(colour)
	var t := (tangent - n * n.dot(tangent)).normalized()
	soup["t"].append_array([t.x, t.y, t.z, 1.0])


static func _commit(mesh: ArrayMesh, soup: Dictionary, material: Material) -> void:
	if (soup["v"] as Array).is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(soup["v"])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(soup["n"])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(soup["uv"])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array(soup["uv2"])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(soup["c"])
	arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array(soup["t"])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## A vertical face from a to b; `outward_right` picks which way it looks.
static func _wall(soup: Dictionary, a: Vector2, b: Vector2, ya: float, yb: float, low_a: float, low_b: float,
		outward_right: bool, u_a: float, u_b: float) -> void:
	if not outward_right:
		_wall(soup, b, a, yb, ya, low_b, low_a, true, u_b, u_a)
		return
	var dir := (b - a).normalized()
	var normal := Vector3(-dir.y, 0.0, dir.x)
	var p := [Vector3(a.x, ya, a.y), Vector3(b.x, yb, b.y), Vector3(b.x, low_b, b.y), Vector3(a.x, low_a, a.y)]
	var uv := [Vector2(u_a, ya), Vector2(u_b, yb), Vector2(u_b, low_b), Vector2(u_a, low_a)]
	# The face looks to the right of a -> b: clockwise seen from there.
	for k: int in [0, 1, 2, 0, 2, 3]:
		_vertex(soup, p[k], normal, uv[k], Color.WHITE, Vector2.ZERO, Vector3(dir.x, 0.0, dir.y))


## A solid piece: a flat top over `outline` (district XZ, any winding), a small chamfer and
## sides `down` below the top. `axis` is the direction of the texture grain.
static func _prism(soup: Dictionary, outline: PackedVector2Array, top: Callable, down: float,
		colour: Color, axis := Vector2.RIGHT, bevel := 0.012) -> void:
	if outline.size() < 3:
		return
	var area := 0.0
	var centre := Vector2.ZERO
	for i in outline.size():
		area += outline[i].cross(outline[(i + 1) % outline.size()])
		centre += outline[i]
	centre /= outline.size()
	if area < 0.0:
		outline.reverse()
	var inner := PackedVector2Array()
	for p in outline:
		inner.append(p.move_toward(centre, bevel * 1.4))
	var grain := Vector3(axis.x, 0.0, axis.y)
	var uv := func(p: Vector2) -> Vector2: return Vector2(p.dot(axis), p.dot(axis.orthogonal()))
	var lift := func(p: Vector2, drop: float) -> Vector3: return Vector3(p.x, float(top.call(p)) - drop, p.y)
	for i in outline.size():
		var j := (i + 1) % outline.size()
		# Positive area in (x, z) is clockwise seen from above: the front face.
		for p: Vector2 in [centre, inner[i], inner[j]]:
			_vertex(soup, lift.call(p, 0.0), Vector3.UP, uv.call(p), colour, Vector2.ZERO, grain)
		var dir := (outline[j] - outline[i]).normalized()
		var outward := Vector3(dir.y, 0.0, -dir.x)
		var slope := (Vector3.UP + outward).normalized()
		var quad := [[inner[i], 0.0], [outline[i], bevel], [outline[j], bevel], [inner[j], 0.0]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			_vertex(soup, lift.call(quad[k][0], quad[k][1]), slope, uv.call(quad[k][0]), colour, Vector2.ZERO, grain)
		var side := [[outline[i], bevel], [outline[i], down], [outline[j], down], [outline[j], bevel]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			var at: Vector2 = side[k][0]
			var v: Vector3 = lift.call(at, side[k][1])
			_vertex(soup, v, outward, Vector2(at.dot(dir), v.y), colour.darkened(0.12), Vector2.ZERO, Vector3(dir.x, 0.0, dir.y))


## Height of the walked surface at a district point, without the steps between samples.
static func _surface(line: Dictionary, point: Vector2) -> float:
	var i: int = _locate(line, point)["i"]
	if (line["height"] as Callable).is_valid() and (line["level"] as PackedFloat32Array).is_empty():
		return _top(line, point, i)
	var plan: PackedVector2Array = line["plan"]
	var right: Vector2 = line["right"][i]
	var past := (point - plan[i]).dot(Vector2(right.y, -right.x))
	var j := clampi(i + (1 if past >= 0.0 else -1), 0, plan.size() - 1)
	if j == i:
		return _top(line, point, i)
	return lerpf(_top(line, point, i), _top(line, point, j), clampf(absf(past) / plan[i].distance_to(plan[j]), 0.0, 1.0))


## Fall of the ground per metre around a point, in its steepest direction.
static func _steepness(line: Dictionary, point: Vector2, i: int) -> float:
	var x := _top(line, point + Vector2(0.1, 0), i) - _top(line, point - Vector2(0.1, 0), i)
	var z := _top(line, point + Vector2(0, 0.1), i) - _top(line, point - Vector2(0, 0.1), i)
	return Vector2(x, z).length() * 5.0


## The runs of samples (first, last) too steep for pieces. Empty on any gentler ground.
static func _faces(line: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not (line["height"] as Callable).is_valid() or not (line["level"] as PackedFloat32Array).is_empty():
		return out
	var plan: PackedVector2Array = line["plan"]
	for i in plan.size():
		var right: Vector2 = line["right"][i]
		var half: float = line["half"][i]
		var steep := false
		for k in range(-2, 3):
			if _steepness(line, plan[i] + right * half * k * 0.5, i) > FACE_SLOPE:
				steep = true
				break
		if not steep:
			continue
		var run := Vector2i(maxi(i - FACE_MARGIN, 0), mini(i + FACE_MARGIN, plan.size() - 1))
		if not out.is_empty() and run.x <= out[-1].y + 1:
			out[-1].y = run.y
		else:
			out.append(run)
	return out


static func _on_face(line: Dictionary, i: int) -> bool:
	for run: Vector2i in line["faces"]:
		if i >= run.x and i < run.y:
			return true
	return false


## What is left of a piece outside the plain stretches: cut square where one begins.
static func _trim(line: Dictionary, outline: PackedVector2Array) -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = [outline]
	var runs: Array[Vector2i] = line["faces"]
	if runs.is_empty():
		return parts
	var places: Array = []
	for p in outline:
		places.append(_locate(line, p))
	for run: Vector2i in runs:
		var first := 1 << 30
		var last := -1
		for at: Dictionary in places:
			if float(at["side"]) != INF:
				first = mini(first, int(at["i"]))
				last = maxi(last, int(at["i"]))
		if last < run.x or first > run.y:
			continue
		var cut: Array[PackedVector2Array] = []
		for part in parts:
			for end: int in [run.x, run.y]:
				var right: Vector2 = line["right"][end]
				var onward := Vector2(right.y, -right.x) * (1.0 if end == run.x else -1.0)
				# Nothing lies past an end of the path, so a run that reaches it keeps nothing there.
				if end == 0 or end == (line["plan"] as PackedVector2Array).size() - 1:
					continue
				var left := _clip(part, line["plan"][end], onward)
				if left.size() >= 3 and _area(left) > 0.0004:
					cut.append(left)
		parts = cut
	return parts


## One piece of paving, flat at height `y`, outside the plain stretches.
static func _lay(soup: Dictionary, line: Dictionary, outline: PackedVector2Array, y: float,
		down: float, colour: Color, axis: Vector2, bevel := 0.012) -> void:
	for part in _trim(line, outline):
		_prism(soup, part, func(_p: Vector2) -> float: return y, down, colour, axis, bevel)


## The plain stretches: one closed ribbon following the ground from the flat above the lip to
## the flat below the foot. `half` overrides the path's own half width (stepping stones).
static func _face(mesh: ArrayMesh, line: Dictionary, material: String, colour: Color, extra: float,
		down: float, options: Dictionary, half := 0.0) -> void:
	var plan: PackedVector2Array = line["plan"]
	for run: Vector2i in line["faces"]:
		var soup := _soup()
		var rows: Array = []
		var width := 0.0
		for i in range(run.x, run.y + 1):
			width = maxf(width, float(line["half"][i]) if half <= 0.0 else half)
		var columns := maxi(2, ceili((width + extra) * 2.0 / FACE_CELL_M))
		var length := 0.0
		var before := Vector3.INF
		var steps := (run.y - run.x) * 3
		for n in steps + 1:
			var i := mini(run.x + n / 3, run.y - 1)
			var t := float(n - (i - run.x) * 3) / 3.0
			var right := (line["right"][i] as Vector2).lerp(line["right"][i + 1], t)
			var centre := (plan[i] as Vector2).lerp(plan[i + 1], t)
			var reach := (lerpf(line["half"][i], line["half"][i + 1], t) if half <= 0.0 else half) + extra
			# The clearance grows from nothing at a flush joint with the pieces.
			var ends := 1.0
			if run.x > 0:
				ends = minf(ends, n / 3.0)
			if run.y < plan.size() - 1:
				ends = minf(ends, (steps - n) / 3.0)
			var spine := Vector3(centre.x, _face_y(line, centre, i, t, ends), centre.y)
			if before != Vector3.INF:
				length += before.distance_to(spine)
			before = spine
			var row: Array = []
			for c in columns + 1:
				var side := (float(c) / columns * 2.0 - 1.0) * reach
				var p := centre + right * side
				var normal := Vector3(_top(line, p - Vector2(0.05, 0), i) - _top(line, p + Vector2(0.05, 0), i), 0.1,
					_top(line, p - Vector2(0, 0.05), i) - _top(line, p + Vector2(0, 0.05), i)).normalized()
				row.append([Vector3(p.x, _face_y(line, p, i, t, ends), p.y), normal, Vector2(side, length), i])
			rows.append(row)
		for n in rows.size() - 1:
			for c in columns:
				var quad := [rows[n][c], rows[n][c + 1], rows[n + 1][c + 1], rows[n + 1][c]]
				var middle: Vector3 = (quad[0][0] + quad[2][0]) * 0.5
				if _covered(options, Vector2(middle.x, middle.z)):
					continue
				for k: int in [0, 2, 1, 0, 3, 2]:
					_vertex(soup, quad[k][0], quad[k][1], quad[k][2], colour, Vector2(1000.0, 0.0))
			# Sides down to the ground.
			for c: int in [0, columns]:
				var a: Vector3 = rows[n][c][0]
				var b: Vector3 = rows[n + 1][c][0]
				var i: int = rows[n][c][3]
				var from: int = (soup["c"] as Array).size()
				_wall(soup, Vector2(a.x, a.z), Vector2(b.x, b.z), a.y, b.y,
					minf(a.y - down, _grade(line, Vector2(a.x, a.z), i) - SKIRT_M),
					minf(b.y - down, _grade(line, Vector2(b.x, b.z), i) - SKIRT_M),
					c == columns, rows[n][c][2].y, rows[n + 1][c][2].y)
				# The edge in the colour of the way, a shade darker like a slab's.
				for k in range(from, (soup["c"] as Array).size()):
					soup["c"][k] = colour.darkened(0.12)
		for n: int in [0, rows.size() - 1]:
			if (n == 0 and run.x == 0) or (n > 0 and run.y == plan.size() - 1):
				# The end of the path, column by column: the ground may bend across it.
				var from: int = (soup["c"] as Array).size()
				for c in columns:
					var a: Vector3 = rows[n][c][0]
					var b: Vector3 = rows[n][c + 1][0]
					var i: int = rows[n][c][3]
					_wall(soup, Vector2(a.x, a.z), Vector2(b.x, b.z), a.y, b.y,
						minf(a.y - down, _grade(line, Vector2(a.x, a.z), i) - SKIRT_M),
						minf(b.y - down, _grade(line, Vector2(b.x, b.z), i) - SKIRT_M),
						n == 0, rows[n][c][2].x, rows[n][c + 1][2].x)
				for k in range(from, (soup["c"] as Array).size()):
					soup["c"][k] = colour.darkened(0.12)
		_commit(mesh, soup, Finishes.material(material))


## Height of the plain ribbon: the walked surface, lifted where the ground bulges between
## the vertices and on a steep face, where height alone gives little clearance.
static func _face_y(line: Dictionary, p: Vector2, i: int, t: float, ends: float) -> float:
	var y := lerpf(_top(line, p, i), _top(line, p, i + 1), t)
	var here := _top(line, p, i)
	var bulge := 0.0
	for d: Vector2 in [Vector2(FACE_CELL_M, 0), Vector2(0, FACE_CELL_M), Vector2.ONE * FACE_CELL_M * 0.7,
			Vector2(1, -1) * FACE_CELL_M * 0.7]:
		bulge = maxf(bulge, here - (_top(line, p + d, i) + _top(line, p - d, i)) * 0.5)
	var lift := bulge + 0.012 * (sqrt(1.0 + pow(_steepness(line, p, i), 2.0)) - 1.0)
	return y + lift * clampf(ends, 0.0, 1.0)


static func _random(seed_value: int, a: int, b: int, c: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, a, b, c])
	return rng


static func _tone(base: String, rng: RandomNumberGenerator, spread: float) -> Color:
	var c := Color(base)
	var v := 1.0 + rng.randf_range(-spread, spread)
	var warm := rng.randf_range(-spread, spread) * 0.4
	return Color(c.r * (v + warm), c.g * v, c.b * (v - warm))


## The part of a convex polygon on the side of the line where dot(p - at, normal) <= 0.
static func _clip(polygon: PackedVector2Array, at: Vector2, normal: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var da := (a - at).dot(normal)
		var db := (b - at).dot(normal)
		if da <= 0.0:
			out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0):
			out.append(a.lerp(b, da / (da - db)))
	return out


static func _bounds(line: Dictionary, grow: float) -> Rect2:
	var plan: PackedVector2Array = line["plan"]
	var box := Rect2(plan[0], Vector2.ZERO)
	var width := 0.0
	for i in plan.size():
		box = box.expand(plan[i])
		width = maxf(width, line["half"][i])
	return box.grow(width + grow)


static func _area(polygon: PackedVector2Array) -> float:
	var sum := 0.0
	for i in polygon.size():
		sum += polygon[i].cross(polygon[(i + 1) % polygon.size()])
	return absf(sum) * 0.5


## Irregular cut stones: the cells of a jittered district grid, trimmed to the path.
static func _flags(mesh: ArrayMesh, line: Dictionary, seed_value: int, options: Dictionary, clean: bool) -> void:
	var soup := _soup()
	var box := _bounds(line, 0.0)
	var site := func(cx: int, cz: int) -> Vector2:
		var rng := _random(seed_value, cx, cz, 1)
		return Vector2(cx + rng.randf_range(0.15, 0.85), cz + rng.randf_range(0.15, 0.85)) * FLAG_CELL
	var thick := float(Finishes.finish(&"flagstone")["thickness"])
	for cz in range(floori(box.position.y / FLAG_CELL), ceili(box.end.y / FLAG_CELL)):
		for cx in range(floori(box.position.x / FLAG_CELL), ceili(box.end.x / FLAG_CELL)):
			var here: Vector2 = site.call(cx, cz)
			var at := _locate(line, here)
			var half := float(line["half"][at["i"]])
			if absf(at["side"]) > half + FLAG_CELL or float(at["past"]) > FLAG_CELL:
				continue
			var r := FLAG_CELL * 2.0
			var cell := PackedVector2Array([here + Vector2(-r, -r), here + Vector2(r, -r),
				here + Vector2(r, r), here + Vector2(-r, r)])
			for oz in range(-2, 3):
				for ox in range(-2, 3):
					if ox != 0 or oz != 0:
						var other: Vector2 = site.call(cx + ox, cz + oz)
						var normal := (other - here).normalized()
						cell = _clip(cell, (here + other) * 0.5 - normal * 0.011, normal)
			var rng := _random(seed_value, cx, cz, 2)
			var i: int = at["i"]
			var centre: Vector2 = line["plan"][i]
			var right: Vector2 = line["right"][i]
			var reach := half + (0.0 if clean else rng.randf_range(-0.07, 0.07))
			cell = _clip(cell, centre + right * reach, right)
			cell = _clip(cell, centre - right * reach, -right)
			# Both ends of a piece are square cuts, so two pieces meet without a gap.
			var last: int = (line["plan"] as PackedVector2Array).size() - 1
			for end: int in [0, last]:
				if (line["plan"][end] as Vector2).distance_to(here) < half + FLAG_CELL * 2.0:
					var r_end: Vector2 = line["right"][end]
					var outward := Vector2(r_end.y, -r_end.x) * (-1.0 if end == 0 else 1.0)
					cell = _clip(cell, line["plan"][end], outward)
			if cell.size() < 3 or _area(cell) < 0.012 or _covered(options, here):
				continue
			var mid := here.lerp(centre, 0.3)
			var y := _top(line, mid, i) - rng.randf_range(0.0, 0.007)
			_lay(soup, line, cell, y, thick,
				_tone("988e7b", rng, 0.13), Vector2.from_angle(rng.randf() * TAU))
	_commit(mesh, soup, Finishes.material("stone"))


## Separate stones, one where the line crosses a district grid line, so they stay put.
static func _stepping(mesh: ArrayMesh, line: Dictionary, seed_value: int, options: Dictionary) -> void:
	var soup := _soup()
	var plan: PackedVector2Array = line["plan"]
	var thick := float(Finishes.finish(&"stepping")["thickness"])
	var last := Vector2.INF
	for i in plan.size() - 1:
		var step := plan[i + 1] - plan[i]
		var axis := 0 if absf(step.x) >= absf(step.y) else 1
		var a := plan[i][axis] / STONE_STRIDE
		var b := plan[i + 1][axis] / STONE_STRIDE
		if floorf(a) == floorf(b):
			continue
		var k := maxf(floorf(a), floorf(b))
		var here := plan[i].lerp(plan[i + 1], clampf((k - a) / (b - a), 0.0, 1.0))
		if here.distance_to(last) < STONE_STRIDE * 0.8:
			continue
		last = here
		var rng := _random(seed_value, roundi(here.x * 4.0), roundi(here.y * 4.0), 3)
		var half := float(line["half"][i])
		var radius := clampf(half * 0.62, 0.19, 0.29) * rng.randf_range(0.9, 1.08)
		var centre := here + (line["right"][i] as Vector2) * rng.randf_range(-0.06, 0.06)
		if _covered(options, centre):
			continue
		# A wide path lays its stones across the way, not as a single dotted line.
		var stretch := clampf(half / 0.45, 1.0, 2.6)
		var turn := (line["right"][i] as Vector2).angle()
		var outline := PackedVector2Array()
		var corners := rng.randi_range(7, 9)
		for c in corners:
			var angle := TAU * (c + rng.randf_range(-0.25, 0.25)) / corners
			var local := Vector2(cos(angle) * stretch, sin(angle)) * radius * rng.randf_range(0.82, 1.08)
			outline.append(centre + local.rotated(turn))
		var y := _top(line, centre, i) - rng.randf_range(0.0, 0.006)
		_lay(soup, line, outline, y, thick,
			_tone("8e897e", rng, 0.1), Vector2.from_angle(rng.randf() * TAU), 0.02)
	_commit(mesh, soup, Finishes.material("stone"))


static func _index(line: Dictionary, arc: float) -> int:
	var arcs: PackedFloat32Array = line["arc"]
	return clampi(arcs.bsearch(arc) - 1, 0, arcs.size() - 2)


## The district point at arc length `arc`, `side` metres right of the centre line.
static func _point(line: Dictionary, arc: float, side: float) -> Vector2:
	var i := _index(line, arc)
	var t := clampf(inverse_lerp(line["arc"][i], line["arc"][i + 1], arc), 0.0, 1.0)
	var right := (line["right"][i] as Vector2).lerp(line["right"][i + 1], t)
	return (line["plan"][i] as Vector2).lerp(line["plan"][i + 1], t) + right * side


static func _half_at(line: Dictionary, arc: float) -> float:
	var i := _index(line, arc)
	return lerpf(line["half"][i], line["half"][i + 1], clampf(inverse_lerp(line["arc"][i], line["arc"][i + 1], arc), 0.0, 1.0))


## A quad along the line from arc `from` to `to`; `a` and `b` are lateral positions given as
## (share of the half width, extra metres).
static func _strip(line: Dictionary, from: float, to: float, a: Vector2, b: Vector2) -> PackedVector2Array:
	var h0 := _half_at(line, from)
	var h1 := _half_at(line, to)
	return PackedVector2Array([_point(line, from, h0 * a.x + a.y), _point(line, to, h1 * a.x + a.y),
		_point(line, to, h1 * b.x + b.y), _point(line, from, h0 * b.x + b.y)])


static func _height_at_arc(line: Dictionary, arc: float, plan: Vector2) -> float:
	var i := _index(line, arc)
	return lerpf(_top(line, plan, i), _top(line, plan, i + 1), clampf(inverse_lerp(line["arc"][i], line["arc"][i + 1], arc), 0.0, 1.0))


static func _length(line: Dictionary) -> float:
	return line["arc"][(line["arc"] as PackedFloat32Array).size() - 1]


static func _middle(quad: PackedVector2Array) -> Vector2:
	return (quad[0] + quad[1] + quad[2] + quad[3]) * 0.25


## A soldier course of bricks, or a kerb row of long stones beside concrete.
static func _border(mesh: ArrayMesh, line: Dictionary, id: StringName, options: Dictionary) -> void:
	var soup := _soup()
	var brick := id == &"brick"
	var pitch := 0.105 if brick else 0.6
	var thick := float(Finishes.finish(id)["thickness"]) + 0.02
	for n in ceili(_length(line) / pitch):
		var from := n * pitch
		var to := minf(from + pitch - 0.008, _length(line))
		if to - from < 0.02:
			continue
		for side: float in [-1.0, 1.0]:
			# Bricks sit on the edge of the slab; the kerb row stands just outside it.
			var inner := -0.19 if brick else -0.005
			var outer := 0.012 if brick else 0.09
			var outline := _strip(line, from, to, Vector2(side, inner * side), Vector2(side, outer * side))
			var centre := _middle(outline)
			if _covered(options, centre):
				continue
			var rng := _random(17, roundi(centre.x * 20.0), roundi(centre.y * 20.0), 4)
			var y := _height_at_arc(line, (from + to) * 0.5, centre) + (0.006 if brick else 0.012)
			_lay(soup, line, outline, y, thick,
				_tone("834636" if brick else "b0aa9d", rng, 0.1), (outline[3] - outline[0]).normalized(), 0.008)
	_commit(mesh, soup, Finishes.material("paver"))


## Boards across the way with stringers under them and posts every 1.8 m.
static func _boards(deck: ArrayMesh, supports: ArrayMesh, line: Dictionary, seed_value: int, options: Dictionary) -> void:
	var soup := _soup()
	var pitch := 0.15
	var thick := float(Finishes.finish(&"boardwalk")["thickness"])
	var length := _length(line)
	for n in ceili(length / pitch):
		var from := n * pitch
		var to := minf(from + pitch - 0.012, length)
		if to - from < 0.03:
			continue
		var rng := _random(seed_value, n, 0, 5)
		var over := 0.05 + rng.randf_range(-0.012, 0.012)
		var board := _strip(line, from, to, Vector2(-1.0, -over), Vector2(1.0, over))
		var centre := _middle(board)
		if _covered(options, centre):
			continue
		var y := _height_at_arc(line, (from + to) * 0.5, centre) - rng.randf_range(0.0, 0.005)
		_lay(soup, line, board, y, thick,
			_tone("96704a", rng, 0.14), (board[3] - board[0]).normalized(), 0.006)
	_commit(deck, soup, Finishes.material("wood"))

	var frame := _soup()
	var spans := ceili(length / 0.9)
	for n in spans:
		var from := length * n / spans
		var to := length * (n + 1) / spans
		for side: float in [-1.0, 1.0]:
			var beam := _strip(line, from, to, Vector2(side, -0.14 * side), Vector2(side, -0.05 * side))
			if _covered(options, _middle(beam)) or _on_face(line, _index(line, (from + to) * 0.5)):
				continue
			var a := beam[0]
			var along := beam[1] - beam[0]
			var ya := _height_at_arc(line, from, a) - thick
			var yb := _height_at_arc(line, to, beam[1]) - thick
			_prism(frame, beam, func(p: Vector2) -> float:
				return lerpf(ya, yb, clampf((p - a).dot(along) / maxf(along.length_squared(), 0.0001), 0.0, 1.0)),
				0.1, Color("6e5137"), along.normalized(), 0.006)
			if n % 2 == 0 or n == spans - 1:
				var at := from + 0.06 if n % 2 == 0 else to - 0.06
				var post := _strip(line, at - 0.05, at + 0.05, Vector2(side, -0.15 * side), Vector2(side, -0.04 * side))
				var foot := _middle(post)
				var head := _height_at_arc(line, at, foot) - thick - 0.02
				var reach := head - (_grade(line, foot, _index(line, at)) - 0.12)
				if reach > 0.02:
					_prism(frame, post, func(_p: Vector2) -> float: return head, reach, Color("5f452f"), Vector2.RIGHT, 0.008)
	_commit(supports, frame, Finishes.material("wood"))


static func _toe_boards(mesh: ArrayMesh, line: Dictionary, options: Dictionary) -> void:
	var soup := _soup()
	var spans := ceili(_length(line) / 0.9)
	for n in spans:
		var from := _length(line) * n / spans
		var to := _length(line) * (n + 1) / spans - 0.01
		for side: float in [-1.0, 1.0]:
			var rail := _strip(line, from, to, Vector2(side, -0.08 * side), Vector2(side, 0.0))
			var centre := _middle(rail)
			if _covered(options, centre):
				continue
			var y := _height_at_arc(line, (from + to) * 0.5, centre) + 0.06
			_lay(soup, line, rail, y, 0.06, Color("7d5a3b"),
				(rail[1] - rail[0]).normalized(), 0.008)
	_commit(mesh, soup, Finishes.material("wood"))


# --- loose stones ----------------------------------------------------------------------------

## A lumpy 20-face pebble of radius 1, flat shaded.
static func _pebble_mesh(variant: int) -> ArrayMesh:
	if _pebbles.is_empty():
		var p := (1.0 + sqrt(5.0)) * 0.5
		var base := [Vector3(-1, p, 0), Vector3(1, p, 0), Vector3(-1, -p, 0), Vector3(1, -p, 0),
			Vector3(0, -1, p), Vector3(0, 1, p), Vector3(0, -1, -p), Vector3(0, 1, -p),
			Vector3(p, 0, -1), Vector3(p, 0, 1), Vector3(-p, 0, -1), Vector3(-p, 0, 1)]
		var faces := [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2,
			10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11,
			6, 2, 10, 8, 6, 7, 9, 8, 1]
		for v in 3:
			var rng := _random(91, v, 0, 0)
			var points: Array = []
			for corner: Vector3 in base:
				points.append(corner.normalized() * rng.randf_range(0.7, 1.15) * Vector3(1.0, 0.6, 0.85))
			var soup := _soup()
			for f in faces.size() / 3:
				var a: Vector3 = points[faces[f * 3]]
				var b: Vector3 = points[faces[f * 3 + 1]]
				var c: Vector3 = points[faces[f * 3 + 2]]
				var n := (b - a).cross(c - a).normalized()
				# The table winds counter-clockwise seen from outside.
				for q: Vector3 in [a, c, b]:
					_vertex(soup, q, n, Vector2.ZERO, Color.WHITE)
			var mesh := ArrayMesh.new()
			_commit(mesh, soup, Finishes.material("pebble"))
			_pebbles.append(mesh)
	return _pebbles[variant]


## Stones per square metre at `past_edge` metres outside the walkable width (negative: inside).
static func pebble_density(id: StringName, past_edge: float, half_width: float, clean: bool) -> float:
	var full := 34.0 if id == &"gravel" else 1.5
	var rim := 60.0 if id == &"gravel" else 7.0
	if past_edge > 0.0:
		return 0.0 if clean or past_edge > 0.55 else rim * exp(-past_edge / 0.11)
	var edge := clampf(1.0 + past_edge / minf(half_width * 0.55, 0.3), 0.0, 1.0)
	return lerpf(full, rim, edge * edge)


## Pebbles hashed from their district cell, grouped in MultiMeshes that fade with distance.
static func _scatter(id: StringName, line: Dictionary, seed_value: int, options: Dictionary, clean: bool) -> Node3D:
	var node := Node3D.new()
	node.name = "Scatter"
	var box := _bounds(line, 0.55)
	var tries := ceili(60.0 * PEBBLE_CELL * PEBBLE_CELL)
	var chunks := {}
	var tones := ["a39a87", "938870", "7f776a", "b1a893", "8a7a63"] if id == &"gravel" else ["78624a", "69543f", "7b6c59"]
	var dip := walk_offset(id) if options.get("sunk", true) else 0.006
	var seen := {}
	var plan: PackedVector2Array = line["plan"]
	for s in plan.size():
		var reach := float(line["half"][s]) + 0.55
		for cz in range(floori((plan[s].y - reach) / PEBBLE_CELL), floori((plan[s].y + reach) / PEBBLE_CELL) + 1):
			for cx in range(floori((plan[s].x - reach) / PEBBLE_CELL), floori((plan[s].x + reach) / PEBBLE_CELL) + 1):
				seen[Vector2i(cx, cz)] = true
	for cell: Vector2i in seen:
		var rng := _random(seed_value, cell.x, cell.y, 6)
		for k in tries:
			var here := (Vector2(cell) + Vector2(rng.randf(), rng.randf())) * PEBBLE_CELL
			var luck := rng.randf() * tries / (PEBBLE_CELL * PEBBLE_CELL)
			var size := rng.randf()
			var spin := rng.randf() * TAU
			var pick := rng.randi()
			if not box.has_point(here):
				continue
			var at := _locate(line, here)
			var half := float(line["half"][at["i"]])
			var past := maxf(absf(at["side"]) - half, float(at["past"]))
			if luck >= pebble_density(id, past, half, clean) or _covered(options, here):
				continue
			# Mostly 1 to 2 cm, now and then a 4 cm one: those are what you see from the street.
			var radius := 0.011 + pow(size, 3.0) * (0.028 if id == &"gravel" else 0.02)
			var y := _grade(line, here, at["i"]) + float(line["lift"]) + dip * Finishes.grade_weight(id, at["side"], half)
			var key := Vector3i(floori(here.x / CHUNK_M), floori(here.y / CHUNK_M), pick % 3)
			if not chunks.has(key):
				chunks[key] = []
			chunks[key].append([Vector3(here.x, y + radius * 0.25, here.y), radius, spin, Color(tones[pick % tones.size()])])
	for key: Vector3i in chunks:
		var rows: Array = chunks[key]
		var origin: Vector3 = rows[0][0]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		multi.mesh = _pebble_mesh(key.z)
		multi.instance_count = rows.size()
		var places := PackedVector3Array()
		for i in rows.size():
			places.append(rows[i][0])
			var basis := Basis(Vector3.UP, rows[i][2]).scaled(Vector3.ONE * float(rows[i][1]))
			multi.set_instance_transform(i, Transform3D(basis, (rows[i][0] as Vector3) - origin))
			multi.set_instance_color(i, rows[i][3])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multi
		# District positions of the stones; a headless renderer cannot read them back.
		instance.set_meta(&"stones", places)
		instance.position = origin
		instance.visibility_range_end = PEBBLE_FADE_M
		instance.visibility_range_end_margin = 8.0
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(instance)
	return node
