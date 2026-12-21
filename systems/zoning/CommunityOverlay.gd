class_name CommunityOverlay
extends Node3D
## Draws every zoned community on the ground: a soft fill and a dashed border, plus
## the rectangle the community tool is dragging. The fill is stronger in the modes
## that work with communities (Community, Build); elsewhere only the border shows.

const LIFT := 0.35
## The fill lies this far above the terrain mesh: under the streets (which sit at least
## 3 cm up), so a road is never tinted in patches.
const FILL_LIFT := 0.02
const DASH := 4.0
const GAP := 2.5
const BORDER := Color(0.98, 0.84, 0.36, 0.95)
const FILL := Color(0.98, 0.86, 0.45, 0.16)
const DRAFT_OK := Color(0.45, 0.85, 0.55, 0.30)
const DRAFT_BAD := Color(0.95, 0.35, 0.30, 0.30)

var manager: ParcelManager = null

var _mesh: MeshInstance3D = null
var _draft: PackedVector2Array = PackedVector2Array()
var _draft_valid := false
var _dirty := true


func _ready() -> void:
	_mesh = MeshInstance3D.new()
	_mesh.name = "CommunityMesh"
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	if manager != null and not manager.communities_changed.is_connected(request_rebuild):
		manager.communities_changed.connect(request_rebuild)
	EventBus.ui_mode_changed.connect(_on_mode_changed)
	EventBus.terrain_edited.connect(_on_terrain_edited)
	request_rebuild()


func _exit_tree() -> void:
	if EventBus.ui_mode_changed.is_connected(_on_mode_changed):
		EventBus.ui_mode_changed.disconnect(_on_mode_changed)
	if EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.disconnect(_on_terrain_edited)


func set_draft(polygon: PackedVector2Array, valid: bool) -> void:
	_draft = polygon
	_draft_valid = valid
	request_rebuild()


func request_rebuild() -> void:
	_dirty = true
	set_process(true)


func _process(_delta: float) -> void:
	if not _dirty:
		set_process(false)
		return
	_dirty = false
	_rebuild()


func _on_mode_changed(_mode: StringName) -> void:
	request_rebuild()


func _on_terrain_edited(_rect: Rect2) -> void:
	request_rebuild()


func _rebuild() -> void:
	var mesh := ImmediateMesh.new()
	var communities: Array[Dictionary] = manager.get_communities() if manager != null else []
	var strong := GameState.mode == GameState.Mode.COMMUNITY or GameState.mode == GameState.Mode.BUILD
	if strong:
		for community in communities:
			_fill(mesh, community["polygon"], FILL)
	if _draft.size() >= 3:
		_fill(mesh, _draft, DRAFT_OK if _draft_valid else DRAFT_BAD)
	var has_lines := not communities.is_empty() or _draft.size() >= 3
	if has_lines:
		mesh.surface_begin(Mesh.PRIMITIVE_LINES, _material(true))
		for community in communities:
			_dashed_outline(mesh, community["polygon"], BORDER)
		if _draft.size() >= 3:
			_dashed_outline(mesh, _draft, Color.WHITE)
		mesh.surface_end()
	_mesh.mesh = mesh


func _fill(mesh: ImmediateMesh, polygon: PackedVector2Array, color: Color) -> void:
	var triangles := _fill_triangles(polygon)
	if triangles.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material(false))
	for vertex in triangles:
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(vertex)
	mesh.surface_end()


## The polygon cut along the terrain mesh's own triangles (three vertices each), so the
## fill lies flat on the drawn ground over every bump, pad and street. Without a terrain
## canvas it is the plain triangulated polygon.
func _fill_triangles(polygon: PackedVector2Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var indices := Geometry2D.triangulate_polygon(polygon)
	if indices.is_empty():
		return out
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	if canvas == null or canvas.config == null:
		for index in indices:
			var point := polygon[index]
			out.append(Vector3(point.x, TerrainService.get_height_at(point.x, point.y) + FILL_LIFT, point.y))
		return out

	var step: float = canvas.get_quad_spacing()
	var origin := Vector2.ONE * (-canvas.config.district_size * 0.5)
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	# Quads the outline passes through need clipping; the rest are wholly in or out.
	var edge_quads := {}
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var samples := maxi(1, int(ceil(a.distance_to(b) / (step * 0.25))))
		for k in samples + 1:
			var p := a.lerp(b, float(k) / float(samples))
			var cell := Vector2i(((p - origin) / step).floor())
			for dz in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					edge_quads[cell + Vector2i(dx, dz)] = true

	var first := Vector2i(((bounds.position - origin) / step).floor())
	var last := Vector2i(((bounds.end - origin) / step).floor())
	for j in range(first.y, last.y + 1):
		for i in range(first.x, last.x + 1):
			var at := origin + Vector2(i, j) * step
			var clip := edge_quads.has(Vector2i(i, j))
			if not clip and not Geometry2D.is_point_in_polygon(at + Vector2.ONE * step * 0.5, polygon):
				continue
			var a := at
			var b := at + Vector2(0.0, step)
			var c := at + Vector2(step, step)
			var d := at + Vector2(step, 0.0)
			for corners: Array in [[a, d, c], [a, c, b]]:
				_fill_cell(out, PackedVector2Array(corners), polygon, clip)
	return out


func _fill_cell(
	out: PackedVector3Array, cell: PackedVector2Array, polygon: PackedVector2Array, clip: bool
) -> void:
	var heights := PackedFloat32Array()
	for corner in cell:
		heights.append(TerrainService.get_height_at(corner.x, corner.y) + FILL_LIFT)
	if not clip:
		for k in 3:
			out.append(Vector3(cell[k].x, heights[k], cell[k].y))
		return
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(cell, polygon):
		for index in Geometry2D.triangulate_polygon(piece):
			var p := piece[index]
			var weights := _barycentric(p, cell)
			out.append(Vector3(
				p.x, heights[0] * weights.x + heights[1] * weights.y + heights[2] * weights.z, p.y
			))


static func _barycentric(p: Vector2, triangle: PackedVector2Array) -> Vector3:
	var v0 := triangle[1] - triangle[0]
	var v1 := triangle[2] - triangle[0]
	var v2 := p - triangle[0]
	var area := v0.cross(v1)
	if is_zero_approx(area):
		return Vector3(1.0, 0.0, 0.0)
	var v := v2.cross(v1) / area
	var w := v0.cross(v2) / area
	return Vector3(1.0 - v - w, v, w)


func _dashed_outline(mesh: ImmediateMesh, polygon: PackedVector2Array, color: Color) -> void:
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var length := a.distance_to(b)
		if length <= 0.001:
			continue
		var direction := (b - a) / length
		var t := 0.0
		while t < length:
			var p0 := a + direction * t
			var p1 := a + direction * minf(t + DASH, length)
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(Vector3(p0.x, _height(p0), p0.y))
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(Vector3(p1.x, _height(p1), p1.y))
			t += DASH + GAP


func _height(point: Vector2) -> float:
	return TerrainService.get_height_at(point.x, point.y) + LIFT


func _material(lines: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = lines
	material.render_priority = 2 if lines else 1
	return material
