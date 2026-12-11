class_name CommunityOverlay
extends Node3D
## Draws every zoned community on the ground: a soft fill and a dashed border, plus
## the rectangle the community tool is dragging. The fill is stronger in the modes
## that work with communities (Community, Build); elsewhere only the border shows.

const LIFT := 0.35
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
	var indices := Geometry2D.triangulate_polygon(polygon)
	if indices.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material(false))
	for index in indices:
		var point := polygon[index]
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(Vector3(point.x, _height(point), point.y))
	mesh.surface_end()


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
