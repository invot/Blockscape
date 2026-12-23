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
## The fill is drawn in square tiles of this many terrain quads, so that an edit of the
## ground sends only the tiles below it to the graphics card.
const TILE := 24

var manager: ParcelManager = null

var _mesh: MeshInstance3D = null
var _draft: PackedVector2Array = PackedVector2Array()
var _draft_valid := false
var _dirty := true
var _edited: Array[Rect2] = []
## One per filled polygon: {polygon, area: Rect2, color, step, origin, canvas, tiles}.
## tiles: Vector2i -> {mesh: ArrayMesh, vertices: PackedVector3Array, quads: Vector2i -> [first, clip]}.
var _fills: Array[Dictionary] = []
var _fill_root: Node3D = null


func _ready() -> void:
	_mesh = MeshInstance3D.new()
	_mesh.name = "CommunityMesh"
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_fill_root = Node3D.new()
	_fill_root.name = "Fills"
	add_child(_fill_root)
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
	if _dirty:
		_dirty = false
		_edited.clear()
		_rebuild()
	elif not _edited.is_empty():
		var areas := _edited
		_edited = []
		_follow_ground(areas)
	else:
		set_process(false)


func _on_mode_changed(_mode: StringName) -> void:
	request_rebuild()


## An edit away from every community and the draft changes nothing here.
func _on_terrain_edited(rect: Rect2) -> void:
	if _dirty:
		return
	var reach := rect.abs().grow(_step())
	for polygon in _polygons():
		if _bounds(polygon).intersects(reach, true):
			_edited.append(reach)
			set_process(true)
			return


func _step() -> float:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	return canvas.get_quad_spacing() if canvas != null else 1.0


func _polygons() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if manager != null:
		for community in manager.get_communities():
			out.append(community["polygon"])
	if _draft.size() >= 3:
		out.append(_draft)
	return out


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var out := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		out = out.expand(point)
	return out


## The ground moved inside `areas`. An edit changes heights only, never how a polygon is
## cut, so the quads there are written again in place.
func _follow_ground(areas: Array[Rect2]) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	for fill in _fills:
		if canvas == null or canvas.config == null or fill["canvas"] != canvas.get_instance_id() \
				or fill["step"] != canvas.get_quad_spacing() or fill["origin"] != _origin(canvas):
			_rebuild() # another terrain, cut another way
			return
	for fill in _fills:
		var step: float = fill["step"]
		var origin: Vector2 = fill["origin"]
		var changed := {}
		var done := {}
		for area in areas:
			var part := area.intersection((fill["area"] as Rect2).grow(step))
			if not part.has_area():
				continue
			var first := Vector2i(((part.position - origin) / step).floor())
			var last := Vector2i(((part.end - origin) / step).floor())
			for j in range(first.y, last.y + 1):
				for i in range(first.x, last.x + 1):
					var quad := Vector2i(i, j)
					var key := _tile_of(quad)
					if done.has(quad) or not fill["tiles"].has(key):
						continue
					done[quad] = true
					var tile: Dictionary = fill["tiles"][key]
					if not tile["quads"].has(quad):
						continue
					var place: Array = tile["quads"][quad]
					var fresh := PackedVector3Array()
					_fill_quad(fresh, origin + Vector2(quad) * step, step, fill["polygon"], place[1])
					var vertices: PackedVector3Array = tile["vertices"]
					for k in fresh.size():
						vertices[int(place[0]) + k] = fresh[k]
					tile["vertices"] = vertices
					changed[key] = true
		for key: Vector2i in changed:
			_send(fill["tiles"][key], fill["color"])
	_draw_lines()


func _rebuild() -> void:
	for child in _fill_root.get_children():
		child.free()
	_fills.clear()
	var communities: Array[Dictionary] = manager.get_communities() if manager != null else []
	var strong := GameState.mode == GameState.Mode.COMMUNITY or GameState.mode == GameState.Mode.BUILD
	if strong:
		for community in communities:
			_fill(community["polygon"], FILL)
	if _draft.size() >= 3:
		_fill(_draft, DRAFT_OK if _draft_valid else DRAFT_BAD)
	_draw_lines()


func _draw_lines() -> void:
	var mesh := ImmediateMesh.new()
	var communities: Array[Dictionary] = manager.get_communities() if manager != null else []
	var has_lines := not communities.is_empty() or _draft.size() >= 3
	if has_lines:
		mesh.surface_begin(Mesh.PRIMITIVE_LINES, _material(true))
		for community in communities:
			_dashed_outline(mesh, community["polygon"], BORDER)
		if _draft.size() >= 3:
			_dashed_outline(mesh, _draft, Color.WHITE)
		mesh.surface_end()
	_mesh.mesh = mesh


func _fill(polygon: PackedVector2Array, color: Color) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var known := canvas != null and canvas.config != null
	var fill := {"polygon": polygon, "area": _bounds(polygon), "color": color,
		"step": _step(), "origin": _origin(canvas), "canvas": canvas.get_instance_id() if known else 0,
		"tiles": _fill_tiles(polygon)}
	var paint := _material(false)
	for tile: Dictionary in fill["tiles"].values():
		var node := MeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.material_override = paint
		node.mesh = tile["mesh"]
		_fill_root.add_child(node)
		_send(tile, color)
	_fills.append(fill)


static func _send(tile: Dictionary, color: Color) -> void:
	var mesh: ArrayMesh = tile["mesh"]
	mesh.clear_surfaces()
	var colors := PackedColorArray()
	colors.resize((tile["vertices"] as PackedVector3Array).size())
	colors.fill(color)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = tile["vertices"]
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


static func _tile_of(quad: Vector2i) -> Vector2i:
	return Vector2i(floori(quad.x / float(TILE)), floori(quad.y / float(TILE)))


static func _origin(canvas: TerrainCanvas) -> Vector2:
	return Vector2.ONE * (-canvas.config.district_size * 0.5) if canvas != null and canvas.config != null else Vector2.ZERO


static func _tile_at(tiles: Dictionary, key: Vector2i) -> Dictionary:
	if not tiles.has(key):
		tiles[key] = {"mesh": ArrayMesh.new(), "vertices": PackedVector3Array(), "quads": {}}
	return tiles[key]


## The polygon cut along the terrain mesh's own triangles (three vertices each), so the
## fill lies flat on the drawn ground over every bump, pad and street. Without a terrain
## canvas it is the plain triangulated polygon.
func _fill_tiles(polygon: PackedVector2Array) -> Dictionary:
	var out := {}
	var indices := Geometry2D.triangulate_polygon(polygon)
	if indices.is_empty():
		return out
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	if canvas == null or canvas.config == null:
		var flat := PackedVector3Array()
		for index in indices:
			var point := polygon[index]
			flat.append(Vector3(point.x, TerrainService.get_height_at(point.x, point.y) + FILL_LIFT, point.y))
		_tile_at(out, Vector2i.ZERO)["vertices"] = flat
		return out

	var step: float = canvas.get_quad_spacing()
	var origin := _origin(canvas)
	var bounds := _bounds(polygon)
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
			var fresh := PackedVector3Array()
			_fill_quad(fresh, at, step, polygon, clip)
			if fresh.is_empty():
				continue
			var tile := _tile_at(out, _tile_of(Vector2i(i, j)))
			var vertices: PackedVector3Array = tile["vertices"]
			tile["quads"][Vector2i(i, j)] = [vertices.size(), clip]
			vertices.append_array(fresh)
			tile["vertices"] = vertices
	return out


func _fill_quad(out: PackedVector3Array, at: Vector2, step: float, polygon: PackedVector2Array, clip: bool) -> void:
	var a := at
	var b := at + Vector2(0.0, step)
	var c := at + Vector2(step, step)
	var d := at + Vector2(step, 0.0)
	for corners: Array in [[a, d, c], [a, c, b]]:
		_fill_cell(out, PackedVector2Array(corners), polygon, clip)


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
