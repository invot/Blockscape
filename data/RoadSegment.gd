class_name RoadSegment
extends Resource
## One spline between exactly two nodes. Sampling is by arc length through
## Curve3D.sample_baked(), never uniform t, and the forward tangent is -basis.z
## (verified on 4.8-beta3; skills/03-roads-geometry.md §2).
##
## The baked curve and the plan-space polyline are cached on the segment and dropped
## by invalidate(). Both are derived data: control_points is the only source of truth.

const BAKE_INTERVAL_M := 0.5
const MIN_LENGTH_M := 2.0
const PLAN_CACHE_STEP := 0.5

var id: StringName = &""
var start_node_id: StringName = &""
var end_node_id: StringName = &""
var is_curve: bool = false
var is_bridge: bool = false
var bridge_style: int = 0
## World-space polyline the curve is baked through; at least two points, first and
## last equal to the two node positions.
var control_points := PackedVector3Array()
var profile: RoadProfile = null
var lane_markings: int = 1
var speed_limit_kph: float = 50.0
## Paths only (CR-099). path_id is the one identity of a drawn path: the pieces a crossing
## cuts it into share it. lot_id is set for a private path. widths holds the full width at
## every control point (empty: the profile's). handles are the indices of the control points
## a player can grab; the others are samples of the curve between them (empty: work them out).
var path_id: StringName = &""
var lot_id: StringName = &""
var widths := PackedFloat32Array()
var handles := PackedInt32Array()
## Authored curve data (Wave 3, additive). curve_version 0 is a legacy sampled polyline;
## version 1 evaluates the cubic Hermite curve through curve_knots, with optional
## tangent breaks at curve_corners and plan-tangent overrides in curve_tangents.
## control_points stays the canonical derived polyline used by render, crossing and cost.
var curve_version: int = 0
var curve_knots := PackedVector3Array()
var curve_corners := PackedInt32Array()
var curve_tangents := PackedVector3Array()
## Wave 4 (RB4.2, additive): lane add/taper/branch/merge interval rows. Empty on
## legacy roads, which keep their two-way cross-section and old save keys.
var lane_edits: Array[Dictionary] = []
## Arc length where this segment's v coordinate starts. The network sets it from a
## graph traversal so tiling does not restart at every joint (skills/03 §3).
var uv_origin_m: float = 0.0

var _curve: Curve3D = null
var _plan_points := PackedVector2Array()
var _plan_step: float = 0.0


func has_node(node_id: StringName) -> bool:
	return node_id == start_node_id or node_id == end_node_id


func get_other_node_id(node_id: StringName) -> StringName:
	if node_id == start_node_id:
		return end_node_id
	if node_id == end_node_id:
		return start_node_id
	return &""


func get_start_position() -> Vector3:
	if control_points.is_empty():
		return Vector3.ZERO
	return control_points[0]


func get_end_position() -> Vector3:
	if control_points.is_empty():
		return Vector3.ZERO
	return control_points[control_points.size() - 1]


## Belongs to one lot: walked on, but no street and no frontage.
func is_private() -> bool:
	return not lot_id.is_empty()


func get_total_width() -> float:
	if profile == null:
		return 0.0
	return profile.get_total_width()


func get_sidewalk_width() -> float:
	if profile == null:
		return 0.0
	return profile.get_sidewalk_width()


func is_authored_curve() -> bool:
	return curve_version == RoadCurve.VERSION and curve_knots.size() >= 2


## Store authored curve data. Unless `keep_points` is true, resample control_points now.
func set_authored(knots: PackedVector3Array, corners := PackedInt32Array(),
		tangents := PackedVector3Array(), keep_points := false) -> void:
	curve_version = RoadCurve.VERSION
	curve_knots = knots.duplicate()
	curve_corners = corners.duplicate()
	curve_tangents = tangents.duplicate()
	if keep_points and control_points.size() >= 2:
		if control_points[0] != curve_knots[0]:
			control_points[0] = curve_knots[0]
		if control_points[control_points.size() - 1] != curve_knots[curve_knots.size() - 1]:
			control_points[control_points.size() - 1] = curve_knots[curve_knots.size() - 1]
	else:
		control_points = RoadCurve.sample(curve_knots, curve_corners, curve_tangents)
	invalidate()


func clear_authored() -> void:
	curve_version = 0
	curve_knots = PackedVector3Array()
	curve_corners = PackedInt32Array()
	curve_tangents = PackedVector3Array()


func get_curve_anchors() -> Array[Dictionary]:
	return RoadCurve.anchors(self)


## Drop the baked curve and every derived cache. Called when control points or the
## profile change, and never needed after a plain length query.
func invalidate() -> void:
	_curve = null
	_plan_points = PackedVector2Array()
	_plan_step = 0.0


func get_curve() -> Curve3D:
	if _curve != null:
		return _curve
	var curve := Curve3D.new()
	# bake_interval must be set before the points are added or the bake is stale.
	curve.bake_interval = BAKE_INTERVAL_M
	for point in control_points:
		curve.add_point(point)
	_curve = curve
	return curve


func get_length() -> float:
	if control_points.size() < 2:
		return 0.0
	return get_curve().get_baked_length()


func sample_point(distance: float) -> Vector3:
	if control_points.is_empty():
		return Vector3.ZERO
	if control_points.size() < 2:
		return control_points[0]
	var length := get_length()
	if length <= 0.0001:
		return control_points[0]
	return get_curve().sample_baked(clampf(distance, 0.0, length))


func sample_transform(distance: float) -> Transform3D:
	if control_points.size() < 2:
		return Transform3D(Basis.IDENTITY, sample_point(distance))
	var length := get_length()
	if length <= 0.0001:
		return Transform3D(Basis.IDENTITY, control_points[0])
	return get_curve().sample_baked_with_rotation(clampf(distance, 0.0, length))


## Forward unit vector. sample_baked_with_rotation() returns a basis whose z points
## backwards, so the tangent is -basis.z; using +basis.z mirrors every cross-section.
func sample_tangent(distance: float) -> Vector3:
	var transform := sample_transform(distance)
	var tangent := -transform.basis.z
	if tangent.length_squared() <= 0.000001:
		var chord := get_end_position() - get_start_position()
		if chord.length_squared() <= 0.000001:
			return Vector3.FORWARD
		return chord.normalized()
	return tangent.normalized()


## Plan-space polyline resampled at `step` metres, cached for one step value.
func get_plan_polyline(step: float = PLAN_CACHE_STEP) -> PackedVector2Array:
	if step <= 0.0:
		step = PLAN_CACHE_STEP
	if _plan_step == step and not _plan_points.is_empty():
		return _plan_points
	var length := get_length()
	if length <= 0.0:
		if control_points.size() >= 2:
			var flat := PackedVector2Array()
			for point in control_points:
				flat.append(Vector2(point.x, point.z))
			return flat
		return PackedVector2Array()
	var count := maxi(2, int(ceil(length / step)) + 1)
	var out := PackedVector2Array()
	for i in count:
		var sample := sample_point(length * float(i) / float(count - 1))
		out.append(Vector2(sample.x, sample.z))
	_plan_points = out
	_plan_step = step
	return out


## AABB of the control points, grown by the road's half width when a profile exists.
func get_aabb() -> AABB:
	if control_points.is_empty():
		return AABB()
	var box := AABB(control_points[0], Vector3.ZERO)
	for point in control_points:
		box = box.expand(point)
	if profile != null:
		box = box.grow(profile.get_total_width() * 0.5)
	return box


