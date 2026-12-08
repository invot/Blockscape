class_name FloorData
extends Resource
## One storey of an exterior shell: a set of walls plus the slab derived from the
## wall graph's outer boundary. A floor with dangling ends has no slab, which is
## legal while editing and blocks placement with "Close the outer walls".
## skills/05-building-editor.md §2.
##
## The slab is the wall *centreline* polygon; walls are half a thickness either
## side of it, so the floor meets the wall faces with no visible gap.

const WELD_TOLERANCE := 0.12
const MIN_CEILING := 2.6
const MAX_CEILING := 6.0
const ARC_STEPS := WallSegment.ARC_SEGMENTS
const MAX_WALLS := 256

@export var floor_index := 0
@export_range(MIN_CEILING, MAX_CEILING, 0.05) var ceiling_height := 3.2
## Saved wall list. Use add_wall()/remove_wall() so the slab listener and dirty
## flag stay in step; a raw write is still repaired by ensure_slab_current().
@export var walls: Array[WallSegment] = []

## Cached outer boundary, refreshed by rebuild_slab(). WallSegment edit setters
## mark this floor dirty through geometry_changed; a read also compares the exact
## wall geometry and repairs the snapshot, so no price or mesh can use a stale
## loop. compute_slab_polygon() stays the pure walk.
@export var slab_polygon := PackedVector2Array()

var _slab_source := PackedFloat64Array()
var _slab_dirty := false


## Outer boundary of the welded wall graph, CCW. Pure: never mutates this floor.
## Returns an empty polygon when the graph is open (a dangling end) or not simple.
func compute_slab_polygon() -> PackedVector2Array:
	var polylines: Array[PackedVector2Array] = []
	for wall in walls:
		if wall == null or wall.chord_length() < 0.01:
			continue
		polylines.append(wall.polyline(ARC_STEPS))
	if polylines.is_empty():
		return PackedVector2Array()

	# Weld every sampled point onto the first node within tolerance. Array[Vector2]
	# (not PackedVector2Array): packed arrays are passed by value, so the indexer
	# below could not append to the caller's list.
	var nodes: Array[Vector2] = []
	var polylines_by_node: Array = []
	for polyline in polylines:
		var indices: Array[int] = []
		for point in polyline:
			indices.append(_node_index(nodes, point))
		polylines_by_node.append(indices)

	# Split every wall segment at any node lying on it, so a partition that ends
	# against the middle of an exterior wall is a junction, not a dangling end.
	var edges: Array[Vector2i] = []
	var seen_edges: Dictionary = {}
	for indices in polylines_by_node:
		for i in (indices as Array).size() - 1:
			var chain := _split_at_nodes(nodes, int(indices[i]), int(indices[i + 1]))
			for k in chain.size() - 1:
				_add_edge(chain[k], chain[k + 1], seen_edges, edges)
	if edges.size() < 3:
		return PackedVector2Array()

	# Outgoing half-edges per node. A degree-1 node is a dangling wall end.
	var outgoing: Dictionary = {}
	for i in edges.size():
		var edge := edges[i]
		_add_outgoing(outgoing, edge.x, 2 * i)
		_add_outgoing(outgoing, edge.y, 2 * i + 1)
	for node in outgoing.keys():
		if (outgoing[node] as Array).size() < 2:
			return PackedVector2Array()

	var half_edge_count := edges.size() * 2
	var next_edge: Array[int] = []
	next_edge.resize(half_edge_count)
	var from_node: Array[int] = []
	from_node.resize(half_edge_count)
	var to_node: Array[int] = []
	to_node.resize(half_edge_count)
	for i in edges.size():
		from_node[2 * i] = edges[i].x
		to_node[2 * i] = edges[i].y
		from_node[2 * i + 1] = edges[i].y
		to_node[2 * i + 1] = edges[i].x

	# At the head of each half-edge, continue with the outgoing edge that is
	# immediately clockwise from the reverse edge. That keeps the face on the
	# left, so a loop traces counter-clockwise.
	for half in half_edge_count:
		var head := to_node[half]
		var tail := from_node[half]
		var reverse_angle := (nodes[tail] - nodes[head]).angle()
		var best := -1
		var best_delta := INF
		for candidate in outgoing[head]:
			var candidate_head := to_node[candidate]
			if candidate_head == tail:
				continue
			var angle := (nodes[candidate_head] - nodes[head]).angle()
			var delta := fposmod(reverse_angle - angle, TAU)
			if delta <= 0.000001:
				continue
			if delta < best_delta:
				best_delta = delta
				best = candidate
		next_edge[half] = best

	var visited: Dictionary = {}
	var best_area := 0.0
	var best_loop := PackedVector2Array()
	for start_half in half_edge_count:
		if visited.has(start_half) or next_edge[start_half] < 0:
			continue
		var loop := PackedVector2Array()
		var current := start_half
		var guard := 0
		while guard <= half_edge_count:
			guard += 1
			if visited.has(current):
				break
			visited[current] = true
			loop.append(nodes[from_node[current]])
			var following := next_edge[current]
			if following < 0:
				break
			current = following
			if current == start_half:
				break
		if loop.size() < 3:
			continue
		var area := absf(Geom2D.signed_area(loop))
		if area > best_area:
			best_area = area
			best_loop = loop

	if best_loop.size() < 3:
		return PackedVector2Array()
	if not Geom2D.is_simple(best_loop):
		return PackedVector2Array()
	return Geom2D.to_ccw(best_loop)


## True when slab_polygon was rebuilt from exactly the current wall geometry.
## A wall-less floor must also have an empty snapshot: a legacy .tres can carry
## an inherited polygon that no walk of this floor produced.
func is_slab_current() -> bool:
	if _slab_dirty:
		return false
	if _slab_source != _wall_geometry():
		return false
	return not walls.is_empty() or slab_polygon.is_empty()


## True when a wall edit was marked dirty and no rebuild or read has repaired it.
func is_slab_dirty() -> bool:
	return _slab_dirty


## Mark the slab stale. The WallSegment setters do this through geometry_changed;
## a bulk editor that writes wall fields directly can call this itself.
func invalidate_slab() -> void:
	_slab_dirty = true


## Rebuild now at the end of a wall edit gesture. A later read would do the same
## lazily; this makes the commit explicit and clears the dirty flag. False when
## the shell is open.
func commit_wall_edit() -> bool:
	return rebuild_slab()


## Repair the cache in place when a wall edit or a raw wall write left it stale.
## True when this floor has a closed slab of its own; an empty upper floor is
## false and BuildingBlueprint supplies floor 0.
func ensure_slab_current() -> bool:
	if not is_slab_current():
		rebuild_slab()
	return not slab_polygon.is_empty()


## Refresh slab_polygon from the wall graph and connect any new wall's edit
## signal. False when the shell is open.
func rebuild_slab() -> bool:
	_track_walls()
	slab_polygon = compute_slab_polygon()
	_slab_source = _wall_geometry()
	_slab_dirty = false
	return not slab_polygon.is_empty()


## Endpoints and arc bulge are every input the slab walk reads; thickness,
## height and openings do not move the centreline boundary.
func _wall_geometry() -> PackedFloat64Array:
	var data := PackedFloat64Array()
	for wall in walls:
		if wall == null:
			continue
		data.append(wall.start_pt.x)
		data.append(wall.start_pt.y)
		data.append(wall.end_pt.x)
		data.append(wall.end_pt.y)
		data.append(wall.arc_bulge)
	return data


func set_ceiling_height(value: float) -> void:
	ceiling_height = clampf(value, MIN_CEILING, MAX_CEILING)
	for wall in walls:
		if wall != null:
			wall.height = ceiling_height


func add_wall(a: Vector2, b: Vector2, material: StringName = &"brick", thickness: float = 0.2) -> WallSegment:
	var wall := WallSegment.new()
	wall.set_endpoints(a, b)
	wall.height = ceiling_height
	wall.thickness = clampf(thickness, WallSegment.MIN_THICKNESS, WallSegment.MAX_THICKNESS)
	wall.material_id = material
	walls.append(wall)
	_track_walls()
	invalidate_slab()
	return wall


## Remove a wall without leaving a stale listener behind; the slab is now stale.
func remove_wall(wall: WallSegment) -> bool:
	var index := walls.find(wall)
	if index < 0:
		return false
	if wall != null and wall.geometry_changed.is_connected(_on_wall_geometry_changed):
		wall.geometry_changed.disconnect(_on_wall_geometry_changed)
	walls.remove_at(index)
	invalidate_slab()
	return true


func _on_wall_geometry_changed() -> void:
	invalidate_slab()


## Connect every wall's edit signal exactly once. Called when walls enter the
## floor and by rebuild_slab(), which also repairs a duplicated blueprint.
func _track_walls() -> void:
	for wall in walls:
		if wall != null and not wall.geometry_changed.is_connected(_on_wall_geometry_changed):
			wall.geometry_changed.connect(_on_wall_geometry_changed)


## Four walls around a plan-space rectangle (x, z). Used by the stock library and
## the studio's starter shell; every corner lands on the structural grid.
func rect_walls(rect: Rect2, material: StringName = &"brick", thickness: float = 0.2) -> void:
	add_wall(Vector2(rect.position.x, rect.position.y), Vector2(rect.end.x, rect.position.y), material, thickness)
	add_wall(Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x, rect.end.y), material, thickness)
	add_wall(Vector2(rect.end.x, rect.end.y), Vector2(rect.position.x, rect.end.y), material, thickness)
	add_wall(Vector2(rect.position.x, rect.end.y), Vector2(rect.position.x, rect.position.y), material, thickness)


func wall_area() -> float:
	var total := 0.0
	for wall in walls:
		if wall != null:
			total += wall.wall_area()
	return total


func footprint_area() -> float:
	return absf(Geom2D.signed_area(compute_slab_polygon()))


## Pull near-coincident endpoints onto one shared point. Two walls sharing a
## corner stay welded when one is dragged by less than `tolerance`.
## Returns the number of endpoints moved.
func weld_endpoints(tolerance: float = WELD_TOLERANCE) -> int:
	var canonical: Array[Vector2] = []
	var moved := 0
	for wall in walls:
		if wall == null:
			continue
		var endpoints: Array[Vector2] = [wall.start_pt, wall.end_pt]
		for which in 2:
			var point := endpoints[which]
			var target := point
			for existing in canonical:
				if point.distance_to(existing) <= tolerance:
					target = existing
					break
			if target == point:
				canonical.append(point)
				continue
			var original := point
			if which == 0:
				wall.start_pt = target
			else:
				wall.end_pt = target
			if wall.chord_length() < WallSegment.MIN_LENGTH:
				if which == 0:
					wall.start_pt = original
				else:
					wall.end_pt = original
			else:
				moved += 1
			canonical.append(target)
	if moved > 0:
		invalidate_slab()
	return moved


func opening_count(kind_name: String = "") -> int:
	var total := 0
	for wall in walls:
		if wall != null:
			total += wall.opening_count(kind_name)
	return total


func validate() -> bool:
	if floor_index < 0:
		return false
	if ceiling_height < MIN_CEILING or ceiling_height > MAX_CEILING:
		return false
	if walls.size() > MAX_WALLS:
		return false
	for wall in walls:
		if wall == null or not wall.validate():
			return false
		if wall.height > ceiling_height + 0.0001:
			return false
	return true


func clone() -> FloorData:
	var copy := FloorData.new()
	copy.floor_index = floor_index
	copy.ceiling_height = ceiling_height
	copy.slab_polygon = slab_polygon
	copy._slab_source = _slab_source
	copy._slab_dirty = _slab_dirty
	for wall in walls:
		if wall != null:
			copy.walls.append(wall.duplicate_wall())
	copy._track_walls()
	return copy


func to_dict() -> Dictionary:
	var wall_list: Array[Dictionary] = []
	for wall in walls:
		if wall == null:
			continue
		var opening_list: Array[Dictionary] = []
		for opening in wall.openings:
			opening_list.append((opening as Dictionary).duplicate(true))
		wall_list.append({
			"start": [wall.start_pt.x, wall.start_pt.y],
			"end": [wall.end_pt.x, wall.end_pt.y],
			"kind": WallSegment.Kind.keys()[wall.kind],
			"height": wall.height,
			"thickness": wall.thickness,
			"material_id": String(wall.material_id),
			"arc_bulge": wall.arc_bulge,
			"openings": opening_list,
		})
	return {
		"floor_index": floor_index,
		"ceiling_height": ceiling_height,
		"walls": wall_list,
	}


## Strict: every field is checked and a single bad wall refuses the floor.
static func from_dict(data: Dictionary) -> FloorData:
	var floor_data := FloorData.new()
	floor_data.floor_index = int(data.get("floor_index", 0))
	floor_data.ceiling_height = float(data.get("ceiling_height", 3.2))
	if floor_data.floor_index < 0 or floor_data.floor_index > 64:
		return null
	if floor_data.ceiling_height < MIN_CEILING or floor_data.ceiling_height > MAX_CEILING:
		return null

	var walls_in: Variant = data.get("walls", [])
	if not (walls_in is Array):
		return null
	if (walls_in as Array).size() > MAX_WALLS:
		return null
	for raw in walls_in:
		if not (raw is Dictionary):
			return null
		var wall := _wall_from_dict(raw as Dictionary)
		if wall == null:
			return null
		floor_data.walls.append(wall)

	for wall in floor_data.walls:
		if wall.height <= 0.0:
			wall.height = floor_data.ceiling_height
	floor_data.rebuild_slab()
	return floor_data


static func _wall_from_dict(data: Dictionary) -> WallSegment:
	var start: Variant = data.get("start")
	var end: Variant = data.get("end")
	if not (start is Array) or not (end is Array):
		return null
	if (start as Array).size() != 2 or (end as Array).size() != 2:
		return null
	var a := Vector2(float((start as Array)[0]), float((start as Array)[1]))
	var b := Vector2(float((end as Array)[0]), float((end as Array)[1]))
	if not (is_finite(a.x) and is_finite(a.y) and is_finite(b.x) and is_finite(b.y)):
		return null

	var wall := WallSegment.new()
	wall.set_endpoints(a, b)
	wall.height = float(data.get("height", 3.2))
	wall.thickness = float(data.get("thickness", 0.2))
	var material := StringName(str(data.get("material_id", "brick")))
	wall.material_id = material
	wall.arc_bulge = clampf(float(data.get("arc_bulge", 0.0)), -WallSegment.MAX_ARC_BULGE, WallSegment.MAX_ARC_BULGE)
	var kind_text := str(data.get("kind", "STRAIGHT")).to_upper()
	match kind_text:
		"ARC":
			wall.kind = WallSegment.Kind.ARC
		"DIAGONAL":
			wall.kind = WallSegment.Kind.DIAGONAL
		_:
			wall.kind = WallSegment.Kind.STRAIGHT
	wall.refresh_kind()

	var openings_in: Variant = data.get("openings", [])
	if not (openings_in is Array):
		return null
	if (openings_in as Array).size() > 16:
		return null
	for raw in openings_in:
		if not (raw is Dictionary):
			return null
		var opening := (raw as Dictionary).duplicate(true)
		wall.openings.append(opening)

	if not wall.validate():
		return null
	return wall


static func _add_outgoing(table: Dictionary, node: int, half_edge: int) -> void:
	if not table.has(node):
		table[node] = Array([], TYPE_INT, "", null)
	(table[node] as Array).append(half_edge)


static func _add_edge(a: int, b: int, seen: Dictionary, edges: Array[Vector2i]) -> void:
	if a == b:
		return
	var key := Vector2i(mini(a, b), maxi(a, b))
	if seen.has(key):
		return
	seen[key] = true
	edges.append(Vector2i(a, b))


## Node indices between `a` and `b` that lie on the segment, ordered from `a`.
## Used to honour T-junctions: a wall ending mid-wall splits the host edge.
static func _split_at_nodes(nodes: Array[Vector2], a: int, b: int) -> Array[int]:
	var chain: Array[int] = [a]
	if a == b:
		return chain
	var start := nodes[a]
	var end := nodes[b]
	var low := Vector2(minf(start.x, end.x), minf(start.y, end.y)) - Vector2(WELD_TOLERANCE, WELD_TOLERANCE)
	var high := Vector2(maxf(start.x, end.x), maxf(start.y, end.y)) + Vector2(WELD_TOLERANCE, WELD_TOLERANCE)
	var interior: Array[int] = []
	for n in nodes.size():
		if n == a or n == b:
			continue
		var point := nodes[n]
		if point.x < low.x or point.x > high.x or point.y < low.y or point.y > high.y:
			continue
		if point.distance_to(start) <= WELD_TOLERANCE or point.distance_to(end) <= WELD_TOLERANCE:
			continue
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, start, end)) > WELD_TOLERANCE:
			continue
		interior.append(n)
	# Insertion sort by distance from `a`; a segment usually gains zero or one node.
	for i in range(1, interior.size()):
		var value := interior[i]
		var j := i - 1
		while j >= 0 and start.distance_to(nodes[interior[j]]) > start.distance_to(nodes[value]):
			interior[j + 1] = interior[j]
			j -= 1
		interior[j + 1] = value
	chain.append_array(interior)
	chain.append(b)
	return chain


## Mutates `nodes` (a reference type) and returns the index of the welded point.
static func _node_index(nodes: Array[Vector2], point: Vector2) -> int:
	for i in nodes.size():
		if nodes[i].distance_to(point) <= WELD_TOLERANCE:
			return i
	nodes.append(point)
	return nodes.size() - 1
