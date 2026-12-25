class_name GhostPreview
extends MeshInstance3D
## The one shared placement ghost (skills/11 §6). Every lane-I tool draws through
## this node: a translucent fill with the shared fresnel shader plus a 0.06 m
## footprint outline, so a bench, a lot, a road strip and a bulldozed shell all read
## the same way. Valid #3d72c4, invalid #d1495b — the HUD's good/bad pair.
##
## The node is a single MeshInstance3D with two surfaces: triangles (fill) and
## lines (outline). Depth test on, depth write off (the shader's render_mode), and
## unshaded, so the ghost never occludes the city and never draws through a building.
##
## Lane I owns its copy of the shader (`systems/interaction/ghost_preview.gdshader`):
## sharing lane B's file meant a rename there left this material without a shader.

const SHADER_PATH := "res://systems/interaction/ghost_preview.gdshader"
const VALID_COLOR := Color("3d72c4")
const INVALID_COLOR := Color("d1495b")
## Alignment guides: warm, so they never read as part of the blue footprint.
const GUIDE_COLOR := Color("f2b84b")
const GUIDE_LIFT_M := 0.09
## A guide follows the ground in steps this long.
const GUIDE_STEP_M := 2.0
const OUTLINE_LIFT_M := 0.06
const FILL_LIFT_M := 0.035
## 0.42 alpha: the fill must let the ground it previews show through. The shader
## writes this alpha, and `Color(r, g, b)` defaults to 1.0, which painted an opaque
## slab that hid the very lot it was previewing on.
const FILL_ALPHA := 0.42
const SHADER_VALID_COLOR := Color(0.239, 0.447, 0.769, FILL_ALPHA)
const SHADER_INVALID_COLOR := Color(0.820, 0.286, 0.357, FILL_ALPHA)

var _fill_material: ShaderMaterial = null
var _line_material: StandardMaterial3D = null
var _guide_material: StandardMaterial3D = null
var _showing := false
var _valid := true
var _removal: RemovalHighlight = null


func _ready() -> void:
	# A translucent preview must never throw a hard shadow onto the city.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ensure_materials()
	clear()


func _ensure_materials() -> void:
	if _fill_material == null:
		_fill_material = ShaderMaterial.new()
		if ResourceLoader.exists(SHADER_PATH):
			var shader := load(SHADER_PATH) as Shader
			if shader != null:
				_fill_material.shader = shader
		_fill_material.set_shader_parameter("valid", true)
		_fill_material.set_shader_parameter("valid_color", SHADER_VALID_COLOR)
		_fill_material.set_shader_parameter("invalid_color", SHADER_INVALID_COLOR)
	if _line_material == null:
		_line_material = StandardMaterial3D.new()
		_line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_line_material.albedo_color = VALID_COLOR
		_line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		# Depth test on, depth write off: the outline reads on top of flat ground
		# without punching through a wall.
		_line_material.no_depth_test = false
		_line_material.render_priority = 4
	if _guide_material == null:
		_guide_material = StandardMaterial3D.new()
		_guide_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_guide_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_guide_material.albedo_color = Color(GUIDE_COLOR, 0.85)
		_guide_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_guide_material.render_priority = 5


## Draw `points` (plan coordinates) draped on the terrain, filled and outlined.
## `flat_y` (when not NAN) pins every vertex to that height instead of draping, so
## a grading pad can preview above water.
func show_polygon(points: PackedVector2Array, valid: bool = true, flat_y: float = NAN) -> void:
	_ensure_materials()
	if points.size() < 3:
		clear()
		return
	_drop_removal()
	_valid = valid
	_showing = true
	var mesh := ArrayMesh.new()
	var fill := _fill_arrays(points, flat_y)
	if not fill.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fill)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _fill_material)
	var line := _line_arrays(points, flat_y)
	if not line.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _line_material)
	self.mesh = mesh
	if _fill_material != null:
		_fill_material.set_shader_parameter("valid", valid)
	if _line_material != null:
		_line_material.albedo_color = VALID_COLOR if valid else INVALID_COLOR
	visible = true


## Several outlines at once (a group, or the copies being dragged), plus the alignment
## guides that hold them. Guides are plan lines, `guide_width_m` wide.
func show_cues(
	polygons: Array[PackedVector2Array], guides: Array[PackedVector2Array] = [],
	valid: bool = true, guide_width_m: float = 0.08
) -> void:
	_ensure_materials()
	var fill := PackedVector3Array()
	var normals := PackedVector3Array()
	var edges := PackedVector3Array()
	for points in polygons:
		if points.size() < 3:
			continue
		var arrays := _fill_arrays(points, NAN)
		if not arrays.is_empty():
			fill.append_array(arrays[Mesh.ARRAY_VERTEX])
			normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		edges.append_array(_line_arrays(points, NAN)[Mesh.ARRAY_VERTEX])
	var ribbons := PackedVector3Array()
	for line in guides:
		_append_ribbon(ribbons, line, guide_width_m)
	if edges.is_empty() and ribbons.is_empty():
		clear()
		return
	_drop_removal()
	_valid = valid
	_showing = true
	var cues := ArrayMesh.new()
	_add_cue_surface(cues, Mesh.PRIMITIVE_TRIANGLES, fill, normals, _fill_material)
	_add_cue_surface(cues, Mesh.PRIMITIVE_LINES, edges, PackedVector3Array(), _line_material)
	_add_cue_surface(cues, Mesh.PRIMITIVE_TRIANGLES, ribbons, PackedVector3Array(), _guide_material)
	self.mesh = cues
	_fill_material.set_shader_parameter("valid", valid)
	_line_material.albedo_color = VALID_COLOR if valid else INVALID_COLOR
	visible = true


func _add_cue_surface(
	target: ArrayMesh, primitive: Mesh.PrimitiveType, vertices: PackedVector3Array,
	normals: PackedVector3Array, material: Material
) -> void:
	if vertices.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	if not normals.is_empty():
		arrays[Mesh.ARRAY_NORMAL] = normals
	target.add_surface_from_arrays(primitive, arrays)
	target.surface_set_material(target.get_surface_count() - 1, material)


func _append_ribbon(out: PackedVector3Array, line: PackedVector2Array, width: float) -> void:
	if line.size() < 2 or line[0].is_equal_approx(line[1]):
		return
	var side := (line[1] - line[0]).normalized().orthogonal() * width * 0.5
	var steps := maxi(1, ceili(line[0].distance_to(line[1]) / GUIDE_STEP_M))
	for i in steps:
		var a := line[0].lerp(line[1], float(i) / steps)
		var b := line[0].lerp(line[1], float(i + 1) / steps)
		var low := _height_at(a, NAN) + GUIDE_LIFT_M
		var high := _height_at(b, NAN) + GUIDE_LIFT_M
		var a0 := Vector3(a.x - side.x, low, a.y - side.y)
		var a1 := Vector3(a.x + side.x, low, a.y + side.y)
		var b0 := Vector3(b.x - side.x, high, b.y - side.y)
		var b1 := Vector3(b.x + side.x, high, b.y + side.y)
		out.append_array(PackedVector3Array([a0, b0, a1, a1, b0, b1]))


func show_rect(rect: Rect2, valid: bool = true) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		clear()
		return
	show_polygon(
		PackedVector2Array([
			rect.position,
			Vector2(rect.end.x, rect.position.y),
			rect.end,
			Vector2(rect.position.x, rect.end.y),
		]),
		valid
	)


## The things a removal takes, marked as themselves instead of as an outline (BM11.7).
func show_removal(targets: Array[Object]) -> void:
	if _removal == null:
		_removal = RemovalHighlight.new()
		add_child(_removal)
	if not _removal.show_targets(targets):
		clear()
		return
	self.mesh = null
	_valid = false
	_showing = true
	visible = true


func get_removal() -> RemovalHighlight:
	return _removal


func _drop_removal() -> void:
	if _removal != null:
		_removal.clear()


func clear() -> void:
	_showing = false
	self.mesh = null
	visible = false
	_drop_removal()


func is_showing() -> bool:
	return _showing


func is_valid_preview() -> bool:
	return _valid


## Test seam: the fill material, its shader and the alpha it writes.
func get_fill_material() -> ShaderMaterial:
	_ensure_materials()
	return _fill_material


func get_fill_alpha() -> float:
	_ensure_materials()
	if _fill_material == null:
		return 1.0
	var value: Variant = _fill_material.get_shader_parameter("valid_color")
	if value is Color:
		var color: Color = value
		return color.a
	return 1.0


func get_outline_lift_m() -> float:
	return OUTLINE_LIFT_M


## A test or a flat-ground tool can measure the drawn fill without rendering.
func get_fill_triangle_count() -> int:
	var built := self.mesh as ArrayMesh
	if built == null or built.get_surface_count() == 0:
		return 0
	return built.surface_get_array_len(0) / 3


# --- mesh arrays ------------------------------------------------------------

func _fill_arrays(points: PackedVector2Array, flat_y: float) -> Array:
	var indices := Geom2D.triangulate(points)
	if indices.size() < 3:
		indices = Geometry2D.triangulate_polygon(points)
	if indices.size() < 3:
		return []
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for index in indices:
		var point := points[index]
		vertices.append(Vector3(point.x, _height_at(point, flat_y) + FILL_LIFT_M, point.y))
		normals.append(Vector3.UP)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	return arrays


func _line_arrays(points: PackedVector2Array, flat_y: float) -> Array:
	var vertices := PackedVector3Array()
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		vertices.append(Vector3(a.x, _height_at(a, flat_y) + OUTLINE_LIFT_M, a.y))
		vertices.append(Vector3(b.x, _height_at(b, flat_y) + OUTLINE_LIFT_M, b.y))
	if vertices.is_empty():
		return []
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	return arrays


func _height_at(point: Vector2, flat_y: float) -> float:
	if not is_nan(flat_y):
		return flat_y
	return TerrainService.get_height_at(point.x, point.y)
