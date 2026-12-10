class_name DrivewayCurbPlan
extends RefCounted
## Curb cut and driveway apron planning for one RoadSegment (BC5.2).
##
## Pure: reads a RoadNetwork, returns a serializable plan and transient plan-space
## and mesh values. It never writes the graph, the terrain or the treasury, so a
## rejected or cancelled connection leaves road state byte-for-byte unchanged.
##
## Plan space is (x, z) in metres. A connection is resolved against the segment's
## real cross-section: the curb face is the asphalt edge from RoadProfile.get_asphalt_span(),
## the outer edge is half the total width, and the apron covers only the sidewalk
## band. The Building lot owns the paving beyond the outer edge.
##
## Stable codes are the refusal contract (§11): code + player-readable reason.
## Geometry is deterministic; geometry_key() is the canonical value key for caches
## and tests (the BC5.4 lesson: dictionary insertion order is not a cache key).

const VERSION := 1

## Driveway width is measured perpendicular to its centreline, not along the curb:
## an angled driveway therefore cuts a wider strip of curb (1 / cos(angle)).
const MIN_WIDTH_M := 2.4
const MAX_WIDTH_M := 12.0
const DEFAULT_WIDTH_M := 3.0
## The apron may leave the road normal by at most this much. Steeper approaches
## cross the sidewalk almost parallel to the curb and are not a driveway.
const MAX_ANGLE_DEG := 60.0
## A cut may not touch a junction apron. The margin is measured from the apron
## reach RoadIntersectionBuilder already uses to trim segments.
const MIN_NODE_CLEARANCE_M := 2.0
const JUNCTION_MARGIN_M := 0.5
## Two curb cuts on the same side must leave this much curb between them.
const PLAN_GAP_M := 0.5
## No sidewalk on the chosen side means there is no curb cut to make.
const MIN_SIDEWALK_M := 0.3
const SEARCH_REACH_M := 12.0
const SAMPLE_STEP_M := 0.5
const EPSILON := 0.0001
## Must match RoadMeshBuilder.SURFACE_LIFT_M; the BC5.2 test asserts it, so a
## change in one place fails the gate instead of leaving a 6 cm lip.
const SURFACE_LIFT_M := 0.06

const CODE_OK := &""
const CODE_INVALID_REQUEST := &"invalid_request"
const CODE_ROAD_UNAVAILABLE := &"road_unavailable"
const CODE_NO_ROAD := &"no_road"
const CODE_CURB_UNAVAILABLE := &"curb_unavailable"
const CODE_DRIVEWAY_TOO_NARROW := &"driveway_too_narrow"
const CODE_DRIVEWAY_TOO_WIDE := &"driveway_too_wide"
const CODE_ANGLE_OBLIQUE := &"driveway_angle_oblique"
const CODE_JUNCTION_CLEARANCE := &"junction_clearance"
const CODE_CURB_OVERLAP := &"curb_overlap"
const CODE_STALE_TARGET := &"stale_target"
const CODE_DUPLICATE := &"curb_plan_exists"


## Plan one connection without mutating anything.
##
## Request keys (all optional unless noted):
##   point: Vector2            world (x, z) near the curb; required when
##                             segment_id is absent and driveway is absent.
##   approach: Vector2         direction the driveway leaves the road (toward
##                             the lot). Defaults to the outward curb normal.
##   width_m: float            driveway width perpendicular to `approach`.
##   segment_id: StringName    target road; resolved from `point` when absent.
##   side: int                 +1 right curb, -1 left curb. Derived from `point`
##                             when absent; required when `point` is on the centreline.
##   s_m: float                arc distance along the segment (alternative to `point`).
##   driveway: PackedVector2Array  a site-plan spline; its road end becomes the point.
##   curb_plan_id: StringName  stable plan id; a new curb_<base36> id otherwise.
##   expected_revision: int    refuse when the network revision differs.
##   ground: Callable          optional (x, z) -> height for the preview mesh only.
##
## Result:
##   {ok: bool, code: StringName, reason: String, plan: Dictionary,
##    apron: PackedVector2Array, mesh: ArrayMesh, geometry_key: String,
##    revision: int}
## `plan` is primitives only and is what apply/save/restore carry. `apron` and
## `mesh` are derived and never serialized.
static func prepare(network: RoadNetwork, request: Dictionary, active_plans: Array = []) -> Dictionary:
	if network == null:
		return failure(CODE_ROAD_UNAVAILABLE, "No road network is available.")
	var resolved := _resolve_request(network, request)
	if not bool(resolved.get("ok", false)):
		return resolved

	var segment: RoadSegment = resolved["segment"]
	var profile := segment.profile
	var side := int(resolved["side"])
	var span := profile.get_asphalt_span()
	if span.size() < 2:
		return failure(CODE_CURB_UNAVAILABLE, "This road has no curb to cut.")
	var curb_offset := maxf(absf(span[0]), absf(span[1]))
	var outer_offset := profile.get_total_width() * 0.5
	var sidewalk_width := outer_offset - curb_offset
	if sidewalk_width < MIN_SIDEWALK_M:
		return failure(CODE_CURB_UNAVAILABLE, "This road has no sidewalk on that side.")

	var width := float(resolved["width"])
	var approach: Vector2 = resolved["approach"]
	var outward: Vector2 = resolved["outward"]
	var angle_deg := rad_to_deg(acos(clampf(approach.dot(outward), -1.0, 1.0)))
	var a_n := cos(deg_to_rad(angle_deg))
	if a_n <= 0.0001:
		return failure(CODE_ANGLE_OBLIQUE, "The driveway approach is parallel to the curb.")
	var along := approach.dot(resolved["tangent"])
	var s := float(resolved["s"])
	var half_cut := (width * 0.5) / a_n
	var curb_start := s - half_cut
	var curb_end := s + half_cut
	# The corridor crosses the whole sidewalk band at the same s width; the band
	# shifts along the road when the driveway is angled.
	var shift := sidewalk_width * (along / a_n)
	var lot_start := curb_start + shift
	var lot_end := curb_end + shift
	var cut_start := minf(curb_start, lot_start)
	var cut_end := maxf(curb_end, lot_end)
	var length := segment.get_length()
	var start_clear := _end_clearance(network, segment, true)
	var end_clear := _end_clearance(network, segment, false)
	if cut_start < start_clear or cut_end > length - end_clear:
		return failure(
			CODE_JUNCTION_CLEARANCE,
			"The curb cut is too close to a junction (%.1f m / %.1f m clear needed)."
			% [start_clear, end_clear]
		)

	var plan_id := StringName(str(request.get("curb_plan_id", "")))
	if plan_id.is_empty():
		plan_id = Ids.next(&"curb")
	else:
		for raw in active_plans:
			var other: Dictionary = raw
			if StringName(str(other.get("id", ""))) == plan_id:
				return failure(CODE_DUPLICATE, "A curb plan with this id already exists.")
	if plan_id.is_empty():
		return failure(CODE_INVALID_REQUEST, "Could not allocate a curb plan id.")

	var point: Vector2 = resolved["point"]
	var bounds := _apron_bounds(segment, side, cut_start, cut_end, curb_offset, outer_offset)
	var plan := {
		"version": VERSION,
		"id": String(plan_id),
		"segment_id": String(segment.id),
		"side": side,
		"s": s,
		"cut_start_m": cut_start,
		"cut_end_m": cut_end,
		"curb_start_m": curb_start,
		"curb_end_m": curb_end,
		"lot_start_m": lot_start,
		"lot_end_m": lot_end,
		"width_m": width,
		"angle_deg": angle_deg,
		"approach": [approach.x, approach.y],
		"point": [point.x, point.y],
		"curb_offset_m": curb_offset,
		"outer_offset_m": outer_offset,
		"sidewalk_width_m": sidewalk_width,
		"road_key": road_key(segment),
		"prepared_revision": network.get_revision(),
		"terrain_revision": terrain_revision(),
		"bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
	}

	var checked := validate(network, plan, active_plans)
	if not bool(checked.get("ok", false)):
		return checked
	var normalized: Dictionary = checked["plan"]
	var apron := apron_polygon(segment, normalized)
	var ground: Callable = request.get("ground", Callable()) if request.get("ground") is Callable else Callable()
	var mesh := build_apron_mesh(segment, normalized, ground)
	return {
		"ok": true,
		"code": CODE_OK,
		"reason": "",
		"plan": normalized,
		"apron": apron,
		"mesh": mesh,
		"geometry_key": geometry_key(normalized),
		"revision": network.get_revision(),
	}


## Re-check a stored plan against the current graph. Pure and idempotent: apply
## calls this before writing anything, so a stale or occupied plan is refused with
## no side effect. The road_key survives save/load; the prepared revision does not
## and is informational only.
static func validate(network: RoadNetwork, plan: Dictionary, active_plans: Array = []) -> Dictionary:
	if network == null:
		return failure(CODE_ROAD_UNAVAILABLE, "No road network is available.")
	var normalized := from_dict(plan)
	if normalized.is_empty():
		return failure(CODE_INVALID_REQUEST, "The curb plan is not a valid plan.")
	var segment := network.get_segment(StringName(str(normalized["segment_id"])))
	if segment == null:
		return failure(CODE_STALE_TARGET, "The road for this driveway no longer exists.")
	if segment.profile == null or segment.profile.is_path():
		return failure(CODE_CURB_UNAVAILABLE, "This road has no curb to cut.")
	if road_key(segment) != str(normalized["road_key"]):
		return failure(CODE_STALE_TARGET, "The road changed since this curb plan was prepared.")

	var length := segment.get_length()
	var cut_start := float(normalized["cut_start_m"])
	var cut_end := float(normalized["cut_end_m"])
	var curb_start := float(normalized["curb_start_m"])
	var curb_end := float(normalized["curb_end_m"])
	if cut_start < -0.001 or cut_end > length + 0.001 or cut_end - cut_start <= 0.001:
		return failure(CODE_STALE_TARGET, "The curb cut no longer fits this road.")

	var span := segment.profile.get_asphalt_span()
	if span.size() < 2:
		return failure(CODE_CURB_UNAVAILABLE, "This road has no curb to cut.")
	var curb_offset := maxf(absf(span[0]), absf(span[1]))
	var outer_offset := segment.profile.get_total_width() * 0.5
	var sidewalk_width := outer_offset - curb_offset
	if sidewalk_width < MIN_SIDEWALK_M:
		return failure(CODE_CURB_UNAVAILABLE, "This road has no sidewalk on that side.")
	if absf(float(normalized["curb_offset_m"]) - curb_offset) > 0.01:
		return failure(CODE_STALE_TARGET, "The road profile changed since this curb plan was prepared.")
	if absf(float(normalized["outer_offset_m"]) - outer_offset) > 0.01:
		return failure(CODE_STALE_TARGET, "The road profile changed since this curb plan was prepared.")
	if absf(float(normalized["sidewalk_width_m"]) - sidewalk_width) > 0.01:
		return failure(CODE_STALE_TARGET, "The road profile changed since this curb plan was prepared.")

	var width := float(normalized["width_m"])
	if width < MIN_WIDTH_M - EPSILON:
		return failure(CODE_DRIVEWAY_TOO_NARROW, "The driveway is narrower than %.1f m." % MIN_WIDTH_M)
	if width > MAX_WIDTH_M + EPSILON:
		return failure(CODE_DRIVEWAY_TOO_WIDE, "The driveway is wider than %.1f m." % MAX_WIDTH_M)
	var angle_deg := float(normalized["angle_deg"])
	if angle_deg > MAX_ANGLE_DEG + 0.01:
		return failure(CODE_ANGLE_OBLIQUE, "The driveway approach is too oblique.")
	var a_n := cos(deg_to_rad(angle_deg))
	if a_n <= 0.0001:
		return failure(CODE_ANGLE_OBLIQUE, "The driveway approach is parallel to the curb.")
	var s := float(normalized["s"])
	var half_cut := (width * 0.5) / a_n
	if absf(curb_start - (s - half_cut)) > 0.01 or absf(curb_end - (s + half_cut)) > 0.01:
		return failure(CODE_INVALID_REQUEST, "The curb plan interval does not match its width.")
	var approach_value: Variant = normalized["approach"]
	var tangent := segment.sample_tangent(s)
	var plan_tangent := Vector2(tangent.x, tangent.z)
	if plan_tangent.length_squared() <= 0.000001:
		return failure(CODE_STALE_TARGET, "The road direction is not available.")
	plan_tangent = plan_tangent.normalized()
	var outward := Vector2(-plan_tangent.y, plan_tangent.x) * float(int(normalized["side"]))
	var approach := Vector2(approach_value[0], approach_value[1])
	if approach.length_squared() <= 0.000001:
		return failure(CODE_INVALID_REQUEST, "The driveway approach has no direction.")
	approach = approach.normalized()
	if approach.dot(outward) <= 0.0:
		return failure(CODE_INVALID_REQUEST, "The driveway must leave the road.")
	var shift := sidewalk_width * (approach.dot(plan_tangent) / a_n)
	if absf(float(normalized["lot_start_m"]) - (curb_start + shift)) > 0.01:
		return failure(CODE_INVALID_REQUEST, "The curb plan interval does not match its angle.")
	if absf(float(normalized["lot_end_m"]) - (curb_end + shift)) > 0.01:
		return failure(CODE_INVALID_REQUEST, "The curb plan interval does not match its angle.")
	var expected_cut_start := minf(curb_start, curb_start + shift)
	var expected_cut_end := maxf(curb_end, curb_end + shift)
	if absf(cut_start - expected_cut_start) > 0.01 or absf(cut_end - expected_cut_end) > 0.01:
		return failure(CODE_INVALID_REQUEST, "The curb cut interval does not match its geometry.")

	var own_id := StringName(str(normalized["id"]))
	var own_segment := StringName(str(normalized["segment_id"]))
	var own_side := int(normalized["side"])
	for raw in active_plans:
		var other: Dictionary = raw
		if StringName(str(other.get("id", ""))) == own_id:
			continue
		if StringName(str(other.get("segment_id", ""))) != own_segment:
			continue
		if int(other.get("side", 0)) != own_side:
			continue
		var other_start := float(other.get("cut_start_m", 0.0))
		var other_end := float(other.get("cut_end_m", 0.0))
		if cut_start < other_end + PLAN_GAP_M and other_start < cut_end + PLAN_GAP_M:
			return failure(CODE_CURB_OVERLAP, "The curb cut overlaps another driveway.")

	return {
		"ok": true,
		"code": CODE_OK,
		"reason": "",
		"plan": normalized,
		"apron": PackedVector2Array(),
		"mesh": null,
		"geometry_key": geometry_key(normalized),
		"revision": network.get_revision(),
	}


## Cut rows for RoadMeshBuilder: one per plan on this segment.
static func cuts_for_plans(plans: Array, segment_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in plans:
		var plan: Dictionary = raw
		if StringName(str(plan.get("segment_id", ""))) != segment_id:
			continue
		out.append({
			"start_m": float(plan.get("cut_start_m", 0.0)),
			"end_m": float(plan.get("cut_end_m", 0.0)),
			"side": int(plan.get("side", 0)),
			"plan_id": String(plan.get("id", "")),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["start_m"]) < float(b["start_m"])
	)
	return out


## The apron footprint: the rectangle between the curb face and the outer edge
## over the full cut interval. The driveway corridor is inside it by construction,
## and the Building site paving starts at its outer edge.
static func apron_polygon(segment: RoadSegment, plan: Dictionary) -> PackedVector2Array:
	if segment == null or plan.is_empty():
		return PackedVector2Array()
	var cut_start := float(plan.get("cut_start_m", 0.0))
	var cut_end := float(plan.get("cut_end_m", 0.0))
	var side := int(plan.get("side", 0))
	var curb_offset := float(plan.get("curb_offset_m", 0.0))
	var outer_offset := float(plan.get("outer_offset_m", 0.0))
	if cut_end - cut_start <= 0.001 or absi(side) != 1:
		return PackedVector2Array()
	var first := _sample_frame(segment, cut_start, Callable())
	var last := _sample_frame(segment, cut_end, Callable())
	var curb_d := float(side) * curb_offset
	var outer_d := float(side) * outer_offset
	var left_curb: Vector3 = first["position"] + (first["right"] as Vector3) * curb_d
	var left_outer: Vector3 = first["position"] + (first["right"] as Vector3) * outer_d
	var right_curb: Vector3 = last["position"] + (last["right"] as Vector3) * curb_d
	var right_outer: Vector3 = last["position"] + (last["right"] as Vector3) * outer_d
	var polygon := PackedVector2Array([
		Vector2(left_curb.x, left_curb.z),
		Vector2(right_curb.x, right_curb.z),
		Vector2(right_outer.x, right_outer.z),
		Vector2(left_outer.x, left_outer.z),
	])
	return Geom2D.to_ccw(polygon)


## Render-only apron mesh, one "sidewalk" surface. The top ramps from road height
## at the curb face to the sidewalk top at the outer edge; two side triangles close
## the cut against the adjacent full-height sidewalk. No material reference is
## stored, so this stays serializable and renderer-agnostic.
static func build_apron_mesh(segment: RoadSegment, plan: Dictionary, ground: Callable = Callable()) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var normalized := from_dict(plan)
	if normalized.is_empty() or segment == null:
		return mesh
	if road_key(segment) != str(normalized.get("road_key", "")):
		return mesh
	var surface := build_apron_surface(segment, normalized, ground)
	if surface.is_empty():
		return mesh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.to_arrays())
	mesh.surface_set_name(mesh.get_surface_count() - 1, "sidewalk")
	return mesh


static func build_apron_surface(segment: RoadSegment, plan: Dictionary, ground: Callable = Callable()) -> MeshSurface:
	var surface := MeshSurface.new()
	if segment == null or plan.is_empty():
		return surface
	var cut_start := float(plan.get("cut_start_m", 0.0))
	var cut_end := float(plan.get("cut_end_m", 0.0))
	var side := int(plan.get("side", 0))
	var curb_offset := float(plan.get("curb_offset_m", 0.0))
	var outer_offset := float(plan.get("outer_offset_m", 0.0))
	if cut_end - cut_start <= 0.001 or absi(side) != 1 or outer_offset <= curb_offset:
		return surface
	var curb_d := float(side) * curb_offset
	var outer_d := float(side) * outer_offset
	var rise := RoadProfile.CURB_RISE
	var width := maxf(outer_offset - curb_offset, EPSILON)
	var slope := rise / width
	var count := maxi(2, int(ceil((cut_end - cut_start) / SAMPLE_STEP_M)) + 1)
	for i in count - 1:
		var s0 := cut_start + (cut_end - cut_start) * float(i) / float(count - 1)
		var s1 := cut_start + (cut_end - cut_start) * float(i + 1) / float(count - 1)
		var first := _sample_frame(segment, s0, ground)
		var last := _sample_frame(segment, s1, ground)
		if not bool(first.get("ok", false)) or not bool(last.get("ok", false)):
			continue
		var right: Vector3 = first["right"]
		var p_curb0: Vector3 = (first["position"] as Vector3) + right * curb_d + Vector3.UP * SURFACE_LIFT_M
		var p_outer0: Vector3 = (first["position"] as Vector3) + right * outer_d + Vector3.UP * (SURFACE_LIFT_M + rise)
		var p_curb1: Vector3 = (last["position"] as Vector3) + (last["right"] as Vector3) * curb_d + Vector3.UP * SURFACE_LIFT_M
		var p_outer1: Vector3 = (last["position"] as Vector3) + (last["right"] as Vector3) * outer_d + Vector3.UP * (SURFACE_LIFT_M + rise)
		var normal := (Vector3.UP - right * float(side) * slope).normalized()
		var v0 := (segment.uv_origin_m + s0) / RoadMeshBuilder.TILE_M
		var v1 := (segment.uv_origin_m + s1) / RoadMeshBuilder.TILE_M
		surface.add_quad(
			[p_curb0, p_outer0, p_outer1, p_curb1],
			normal,
			[Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1), Vector2(0.0, v1)],
			[Vector2(0.0, s0), Vector2(1.0, s0), Vector2(1.0, s1), Vector2(0.0, s1)]
		)
	_add_side_wall(surface, segment, cut_start, side, curb_d, outer_d, true, ground)
	_add_side_wall(surface, segment, cut_end, side, curb_d, outer_d, false, ground)
	return surface


static func road_key(segment: RoadSegment) -> String:
	if segment == null:
		return ""
	var parts := PackedStringArray([
		String(segment.id),
		String(segment.start_node_id),
		String(segment.end_node_id),
		segment.profile.signature() if segment.profile != null else "",
	])
	for point in segment.control_points:
		parts.append("%.3f,%.3f,%.3f" % [point.x, point.y, point.z])
	return "|".join(parts)


## Canonical geometry value key. Ignores the id and the runtime revision, so two
## plans for the same connection compare equal even after Resource reload.
static func geometry_key(plan: Dictionary) -> String:
	var normalized := from_dict(plan)
	if normalized.is_empty():
		return ""
	var point: Array = normalized["point"]
	return "%s|%d|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f" % [
		String(normalized["segment_id"]),
		int(normalized["side"]),
		float(normalized["s"]),
		float(normalized["cut_start_m"]),
		float(normalized["cut_end_m"]),
		float(normalized["curb_start_m"]),
		float(normalized["curb_end_m"]),
		float(normalized["lot_start_m"]),
		float(normalized["lot_end_m"]),
		float(normalized["width_m"]),
		float(normalized["angle_deg"]),
		float(point[0]),
		float(point[1]),
	]


static func plan_bounds(plan: Dictionary) -> Rect2:
	var raw: Variant = plan.get("bounds", [])
	if not (raw is Array):
		return Rect2()
	var values: Array = raw
	if values.size() < 4:
		return Rect2()
	return Rect2(
		Vector2(float(values[0]), float(values[1])),
		Vector2(float(values[2]), float(values[3]))
	)


static func terrain_revision() -> int:
	var terrain: Node = ServiceLocator.get_service(&"terrain")
	if terrain == null or not terrain.has_method("get_revision"):
		return 0
	return int(terrain.call("get_revision"))


## Normalise a stored plan. Unknown keys are dropped, missing or malformed
## required keys return {} so a caller skips one row instead of failing a load.
static func from_dict(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {}
	var data: Dictionary = value
	var plan_id := StringName(str(data.get("id", "")))
	var segment_id := StringName(str(data.get("segment_id", "")))
	var side := int(data.get("side", 0))
	if plan_id.is_empty() or segment_id.is_empty() or absi(side) != 1:
		return {}
	var required := [
		"s", "cut_start_m", "cut_end_m", "curb_start_m", "curb_end_m",
		"lot_start_m", "lot_end_m", "width_m", "angle_deg",
		"curb_offset_m", "outer_offset_m", "sidewalk_width_m",
	]
	for key in required:
		if not data.has(key):
			return {}
	var approach := _vec2(data.get("approach", []))
	var point := _vec2(data.get("point", []))
	if approach.is_empty() or point.is_empty():
		return {}
	var bounds := _vec4(data.get("bounds", []))
	if bounds.is_empty():
		return {}
	for key in required:
		if not is_finite(float(data[key])):
			return {}
	return {
		"version": int(data.get("version", VERSION)),
		"id": String(plan_id),
		"segment_id": String(segment_id),
		"side": side,
		"s": float(data["s"]),
		"cut_start_m": float(data["cut_start_m"]),
		"cut_end_m": float(data["cut_end_m"]),
		"curb_start_m": float(data["curb_start_m"]),
		"curb_end_m": float(data["curb_end_m"]),
		"lot_start_m": float(data["lot_start_m"]),
		"lot_end_m": float(data["lot_end_m"]),
		"width_m": float(data["width_m"]),
		"angle_deg": float(data["angle_deg"]),
		"approach": [approach[0], approach[1]],
		"point": [point[0], point[1]],
		"curb_offset_m": float(data["curb_offset_m"]),
		"outer_offset_m": float(data["outer_offset_m"]),
		"sidewalk_width_m": float(data["sidewalk_width_m"]),
		"road_key": str(data.get("road_key", "")),
		"prepared_revision": int(data.get("prepared_revision", 0)),
		"terrain_revision": int(data.get("terrain_revision", 0)),
		"bounds": [bounds[0], bounds[1], bounds[2], bounds[3]],
	}


static func to_dict(plan: Dictionary) -> Dictionary:
	return from_dict(plan)


static func failure(code: StringName, reason: String) -> Dictionary:
	return {
		"ok": false,
		"code": code,
		"reason": reason,
		"plan": {},
		"apron": PackedVector2Array(),
		"mesh": null,
		"geometry_key": "",
		"revision": 0,
	}


# --- request resolution -----------------------------------------------------

static func _resolve_request(network: RoadNetwork, request: Dictionary) -> Dictionary:
	var point_value: Variant = request.get("point", null)
	var driveway_value: Variant = request.get("driveway", PackedVector2Array())
	var segment: RoadSegment = null
	var point := Vector2.ZERO
	var has_point := point_value is Vector2
	if has_point:
		point = point_value
	if request.has("segment_id"):
		segment = network.get_segment(StringName(str(request.get("segment_id", ""))))
		if segment == null:
			return failure(CODE_NO_ROAD, "The selected road no longer exists.")
	if not has_point and driveway_value is PackedVector2Array:
		var spline: PackedVector2Array = driveway_value
		if spline.size() >= 2:
			var best_index := 0
			var best_distance := INF
			for i in spline.size():
				var near := network.nearest_segment(spline[i], SEARCH_REACH_M)
				if near.is_empty():
					continue
				var distance := float(near.get("distance", INF))
				if distance < best_distance:
					best_distance = distance
					best_index = i
			if best_distance < INF:
				point = spline[best_index]
				has_point = true
				if segment == null:
					var near := network.nearest_segment(point, SEARCH_REACH_M)
					if not near.is_empty():
						segment = network.get_segment(near["segment_id"])
				var other := spline[0] if best_index != 0 else spline[spline.size() - 1]
				request = request.duplicate()
				request["approach"] = (other - point).normalized()
	if segment == null and has_point:
		var near := network.nearest_segment(point, SEARCH_REACH_M)
		if near.is_empty():
			return failure(CODE_NO_ROAD, "No road is within %.0f m of the driveway." % SEARCH_REACH_M)
		segment = network.get_segment(near["segment_id"])
	if segment == null:
		return failure(CODE_NO_ROAD, "No road is within %.0f m of the driveway." % SEARCH_REACH_M)
	if segment.profile == null or segment.profile.is_path():
		return failure(CODE_CURB_UNAVAILABLE, "This road has no curb to cut.")

	var length := segment.get_length()
	if length <= 0.01:
		return failure(CODE_INVALID_REQUEST, "The road is too short for a driveway.")
	var located := {}
	if has_point:
		located = _closest_on_segment(segment, point)
		if located.is_empty():
			return failure(CODE_INVALID_REQUEST, "The driveway point is not on this road.")
	else:
		var s_value: Variant = request.get("s_m", null)
		if not (s_value is float or s_value is int):
			return failure(CODE_INVALID_REQUEST, "A curb point or an arc distance is required.")
		var s := clampf(float(s_value), 0.0, length)
		var sample := segment.sample_point(s)
		point = Vector2(sample.x, sample.z)
		located = {"s": s, "point": Vector2(sample.x, sample.z), "lateral": 0.0}
	var s := float(located["s"])
	if s < 0.0 or s > length:
		return failure(CODE_INVALID_REQUEST, "The driveway point is not on this road.")
	var tangent3 := segment.sample_tangent(s)
	var tangent := Vector2(tangent3.x, tangent3.z)
	if tangent.length_squared() <= 0.000001:
		return failure(CODE_INVALID_REQUEST, "The road direction is not available.")
	tangent = tangent.normalized()
	var right := Vector2(-tangent.y, tangent.x)
	var lateral := float(located.get("lateral", 0.0))
	var side := int(request.get("side", 0))
	if absi(side) != 1:
		if absf(lateral) <= 0.001:
			return failure(CODE_INVALID_REQUEST, "Choose which side of the road the driveway is on.")
		side = 1 if lateral > 0.0 else -1
	elif absf(lateral) > 0.001 and signf(lateral) != float(side):
		return failure(CODE_INVALID_REQUEST, "The driveway point is on the other side of the road.")
	var outward := right * float(side)
	var span := segment.profile.get_asphalt_span()
	if span.size() < 2:
		return failure(CODE_CURB_UNAVAILABLE, "This road has no curb to cut.")
	var curb_offset := maxf(absf(span[0]), absf(span[1]))
	var outer_offset := segment.profile.get_total_width() * 0.5
	if absf(lateral) < curb_offset - 0.05:
		return failure(CODE_INVALID_REQUEST, "The driveway point is on the road body.")
	if absf(lateral) > outer_offset + SEARCH_REACH_M:
		return failure(CODE_INVALID_REQUEST, "The driveway point is too far from the road.")
	if outer_offset - curb_offset < MIN_SIDEWALK_M:
		return failure(CODE_CURB_UNAVAILABLE, "This road has no sidewalk on that side.")

	var width_value: Variant = request.get("width_m", request.get("driveway_width_m", DEFAULT_WIDTH_M))
	if not (width_value is float or width_value is int):
		return failure(CODE_INVALID_REQUEST, "The driveway width is not a number.")
	var width := float(width_value)
	if not is_finite(width):
		return failure(CODE_INVALID_REQUEST, "The driveway width is not a number.")
	if width < MIN_WIDTH_M - EPSILON:
		return failure(CODE_DRIVEWAY_TOO_NARROW, "The driveway is narrower than %.1f m." % MIN_WIDTH_M)
	if width > MAX_WIDTH_M + EPSILON:
		return failure(CODE_DRIVEWAY_TOO_WIDE, "The driveway is wider than %.1f m." % MAX_WIDTH_M)

	var approach := outward
	var approach_value: Variant = request.get("approach", null)
	if approach_value is Vector2:
		approach = approach_value
	if approach.length_squared() <= 0.000001:
		return failure(CODE_INVALID_REQUEST, "The driveway approach has no direction.")
	approach = approach.normalized()
	if approach.dot(outward) <= 0.0:
		return failure(CODE_INVALID_REQUEST, "The driveway must leave the road.")
	var angle_deg := rad_to_deg(acos(clampf(approach.dot(outward), -1.0, 1.0)))
	if angle_deg > MAX_ANGLE_DEG + 0.01:
		return failure(
			CODE_ANGLE_OBLIQUE,
			"The driveway approach is %.0f° from the curb normal (max %.0f°)."
			% [angle_deg, MAX_ANGLE_DEG]
		)

	if request.has("expected_revision"):
		var expected := int(request.get("expected_revision"))
		if expected != network.get_revision():
			return failure(CODE_STALE_TARGET, "The road changed since this driveway was planned.")

	return {
		"ok": true,
		"code": CODE_OK,
		"reason": "",
		"segment": segment,
		"s": s,
		"side": side,
		"point": point,
		"tangent": tangent,
		"outward": outward,
		"approach": approach,
		"width": width,
		"angle_deg": angle_deg,
	}


static func _closest_on_segment(segment: RoadSegment, xz: Vector2) -> Dictionary:
	var points := segment.get_plan_polyline(SAMPLE_STEP_M)
	if points.size() < 2:
		return {}
	var best := {}
	var best_distance := INF
	var travelled := 0.0
	for i in points.size() - 1:
		var span := points[i + 1] - points[i]
		var span_length := span.length()
		if span_length <= 0.000001:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(xz, points[i], points[i + 1])
		var distance := xz.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			var tangent := span.normalized()
			var right := Vector2(-tangent.y, tangent.x)
			best = {
				"s": travelled + points[i].distance_to(closest),
				"point": closest,
				"lateral": (xz - closest).dot(right),
			}
		travelled += span_length
	return best


static func _end_clearance(network: RoadNetwork, segment: RoadSegment, at_start: bool) -> float:
	var node := network.get_road_node(
		segment.start_node_id if at_start else segment.end_node_id
	)
	if node == null:
		return MIN_NODE_CLEARANCE_M
	var incident: Array[RoadSegment] = []
	for raw_id in node.segment_ids:
		var other := network.get_segment(raw_id)
		if other != null:
			incident.append(other)
	if not RoadIntersectionBuilder.needs_slab(node, incident):
		return MIN_NODE_CLEARANCE_M
	return maxf(
		MIN_NODE_CLEARANCE_M,
		RoadIntersectionBuilder.apron_reach(node, incident) + JUNCTION_MARGIN_M
	)


static func _apron_bounds(
	segment: RoadSegment,
	side: int,
	cut_start: float,
	cut_end: float,
	curb_offset: float,
	outer_offset: float
) -> Rect2:
	var count := maxi(2, int(ceil((cut_end - cut_start) / SAMPLE_STEP_M)) + 1)
	var box := Rect2()
	var first := true
	for i in count:
		var s := cut_start + (cut_end - cut_start) * float(i) / float(count - 1)
		var frame := _sample_frame(segment, s, Callable())
		if not bool(frame.get("ok", false)):
			continue
		for lateral in [float(side) * curb_offset, float(side) * outer_offset]:
			var p: Vector3 = (frame["position"] as Vector3) + (frame["right"] as Vector3) * lateral
			if first:
				box = Rect2(Vector2(p.x, p.z), Vector2.ZERO)
				first = false
			else:
				box = box.expand(Vector2(p.x, p.z))
	return box


static func _sample_frame(segment: RoadSegment, distance: float, ground: Callable) -> Dictionary:
	if segment == null:
		return {"ok": false}
	var length := segment.get_length()
	if length <= 0.001:
		return {"ok": false}
	var clamped := clampf(distance, 0.0, length)
	var position := segment.sample_point(clamped)
	var tangent := segment.sample_tangent(clamped)
	var right := tangent.cross(Vector3.UP)
	if right.length_squared() <= 0.000001:
		right = Vector3.RIGHT
	right = right.normalized()
	var base := position.y
	if ground.is_valid():
		base = maxf(base, _draped_base(segment, clamped, ground))
	return {
		"ok": true,
		"position": Vector3(position.x, base, position.z),
		"right": right,
		"tangent": tangent,
		"base_y": base,
	}


## Mirror RoadMeshBuilder.drape() closely enough that the apron meets the road:
## the highest ground under this sample and its two neighbours, plus clearance.
static func _draped_base(segment: RoadSegment, distance: float, ground: Callable) -> float:
	if segment.profile == null:
		return segment.sample_point(distance).y
	var length := segment.get_length()
	var half := segment.profile.get_total_width() * 0.5 + RoadMeshBuilder.DRAPE_MARGIN_M
	var steps := maxi(2, int(ceil(half * 2.0 / RoadMeshBuilder.DRAPE_LATERAL_STEP_M)))
	var best := -INF
	for offset: float in [-RoadMeshBuilder.SAMPLE_STEP_M, 0.0, RoadMeshBuilder.SAMPLE_STEP_M]:
		var at := clampf(distance + offset, 0.0, length)
		var position := segment.sample_point(at)
		var tangent := segment.sample_tangent(at)
		var right := tangent.cross(Vector3.UP)
		if right.length_squared() <= 0.000001:
			right = Vector3.RIGHT
		right = right.normalized()
		for k in steps + 1:
			var lateral := -half + half * 2.0 * float(k) / float(steps)
			var point := position + right * lateral
			best = maxf(best, float(ground.call(point.x, point.z)))
	if best == -INF:
		return segment.sample_point(distance).y
	return best + RoadMeshBuilder.DRAPE_CLEARANCE_M


static func _add_side_wall(
	surface: MeshSurface,
	segment: RoadSegment,
	distance: float,
	side: int,
	curb_d: float,
	outer_d: float,
	at_start: bool,
	ground: Callable = Callable()
) -> void:
	# The top samples use the draped base; the wall must use the same frame or a
	# raised road leaves a vertical gap between the apron and its cut face.
	var frame := _sample_frame(segment, distance, ground)
	if not bool(frame.get("ok", false)):
		return
	var right: Vector3 = frame["right"]
	var position: Vector3 = frame["position"]
	var curb_low := position + right * curb_d + Vector3.UP * SURFACE_LIFT_M
	var curb_top := curb_low + Vector3.UP * RoadProfile.CURB_RISE
	var outer_top := position + right * outer_d + Vector3.UP * (SURFACE_LIFT_M + RoadProfile.CURB_RISE)
	var tangent: Vector3 = frame["tangent"]
	var normal := tangent if at_start else -tangent
	if normal.length_squared() <= 0.000001:
		normal = Vector3.UP
	normal = normal.normalized()
	surface.add_triangle(
		curb_low, curb_top, outer_top, normal,
		Vector2.ZERO, Vector2(0.0, 1.0), Vector2(1.0, 1.0),
		Vector2.ZERO, Vector2(0.0, 1.0), Vector2(1.0, 1.0)
	)


static func _vec2(value: Variant) -> Array:
	if not (value is Array):
		return []
	var values: Array = value
	if values.size() < 2:
		return []
	var x := float(values[0])
	var y := float(values[1])
	if not is_finite(x) or not is_finite(y):
		return []
	return [x, y]


static func _vec4(value: Variant) -> Array:
	if not (value is Array):
		return []
	var values: Array = value
	if values.size() < 4:
		return []
	var out: Array = []
	for i in 4:
		var number := float(values[i])
		if not is_finite(number):
			return []
		out.append(number)
	return out
