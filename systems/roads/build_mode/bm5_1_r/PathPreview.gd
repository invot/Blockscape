class_name PathPreview
extends MeshInstance3D
## What the path tool shows before anything is built (BM5.1): the strip on the ground, and
## the points and width knobs of the path being edited.

const VALID := Color(0.239, 0.447, 0.769, 0.45)
const INVALID := Color(0.820, 0.286, 0.357, 0.50)
const TARGET := Color(0.98, 0.78, 0.30, 0.50)
const KNOB := Color(1.0, 1.0, 1.0, 0.95)
const CHOSEN := Color(1.0, 0.72, 0.20, 1.0)
const LIFT_M := 0.05

var _drawing := ImmediateMesh.new()
var _paint: StandardMaterial3D
var _strip: StandardMaterial3D


func _init() -> void:
	mesh = _drawing
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_paint = StandardMaterial3D.new()
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_paint.vertex_color_use_as_albedo = true
	_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_paint.no_depth_test = true


func clear() -> void:
	_drawing.clear_surfaces()


func begin() -> void:
	clear()


## A strip of the given full widths along `line`.
func strip(line: PackedVector2Array, widths: PackedFloat32Array, color: Color) -> void:
	if line.size() < 2 or widths.size() != line.size():
		return
	var fine := PathShape.resample(line, widths, 1.0)
	var points: PackedVector2Array = fine["points"]
	var full: PackedFloat32Array = fine["widths"]
	if _strip == null:
		_strip = _paint.duplicate() as StandardMaterial3D
		_strip.albedo_texture = RoadRoot.Recipes.resolve("shared_blank").texture
		_strip.set_meta(&"recipe_key", "shared_blank")
	_drawing.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _strip)
	var arc := 0.0
	for i in points.size():
		var along := points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]
		var side := along.normalized().orthogonal() * full[i] * 0.5
		if i > 0:
			arc += points[i].distance_to(points[i - 1])
		for spot: Vector2 in [points[i] - side, points[i] + side]:
			_drawing.surface_set_uv(Vector2(arc / 17.0, 0.0 if spot == points[i] - side else 1.0))
			_drawing.surface_set_color(color)
			_drawing.surface_add_vertex(_on_ground(spot))
	_drawing.surface_end()


## A round point of a path, or a square width knob.
func knob(at: Vector2, radius: float, color: Color, corners := 16) -> void:
	_drawing.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _paint)
	for i in corners:
		for spot: Vector2 in [at, at + Vector2.from_angle(TAU * i / corners) * radius, at + Vector2.from_angle(TAU * (i + 1) / corners) * radius]:
			_drawing.surface_set_color(color)
			_drawing.surface_add_vertex(_on_ground(spot) + Vector3.UP * 0.02)
	_drawing.surface_end()


static func _on_ground(spot: Vector2) -> Vector3:
	var walk := TerrainService.get_surface_height_at(spot.x, spot.y)
	return Vector3(spot.x, maxf(walk, TerrainService.get_height_at(spot.x, spot.y)) + LIFT_M, spot.y)
