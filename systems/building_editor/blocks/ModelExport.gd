extends RefCounted
## The building as a closed model for a slicer: the drawn mesh is filled into small cubes
## and only the outside of that solid is written, as binary STL, 180 mm long.

const CELL := 0.1
const LENGTH_MM := 180.0
const DIR := "user://exports"


static func save(plan: BlockPlan) -> String:
	var mesh := BlockMeshBuilder.build(plan, Vector2.ZERO)
	var solid := voxels(mesh, plan)
	if solid.is_empty():
		return ""
	var triangles := shell(solid)
	DirAccess.make_dir_recursive_absolute(DIR)
	var stem := plan.name.validate_filename().strip_edges()
	var path := "%s/%s-%d.stl" % [DIR, stem if stem != "" else "building", int(Time.get_unix_time_from_system())]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	var low := Vector3.INF
	var high := -Vector3.INF
	for point in triangles:
		low = low.min(point)
		high = high.max(point)
	var scale := LENGTH_MM / maxf(maxf(high.x - low.x, high.z - low.z), CELL)
	var header := PackedByteArray()
	header.resize(80)
	file.store_buffer(header)
	file.store_32(triangles.size() / 3)
	for i in range(0, triangles.size(), 3):
		# Printers stand Z up.
		var corners: Array[Vector3] = []
		for k in 3:
			var p := (triangles[i + k] - low) * scale
			corners.append(Vector3(p.x, (high.z - low.z) * scale - p.z, p.y))
		var normal := (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized()
		for v: Vector3 in [normal, corners[0], corners[1], corners[2]]:
			file.store_float(v.x)
			file.store_float(v.y)
			file.store_float(v.z)
		file.store_16(0)
	return path


## Every small cube the mesh passes through, plus the inside of each part's walls.
static func voxels(mesh: ArrayMesh, plan: BlockPlan) -> Dictionary:
	var out: Dictionary = {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var index: Variant = arrays[Mesh.ARRAY_INDEX]
		var count: int = (index as PackedInt32Array).size() if index != null else points.size()
		for i in range(0, count - 2, 3):
			var a := points[index[i] if index != null else i]
			var b := points[index[i + 1] if index != null else i + 1]
			var c := points[index[i + 2] if index != null else i + 2]
			var steps := maxi(1, ceili(maxf(maxf(a.distance_to(b), b.distance_to(c)), c.distance_to(a)) / (CELL * 0.7)))
			for u in steps + 1:
				for v in steps + 1 - u:
					var p := a + (b - a) * (float(u) / steps) + (c - a) * (float(v) / steps)
					if p.y >= -0.001:
						out[Vector3i((p / CELL).floor())] = true
	# Set in from the faces, so windows stay sunk into the walls.
	for mass in plan.masses:
		var area := BlockMass.area(mass).grow(-0.25)
		var low := plan.level_base(int(mass["base"]))
		var high := plan.level_base(int(mass["base"]) + int(mass["floors"])) - 0.1
		for x in range(floori(area.position.x / CELL), floori(area.end.x / CELL) + 1):
			for z in range(floori(area.position.y / CELL), floori(area.end.y / CELL) + 1):
				for y in range(floori(low / CELL), floori(high / CELL) + 1):
					out[Vector3i(x, y, z)] = true
	return out


## The faces between a filled cube and an empty one, counter-clockwise seen from outside.
static func shell(solid: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var sides: Array = [
		[Vector3i.RIGHT, [Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(1, 0, 1)]],
		[Vector3i.LEFT, [Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0)]],
		[Vector3i.UP, [Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0)]],
		[Vector3i.DOWN, [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1)]],
		[Vector3i.BACK, [Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1)]],
		[Vector3i.FORWARD, [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 0, 0)]],
	]
	for cube: Vector3i in solid:
		for side: Array in sides:
			if solid.has(cube + (side[0] as Vector3i)):
				continue
			var corners: Array = side[1]
			for k: int in [0, 1, 2, 0, 2, 3]:
				out.append((Vector3(cube) + (corners[k] as Vector3)) * CELL)
	return out
