extends RefCounted
## Build mode BM8.1: the material of the lawn behind a levelled floor's stone edge. It has
## the grass colours of the district and, where CommunityOverlay tints the ground, that tint.

const SHADER := "res://systems/building_editor/build_mode/bm7_1_b/bank_lawn.gdshader"
const PIXELS := 256

static var _material: ShaderMaterial = null
static var _parcels_id := 0


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load(SHADER)
		EventBus.ui_mode_changed.connect(func(_mode: StringName) -> void: _tint())
	var colors := TerrainCanvas.biome_colors(GridManager.biome)
	for parameter: StringName in [&"grass_color", &"dry_grass_color", &"lush_grass_color"]:
		if _material.get_shader_parameter(parameter) != colors.get(parameter):
			_material.set_shader_parameter(parameter, colors.get(parameter))
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if parcels != null and parcels.get_instance_id() != _parcels_id:
		_parcels_id = parcels.get_instance_id()
		parcels.communities_changed.connect(_map)
		_map()
	_tint()
	return _material


## The overlay fills communities in the modes that work with them.
static func _tint() -> void:
	var color := CommunityOverlay.FILL if GameState.mode in [GameState.Mode.COMMUNITY, GameState.Mode.BUILD] else Color(0, 0, 0, 0)
	_material.set_shader_parameter(&"zone_tint", Vector4(color.r, color.g, color.b, color.a))


static func _map() -> void:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var canvas := TerrainService.get_canvas()
	if parcels == null or canvas == null or canvas.config == null:
		return
	var width := canvas.config.district_size
	var polygons: Array[PackedVector2Array] = []
	for community in parcels.get_communities():
		polygons.append(community["polygon"])
	_material.set_shader_parameter(&"zone_map", ImageTexture.create_from_image(draw(polygons, width)))
	_material.set_shader_parameter(&"map_width", width)
	var splat := canvas.get_splat_at(0.0, 0.0)
	var total := maxf(splat.r + splat.g + splat.b + splat.a, 0.0001)
	_material.set_shader_parameter(&"splat", Vector4(splat.r, splat.g, splat.b, splat.a) / total)


## White inside the polygons, black outside, for a square district `width` metres wide.
static func draw(polygons: Array[PackedVector2Array], width: float) -> Image:
	var out := Image.create_empty(PIXELS, PIXELS, false, Image.FORMAT_R8)
	var metres := width / PIXELS
	for polygon in polygons:
		for row in PIXELS:
			var z := (row + 0.5) * metres - width * 0.5
			var cuts: Array[float] = []
			for i in polygon.size():
				var a := polygon[i]
				var b := polygon[(i + 1) % polygon.size()]
				if (a.y <= z) != (b.y <= z):
					cuts.append(lerpf(a.x, b.x, (z - a.y) / (b.y - a.y)))
			cuts.sort()
			for i in range(0, cuts.size() - 1, 2):
				var from := clampi(roundi((cuts[i] + width * 0.5) / metres), 0, PIXELS)
				var to := clampi(roundi((cuts[i + 1] + width * 0.5) / metres), 0, PIXELS)
				if to > from:
					out.fill_rect(Rect2i(from, row, to - from, 1), Color.WHITE)
	return out
