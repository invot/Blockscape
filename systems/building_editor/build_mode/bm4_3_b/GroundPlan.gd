extends RefCounted
## Build mode BM4.3: where a block plan covers the lawn, in plan metres.

const ShellGround := preload("res://systems/building_editor/build_mode/bm4_3_b/ShellGround.gd")


## Outlines that may touch or overlap. `noted` holds the pieces GroundSink collected
## while the plan was drawn; without it they are worked out here.
static func outlines(plan: BlockPlan, noted: Variant = null) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if plan == null or plan.is_empty():
		return out
	var found := walls(plan)
	out.append_array(found)
	out.append_array(_beside(noted if noted != null else BlockMeshBuilder.ground_pieces(plan), found))
	return out


## What a finished building lays beside its footprint, in metres from its middle.
static func of_blueprint(blueprint: BuildingBlueprint) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if blueprint == null or blueprint.floors.is_empty():
		return out
	var middle := blueprint.footprint_centroid()
	var inside: Array[PackedVector2Array] = [blueprint.compute_footprint_polygon()]
	if not blueprint.blocks.is_empty():
		var plan := BlockPlan.from_dict(blueprint.blocks)
		if plan == null:
			return out
		for piece in _beside(BlockMeshBuilder.ground_pieces(plan), inside):
			out.append(Transform2D(0.0, -middle) * piece)
		return out
	var shell := ShellGround.new()
	BuildingShellBuilder.append_shell(blueprint, shell)
	inside[0] = Transform2D(0.0, -middle) * inside[0]
	return _beside(shell.ground, inside)


## The ground floor of a drawn shell and what lies beside it, in the shell's own metres.
static func of_shell(blueprint: BuildingBlueprint) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if blueprint == null or blueprint.compute_footprint_polygon().size() < 3:
		return out
	out.append(blueprint.compute_footprint_polygon())
	for piece in of_blueprint(blueprint):
		out.append(Transform2D(0.0, blueprint.footprint_centroid()) * piece)
	return out


## Steps that a wing has swallowed, and floors, add nothing.
static func _beside(pieces: Array, inside: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for piece: PackedVector2Array in pieces:
		if not inside.any(func(wall: PackedVector2Array) -> bool: return _holds(wall, piece)):
			out.append(piece)
	return out


## The outer walls on the ground, without a margin: plants may lean on the plinth.
static func walls(plan: BlockPlan) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var cells: Dictionary = {}
	for cell: Vector3i in plan.cells:
		if cell.y == 0 and not plan.in_tower(cell):
			cells[Vector2i(cell.x, cell.z)] = true
	while not cells.is_empty():
		var rect := _grow(cells)
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				cells.erase(Vector2i(x, z))
		var from := Vector2(BlockPlan.line(plan.xs, rect.position.x), BlockPlan.line(plan.zs, rect.position.y))
		var to := Vector2(BlockPlan.line(plan.xs, rect.end.x), BlockPlan.line(plan.zs, rect.end.y))
		out.append(corners(Rect2(from, to - from)))
	for mass in plan.masses:
		if mass["shape"] == "tower" and int(mass["base"]) == 0:
			out.append(BlockMeshBuilder.tower_corners(BlockMass.area(mass)))
	return out


## The widest run of cells from the first one, then as many equal rows as there are.
static func _grow(cells: Dictionary) -> Rect2i:
	var first: Vector2i = cells.keys().min()
	var size := Vector2i.ONE
	while cells.has(first + Vector2i(size.x, 0)):
		size.x += 1
	while range(size.x).all(func(i: int) -> bool: return cells.has(first + Vector2i(i, size.y))):
		size.y += 1
	return Rect2i(first, size)


static func _holds(wall: PackedVector2Array, piece: PackedVector2Array) -> bool:
	var middle := (piece[0] + piece[2]) * 0.5
	for corner in piece:
		# A hair inwards, so a floor that ends exactly at the wall counts as inside.
		var point := corner.move_toward(middle, 0.02)
		if not Geometry2D.is_point_in_polygon(point, wall):
			return false
	return true


static func corners(area: Rect2) -> PackedVector2Array:
	return PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])


## The straight way from the front door to the edge of `lot` (plan metres), as the garden
## lays it once the house is built. Empty when the door is not on the ground or the lot
## line is out of reach.
static func walk(plan: BlockPlan, lot: PackedVector2Array) -> PackedVector2Array:
	var none := PackedVector2Array()
	if plan == null or plan.is_empty() or lot.size() < 3:
		return none
	var door := plan.auto_door()
	var cell := Vector3i(door.x, door.y, door.z)
	if door.y != 0 or not plan.has(cell):
		return none
	var frame := BlockMeshBuilder.wall_frame(plan, Vector2.ZERO, cell, door.w)
	var width := BlockMeshBuilder.face_width(plan, cell, door.w)
	var at := frame * Vector3(float(plan.opening_at(cell, door.w, &"door").get("at", width * 0.5)), 0.0, 0.0)
	var from := Vector2(at.x, at.z)
	var out := Vector2(BlockPlan.DIRS[door.w])
	var nearest := 100.0
	for i in lot.size():
		var hit: Variant = Geometry2D.segment_intersects_segment(from, from + out * 100.0, lot[i], lot[(i + 1) % lot.size()])
		if hit is Vector2:
			nearest = minf(nearest, from.distance_to(hit))
	return PackedVector2Array([from, from + out * nearest]) if nearest >= 0.5 and nearest <= 35.0 else none


## The same outlines where the plan stands in the world.
static func placed(shapes: Array[PackedVector2Array], at: Transform3D) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for shape in shapes:
		var moved := PackedVector2Array()
		for point in shape:
			var spot := at * Vector3(point.x, 0.0, point.y)
			moved.append(Vector2(spot.x, spot.z))
		out.append(moved)
	return out


## As the ground cover takes them. Plants may stand right at a wall, only lower.
static func clearance(outlines_there: Array[PackedVector2Array]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for outline in outlines_there:
		out.append({"polygon": outline, "margin": 0.04, "fringe": 0.3})
	return out
