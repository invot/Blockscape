class_name RoadMoveView
extends Node3D
## What the Roads tool shows besides the drawn draft (BM11.6): the spot where a road would
## start, the nodes that can move, and a road on its way to a new place. Pictures only; the
## tool decides what is true.

enum Mark { FREE, FIXED, OVER, HELD }
enum Start { GROUND, GRID, ROAD, NODE }

const BLUE := Color(0.239, 0.447, 0.769)
const RED := Color(0.820, 0.286, 0.357)
const PALE := Color(0.94, 0.96, 1.0)
const GOLD := Color(1.0, 0.80, 0.20)
## Pixels of a view REFERENCE_HEIGHT tall.
const REFERENCE_HEIGHT := 900.0
const RADIUS_PX := {Mark.FREE: 8.0, Mark.FIXED: 5.0, Mark.OVER: 12.0, Mark.HELD: 12.0}
const LINE_PX := 3.0
## Over the pavement of the road that leaves, planned or built.
const VEIL_LIFT_M := 0.42
const STEP_M := 2.0
const FADED := Color(0.86, 0.89, 0.93, 0.55)
const SCRAP_M2 := 1.0
const TEXT_PX := 17.0

var _marks := MultiMeshInstance3D.new()
var _spot := MeshInstance3D.new()
var _veil := MeshInstance3D.new()
var _left := MeshInstance3D.new()
var _edge := MeshInstance3D.new()
var _roads := RoadMoveMeshes.new()
var _count := 0
var _text := Label3D.new()
var _vertices := PackedVector3Array()
var _colors := PackedColorArray()


func _init() -> void:
	var disc := PlaneMesh.new()
	disc.size = Vector2(2.0, 2.0)
	var look := ShaderMaterial.new()
	look.shader = preload("res://systems/roads/build_mode/bm11_6_r/RoadMarks.gdshader")
	look.render_priority = 20
	disc.material = look
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.use_custom_data = true
	many.mesh = disc
	_marks.name = "Marks"
	_marks.multimesh = many
	_marks.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	add_child(_marks)
	_roads.name = "Roads"
	add_child(_roads)
	for row: Array in [[_left, "Left", 9], [_veil, "Leaving", 10], [_edge, "Edges", 12], [_spot, "Start", 14]]:
		var node: MeshInstance3D = row[0]
		node.name = row[1]
		node.mesh = ArrayMesh.new()
		node.material_override = _flat_material(row[2], node != _veil and node != _left)
		add_child(node)
	_text.name = "Reason"
	_text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_text.no_depth_test = true
	_text.render_priority = 31
	_text.outline_render_priority = 30
	_text.font_size = 32
	_text.outline_size = 12
	_text.outline_modulate = Color(0.05, 0.12, 0.25)
	_text.offset = Vector2(24.0, -30.0) * 32.0 / TEXT_PX
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_text)
	for child in get_children():
		if child is GeometryInstance3D:
			child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	clear()


## Where the real roads take their materials from.
func set_root(root: RoadRoot) -> void:
	_roads.root = root


func get_meshes() -> RoadMoveMeshes:
	return _roads


func clear() -> void:
	show_nodes([])
	hide_start()
	hide_move()
	show_text("", Vector3.ZERO)


# --- the start of a new road -------------------------------------------------


## A ring as wide as the road, and in it: a dot on the ground, a cross on the grid, a bar
## across a road that would be joined, a full disc on a road end or junction.
func show_start(at: Vector3, kind: Start, width: float, along := Vector2.RIGHT) -> void:
	_begin()
	var px := _metres_per_pixel(at)
	var line := LINE_PX * px
	var radius := maxf(width * 0.5, 9.0 * px)
	var here := Vector2(at.x, at.z)
	_ring(here, radius + line, line * 2.0, Color(PALE, 0.55))
	_ring(here, radius + line * 0.5, line, BLUE)
	match kind:
		Start.NODE:
			_ring(here, 10.5 * px, 10.5 * px, PALE)
			_ring(here, 8.5 * px, 8.5 * px, BLUE)
		Start.ROAD:
			var across := along.orthogonal().normalized() * radius
			_band(here - across, here + across, line * 2.0, PALE)
			_band(here - across, here + across, line, BLUE)
		Start.GRID:
			for way: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
				_band(here - way * 8.0 * px, here + way * 8.0 * px, line * 1.8, PALE)
			for way: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
				_band(here - way * 7.0 * px, here + way * 7.0 * px, line * 0.8, BLUE)
		_:
			_ring(here, 5.0 * px, 5.0 * px, PALE)
			_ring(here, 3.5 * px, 3.5 * px, BLUE)
	_finish(_spot)


func hide_start() -> void:
	(_spot.mesh as ArrayMesh).clear_surfaces()


func is_start_shown() -> bool:
	return (_spot.mesh as ArrayMesh).get_surface_count() > 0


# --- nodes -------------------------------------------------------------------


## `rows`: `[position, Mark]`.
func show_nodes(rows: Array) -> void:
	var many := _marks.multimesh
	if many.instance_count < rows.size():
		many.instance_count = nearest_po2(rows.size())
	many.visible_instance_count = rows.size()
	for i in rows.size():
		var mark: Mark = rows[i][1]
		var place: Vector3 = rows[i][0]
		many.set_instance_transform(i, Transform3D(Basis.IDENTITY, _ground(Vector2(place.x, place.z))))
		many.set_instance_color(i, GOLD if mark in [Mark.OVER, Mark.HELD] else Color(0.62, 0.65, 0.70, 0.9) if mark == Mark.FIXED else PALE)
		many.set_instance_custom_data(i, Color(RADIUS_PX[mark], 0.0, 0.0, 0.0))


func get_node_count() -> int:
	return _marks.multimesh.visible_instance_count


# --- a road on its way -------------------------------------------------------


## `now` are the roads where they would stand, `was` the ones they replace, `at` the moved
## node, `lines` the `[from, to]` of roads that run at a clean angle. `joins`: the node meets
## another road there.
func show_move(now: Array, was: Array, at: Vector3, ok: bool, lines: Array = [], joins := false) -> void:
	_count = now.size()
	_roads.display(now, at, ok, joins)
	_fade(was, now, _veil)
	_begin()
	for road: RoadSegment in now:
		_sides(road, BLUE if ok else RED, Vector2(at.x, at.z))
	for pair: Array in lines:
		var from: Vector2 = pair[0]
		var to: Vector2 = pair[1]
		_dashes(from, to + from.direction_to(to) * 14.0, GOLD)
	_finish(_edge)


## Roads of a plan that is not built yet: the old stretches of what it moves, until Apply.
func show_leaving(was: Array, now: Array) -> void:
	_fade(was, now, _left)


func is_leaving_shown() -> bool:
	return (_left.mesh as ArrayMesh).get_surface_count() > 0


func _fade(was: Array, now: Array, into: MeshInstance3D) -> void:
	_begin()
	var covers: Array[PackedVector2Array] = []
	for road: RoadSegment in now:
		covers.append_array(RoadNodeMove.outlines(road, 0.3, Geometry2D.END_ROUND))
	for road: RoadSegment in was:
		var left := RoadNodeMove.outlines(road, 0.0, Geometry2D.END_ROUND)
		for cover in covers:
			var rest: Array[PackedVector2Array] = []
			for piece in left:
				rest.append_array(Geometry2D.clip_polygons(piece, cover))
			left = rest
		for piece in left:
			if Geometry2D.is_polygon_clockwise(piece) or absf(Geom2D.signed_area(piece)) < SCRAP_M2:
				continue
			for corner in Geometry2D.triangulate_polygon(piece):
				_vertices.append(_ground(piece[corner], VEIL_LIFT_M))
				_colors.append(FADED)
	_finish(into)


func hide_move() -> void:
	_count = 0
	_roads.clear()
	for part: MeshInstance3D in [_veil, _edge]:
		(part.mesh as ArrayMesh).clear_surfaces()


## How many roads are shown on their way.
func get_road_count() -> int:
	return _count


func show_text(text: String, at: Vector3) -> void:
	_text.visible = not text.is_empty()
	_text.text = text
	if not text.is_empty():
		_text.position = _ground(Vector2(at.x, at.z))
		_text.pixel_size = maxf(_metres_per_pixel(at) * TEXT_PX / 32.0, 0.0001)


func get_text() -> String:
	return _text.text


# --- drawing -----------------------------------------------------------------


func _begin() -> void:
	_vertices = PackedVector3Array()
	_colors = PackedColorArray()


func _finish(into: MeshInstance3D) -> void:
	var mesh := into.mesh as ArrayMesh
	mesh.clear_surfaces()
	if _vertices.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_COLOR] = _colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	for corner: Vector3 in [a, b, c, a, c, d]:
		_vertices.append(corner)
		_colors.append(color)


## A ring `thick` metres wide inside `radius`; a disc when they are equal.
func _ring(at: Vector2, radius: float, thick: float, color: Color, lift := 0.16) -> void:
	var steps := 40
	for i in steps:
		var u := Vector2.from_angle(TAU * i / steps)
		var v := Vector2.from_angle(TAU * (i + 1) / steps)
		_quad(_ground(at + u * (radius - thick), lift), _ground(at + u * radius, lift), _ground(at + v * radius, lift), _ground(at + v * (radius - thick), lift), color)


func _band(from: Vector2, to: Vector2, thick: float, color: Color) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		return
	var side := from.direction_to(to).orthogonal() * thick * 0.5
	var steps := maxi(1, ceili(length / STEP_M))
	for i in steps:
		var a := from.lerp(to, float(i) / steps)
		var b := from.lerp(to, float(i + 1) / steps)
		_quad(_ground(a - side), _ground(a + side), _ground(b + side), _ground(b - side), color)


func _dashes(from: Vector2, to: Vector2, color: Color) -> void:
	var thick := LINE_PX * 0.7 * _metres_per_pixel(_ground(to))
	var step := maxf(thick * 5.0, 0.8)
	var length := from.distance_to(to)
	var way := from.direction_to(to)
	var at := 0.0
	while at < length:
		_band(from + way * at, from + way * minf(at + step, length), thick, color)
		at += step * 2.0


## The two edges of a road, open where it meets the others at the moved node.
func _sides(road: RoadSegment, color: Color, tip: Vector2) -> void:
	var line := _line_of(road)
	var half := road.get_total_width() * 0.5
	var thick := LINE_PX * _metres_per_pixel(road.sample_point(road.get_length() * 0.5))
	for i in line.size() - 1:
		if line[i].distance_to(tip) < half and _count > 1:
			continue
		for way: float in [-1.0, 1.0]:
			_quad(_side(line, i, way * half), _side(line, i, way * (half + thick)), _side(line, i + 1, way * (half + thick)), _side(line, i + 1, way * half), color)


static func _line_of(road: RoadSegment) -> PackedVector2Array:
	return Geom2D.resample_polyline(road.get_plan_polyline(), STEP_M)


static func _side(line: PackedVector2Array, i: int, off: float, lift := VEIL_LIFT_M) -> Vector3:
	var way := line[maxi(i - 1, 0)].direction_to(line[mini(i + 1, line.size() - 1)])
	return _ground(line[i] - way.orthogonal() * off, lift)


static func _ground(at: Vector2, lift := 0.16) -> Vector3:
	return Vector3(at.x, TerrainService.get_height_at(at.x, at.y) + lift, at.y)


func _metres_per_pixel(at: Vector3) -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return 0.1
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return camera.size / REFERENCE_HEIGHT
	var depth := maxf((at - camera.global_position).dot(-camera.global_basis.z), 1.0)
	return 2.0 * depth * tan(deg_to_rad(camera.fov) * 0.5) / REFERENCE_HEIGHT


## `over`: seen through hills and grass, like the other tool lines.
static func _flat_material(priority: int, over: bool) -> StandardMaterial3D:
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.vertex_color_use_as_albedo = true
	look.vertex_color_is_srgb = true
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	look.no_depth_test = over
	look.render_priority = priority
	return look
