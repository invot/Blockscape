extends RefCounted
## Batch site patches by recipe and finish. Polygon clipping and occupancy
## belong to SiteLayout. The renderer never packs extra bays into the bounds.

const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")
const PAVING := preload("res://systems/building_editor/features/site/site_paving.gdshader")
const LIFT := 0.012
var local_space := false
var _tools: Dictionary[String, SurfaceTool] = {}


func add_item(kind: StringName, world: Dictionary) -> void:
	var details: Dictionary = world.get("details", {})
	var finish := StringName(details.get("material", "concrete"))
	match kind:
		&"parking":
			_parking(details, finish)
		&"garage":
			patch(details.get("apron", []), "aisle", &"concrete")
		&"loading":
			patch(details.get("apron", []), "aisle", finish)
			patch(details.get("platform", []), "sidewalk", finish)
		&"driveway", &"drive_through":
			_drive(details.get("path", {}), finish)
		&"accessibility":
			patch(world.footprint, "hatch", &"concrete")
		&"curb_transition":
			patch(world.footprint, "driveway", finish)
		&"path", &"sidewalk":
			patch(world.footprint, "site_path" if kind == &"path" else "sidewalk", finish)


func _parking(details: Dictionary, finish: StringName) -> void:
	patch(details.get("aisle", PackedVector2Array()), "aisle", finish)
	for row: Dictionary in details.get("stalls", []):
		var p: PackedVector2Array = row.polygon
		if p.size() != 4:
			continue
		var accessible := bool(row.get("accessible", false))
		var electric := bool(row.get("ev", false))
		var kind := "accessible_ev" if electric else "accessible"
		if not accessible:
			kind = "ev" if electric else "standard"
		# Page +v points out of the bay. Rotate 180 degrees in the
		# row frame, including the glyph. Never mirror for the other hand.
		var shift := (p[1] - p[0]).normalized().dot(p[3] - p[0])
		var angle := "90"
		# Clip to the centres of the source dividers. Including the
		# transparent margins would paint two lines along a shared edge.
		var inset := 2.5
		var width := 34.0
		var total := 58.0 if accessible else width
		var head := 0.0
		var mouth := 0.0
		if absf(shift) > 0.001:
			angle = "45_left" if shift > 0.0 else "45_right"
			inset = 3.5
			width = 48.0
			total = 148.0 if accessible else 114.0
			head = 66.0 if shift < 0.0 else 0.0
			mouth = 66.0 - head
		var end := width if accessible else width - inset
		var uv := PackedVector2Array([
			Vector2((mouth + end) / total, 1), Vector2((mouth + inset) / total, 1),
			Vector2((head + inset) / total, 0), Vector2((head + end) / total, 0)])
		_draw(p, uv, "stall_%s_%s" % [angle, kind], finish)
	for access: Dictionary in details.get("access_aisles", []):
		patch(access.polygon, "hatch", finish)


func _drive(path: Dictionary, finish: StringName) -> void:
	if not path.get("ribbon_ok", false):
		return
	var points: PackedVector2Array = path.points
	var ribbon := SiteSpline.ribbon(points, path.width_m)
	var left: PackedVector2Array = ribbon.left
	var right: PackedVector2Array = ribbon.right
	var distance := 0.0
	var period := float(Recipes.resolve("aisle").repeat_m)
	for i in range(1, points.size()):
		var start := distance
		distance += points[i].distance_to(points[i - 1])
		var p := PackedVector2Array([right[i - 1], right[i], left[i], left[i - 1]])
		var uv := PackedVector2Array([Vector2(start / period, 0), Vector2(distance / period, 0),
			Vector2(distance / period, 1), Vector2(start / period, 1)])
		_draw(p, uv, "aisle", finish)


func patch(p: PackedVector2Array, key: String, finish: StringName) -> void:
	if p.size() < 3:
		return
	var period := float(Recipes.resolve(key).repeat_m)
	var u := (p[1] - p[0]).normalized()
	var v := Vector2(-u.y, u.x)
	var uv := PackedVector2Array()
	var bounds := Rect2()
	for point in p:
		var coord := Vector2((point - p[0]).dot(u), (point - p[0]).dot(v))
		uv.append(coord)
		bounds = bounds.expand(coord)
	if bounds.size.x < 0.001 or bounds.size.y < 0.001:
		return
	if key == "hatch":
		# The cropped 72 pixel page ends beyond the stripe at x=64.5.
		bounds.size.x *= 72.0 / 64.5
	if period > 0:
		bounds.size.x = period
	for i in uv.size():
		uv[i] = (uv[i] - bounds.position) / bounds.size
	_draw(p, uv, key, finish)


func _draw(p: PackedVector2Array, uv: PackedVector2Array, key: String, finish: StringName) -> void:
	var indices := Geom2D.triangulate(p)
	if indices.is_empty():
		return
	var id := key + "/" + String(finish)
	if not _tools.has(id):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var material := ShaderMaterial.new()
		var page := Recipes.resolve(key)
		material.shader = PAVING
		material.set_meta("recipe_key", key)
		material.set_meta("finish", finish)
		material.set_shader_parameter("page", page.texture)
		material.set_shader_parameter("bed", Recipes.resolve("asphalt").texture)
		material.set_shader_parameter("periodic", page.repeat_m > 0.0)
		if finish != &"concrete":
			material.set_shader_parameter("finish", BuildingMaterials.ALBEDO.get(finish, Color.WHITE))
		tool.set_material(material)
		_tools[id] = tool
	var sink := _tools[id]

	for i in range(0, indices.size(), 3):
		var tri := indices.slice(i, i + 3)
		if (p[tri[1]] - p[tri[0]]).cross(p[tri[2]] - p[tri[0]]) < 0:
			tri.reverse()
		for j in tri:
			var point := p[j]
			var y := LIFT if local_space else contact(point)
			sink.set_uv(uv[j])
			sink.set_normal(Vector3.UP)
			sink.add_vertex(Vector3(point.x, y, point.y))


## Include the adjacent sidewalk when a vertex lands on its outer edge.
static func contact(point: Vector2) -> float:
	var y := TerrainService.get_surface_height_at(point.x, point.y)
	for offset: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var q := point + offset * 0.015
		y = maxf(y, TerrainService.get_surface_height_at(q.x, q.y))
	return y + LIFT


func commit(mesh: ArrayMesh) -> void:
	for sink: SurfaceTool in _tools.values():
		sink.index()
		sink.commit(mesh)
