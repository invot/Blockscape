class_name UtilityOverlay
extends MeshInstance3D
## The utility grid overlay: one PRIMITIVE_LINES surface for all three services.
## Each line is coloured by its own connected component, never by the district total,
## so two disconnected substations cannot hide each other's overload (review B1).
##   green  the line's component is under 90 % of capacity and both ends are served
##   amber  the line's component is at 90..100 % of capacity
##   red    a lot on the line is unserved, or its component is over capacity
## Sources and tie-ins get a short vertical marker in their service's tint, so a
## substation is findable from above. The three services are drawn side by side on a
## shared trench and at different heights, so overlapping lines stay readable.
##
## OverlayService provider (contract §5c): id &"grids", group &"grids", label
## "Grids" — the top-right strip's existing toggle, so the HUD needs zero edits.
## Like the zoning fill this is 3D geometry, so get_heatmap() is null and
## draw_overlay() is a no-op; the legend lists it as live data.

const OVERLAY_ID := &"grids"
const OVERLAY_GROUP := &"grids"
const OVERLAY_LABEL := "Grids"

const COLOR_OK := Color("3fae6b")
const COLOR_STRAINED := Color("e0a32e")
const COLOR_OUT := Color("d1495b")
const SOURCE_TINT := {
	&"power": Color("4a8fe0"),
	&"water": Color("28b3c7"),
	&"sewage": Color("a9825a"),
}
const SOURCE_MARKER_HEIGHT := 6.0
const LINE_STEP := 2.0
const REBUILD_DEBOUNCE := 0.10

var service: UtilityService = null
## Tests inject a height sampler; production leaves it empty and TerrainService answers.
var height_source: Callable = Callable()

var _active := false
var _dirty := false
var _countdown := 0.0
var _line_material: StandardMaterial3D


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_line_material = StandardMaterial3D.new()
	_line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_material.vertex_color_use_as_albedo = true
	_line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line_material.render_priority = 3
	if not EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.connect(_on_terrain_edited)


func _exit_tree() -> void:
	if service != null and is_instance_valid(service) and service.network_changed.is_connected(_on_network_changed):
		service.network_changed.disconnect(_on_network_changed)
	if EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.disconnect(_on_terrain_edited)


## Wiring happens after _ready() when the root scene builds; reconnect the service
## signal there instead of relying on an @export node.
func set_service(value: UtilityService) -> void:
	if service != null and is_instance_valid(service) and service.network_changed.is_connected(_on_network_changed):
		service.network_changed.disconnect(_on_network_changed)
	service = value
	if service != null and is_instance_valid(service) and not service.network_changed.is_connected(_on_network_changed):
		service.network_changed.connect(_on_network_changed)
	request_rebuild()


# --- OverlayService provider (contract §5c) ---------------------------------

func get_overlay_group() -> StringName:
	return OVERLAY_GROUP


func get_overlay_label() -> String:
	return OVERLAY_LABEL


func get_heatmap() -> Texture2D:
	return null


func draw_overlay(_canvas: CanvasItem) -> void:
	pass


func is_overlay_active() -> bool:
	return _active


func set_overlay_active(enabled: bool) -> void:
	if _active == enabled:
		return
	_active = enabled
	rebuild_now()


# --- rebuild ----------------------------------------------------------------

func request_rebuild() -> void:
	_dirty = true
	_countdown = REBUILD_DEBOUNCE
	set_process(true)


func rebuild_now() -> void:
	_dirty = false
	_countdown = 0.0
	set_process(false)

	if not _active or service == null or not is_instance_valid(service):
		mesh = null
		return

	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var nodes: Dictionary = {}
		for node in service.get_nodes(service_id):
			nodes[node.id] = node
		for edge in service.get_edges(service_id):
			var node_a: Variant = nodes.get(edge.node_a)
			var node_b: Variant = nodes.get(edge.node_b)
			if not (node_a is UtilityNode) or not (node_b is UtilityNode):
				continue
			_append_line(
				(node_a as UtilityNode).position,
				(node_b as UtilityNode).position,
				_float_for(UtilityConfig.SERVICE_LATERAL, service_id),
				_float_for(UtilityConfig.SERVICE_HEIGHT, service_id),
				edge_color(service_id, edge),
				vertices,
				colors
			)
		for node in nodes.values():
			var utility_node := node as UtilityNode
			if utility_node == null:
				continue
			if utility_node.kind != UtilityNode.Kind.SOURCE and utility_node.kind != UtilityNode.Kind.INTERCONNECT:
				continue
			var tint := Color(SOURCE_TINT.get(service_id, COLOR_OK), 0.9)
			if not utility_node.active:
				tint = Color(COLOR_OUT, 0.9)
			_append_marker(utility_node.position, tint, vertices, colors)

	if vertices.is_empty():
		mesh = null
		return
	var built := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	built.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	built.surface_set_material(0, _line_material)
	mesh = built


## The colour of one line: an unserved end wins, then the grid's overall condition.
func edge_color(service_id: StringName, edge: UtilityEdge) -> Color:
	if service == null or not is_instance_valid(service) or edge == null:
		return COLOR_OK
	if not service.is_node_served(service_id, edge.node_a) or not service.is_node_served(service_id, edge.node_b):
		return COLOR_OUT
	var status := service.get_node_status(service_id, edge.node_a)
	match status:
		UtilityNetwork.GridStatus.OVERLOADED:
			return COLOR_OUT
		UtilityNetwork.GridStatus.STRAINED:
			return COLOR_STRAINED
	return COLOR_OK


func _append_line(
	a: Vector2,
	b: Vector2,
	lateral: float,
	height: float,
	colour: Color,
	vertices: PackedVector3Array,
	colors: PackedColorArray
) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 0.01:
		return
	var normal := Vector2(-delta.y, delta.x) / length
	var steps := maxi(1, ceili(length / LINE_STEP))
	var previous := a + normal * lateral
	for step in steps:
		var next := a.lerp(b, float(step + 1) / float(steps)) + normal * lateral
		vertices.append(_lifted(previous, height))
		vertices.append(_lifted(next, height))
		colors.append(colour)
		colors.append(colour)
		previous = next


func _append_marker(position: Vector2, colour: Color, vertices: PackedVector3Array, colors: PackedColorArray) -> void:
	var base := _lifted(position, 0.05)
	vertices.append(base)
	vertices.append(Vector3(position.x, base.y + SOURCE_MARKER_HEIGHT, position.y))
	colors.append(colour)
	colors.append(colour)


func _lifted(point: Vector2, height: float) -> Vector3:
	return Vector3(point.x, _ground(point) + height, point.y)


func _ground(point: Vector2) -> float:
	if height_source.is_valid():
		return float(height_source.call(point))
	return TerrainService.get_height_at(point.x, point.y)


func _float_for(table: Dictionary, key: StringName) -> float:
	return float(table.get(key, 0.0))


func _process(delta: float) -> void:
	if not _dirty:
		set_process(false)
		return
	_countdown -= delta
	if _countdown <= 0.0:
		rebuild_now()


func _on_network_changed() -> void:
	request_rebuild()


## Terrain edits move the ground under the lines; a full rebuild is cheap next to a
## cached height map per edge.
func _on_terrain_edited(_rect: Rect2) -> void:
	request_rebuild()
