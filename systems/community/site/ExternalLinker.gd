class_name ExternalLinker
extends RefCounted
## CP4.2 — how each community entry reaches the road world outside the boundary.
##
## Resolves four shapes, in this order:
##   `join`     the entry already sits on a road end node: weld to that node.
##   `curb`     a bike or walk entry: a ramp onto the road's sidewalk (or its centreline
##              when the profile publishes no sidewalk), class `bike`/`walk`.
##   `crossing` a road entry that lands on the centreline of a road which continues on
##              both sides of the boundary: the community street forms a 4-way junction.
##   `t`        anything else: a short connector from the entry onto the nearest point of
##              the segment, meeting it at 45° or more.
##
## Returns plain data only, in three lists the caller keeps apart:
##   `edges`     road_batch edge descriptors for new connector geometry (`join` shorter than
##               2 m and `crossing` add none — the weld is the whole change)
##   `junctions` what the commit must weld or insert, with the arm count and the external id
##   `preview`   overlay geometry (no renderer import: `ui/community/**` is lane H)
##
## Pure: no service access, no ids, identical output for identical rows. `mode` accepts the
## `&"road"|&"bike"|&"walk"` names StreetSynth uses and `EntryNode.Mode`'s 0/1/2.

const KIND_JOIN := &"join"
const KIND_T := &"t"
const KIND_CROSSING := &"crossing"
const KIND_CURB := &"curb"

const DEFAULT_MAX_DISTANCE_M := 30.0
const NODE_JOIN_M := 1.5
const ON_ROAD_M := 1.0
const MIN_LINK_LENGTH_M := 2.0
const INTERIOR_FRACTION := 0.05
const MIN_CROSSING_SEGMENT_M := 10.0
const MIN_JOIN_ANGLE_DEG := 45.0
const MIN_CURB_SIDEWALK_M := 0.5

const MODE_NAMES: Array[StringName] = [&"road", &"bike", &"walk"]


## `entries` rows are `{id, mode, pos, inward, profile_id?}`; `road_rows` are
## `WorldSnapshot.road_edges` rows or `{segment_id, points, half_width, sidewalk_width}`.
## Options: `max_distance_m`, `join_angle_deg`, `profile_id` (road connector profile).
static func resolve(
	entries: Array,
	road_rows: Array,
	options: Dictionary = {}
) -> Dictionary:
	var segments := ExistingRoadAdoption.centrelines(road_rows)
	var links: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	var junctions: Array[Dictionary] = []
	var preview: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var unlinked: Array[StringName] = []
	var max_distance := float(options.get("max_distance_m", DEFAULT_MAX_DISTANCE_M))
	var min_angle := float(options.get("join_angle_deg", MIN_JOIN_ANGLE_DEG))
	var road_profile := StringName(str(options.get("profile_id", &"street")))

	var order: Array[Dictionary] = []
	for raw in entries:
		if raw is Dictionary:
			order.append(raw as Dictionary)
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("id", "")) < String(b.get("id", ""))
	)

	for entry in order:
		var entry_id := StringName(str(entry.get("id", &"")))
		if entry_id == &"":
			entry_id = StringName("entry_%d" % links.size())
		var mode := normalize_mode(entry.get("mode", &"road"))
		var pos := _as_vector2(entry.get("pos", Vector2.ZERO))
		var link := _resolve_one(entry_id, mode, pos, entry, segments,
			max_distance, min_angle, road_profile)
		links.append(link)
		for edge in link["edges"] as Array:
			edges.append(edge)
		if not (link["junction"] as Dictionary).is_empty():
			junctions.append(link["junction"])
		for row in link["preview"] as Array:
			preview.append(row)
		for raw_issue in link["issues"] as Array:
			issues.append(raw_issue)
		if not bool(link["ok"]):
			unlinked.append(entry_id)

	return {
		"links": links,
		"edges": edges,
		"junctions": junctions,
		"preview": preview,
		"issues": issues,
		"unlinked": unlinked,
	}


## The four kinds as one call, for a test or a preview that wants only the classification.
static func classify(entry: Dictionary, road_rows: Array, options: Dictionary = {}) -> StringName:
	var result := resolve([entry], road_rows, options)
	var links: Array = result["links"]
	if links.is_empty():
		return &""
	return StringName(str((links[0] as Dictionary)["kind"]))


## `&"road"`, `&"bike"`, `&"walk"`, or `&""` for an unknown value. Accepts the enum index.
static func normalize_mode(value: Variant) -> StringName:
	if value is int or value is float:
		return MODE_NAMES[clampi(int(value), 0, MODE_NAMES.size() - 1)]
	var name := StringName(str(value))
	return name if MODE_NAMES.has(name) else &"road"


# --- one entry -----------------------------------------------------------------------------


static func _resolve_one(
	entry_id: StringName,
	mode: StringName,
	pos: Vector2,
	entry: Dictionary,
	segments: Array[Dictionary],
	max_distance: float,
	min_angle: float,
	road_profile: StringName
) -> Dictionary:
	var nearest := _nearest_segment(pos, segments, max_distance)
	var preview: Array[Dictionary] = []
	if nearest.is_empty():
		return _link(entry_id, mode, pos, &"", false, 0.0, {}, [], {}, preview, [
			_issue(&"entry_unlinked", &"advisory",
				"No road within %.0f m: the community connects when one reaches it." % max_distance,
				entry_id),
		])

	var segment: Dictionary = nearest["segment"]
	var segment_id := StringName(str(segment["segment_id"]))
	var point: Vector2 = nearest["point"]
	var tangent: Vector2 = nearest["tangent"]
	var distance: float = nearest["distance"]
	var half := float(segment["half_width"])
	var sidewalk := float(segment["sidewalk_width"])
	var right := Vector2(-tangent.y, tangent.x)
	var side := 1.0
	if (pos - point).dot(right) < 0.0:
		side = -1.0
	var total := RoadDraftMath.polyline_length(segment["points"])
	var fraction := 0.0 if total < 0.0001 else float(nearest["s"]) / total

	var kind := KIND_T
	var target := point
	var edge_class := &"local"
	var profile := road_profile
	var arms := 3
	var weld := false
	var external_id := &""

	if mode == &"bike" or mode == &"walk":
		kind = KIND_CURB
		edge_class = mode
		profile = &"walkway" if mode == &"walk" else &"bike"
		var reach := half + maxf(sidewalk * 0.5, MIN_CURB_SIDEWALK_M)
		target = point + right * side * reach
		var curb := _curb_polygon(point, right, side, half, sidewalk)
		preview.append({"kind": &"curb", "points": PackedVector2Array([pos, target]), "polygon": curb})
	else:
		var endpoint := _near_endpoint(segment["points"], pos, NODE_JOIN_M)
		if not endpoint.is_empty():
			kind = KIND_JOIN
			target = endpoint["pos"]
			external_id = StringName("n:ext:%s:%d" % [segment_id, int(endpoint["index"])])
			weld = true
		elif distance <= ON_ROAD_M and fraction > INTERIOR_FRACTION \
				and fraction < 1.0 - INTERIOR_FRACTION and total >= MIN_CROSSING_SEGMENT_M:
			kind = KIND_CROSSING
			target = point
			arms = 4
			weld = true
		preview.append(_crossing_preview(kind, point, tangent, target, arms))

	var connector := target - pos
	var length := connector.length()
	var angle := 90.0
	if connector.length_squared() > 0.000001 and tangent.length_squared() > 0.000001:
		angle = rad_to_deg(acos(clampf(absf(connector.normalized().dot(tangent.normalized())), -1.0, 1.0)))
	var ok := kind == KIND_CURB or angle >= min_angle - 0.001
	var link_issues: Array[Dictionary] = []
	if not ok:
		link_issues.append(_issue(
			&"entry_link_acute", &"blocking",
			"Entry link meets the road at %.1f°, under the %.0f° minimum." % [angle, min_angle],
			entry_id
		))

	var link_edges: Array[Dictionary] = []
	if kind != KIND_CROSSING and length >= MIN_LINK_LENGTH_M:
		link_edges.append(_edge_row(entry_id, pos, target, segment_id, kind, edge_class, profile))

	var junction: Dictionary = {}
	if kind != &"":
		junction = {
			"entry_id": entry_id,
			"kind": kind,
			"segment_id": segment_id,
			"point": target,
			"tangent": tangent,
			"arms": arms,
			"weld": weld,
			"external_node_id": external_id,
			"angle_deg": angle,
		}

	return _link(entry_id, mode, pos, kind, ok, angle, {
		"segment_id": segment_id,
		"point": point,
		"tangent": tangent,
		"half_width": half,
		"sidewalk_width": sidewalk,
		"side": int(side),
	}, link_edges, junction, preview, link_issues)


static func _link(
	entry_id: StringName,
	mode: StringName,
	pos: Vector2,
	kind: StringName,
	ok: bool,
	angle: float,
	road: Dictionary,
	edges: Array[Dictionary],
	junction: Dictionary,
	preview: Array[Dictionary],
	issues: Array[Dictionary]
) -> Dictionary:
	var reason := ""
	if issues.size() > 0:
		reason = str((issues[0] as Dictionary).get("reason", ""))
	return {
		"entry_id": entry_id,
		"mode": mode,
		"pos": pos,
		"kind": kind,
		"ok": ok,
		"reason": reason,
		"angle_deg": angle,
		"road": road,
		"edges": edges,
		"junction": junction,
		"preview": preview,
		"issues": issues,
	}


## One road_batch row. `a` is the community entry node, `b` the point on the road; the
## commit maps `road_segment_id` back to the road lane's segment ids.
static func _edge_row(
	entry_id: StringName,
	from: Vector2,
	to: Vector2,
	segment_id: StringName,
	kind: StringName,
	edge_class: StringName,
	profile_id: StringName
) -> Dictionary:
	var suffix := kind
	return {
		"key": StringName("g:link:%s" % entry_id),
		"a": StringName("n:entry:%s" % entry_id),
		"b": StringName("n:ext:%s:%s" % [segment_id, suffix]),
		"a_pos": from,
		"b_pos": to,
		"points": PackedVector2Array([from, to]),
		"class": edge_class,
		"profile_id": profile_id,
		"is_curve": false,
		"bulge": 0.0,
		"source": &"generated",
		"a_external_node_id": &"",
		"b_external_node_id": &"",
		"road_segment_id": segment_id,
		"link_kind": kind,
	}


static func _crossing_preview(
	kind: StringName,
	point: Vector2,
	tangent: Vector2,
	target: Vector2,
	arms: int
) -> Dictionary:
	if kind == KIND_CROSSING:
		var reach := 8.0
		return {
			"kind": &"crossing",
			"arms": arms,
			"points": PackedVector2Array([
				point - tangent * reach, point + tangent * reach,
			]),
			"circle": point,
		}
	return {"kind": &"link", "points": PackedVector2Array([target, point])}


static func _curb_polygon(
	point: Vector2,
	right: Vector2,
	side: float,
	half: float,
	sidewalk: float
) -> PackedVector2Array:
	var inner := point + right * side * half
	var outer := point + right * side * (half + maxf(sidewalk, 0.0))
	return PackedVector2Array([inner, outer, outer + Vector2(-right.y, right.x) * 1.5,
		inner + Vector2(-right.y, right.x) * 1.5])


# --- segment search ------------------------------------------------------------------------


static func _nearest_segment(
	pos: Vector2,
	segments: Array[Dictionary],
	max_distance: float
) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := max_distance
	for segment in segments:
		var points: PackedVector2Array = segment["points"]
		if points.size() < 2:
			continue
		var hit := StreetGraph.project_on_polyline(pos, points)
		var distance := float(hit["distance"])
		if distance > best_distance:
			continue
		var index := int(hit["index"])
		var next := mini(index + 1, points.size() - 1)
		var tangent := points[next] - points[index]
		if tangent.length_squared() <= 0.000001:
			continue
		best_distance = distance
		best = {
			"segment": segment,
			"point": hit["point"],
			"distance": distance,
			"s": float(hit["s"]),
			"tangent": tangent.normalized(),
		}
	return best


## The nearest endpoint of this segment's own polyline, or `{}` when both are over `radius`
## away. Only a segment's real ends can be joined without inventing a node.
static func _near_endpoint(points: PackedVector2Array, pos: Vector2, radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := radius
	for index in [0, points.size() - 1]:
		var distance := pos.distance_to(points[index])
		if distance <= best_distance:
			best_distance = distance
			best = {"index": index, "pos": points[index], "distance": distance}
	return best


static func _as_vector2(value: Variant) -> Vector2:
	if value is Vector2:
		return value as Vector2
	if value is Vector3:
		var point: Vector3 = value
		return Vector2(point.x, point.z)
	if value is Array:
		var row: Array = value
		if row.size() >= 2:
			return Vector2(float(row[0]), float(row[1]))
	return Vector2.ZERO


static func _issue(code: StringName, severity: StringName, reason: String, target: StringName) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": target,
	}
