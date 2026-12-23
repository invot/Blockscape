class_name TerrainCanvas
extends Node3D
## The heightmap and its eight-by-eight chunk meshes (skills/02-terrain.md §2).
##
## Heights live as a float32 array (the fast path for the brush); the FORMAT_RF
## Image is a byte-exact mirror used for undo snapshots and save files, so undo can
## restore bytes instead of replaying rounded deltas.
##
## Edits bump get_revision(), mark the touched chunks dirty and emit
## heights_changed(rect). Meshes rebuild at most FLUSH_CHUNKS_PER_FRAME chunks per
## frame, never the whole canvas.

signal heights_changed(rect: Rect2)
signal cover_changed(rect: Rect2)

const SAVE_ID := &"terrain"
const SURFACE_SHADER := preload("res://systems/terrain/shaders/terrain_surface.gdshader")
const DEFAULT_SPLAT := Color(0.9, 0.08, 0.02, 0.0)
const SHADOW_DISTANCE := 120.0
## 0 = never distance-culled. The district is the whole world (400 m) and the
## camera reaches 350 m up, so culling chunks only ever opened holes in the ground.
const VISIBILITY_END := 0.0
const SHADOW_INTERVAL := 0.5
## Starting landscape (generate_landscape()), metres.
const LANDSCAPE_SEED := 20261
const LANDSCAPE_BASE := 3.0
const LANDSCAPE_SWELL := 3.2
const LANDSCAPE_KNOLL := 0.7
const LANDSCAPE_RIPPLE := 0.12
const LANDSCAPE_MIN_ABOVE_WATER := 0.6

## Off in tests that only need the maths; the lane root keeps it on.
@export var auto_flush := true

var config: TerrainConfig
## What is built on this ground, as masks. Brought up to date when somebody asks.
var protection := ProtectionMap.new(self)
var _resolution: int = 0
var _heights := PackedFloat32Array()
var _splat: Image
var _splat_bytes := PackedByteArray()
var _image: Image
var _image_dirty := false
## RGB are sand, paving and trail weights. Alpha packs the planting mix and density.
var cover: Image
var _cover_texture: ImageTexture
var _cover_dirty := false
## True while every splat pixel is DEFAULT_SPLAT (P1.1 has no paint tool). The
## mesh builder then skips an image lookup per vertex; load_state() clears it
## because a saved splat may already be painted.
var _splat_uniform := true
var _chunks: Array[MeshInstance3D] = []
var _dirty_chunks: Dictionary = {}
var _revision := 0
var _material: ShaderMaterial
var _shadow_elapsed := 0.0
var _configured := false


func _ready() -> void:
	if not _configured:
		configure(config, true)
	if SaveService.get_provider(SAVE_ID) != self:
		SaveService.register_provider(SAVE_ID, self)


func _exit_tree() -> void:
	if SaveService.get_provider(SAVE_ID) == self:
		SaveService.unregister_provider(SAVE_ID)


func _process(delta: float) -> void:
	if _cover_dirty and _cover_texture != null:
		_cover_texture.update(cover)
		_cover_dirty = false
	if auto_flush and not _dirty_chunks.is_empty():
		flush_dirty()
	_shadow_elapsed += delta
	if _shadow_elapsed >= SHADOW_INTERVAL:
		_shadow_elapsed = 0.0
		_update_shadow_lod()


## Allocate a fresh flat world. Safe outside the tree so tests can build a canvas
## without rendering it; meshes are built here when requested.
func configure(p_config: TerrainConfig = null, build_meshes := true) -> void:
	config = (p_config if p_config != null else TerrainConfig.new()).validated()
	_resolution = config.resolution
	_heights.resize(_resolution * _resolution)
	_heights.fill(0.0)
	cover = Image.create_empty(_resolution, _resolution, false, Image.FORMAT_RGBA8)
	_cover_texture = null
	_material = null
	_cover_dirty = false
	_splat = Image.create_empty(_resolution, _resolution, false, Image.FORMAT_RGBA8)
	_splat.fill(DEFAULT_SPLAT)
	_splat_bytes = _splat.get_data()
	_splat_uniform = true
	_image = Image.create_empty(_resolution, _resolution, false, Image.FORMAT_RF)
	_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	_image_dirty = false
	_revision = 0
	_dirty_chunks.clear()
	_configured = true
	if build_meshes:
		_build_chunks()


## Replace the flat map with the starting landscape: gentle rolling ground that
## stays above the water line everywhere, so a fresh district never sits coplanar
## with the water plane (the two z-fight into a sawtooth of triangles).
##
## Three noise bands: broad swells (~150 m, ±LANDSCAPE_SWELL), knolls (~40 m) and
## a faint ripple (~10 m) that gives the lighting something to catch. Deterministic
## per seed. Not an edit: the revision stays put and nothing is pushed to undo.
func generate_landscape(seed_value: int = LANDSCAPE_SEED, build_meshes := true) -> void:
	if config == null or _resolution <= 1:
		return
	var swell := FastNoiseLite.new()
	swell.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	swell.seed = seed_value
	swell.frequency = 1.0 / 150.0
	swell.fractal_type = FastNoiseLite.FRACTAL_FBM
	swell.fractal_octaves = 3
	swell.fractal_gain = 0.42
	var knoll := FastNoiseLite.new()
	knoll.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	knoll.seed = seed_value + 101
	knoll.frequency = 1.0 / 40.0
	knoll.fractal_type = FastNoiseLite.FRACTAL_NONE
	var ripple := FastNoiseLite.new()
	ripple.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ripple.seed = seed_value + 202
	ripple.frequency = 1.0 / 10.0
	ripple.fractal_type = FastNoiseLite.FRACTAL_NONE

	var floor_height := config.water_level + LANDSCAPE_MIN_ABOVE_WATER
	var spacing := get_pixel_spacing()
	var half := config.district_size * 0.5
	var index := 0
	for pz in _resolution:
		var z := -half + float(pz) * spacing
		for px in _resolution:
			var x := -half + float(px) * spacing
			var height := LANDSCAPE_BASE \
				+ swell.get_noise_2d(x, z) * LANDSCAPE_SWELL \
				+ knoll.get_noise_2d(x, z) * LANDSCAPE_KNOLL \
				+ ripple.get_noise_2d(x, z) * LANDSCAPE_RIPPLE
			# Soft floor: valleys flatten out toward the floor instead of clipping.
			# (softplus: continuous, ≈ height a metre above the floor, ≥ floor always).
			height = floor_height + log(1.0 + exp(2.0 * (height - floor_height))) * 0.5
			_heights[index] = clampf(height, config.min_height, config.max_height)
			index += 1
	_image_dirty = true
	_sync_image()
	_dirty_chunks.clear()
	if build_meshes:
		_build_chunks()


# --- height sampling --------------------------------------------------------


## Bilinear height at a world XZ. Outside the district it clamps to the edge.
func get_height_at(x: float, z: float) -> float:
	if _resolution <= 1:
		return 0.0
	var pixel := world_to_pixel(x, z)
	var last := float(_resolution - 1)
	pixel.x = clampf(pixel.x, 0.0, last)
	pixel.y = clampf(pixel.y, 0.0, last)
	var x0 := int(pixel.x)
	var z0 := int(pixel.y)
	var x1 := mini(x0 + 1, _resolution - 1)
	var z1 := mini(z0 + 1, _resolution - 1)
	var fx := pixel.x - float(x0)
	var fz := pixel.y - float(z0)
	var row0 := z0 * _resolution
	var row1 := z1 * _resolution
	var top := lerpf(_heights[row0 + x0], _heights[row0 + x1], fx)
	var bottom := lerpf(_heights[row1 + x0], _heights[row1 + x1], fx)
	return lerpf(top, bottom, fz)


## Central differences over one pixel: normal = (-dh/dx, 1, -dh/dz).
func get_normal_at(x: float, z: float) -> Vector3:
	var step := get_pixel_spacing()
	var left := get_height_at(x - step, z)
	var right := get_height_at(x + step, z)
	var back := get_height_at(x, z - step)
	var front := get_height_at(x, z + step)
	var normal := Vector3(left - right, 2.0 * step, back - front)
	if normal.length_squared() <= 0.0000001:
		return Vector3.UP
	return normal.normalized()


func set_height_at(x: float, z: float, height: float) -> void:
	if _resolution <= 0:
		return
	var pixel := world_to_pixel(x, z)
	var px := clampi(int(round(pixel.x)), 0, _resolution - 1)
	var pz := clampi(int(round(pixel.y)), 0, _resolution - 1)
	var value := clampf(height, config.min_height, config.max_height)
	var index := pz * _resolution + px
	if _heights[index] == value:
		return
	_heights[index] = value
	_mark_edited(Rect2i(px, pz, 1, 1))


## min / max / mean over the pixels inside a world rect (inclusive).
func get_span_height(rect: Rect2) -> Dictionary:
	var empty := {"min": 0.0, "max": 0.0, "mean": 0.0}
	if _resolution <= 1:
		return empty
	var a := world_to_pixel(rect.position.x, rect.position.y)
	var b := world_to_pixel(rect.end.x, rect.end.y)
	var last := _resolution - 1
	var x0 := clampi(int(floor(minf(a.x, b.x))), 0, last)
	var x1 := clampi(int(ceil(maxf(a.x, b.x))), 0, last)
	var z0 := clampi(int(floor(minf(a.y, b.y))), 0, last)
	var z1 := clampi(int(ceil(maxf(a.y, b.y))), 0, last)
	if x1 < x0 or z1 < z0:
		return empty

	var minimum := INF
	var maximum := -INF
	var total := 0.0
	var count := 0
	for z in range(z0, z1 + 1):
		var row := z * _resolution
		for x in range(x0, x1 + 1):
			var height := _heights[row + x]
			minimum = minf(minimum, height)
			maximum = maxf(maximum, height)
			total += height
			count += 1
	if count == 0:
		return empty
	return {"min": minimum, "max": maximum, "mean": total / float(count)}


## Row-major samples starting at rect.position, inclusive of both far edges
## (the contract's sample_height_grid layout: 4 × 4 at 1 m -> 5 × 5).
func sample_grid(rect: Rect2, step: float) -> PackedFloat32Array:
	if step <= 0.0:
		push_error("TerrainCanvas.sample_grid(): step must be > 0.")
		return PackedFloat32Array()
	var columns := int(floor(maxf(rect.size.x, 0.0) / step)) + 1
	var rows := int(floor(maxf(rect.size.y, 0.0) / step)) + 1
	var samples := PackedFloat32Array()
	samples.resize(columns * rows)
	for row in rows:
		for column in columns:
			var point := rect.position + Vector2(float(column), float(row)) * step
			samples[row * columns + column] = get_height_at(point.x, point.y)
	return samples


# --- region IO (undo + save snapshots) --------------------------------------


## Byte-exact float32 snapshot of a pixel rect. The rect must already be inside
## the map; undo captures exactly what get_pixel_rect() returned.
func get_region_bytes(pixel_rect: Rect2i) -> PackedByteArray:
	var area := _clamp_pixel_rect(pixel_rect)
	if area.size != pixel_rect.size or area.position != pixel_rect.position:
		push_error("TerrainCanvas.get_region_bytes(): rect outside the map.")
		return PackedByteArray()
	_sync_image()
	return _image.get_region(area).get_data()


## Restore a byte-exact snapshot (undo/redo). Re-derives the float cache from the
## image so a later snapshot reads identical bytes.
func set_region_bytes(pixel_rect: Rect2i, bytes: PackedByteArray) -> void:
	var area := _clamp_pixel_rect(pixel_rect)
	if area.size != pixel_rect.size or area.position != pixel_rect.position:
		push_error("TerrainCanvas.set_region_bytes(): rect outside the map.")
		return
	var expected := area.size.x * area.size.y * 4
	if bytes.size() != expected:
		push_error("TerrainCanvas.set_region_bytes(): %d bytes, expected %d." % [bytes.size(), expected])
		return
	var region := Image.create_from_data(area.size.x, area.size.y, false, Image.FORMAT_RF, bytes)
	if region == null or region.is_empty():
		push_error("TerrainCanvas.set_region_bytes(): region image is empty.")
		return
	_sync_image()
	_image.blit_rect(region, Rect2i(Vector2i.ZERO, area.size), area.position)
	_heights = _image.get_data().to_float32_array()
	_image_dirty = false
	_mark_edited(area)


## Float region for the brush's hot loop. Row-major, row 0 at the rect's top row.
func get_height_region(pixel_rect: Rect2i) -> PackedFloat32Array:
	var area := _clamp_pixel_rect(pixel_rect)
	if area.size != pixel_rect.size or area.position != pixel_rect.position:
		push_error("TerrainCanvas.get_height_region(): rect outside the map.")
		return PackedFloat32Array()
	var values := PackedFloat32Array()
	values.resize(area.size.x * area.size.y)
	for row in area.size.y:
		var source := (area.position.y + row) * _resolution + area.position.x
		var target := row * area.size.x
		for column in area.size.x:
			values[target + column] = _heights[source + column]
	return values


## Write a float region back. Values are clamped to the height range; a write that
## changes nothing does not bump the revision.
func set_height_region(pixel_rect: Rect2i, values: PackedFloat32Array) -> void:
	var area := _clamp_pixel_rect(pixel_rect)
	if area.size != pixel_rect.size or area.position != pixel_rect.position:
		push_error("TerrainCanvas.set_height_region(): rect outside the map.")
		return
	if values.size() < area.size.x * area.size.y:
		push_error("TerrainCanvas.set_height_region(): %d values, expected %d." % [values.size(), area.size.x * area.size.y])
		return

	var minimum := config.min_height
	var maximum := config.max_height
	var changed := false
	for row in area.size.y:
		var target := (area.position.y + row) * _resolution + area.position.x
		var source := row * area.size.x
		for column in area.size.x:
			var height := clampf(values[source + column], minimum, maximum)
			if _heights[target + column] != height:
				_heights[target + column] = height
				changed = true
	if not changed:
		return
	_image_dirty = true
	_mark_edited(area)


## Full heightmap bytes (tests, save files). Syncs the image mirror first.
func get_height_bytes() -> PackedByteArray:
	_sync_image()
	return _image.get_data()


## Nearest splat pixel as RGBA weights used by the surface shader.
func get_splat_at(x: float, z: float) -> Color:
	if _splat_bytes.is_empty():
		return DEFAULT_SPLAT
	var pixel := world_to_pixel(x, z)
	var px := clampi(int(round(pixel.x)), 0, _resolution - 1)
	var pz := clampi(int(round(pixel.y)), 0, _resolution - 1)
	var offset := (pz * _resolution + px) * 4
	return Color(
		float(_splat_bytes[offset]) / 255.0,
		float(_splat_bytes[offset + 1]) / 255.0,
		float(_splat_bytes[offset + 2]) / 255.0,
		float(_splat_bytes[offset + 3]) / 255.0
	)


## The uniform-splat fast path for the mesh builder (skills/02 §7 rebuild budget).
## Any future splat writer must set _splat_uniform to false.
func is_splat_uniform() -> bool:
	return _splat_uniform


# --- chunk bookkeeping ------------------------------------------------------


func mark_rect_dirty(rect: Rect2) -> void:
	if config == null or config.chunk_count <= 0:
		return
	var chunk_size := get_chunk_size()
	if chunk_size <= 0.0:
		return
	var last := config.chunk_count - 1
	var x0 := clampi(int(floor((rect.position.x + config.district_size * 0.5) / chunk_size)), 0, last)
	var x1 := clampi(int(floor((rect.end.x + config.district_size * 0.5) / chunk_size)), 0, last)
	var z0 := clampi(int(floor((rect.position.y + config.district_size * 0.5) / chunk_size)), 0, last)
	var z1 := clampi(int(floor((rect.end.y + config.district_size * 0.5) / chunk_size)), 0, last)
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			_dirty_chunks[Vector2i(x, z)] = true


## Rebuild at most FLUSH_CHUNKS_PER_FRAME dirty chunks. Returns how many it built.
func flush_dirty() -> int:
	if config == null or _dirty_chunks.is_empty():
		return 0
	var keys := _dirty_chunks.keys()
	keys.sort()
	var flushed := 0
	for raw_key in keys:
		if flushed >= TerrainConfig.FLUSH_CHUNKS_PER_FRAME:
			break
		var key: Vector2i = raw_key
		_dirty_chunks.erase(key)
		var chunk := get_chunk_node(key.x, key.y)
		if chunk == null:
			continue
		chunk.mesh = TerrainMeshBuilder.build_chunk(self, key.x, key.y)
		flushed += 1
	return flushed


## Rebuild every chunk now (load, first build, tests).
func flush_all() -> void:
	if config == null:
		return
	for z in config.chunk_count:
		for x in config.chunk_count:
			var chunk := get_chunk_node(x, z)
			if chunk != null:
				chunk.mesh = TerrainMeshBuilder.build_chunk(self, x, z)
	_dirty_chunks.clear()


func has_dirty_chunks() -> bool:
	return not _dirty_chunks.is_empty()


func get_dirty_count() -> int:
	return _dirty_chunks.size()


func get_chunk_node(chunk_x: int, chunk_z: int) -> MeshInstance3D:
	var count := config.chunk_count if config != null else 0
	if chunk_x < 0 or chunk_z < 0 or chunk_x >= count or chunk_z >= count:
		return null
	var index := chunk_z * count + chunk_x
	if index < 0 or index >= _chunks.size():
		return null
	var chunk := _chunks[index]
	return chunk if is_instance_valid(chunk) else null


# --- geometry helpers -------------------------------------------------------

func world_to_pixel(x: float, z: float) -> Vector2:
	var last := float(maxi(1, _resolution - 1))
	return Vector2((x + config.district_size * 0.5) / config.district_size * last,
		(z + config.district_size * 0.5) / config.district_size * last)


func pixel_to_world(px: float, pz: float) -> Vector2:
	var spacing := get_pixel_spacing()
	return Vector2(
		-config.district_size * 0.5 + px * spacing,
		-config.district_size * 0.5 + pz * spacing
	)


## World rect covered by a pixel rect, expanded by half a pixel on every side.
func get_pixel_world_rect(pixel_rect: Rect2i) -> Rect2:
	var spacing := get_pixel_spacing()
	var top_left := pixel_to_world(
		float(pixel_rect.position.x),
		float(pixel_rect.position.y)
	) - Vector2(spacing, spacing) * 0.5
	return Rect2(top_left, Vector2(float(pixel_rect.size.x), float(pixel_rect.size.y)) * spacing)


func get_chunk_origin(chunk_x: int, chunk_z: int) -> Vector2:
	var chunk_size := get_chunk_size()
	return Vector2(
		-config.district_size * 0.5 + float(chunk_x) * chunk_size,
		-config.district_size * 0.5 + float(chunk_z) * chunk_size
	)


# --- accessors --------------------------------------------------------------

func get_revision() -> int:
	return _revision


func get_resolution() -> int:
	return _resolution


func get_pixel_spacing() -> float:
	return config.get_pixel_spacing() if config != null else 1.0


func get_quad_spacing() -> float:
	return config.get_quad_spacing() if config != null else 1.0


func get_chunk_quads() -> int:
	return config.get_chunk_quads() if config != null else 0


func get_chunk_size() -> float:
	return config.get_chunk_size() if config != null else TerrainConfig.DISTRICT_SIZE


func get_min_height() -> float:
	return config.min_height if config != null else TerrainConfig.MIN_HEIGHT


func get_max_height() -> float:
	return config.max_height if config != null else TerrainConfig.MAX_HEIGHT


func get_water_level() -> float:
	return config.water_level if config != null else TerrainConfig.WATER_LEVEL


func get_surface_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SURFACE_SHADER
		_cover_texture = ImageTexture.create_from_image(cover)
		_material.set_shader_parameter(&"cover_map", _cover_texture)
		_material.set_shader_parameter(&"map_width", config.district_size)
		var colors := biome_colors(GridManager.biome)
		for parameter: StringName in colors:
			_material.set_shader_parameter(parameter, colors[parameter])
		var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
		if environment != null:
			environment.bind(_material)
	return _material


## The grass colours of a biome, by shader parameter (shaders/ground_tint.gdshaderinc). The
## plants and the builder's lawn use the same three. Empty means the shader's own defaults.
static func biome_colors(biome: String) -> Dictionary:
	var hex: Array[String] = []
	match biome:
		"prairie":
			hex = ["b09c60", "c7ae73", "858a48"]
		"highlands":
			hex = ["426d5b", "758664", "295645"]
		_:
			return {}
	return {&"grass_color": Color(hex[0]), &"dry_grass_color": Color(hex[1]), &"lush_grass_color": Color(hex[2])}


func paint_changed(area: Rect2i) -> void:
	_cover_dirty = true
	cover_changed.emit(get_pixel_world_rect(area))


func restore_cover(area: Rect2i, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var patch := Image.create_from_data(area.size.x, area.size.y, false, Image.FORMAT_RGBA8, bytes)
	cover.blit_rect(patch, Rect2i(Vector2i.ZERO, area.size), area.position)
	paint_changed(area)


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	_sync_image()
	return {
		"district": GridManager.district_settings(),
		"resolution": _resolution,
		"mesh_grid": config.mesh_grid if config != null else 0,
		"chunk_count": config.chunk_count if config != null else 0,
		"heightmap": _image.get_data(),
		"landscape_cover": cover.get_data(),
		"splat": _splat.get_data() if _splat != null else PackedByteArray(),
		"revision": _revision,
	}


func load_state(state: Dictionary) -> Error:
	var resolution := int(state.get("resolution", 0))
	var raw_heightmap: Variant = state.get("heightmap", PackedByteArray())
	if resolution < 8 or not (raw_heightmap is PackedByteArray):
		return ERR_INVALID_DATA
	var heightmap: PackedByteArray = raw_heightmap
	if heightmap.size() != resolution * resolution * 4:
		return ERR_INVALID_DATA

	var loaded := TerrainConfig.new()
	if is_inside_tree() and TerrainService.get_canvas() == self:
		var settings: Variant = state.get("district", {})
		GridManager.configure_district(settings if settings is Dictionary else {})
		_material = null
	loaded.district_size = GridManager.district_size
	loaded.resolution = resolution
	loaded.mesh_grid = int(state.get("mesh_grid", 256))
	loaded.chunk_count = int(state.get("chunk_count", 8))
	configure(loaded, false)
	var paint: Variant = state.get("landscape_cover")
	if paint is PackedByteArray and paint.size() == resolution * resolution * 4:
		cover.set_data(resolution, resolution, false, Image.FORMAT_RGBA8, paint)

	_image.set_data(_resolution, _resolution, false, Image.FORMAT_RF, heightmap)
	_heights = _image.get_data().to_float32_array()
	_image_dirty = false

	var raw_splat: Variant = state.get("splat", PackedByteArray())
	if raw_splat is PackedByteArray:
		var splat: PackedByteArray = raw_splat
		if splat.size() == resolution * resolution * 4:
			var image := Image.create_from_data(resolution, resolution, false, Image.FORMAT_RGBA8, splat)
			if image != null and not image.is_empty():
				_splat = image
				_splat_bytes = _splat.get_data()
				_splat_uniform = false

	_revision = maxi(1, int(state.get("revision", 0)))
	_build_chunks()
	cover_changed.emit(GridManager.get_bounds())
	heights_changed.emit(GridManager.get_bounds())
	return OK


# --- internals --------------------------------------------------------------


func _build_chunks() -> void:
	for chunk in _chunks:
		if is_instance_valid(chunk):
			remove_child(chunk)
			chunk.queue_free()
	_chunks.clear()
	_dirty_chunks.clear()
	if config == null:
		return

	var count := config.chunk_count
	var chunk_size := get_chunk_size()
	for chunk_z in count:
		for chunk_x in count:
			var chunk := MeshInstance3D.new()
			chunk.name = "Chunk_%d_%d" % [chunk_x, chunk_z]
			chunk.position = Vector3(
				-config.district_size * 0.5 + float(chunk_x) * chunk_size,
				0.0,
				-config.district_size * 0.5 + float(chunk_z) * chunk_size
			)
			chunk.material_override = get_surface_material()
			chunk.mesh = TerrainMeshBuilder.build_chunk(self, chunk_x, chunk_z)
			chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			chunk.visibility_range_end = VISIBILITY_END
			add_child(chunk)
			_chunks.append(chunk)


func _mark_edited(area: Rect2i) -> void:
	_image_dirty = true
	_revision += 1
	var world_rect := get_pixel_world_rect(area)
	mark_rect_dirty(world_rect)
	heights_changed.emit(world_rect)


func _sync_image() -> void:
	if not _image_dirty or _heights.is_empty():
		return
	_image.set_data(_resolution, _resolution, false, Image.FORMAT_RF, _heights.to_byte_array())
	_image_dirty = false


func _clamp_pixel_rect(rect: Rect2i) -> Rect2i:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return Rect2i()
	var last := _resolution - 1
	var x0 := clampi(rect.position.x, 0, last)
	var y0 := clampi(rect.position.y, 0, last)
	var x1 := clampi(rect.position.x + rect.size.x - 1, 0, last)
	var y1 := clampi(rect.position.y + rect.size.y - 1, 0, last)
	return Rect2i(x0, y0, maxi(0, x1 - x0 + 1), maxi(0, y1 - y0 + 1))


func _update_shadow_lod() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return
	var eye := camera.global_position
	for chunk in _chunks:
		if not is_instance_valid(chunk):
			continue
		var distance := eye.distance_to(chunk.global_position)
		chunk.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if distance <= SHADOW_DISTANCE
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
