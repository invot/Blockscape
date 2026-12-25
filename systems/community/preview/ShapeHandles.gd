class_name ShapeHandles
extends Node3D
## The community outline while it is drawn or edited: a thick line, a fill, and handles that
## keep one on-screen size at every zoom.
##
## The active edit module says what to draw (`PlanEditModule.get_shape_view()`); this node owns
## no state beyond its mesh. The modules pick with the same `metres_per_pixel()`, so a handle
## can be grabbed exactly where it is drawn. Everything draws over the terrain and the plan.
##
## Handles: a round corner, a lozenge on each edge that curves it, a four-way arrow that moves
## the shape and a square grip that resizes it. The one under the pointer grows and turns gold.

## Sizes are pixels of a view this tall, so handles scale with the window.
const REFERENCE_HEIGHT := 900.0
const LINE_PX := 4.0
const CORNER_PX := 8.0
const FIXED_PX := 5.0
const BEND_PX := 7.0
const MOVE_PX := 15.0
const RESIZE_PX := 9.0
const RIM_PX := 2.5
const HOT_SCALE := 1.35
const DASH_PX := 10.0
const LABEL_OFFSET_PX := Vector2(22.0, -30.0)
const LABEL_FONT := 32
const LABEL_PX := 17.0
## Outlines follow the ground in steps no longer than this.
const DRAPE_M := 3.0
const LIFT_M := 0.15

const LINE := Color(0.20, 0.62, 1.0, 1.0)
const FILL := Color(0.20, 0.62, 1.0, 0.20)
const BAD_LINE := Color(1.0, 0.36, 0.30, 1.0)
const BAD_FILL := Color(1.0, 0.36, 0.30, 0.20)
const FACE := Color(1.0, 1.0, 1.0, 1.0)
const INK := Color(0.05, 0.20, 0.42, 1.0)
const HOT := Color(1.0, 0.80, 0.20, 1.0)
const FIXED := Color(0.62, 0.65, 0.70, 1.0)
## A street on its way to a new place, and the stretch it leaves.
const STREET := Color(0.24, 0.24, 0.26, 0.92)
const LEAVING := Color(0.94, 0.96, 1.0, 0.55)
const FINISH := Color(0.30, 0.85, 0.45, 1.0)
const FINISH_FILL := Color(0.30, 0.85, 0.45, 0.30)

var _instance := MeshInstance3D.new()
var _mesh := ArrayMesh.new()
var _label := Label3D.new()
var _camera: Camera3D = null
var _vertices := PackedVector3Array()
var _colors := PackedColorArray()
var _fingerprint := 0
## A disc of radius 1 as triangles; placing it is one native call.
static var _unit_disc := PackedVector3Array()


func _init() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.render_priority = 20
	_instance.name = "Outline"
	_instance.mesh = _mesh
	_instance.material_override = material
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_instance)
	_label.name = "Hint"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.render_priority = 30
	_label.outline_render_priority = 29
	_label.font_size = LABEL_FONT
	_label.outline_size = 12
	_label.outline_modulate = INK
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_label)
	clear()


## Metres of ground one reference pixel covers at `point`; 0 without a camera.
static func metres_per_pixel(camera: Camera3D, point: Vector2) -> float:
	if camera == null or not camera.is_inside_tree():
		return 0.0
	var world := Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y)
	var depth := maxf((world - camera.global_position).dot(-camera.global_basis.z), 1.0)
	return 2.0 * depth * tan(deg_to_rad(camera.fov) * 0.5) / REFERENCE_HEIGHT


func clear() -> void:
	_fingerprint = 0
	_mesh.clear_surfaces()
	_label.text = ""
	visible = false


func draw(view: Dictionary, camera: Camera3D) -> void:
	if camera == null:
		return
	var fingerprint := hash([view, camera.global_transform, camera.fov])
	if fingerprint == _fingerprint:
		return
	_fingerprint = fingerprint
	_camera = camera
	_vertices = PackedVector3Array()
	_colors = PackedColorArray()
	var valid := bool(view.get("valid", true))
	var line := LINE if valid else BAD_LINE
	var draft: PackedVector2Array = view.get("draft", PackedVector2Array())
	if not draft.is_empty():
		_draw_draft(draft, view, line, FILL if valid else BAD_FILL)
	var edges: Array = view.get("edges", [])
	if edges.size() >= 3:
		var outline := ArcEdgeMath.boundary_polygon(edges)
		if bool(view.get("fill", false)):
			_fill(outline, FILL if valid else BAD_FILL)
		_line(outline, line, true)
	for row in view.get("streets", []):
		_street(row)
	for pair in view.get("guides", []):
		_dashes(pair[0], pair[1], HOT)
	if view.has("ghost"):
		_disc(view["ghost"], CORNER_PX, HOT, INK)
	for row in view.get("handles", []):
		_handle(row)
	_mesh.clear_surfaces()
	if not _vertices.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices
		arrays[Mesh.ARRAY_COLOR] = _colors
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_draw_label(str(view.get("hint", "")), view.get("pointer", Vector2.INF), valid)
	visible = true


func get_vertex_count() -> int:
	return _vertices.size()


# --- parts ------------------------------------------------------------------


## The placed corners, already closed from the third one on, plus dashes to the pointer
## showing where the next corner would take the outline.
func _draw_draft(points: PackedVector2Array, view: Dictionary, line: Color, fill: Color) -> void:
	var cursor: Vector2 = view.get("cursor", points[points.size() - 1])
	var closing := bool(view.get("closing", false))
	var closed := points.size() >= 3
	if closed:
		_fill(points, FINISH_FILL if closing else fill)
	_line(points, FINISH if closing else line, closed)
	if not closing and not points.has(cursor):
		_dashes(points[points.size() - 1], cursor, line)
		if closed:
			_dashes(cursor, points[0], line)
		_disc(cursor, CORNER_PX * 0.7, line, INK)
	for index in points.size():
		if index == 0 and closed:
			# The finish target: a green ring that grows under the pointer.
			_disc(points[0], CORNER_PX * (1.9 if closing else 1.5), FINISH, INK)
			_disc(points[0], CORNER_PX * 0.5, FACE, FACE)
			continue
		var hot := points[index].is_equal_approx(cursor)
		_disc(points[index], CORNER_PX * (HOT_SCALE if hot else 1.0), HOT if hot else FACE, INK)


func _handle(row: Dictionary) -> void:
	var at: Vector2 = row["point"]
	var hot := bool(row.get("hot", false))
	var grow := HOT_SCALE if hot else 1.0
	var face := HOT if hot or bool(row.get("selected", false)) else FACE
	match StringName(str(row.get("kind", &"corner"))):
		&"bend":
			var along: Vector2 = row.get("dir", Vector2.RIGHT)
			_glyph(at, _lozenge(along, (BEND_PX + RIM_PX) * grow), INK)
			_glyph(at, _lozenge(along, BEND_PX * grow), HOT if hot else LINE.lightened(0.45))
		&"fixed":
			_disc(at, FIXED_PX * grow, HOT if hot else FIXED, INK)
		&"move":
			_disc(at, MOVE_PX * grow, face, INK)
			for quarter in 4:
				_glyph(at, _arrow(quarter * PI * 0.5, MOVE_PX * grow), INK)
		&"resize":
			_glyph(at, _square((RESIZE_PX + RIM_PX) * grow), INK)
			_glyph(at, _square(RESIZE_PX * grow), face)
			for turn in [PI * 0.25, PI * 1.25]:
				_glyph(at, _arrow(turn, RESIZE_PX * 1.15 * grow), INK)
		_:
			_disc(at, CORNER_PX * grow, face, INK)


func _draw_label(text: String, pointer: Vector2, valid: bool) -> void:
	_label.visible = not text.is_empty() and pointer.is_finite()
	if not _label.visible:
		return
	_label.text = text
	_label.modulate = FACE if valid else BAD_LINE.lightened(0.5)
	_label.pixel_size = maxf(metres_per_pixel(_camera, pointer) * LABEL_PX / LABEL_FONT, 0.0001)
	_label.offset = LABEL_OFFSET_PX * LABEL_FONT / LABEL_PX
	_label.position = _ground(pointer)


# --- geometry ---------------------------------------------------------------


static func _square(half: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half),
	])


static func _lozenge(along: Vector2, half: float) -> PackedVector2Array:
	var across := along.orthogonal()
	return PackedVector2Array([-along * half * 1.5, across * half, along * half * 1.5, -across * half])


## One arrow of the move or resize glyph: a shaft from the middle and a head.
static func _arrow(angle: float, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array([
		Vector2(0.0, -0.07), Vector2(0.45, -0.07), Vector2(0.45, -0.26), Vector2(0.82, 0.0),
		Vector2(0.45, 0.26), Vector2(0.45, 0.07), Vector2(0.0, 0.07),
	])
	for index in out.size():
		out[index] = (out[index] * reach).rotated(angle)
	return out


func _disc(at: Vector2, radius_px: float, face: Color, rim: Color) -> void:
	if _unit_disc.is_empty():
		for index in 24:
			var a := Vector2.from_angle(TAU * index / 24.0)
			var b := Vector2.from_angle(TAU * (index + 1) / 24.0)
			_unit_disc.append_array([Vector3.ZERO, Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y)])
	var scale_m := metres_per_pixel(_camera, at)
	var centre := _ground(at)
	for ring: Array in [[radius_px + RIM_PX, rim], [radius_px, face]]:
		var colors := PackedColorArray()
		colors.resize(_unit_disc.size())
		colors.fill(ring[1])
		_vertices.append_array(Transform3D(Basis.from_scale(Vector3.ONE * float(ring[0]) * scale_m), centre) * _unit_disc)
		_colors.append_array(colors)


## `{points, half_width, leaving}`: a street at its real width, its edges blue, or broken
## where it leaves.
func _street(row: Dictionary) -> void:
	var leaving := bool(row.get("leaving", false))
	var half := float(row["half_width"])
	var points := Geom2D.resample_polyline(row["points"], DRAPE_M)
	var rim := LINE_PX * metres_per_pixel(_camera, points[points.size() / 2])
	var sides: Array[Array] = []
	for index in points.size():
		var way := points[maxi(index - 1, 0)].direction_to(points[mini(index + 1, points.size() - 1)]).orthogonal()
		var out := Vector3(way.x, 0.0, way.y) * rim
		var left := _ground(points[index] + way * half)
		var right := _ground(points[index] - way * half)
		sides.append([left + out, left, right, right - out])
	for index in points.size() - 1:
		for band in 3:
			if leaving and band != 1 and index % 2 == 1:
				continue
			var color := (LEAVING if leaving else STREET) if band == 1 else FACE if leaving else LINE
			var a: Vector3 = sides[index][band]
			var b: Vector3 = sides[index][band + 1]
			var c: Vector3 = sides[index + 1][band + 1]
			var d: Vector3 = sides[index + 1][band]
			_vertices.append_array([a, b, c, a, c, d])
			_colors.append_array([color, color, color, color, color, color])


## A flat glyph in pixels around `at`, level with the ground under its middle.
func _glyph(at: Vector2, outline_px: PackedVector2Array, color: Color) -> void:
	var scale_m := metres_per_pixel(_camera, at)
	var centre := _ground(at)
	for index in Geometry2D.triangulate_polygon(outline_px):
		var offset := outline_px[index] * scale_m
		_push(centre + Vector3(offset.x, 0.0, offset.y), color)


func _fill(points: PackedVector2Array, color: Color) -> void:
	for index in Geometry2D.triangulate_polygon(points):
		_push(_ground(points[index]), color)


func _line(points: PackedVector2Array, color: Color, closed: bool) -> void:
	var count := points.size() if closed else points.size() - 1
	for index in count:
		_segment(points[index], points[(index + 1) % points.size()], color)


func _dashes(from: Vector2, to: Vector2, color: Color) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		return
	var dash := maxf(DASH_PX * metres_per_pixel(_camera, from.lerp(to, 0.5)), length / 200.0)
	var at := 0.0
	while at < length:
		_segment(from.lerp(to, at / length), from.lerp(to, minf(at + dash, length) / length), color)
		at += dash * 1.8


## A ribbon draped over the ground, one constant width on screen.
func _segment(from: Vector2, to: Vector2, color: Color) -> void:
	var length := from.distance_to(to)
	if length < 0.001:
		return
	var across := (to - from).orthogonal() / length * LINE_PX * 0.5
	var steps := maxi(ceili(length / DRAPE_M), 1)
	for index in steps:
		var a := from.lerp(to, float(index) / steps)
		var b := from.lerp(to, float(index + 1) / steps)
		var side_a := across * metres_per_pixel(_camera, a)
		var side_b := across * metres_per_pixel(_camera, b)
		var a_left := _ground(a) + Vector3(side_a.x, 0.0, side_a.y)
		var a_right := _ground(a) - Vector3(side_a.x, 0.0, side_a.y)
		var b_left := _ground(b) + Vector3(side_b.x, 0.0, side_b.y)
		var b_right := _ground(b) - Vector3(side_b.x, 0.0, side_b.y)
		for corner: Vector3 in [a_left, b_left, b_right, a_left, b_right, a_right]:
			_push(corner, color)


func _push(at: Vector3, color: Color) -> void:
	_vertices.append(at)
	_colors.append(color)


static func _ground(point: Vector2) -> Vector3:
	return Vector3(point.x, TerrainService.get_height_at(point.x, point.y) + LIFT_M, point.y)
