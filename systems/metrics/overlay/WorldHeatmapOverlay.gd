class_name WorldHeatmapOverlay
extends MeshInstance3D
## F3: the world-space half of `OverlayService`. The legend chip is a 14 px swatch;
## this node paints the same heatmap over the terrain, so a toggle is visible on the
## district itself.
##
## It knows no metric and no lane: the source is whatever provider the active id
## resolves to, and the colour comes from that provider's own `get_heatmap()` image —
## the very texture the legend shows — so a ramp change reaches the world without an
## edit here. Lane V's traffic overlay uses the same layer, which is why there is one
## renderer instead of one per lane.
##
## Geometry: one ArrayMesh, one terrain-following quad per cell that the provider left
## visible (100 x 100 cells of 4 m). Every quad carries the UV of its own cell centre,
## and `world_heatmap.gdshader` reads one texel per quad, so a cell is one flat colour
## with no bleed at a shared edge. A cell the provider left transparent (traffic's
## empty ground) emits no quad at all: a network overlay stays a network.
##
## Cost: zero with no heatmap overlay — no mesh, `_process` off. While one is active the
## node polls at POLL_SECONDS (the HUD's rate). A data refresh is a shader-uniform swap;
## the geometry is rebuilt only when the drawn-cell mask, the cell lattice or the
## terrain revision moves.

## The HUD polls at the same 2 Hz (`OverlayCatalog.POLL_SECONDS`); systems never import
## ui/, so the rate is repeated here as a documented constant.
const POLL_SECONDS := 0.5
## Glued to the ground like the zoning fill. The layer does NOT try to clear road
## furniture by height: a road ribbon can stand 1.5 m above rolling terrain mid-span,
## and a taller layer looks like a floating sheet. The shader's depth tolerance covers
## the ground and the road, and still lets a building or a tree hide the layer.
const HEIGHT_OFFSET := 0.12
## Semi-transparent: the district must stay readable through the field.
const HEATMAP_ALPHA := 0.45
## A provider's transparent cell means "no data here" (traffic off the network), not
## "draw black with zero alpha".
const ALPHA_CUTOFF := 0.02
## Metric and traffic overlays are the info group the legend speaks for. `grids` is a
## 2D canvas layer and stays out of the world heatmap.
const GROUP_INFO := &"info"
const SHADER_PATH := "res://systems/metrics/overlay/world_heatmap.gdshader"
## One district build should stay under a frame; warn, never fail (skills/08 §7).
## The same ceiling MobilityRoot allows a full road rebuild. Measured here: 11.7-12.5 ms
## on the first build of a run (it samples 10,201 terrain heights), 2.8-3.0 ms with the
## heights cached. It is built only when an overlay is switched on, a road changes the
## mask, or the terrain moves — never on a data refresh.
const BUILD_BUDGET_USEC := 16_000

## Tests inject a height sampler; production leaves it empty and TerrainService answers.
var height_source: Callable = Callable()

var _active_id: StringName = &""
var _texture: Texture2D = null
var _image: Image = null
var _terrain_revision := -1
var _countdown := 0.0
var _build_count := 0
var _apply_count := 0
var _last_build_usec := 0
var _material: ShaderMaterial = null
var _cells_x := 0
var _cells_y := 0
## One entry per cell: the cell's first vertex index, or -1 when it has no quad.
var _cell_start := PackedInt32Array()
## Lattice + bounds + terrain revision + drawn mask, so an unchanged layer is reused.
var _geometry_key := ""
var _height_grid := PackedFloat32Array()
var _height_key := ""


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_material = ShaderMaterial.new()
	var shader := load(SHADER_PATH) as Shader
	if shader == null:
		push_error("WorldHeatmapOverlay: %s missing or not a shader." % SHADER_PATH)
	_material.shader = shader
	_material.set_shader_parameter("heatmap_opacity", HEATMAP_ALPHA)
	_material.render_priority = 1
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	poll_once()


func _exit_tree() -> void:
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)
	mesh = null


func _process(delta: float) -> void:
	_countdown -= delta
	if _countdown > 0.0:
		return
	_countdown = POLL_SECONDS
	poll_once()


# --- public surface ---------------------------------------------------------

## The overlay id whose heatmap is on screen, or &"" when the layer is off.
func get_active_id() -> StringName:
	return _active_id


## Number of cells in the active field (0 when nothing is drawn).
func get_cell_count() -> int:
	return _cells_x * _cells_y


## Geometry builds (mask, lattice or terrain changed) and uniform swaps (data only).
func get_build_count() -> int:
	return _build_count


func get_apply_count() -> int:
	return _apply_count


func get_last_build_usec() -> int:
	return _last_build_usec


## The provider texture the shader samples: the same image the legend chip shows.
func get_heatmap_texture() -> Texture2D:
	return _texture


## True when the provider gave this cell a colour, so it has a quad and the shader
## paints it. False for a transparent cell such as traffic's empty ground.
func is_cell_drawn(cell_x: int, cell_y: int) -> bool:
	return get_cell_vertex_index(cell_x, cell_y) >= 0


## The first vertex index of a cell's quad, or -1. A test reads the position straight
## out of `mesh.surface_get_arrays(0)`, so the assertion covers the geometry that is
## actually submitted, not a shadow copy.
func get_cell_vertex_index(cell_x: int, cell_y: int) -> int:
	if cell_x < 0 or cell_y < 0 or cell_x >= _cells_x or cell_y >= _cells_y:
		return -1
	if _cell_start.is_empty():
		return -1
	return _cell_start[cell_y * _cells_x + cell_x]


## The cell colour the shader reads: the provider's texel at the layer's alpha. A test
## seam: production only ever sets the texture uniform.
func get_cell_colour(cell_x: int, cell_y: int) -> Color:
	if _image == null or _image.is_empty():
		return Color(0.0, 0.0, 0.0, 0.0)
	if cell_x < 0 or cell_y < 0 or cell_x >= _image.get_width() or cell_y >= _image.get_height():
		return Color(0.0, 0.0, 0.0, 0.0)
	var pixel := _image.get_pixel(cell_x, cell_y)
	return Color(pixel.r, pixel.g, pixel.b, pixel.a * HEATMAP_ALPHA)


## Drop the layer and stop polling. Called when the last heatmap overlay is switched off.
func clear() -> void:
	_active_id = &""
	_countdown = 0.0
	_clear_mesh()
	set_process(false)


## One poll: resolve the active heatmap provider and apply its data. Public so a test
## (or a scripted acceptance) can force the tick the timer would have run.
func poll_once() -> void:
	var id := _resolve_active_id()
	if id == &"":
		clear()
		return
	set_process(true)
	_countdown = POLL_SECONDS
	var texture := OverlayService.get_heatmap(id)
	if texture == null:
		# The overlay is on but the provider has no data yet. Keep polling: a road or a
		# first recompute can arrive without another overlay_toggled.
		_active_id = id
		_clear_mesh()
		return
	if (
		id == _active_id and texture == _texture and mesh != null
		and _terrain_revision == TerrainService.get_revision()
	):
		return
	_apply(id, texture)


# --- selection --------------------------------------------------------------

## The id this layer should draw. Info-group overlays win, since the legend names
## them; a provider that draws itself (`draw_overlay`) needs no raster layer.
func _resolve_active_id() -> StringName:
	var fallback := &""
	for id in OverlayService.get_active():
		var provider := OverlayService.get_provider(id)
		if provider == null:
			continue
		if provider.has_method("draw_overlay"):
			continue
		if OverlayService.get_group(id) == GROUP_INFO:
			return id
		if fallback == &"":
			fallback = id
	return fallback


func _on_overlay_toggled(_id: StringName, _enabled: bool) -> void:
	# Exactly what the player did: no wait for the next poll.
	_countdown = POLL_SECONDS
	poll_once()


# --- apply ------------------------------------------------------------------

func _apply(id: StringName, texture: Texture2D) -> void:
	var image := texture.get_image()
	if image == null or image.is_empty():
		_active_id = id
		_clear_mesh()
		return
	var cells_x := image.get_width()
	var cells_y := image.get_height()
	var bounds := GridManager.get_bounds()
	if cells_x <= 0 or cells_y <= 0 or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		_active_id = id
		_clear_mesh()
		return
	var data := image.get_data()
	if data.size() < cells_x * cells_y * 4:
		_active_id = id
		_clear_mesh()
		return

	var mask := _mask_of(data, cells_x, cells_y)
	var drawn := int(mask["drawn"])
	var key := "%d:%d:%.3f:%.3f:%.3f:%.3f:%d:%d:%d" % [
		cells_x, cells_y, bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y,
		TerrainService.get_revision(), int(mask["signature"]),
		1 if height_source.is_valid() else 0,
	]
	if mesh == null or key != _geometry_key:
		_build_geometry(bounds, cells_x, cells_y, data, drawn)
		_geometry_key = key
	_material.set_shader_parameter("heatmap", texture)
	_texture = texture
	_image = image
	_active_id = id
	_terrain_revision = TerrainService.get_revision()
	visible = drawn > 0
	_apply_count += 1


## Which cells the provider left visible, and a fingerprint of that mask: a traffic
## rebuild with the same roads must reuse the quads and only swap the texture.
func _mask_of(data: PackedByteArray, cells_x: int, cells_y: int) -> Dictionary:
	var cutoff_byte := int(round(ALPHA_CUTOFF * 255.0))
	var drawn := 0
	var signature := 0
	for cell in cells_x * cells_y:
		if data[cell * 4 + 3] < cutoff_byte:
			continue
		drawn += 1
		signature = ((signature * 33) ^ cell) & 0x7FFFFFFF
	return {"drawn": drawn, "signature": signature}


# --- mesh build -------------------------------------------------------------

func _build_geometry(bounds: Rect2, cells_x: int, cells_y: int, data: PackedByteArray, drawn: int) -> void:
	var started := Time.get_ticks_usec()
	var heights := _heights_for(bounds, cells_x, cells_y)
	var columns := cells_x + 1
	var cell_w := bounds.size.x / float(cells_x)
	var cell_h := bounds.size.y / float(cells_y)
	var origin_x := bounds.position.x
	var origin_z := bounds.position.y
	var cutoff_byte := int(round(ALPHA_CUTOFF * 255.0))

	# Allocated once: growing packed arrays with append() was the bulk of a 10 ms build.
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.resize(drawn * 4)
	uvs.resize(drawn * 4)
	indices.resize(drawn * 6)
	var starts := PackedInt32Array()
	starts.resize(cells_x * cells_y)
	starts.fill(-1)
	var vertex_cursor := 0
	var index_cursor := 0

	for cell_y in cells_y:
		var z0 := origin_z + float(cell_y) * cell_h
		var z1 := z0 + cell_h
		var row := cell_y * columns
		var next_row := row + columns
		var uv_y := (float(cell_y) + 0.5) / float(cells_y)
		for cell_x in cells_x:
			var cell := cell_y * cells_x + cell_x
			if data[cell * 4 + 3] < cutoff_byte:
				continue
			var x0 := origin_x + float(cell_x) * cell_w
			var x1 := x0 + cell_w
			vertices[vertex_cursor] = Vector3(x0, heights[row + cell_x] + HEIGHT_OFFSET, z0)
			vertices[vertex_cursor + 1] = Vector3(x1, heights[row + cell_x + 1] + HEIGHT_OFFSET, z0)
			vertices[vertex_cursor + 2] = Vector3(x1, heights[next_row + cell_x + 1] + HEIGHT_OFFSET, z1)
			vertices[vertex_cursor + 3] = Vector3(x0, heights[next_row + cell_x] + HEIGHT_OFFSET, z1)
			# One UV for the whole quad, at the cell centre: filter_nearest can only
			# return this cell's texel, whatever happens at a shared edge.
			var uv := Vector2((float(cell_x) + 0.5) / float(cells_x), uv_y)
			uvs[vertex_cursor] = uv
			uvs[vertex_cursor + 1] = uv
			uvs[vertex_cursor + 2] = uv
			uvs[vertex_cursor + 3] = uv
			# Plan-CCW, so the front face looks up (Geom2D §2).
			indices[index_cursor] = vertex_cursor
			indices[index_cursor + 1] = vertex_cursor + 1
			indices[index_cursor + 2] = vertex_cursor + 2
			indices[index_cursor + 3] = vertex_cursor
			indices[index_cursor + 4] = vertex_cursor + 2
			indices[index_cursor + 5] = vertex_cursor + 3
			starts[cell] = vertex_cursor
			vertex_cursor += 4
			index_cursor += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	# The winding is fixed by construction; check one triangle and pay for the full
	# sweep only if a future edit flips it (20,000 triangles would cost the build).
	if drawn > 0 and not Geom2D.faces_up(vertices[0], vertices[1], vertices[2]):
		Geom2D.ensure_upward(arrays, indices)
	var built := ArrayMesh.new()
	if drawn > 0:
		built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		built.surface_set_material(0, _material)

	mesh = built
	_cell_start = starts
	_cells_x = cells_x
	_cells_y = cells_y
	_build_count += 1
	_last_build_usec = Time.get_ticks_usec() - started
	if _last_build_usec > BUILD_BUDGET_USEC:
		push_warning(
			"PERF world heatmap: %d us > %d us budget (%dx%d cells, %d drawn)"
			% [_last_build_usec, BUILD_BUDGET_USEC, cells_x, cells_y, drawn]
		)


func _clear_mesh() -> void:
	mesh = null
	visible = false
	_texture = null
	_image = null
	_cell_start = PackedInt32Array()
	_cells_x = 0
	_cells_y = 0
	_geometry_key = ""
	if _material != null:
		_material.set_shader_parameter("heatmap", null)


## Corner heights for the whole district, cached until the terrain revision or the
## cell lattice changes: switching noise -> land value reuses 10,201 samples.
func _heights_for(bounds: Rect2, cells_x: int, cells_y: int) -> PackedFloat32Array:
	var columns := cells_x + 1
	var expected := columns * (cells_y + 1)
	var key := "%d:%d:%.3f:%.3f:%.3f:%.3f:%d:%d" % [
		cells_x, cells_y, bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y,
		TerrainService.get_revision(), 1 if height_source.is_valid() else 0,
	]
	if key == _height_key and _height_grid.size() == expected:
		return _height_grid
	var cell_w := bounds.size.x / float(cells_x)
	var cell_h := bounds.size.y / float(cells_y)
	_height_grid.resize(expected)
	for row in cells_y + 1:
		var z := bounds.position.y + float(row) * cell_h
		for column in columns:
			var x := bounds.position.x + float(column) * cell_w
			_height_grid[row * columns + column] = _ground(Vector2(x, z))
	_height_key = key
	return _height_grid


func _ground(point: Vector2) -> float:
	if height_source.is_valid():
		return float(height_source.call(point))
	return TerrainService.get_height_at(point.x, point.y)
