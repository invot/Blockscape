class_name ReliefMesh
extends RefCounted
## BM5.2: the finely divided part of a terrain chunk, below and beside paths of earth and
## gravel. A quad of 1.6 m cannot show a dip of 1 m, so the quads a path touches are cut into
## cells of about 0.2 m. They lie on the two flat triangles of the coarse quad plus the
## offset of PathRelief, which is zero along the outer edge of the divided area. The quads
## next to it keep their shape but take over the extra points on the shared edge, so no
## triangle ends halfway along another and no gap can open.

const WEST := 1
const SOUTH := 2
const EAST := 4
const NORTH := 8
const BESIDE := [[Vector2i(1, 0), WEST], [Vector2i(-1, 0), EAST], [Vector2i(0, 1), NORTH], [Vector2i(0, -1), SOUTH]]


## The vertex data of a chunk while it grows.
class Sheet:
	extends RefCounted
	var origin := Vector2.ZERO
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	## Four per vertex: reach into earth and into gravel, clean edge, unused. PathRelief.shape().
	var ground := PackedFloat32Array()


## What a worker needs: the recipes of the refined quads of a chunk and, in `open`, every quad
## drawn here instead of by TerrainMeshBuilder, with its divided edges. {} without paths.
static func prepare(relief: PathRelief, first: Vector2i, quads: int, step: float) -> Dictionary:
	if relief == null or not relief.has_loose():
		return {}
	var recipes := {}
	var open := {}
	var inside := Rect2i(0, 0, quads, quads)
	for z in range(-1, quads + 1):
		for x in range(-1, quads + 1):
			var here := Vector2i(x, z)
			if not relief.is_refined(first + here):
				continue
			if inside.has_point(here):
				recipes[here] = relief.recipe(first + here)
				open[here] = WEST | SOUTH | EAST | NORTH
			for side: Array in BESIDE:
				var beside: Vector2i = here + side[0]
				if inside.has_point(beside):
					open[beside] = int(open.get(beside, 0)) | int(side[1])
	if open.is_empty():
		return {}
	return {"recipes": recipes, "open": open, "first": first, "n": PathRelief.cells_per_quad(step),
		"half": relief.get_half()}


## Add the divided quads. The sheet holds the coarse lattice, `grid` vertices per side.
## `boundary` and `base_y` as in TerrainMeshBuilder.append_skirt().
static func append(plan: Dictionary, sheet: Sheet, grid: int, step: float, boundary: int, base_y: float) -> void:
	for quad: Vector2i in plan["open"]:
		if plan["recipes"].has(quad):
			var start := _fine(plan, sheet, quad, grid, step)
			_skirts(plan["n"], sheet, quad, start, grid - 1, boundary, base_y)
		else:
			_joint(plan, sheet, quad, grid, step)


static func _fine(plan: Dictionary, sheet: Sheet, quad: Vector2i, grid: int, step: float) -> int:
	var n: int = plan["n"]
	var half: float = plan["half"]
	var recipe: Array = plan["recipes"][quad]
	var cell := step / n
	var global: Vector2i = (plan["first"] + quad) * n
	# One ring more than the quad, for slopes that agree with the neighbour's.
	var side := n + 3
	var shapes: Array[Vector4] = []
	shapes.resize(side * side)
	for z in side:
		for x in side:
			var at := Vector2((global.x + x - 1) * cell - half, (global.y + z - 1) * cell - half)
			var bed := PathRelief.bed_offset(recipe[3], Vector2(x - 1, z - 1) / n)
			shapes[z * side + x] = PathRelief.shape(at, recipe[0], recipe[1], recipe[2], bed)
	var start := sheet.positions.size()
	for z in n + 1:
		for x in n + 1:
			var at := (z + 1) * side + x + 1
			var slope := Vector2(shapes[at + 1].x - shapes[at - 1].x, shapes[at + side].x - shapes[at - side].x) / (2.0 * cell)
			_vertex(sheet, quad, x, z, n, grid, step, shapes[at], slope)
	for z in n:
		for x in n:
			var a := start + z * (n + 1) + x
			var b := a + n + 1
			# Wound to face up, as Geom2D.upward_indices() leaves the coarse quads.
			for corner: int in [a, b + 1, b, b + 1, a, a + 1]:
				sheet.indices.append(corner)
	return start


## An ordinary quad beside a refined one: its two triangles as fans over the divided edges.
static func _joint(plan: Dictionary, sheet: Sheet, quad: Vector2i, grid: int, step: float) -> void:
	var n: int = plan["n"]
	var open: int = plan["open"][quad]
	# Corners a (0,0), b (0,1), c (1,1), d (1,0), as in TerrainMeshBuilder: abc and cda.
	_fan(sheet, quad, Vector2i(0, 0), Vector2i(0, n), Vector2i(n, n), open & WEST, open & SOUTH, n, grid, step)
	_fan(sheet, quad, Vector2i(n, n), Vector2i(n, 0), Vector2i(0, 0), open & EAST, open & NORTH, n, grid, step)


## Triangle a-b-c with a-b or b-c or both divided; c-a is the diagonal and stays whole.
static func _fan(sheet: Sheet, quad: Vector2i, a: Vector2i, b: Vector2i, c: Vector2i, first_open: int, second_open: int, n: int, grid: int, step: float) -> void:
	var first := sheet.positions.size()
	var first_cuts := n if first_open != 0 else 1
	var second_cuts := n if second_open != 0 else 1
	for i in first_cuts + 1:
		var at := a + (b - a) * i / first_cuts
		_vertex(sheet, quad, at.x, at.y, n, grid, step, Vector4.ZERO, Vector2.ZERO)
	for i in range(1, second_cuts + 1):
		var at := b + (c - b) * i / second_cuts
		_vertex(sheet, quad, at.x, at.y, n, grid, step, Vector4.ZERO, Vector2.ZERO)
	var corner := first + first_cuts
	var last := corner + second_cuts
	for i in range(first, corner - 1):
		sheet.indices.append_array(PackedInt32Array([i, last, i + 1]))
	for i in range(corner, last):
		sheet.indices.append_array(PackedInt32Array([corner - 1, i + 1, i]))


## One point of a divided quad. On an edge it is worked out from the two ends of that edge
## alone, always in the same order, so both sides get the same bits.
static func _vertex(sheet: Sheet, quad: Vector2i, x: int, z: int, n: int, grid: int, step: float, shape: Vector4, slope: Vector2) -> void:
	var a := quad.y * grid + quad.x
	var b := a + grid
	var c := b + 1
	var d := a + 1
	# From p over q to r, or straight from p to q.
	var p := a
	var q := c
	var r := -1
	var far := 0.0
	var near := 0.0
	if x == 0 or x == n:
		p = a if x == 0 else d
		q = b if x == 0 else c
		far = float(z) / n
	elif z == 0 or z == n:
		p = a if z == 0 else b
		q = d if z == 0 else c
		far = float(x) / n
	else:
		q = d if x >= z else b
		r = c
		far = float(maxi(x, z)) / n
		near = float(mini(x, z)) / n
	var height := lerpf(sheet.positions[p].y, sheet.positions[q].y, far)
	var normal := sheet.normals[p].lerp(sheet.normals[q], far)
	var color := sheet.colors[p].lerp(sheet.colors[q], far)
	if r >= 0:
		height += near * (sheet.positions[r].y - sheet.positions[q].y)
		normal += near * (sheet.normals[r] - sheet.normals[q])
		color += (sheet.colors[r] - sheet.colors[q]) * near
	normal = normal.normalized()
	if slope != Vector2.ZERO:
		normal = Vector3(normal.x / normal.y - slope.x, 1.0, normal.z / normal.y - slope.y).normalized()
	var at := Vector3(float(quad.x * n + x) / n * step, height + shape.x, float(quad.y * n + z) / n * step)
	sheet.positions.append(at)
	sheet.normals.append(normal)
	sheet.uvs.append((sheet.origin + Vector2(at.x, at.z)) / TerrainMeshBuilder.UV_TILING)
	sheet.uv2s.append(Vector2(color.r, color.g))
	sheet.colors.append(color)
	for value: float in [shape.y, shape.z, shape.w, 0.0]:
		sheet.ground.append(value)


## The skirt below a divided edge on the border of a chunk. The skirt of the coarse quad
## would stand up out of the dip; skipped_skirts() leaves it out.
static func _skirts(n: int, sheet: Sheet, quad: Vector2i, start: int, quads: int, boundary: int, base_y: float) -> void:
	for side: Array in _border(quad, quads, n):
		var outward: Vector3 = side[2]
		var row := sheet.positions.size()
		for i in n + 1:
			var source: int = start + int(side[3]) + i * int(side[4])
			var top := sheet.positions[source]
			var low := base_y if (boundary & int(side[0])) != 0 else top.y - TerrainMeshBuilder.SKIRT_DEPTH
			for height: float in [top.y, minf(low, top.y - 0.01)]:
				sheet.positions.append(Vector3(top.x, height, top.z))
				sheet.normals.append(outward)
				sheet.uvs.append(Vector2((top.x if int(side[4]) == 1 else top.z) / TerrainMeshBuilder.UV_TILING, top.y))
				sheet.uv2s.append(sheet.uv2s[source])
				sheet.colors.append(sheet.colors[source])
				for value in 4:
					sheet.ground.append(0.0)
		for i in range(row, row + n * 2, 2):
			TerrainMeshBuilder.add_facing(sheet.indices, sheet.positions, i, i + 1, i + 2, outward)
			TerrainMeshBuilder.add_facing(sheet.indices, sheet.positions, i + 2, i + 1, i + 3, outward)


## The sides of a quad that lie on the border of its chunk: [side bit, position along the
## side, outward normal, first fine vertex, stride].
static func _border(quad: Vector2i, quads: int, n: int) -> Array:
	var out := []
	if quad.y == 0:
		out.append([TerrainMeshBuilder.SIDE_NORTH, quad.x, Vector3.FORWARD, 0, 1])
	if quad.x == quads - 1:
		out.append([TerrainMeshBuilder.SIDE_EAST, quad.y, Vector3.RIGHT, n, n + 1])
	if quad.y == quads - 1:
		out.append([TerrainMeshBuilder.SIDE_SOUTH, quad.x, Vector3.BACK, n * (n + 1), 1])
	if quad.x == 0:
		out.append([TerrainMeshBuilder.SIDE_WEST, quad.y, Vector3.LEFT, 0, n + 1])
	return out


## Vector2i(side bit, position) of the coarse skirt pieces that _skirts() replaces.
static func skipped_skirts(plan: Dictionary, quads: int) -> Dictionary:
	var out := {}
	for quad: Vector2i in plan.get("recipes", {}):
		for side: Array in _border(quad, quads, 1):
			out[Vector2i(side[0], side[1])] = true
	return out
