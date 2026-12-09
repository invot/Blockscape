class_name UtilityOverlay
extends MeshInstance3D
## The utility grid overlay: screen-space-width service ribbons, a filled marker at
## every source, tie-in and lot, and a small post over the sources. Each ribbon is
## coloured by its own connected component, never by the district total, so two
## disconnected substations cannot hide each other's overload (review B1).
##   green  the line's component is under 90 % of capacity and both ends are served
##   amber  the line's component is at 90..100 % of capacity
## red    a lot on the line is unserved, or its component is over capacity
## A lot that is unserved, or sits on a strained or overloaded component, gets the
## same three status colours as a marker, so the far end of a line is findable from
## above even when the line itself is foreshortened. A lot whose services share one
## connection point has ONE diamond, coloured by its worst service (red > amber >
## green): three diamonds at one centroid would hide each other, and the line colours
## still carry the per-service detail. The three services are drawn side by side on
## a shared trench and at different heights, so overlapping lines stay readable.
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
const LINE_SHADER_PATH := "res://systems/utilities/utility_line.gdshader"
## Width of a service ribbon, in screen pixels at the line's depth. A flat ribbon is
## foreshortened by the view angle, so 6 px reads as a few pixels from the default
## camera and still widens with the zoom instead of thinning to a hairline.
const LINE_PIXEL_WIDTH := 6.0
## Half-diagonal of a lot marker, in metres, so it stays a legible diamond at 350 m.
const LOT_MARKER_RADIUS := 3.0
## Above SERVICE_HEIGHT (0.30 m at most): a marker under its own ribbon is hidden by
## it at the bend, which is exactly where a player looks for the dead end.
const LOT_MARKER_LIFT := 0.5
const SOURCE_MARKER_HEIGHT := 6.0
const LINE_STEP := 2.0
const REBUILD_DEBOUNCE := 0.10
## Surface order in the rebuilt ArrayMesh; tests and the legend rely on it.
const SURFACE_LINES := 0
const SURFACE_MARKERS := 1
const SURFACE_POSTS := 2

var service: UtilityService = null
## Tests inject a height sampler; production leaves it empty and TerrainService answers.
var height_source: Callable = Callable()

var _active := false
var _dirty := false
var _countdown := 0.0
var _line_material: ShaderMaterial
## Markers sort after the ribbons (same shader, higher priority), so a line can
## never paint over the diamond at its own bend or dead end.
var _marker_material: ShaderMaterial
var _post_material: StandardMaterial3D


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader widens every vertex past the mesh AABB; keep it drawn at the edge.
	extra_cull_margin = 8.0
	_line_material = ShaderMaterial.new()
	var shader := load(LINE_SHADER_PATH) as Shader
	if shader != null:
		_line_material.shader = shader
		_line_material.set_shader_parameter("pixel_width", LINE_PIXEL_WIDTH)
	_line_material.render_priority = 3
	_marker_material = ShaderMaterial.new()
	if shader != null:
		_marker_material.shader = shader
	_marker_material.render_priority = 8
	_post_material = StandardMaterial3D.new()
	_post_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_post_material.vertex_color_use_as_albedo = true
	_post_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_post_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_post_material.render_priority = 3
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

	var line_vertices := PackedVector3Array()
	var line_colors := PackedColorArray()
	var line_uv2 := PackedVector2Array()
	var marker_vertices := PackedVector3Array()
	var marker_colors := PackedColorArray()
	var post_vertices := PackedVector3Array()
	var post_colors := PackedColorArray()
	# One marker per parcel connection point: the worst service on that point wins.
	var parcel_markers: Dictionary = {}
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var nodes: Dictionary = {}
		for node in service.get_nodes(service_id):
			nodes[node.id] = node
		# The ribbon is drawn sideways of the trench, so a marker only lines up
		# with its own line if it uses the same offset as the edge that feeds it.
		var node_normals: Dictionary = {}
		for edge in service.get_edges(service_id):
			var node_a: Variant = nodes.get(edge.node_a)
			var node_b: Variant = nodes.get(edge.node_b)
			if not (node_a is UtilityNode) or not (node_b is UtilityNode):
				continue
			var delta := (node_b as UtilityNode).position - (node_a as UtilityNode).position
			var length := delta.length()
			if length >= 0.01:
				var normal := Vector2(-delta.y, delta.x) / length
				if not node_normals.has(edge.node_a):
					node_normals[edge.node_a] = normal
				if not node_normals.has(edge.node_b):
					node_normals[edge.node_b] = normal
			_append_ribbon(
				(node_a as UtilityNode).position,
				(node_b as UtilityNode).position,
				_float_for(UtilityConfig.SERVICE_LATERAL, service_id),
				_float_for(UtilityConfig.SERVICE_HEIGHT, service_id),
				edge_color(service_id, edge),
				line_vertices,
				line_colors,
				line_uv2
			)
		var lateral := _float_for(UtilityConfig.SERVICE_LATERAL, service_id)
		for raw_node in nodes.values():
			var utility_node := raw_node as UtilityNode
			if utility_node == null or utility_node.kind == UtilityNode.Kind.JUNCTION:
				continue
			var normal: Vector2 = node_normals.get(utility_node.id, Vector2.ZERO)
			var marker_position := utility_node.position + normal * lateral
			var tint := marker_color(service_id, utility_node)
			if utility_node.kind == UtilityNode.Kind.PARCEL:
				_remember_parcel_marker(parcel_markers, utility_node, marker_position, tint)
				continue
			_append_diamond(marker_position, tint, marker_vertices, marker_colors)
			_append_post(marker_position, tint, post_vertices, post_colors)
	for raw_marker in parcel_markers.values():
		var marker: Dictionary = raw_marker
		_append_diamond(marker["position"], marker["color"], marker_vertices, marker_colors)

	if line_vertices.is_empty() and marker_vertices.is_empty() and post_vertices.is_empty():
		mesh = null
		return
	var built := ArrayMesh.new()
	if not line_vertices.is_empty():
		_commit_surface(built, Mesh.PRIMITIVE_TRIANGLES, line_vertices, line_colors, line_uv2, _line_material)
	if not marker_vertices.is_empty():
		_commit_surface(built, Mesh.PRIMITIVE_TRIANGLES, marker_vertices, marker_colors, PackedVector2Array(), _marker_material)
	if not post_vertices.is_empty():
		_commit_surface(built, Mesh.PRIMITIVE_LINES, post_vertices, post_colors, PackedVector2Array(), _post_material)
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


## Keep only the worst status for a parcel whose services meet at one point. Red
## beats amber beats green, so one unserved service cannot be hidden by two healthy
## ones. The node's own position is part of the key: a lot's services all sit on its
## centroid, but two nodes with the same parcel id at different points are different
## places. The stored position is the winning line's sideways offset, so the diamond
## sits at the end of the line whose colour it carries.
func _remember_parcel_marker(
	markers: Dictionary,
	node: UtilityNode,
	marker_position: Vector2,
	colour: Color
) -> void:
	var id := node.parcel_id if node.parcel_id != &"" else StringName(node.id)
	var key := StringName("%s|%.2f|%.2f" % [id, node.position.x, node.position.y])
	var rank := _status_rank(colour)
	var existing: Variant = markers.get(key)
	if existing is Dictionary and int((existing as Dictionary).get("rank", -1)) >= rank:
		return
	markers[key] = {"position": marker_position, "color": colour, "rank": rank}


func _status_rank(colour: Color) -> int:
	if colour == COLOR_OUT:
		return 2
	if colour == COLOR_STRAINED:
		return 1
	return 0


## The colour of one node marker. Sources and tie-ins keep their service tint, so a
## substation stays findable; a lot uses the same green / amber / red rule as a line,
## and an unserved lot is always red so the dead end of a line is obvious.
func marker_color(service_id: StringName, node: UtilityNode) -> Color:
	if node == null:
		return COLOR_OK
	if not node.active:
		return COLOR_OUT
	match node.kind:
		UtilityNode.Kind.SOURCE, UtilityNode.Kind.INTERCONNECT:
			return Color(SOURCE_TINT.get(service_id, COLOR_OK), 0.9)
		UtilityNode.Kind.PARCEL:
			if service == null or not is_instance_valid(service):
				return COLOR_OK
			if not service.is_node_served(service_id, node.id):
				return COLOR_OUT
			match service.get_node_status(service_id, node.id):
				UtilityNetwork.GridStatus.OVERLOADED:
					return COLOR_OUT
				UtilityNetwork.GridStatus.STRAINED:
					return COLOR_STRAINED
			return COLOR_OK
	return COLOR_OK


func _append_ribbon(
	a: Vector2,
	b: Vector2,
	lateral: float,
	height: float,
	colour: Color,
	vertices: PackedVector3Array,
	colors: PackedColorArray,
	uvs: PackedVector2Array
) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 0.01:
		return
	var normal := Vector2(-delta.y, delta.x) / length
	var left := normal
	var right := -normal
	var steps := maxi(1, ceili(length / LINE_STEP))
	var previous := a + normal * lateral
	for step in steps:
		var next := a.lerp(b, float(step + 1) / float(steps)) + normal * lateral
		var start := _lifted(previous, height)
		var end := _lifted(next, height)
		# Two triangles per step; the shader widens the pair along the UV2 direction.
		vertices.append(start)
		uvs.append(left)
		colors.append(colour)
		vertices.append(end)
		uvs.append(left)
		colors.append(colour)
		vertices.append(start)
		uvs.append(right)
		colors.append(colour)
		vertices.append(end)
		uvs.append(left)
		colors.append(colour)
		vertices.append(end)
		uvs.append(right)
		colors.append(colour)
		vertices.append(start)
		uvs.append(right)
		colors.append(colour)
		previous = next


## A filled diamond in the plan plane, centred on the node and lifted just clear of
## the ground and the zoning fill. UV2 stays zero, so the ribbon shader leaves it at
## its world-space size.
func _append_diamond(
	position: Vector2,
	colour: Color,
	vertices: PackedVector3Array,
	colors: PackedColorArray
) -> void:
	var centre := _lifted(position, LOT_MARKER_LIFT)
	var north := centre + Vector3(0.0, 0.0, -LOT_MARKER_RADIUS)
	var east := centre + Vector3(LOT_MARKER_RADIUS, 0.0, 0.0)
	var south := centre + Vector3(0.0, 0.0, LOT_MARKER_RADIUS)
	var west := centre + Vector3(-LOT_MARKER_RADIUS, 0.0, 0.0)
	_append_triangle(centre, north, east, colour, vertices, colors)
	_append_triangle(centre, east, south, colour, vertices, colors)
	_append_triangle(centre, south, west, colour, vertices, colors)
	_append_triangle(centre, west, north, colour, vertices, colors)


func _append_triangle(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	colour: Color,
	vertices: PackedVector3Array,
	colors: PackedColorArray
) -> void:
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	colors.append(colour)
	colors.append(colour)
	colors.append(colour)


func _append_post(
	position: Vector2,
	colour: Color,
	vertices: PackedVector3Array,
	colors: PackedColorArray
) -> void:
	var base := _lifted(position, 0.05)
	vertices.append(base)
	vertices.append(Vector3(position.x, base.y + SOURCE_MARKER_HEIGHT, position.y))
	colors.append(colour)
	colors.append(colour)


func _commit_surface(
	built: ArrayMesh,
	primitive: Mesh.PrimitiveType,
	vertices: PackedVector3Array,
	colors: PackedColorArray,
	uvs: PackedVector2Array,
	material: Material
) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = uvs
	built.add_surface_from_arrays(primitive, arrays)
	built.surface_set_material(built.get_surface_count() - 1, material)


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
