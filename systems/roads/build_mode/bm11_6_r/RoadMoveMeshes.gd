class_name RoadMoveMeshes
extends Node3D
## The roads of a held node as they would stand (BM11.6), built by the functions that build
## the real ones, so they always look alike. Building costs about 0.1 ms a metre: in between
## the last meshes are turned and stretched to the pointer, and built anew when it rests, or
## at once when that is cheap.

## Over the pavement of the road that is still there.
const LIFT_M := 0.2
## The held road, over the plan as well.
const HELD_LIFT_M := 0.4
const REST_MS := 80
const CHEAP_MS := 8.0

var root: RoadRoot = null

var _now: Array = []
var _at := Vector3.ZERO
var _joins := false
var _parts: Array[MeshInstance3D] = []
var _slab := MeshInstance3D.new()
var _built_from: Array = [] ## per road [far end, moved end] of its mesh
var _slab_from := Vector3.ZERO
var _refused := StandardMaterial3D.new()
var _moved_ms := 0
var _cost_ms := 0.0
var _stale := false
## How often the real meshes were built, for tests and the probe.
var builds := 0


func _init() -> void:
	position.y = HELD_LIFT_M
	_refused.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_refused.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_refused.albedo_color = Color(0.820, 0.286, 0.357, 0.5)
	_slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_slab)
	clear()


func clear() -> void:
	_now = []
	_built_from = []
	_stale = false
	for part in _parts:
		part.hide()
	_slab.hide()


## `joins`: the moved end meets another road, which has its own surface there.
func display(now: Array, at: Vector3, ok: bool, joins: bool) -> void:
	var fresh := _built_from.size() != now.size() or joins != _joins
	_stale = _stale or fresh or at != _at
	_now = now
	_at = at
	_joins = joins
	_moved_ms = Time.get_ticks_msec()
	if fresh or _cost_ms < CHEAP_MS:
		_build()
	else:
		_place()
	for part: MeshInstance3D in _parts + [_slab]:
		part.material_overlay = null if ok else _refused


func _process(_delta: float) -> void:
	if _stale and not _now.is_empty() and Time.get_ticks_msec() - _moved_ms >= REST_MS:
		_build()


func _ends(road: RoadSegment) -> Array:
	var points := road.control_points
	return [points[-1], points[0]] if points[0].is_equal_approx(_at) else [points[0], points[-1]]


func _build() -> void:
	var began := Time.get_ticks_usec()
	var ground := RoadRoot.ground_sampler()
	var tip := RoadNode.new()
	tip.position = _at
	for road: RoadSegment in _now:
		tip.id = road.start_node_id if road.control_points[0].is_equal_approx(_at) else road.end_node_id
	var aprons := {}
	var raise := 0.0
	_slab.hide()
	if not _joins and RoadIntersectionBuilder.needs_slab(tip, _now):
		var made := RoadIntersectionBuilder.build(tip, _now, ground)
		if made.get("ok", false):
			_slab.mesh = made["mesh"]
			_slab.position = Vector3.ZERO
			_slab.show()
			_slab_from = _at
			if root != null:
				root._apply_junction_materials(_slab)
			raise = maxf(float(made.get("surface_y", _at.y)) - _at.y, 0.0)
			if not made.get("fallback", false):
				aprons[tip.id] = RoadIntersectionBuilder.apron_reach(tip, _now)
	_built_from = []
	for i in _now.size():
		var road: RoadSegment = _now[i]
		if i == _parts.size():
			_parts.append(MeshInstance3D.new())
			_parts[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_parts[i])
		var part := _parts[i]
		var a := road.start_node_id
		var b := road.end_node_id
		part.mesh = RoadMeshBuilder.build(road, RoadRoot.trim_at(road, a, aprons), RoadRoot.trim_at(road, b, aprons),
			ground, raise if a == tip.id else 0.0, raise if b == tip.id else 0.0)
		if root != null:
			for k in part.mesh.get_surface_count():
				part.set_surface_override_material(k, root._material_for(part.mesh.surface_get_name(k), road.profile))
		part.transform = Transform3D.IDENTITY
		part.show()
		_built_from.append(_ends(road))
	for i in range(_now.size(), _parts.size()):
		_parts[i].hide()
	_stale = false
	builds += 1
	_cost_ms = (Time.get_ticks_usec() - began) / 1000.0


## Turn each mesh about its far end and stretch it along its road.
func _place() -> void:
	for i in _now.size():
		var road: RoadSegment = _now[i]
		var far: Vector3 = _built_from[i][0]
		var was := _flat(_built_from[i][1] - far)
		var now := _flat(_at - far)
		var grow := now.length() / maxf(was.length(), 0.001)
		var wide := grow if road.is_curve or road.is_authored_curve() else 1.0
		var turn := Basis(Vector3.UP, -now.angle()) * Basis.from_scale(Vector3(grow, 1.0, wide)) * Basis(Vector3.UP, was.angle())
		_parts[i].transform = Transform3D(turn, far - turn * far)
	_slab.position = _at - _slab_from


static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)
