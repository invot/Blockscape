class_name RemovalHighlight
extends Node3D
## Marks what the bulldozer takes: houses, plants, props and fence sections in red over
## themselves, roads, lots and communities as a red area with a thick edge. Everything
## also gets that edge on the ground, so that a bench shows from far above.
##
## Nothing is rebuilt while the same things stay marked, so a resting pointer is free.

const TINT_SHADER := preload("res://systems/interaction/build_mode/bm11_7_i/removal_tint.gdshader")
const LINE_SHADER := preload("res://systems/interaction/build_mode/bm11_7_i/removal_line.gdshader")
const AREA_ALPHA := 0.42
const AREA_PULL_M := 1.0
const LIFT_M := 0.12
## Lines and areas follow the ground in steps this long; a large area takes larger ones.
const STEP_M := 2.0
const FILL_STEP_M := 4.0
const FILL_STEPS := 24.0
const FENCE_SIDE_M := 0.3
## A marquee over many houses gets their edges at once and their bodies over a few frames.
const BODY_BUDGET_USEC := 5000

static var _tint: ShaderMaterial
static var _area: ShaderMaterial
static var _line: ShaderMaterial
static var _leaves := {} ## Texture2D -> ShaderMaterial

var _keys := PackedStringArray()
var _bodies: Array[MeshInstance3D] = []
var _used := 0
var _shapes := {} ## BuildingBlueprint -> Mesh, of the houses marked now
var _waiting: Array[BuildingInstance] = []
var _spent := 0 ## microseconds this frame
var _ground := MeshInstance3D.new()
var _fill := PackedVector3Array()
var _edge := PackedVector3Array()
var _side := PackedVector3Array()


func _init() -> void:
	name = "RemovalHighlight"
	_ground.name = "Ground"
	_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground)
	if _tint == null:
		_tint = _material(TINT_SHADER)
		_area = _material(TINT_SHADER)
		_area.set_shader_parameter("tint", Color(1.0, 0.13, 0.10, AREA_ALPHA))
		_area.set_shader_parameter("pull_m", AREA_PULL_M)
		_line = _material(LINE_SHADER)
		_line.render_priority = 6


static func _material(shader: Shader) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = shader
	out.render_priority = 5
	return out


## Mark exactly `targets`. False when none of them has a shape.
func show_targets(targets: Array[Object]) -> bool:
	var keys := PackedStringArray()
	for target in targets:
		keys.append(key_of(target))
	if keys != _keys or not visible:
		_keys = keys
		_rebuild(targets)
	visible = not _is_empty()
	return visible


func clear() -> void:
	visible = false
	_waiting.clear()
	_shapes.clear()
	_keys = PackedStringArray()


## What is marked now, one key per thing (key_of). Empty while nothing is.
func get_keys() -> PackedStringArray:
	return _keys if visible else PackedStringArray()


func get_body_count() -> int:
	return _used if visible else 0


## The same for every pick of the same thing in the same place.
static func key_of(target: Object) -> String:
	if target is BuildingInstance:
		return "building %s %s" % [(target as BuildingInstance).id, (target as BuildingInstance).transform]
	if target is PropHandle:
		return "prop %s %s" % [(target as PropHandle).id, (target as PropHandle).position]
	if target is FenceHandle:
		var handle := target as FenceHandle
		return "fence %s %s %d" % [handle.fence_id, _span(handle), handle.field.get_revision()] if handle.is_live() else ""
	if target is RoadSegment:
		return "road %s %d" % [(target as RoadSegment).id, hash((target as RoadSegment).control_points)]
	if target is ZoneParcel:
		return "lot %s %d" % [(target as ZoneParcel).id, hash((target as ZoneParcel).get_polygon())]
	if target is RemovableCommunity:
		return "community %s" % (target as RemovableCommunity).id
	return ""


# --- shapes -----------------------------------------------------------------

func _is_empty() -> bool:
	return _used == 0 and _edge.is_empty()


func _rebuild(targets: Array[Object]) -> void:
	_used = 0
	_waiting.clear()
	_fill = PackedVector3Array()
	_edge = PackedVector3Array()
	_side = PackedVector3Array()
	var known := _shapes
	_shapes = {}
	for target in targets:
		if target is BuildingInstance:
			var house := target as BuildingInstance
			if known.has(house.blueprint):
				_shapes[house.blueprint] = known[house.blueprint]
	for target in targets:
		_add(target)
	for index in range(_used, _bodies.size()):
		_bodies[index].visible = false
	var mesh := ArrayMesh.new()
	if not _fill.is_empty():
		var normals := PackedVector3Array()
		normals.resize(_fill.size())
		normals.fill(Vector3.UP)
		_surface(mesh, _fill, normals, _area)
	if not _edge.is_empty():
		_surface(mesh, _edge, _side, _line)
	_ground.mesh = mesh


static func _surface(mesh: ArrayMesh, points: PackedVector3Array, normals: PackedVector3Array, material: Material) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _add(target: Object) -> void:
	if target is BuildingInstance:
		var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
		_add_house(target as BuildingInstance, registry)
		for member in RemovalRules.along_with(target as BuildingInstance, registry):
			_add_house(member, registry)
	elif target is PropHandle:
		_add_prop(target as PropHandle)
	elif target is FenceHandle and (target as FenceHandle).is_live():
		_add_fence(target as FenceHandle)
	elif target is RoadSegment:
		_add_road(target as RoadSegment)
	elif target is ZoneParcel:
		_add_area((target as ZoneParcel).get_polygon())
	elif target is RemovableCommunity:
		var community := target as RemovableCommunity
		_add_area(community.polygon)
		for lot in community.lots:
			_add_ring(lot.get_polygon())
		for street in community.streets:
			_add_road(street)


func _add_house(house: BuildingInstance, registry: BuildingRegistry) -> void:
	if _shapes.has(house.blueprint):
		_add_body(_shapes[house.blueprint], house.transform)
	elif registry != null and _spent < BODY_BUDGET_USEC:
		_shape(house, registry)
	elif registry != null:
		_waiting.append(house)
	_add_ring(house.get_footprint_world())


func _shape(house: BuildingInstance, registry: BuildingRegistry) -> void:
	var began := Time.get_ticks_usec()
	_shapes[house.blueprint] = registry.get_mesh_for(house.blueprint)
	_add_body(_shapes[house.blueprint], house.transform)
	_spent += Time.get_ticks_usec() - began


func _process(_delta: float) -> void:
	_spent = 0
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	while registry != null and not _waiting.is_empty() and _spent < BODY_BUDGET_USEC:
		var house: BuildingInstance = _waiting.pop_front()
		if registry.has(house.id):
			_shape(house, registry)


func _add_prop(prop: PropHandle) -> void:
	var species := "maple" if prop.entry_id == &"tree" else String(prop.entry_id)
	var basis := Basis(Vector3.UP, deg_to_rad(prop.rotation_deg))
	var mesh: ArrayMesh
	if NatureMesh.MODELS.has(species):
		mesh = NatureMesh.mesh(species)
		basis = basis.scaled(Vector3.ONE * float(NatureMesh.SCALE.get(species, 1.0)))
	else:
		mesh = PropMeshBuilder.build(prop.entry_id)
	_add_body(mesh, Transform3D(basis, prop.position))
	_add_ring(PropCatalog.footprint_polygon(prop.entry_id, Vector2(prop.position.x, prop.position.z)))


## The one section, or the gate, that goes.
func _add_fence(handle: FenceHandle) -> void:
	var record := handle.field.peek(handle.fence_id)
	var points: PackedVector2Array = record["points"]
	var span := _span(handle)
	# The rest of the fence is one long opening on either side.
	var holes: Array = []
	if span.x > 0.01:
		holes.append({"from_m": 0.0, "to_m": span.x, "form": &"gap"})
	for hole in FenceField.holes_of(record):
		if hole["id"] == handle.link_id:
			holes.append(hole)
	if FenceShape.length(points) - span.y > 0.01:
		holes.append({"from_m": span.y, "to_m": FenceShape.length(points), "form": &"gap"})
	_add_body(FenceMesh.build(record, holes), Transform3D.IDENTITY)
	var a := FenceShape.at(points, span.x)
	var b := FenceShape.at(points, span.y)
	var side := a.direction_to(b).orthogonal() * FENCE_SIDE_M
	_add_ring(PackedVector2Array([a - side, b - side, b + side, a + side]))


static func _span(handle: FenceHandle) -> Vector2:
	var record := handle.field.peek(handle.fence_id)
	for hole in FenceField.holes_of(record):
		if hole["id"] == handle.link_id:
			return Vector2(hole["from_m"], hole["to_m"])
	return FenceField.section_at(record, handle.at_m)


func _add_body(mesh: Mesh, at: Transform3D) -> void:
	if mesh == null:
		return
	if _used == _bodies.size():
		var fresh := MeshInstance3D.new()
		fresh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fresh)
		_bodies.append(fresh)
	var body := _bodies[_used]
	_used += 1
	body.mesh = mesh
	body.transform = at
	body.visible = true
	for index in mesh.get_surface_count():
		body.set_surface_override_material(index, _tint_for(mesh.surface_get_material(index)))


## Leaves are cards with a cut-out picture: their tint needs the same cut.
static func _tint_for(material: Material) -> ShaderMaterial:
	var source := material as ShaderMaterial
	var picture: Texture2D = source.get_shader_parameter("leaves") as Texture2D if source != null else null
	if picture == null:
		return _tint
	if not _leaves.has(picture):
		var cut := _material(TINT_SHADER)
		cut.set_shader_parameter("leaves", picture)
		cut.set_shader_parameter("cut_out", true)
		_leaves[picture] = cut
	return _leaves[picture]


## A road over its whole length and width. On a bridge it follows the deck.
func _add_road(segment: RoadSegment) -> void:
	var length := segment.get_length()
	if segment.profile == null or length <= 0.01:
		return
	var half := segment.profile.get_total_width() * 0.5
	var steps := maxi(1, ceili(length / STEP_M))
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for index in steps + 1:
		var at := length * index / steps
		var side := segment.sample_tangent(at).cross(Vector3.UP).normalized() * half
		var middle := segment.sample_point(at) + Vector3.UP * LIFT_M
		left.append(_above_ground(middle - side))
		right.append(_above_ground(middle + side))
	for index in steps:
		_fill.append_array(PackedVector3Array([
			left[index], right[index], left[index + 1], right[index], right[index + 1], left[index + 1]]))
	right.reverse()
	left.append_array(right)
	_add_line(left)


static func _above_ground(point: Vector3) -> Vector3:
	return Vector3(point.x, maxf(point.y, TerrainService.get_height_at(point.x, point.z) + LIFT_M), point.z)


func _add_area(polygon: PackedVector2Array) -> void:
	if polygon.size() < 3:
		return
	var box := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		box = box.expand(point)
	var step := maxf(FILL_STEP_M, maxf(box.size.x, box.size.y) / FILL_STEPS)
	var corners := Geom2D.triangulate(polygon)
	if corners.size() < 3:
		corners = Geometry2D.triangulate_polygon(polygon)
	for index in range(0, corners.size() - 2, 3):
		_add_triangle(polygon[corners[index]], polygon[corners[index + 1]], polygon[corners[index + 2]], step)
	_add_ring(polygon)


## Halve the longest side until the triangle can follow the ground.
func _add_triangle(a: Vector2, b: Vector2, c: Vector2, step: float) -> void:
	var ab := a.distance_to(b)
	var bc := b.distance_to(c)
	var ca := c.distance_to(a)
	if maxf(ab, maxf(bc, ca)) <= step:
		for point: Vector2 in [a, b, c]:
			_fill.append(_on_ground(point))
	elif ab >= bc and ab >= ca:
		_add_triangle(a, (a + b) * 0.5, c, step)
		_add_triangle((a + b) * 0.5, b, c, step)
	elif bc >= ca:
		_add_triangle(a, b, (b + c) * 0.5, step)
		_add_triangle(a, (b + c) * 0.5, c, step)
	else:
		_add_triangle(a, b, (c + a) * 0.5, step)
		_add_triangle((c + a) * 0.5, b, c, step)


func _add_ring(polygon: PackedVector2Array) -> void:
	var points := PackedVector3Array()
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var steps := maxi(1, ceili(a.distance_to(b) / STEP_M))
		for step in steps:
			points.append(_on_ground(a.lerp(b, float(step) / steps)))
	_add_line(points)


## A closed line; the shader gives it its width.
func _add_line(points: PackedVector3Array) -> void:
	for index in points.size():
		var a := points[index]
		var b := points[(index + 1) % points.size()]
		var side := Vector3(a.z - b.z, 0.0, b.x - a.x).normalized()
		if side == Vector3.ZERO:
			continue
		_edge.append_array(PackedVector3Array([a, a, b, a, b, b]))
		_side.append_array(PackedVector3Array([-side, side, -side, side, side, -side]))


static func _on_ground(point: Vector2) -> Vector3:
	return Vector3(point.x, TerrainService.get_height_at(point.x, point.y) + LIFT_M, point.y)
