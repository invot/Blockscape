class_name RoofPieceGeometry
extends RefCounted
## BC3.1 — one roof piece in, reusable surfaces and measurements out.
##
## No CSG, no nodes, no treasury. Geometry goes into a caller-owned RoofSurfaceSet
## (one surface per material bucket), so BC4.2 can merge several pieces into one
## building mesh. Measurements are metres and square metres only; a caller prices
## them in integer cents with its own table.
##
## Winding: every roof triangle is emitted with an upward normal, every trim face
## with its outward normal. MeshSurfaceSet fixes the vertex order from the normal,
## so no consumer has to re-orient a surface. Degenerate triangles are counted and
## dropped, never stored (acceptance: no invalid triangles).

const ROOF_LIFT := 0.02
const FASCIA_HEIGHT := 0.3
const FASCIA_OFFSET := 0.03
const GUTTER_WIDTH := 0.12
const GUTTER_DEPTH := 0.1
const PARAPET_THICKNESS := 0.2
const COPING_LIP := 0.04
const COPING_HEIGHT := 0.06
const MANSARD_BAND := 1.2
const MANSARD_LOW_DEG := 70.0
const MANSARD_HIGH_DEG := 20.0
const GAMBREL_LOWER_EXTRA_DEG := 30.0
const GAMBREL_MIN_LOWER_DEG := 30.0
const GAMBREL_MAX_LOWER_DEG := 75.0
const BARREL_BANDS := 10
const BARREL_END_SAMPLES := 10
const DOME_RINGS := 4
const EPSILON := 0.0001

const ISSUE_GEOMETRY_FAILED := &"roof_geometry_failed"
const ISSUE_OVERHANG_LIMITED := &"roof_overhang_limited"
const ISSUE_HIP_FALLBACK := &"roof_hip_fallback"
const ISSUE_OPEN_END := &"roof_open_end"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

## Per-piece accumulator. One instance per build_piece() call.
class BuildContext extends RefCounted:
	var surfaces: RoofSurfaceSet
	var origin := Vector2.ZERO
	var piece_id: StringName = &""
	var base_y := 0.0
	var eave_y := 0.0
	var overhang := 0.0
	var material_roof := &"roof"
	var material_trim := &"trim"
	var material_gutter := &"trim"
	var failed := false
	var triangles := 0
	var bad_triangles := 0
	var projected_area := 0.0
	var roof_area := 0.0
	var end_area := 0.0
	var trim_area := 0.0
	var gutter_area := 0.0
	var soffit_area := 0.0
	var eave_length := 0.0
	var ridge_length := 0.0
	var hip_length := 0.0
	var fascia_length := 0.0
	var gutter_length := 0.0
	var parapet_length := 0.0
	var coping_length := 0.0
	var crown_length := 0.0
	var cap_area := 0.0
	var max_height := 0.0
	var trim_points: Array[Dictionary] = []
	var trim_counts: Dictionary = {}
	var issues: Array[Dictionary] = []


static func build_piece(
	piece: Dictionary,
	surfaces: RoofSurfaceSet,
	origin: Vector2 = Vector2.ZERO
) -> Dictionary:
	var ctx := BuildContext.new()
	ctx.surfaces = surfaces
	ctx.origin = origin
	ctx.piece_id = StringName(piece.get("piece_id", piece.get("roof_id", "roof")))
	ctx.base_y = float(piece.get("base_y", 0.0))
	ctx.eave_y = ctx.base_y + ROOF_LIFT
	var profile := StringName(piece.get("profile", RoofProfileCatalog.PROFILE_FLAT))
	var handles := RoofProfileCatalog.clamp_handles(profile, piece.get("handles", {}))
	var slots: Dictionary = piece.get("slots", {}) if piece.get("slots", {}) is Dictionary else {}
	ctx.material_roof = _slot(slots, &"roof", &"roof")
	ctx.material_trim = _slot(slots, &"trim", &"trim")
	ctx.material_gutter = _slot(slots, &"gutter", &"trim")
	var outline := _clean(piece.get("outline", null))
	if outline.size() < 3:
		_add_issue(ctx, ISSUE_GEOMETRY_FAILED, SEVERITY_BLOCKING,
			"The roof piece has no simple outline.", ctx.piece_id)
		return _result(ctx, profile, handles)
	ctx.projected_area = absf(Geom2D.signed_area(outline))
	match profile:
		RoofProfileCatalog.PROFILE_GABLE:
			_build_gable(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_HIP:
			_build_hip(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_DUTCH:
			_build_dutch(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_MANSARD:
			_build_mansard(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_GAMBREL:
			_build_gambrel(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_SHED:
			_build_shed(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_PARAPET:
			_build_flat(ctx, outline, handles, true)
		RoofProfileCatalog.PROFILE_BARREL:
			_build_barrel(ctx, outline, handles)
		RoofProfileCatalog.PROFILE_DOME:
			_build_dome(ctx, outline, handles)
		_:
			_build_flat(ctx, outline, handles, false)
	return _result(ctx, profile, handles)


# --- flat / parapet ----------------------------------------------------------


static func _build_flat(
	ctx: BuildContext,
	outline: PackedVector2Array,
	handles: Dictionary,
	with_parapet: bool
) -> void:
	var overhang := 0.0 if with_parapet else float(handles["overhang"])
	var expanded := _expanded(ctx, outline, overhang)
	var params := {"kind": "flat", "eave": ctx.eave_y}
	if _emit_field(ctx, expanded, params, &"roof") == 0:
		_fail(ctx, "The flat roof could not be triangulated.")
		return
	if with_parapet:
		_append_parapet(ctx, expanded, ctx.eave_y, float(handles["parapet_height"]))
	else:
		_append_eaves(ctx, outline, expanded, _all_edges(expanded))


# --- gable -------------------------------------------------------------------


static func _build_gable(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var params := _ridge_params(expanded, ctx.eave_y, float(handles["pitch_deg"]))
	var halves := _split_on_ridge(expanded, params)
	var emitted := 0
	for half in halves:
		emitted += _emit_field(ctx, half, params, &"roof")
	if emitted == 0:
		_fail(ctx, "The gable slopes could not be triangulated.")
		return
	var ridge := _line_segment(expanded, bool(params["along_x"]), float(params["ridge_coord"]))
	_measure_ridge(ctx, ridge, params)
	_append_ridge_ends(ctx, expanded, ridge, params)
	_append_eaves(ctx, outline, expanded, _eave_edges(expanded, params))
	_add_ridge_trim(ctx, ridge, params)
	_add_rake_trim(ctx, expanded, ridge, params)


static func _append_ridge_ends(
	ctx: BuildContext,
	poly: PackedVector2Array,
	ridge: PackedVector2Array,
	params: Dictionary
) -> void:
	if ridge.size() != 2:
		return
	var along_x := bool(params["along_x"])
	for point in ridge:
		var edge := _edge_containing(poly, point)
		if edge.is_empty():
			_open_end(ctx, "The gable end is open: the ridge does not meet a straight end edge. Use a hip or flat roof for a closed end.")
			continue
		if absf((edge["tangent"] as Vector2).dot(Vector2(1, 0) if along_x else Vector2(0, 1))) > 0.35:
			_open_end(ctx, "The gable end is open: the end edge is not square to the ridge. Use a hip or flat roof for a closed end.")
			continue
		var ridge_y := _height_at(params, point) + 0.0005
		var a_y := _height_at(params, edge["a"] as Vector2) + 0.0005
		var b_y := _height_at(params, edge["b"] as Vector2) + 0.0005
		if ridge_y - maxf(a_y, b_y) <= 0.001:
			continue
		var outward := _outward_from(ctx, poly, point)
		_emit_oriented(
			ctx,
			_world(ctx, point, ridge_y),
			_world(ctx, edge["a"] as Vector2, a_y),
			_world(ctx, edge["b"] as Vector2, b_y),
			outward,
			&"end"
		)


# --- Dutch / half-hip --------------------------------------------------------


static func _build_dutch(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var params := _ridge_params(expanded, ctx.eave_y, float(handles["pitch_deg"]))
	var ridge := _line_segment(expanded, bool(params["along_x"]), float(params["ridge_coord"]))
	if ridge.size() != 2:
		_build_gable(ctx, outline, handles)
		return
	if float(handles["pitch_deg"]) <= 0.01:
		_build_gable(ctx, outline, handles)
		return
	var ridge_len := ridge[0].distance_to(ridge[1])
	var half_depth := float(params["half_depth"])
	var inset := clampf(ridge_len * 0.28, 0.3, half_depth * 1.2)
	inset = minf(inset, ridge_len * 0.45)
	var direction := (ridge[1] - ridge[0]).normalized()
	var short_a := ridge[0] + direction * inset
	var short_b := ridge[1] - direction * inset
	if short_a.distance_to(short_b) < 0.5:
		_build_gable(ctx, outline, handles)
		return
	var planes: Array[Dictionary] = []
	for pair in [[ridge[0], short_a], [ridge[1], short_b]]:
		var plane := _end_plane(ctx, expanded, pair[0] as Vector2, pair[1] as Vector2, params)
		if not plane.is_empty():
			planes.append(plane)
	if planes.is_empty():
		_build_gable(ctx, outline, handles)
		return
	var halves := _split_on_ridge(expanded, params)
	var emitted := 0
	for half in halves:
		emitted += _emit_clipped_field(ctx, half, params, planes)
	if emitted == 0:
		_build_gable(ctx, outline, handles)
		return
	for plane in planes:
		var ridge_point: Vector3 = plane["ridge"]
		var eave_a: Vector3 = plane["eave_a"]
		var eave_b: Vector3 = plane["eave_b"]
		_emit_oriented(ctx, ridge_point, eave_a, eave_b, plane["normal"] as Vector3, &"end")
	ctx.ridge_length = short_a.distance_to(short_b)
	ctx.max_height = _height_at(params, short_a) - ctx.base_y
	_append_eaves(ctx, outline, expanded, _eave_edges(expanded, params))
	var short_ridge := PackedVector2Array([short_a, short_b])
	_add_ridge_trim(ctx, short_ridge, params)
	for plane in planes:
		_add_trim(ctx, &"rake", plane["ridge"] as Vector3, plane["normal"] as Vector3, Vector3.UP)


## A vertical cut plane through the eave edge and the shortened ridge point.
## `normal` points away from the building; the roof keeps dot(normal) <= 0.
static func _end_plane(
	ctx: BuildContext,
	poly: PackedVector2Array,
	ridge_full: Vector2,
	ridge_short: Vector2,
	params: Dictionary
) -> Dictionary:
	var edge := _edge_containing(poly, ridge_full)
	if edge.is_empty():
		return {}
	var along_x := bool(params["along_x"])
	var axis := Vector2(1, 0) if along_x else Vector2(0, 1)
	if absf((edge["tangent"] as Vector2).dot(axis)) > 0.35:
		return {}
	var eave := float(params["eave"])
	var ridge_y := _height_at(params, ridge_short)
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var pa := Vector3(a.x, eave, a.y)
	var pb := Vector3(b.x, eave, b.y)
	var pr := Vector3(ridge_short.x, ridge_y, ridge_short.y)
	var normal := (pb - pa).cross(pr - pa)
	if normal.length_squared() <= 0.00000001:
		return {}
	normal = normal.normalized()
	var centre := Vector3(_centroid(poly).x, eave, _centroid(poly).y)
	if normal.dot(centre - pa) > 0.0:
		normal = -normal
	return {
		"normal": normal,
		"point": pa,
		"ridge": pr,
		"eave_a": _world(ctx, a, eave),
		"eave_b": _world(ctx, b, eave),
		"a": a,
		"b": b,
	}


# --- hip ---------------------------------------------------------------------


static func _build_hip(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var centre := _centroid(expanded)
	var radius := _inradius(expanded, centre)
	if radius <= 0.1:
		_fail(ctx, "The hip roof needs a footprint wider than 0.2 m.")
		return
	var pitch := deg_to_rad(float(handles["pitch_deg"]))
	var rise := radius * tan(pitch)
	var ridge_y := ctx.eave_y + rise
	var inner := _inset(expanded, radius)
	var count := expanded.size()
	if inner.size() != count:
		# Apex fallback: every eave point rises to one ridge point.
		var apex := _world(ctx, centre, ridge_y)
		for i in count:
			var a := _world(ctx, expanded[i], ctx.eave_y)
			var b := _world(ctx, expanded[(i + 1) % count], ctx.eave_y)
			_emit_oriented(ctx, a, b, apex, _up_face(ctx, a, b, apex), &"roof")
		ctx.hip_length = _perimeter(expanded)
		ctx.max_height = ctx.eave_y + rise - ctx.base_y
		_add_trim(ctx, &"hip", apex, Vector3.UP, Vector3.FORWARD)
	else:
		for i in count:
			var j := (i + 1) % count
			var a := _world(ctx, expanded[i], ctx.eave_y)
			var b := _world(ctx, expanded[j], ctx.eave_y)
			if inner[i].distance_to(inner[j]) <= 0.01:
				var apex := _world(ctx, (inner[i] + inner[j]) * 0.5, ridge_y)
				_emit_oriented(ctx, a, b, apex, _up_face(ctx, a, b, apex), &"roof")
			else:
				var c := _world(ctx, inner[j], ridge_y)
				var d := _world(ctx, inner[i], ridge_y)
				_emit_oriented(ctx, a, b, c, _up_face(ctx, a, b, c), &"roof")
				_emit_oriented(ctx, a, c, d, _up_face(ctx, a, c, d), &"roof")
		ctx.hip_length = _perimeter(expanded)
		ctx.max_height = ctx.eave_y + rise - ctx.base_y
		if absf(Geom2D.signed_area(inner)) > 0.05 and Geom2D.is_simple(inner):
			ctx.cap_area = absf(Geom2D.signed_area(inner))
			_emit_field(ctx, inner, {"kind": "flat", "eave": ridge_y}, &"roof")
			var inner_centre := _centroid(inner)
			_add_trim(ctx, &"hip", _world(ctx, inner_centre, ridge_y + 0.001), Vector3.UP, Vector3.FORWARD)
	_append_eaves(ctx, outline, expanded, _all_edges(expanded))


# --- mansard -----------------------------------------------------------------


static func _build_mansard(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var centre := _centroid(expanded)
	var radius := _inradius(expanded, centre)
	if radius <= 0.3:
		_fail(ctx, "The mansard roof needs a footprint wider than 0.6 m.")
		return
	var band := clampf(MANSARD_BAND, 0.2, radius * 0.6)
	var lower := _inset(expanded, band)
	var guard := 0
	while lower.size() != expanded.size() and guard < 4:
		band *= 0.6
		guard += 1
		if band < 0.12:
			break
		lower = _inset(expanded, band)
	if lower.size() != expanded.size():
		_add_issue(ctx, ISSUE_HIP_FALLBACK, SEVERITY_ADVISORY,
			"The mansard band did not fit; the piece was built as a hip roof.", ctx.piece_id)
		_build_hip(ctx, outline, handles)
		return
	var y1 := ctx.eave_y + band * tan(deg_to_rad(MANSARD_LOW_DEG))
	if not _emit_ring(ctx, expanded, lower, ctx.eave_y, y1):
		_fail(ctx, "The mansard lower band could not be built.")
		return
	var lower_radius := _inradius(lower, _centroid(lower))
	var y2 := y1 + lower_radius * tan(deg_to_rad(MANSARD_HIGH_DEG))
	var upper := _inset(lower, lower_radius)
	if upper.size() == lower.size():
		if _emit_ring(ctx, lower, upper, y1, y2):
			if absf(Geom2D.signed_area(upper)) > 0.05 and Geom2D.is_simple(upper):
				ctx.cap_area = absf(Geom2D.signed_area(upper))
				_emit_field(ctx, upper, {"kind": "flat", "eave": y2}, &"roof")
				_add_trim(ctx, &"hip", _world(ctx, _centroid(upper), y2 + 0.001), Vector3.UP, Vector3.FORWARD)
			ctx.max_height = y2 - ctx.base_y
	else:
		var apex := _world(ctx, _centroid(lower), y2)
		for i in lower.size():
			var a := _world(ctx, lower[i], y1)
			var b := _world(ctx, lower[(i + 1) % lower.size()], y1)
			_emit_oriented(ctx, a, b, apex, _up_face(ctx, a, b, apex), &"roof")
		ctx.max_height = y2 - ctx.base_y
		_add_trim(ctx, &"hip", apex, Vector3.UP, Vector3.FORWARD)
	ctx.hip_length = _perimeter(expanded)
	_append_eaves(ctx, outline, expanded, _all_edges(expanded))


# --- gambrel -----------------------------------------------------------------


static func _build_gambrel(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var pitch := float(handles["pitch_deg"])
	var params := _ridge_params(expanded, ctx.eave_y, pitch)
	var half_depth := float(params["half_depth"])
	var break_inset := clampf(half_depth * 0.35, 0.4, half_depth * 0.6)
	if half_depth <= 0.6 or break_inset >= half_depth - 0.05:
		_build_gable(ctx, outline, handles)
		return
	var break_run := half_depth - break_inset
	var lower_deg := clampf(pitch + GAMBREL_LOWER_EXTRA_DEG, GAMBREL_MIN_LOWER_DEG, GAMBREL_MAX_LOWER_DEG)
	params["kind"] = "gambrel"
	params["break_inset"] = break_inset
	params["break_run"] = break_run
	params["tan_low"] = tan(deg_to_rad(lower_deg))
	params["tan_up"] = tan(deg_to_rad(pitch))
	var across := float(params["ridge_coord"])
	var along_x := bool(params["along_x"])
	var normal := Vector2(0, 1) if along_x else Vector2(1, 0)
	var low_split := _clip(expanded, _across_point(along_x, across - break_run), normal)
	var mid := _clip(_clip(expanded, _across_point(along_x, across - break_run), -normal),
		_across_point(along_x, across + break_run), normal)
	var high_split := _clip(expanded, _across_point(along_x, across + break_run), -normal)
	var emitted := _emit_field(ctx, low_split, params, &"roof")
	emitted += _emit_field(ctx, mid, params, &"roof")
	emitted += _emit_field(ctx, high_split, params, &"roof")
	if emitted == 0:
		_fail(ctx, "The gambrel bands could not be triangulated.")
		return
	var ridge := _line_segment(expanded, along_x, across)
	_measure_ridge(ctx, ridge, params)
	var break_y := ctx.eave_y + break_inset * float(params["tan_low"])
	var ridge_y := break_y + break_run * float(params["tan_up"])
	ctx.max_height = ridge_y - ctx.base_y
	_append_gambrel_ends(ctx, expanded, ridge, params, break_y, ridge_y)
	_append_eaves(ctx, outline, expanded, _eave_edges(expanded, params))
	_add_ridge_trim(ctx, ridge, params)


static func _append_gambrel_ends(
	ctx: BuildContext,
	poly: PackedVector2Array,
	ridge: PackedVector2Array,
	params: Dictionary,
	break_y: float,
	ridge_y: float
) -> void:
	if ridge.size() != 2:
		return
	var along_x := bool(params["along_x"])
	var across := float(params["ridge_coord"])
	var half_depth := float(params["half_depth"])
	var break_inset := float(params["break_inset"])
	var targets := PackedFloat32Array([
		across - half_depth,
		across - (half_depth - break_inset),
		across,
		across + (half_depth - break_inset),
		across + half_depth,
	])
	var heights := PackedFloat32Array([
		ctx.eave_y,
		break_y,
		ridge_y,
		break_y,
		ctx.eave_y,
	])
	for point in ridge:
		var edge := _edge_containing(poly, point)
		if edge.is_empty():
			_open_end(ctx, "The gambrel end is open: the ridge does not meet a straight end edge. Use a hip or flat roof for a closed end.")
			continue
		var a: Vector2 = edge["a"]
		var b: Vector2 = edge["b"]
		var ca := a.y if along_x else a.x
		var cb := b.y if along_x else b.x
		if absf(cb - ca) < half_depth * 1.9:
			_open_end(ctx, "The gambrel end is open: the end edge does not span the roof. Use a hip or flat roof for a closed end.")
			continue
		var axis := Vector2(1, 0) if along_x else Vector2(0, 1)
		if absf((edge["tangent"] as Vector2).dot(axis)) > 0.35:
			_open_end(ctx, "The gambrel end is open: the end edge is not square to the ridge. Use a hip or flat roof for a closed end.")
			continue
		var points3: Array[Vector3] = []
		for index in targets.size():
			var t := (targets[index] - ca) / (cb - ca)
			if t < -0.001 or t > 1.001:
				points3.clear()
				break
			points3.append(_world(ctx, a.lerp(b, t), heights[index]))
		if points3.size() != targets.size():
			continue
		var outward := _outward_from(ctx, poly, point)
		for i in range(1, points3.size() - 1):
			_emit_oriented(ctx, points3[0], points3[i], points3[i + 1], outward, &"end")


# --- shed --------------------------------------------------------------------


static func _build_shed(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var bounds := _bounds(expanded)
	var along_x := bounds.size.x >= bounds.size.y
	var across_min := bounds.position.y if along_x else bounds.position.x
	var across_max := bounds.end.y if along_x else bounds.end.x
	var params := {
		"kind": "shed",
		"eave": ctx.eave_y,
		"along_x": along_x,
		"across_min": across_min,
		"across_max": across_max,
		"tan_pitch": tan(deg_to_rad(float(handles["pitch_deg"]))),
	}
	if _emit_field(ctx, expanded, params, &"roof") == 0:
		_fail(ctx, "The shed plane could not be triangulated.")
		return
	var high_rise := (across_max - across_min) * float(params["tan_pitch"])
	ctx.max_height = ctx.eave_y + high_rise - ctx.base_y
	var eave_edges := _eave_edges(expanded, params)
	_append_eaves(ctx, outline, expanded, eave_edges)
	var high := _line_segment(expanded, along_x, across_min)
	if high.size() == 2:
		_add_trim(ctx, &"ridge", _world(ctx, (high[0] + high[1]) * 0.5, ctx.eave_y + high_rise), Vector3.UP,
			_normal3((high[1] - high[0]).normalized()))


# --- barrel ------------------------------------------------------------------


static func _build_barrel(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var bounds := _bounds(expanded)
	var along_x := bounds.size.x >= bounds.size.y
	var across_min := bounds.position.y if along_x else bounds.position.x
	var across_max := bounds.end.y if along_x else bounds.end.x
	var span := maxf(0.2, across_max - across_min)
	var rise := span * 0.5 * sin(deg_to_rad(float(handles["pitch_deg"])))
	var params := {
		"kind": "barrel",
		"eave": ctx.eave_y,
		"along_x": along_x,
		"across_min": across_min,
		"span": span,
		"rise": rise,
	}
	var normal := Vector2(0, 1) if along_x else Vector2(1, 0)
	var emitted := 0
	for band in BARREL_BANDS:
		var low := _clip(expanded, _across_point(along_x, across_min + span * float(band) / BARREL_BANDS), -normal)
		var strip := _clip(low, _across_point(along_x, across_min + span * float(band + 1) / BARREL_BANDS), normal)
		emitted += _emit_field(ctx, strip, params, &"roof")
	if emitted == 0:
		_fail(ctx, "The barrel vault could not be triangulated.")
		return
	ctx.max_height = ctx.eave_y + rise - ctx.base_y
	var crown_coord := (across_min + across_max) * 0.5
	var crown := _line_segment(expanded, along_x, crown_coord)
	if crown.size() == 2:
		ctx.crown_length = crown[0].distance_to(crown[1])
		_add_trim(ctx, &"ridge", _world(ctx, (crown[0] + crown[1]) * 0.5, ctx.eave_y + rise), Vector3.UP,
			_normal3((crown[1] - crown[0]).normalized()))
	_append_barrel_ends(ctx, expanded, crown, params)
	_append_eaves(ctx, outline, expanded, _eave_edges(expanded, params))


static func _append_barrel_ends(
	ctx: BuildContext,
	poly: PackedVector2Array,
	crown: PackedVector2Array,
	params: Dictionary
) -> void:
	if crown.size() != 2:
		return
	var along_x := bool(params["along_x"])
	var rise := float(params["rise"])
	if rise <= 0.001:
		return
	var axis := Vector2(1, 0) if along_x else Vector2(0, 1)
	for point in crown:
		var edge := _edge_containing(poly, point)
		if edge.is_empty():
			_open_end(ctx, "The barrel end is open: the crown does not meet a straight end edge. Use a hip or flat roof for a closed end.")
			continue
		if absf((edge["tangent"] as Vector2).dot(axis)) > 0.35:
			_open_end(ctx, "The barrel end is open: the end edge is not square to the crown. Use a hip or flat roof for a closed end.")
			continue
		var a: Vector2 = edge["a"]
		var b: Vector2 = edge["b"]
		var points3: Array[Vector3] = []
		for sample in BARREL_END_SAMPLES + 1:
			var t := float(sample) / float(BARREL_END_SAMPLES)
			var p := a.lerp(b, t)
			points3.append(_world(ctx, p, ctx.eave_y + rise * sin(PI * t)))
		var outward := _outward_from(ctx, poly, point)
		for i in range(1, points3.size() - 1):
			_emit_oriented(ctx, points3[0], points3[i], points3[i + 1], outward, &"end")


# --- dome --------------------------------------------------------------------


static func _build_dome(ctx: BuildContext, outline: PackedVector2Array, handles: Dictionary) -> void:
	var expanded := _expanded(ctx, outline, float(handles["overhang"]))
	var centre := _centroid(outline)
	var max_radius := 0.0
	for point in expanded:
		max_radius = maxf(max_radius, centre.distance_to(point))
	if max_radius <= 0.2:
		_fail(ctx, "The dome needs a footprint wider than 0.4 m.")
		return
	var rise := max_radius * sin(deg_to_rad(float(handles["pitch_deg"])))
	var levels: Array[PackedVector3Array] = []
	for ring in range(DOME_RINGS, -1, -1):
		var t := float(ring) / float(DOME_RINGS)
		var points: PackedVector3Array = PackedVector3Array()
		if ring == 0:
			points.append(_world(ctx, centre, ctx.eave_y + rise))
		else:
			# The outer ring IS the eave line on any outline. Only the interior rings
			# follow the sphere, so an asymmetric footprint (a trapezoid, an L) still
			# closes on the fascia instead of leaving an open band at the near corners.
			var on_eave := ring == DOME_RINGS
			for point in expanded:
				var scaled := centre + (point - centre) * t
				var height := ctx.eave_y
				if not on_eave:
					var distance := centre.distance_to(scaled)
					var share := clampf(distance / max_radius, 0.0, 1.0)
					height = ctx.eave_y + rise * sqrt(maxf(0.0, 1.0 - share * share))
				points.append(_world(ctx, scaled, height))
		levels.append(points)
	var count := expanded.size()
	var emitted := 0
	for ring in DOME_RINGS:
		var outer := levels[ring]
		var inner := levels[ring + 1]
		if inner.size() == 1:
			var apex := inner[0]
			for i in count:
				var a := outer[i]
				var b := outer[(i + 1) % count]
				emitted += 1 if _emit_oriented(ctx, a, b, apex, _up_face(ctx, a, b, apex), &"roof") else 0
		else:
			for i in count:
				var j := (i + 1) % count
				var a := outer[i]
				var b := outer[j]
				var c := inner[j]
				var d := inner[i]
				emitted += 1 if _emit_oriented(ctx, a, b, c, _up_face(ctx, a, b, c), &"roof") else 0
				emitted += 1 if _emit_oriented(ctx, a, c, d, _up_face(ctx, a, c, d), &"roof") else 0
	if emitted == 0:
		_fail(ctx, "The dome shell could not be triangulated.")
		return
	ctx.max_height = ctx.eave_y + rise - ctx.base_y
	_add_trim(ctx, &"ridge", _world(ctx, centre, ctx.eave_y + rise + 0.001), Vector3.UP, Vector3.FORWARD)
	_append_eaves(ctx, outline, expanded, _all_edges(expanded))


# --- eaves, fascia, soffit, gutter, parapet ----------------------------------


static func _append_eaves(
	ctx: BuildContext,
	outline: PackedVector2Array,
	expanded: PackedVector2Array,
	edges: Array[Dictionary]
) -> void:
	if edges.is_empty():
		return
	ctx.eave_length = 0.0
	for edge in edges:
		ctx.eave_length += (edge["a"] as Vector2).distance_to(edge["b"] as Vector2)
		_append_fascia_edge(ctx, edge)
		if ctx.overhang > 0.05 and outline.size() == expanded.size():
			var index: int = edge["index"]
			_append_soffit_edge(
				ctx,
				outline[index],
				outline[(index + 1) % outline.size()],
				edge
			)
		_append_gutter_edge(ctx, edge)
		_add_eave_trim(ctx, edge)
	_add_downspouts(ctx, edges)


static func _append_fascia_edge(ctx: BuildContext, edge: Dictionary) -> void:
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var outward: Vector2 = edge["outward"]
	var a2 := a + outward * FASCIA_OFFSET
	var b2 := b + outward * FASCIA_OFFSET
	var top := ctx.eave_y + 0.001
	var bottom := ctx.eave_y - FASCIA_HEIGHT
	_emit_quad_oriented(
		ctx,
		_world(ctx, a2, top),
		_world(ctx, b2, top),
		_world(ctx, b2, bottom),
		_world(ctx, a2, bottom),
		_normal3(outward),
		&"trim"
	)
	ctx.fascia_length += a2.distance_to(b2)


static func _append_soffit_edge(
	ctx: BuildContext,
	inner_a: Vector2,
	inner_b: Vector2,
	edge: Dictionary
) -> void:
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var y := ctx.eave_y - FASCIA_HEIGHT
	_emit_quad_oriented(
		ctx,
		_world(ctx, inner_a, y),
		_world(ctx, inner_b, y),
		_world(ctx, b, y),
		_world(ctx, a, y),
		Vector3.DOWN,
		&"soffit"
	)
	ctx.soffit_area += _quad_area(
		_world(ctx, inner_a, y),
		_world(ctx, inner_b, y),
		_world(ctx, b, y),
		_world(ctx, a, y)
	)


static func _append_gutter_edge(ctx: BuildContext, edge: Dictionary) -> void:
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var outward: Vector2 = edge["outward"]
	var inner_a := a + outward * FASCIA_OFFSET
	var inner_b := b + outward * FASCIA_OFFSET
	var outer_a := a + outward * (FASCIA_OFFSET + GUTTER_WIDTH)
	var outer_b := b + outward * (FASCIA_OFFSET + GUTTER_WIDTH)
	var top := ctx.eave_y - 0.04
	var bottom := top - GUTTER_DEPTH
	_emit_quad_oriented(
		ctx,
		_world(ctx, outer_a, top),
		_world(ctx, outer_b, top),
		_world(ctx, outer_b, bottom),
		_world(ctx, outer_a, bottom),
		_normal3(outward),
		&"gutter"
	)
	_emit_quad_oriented(
		ctx,
		_world(ctx, outer_a, bottom),
		_world(ctx, outer_b, bottom),
		_world(ctx, inner_b, bottom),
		_world(ctx, inner_a, bottom),
		Vector3.DOWN,
		&"gutter"
	)
	_emit_quad_oriented(
		ctx,
		_world(ctx, inner_b, top),
		_world(ctx, inner_a, top),
		_world(ctx, inner_a, bottom),
		_world(ctx, inner_b, bottom),
		_normal3(-outward),
		&"gutter"
	)
	ctx.gutter_length += a.distance_to(b)


static func _add_downspouts(ctx: BuildContext, edges: Array[Dictionary]) -> void:
	var seen: Dictionary = {}
	for edge in edges:
		var a: Vector2 = edge["a"]
		var key := "%d,%d" % [roundi(a.x * 100.0), roundi(a.y * 100.0)]
		if seen.has(key):
			continue
		seen[key] = true
		var normal: Vector2 = edge["outward"]
		_add_trim(
			ctx,
			&"downspout",
			_world(ctx, a + normal * (FASCIA_OFFSET + GUTTER_WIDTH * 0.5), ctx.eave_y - FASCIA_HEIGHT),
			_normal3(normal),
			_normal3((edge["tangent"] as Vector2))
		)


static func _add_eave_trim(ctx: BuildContext, edge: Dictionary) -> void:
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var midpoint := (a + b) * 0.5
	var outward: Vector2 = edge["outward"]
	var tangent := _normal3((edge["tangent"] as Vector2))
	_add_trim(ctx, &"fascia", _world(ctx, midpoint, ctx.eave_y - FASCIA_HEIGHT * 0.5), _normal3(outward), tangent)
	if ctx.overhang > 0.001:
		_add_trim(ctx, &"soffit", _world(ctx, midpoint, ctx.eave_y - FASCIA_HEIGHT), Vector3.DOWN, tangent)
	_add_trim(
		ctx,
		&"gutter",
		_world(ctx, midpoint + outward * (FASCIA_OFFSET + GUTTER_WIDTH * 0.5), ctx.eave_y - 0.04 - GUTTER_DEPTH * 0.5),
		_normal3(outward),
		tangent
	)


static func _append_parapet(ctx: BuildContext, poly: PackedVector2Array, top_y: float, height: float) -> void:
	var wall_top := top_y + height
	var cap_top := wall_top + COPING_HEIGHT
	var half := PARAPET_THICKNESS * 0.5
	var outer := _offset(poly, half, true)
	var inner := _inset(poly, half)
	var outer_ok := outer.size() == poly.size()
	var inner_ok := inner.size() == poly.size()
	var count := poly.size()
	for i in count:
		var j := (i + 1) % count
		var a := poly[i]
		var b := poly[j]
		var tangent := (b - a).normalized()
		var outward := Vector2(tangent.y, -tangent.x)
		var oa := outer[i] if outer_ok else a + outward * half
		var ob := outer[j] if outer_ok else b + outward * half
		var ia := inner[i] if inner_ok else a - outward * half
		var ib := inner[j] if inner_ok else b - outward * half
		_emit_quad_oriented(
			ctx,
			_world(ctx, oa, top_y),
			_world(ctx, ob, top_y),
			_world(ctx, ob, wall_top),
			_world(ctx, oa, wall_top),
			_normal3(outward),
			&"trim"
		)
		_emit_quad_oriented(
			ctx,
			_world(ctx, ib, top_y),
			_world(ctx, ia, top_y),
			_world(ctx, ia, wall_top),
			_world(ctx, ib, wall_top),
			_normal3(-outward),
			&"trim"
		)
		var cap_out_a := oa + outward * COPING_LIP
		var cap_out_b := ob + outward * COPING_LIP
		var cap_in_a := ia - outward * COPING_LIP
		var cap_in_b := ib - outward * COPING_LIP
		_emit_quad_oriented(
			ctx,
			_world(ctx, cap_in_a, cap_top),
			_world(ctx, cap_in_b, cap_top),
			_world(ctx, cap_out_b, cap_top),
			_world(ctx, cap_out_a, cap_top),
			Vector3.UP,
			&"trim"
		)
		_emit_quad_oriented(
			ctx,
			_world(ctx, cap_out_a, wall_top),
			_world(ctx, cap_out_b, wall_top),
			_world(ctx, cap_out_b, cap_top),
			_world(ctx, cap_out_a, cap_top),
			_normal3(outward),
			&"trim"
		)
		_emit_quad_oriented(
			ctx,
			_world(ctx, cap_in_b, wall_top),
			_world(ctx, cap_in_a, wall_top),
			_world(ctx, cap_in_a, cap_top),
			_world(ctx, cap_in_b, cap_top),
			_normal3(-outward),
			&"trim"
		)
		ctx.parapet_length += a.distance_to(b)
		ctx.coping_length += a.distance_to(b)
		_add_trim(
			ctx,
			&"coping",
			_world(ctx, (oa + ob) * 0.5 + outward * COPING_LIP, cap_top),
			Vector3.UP,
			_normal3(tangent)
		)
	ctx.max_height = maxf(ctx.max_height, cap_top - ctx.base_y)
	_add_downspouts(ctx, _all_edges(poly))


# --- emission ----------------------------------------------------------------


static func _emit_field(
	ctx: BuildContext,
	poly: PackedVector2Array,
	params: Dictionary,
	category: StringName
) -> int:
	if poly.size() < 3:
		return 0
	var indices := Geom2D.triangulate(poly)
	if indices.is_empty():
		ctx.bad_triangles += 1
		return 0
	var emitted := 0
	for i in range(0, indices.size() - 2, 3):
		var a := poly[indices[i]]
		var b := poly[indices[i + 1]]
		var c := poly[indices[i + 2]]
		var pa := _world(ctx, a, _height_at(params, a))
		var pb := _world(ctx, b, _height_at(params, b))
		var pc := _world(ctx, c, _height_at(params, c))
		if _emit_up(ctx, pa, pb, pc, category):
			emitted += 1
	return emitted


static func _emit_clipped_field(
	ctx: BuildContext,
	poly: PackedVector2Array,
	params: Dictionary,
	planes: Array[Dictionary]
) -> int:
	var indices := Geom2D.triangulate(poly)
	if indices.is_empty():
		ctx.bad_triangles += 1
		return 0
	var emitted := 0
	for i in range(0, indices.size() - 2, 3):
		var a := poly[indices[i]]
		var b := poly[indices[i + 1]]
		var c := poly[indices[i + 2]]
		var pa := _world(ctx, a, _height_at(params, a))
		var pb := _world(ctx, b, _height_at(params, b))
		var pc := _world(ctx, c, _height_at(params, c))
		var wanted := _up_face(ctx, pa, pb, pc)
		if wanted == Vector3.ZERO:
			ctx.bad_triangles += 1
			continue
		var points := PackedVector3Array([pa, pb, pc])
		var inside := true
		for plane in planes:
			points = _clip_polygon_3d(points, plane["point"] as Vector3, plane["normal"] as Vector3)
			if points.size() < 3:
				inside = false
				break
		if not inside:
			continue
		for j in range(1, points.size() - 1):
			var cross := (points[j] - points[0]).cross(points[j + 1] - points[0])
			if cross.length_squared() <= 0.0000000001:
				continue
			if _emit_oriented(ctx, points[0], points[j], points[j + 1], wanted, &"roof"):
				emitted += 1
	return emitted


static func _emit_up(ctx: BuildContext, a: Vector3, b: Vector3, c: Vector3, category: StringName) -> bool:
	var wanted := _up_face(ctx, a, b, c)
	if wanted == Vector3.ZERO:
		return false
	return _emit_oriented(ctx, a, b, c, wanted, category)


static func _emit_oriented(
	ctx: BuildContext,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	wanted: Vector3,
	category: StringName
) -> bool:
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000000001 or wanted.length_squared() <= 0.0000000001:
		ctx.bad_triangles += 1
		return false
	ctx.surfaces.add_triangle(a, b, c, wanted.normalized(), _material(ctx, category))
	ctx.triangles += 1
	var area := cross.length() * 0.5
	match category:
		&"roof":
			ctx.roof_area += area
		&"end":
			ctx.end_area += area
		&"soffit":
			ctx.trim_area += area
			ctx.soffit_area += area
		&"gutter":
			ctx.gutter_area += area
		_:
			ctx.trim_area += area
	return true


static func _emit_quad_oriented(
	ctx: BuildContext,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	wanted: Vector3,
	category: StringName
) -> void:
	_emit_oriented(ctx, a, b, c, wanted, category)
	_emit_oriented(ctx, a, c, d, wanted, category)


static func _up_face(_ctx: BuildContext, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000000001:
		return Vector3.ZERO
	var normal := cross.normalized()
	return -normal if normal.y < 0.0 else normal


static func _material(ctx: BuildContext, category: StringName) -> StringName:
	match category:
		&"roof", &"end":
			return ctx.material_roof
		&"gutter":
			return ctx.material_gutter
		_:
			return ctx.material_trim


static func _quad_area(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	return (b - a).cross(c - a).length() * 0.5 + (c - a).cross(d - a).length() * 0.5


# --- rings -------------------------------------------------------------------


static func _emit_ring(
	ctx: BuildContext,
	outer: PackedVector2Array,
	inner: PackedVector2Array,
	y_outer: float,
	y_inner: float
) -> bool:
	var count := outer.size()
	if inner.size() != count:
		return false
	var emitted := 0
	for i in count:
		var j := (i + 1) % count
		var a := _world(ctx, outer[i], y_outer)
		var b := _world(ctx, outer[j], y_outer)
		if inner[i].distance_to(inner[j]) <= 0.01:
			var apex := _world(ctx, (inner[i] + inner[j]) * 0.5, y_inner)
			emitted += 1 if _emit_up(ctx, a, b, apex, &"roof") else 0
		else:
			var c := _world(ctx, inner[j], y_inner)
			var d := _world(ctx, inner[i], y_inner)
			emitted += 1 if _emit_up(ctx, a, b, c, &"roof") else 0
			emitted += 1 if _emit_up(ctx, a, c, d, &"roof") else 0
	return emitted > 0


# --- measurements ------------------------------------------------------------


static func _measure_ridge(ctx: BuildContext, ridge: PackedVector2Array, params: Dictionary) -> void:
	if ridge.size() != 2:
		return
	ctx.ridge_length = ridge[0].distance_to(ridge[1])
	ctx.max_height = maxf(ctx.max_height, _height_at(params, ridge[0]) - ctx.base_y)


static func _add_ridge_trim(ctx: BuildContext, ridge: PackedVector2Array, params: Dictionary) -> void:
	if ridge.size() != 2:
		return
	var tangent := _normal3((ridge[1] - ridge[0]).normalized())
	for point in ridge:
		_add_trim(ctx, &"ridge", _world(ctx, point, _height_at(params, point) + 0.001), Vector3.UP, tangent)
	_add_trim(ctx, &"ridge", _world(ctx, (ridge[0] + ridge[1]) * 0.5,
		_height_at(params, (ridge[0] + ridge[1]) * 0.5) + 0.001), Vector3.UP, tangent)


static func _add_rake_trim(
	ctx: BuildContext,
	poly: PackedVector2Array,
	ridge: PackedVector2Array,
	params: Dictionary
) -> void:
	for point in ridge:
		var outward := _outward_from(ctx, poly, point)
		_add_trim(ctx, &"rake", _world(ctx, point, _height_at(params, point) + 0.001), outward, Vector3.UP)


static func _add_trim(
	ctx: BuildContext,
	kind: StringName,
	position: Vector3,
	normal: Vector3,
	tangent: Vector3
) -> void:
	var index := int(ctx.trim_counts.get(kind, 0))
	ctx.trim_counts[kind] = index + 1
	ctx.trim_points.append({
		"id": StringName("%s_%s_%d" % [ctx.piece_id, kind, index]),
		"piece_id": ctx.piece_id,
		"kind": kind,
		"position": position,
		"normal": normal.normalized() if normal.length_squared() > 0.0000000001 else Vector3.UP,
		"tangent": tangent.normalized() if tangent.length_squared() > 0.0000000001 else Vector3.RIGHT,
	})


# --- plan-space helpers ------------------------------------------------------


static func _ridge_params(poly: PackedVector2Array, eave: float, pitch: float) -> Dictionary:
	var bounds := _bounds(poly)
	var along_x := bounds.size.x >= bounds.size.y
	return {
		"kind": "gable",
		"eave": eave,
		"along_x": along_x,
		"ridge_coord": bounds.get_center().y if along_x else bounds.get_center().x,
		"half_depth": bounds.size.y * 0.5 if along_x else bounds.size.x * 0.5,
		"tan_pitch": tan(deg_to_rad(pitch)),
	}


static func _height_at(params: Dictionary, point: Vector2) -> float:
	var kind := String(params.get("kind", "flat"))
	var eave := float(params.get("eave", 0.0))
	var along_x := bool(params.get("along_x", true))
	var across := point.y if along_x else point.x
	match kind:
		"shed":
			return eave + maxf(0.0, float(params.get("across_max", 0.0)) - across) * float(params.get("tan_pitch", 0.0))
		"gable":
			var gap := absf(across - float(params.get("ridge_coord", 0.0)))
			return eave + maxf(0.0, float(params.get("half_depth", 0.0)) - gap) * float(params.get("tan_pitch", 0.0))
		"gambrel":
			var gap := absf(across - float(params.get("ridge_coord", 0.0)))
			var run := maxf(0.0, float(params.get("half_depth", 0.0)) - gap)
			var inset := float(params.get("break_inset", 0.0))
			if run <= inset:
				return eave + run * float(params.get("tan_low", 0.0))
			return eave + inset * float(params.get("tan_low", 0.0)) + (run - inset) * float(params.get("tan_up", 0.0))
		"barrel":
			var span := maxf(0.0001, float(params.get("span", 0.0)))
			var t := clampf((across - float(params.get("across_min", 0.0))) / span, 0.0, 1.0)
			return eave + float(params.get("rise", 0.0)) * sin(PI * t)
		_:
			return eave


static func _split_on_ridge(poly: PackedVector2Array, params: Dictionary) -> Array[PackedVector2Array]:
	var along_x := bool(params["along_x"])
	var coordinate := float(params["ridge_coord"])
	var origin := Vector2(0, coordinate) if along_x else Vector2(coordinate, 0)
	var normal := Vector2(0, 1) if along_x else Vector2(1, 0)
	var out: Array[PackedVector2Array] = []
	out.append(_clip(poly, origin, normal))
	out.append(_clip(poly, origin, -normal))
	return out


static func _eave_edges(poly: PackedVector2Array, params: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var eave := float(params.get("eave", 0.0))
	for edge in _all_edges(poly):
		var a: Vector2 = edge["a"]
		var b: Vector2 = edge["b"]
		var midpoint := (a + b) * 0.5
		if (
			absf(_height_at(params, a) - eave) <= 0.01
			and absf(_height_at(params, b) - eave) <= 0.01
			and absf(_height_at(params, midpoint) - eave) <= 0.01
		):
			out.append(edge)
	return out


static func _all_edges(poly: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var count := poly.size()
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var tangent := (b - a).normalized()
		if tangent == Vector2.ZERO:
			continue
		out.append({
			"index": i,
			"a": a,
			"b": b,
			"tangent": tangent,
			"outward": Vector2(tangent.y, -tangent.x),
		})
	return out


static func _line_segment(poly: PackedVector2Array, along_x: bool, coordinate: float) -> PackedVector2Array:
	var hits: Array[Vector2] = []
	var count := poly.size()
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var ca := a.y if along_x else a.x
		var cb := b.y if along_x else b.x
		if absf(ca - coordinate) <= 0.000001 and absf(cb - coordinate) <= 0.000001:
			hits.append(a)
			hits.append(b)
		elif (ca - coordinate) * (cb - coordinate) < 0.0:
			hits.append(a.lerp(b, (coordinate - ca) / (cb - ca)))
	var unique: Array[Vector2] = []
	for point in hits:
		var duplicate := false
		for existing in unique:
			if existing.distance_to(point) <= 0.0001:
				duplicate = true
				break
		if not duplicate:
			unique.append(point)
	if unique.size() < 2:
		return PackedVector2Array()
	unique.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.x < b.x if along_x else a.y < b.y
	)
	return PackedVector2Array([unique[0], unique[unique.size() - 1]])


static func _edge_containing(poly: PackedVector2Array, point: Vector2) -> Dictionary:
	for edge in _all_edges(poly):
		var closest := Geometry2D.get_closest_point_to_segment(point, edge["a"] as Vector2, edge["b"] as Vector2)
		if closest.distance_to(point) <= 0.002:
			return edge
	return {}


static func _clip(
	poly: PackedVector2Array,
	origin: Vector2,
	normal: Vector2
) -> PackedVector2Array:
	if poly.size() < 3:
		return PackedVector2Array()
	var out := PackedVector2Array()
	var count := poly.size()
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var da := normal.dot(a - origin)
		var db := normal.dot(b - origin)
		var a_in := da <= 0.000001
		var b_in := db <= 0.000001
		if a_in and b_in:
			out.append(b)
		elif a_in and not b_in:
			out.append(a.lerp(b, da / (da - db)))
		elif not a_in and b_in:
			out.append(a.lerp(b, da / (da - db)))
			out.append(b)
	return _dedupe(out)


static func _clip_polygon_3d(
	points: PackedVector3Array,
	plane_point: Vector3,
	plane_normal: Vector3
) -> PackedVector3Array:
	if points.size() < 3:
		return PackedVector3Array()
	var out := PackedVector3Array()
	var count := points.size()
	for i in count:
		var a := points[i]
		var b := points[(i + 1) % count]
		var da := plane_normal.dot(a - plane_point)
		var db := plane_normal.dot(b - plane_point)
		var a_in := da <= 0.000001
		var b_in := db <= 0.000001
		if a_in and b_in:
			out.append(b)
		elif a_in and not b_in:
			out.append(a.lerp(b, da / (da - db)))
		elif not a_in and b_in:
			out.append(a.lerp(b, da / (da - db)))
			out.append(b)
	return _dedupe3(out)


static func _dedupe3(points: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for point in points:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.00001:
			out.append(point)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) <= 0.00001:
		out.remove_at(out.size() - 1)
	return out


static func _across_point(along_x: bool, coordinate: float) -> Vector2:
	return Vector2(0, coordinate) if along_x else Vector2(coordinate, 0)


static func _outward_from(ctx: BuildContext, poly: PackedVector2Array, point: Vector2) -> Vector3:
	var centre := _centroid(poly)
	var direction := point - centre
	if direction.length_squared() <= 0.00000001:
		return Vector3.UP
	return _normal3(direction.normalized())


static func _expanded(ctx: BuildContext, poly: PackedVector2Array, overhang: float) -> PackedVector2Array:
	ctx.overhang = 0.0
	if overhang <= 0.001:
		return poly.duplicate()
	var expanded := _offset(poly, overhang, true)
	if expanded == poly:
		_add_issue(ctx, ISSUE_OVERHANG_LIMITED, SEVERITY_ADVISORY,
			"The overhang could not be applied to this outline; the roof edge follows the wall.",
			ctx.piece_id)
		return poly.duplicate()
	ctx.overhang = overhang
	return expanded


# --- polygon helpers ---------------------------------------------------------


static func _clean(value: Variant) -> PackedVector2Array:
	var raw := PackedVector2Array()
	if value is PackedVector2Array:
		raw = value
	elif value is Array:
		for row in value as Array:
			if row is Vector2:
				raw.append(row)
			else:
				return PackedVector2Array()
	else:
		return PackedVector2Array()
	var out := PackedVector2Array()
	for point in raw:
		if not point.is_finite():
			return PackedVector2Array()
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.00001:
			out.append(point)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) <= 0.00001:
		out.remove_at(out.size() - 1)
	if out.size() < 3 or not Geom2D.is_simple(out):
		return PackedVector2Array()
	if absf(Geom2D.signed_area(out)) <= 0.00001:
		return PackedVector2Array()
	return Geom2D.to_ccw(out)


static func _dedupe(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.00001:
			out.append(point)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) <= 0.00001:
		out.remove_at(out.size() - 1)
	return out


## Miter offset. `outward` false insets and may legally collapse to a line or a
## point (a rectangle hip ridge), so it does not demand a simple result.
static func _offset(poly: PackedVector2Array, distance: float, outward: bool) -> PackedVector2Array:
	var result := _offset_raw(poly, distance, outward)
	if result.size() != poly.size():
		return poly.duplicate()
	if outward:
		if not Geom2D.is_simple(result):
			return poly.duplicate()
		if Geom2D.signed_area(result) < Geom2D.signed_area(poly) - 0.01:
			return poly.duplicate()
	return result


static func _inset(poly: PackedVector2Array, distance: float) -> PackedVector2Array:
	if distance <= 0.001 or poly.size() < 3:
		return poly.duplicate()
	var result := _offset_raw(poly, distance, false)
	if result.size() != poly.size():
		return PackedVector2Array()
	var original_area := Geom2D.signed_area(poly)
	var offset_area := Geom2D.signed_area(result)
	if absf(offset_area) > 0.01 and signf(offset_area) != signf(original_area):
		return PackedVector2Array()
	for i in poly.size():
		if result[i].distance_to(poly[i]) > distance * 3.0 + 0.01:
			return PackedVector2Array()
	return result


static func _offset_raw(
	poly: PackedVector2Array,
	distance: float,
	outward: bool
) -> PackedVector2Array:
	var count := poly.size()
	if count < 3 or absf(distance) <= 0.00001:
		return poly.duplicate()
	var ccw := Geom2D.signed_area(poly) > 0.0
	var out := PackedVector2Array()
	for i in count:
		var previous := poly[(i - 1 + count) % count]
		var here := poly[i]
		var next := poly[(i + 1) % count]
		var previous_direction := (here - previous).normalized()
		var next_direction := (next - here).normalized()
		var previous_normal := _outward_normal(previous_direction, ccw, outward)
		var next_normal := _outward_normal(next_direction, ccw, outward)
		var fallback := here + (previous_normal + next_normal).normalized() * absf(distance)
		var hit: Variant = Geometry2D.line_intersects_line(
			previous + previous_normal * absf(distance),
			previous_direction,
			here + next_normal * absf(distance),
			next_direction
		)
		var point := fallback
		if hit is Vector2:
			point = hit
		var limit := absf(distance) * 4.0 + 0.25
		if point.distance_to(here) > limit:
			point = here + (point - here).normalized() * limit
		out.append(point)
	return out


static func _outward_normal(direction: Vector2, ccw: bool, outward: bool) -> Vector2:
	var normal := Vector2(direction.y, -direction.x) if ccw else Vector2(-direction.y, direction.x)
	return normal if outward else -normal


static func _centroid(poly: PackedVector2Array) -> Vector2:
	if poly.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in poly:
		sum += point
	return sum / float(poly.size())


static func _inradius(poly: PackedVector2Array, centre: Vector2) -> float:
	var best := INF
	var count := poly.size()
	for i in count:
		var closest := Geometry2D.get_closest_point_to_segment(centre, poly[i], poly[(i + 1) % count])
		best = minf(best, centre.distance_to(closest))
	return 0.0 if best == INF else best


static func _bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var minimum := poly[0]
	var maximum := poly[0]
	for point in poly:
		minimum.x = minf(minimum.x, point.x)
		minimum.y = minf(minimum.y, point.y)
		maximum.x = maxf(maximum.x, point.x)
		maximum.y = maxf(maximum.y, point.y)
	return Rect2(minimum, maximum - minimum)


static func _perimeter(poly: PackedVector2Array) -> float:
	var total := 0.0
	var count := poly.size()
	for i in count:
		total += poly[i].distance_to(poly[(i + 1) % count])
	return total


static func _world(ctx: BuildContext, point: Vector2, y: float) -> Vector3:
	return Vector3(point.x - ctx.origin.x, y, point.y - ctx.origin.y)


static func _normal3(value: Vector2) -> Vector3:
	if value.length_squared() <= 0.0000000001:
		return Vector3.ZERO
	return Vector3(value.x, 0.0, value.y).normalized()


static func _slot(slots: Dictionary, key: StringName, fallback: StringName) -> StringName:
	var raw: Variant = slots.get(key, null)
	if raw == null:
		raw = slots.get(String(key), null)
	if raw == null:
		return fallback
	var value := StringName(str(raw))
	return value if not String(value).is_empty() else fallback


# --- issues and result -------------------------------------------------------


static func _add_issue(
	ctx: BuildContext,
	code: StringName,
	severity: StringName,
	reason: String,
	target: StringName,
	alternatives: Array = []
) -> void:
	for existing in ctx.issues:
		if StringName((existing as Dictionary).get("code", &"")) == code:
			return
	var alternative_ids: Array[StringName] = []
	for raw in alternatives:
		alternative_ids.append(StringName(raw))
	ctx.issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target": target,
		"alternatives": alternative_ids,
		"can_subdivide": false,
	})


static func _open_end(ctx: BuildContext, reason: String) -> void:
	_add_issue(ctx, ISSUE_OPEN_END, SEVERITY_ADVISORY, reason, ctx.piece_id,
		[RoofProfileCatalog.PROFILE_HIP, RoofProfileCatalog.PROFILE_FLAT])


static func _fail(ctx: BuildContext, reason: String) -> void:
	ctx.failed = true
	_add_issue(ctx, ISSUE_GEOMETRY_FAILED, SEVERITY_BLOCKING, reason, ctx.piece_id)


static func _result(ctx: BuildContext, profile: StringName, handles: Dictionary) -> Dictionary:
	var slope_factor := 0.0
	if ctx.projected_area > 0.0001:
		slope_factor = ctx.roof_area / ctx.projected_area
	return {
		"ok": not ctx.failed,
		"piece_id": ctx.piece_id,
		"profile": profile,
		"handles": handles.duplicate(true),
		"issues": ctx.issues,
		"triangle_count": ctx.triangles,
		"bad_triangle_count": ctx.bad_triangles,
		"trim_points": ctx.trim_points,
		"quantities": {
			"profile": String(profile),
			"projected_area_m2": ctx.projected_area,
			"roof_surface_area_m2": ctx.roof_area,
			"end_area_m2": ctx.end_area,
			"surface_area_m2": ctx.roof_area + ctx.end_area,
			"trim_area_m2": ctx.trim_area,
			"gutter_area_m2": ctx.gutter_area,
			"soffit_area_m2": ctx.soffit_area,
			"cap_area_m2": ctx.cap_area,
			"slope_factor": slope_factor,
			"eave_length_m": ctx.eave_length,
			"ridge_length_m": ctx.ridge_length,
			"hip_length_m": ctx.hip_length,
			"fascia_length_m": ctx.fascia_length,
			"gutter_length_m": ctx.gutter_length,
			"parapet_length_m": ctx.parapet_length,
			"coping_length_m": ctx.coping_length,
			"crown_length_m": ctx.crown_length,
			"max_height_m": ctx.max_height,
			"trim_point_count": ctx.trim_points.size(),
			"triangle_count": ctx.triangles,
			"bad_triangle_count": ctx.bad_triangles,
		},
	}
