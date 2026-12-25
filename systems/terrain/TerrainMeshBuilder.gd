class_name TerrainMeshBuilder
extends RefCounted
## Builds one chunk's ArrayMesh from the canvas heightmap (skills/02-terrain.md §2).
##
## Vertex attributes: POSITION (chunk-local), NORMAL (from central differences),
## UV = plan position / 8 (world-space tiling), UV2 = the two-channel splat pair,
## COLOR = the full RGBA splat (Godot's UV2 is a vec2, so four weights cannot ride
## on it alone; the surface shader reads COLOR and the mesh still carries UV2), and
## TANGENT written directly (see tangent_for(): UV is linear in world space, so the
## frame is a constant and generate_tangents() would only cost a vertex split).
##
## Every chunk carries a vertical skirt around its perimeter: neighbouring chunks
## sample the same heightmap so they agree exactly, but the skirt closes any
## hairline seam at a grazing angle instead of showing sky through it. Sides on the
## district boundary are the world's rim instead: walls down to one flat base.

const UV_TILING := 8.0
const SKIRT_DEPTH := 2.0
## The district rim's flat bottom sits this far below the deepest allowed dig.
const BASE_BELOW_MIN := 4.0
const SIDE_NORTH := 1
const SIDE_EAST := 2
const SIDE_SOUTH := 4
const SIDE_WEST := 8


static func build_chunk(canvas: TerrainCanvas, chunk_x: int, chunk_z: int) -> ArrayMesh:
	return to_mesh(compose(collect(canvas, chunk_x, chunk_z)))


## Everything compose() needs, as copies: it may run on a worker thread while the ground
## changes. {} when there is nothing to build.
static func collect(canvas: TerrainCanvas, chunk_x: int, chunk_z: int) -> Dictionary:
	if canvas == null or canvas.config == null:
		return {}
	var quads := canvas.get_chunk_quads()
	if quads <= 0:
		return {}
	var step := canvas.get_quad_spacing()
	var origin := canvas.get_chunk_origin(chunk_x, chunk_z)
	var grid := quads + 1

	# One bilinear sample per lattice vertex, plus a one-ring pad outside the chunk.
	# Normals are central differences over the two neighbouring lattice heights, so a
	# border vertex keeps the FULL slope: clamping the difference at the edge halves
	# it and paints a lighter 1-vertex band along every 50 m chunk seam. The pad also
	# makes neighbouring chunks sample the same world points, so their border normals
	# agree exactly. 1 225 samples, still inside the 2 ms rebuild budget.
	var padded := grid + 2
	var lattice := PackedFloat32Array()
	lattice.resize(padded * padded)
	var vertex := 0
	for row in padded:
		for column in padded:
			var world := origin + Vector2(float(column - 1) * step, float(row - 1) * step)
			lattice[vertex] = canvas.get_height_at(world.x, world.y) + canvas.relief.bed_vertex(Vector2i(chunk_x * quads + column - 1, chunk_z * quads + row - 1))
			vertex += 1

	var splats := PackedColorArray() # empty: DEFAULT_SPLAT everywhere
	if not canvas.is_splat_uniform():
		for row in grid:
			for column in grid:
				var world := origin + Vector2(float(column) * step, float(row) * step)
				splats.append(canvas.get_splat_at(world.x, world.y))

	var last_chunk := canvas.config.chunk_count - 1
	var boundary := 0
	if chunk_z == 0:
		boundary |= SIDE_NORTH
	if chunk_x == last_chunk:
		boundary |= SIDE_EAST
	if chunk_z == last_chunk:
		boundary |= SIDE_SOUTH
	if chunk_x == 0:
		boundary |= SIDE_WEST
	return {"chunk": Vector2i(chunk_x, chunk_z), "quads": quads, "step": step, "origin": origin, "lattice": lattice,
		"splats": splats, "boundary": boundary, "base_y": canvas.get_min_height() - BASE_BELOW_MIN,
		"paths": ReliefMesh.prepare(canvas.relief, Vector2i(chunk_x, chunk_z) * quads, quads, step)}


## The surface arrays of a chunk. Reads nothing but `job`.
static func compose(job: Dictionary) -> Array:
	if job.is_empty():
		return []
	var quads: int = job["quads"]
	var step: float = job["step"]
	var origin: Vector2 = job["origin"]
	var lattice: PackedFloat32Array = job["lattice"]
	var splats: PackedColorArray = job["splats"]
	var paths: Dictionary = job["paths"]
	var open: Dictionary = paths.get("open", {})
	var grid := quads + 1
	var padded := grid + 2
	var vertex_count := grid * grid

	var sheet := ReliefMesh.Sheet.new()
	sheet.origin = origin
	sheet.positions.resize(vertex_count)
	sheet.normals.resize(vertex_count)
	sheet.uvs.resize(vertex_count)
	sheet.uv2s.resize(vertex_count)
	sheet.colors.resize(vertex_count)
	var positions := sheet.positions
	var normals := sheet.normals
	var uvs := sheet.uvs
	var uv2s := sheet.uv2s
	var colors := sheet.colors
	var vertex := 0
	for row in grid:
		for column in grid:
			var world := origin + Vector2(float(column) * step, float(row) * step)
			var splat := TerrainCanvas.DEFAULT_SPLAT if splats.is_empty() else splats[vertex]
			var centre := (row + 1) * padded + (column + 1)
			var left := lattice[centre - 1]
			var right := lattice[centre + 1]
			var back := lattice[centre - padded]
			var front := lattice[centre + padded]
			var normal := Vector3(left - right, 2.0 * step, back - front)
			positions[vertex] = Vector3(float(column) * step, lattice[centre], float(row) * step)
			normals[vertex] = normal.normalized() if normal.length_squared() > 0.000001 else Vector3.UP
			uvs[vertex] = world / UV_TILING
			uv2s[vertex] = Vector2(splat.r, splat.g)
			colors[vertex] = splat
			vertex += 1

	var indices := PackedInt32Array()
	indices.resize((quads * quads - open.size()) * 6)
	var index := 0
	for row in quads:
		for column in quads:
			if open.has(Vector2i(column, row)):
				continue # finely divided, see ReliefMesh
			var a := row * grid + column
			var b := a + grid
			var c := b + 1
			var d := a + 1
			# Quad ordered (x0,z0), (x0,z1), (x1,z1), (x1,z0), split on the a–c diagonal:
			# a,b,c / c,d,a. The other half is c,d,b (or c,b,a); any of the two-triangle
			# pairs covers the square exactly once. upward_indices() fixes the winding.
			indices[index] = a
			indices[index + 1] = b
			indices[index + 2] = c
			indices[index + 3] = c
			indices[index + 4] = d
			indices[index + 5] = a
			index += 6

	sheet.indices = Geom2D.upward_indices(positions, indices)
	append_skirt(positions, normals, uvs, uv2s, colors, sheet.indices, grid, step, job["boundary"], job["base_y"],
		ReliefMesh.skipped_skirts(paths, quads))
	if not open.is_empty():
		sheet.ground.resize(positions.size() * 4)
		ReliefMesh.append(paths, sheet, grid, step, job["boundary"], job["base_y"])

	# One add_surface_from_arrays() call instead of ~9 000 SurfaceTool calls: the
	# rebuild budget is 2 ms (skills/02 §7) and every attribute is already built.
	var tangents := PackedFloat32Array()
	tangents.resize(positions.size() * 4)
	for i in positions.size():
		var tangent := tangent_for(normals[i])
		tangents[i * 4] = tangent.x
		tangents[i * 4 + 1] = tangent.y
		tangents[i * 4 + 2] = tangent.z
		tangents[i * 4 + 3] = tangent.w
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = sheet.indices
	if not sheet.ground.is_empty():
		arrays[Mesh.ARRAY_CUSTOM0] = sheet.ground
	return arrays


static func to_mesh(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if arrays.is_empty():
		return mesh
	var format := 0
	if arrays[Mesh.ARRAY_CUSTOM0] != null:
		format = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)

	# The skill's guard, run on the arrays we just built instead of re-reading the
	# finished mesh (surface_get_arrays() copies every attribute).
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if not Geom2D.faces_up(positions[indices[0]], positions[indices[1]], positions[indices[2]]):
		push_error("TerrainMeshBuilder: a chunk faces down after correction.")
	return mesh


## TANGENT as (x, y, z, binormal_sign): T = +X projected onto the vertex's tangent
## plane and B = +Z, which is exactly the frame generate_tangents() derives from
## UV = world / 8, without splitting vertices or a second pass.
static func tangent_for(normal: Vector3) -> Vector4:
	var tangent := Vector3.RIGHT - normal * normal.x
	if tangent.length_squared() < 0.000001:
		# A right- or left-facing skirt normal has no +X component left to project.
		tangent = Vector3.BACK - normal * normal.z
	tangent = tangent.normalized()
	return Vector4(tangent.x, tangent.y, tangent.z, -1.0)


## Vertical walls around the chunk perimeter, one per side, axis-aligned normals.
##
## A side on the district boundary is the visible rim of the world: it drops to
## base_y (a constant below the deepest dig), so the bottom edge is one straight
## line whatever the terrain above does. Interior sides only need a seam skirt
## SKIRT_DEPTH deep. Wall vertices are their own (never shared with the surface)
## so the top edge is crisp, and carry UV = (along-edge metres, surface height) /
## (UV_TILING, 1): the shader reads UV.y as the height of the ground above to lay
## the topsoil band and strata down from it.
static func append_skirt(
	positions: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	uv2s: PackedVector2Array,
	colors: PackedColorArray,
	indices: PackedInt32Array,
	grid: int,
	step: float,
	boundary_sides: int = 0,
	base_y: float = -INF,
	skip: Dictionary = {}
) -> void:
	var last := grid - 1
	# side: [first vertex, stride along the side, outward normal, side bit]
	var sides := [
		[0, 1, Vector3(0.0, 0.0, -1.0), SIDE_NORTH],
		[last, grid, Vector3(1.0, 0.0, 0.0), SIDE_EAST],
		[last * grid, 1, Vector3(0.0, 0.0, 1.0), SIDE_SOUTH],
		[0, grid, Vector3(-1.0, 0.0, 0.0), SIDE_WEST],
	]
	for side in sides:
		var first: int = side[0]
		var stride: int = side[1]
		var outward: Vector3 = side[2]
		var on_boundary := (boundary_sides & int(side[3])) != 0 and base_y > -INF
		var start := positions.size()
		for i in grid:
			var source := first + i * stride
			var top := positions[source]
			var bottom_y := base_y if on_boundary else top.y - SKIRT_DEPTH
			bottom_y = minf(bottom_y, top.y - 0.01)
			var along := (top.x if stride == 1 else top.z)
			var wall_uv := Vector2(along / UV_TILING, top.y)
			var wall_color := colors[source]
			positions.append(top)
			normals.append(outward)
			uvs.append(wall_uv)
			uv2s.append(uv2s[source])
			colors.append(wall_color)
			positions.append(Vector3(top.x, bottom_y, top.z))
			normals.append(outward)
			uvs.append(wall_uv)
			uv2s.append(uv2s[source])
			colors.append(wall_color)
		for i in grid - 1:
			if skip.has(Vector2i(int(side[3]), i)):
				continue # ReliefMesh lays a finer one
			var top_a := start + i * 2
			var bottom_a := top_a + 1
			var top_b := top_a + 2
			var bottom_b := top_a + 3
			add_facing(indices, positions, top_a, bottom_a, top_b, outward)
			add_facing(indices, positions, top_b, bottom_a, bottom_b, outward)


## Godot's front face is the one whose geometric normal is (c - a) × (b - a).
static func add_facing(
	indices: PackedInt32Array,
	positions: PackedVector3Array,
	a: int,
	b: int,
	c: int,
	outward: Vector3
) -> void:
	var normal := (positions[c] - positions[a]).cross(positions[b] - positions[a])
	if normal.dot(outward) >= 0.0:
		indices.append(a)
		indices.append(b)
		indices.append(c)
	else:
		indices.append(a)
		indices.append(c)
		indices.append(b)


## The guard from skills/02 §2: a chunk whose first triangle faces down is
## invisible from above and brutal to debug. Also used by the winding test.
static func first_triangle_faces_up(mesh: ArrayMesh) -> bool:
	if mesh == null or mesh.get_surface_count() == 0:
		return false
	var arrays := mesh.surface_get_arrays(0)
	var raw_vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
	var raw_indices: Variant = arrays[Mesh.ARRAY_INDEX]
	if not (raw_vertices is PackedVector3Array) or not (raw_indices is PackedInt32Array):
		return false
	var vertices: PackedVector3Array = raw_vertices
	var indices: PackedInt32Array = raw_indices
	if indices.size() < 3:
		return false
	return Geom2D.faces_up(vertices[indices[0]], vertices[indices[1]], vertices[indices[2]])
