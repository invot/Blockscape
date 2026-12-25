class_name RoadPreview
extends Node3D
## The live draft: a dashed centreline plus the cross-section outline, blue when the
## plan is legal and red when it is not (ghost colours from skills/11 §3). One
## ImmediateMesh is reused; nothing is allocated per frame except the line vertices.

const VALID_COLOR := Color(0.239, 0.447, 0.769, 1.0)
const INVALID_COLOR := Color(0.820, 0.286, 0.357, 1.0)
const LINE_LIFT_M := 0.07
const DASH_ON_M := 0.9
const DASH_PERIOD_M := 1.8
## Smallest step the dash walk may take. At a dash boundary `fmod()` leaves ~1e-16 of a metre,
## the step measured zero and the walk never ended: the first real pointer motion over a 30 m
## stroke froze the game. 1 mm is invisible at any camera distance.
const MIN_DASH_STEP_M := 0.001

var _immediate: ImmediateMesh = null
var _instance: MeshInstance3D = null
var _material: StandardMaterial3D = null
var _frame: MeshInstance3D
var _surface: MeshInstance3D
var _view: RoadMoveView = null


func _ready() -> void:
	_ensure()


## The start marker, the nodes and a road being moved (BM11.6).
func view() -> RoadMoveView:
	if _view == null:
		_view = RoadMoveView.new()
		_view.name = "MoveView"
		_view.set_root(get_parent() as RoadRoot)
		add_child(_view)
	return _view


func show_draft(points: PackedVector3Array, profile: RoadProfile, valid: bool) -> void:
	_ensure()
	if _surface != null:
		_surface.hide()
	if _frame != null:
		_frame.hide()
	if _immediate == null:
		return
	_immediate.clear_surfaces()
	if points.size() < 2 or profile == null:
		return
	var root := get_parent() as RoadRoot
	if root != null:
		if _surface == null:
			_surface = MeshInstance3D.new()
			_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_surface)
		var span := 0.0
		for index in range(1, points.size()):
			span += points[index].distance_to(points[index - 1])
		if span > 0.05:
			var segment := RoadSegment.new()
			segment.profile = profile
			segment.control_points = points
			var mesh := RoadMeshBuilder.build(segment, 0.0, 0.0, RoadRoot.ground_sampler())
			for index in mesh.get_surface_count():
				mesh.surface_set_material(index, root._material_for(mesh.surface_get_name(index), profile))
			_surface.mesh = mesh
			_surface.show()
	var width := profile.get_total_width()
	var color := VALID_COLOR if valid else INVALID_COLOR
	var half := width * 0.5
	_immediate.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for side in [-1.0, 1.0]:
		var previous := Vector3.ZERO
		var has_previous := false
		for i in points.size():
			var right := _right_at(points, i)
			var point: Vector3 = points[i] + right * half * side
			point.y += LINE_LIFT_M + RoadProfile.CURB_RISE
			if has_previous:
				_immediate.surface_set_color(color)
				_immediate.surface_add_vertex(previous)
				_immediate.surface_set_color(color)
				_immediate.surface_add_vertex(point)
			previous = point
			has_previous = true
	if root == null:
		_add_dashes(points, color)
	for center in [points[0], points[-1]]:
		var previous: Vector3 = center + Vector3.RIGHT * 1.5
		for i in range(1, 21):
			var angle := TAU * float(i) / 20.0
			var point: Vector3 = center + Vector3(cos(angle), 0, sin(angle)) * 1.5
			_immediate.surface_set_color(color)
			_immediate.surface_add_vertex(previous)
			_immediate.surface_add_vertex(point)
			previous = point
	_immediate.surface_end()


func show_bridge(points: PackedVector3Array, width: float, style: int) -> void:
	if _frame == null:
		_frame = MeshInstance3D.new()
		_frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tint := StandardMaterial3D.new()
		tint.vertex_color_use_as_albedo = true
		tint.vertex_color_is_srgb = true
		_frame.material_override = tint
		add_child(_frame)
	var rights := PackedVector3Array()
	for i in points.size():
		rights.append(_right_at(points, i))
	var mesh := ArrayMesh.new()
	var frame := BridgeStructure.build(points, rights, width, TerrainService.get_height_at, style)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, frame.to_arrays())
	_frame.mesh = mesh
	_frame.show()


func clear() -> void:
	if _surface != null:
		_surface.hide()
	if _frame != null:
		_frame.hide()
		_frame.mesh = null
	if _immediate == null:
		return
	_immediate.clear_surfaces()


func _add_dashes(points: PackedVector3Array, color: Color) -> void:
	var travelled := 0.0
	for i in points.size() - 1:
		var from := points[i]
		var to := points[i + 1]
		from.y += LINE_LIFT_M
		to.y += LINE_LIFT_M
		var span := from.distance_to(to)
		if span <= 0.0001:
			continue
		var start := travelled
		travelled += span
		var spans := dash_spans(start, travelled)
		var index := 0
		while index + 1 < spans.size():
			var t0 := clampf((spans[index] - start) / span, 0.0, 1.0)
			var t1 := clampf((spans[index + 1] - start) / span, 0.0, 1.0)
			if t1 > t0:
				_immediate.surface_set_color(color)
				_immediate.surface_add_vertex(from.lerp(to, t0))
				_immediate.surface_set_color(color)
				_immediate.surface_add_vertex(from.lerp(to, t1))
			index += 2


## [on_from, on_to, ...] in metres along the stroke for the run from `from_m` to `to_m`. Split
## out of `_add_dashes` so it is testable without a tree, and so the walk always advances.
static func dash_spans(from_m: float, to_m: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var cursor := from_m
	while cursor < to_m:
		var phase := fmod(cursor, DASH_PERIOD_M)
		var lit := DASH_ON_M - phase if phase < DASH_ON_M else 0.0
		if lit > 0.0:
			out.append(cursor)
			out.append(minf(cursor + lit, to_m))
		cursor += maxf(lit if lit > 0.0 else DASH_PERIOD_M - phase, MIN_DASH_STEP_M)
	return out


func _right_at(points: PackedVector3Array, index: int) -> Vector3:
	var tangent := Vector3.FORWARD
	if index > 0:
		tangent = points[index] - points[index - 1]
	elif points.size() > 1:
		tangent = points[1] - points[0]
	tangent.y = 0.0
	if tangent.length_squared() <= 0.000001:
		return Vector3.RIGHT
	tangent = tangent.normalized()
	var right := tangent.cross(Vector3.UP)
	if right.length_squared() <= 0.000001:
		return Vector3.RIGHT
	return right.normalized()


func _ensure() -> void:
	if _immediate != null:
		return
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.no_depth_test = true
	_immediate = ImmediateMesh.new()
	_instance = MeshInstance3D.new()
	_instance.name = "PreviewMesh"
	_instance.mesh = _immediate
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_instance)

var _pending: Node3D


func clear_plan() -> void:
	if is_instance_valid(_pending):
		_pending.free()
		_pending = null


## Render the staged graph after splitting. A bridge crossing has no shared
## node, so it receives neither an apron nor a connection marker.
## `lift` raises it over the pavements of roads that leave with the plan.
func show_plan(graph: RoadNetwork, changed: Dictionary, ground: Callable, lift := 0.0) -> void:
	clear_plan()
	var root := get_parent() as RoadRoot
	if changed.is_empty() or root == null:
		return
	_pending = Node3D.new()
	_pending.name = "PendingRoads"
	_pending.position.y = lift
	add_child(_pending)
	var aprons := {}
	var raises := {}
	var touched := {}
	for id in changed:
		var segment := graph.get_segment(id)
		touched[segment.start_node_id] = true
		touched[segment.end_node_id] = true
	for key in touched:
		var node := graph.get_road_node(key)
		var incident := StreetZones.arms(graph, node)
		if incident.is_empty() or not RoadIntersectionBuilder.needs_slab(node, incident):
			continue
		var result := RoadIntersectionBuilder.build(node, incident, ground)
		if not result.get("ok", false):
			continue
		var junction := MeshInstance3D.new()
		junction.mesh = result.mesh
		root._apply_junction_materials(junction)
		_pending.add_child(junction)
		raises[key] = maxf(float(result.get("surface_y", node.position.y)) - node.position.y, 0.0)
		if not result.get("fallback", false):
			aprons[key] = RoadIntersectionBuilder.apron_reach(node, incident)
	for id in changed:
		var segment := graph.get_segment(id)
		var a := segment.start_node_id
		var b := segment.end_node_id
		var mesh := RoadMeshBuilder.build_street(graph, segment, [],
			RoadRoot.trim_at(segment, a, aprons), RoadRoot.trim_at(segment, b, aprons),
			ground, raises.get(a, 0.0), raises.get(b, 0.0))
		var span := MeshInstance3D.new()
		span.name = String(segment.id)
		span.mesh = mesh
		for i in mesh.get_surface_count():
			span.set_surface_override_material(i, root._material_for(mesh.surface_get_name(i), segment.profile, segment.lane_edits))
		_pending.add_child(span)
