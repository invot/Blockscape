class_name ExteriorShapeKernel
extends RefCounted
## BC1.1 — pure exterior footprint compiler for one story of the Building Creator.
##
## Plan space is Vector2(x, z). +Y is up in the world and never appears here.
## The compiler takes stable-ID blocks and drawn segments, unions blocks that
## intersect or share an edge, lets full walls complete the outline, suppresses
## buried and coincident walls, and returns canonical loops.
##
## Input (one story, value data only — no Resource references, no scene tree):
##   {"id": StringName, "kind": "block", "rect": Rect2}                       # resizable block
##   {"id": StringName, "kind": "wall"|"half_wall"|"fence", "start": Vector2, "end": Vector2}
##   optional: "thickness", "height" (carried through, never used for the footprint)
##
## Output keys (see compile()):
##   compiled, has_envelope, is_closed, area, bounds,
##   exterior_loops (CCW), courtyard_loops (CW), components, spans,
##   source_summary, open_spans, decorations, issues
##
## Rules that make the result readable:
## - A block is solid area. A full wall can bound a closed pocket (a wing) and
##   make it part of the envelope. Half walls and fences never bound anything.
## - Two blocks that share an edge span or overlap are one component. Two
##   blocks that touch at one point stay separate components (advisory issue).
## - A block edge, or a wall span, that lies inside solid area is interior. It
##   is reported through source_summary() and never becomes an exterior span, so
##   a coincident edge cannot produce a double wall.
## - Every exterior loop is counter-clockwise (Geom2D.signed_area() > 0) and
##   every courtyard loop is clockwise. Both start at their lexicographically
##   smallest vertex and are sorted by that vertex, so the same geometry always
##   produces the same arrays, in any input order.
##
## Pure: `compile()` never writes to `sources` and holds no state between calls.

const SOURCE_BLOCK := &"block"
const SOURCE_WALL := &"wall"
const SOURCE_HALF_WALL := &"half_wall"
const SOURCE_FENCE := &"fence"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

const ISSUE_BAD_SOURCE := &"bad_source"
const ISSUE_MISSING_ID := &"missing_source_id"
const ISSUE_DUPLICATE_ID := &"duplicate_source_id"
const ISSUE_UNKNOWN_KIND := &"unknown_source_kind"
const ISSUE_ZERO_AREA_BLOCK := &"zero_area_block"
const ISSUE_ZERO_LENGTH_WALL := &"zero_length_wall"
const ISSUE_POINT_CONTACT := &"point_contact"
const ISSUE_OPEN_WALL := &"open_wall"
const ISSUE_NO_SOURCES := &"no_sources"
const ISSUE_NO_ENVELOPE := &"no_envelope"
const ISSUE_UNATTRIBUTED_SPAN := &"unattributed_span"

## Plan-space weld tolerance, in metres. Two points closer than this are one node.
const WELD_TOLERANCE := 0.001
## A piece shorter than this is not a span.
const MIN_SPAN := 0.001
## A block narrower than this in either axis has no area.
const MIN_BLOCK_SIZE := 0.001
## Face sampling distances from an edge, in metres, tried long to short. A
## fixed 1 cm offset alone could jump into a neighbouring block through a
## millimetre gap, so each step is checked for a clear path (see _cycle_sample).
const SAMPLE_OFFSET := 0.01
const SAMPLE_STEPS: Array[float] = [SAMPLE_OFFSET, SAMPLE_OFFSET * 0.5, SAMPLE_OFFSET * 0.25, 0.0005]
## Authoring lattice of the building editor (skill 05 §1). Callers snap; this
## constant is published so a caller does not hardcode it.
const STRUCTURAL_GRID := 0.25

const KIND_RANK: Dictionary = {
	SOURCE_BLOCK: 0,
	SOURCE_WALL: 1,
	SOURCE_HALF_WALL: 2,
	SOURCE_FENCE: 3,
}


## One original straight edge of a source: a block side or a drawn segment.
## `side` is 0..3 for a block side (south, east, north, west, counter-clockwise)
## and -1 for a drawn segment.
class SourceEdge:
	extends RefCounted
	var id: StringName = &""
	var kind: StringName = &""
	var side: int = -1
	var a: Vector2 = Vector2.ZERO
	var b: Vector2 = Vector2.ZERO


## One welded, deduplicated span of the planar graph. `a` and `b` are node
## indices into the graph's node list, always ordered low to high.
class EdgeSpan:
	extends RefCounted
	var a: int = 0
	var b: int = 0
	var kinds: Dictionary = {}
	var sources: Array = []


# --- public API -------------------------------------------------------------


## Compile one story. Returns a value Dictionary; see the header for the keys.
## `sources` is read only. The result does not depend on source order.
static func compile(sources: Array) -> Dictionary:
	var issues: Array[Dictionary] = []
	var normalized := _normalize(sources, issues)
	var blocks: Array = normalized["blocks"]
	var walls: Array = normalized["walls"]
	var decorations: Array = normalized["decorations"]

	if blocks.is_empty() and walls.is_empty() and decorations.is_empty():
		if issues.is_empty():
			_add_issue(issues, ISSUE_NO_SOURCES, SEVERITY_BLOCKING, "No footprint sources were given.", &"")
		return _empty_result(decorations, issues)

	var source_edges: Array = []
	for raw in blocks:
		var row: Dictionary = raw
		_append_block_edges(row, source_edges)
	for raw in walls:
		var row: Dictionary = raw
		_append_wall_edge(row, source_edges)

	var graph := _build_graph(source_edges)
	var nodes: Array[Vector2] = graph["nodes"]
	var spans: Array = graph["spans"]
	# Courtyards come from the blocks alone. A wall may never fill one: DESIGN
	# keeps an enclosed courtyard open to the sky.
	var courtyard_polygons := _block_courtyards(blocks)
	var faces := _classify_faces(nodes, spans, blocks, courtyard_polygons)
	var raw_loops := _boundary_loops(nodes, spans, faces)

	# A loop is emitted twice: `loop` is the clean render polygon (corner
	# vertices only) and `detail` is the traced edge chain that spans derive
	# from, so a shared or coincident edge keeps its exact sub-range.
	var exteriors: Array = []
	var holes: Array = []
	for raw_loop in raw_loops:
		var entry: Dictionary = raw_loop
		var detail: PackedVector2Array = entry["points"]
		var clean := _merge_collinear(detail)
		if clean.size() < 3:
			continue
		var loop_area := Geom2D.signed_area(clean)
		if absf(loop_area) <= 0.000001:
			continue
		var record: Dictionary = {
			"loop": _canonical_loop(clean),
			"detail": detail,
			"area": absf(loop_area),
			"nodes": entry["nodes"],
		}
		if loop_area > 0.0:
			exteriors.append(record)
		else:
			holes.append(record)
	exteriors.sort_custom(_sort_loops)
	holes.sort_custom(_sort_loops)

	_report_point_contacts(exteriors, nodes, issues)

	var components: Array = []
	var courtyard_details: Array = []
	for i in exteriors.size():
		var courtyards: Array[PackedVector2Array] = []
		components.append({
			"index": i,
			"outer_loop": exteriors[i]["loop"],
			"area": exteriors[i]["area"],
			"courtyard_loops": courtyards,
			"spans": [],
			"courtyard_spans": [],
			"source_ids": [],
			"has_walls": false,
		})
		var details: Array = []
		courtyard_details.append(details)

	var orphan_holes := 0
	for hole in holes:
		var hole_loop: PackedVector2Array = hole["loop"]
		var owner := _containing_component(components, hole_loop[0])
		if owner < 0:
			orphan_holes += 1
			continue
		var courtyards: Array[PackedVector2Array] = components[owner]["courtyard_loops"]
		courtyards.append(hole_loop)
		var details: Array = courtyard_details[owner]
		details.append(hole["detail"])

	var exterior_loops: Array[PackedVector2Array] = []
	var courtyard_loops: Array[PackedVector2Array] = []
	for component in components:
		var outer: PackedVector2Array = component["outer_loop"]
		exterior_loops.append(outer)
		var courtyards: Array[PackedVector2Array] = component["courtyard_loops"]
		for courtyard in courtyards:
			courtyard_loops.append(courtyard)

	for i in components.size():
		var component: Dictionary = components[i]
		var exterior_detail: PackedVector2Array = exteriors[i]["detail"]
		_append_span_records(exterior_detail, i, &"exterior", 0, source_edges, component["spans"], issues)
		var details: Array = courtyard_details[i]
		for k in details.size():
			var courtyard_detail: PackedVector2Array = details[k]
			_append_span_records(courtyard_detail, i, &"courtyard", k, source_edges, component["courtyard_spans"], issues)

	for component in components:
		var ids: Array[StringName] = []
		var uses_wall := false
		var all_spans: Array = []
		all_spans.append_array(component["spans"])
		all_spans.append_array(component["courtyard_spans"])
		for raw_span in all_spans:
			var record: Dictionary = raw_span
			for raw_source in record["sources"]:
				var source: Dictionary = raw_source
				var id: StringName = source["id"]
				if not ids.has(id):
					ids.append(id)
				if StringName(source["kind"]) == SOURCE_WALL:
					uses_wall = true
		ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
		component["source_ids"] = ids
		component["has_walls"] = uses_wall

	var span_records: Array = []
	for component in components:
		span_records.append_array(component["spans"])
		span_records.append_array(component["courtyard_spans"])

	var source_summary := _summarize_sources(blocks, walls, decorations, nodes, spans, faces)
	var open_spans := _open_spans(nodes, spans, faces, issues)
	var bounds := _bounds_of(exterior_loops)
	var total_area := 0.0
	for component in components:
		total_area += float(component["area"])
		var courtyards: Array[PackedVector2Array] = component["courtyard_loops"]
		for courtyard in courtyards:
			total_area -= absf(Geom2D.signed_area(courtyard))

	var blocking := false
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			blocking = true
			break
	var has_envelope := not exterior_loops.is_empty()
	if not has_envelope:
		_add_issue(issues, ISSUE_NO_ENVELOPE, SEVERITY_ADVISORY, "No block or full wall closes an outline yet.", &"")
	var is_closed := has_envelope and not blocking and open_spans.is_empty()
	_sort_issues(issues)

	return {
		"compiled": true,
		"has_envelope": has_envelope,
		"is_closed": is_closed,
		"area": maxf(0.0, total_area),
		"bounds": bounds,
		"exterior_loops": exterior_loops,
		"courtyard_loops": courtyard_loops,
		"components": components,
		"spans": span_records,
		"source_summary": source_summary,
		"open_spans": open_spans,
		"decorations": decorations,
		"issues": issues,
		"orphan_courtyards": orphan_holes,
	}


## Convenience constructor for a block source. Callers keep their own IDs.
static func block_source(id: StringName, rect: Rect2) -> Dictionary:
	return {"id": id, "kind": SOURCE_BLOCK, "rect": rect}


## Convenience constructor for a drawn segment source. `kind` is `wall`,
## `half_wall` or `fence`; only `wall` can close the envelope.
static func wall_source(id: StringName, start_pt: Vector2, end_pt: Vector2, kind: StringName = SOURCE_WALL) -> Dictionary:
	return {"id": id, "kind": kind, "start": start_pt, "end": end_pt}


## True for a source kind that is allowed to close an exterior outline.
static func closes_envelope(kind: StringName) -> bool:
	return kind == SOURCE_BLOCK or kind == SOURCE_WALL


# --- input normalization ----------------------------------------------------


static func _normalize(sources: Array, issues: Array[Dictionary]) -> Dictionary:
	var rows: Array = []
	for raw in sources:
		if not (raw is Dictionary):
			_add_issue(issues, ISSUE_BAD_SOURCE, SEVERITY_BLOCKING, "A footprint source must be a dictionary.", &"")
			continue
		var source: Dictionary = raw
		var id := StringName(str(source.get("id", "")))
		if String(id).is_empty():
			_add_issue(issues, ISSUE_MISSING_ID, SEVERITY_BLOCKING, "A footprint source has no id.", &"")
			continue
		var default_kind: StringName = SOURCE_BLOCK if source.has("rect") else SOURCE_WALL
		var kind := StringName(str(source.get("kind", default_kind)))
		if not KIND_RANK.has(kind):
			_add_issue(issues, ISSUE_UNKNOWN_KIND, SEVERITY_BLOCKING,
				"Source \"%s\" has an unknown kind \"%s\"." % [id, kind], id)
			continue

		if kind == SOURCE_BLOCK:
			var rect_value: Variant = source.get("rect")
			if not (rect_value is Rect2):
				_add_issue(issues, ISSUE_ZERO_AREA_BLOCK, SEVERITY_BLOCKING,
					"Block \"%s\" has no rectangle." % id, id)
				continue
			var rect := _normalized_rect(rect_value)
			if not _rect_is_finite(rect) or rect.size.x <= MIN_BLOCK_SIZE or rect.size.y <= MIN_BLOCK_SIZE:
				_add_issue(issues, ISSUE_ZERO_AREA_BLOCK, SEVERITY_BLOCKING,
					"Block \"%s\" has zero area." % id, id)
				continue
			rows.append({
				"id": id,
				"kind": kind,
				"rect": rect,
				"thickness": 0.0,
				"height": 0.0,
				"key": "0|%s|%.6f,%.6f,%.6f,%.6f" % [
					String(id), rect.position.x, rect.position.y, rect.size.x, rect.size.y
				],
			})
			continue

		var start_value: Variant = _as_vector2(source.get("start"))
		var end_value: Variant = _as_vector2(source.get("end"))
		if start_value == null or end_value == null:
			_add_issue(issues, ISSUE_ZERO_LENGTH_WALL, SEVERITY_BLOCKING,
				"Segment \"%s\" needs a start and an end point." % id, id)
			continue
		var start_pt: Vector2 = start_value
		var end_pt: Vector2 = end_value
		if not (is_finite(start_pt.x) and is_finite(start_pt.y) and is_finite(end_pt.x) and is_finite(end_pt.y)):
			_add_issue(issues, ISSUE_ZERO_LENGTH_WALL, SEVERITY_BLOCKING,
				"Segment \"%s\" has a non-finite point." % id, id)
			continue
		if start_pt.distance_to(end_pt) <= MIN_SPAN:
			_add_issue(issues, ISSUE_ZERO_LENGTH_WALL, SEVERITY_BLOCKING,
				"Segment \"%s\" has no length." % id, id)
			continue
		rows.append({
			"id": id,
			"kind": kind,
			"start": start_pt,
			"end": end_pt,
			"thickness": maxf(0.0, float(source.get("thickness", 0.2))),
			"height": maxf(0.0, float(source.get("height", 3.2))),
			"key": "%d|%s|%.6f,%.6f,%.6f,%.6f" % [
				int(KIND_RANK[kind]), String(id), start_pt.x, start_pt.y, end_pt.x, end_pt.y
			],
		})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"])
	)

	var blocks: Array = []
	var walls: Array = []
	var decorations: Array = []
	var seen_ids: Dictionary = {}
	for raw in rows:
		var row: Dictionary = raw
		var id: StringName = row["id"]
		if seen_ids.has(id):
			_add_issue(issues, ISSUE_DUPLICATE_ID, SEVERITY_BLOCKING,
				"Source id \"%s\" is used more than once; the first one wins." % id, id)
			continue
		seen_ids[id] = true
		var kind: StringName = row["kind"]
		if kind == SOURCE_BLOCK:
			blocks.append(row)
		elif kind == SOURCE_WALL:
			walls.append(row)
		else:
			decorations.append(_decoration_record(row))
	return {"blocks": blocks, "walls": walls, "decorations": decorations}


static func _decoration_record(row: Dictionary) -> Dictionary:
	return {
		"id": row["id"],
		"kind": row["kind"],
		"start": row["start"],
		"end": row["end"],
		"length": (row["start"] as Vector2).distance_to(row["end"]),
		"thickness": row["thickness"],
		"height": row["height"],
		"closes_envelope": false,
	}


static func _normalized_rect(rect: Rect2) -> Rect2:
	var x0 := minf(rect.position.x, rect.position.x + rect.size.x)
	var x1 := maxf(rect.position.x, rect.position.x + rect.size.x)
	var y0 := minf(rect.position.y, rect.position.y + rect.size.y)
	var y1 := maxf(rect.position.y, rect.position.y + rect.size.y)
	return Rect2(Vector2(x0, y0), Vector2(x1 - x0, y1 - y0))


static func _rect_is_finite(rect: Rect2) -> bool:
	return (is_finite(rect.position.x) and is_finite(rect.position.y)
		and is_finite(rect.size.x) and is_finite(rect.size.y))


static func _as_vector2(value: Variant) -> Variant:
	if value is Vector2:
		return value
	if value is Array:
		var list: Array = value
		if list.size() == 2 and (list[0] is int or list[0] is float) and (list[1] is int or list[1] is float):
			return Vector2(float(list[0]), float(list[1]))
	return null


static func _append_block_edges(row: Dictionary, out: Array) -> void:
	var rect: Rect2 = row["rect"]
	var id: StringName = row["id"]
	var corners: Array[Vector2] = [
		Vector2(rect.position.x, rect.position.y),
		Vector2(rect.end.x, rect.position.y),
		Vector2(rect.end.x, rect.end.y),
		Vector2(rect.position.x, rect.end.y),
	]
	for side in 4:
		var edge := SourceEdge.new()
		edge.id = id
		edge.kind = SOURCE_BLOCK
		edge.side = side
		edge.a = corners[side]
		edge.b = corners[(side + 1) % 4]
		out.append(edge)


static func _append_wall_edge(row: Dictionary, out: Array) -> void:
	var edge := SourceEdge.new()
	edge.id = row["id"]
	edge.kind = row["kind"]
	edge.side = -1
	edge.a = row["start"]
	edge.b = row["end"]
	out.append(edge)


# --- planar graph -----------------------------------------------------------


static func _build_graph(source_edges: Array) -> Dictionary:
	var points: Array[Vector2] = []
	var pieces: Array = []
	for raw in source_edges:
		var edge: SourceEdge = raw
		var split := _split_points(edge, source_edges)
		for i in split.size() - 1:
			var a: Vector2 = split[i]
			var b: Vector2 = split[i + 1]
			if a.distance_squared_to(b) <= MIN_SPAN * MIN_SPAN:
				continue
			points.append(a)
			points.append(b)
			pieces.append({"edge": edge, "a": points.size() - 2, "b": points.size() - 1})

	# Weld all points before any span is built. A 1 mm quantization grid alone
	# put two points 0.6 mm apart in different cells (review §6.2).
	var weld := _weld_nodes(points)
	var nodes: Array[Vector2] = weld["positions"]
	var node_of: PackedInt32Array = weld["node_of"]
	var spans: Array = []
	var by_pair: Dictionary = {}
	for raw in pieces:
		var piece: Dictionary = raw
		var ai: int = node_of[int(piece["a"])]
		var bi: int = node_of[int(piece["b"])]
		if ai == bi:
			continue
		var low := mini(ai, bi)
		var high := maxi(ai, bi)
		var pair_key := Vector2i(low, high)
		var span: EdgeSpan
		if by_pair.has(pair_key):
			span = by_pair[pair_key]
		else:
			span = EdgeSpan.new()
			span.a = low
			span.b = high
			by_pair[pair_key] = span
			spans.append(span)
		var edge: SourceEdge = piece["edge"]
		span.kinds[edge.kind] = true
		span.sources.append(edge)
	return {"nodes": nodes, "spans": spans}


## Split params along `edge` where another edge crosses it or ends on it.
static func _split_points(edge: SourceEdge, source_edges: Array) -> PackedVector2Array:
	var a := edge.a
	var b := edge.b
	var delta := b - a
	var length_sq := delta.length_squared()
	var out := PackedVector2Array()
	if length_sq <= 0.0:
		return out
	var params: Array[float] = [0.0, 1.0]
	for raw in source_edges:
		var other: SourceEdge = raw
		if other == edge:
			continue
		var endpoints: Array[Vector2] = [other.a, other.b]
		for point in endpoints:
			var t := (point - a).dot(delta) / length_sq
			if t <= 0.0000001 or t >= 1.0 - 0.0000001:
				continue
			if (a + delta * t).distance_to(point) <= WELD_TOLERANCE:
				params.append(t)
		var hit: Variant = Geometry2D.segment_intersects_segment(a, b, other.a, other.b)
		if hit is Vector2:
			var hit_point: Vector2 = hit
			var t := (hit_point - a).dot(delta) / length_sq
			if t > 0.0000001 and t < 1.0 - 0.0000001:
				params.append(t)
	params.sort()
	var last := -1.0
	for t in params:
		if t - last <= 0.0000001:
			continue
		out.append(a + delta * t)
		last = t
	return out


## A true 1 mm weld. A point joins the first node within WELD_TOLERANCE in the
## 3 x 3 cells around it, and every node snaps to the lexicographically smallest
## point of its cluster, so a sub-millimetre gap closes and the result does not
## depend on input order.
static func _weld_nodes(points: Array[Vector2]) -> Dictionary:
	var buckets: Dictionary = {}
	var positions: Array[Vector2] = []
	var node_of := PackedInt32Array()
	node_of.resize(points.size())
	for i in points.size():
		var point := points[i]
		var cell := _weld_cell(point)
		var found := -1
		for dx in range(-1, 2):
			if found >= 0:
				break
			for dy in range(-1, 2):
				var key := Vector2i(cell.x + dx, cell.y + dy)
				if not buckets.has(key):
					continue
				for raw_index in buckets[key]:
					var index: int = raw_index
					if positions[index].distance_to(point) <= WELD_TOLERANCE:
						found = index
						break
				if found >= 0:
					break
		if found < 0:
			positions.append(point)
			found = positions.size() - 1
			_add_bucket(buckets, cell, found)
		elif _lexicographic_less(point, positions[found]):
			var old_cell := _weld_cell(positions[found])
			positions[found] = point
			var new_cell := _weld_cell(point)
			if new_cell != old_cell:
				(buckets[old_cell] as Array).erase(found)
				if (buckets[old_cell] as Array).is_empty():
					buckets.erase(old_cell)
				_add_bucket(buckets, new_cell, found)
		node_of[i] = found
	return {"positions": positions, "node_of": node_of}


static func _weld_cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / WELD_TOLERANCE), floori(point.y / WELD_TOLERANCE))


static func _lexicographic_less(a: Vector2, b: Vector2) -> bool:
	if a.x != b.x:
		return a.x < b.x
	return a.y < b.y


# --- faces ------------------------------------------------------------------


## Trace every face of the span graph with the face on the left, then decide
## whether each face is inside the envelope. Returns per-span side solidity.
static func _classify_faces(
	nodes: Array[Vector2],
	spans: Array,
	blocks: Array,
	courtyard_polygons: Array = [],
	allow_wall_pockets: bool = true
) -> Dictionary:
	var span_count := spans.size()
	var half_count := span_count * 2
	var from_node := PackedInt32Array()
	var to_node := PackedInt32Array()
	from_node.resize(half_count)
	to_node.resize(half_count)
	var outgoing: Dictionary = {}
	for i in span_count:
		var span: EdgeSpan = spans[i]
		from_node[2 * i] = span.a
		to_node[2 * i] = span.b
		from_node[2 * i + 1] = span.b
		to_node[2 * i + 1] = span.a
		_add_bucket(outgoing, span.a, 2 * i)
		_add_bucket(outgoing, span.b, 2 * i + 1)

	var next_half := _rotation_system(nodes, from_node, to_node, outgoing)
	var face_of_half := PackedInt32Array()
	face_of_half.resize(half_count)
	face_of_half.fill(-1)
	var cycles: Array = []
	var visited := PackedByteArray()
	visited.resize(half_count)
	for start in half_count:
		if visited[start] == 1:
			continue
		var cycle: Array[int] = []
		var half := start
		var guard := 0
		while guard <= half_count:
			guard += 1
			if visited[half] == 1:
				break
			visited[half] = 1
			face_of_half[half] = cycles.size()
			cycle.append(half)
			half = next_half[half]
		cycles.append(cycle)

	var polygons: Array[PackedVector2Array] = []
	var areas := PackedFloat64Array()
	var samples: Array[Vector2] = []
	var solid := PackedByteArray()
	areas.resize(cycles.size())
	solid.resize(cycles.size())
	for index in cycles.size():
		var polygon := _cycle_polygon(nodes, cycles[index], from_node)
		var sample_data := _cycle_sample(nodes, cycles[index], from_node, to_node, spans)
		var sample: Vector2 = sample_data["point"]
		var cycle_area := Geom2D.signed_area(polygon)
		polygons.append(polygon)
		areas[index] = cycle_area
		samples.append(sample)
		var solid_face := false
		# Only a bounded face can be solid. The unbounded face and the zero-area
		# back-and-forth face of a free wall are air: their sample can jump into
		# a neighbouring block when two shells are millimetres apart.
		if cycle_area > 0.0 and bool(sample_data["ok"]) and Geom2D.point_in_polygon(sample, polygon):
			var in_block := _point_in_any_block(sample, blocks)
			var walled := false
			# A wall may only add a pocket that is not inside a courtyard. Walls
			# drawn across a courtyard are landscape walls, not floor area.
			if allow_wall_pockets and not _inside_any_polygon(sample, courtyard_polygons):
				walled = _cycle_has_closing_wall(cycles[index], spans)
			solid_face = in_block or walled
		solid[index] = 1 if solid_face else 0

	# A hole loop belongs to the face that surrounds it; take that face's verdict.
	for index in cycles.size():
		if areas[index] > 0.0:
			continue
		var owner := -1
		var owner_area := INF
		for candidate in cycles.size():
			if areas[candidate] <= 0.0:
				continue
			if Geom2D.point_in_polygon(samples[index], polygons[candidate]) and areas[candidate] < owner_area:
				owner = candidate
				owner_area = areas[candidate]
		if owner >= 0:
			solid[index] = solid[owner]

	var left_solid := PackedByteArray()
	var right_solid := PackedByteArray()
	left_solid.resize(span_count)
	right_solid.resize(span_count)
	for i in span_count:
		left_solid[i] = solid[face_of_half[2 * i]]
		right_solid[i] = solid[face_of_half[2 * i + 1]]
	# A span wholly inside a block is buried on both sides even when its own face
	# cycle is degenerate: a wall drawn inside a block owns no solid face. The
	# midpoint is a containment test, not a face sample, so a wall 9 mm outside a
	# block is not swallowed.
	for i in span_count:
		var span: EdgeSpan = spans[i]
		if span.kinds.has(SOURCE_BLOCK):
			continue
		var midpoint := (nodes[span.a] + nodes[span.b]) * 0.5
		if _inside_block_interior(midpoint, blocks):
			left_solid[i] = 1
			right_solid[i] = 1
	return {
		"span_left_solid": left_solid,
		"span_right_solid": right_solid,
		"cycles": cycles,
		"cycle_areas": areas,
		"cycle_samples": samples,
		"cycle_polygons": polygons,
	}


## Bounded faces of the block-only graph. Every one of them is air enclosed by
## blocks, i.e. a courtyard. Walls are not in this graph at all, so a wall can
## never change the answer.
static func _block_courtyards(blocks: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if blocks.is_empty():
		return out
	var block_edges: Array = []
	for raw in blocks:
		var row: Dictionary = raw
		_append_block_edges(row, block_edges)
	var graph := _build_graph(block_edges)
	var inner_nodes: Array[Vector2] = graph["nodes"]
	var inner_spans: Array = graph["spans"]
	var inner := _classify_faces(inner_nodes, inner_spans, blocks, [], false)
	var polygons: Array[PackedVector2Array] = inner["cycle_polygons"]
	var areas: PackedFloat64Array = inner["cycle_areas"]
	var samples: Array[Vector2] = inner["cycle_samples"]
	for i in polygons.size():
		if areas[i] <= 0.0:
			continue
		if _point_in_any_block(samples[i], blocks):
			continue
		out.append(polygons[i])
	return out


## The half-edge successor that keeps the face on the left (skill 10 §7: never
## hand-roll the winding rule). Collinear duplicates were merged, so the only
## zero-delta candidate is the reverse edge itself.
static func _rotation_system(
	nodes: Array[Vector2],
	from_node: PackedInt32Array,
	to_node: PackedInt32Array,
	outgoing: Dictionary
) -> PackedInt32Array:
	var half_count := from_node.size()
	var next_half := PackedInt32Array()
	next_half.resize(half_count)
	for half in half_count:
		var head: int = to_node[half]
		var tail: int = from_node[half]
		var reverse := _twin(half)
		var reverse_angle := (nodes[tail] - nodes[head]).angle()
		var best := reverse
		var best_delta := TAU
		var candidates: Array = outgoing.get(head, [])
		for raw_candidate in candidates:
			var candidate: int = raw_candidate
			if candidate == reverse:
				continue
			var angle := (nodes[to_node[candidate]] - nodes[head]).angle()
			var delta := fposmod(reverse_angle - angle, TAU)
			if delta < 0.000001:
				continue
			if delta < best_delta:
				best_delta = delta
				best = candidate
		next_half[half] = best
	return next_half


static func _twin(half: int) -> int:
	return half ^ 1


static func _cycle_polygon(
	nodes: Array[Vector2],
	cycle: Array[int],
	from_node: PackedInt32Array
) -> PackedVector2Array:
	var out := PackedVector2Array()
	for half in cycle:
		out.append(nodes[from_node[half]])
	return out


## A point inside the face: the midpoint of a half-edge on its loop, moved to
## the face side (left of the half-edge direction). Long edges are tried first,
## then shorter steps, and a step is accepted only when it reaches the point
## without crossing another span. A fixed 1 cm offset alone could jump into a
## neighbouring block through a millimetre gap.
static func _cycle_sample(
	nodes: Array[Vector2],
	cycle: Array[int],
	from_node: PackedInt32Array,
	to_node: PackedInt32Array,
	spans: Array
) -> Dictionary:
	var order: Array[int] = []
	for half in cycle:
		order.append(half)
	order.sort_custom(func(a: int, b: int) -> bool:
		return nodes[from_node[a]].distance_squared_to(nodes[to_node[a]]) \
			> nodes[from_node[b]].distance_squared_to(nodes[to_node[b]])
	)
	var fallback := Vector2.ZERO
	var has_fallback := false
	for half in order:
		var a := nodes[from_node[half]]
		var b := nodes[to_node[half]]
		var direction := b - a
		if direction.length_squared() <= 0.0:
			continue
		direction = direction.normalized()
		var midpoint := (a + b) * 0.5
		if not has_fallback:
			fallback = midpoint
			has_fallback = true
		var normal := Vector2(-direction.y, direction.x)
		for raw_step in SAMPLE_STEPS:
			var sample := midpoint + normal * float(raw_step)
			if _sample_reaches(nodes, spans, half >> 1, midpoint, sample):
				return {"point": sample, "ok": true}
	return {"point": fallback, "ok": false}


## True when the straight move from `from_pt` (on `skip_span`) to `to_pt` crosses
## no other span. A hit within the weld tolerance of the start is the split point
## the sample leaves from, so it does not block.
static func _sample_reaches(
	nodes: Array[Vector2],
	spans: Array,
	skip_span: int,
	from_pt: Vector2,
	to_pt: Vector2
) -> bool:
	for i in spans.size():
		if i == skip_span:
			continue
		var span: EdgeSpan = spans[i]
		var hit: Variant = Geometry2D.segment_intersects_segment(
			from_pt, to_pt, nodes[span.a], nodes[span.b]
		)
		if hit == null:
			continue
		var point: Vector2 = hit
		if point.distance_to(from_pt) <= WELD_TOLERANCE:
			continue
		return false
	return true


## A face is closed by a wall when a wall-only span on its boundary is used
## exactly once: a stub is used twice (down one side and back up the other).
static func _cycle_has_closing_wall(cycle: Array[int], spans: Array) -> bool:
	var uses: Dictionary = {}
	for half in cycle:
		var span_index: int = half >> 1
		uses[span_index] = int(uses.get(span_index, 0)) + 1
	for half in cycle:
		var span_index: int = half >> 1
		if int(uses.get(span_index, 0)) != 1:
			continue
		var span: EdgeSpan = spans[span_index]
		if span.kinds.has(SOURCE_WALL) and not span.kinds.has(SOURCE_BLOCK):
			return true
	return false


# --- boundary loops ---------------------------------------------------------


static func _boundary_loops(nodes: Array[Vector2], spans: Array, faces: Dictionary) -> Array:
	var span_count := spans.size()
	var left_solid: PackedByteArray = faces["span_left_solid"]
	var right_solid: PackedByteArray = faces["span_right_solid"]
	var boundary: Dictionary = {}
	var boundary_halves: Array[int] = []
	for i in span_count:
		var on_left := int(left_solid[i]) == 1
		var on_right := int(right_solid[i]) == 1
		if on_left == on_right:
			continue
		var half := 2 * i if on_left else 2 * i + 1
		var from := _half_from(spans, half)
		_add_bucket(boundary, from, half)
		boundary_halves.append(half)

	var visited: Dictionary = {}
	var loops: Array = []
	for start in boundary_halves:
		if visited.has(start):
			continue
		var loop: Array[int] = []
		var used_nodes: Array = []
		var half := start
		var guard := 0
		while guard <= span_count * 2:
			guard += 1
			if visited.has(half):
				break
			visited[half] = true
			loop.append(half)
			var node_index := _half_from(spans, half)
			if not used_nodes.has(node_index):
				used_nodes.append(node_index)
			var following := _next_boundary(nodes, spans, boundary, half)
			if following < 0:
				break
			half = following
		if loop.size() >= 3:
			loops.append({"points": _loop_polygon(nodes, spans, loop), "nodes": used_nodes})
	return loops


static func _next_boundary(
	nodes: Array[Vector2],
	spans: Array,
	boundary: Dictionary,
	half: int
) -> int:
	var head := _half_to(spans, half)
	var tail := _half_from(spans, half)
	var candidates: Array = boundary.get(head, [])
	if candidates.is_empty():
		return -1
	var reverse_angle := (nodes[tail] - nodes[head]).angle()
	var best := -1
	var best_delta := TAU
	for raw_candidate in candidates:
		var candidate: int = raw_candidate
		if candidate == _twin(half):
			continue
		var angle := (nodes[_half_to(spans, candidate)] - nodes[head]).angle()
		var delta := fposmod(reverse_angle - angle, TAU)
		if delta < 0.000001:
			continue
		if delta < best_delta:
			best_delta = delta
			best = candidate
	return best


static func _loop_polygon(nodes: Array[Vector2], spans: Array, loop: Array[int]) -> PackedVector2Array:
	var out := PackedVector2Array()
	for half in loop:
		out.append(nodes[_half_from(spans, half)])
	return out


static func _half_from(spans: Array, half: int) -> int:
	var span: EdgeSpan = spans[half >> 1]
	return span.a if (half & 1) == 0 else span.b


static func _half_to(spans: Array, half: int) -> int:
	var span: EdgeSpan = spans[half >> 1]
	return span.b if (half & 1) == 0 else span.a


# --- spans and sources ------------------------------------------------------


static func _append_span_records(
	loop: PackedVector2Array,
	component: int,
	loop_kind: StringName,
	loop_index: int,
	source_edges: Array,
	out: Array,
	issues: Array[Dictionary]
) -> void:
	for i in loop.size():
		var start_pt := loop[i]
		var end_pt := loop[(i + 1) % loop.size()]
		var length := start_pt.distance_to(end_pt)
		if length <= MIN_SPAN:
			continue
		var sources := _attribute(start_pt, end_pt, source_edges)
		if sources.is_empty():
			_add_issue(issues, ISSUE_UNATTRIBUTED_SPAN, SEVERITY_ADVISORY,
				"An exterior edge at (%.2f, %.2f) has no source." % [start_pt.x, start_pt.y], &"")
		var uses_wall := false
		for raw_source in sources:
			var source: Dictionary = raw_source
			if StringName(source["kind"]) == SOURCE_WALL:
				uses_wall = true
		var direction := (end_pt - start_pt) / length
		out.append({
			"start": start_pt,
			"end": end_pt,
			"length": length,
			"direction": direction,
			"outward": Vector2(direction.y, -direction.x),
			"component": component,
			"loop_kind": loop_kind,
			"loop_index": loop_index,
			"sources": sources,
			"coincident": sources.size() > 1,
			"wall": uses_wall,
		})


## Every original edge (block side or drawn segment) that covers this boundary
## span, with its parametric sub-range. A coincident edge appears once in the
## loop, so a buried or duplicated edge cannot become a second wall.
static func _attribute(start_pt: Vector2, end_pt: Vector2, source_edges: Array) -> Array:
	var out: Array = []
	var delta := end_pt - start_pt
	var length := delta.length()
	if length <= MIN_SPAN:
		return out
	var direction := delta / length
	for raw in source_edges:
		var edge: SourceEdge = raw
		var source_delta := edge.b - edge.a
		var source_length := source_delta.length()
		if source_length <= MIN_SPAN:
			continue
		if absf(direction.cross(edge.a - start_pt)) > WELD_TOLERANCE:
			continue
		if absf(direction.cross(edge.b - start_pt)) > WELD_TOLERANCE:
			continue
		var t_a := (edge.a - start_pt).dot(direction) / length
		var t_b := (edge.b - start_pt).dot(direction) / length
		var low := maxf(0.0, minf(t_a, t_b))
		var high := minf(1.0, maxf(t_a, t_b))
		if high - low <= MIN_SPAN / length:
			continue
		var low_point := start_pt + direction * (low * length)
		var high_point := start_pt + direction * (high * length)
		var u0 := (low_point - edge.a).dot(source_delta) / (source_length * source_length)
		var u1 := (high_point - edge.a).dot(source_delta) / (source_length * source_length)
		out.append({
			"id": edge.id,
			"kind": edge.kind,
			"side": edge.side,
			"t0": clampf(minf(u0, u1), 0.0, 1.0),
			"t1": clampf(maxf(u0, u1), 0.0, 1.0),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if String(a["id"]) != String(b["id"]):
			return String(a["id"]) < String(b["id"])
		return float(a["t0"]) < float(b["t0"])
	)
	return out


static func _summarize_sources(blocks: Array, walls: Array, decorations: Array, nodes: Array[Vector2], spans: Array, faces: Dictionary) -> Dictionary:
	var summary: Dictionary = {}
	for raw in blocks:
		var row: Dictionary = raw
		summary[row["id"]] = _empty_summary(row["kind"])
	for raw in walls:
		var row: Dictionary = raw
		summary[row["id"]] = _empty_summary(row["kind"])
	# A decoration never bounds the envelope, but a consumer that looks up every
	# source for provenance must still find it.
	for raw in decorations:
		var row: Dictionary = raw
		var decoration := _empty_summary(row["kind"])
		decoration["decoration"] = true
		decoration["open_length"] = float(row["length"])
		summary[row["id"]] = decoration

	var left_solid: PackedByteArray = faces["span_left_solid"]
	var right_solid: PackedByteArray = faces["span_right_solid"]
	for i in spans.size():
		var span: EdgeSpan = spans[i]
		var length := nodes[span.a].distance_to(nodes[span.b])
		var on_left := int(left_solid[i]) == 1
		var on_right := int(right_solid[i]) == 1
		var bucket := "buried_length"
		if on_left != on_right:
			bucket = "exterior_length"
		elif not on_left and not on_right:
			bucket = "open_length"
		var counted: Dictionary = {}
		for raw in span.sources:
			var edge: SourceEdge = raw
			if counted.has(edge.id):
				continue
			counted[edge.id] = true
			if not summary.has(edge.id):
				continue
			var entry: Dictionary = summary[edge.id]
			entry[bucket] = float(entry[bucket]) + length
	for id in summary.keys():
		var entry: Dictionary = summary[id]
		entry["on_envelope"] = float(entry["exterior_length"]) > MIN_SPAN
	return summary


static func _empty_summary(kind: StringName) -> Dictionary:
	return {
		"kind": kind,
		"exterior_length": 0.0,
		"buried_length": 0.0,
		"open_length": 0.0,
		"on_envelope": false,
		"decoration": false,
	}


## A full wall is an open draft when air reaches both of its sides and at least
## one end is free. A landscape wall joined at both ends closes nothing but is
## not unfinished, so it does not block the commit.
static func _open_spans(nodes: Array[Vector2], spans: Array, faces: Dictionary, issues: Array[Dictionary]) -> Array:
	var out: Array = []
	var reported: Dictionary = {}
	var left_solid: PackedByteArray = faces["span_left_solid"]
	var right_solid: PackedByteArray = faces["span_right_solid"]
	var degree: Dictionary = {}
	for raw in spans:
		var edge_span: EdgeSpan = raw
		degree[edge_span.a] = int(degree.get(edge_span.a, 0)) + 1
		degree[edge_span.b] = int(degree.get(edge_span.b, 0)) + 1
	for i in spans.size():
		var span: EdgeSpan = spans[i]
		if not span.kinds.has(SOURCE_WALL):
			continue
		if int(left_solid[i]) == 1 or int(right_solid[i]) == 1:
			continue
		if int(degree.get(span.a, 0)) > 1 and int(degree.get(span.b, 0)) > 1:
			continue
		var id: StringName = &""
		for raw in span.sources:
			var edge: SourceEdge = raw
			if edge.kind == SOURCE_WALL:
				id = edge.id
				break
		var length := nodes[span.a].distance_to(nodes[span.b])
		out.append({
			"id": id,
			"start": nodes[span.a],
			"end": nodes[span.b],
			"length": length,
			"reason": "This full wall does not close the shell.",
		})
		# A crossing splits one wall into several free pieces. Warn once per wall.
		if not reported.has(id):
			reported[id] = true
			_add_issue(issues, ISSUE_OPEN_WALL, SEVERITY_ADVISORY,
				"Wall \"%s\" does not close the shell." % id, id)
	return out


## Two exterior loops that share a welded node touch at one point. They stay
## separate components; say so once per point so the HUD can warn.
static func _report_point_contacts(exteriors: Array, nodes: Array[Vector2], issues: Array[Dictionary]) -> void:
	if exteriors.size() < 2:
		return
	var owner_of_node: Dictionary = {}
	var reported: Dictionary = {}
	for index in exteriors.size():
		var entry: Dictionary = exteriors[index]
		var loop_nodes: Array = entry["nodes"]
		for raw_node in loop_nodes:
			var node_index: int = raw_node
			if owner_of_node.has(node_index):
				var other := int(owner_of_node[node_index])
				if other != index and not reported.has(node_index):
					reported[node_index] = true
					var point := nodes[node_index]
					_add_issue(issues, ISSUE_POINT_CONTACT, SEVERITY_ADVISORY,
						"Two shells touch at (%.2f, %.2f) and stay separate." % [point.x, point.y],
						&"")
			else:
				owner_of_node[node_index] = index


# --- loops ------------------------------------------------------------------


## Drop vertices that do not change the direction of travel, so a rendered
## outline has corners and no redundant collinear points. The traced detail
## chain keeps every split point for the spans list.
static func _merge_collinear(points: PackedVector2Array) -> PackedVector2Array:
	var count := points.size()
	if count < 3:
		return points.duplicate()
	var out := PackedVector2Array()
	for i in count:
		var previous := points[(i + count - 1) % count]
		var current := points[i]
		var following := points[(i + 1) % count]
		var incoming := current - previous
		var outgoing := following - current
		if incoming.length_squared() <= 0.000000000001 or outgoing.length_squared() <= 0.000000000001:
			continue
		if absf(incoming.normalized().cross(outgoing.normalized())) <= 0.000000001:
			continue
		out.append(current)
	return out


static func _canonical_loop(points: PackedVector2Array) -> PackedVector2Array:
	var count := points.size()
	if count == 0:
		return points
	var best := 0
	for i in count:
		if points[i].x < points[best].x - 0.000000001:
			best = i
		elif absf(points[i].x - points[best].x) <= 0.000000001 and points[i].y < points[best].y - 0.000000001:
			best = i
	var out := PackedVector2Array()
	for i in count:
		out.append(points[(best + i) % count])
	return out


static func _sort_loops(a: Dictionary, b: Dictionary) -> bool:
	var a_loop: PackedVector2Array = a["loop"]
	var b_loop: PackedVector2Array = b["loop"]
	if absf(a_loop[0].x - b_loop[0].x) > 0.000001:
		return a_loop[0].x < b_loop[0].x
	if absf(a_loop[0].y - b_loop[0].y) > 0.000001:
		return a_loop[0].y < b_loop[0].y
	# Two components cannot normally share their smallest vertex; the area and
	# second vertex keep the order total even if a pinch makes them meet there.
	if absf(float(a["area"]) - float(b["area"])) > 0.000001:
		return float(a["area"]) < float(b["area"])
	if a_loop.size() < 2 or b_loop.size() < 2:
		return a_loop.size() < b_loop.size()
	if absf(a_loop[1].x - b_loop[1].x) > 0.000001:
		return a_loop[1].x < b_loop[1].x
	return a_loop[1].y < b_loop[1].y


static func _containing_component(components: Array, point: Vector2) -> int:
	var owner := -1
	var owner_area := INF
	for raw in components:
		var component: Dictionary = raw
		var outer: PackedVector2Array = component["outer_loop"]
		if not Geom2D.point_in_polygon(point, outer):
			continue
		var area := float(component["area"])
		if area < owner_area:
			owner = int(component["index"])
			owner_area = area
	return owner


static func _bounds_of(loops: Array[PackedVector2Array]) -> Rect2:
	var has_point := false
	var min_point := Vector2.ZERO
	var max_point := Vector2.ZERO
	for loop in loops:
		for point in loop:
			if not has_point:
				min_point = point
				max_point = point
				has_point = true
				continue
			min_point.x = minf(min_point.x, point.x)
			min_point.y = minf(min_point.y, point.y)
			max_point.x = maxf(max_point.x, point.x)
			max_point.y = maxf(max_point.y, point.y)
	if not has_point:
		return Rect2()
	return Rect2(min_point, max_point - min_point)


# --- helpers ----------------------------------------------------------------


## True when the point is inside a block and clear of its boundary. A span whose
## midpoint passes this is buried on both sides.
static func _inside_block_interior(point: Vector2, blocks: Array) -> bool:
	for raw in blocks:
		var row: Dictionary = raw
		var rect: Rect2 = row["rect"]
		if point.x > rect.position.x + WELD_TOLERANCE and point.x < rect.end.x - WELD_TOLERANCE \
			and point.y > rect.position.y + WELD_TOLERANCE and point.y < rect.end.y - WELD_TOLERANCE:
			return true
	return false


static func _point_in_any_block(point: Vector2, blocks: Array) -> bool:
	for raw in blocks:
		var row: Dictionary = raw
		var rect: Rect2 = row["rect"]
		if point.x >= rect.position.x and point.x <= rect.end.x \
			and point.y >= rect.position.y and point.y <= rect.end.y:
			return true
	return false


static func _inside_any_polygon(point: Vector2, polygons: Array) -> bool:
	for raw in polygons:
		var polygon: PackedVector2Array = raw
		if Geom2D.point_in_polygon(point, polygon):
			return true
	return false


static func _add_bucket(table: Dictionary, key: Variant, value: int) -> void:
	if not table.has(key):
		table[key] = Array([], TYPE_INT, "", null)
	(table[key] as Array).append(value)


static func _add_issue(issues: Array[Dictionary], code: StringName, severity: StringName, reason: String, target_id: StringName) -> void:
	var issue: Dictionary = {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	}
	issues.append(issue)


## Canonical order: code, then target id, then reason. Input order must never
## change the issue list, or a snapshot diff flickers on identical geometry.
static func _sort_issues(issues: Array[Dictionary]) -> void:
	issues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if String(a["code"]) != String(b["code"]):
			return String(a["code"]) < String(b["code"])
		if String(a["target_id"]) != String(b["target_id"]):
			return String(a["target_id"]) < String(b["target_id"])
		return String(a["reason"]) < String(b["reason"])
	)


static func _empty_result(decorations: Array, issues: Array[Dictionary]) -> Dictionary:
	_sort_issues(issues)
	var exterior_loops: Array[PackedVector2Array] = []
	var courtyard_loops: Array[PackedVector2Array] = []
	return {
		"compiled": false,
		"has_envelope": false,
		"is_closed": false,
		"area": 0.0,
		"bounds": Rect2(),
		"exterior_loops": exterior_loops,
		"courtyard_loops": courtyard_loops,
		"components": [],
		"spans": [],
		"source_summary": {},
		"open_spans": [],
		"decorations": decorations,
		"issues": issues,
		"orphan_courtyards": 0,
	}
