class_name ZoneOverlayMesh
extends MeshInstance3D
## One ArrayMesh for every parcel, terrain + 0.06 m (skills/04 §5).
##   surface 0: zone fills, per-vertex COLOR, zone_fill.gdshader
##   surface 1: PRIMITIVE_LINES outlines (selected gold, hovered white)
## The tool preview is a separate tiny child MeshInstance3D, so a drag re-emits four
## line vertices instead of every lot's triangles. Never one node per parcel.
## Parcel changes are debounced 150 ms; hover and selection rebuild at once so the
## highlight stays live. A null registry draws nothing and logs nothing.
##
## The ground is not a plane: a fill that interpolates four corner heights cuts under
## a slope and disappears, and a single straight edge buried the selected outline the
## day the terrain became rolling. Every cached triangle is therefore subdivided until
## its edges are under FILL_STEP metres and every generated vertex samples
## TerrainService, and each outline edge is stepped the same way. The resulting
## geometry (with both alpha variants) is cached per parcel, so a hover rebuild is a
## copy, not ten thousand height samples. A terrain edit invalidates the lots its rect
## touches: the cache holds sampled heights, and a sculpted hill must move the fill.

const HEIGHT_OFFSET := 0.06
const OUTLINE_OFFSET := 0.02
const BASE_ALPHA := 0.16
const HIGHLIGHT_ALPHA := 0.42
## CP2.4: planner-committed community lots are the blueprint layer, so they read as
## a fainter wash inside a fine hairline instead of competing with ordinary zoning.
## The line primitive is 1 px in Godot 4 either way; "finer" is the dimmer colour.
const COMMUNITY_ALPHA := 0.09
const COMMUNITY_OUTLINE := Color(0.85, 0.92, 1.0, 0.20)
const REBUILD_DEBOUNCE_SEC := 0.15
## Fill edges are split until they are at most this long, and the sub-triangles keep
## halving down to MAX_FILL_DEPTH so a hill inside one lot cannot poke through.
const FILL_STEP := 8.0
const MAX_FILL_DEPTH := 3
## Outline segments are stepped at this length, so the hairline follows a slope
## instead of chording across it.
const OUTLINE_STEP := 4.0
const SHADER_PATH := "res://systems/zoning/zone_fill.gdshader"

## UX3.2: zone tints follow `GameSettings.palette_colors()` for the active
## `access/palette` (PLAN §3.3). The live settings node is read duck-typed from the scene
## tree and `EventBus.setting_changed` pushes every change, so this system never imports
## ui/ (skills/01 §1). Order mirrors `ZoneParcel.Zone`: res, com, civic, industrial, park.
const PALETTE_SETTING := &"access/palette"
const DEFAULT_PALETTE := &"standard"
const PALETTE_ZONE_KEYS: Array[StringName] = [
	&"residential", &"commercial", &"civic", &"", &"park",
]
## The frozen palette key set has no colour for industrial, so that one zone keeps its
## standard tint under every palette (UX2.4 note O3; reported as an open gap).
const INDUSTRIAL_COLOR := Color("d8a13a")
## Used only when no live GameSettings node exists (bare headless tests, early boot).
## The standard literals match `GameSettings.PALETTE_STANDARD`.
const FALLBACK_STANDARD := {
	&"residential": Color("a9c6e8"),
	&"commercial": Color("e8d3a0"),
	&"civic": Color("c9d4e0"),
	&"park": Color("b7dcb9"),
}
const OUTLINE_SELECTED := Color("f2c14e")
const OUTLINE_HOVER := Color(1.0, 1.0, 1.0, 0.55)
const PREVIEW_VALID := Color("3d72c4")
const PREVIEW_INVALID := Color("d1495b")
## OverlayService identity (contract §5c). ParcelRoot registers this mesh under
## these constants, so the Data picker, the legend and the UtilityBar toggles drive
## the fills instead of showing an empty, inert overlay surface.
const OVERLAY_ID := &"zoning"
const OVERLAY_GROUP := &"info"
const OVERLAY_LABEL := "Zoning"
## The shader's switch for clearing resting lots close to the ground, and how long it eases.
const NEAR_FADE := "shader_parameter/near_fade"
const NEAR_FADE_SECONDS := 0.2

var manager: ParcelManager = null
var hovered_id: StringName = &""
var selected_id: StringName = &""
## Whether the zone fills draw. Hover and selection outlines are UI feedback, so
## they stay visible when the overlay is switched off.
var _overlay_active := true
## Tests inject a height sampler; production leaves it empty and TerrainService answers.
var height_source: Callable = Callable()

var _preview: PackedVector2Array = PackedVector2Array()
var _preview_valid: bool = false
var _row: Array[PackedVector2Array] = []
var _dirty: bool = false
var _countdown: float = 0.0
var _fill_material: ShaderMaterial
var _line_material: StandardMaterial3D
var _fade_tween: Tween = null
var _preview_instance: MeshInstance3D = null
var _palette: StringName = &""
var _palette_colors: Dictionary = {}
var _geometry_builds: int = 0
## id -> {polygon, zone, vertices, indices, base_colors, highlight_colors}:
## a hover rebuild must not re-triangulate or re-sample 800 lots.
var _geometry_cache: Dictionary = {}


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_refresh_palette()
	_fill_material = ShaderMaterial.new()
	var fill_shader := load(SHADER_PATH) as Shader
	if fill_shader == null:
		push_error("ZoneOverlayMesh: %s missing or not a shader." % SHADER_PATH)
	_fill_material.shader = fill_shader
	_fill_material.render_priority = 1
	_fill_material.set(NEAR_FADE, _near_fade_target())
	_line_material = StandardMaterial3D.new()
	_line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_material.vertex_color_use_as_albedo = true
	_line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line_material.render_priority = 2
	_preview_instance = MeshInstance3D.new()
	_preview_instance.name = "PreviewOutline"
	_preview_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_preview_instance)
	EventBus.parcel_changed.connect(_on_parcel_changed)
	EventBus.parcel_removed.connect(_on_parcel_removed)
	EventBus.terrain_edited.connect(_on_terrain_edited)
	EventBus.setting_changed.connect(_on_setting_changed)
	EventBus.tool_activated.connect(_on_tool_changed)
	EventBus.tool_deactivated.connect(_on_tool_changed)
	rebuild_now()


func _exit_tree() -> void:
	if EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.disconnect(_on_parcel_changed)
	if EventBus.parcel_removed.is_connected(_on_parcel_removed):
		EventBus.parcel_removed.disconnect(_on_parcel_removed)
	if EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.disconnect(_on_terrain_edited)
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)
	if EventBus.tool_activated.is_connected(_on_tool_changed):
		EventBus.tool_activated.disconnect(_on_tool_changed)
	if EventBus.tool_deactivated.is_connected(_on_tool_changed):
		EventBus.tool_deactivated.disconnect(_on_tool_changed)


# --- near fade ----------------------------------------------------------------


## 0 while a tool works on lots, zones or communities, else 1. Asks for the tool itself
## and not for the id in the signal, so a switch or a load cannot leave it behind.
static func _near_fade_target() -> float:
	var tool := ToolService.get_active_tool()
	return 0.0 if tool is ParcelTool or tool is CommunityTool or tool is CommunityPlannerTool else 1.0


## A direct switch announces the old tool, then the new one, in the same frame: the
## second call replaces the first tween before it has moved.
func _on_tool_changed(_tool_id: StringName) -> void:
	if _fade_tween != null:
		_fade_tween.kill()
		_fade_tween = null
	var target := _near_fade_target()
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	if not is_inside_tree() or (environment != null and environment.is_reduced_motion()):
		_fill_material.set(NEAR_FADE, target)
	elif not is_equal_approx(float(_fill_material.get(NEAR_FADE)), target):
		_fade_tween = create_tween()
		_fade_tween.tween_property(_fill_material, NEAR_FADE, target, NEAR_FADE_SECONDS)


# --- OverlayService provider (contract §5c) ----------------------------------


func get_overlay_group() -> StringName:
	return OVERLAY_GROUP


func get_overlay_label() -> String:
	return OVERLAY_LABEL


## The fill is 3D geometry, not a raster: the legend shows the name and no swatch.
func get_heatmap() -> Texture2D:
	return null


## Contract §5c lets a provider draw itself. This one draws in the 3D world (this
## mesh), so there is no 2D canvas work; the method exists so the legend shows the
## overlay as live data instead of "no data yet".
func draw_overlay(_canvas: CanvasItem) -> void:
	pass


func is_overlay_active() -> bool:
	return _overlay_active


func set_overlay_active(enabled: bool) -> void:
	if _overlay_active == enabled:
		return
	_overlay_active = enabled
	_mark_dirty(false)


func _process(delta: float) -> void:
	if not _dirty:
		set_process(false)
		return
	_countdown -= delta
	if _countdown <= 0.0:
		rebuild_now()


func set_hovered(parcel_id: StringName) -> void:
	if hovered_id == parcel_id:
		return
	hovered_id = parcel_id
	_mark_dirty(false)


func set_selected(parcel_id: StringName) -> void:
	if selected_id == parcel_id:
		return
	selected_id = parcel_id
	_mark_dirty(false)


func set_preview(polygon: PackedVector2Array, valid: bool) -> void:
	var next := polygon.duplicate()
	if _row.is_empty() and next == _preview and valid == _preview_valid:
		return
	_row.clear()
	_preview = next
	_preview_valid = valid
	_rebuild_preview()


func set_row_preview(shapes: Array[PackedVector2Array], valid: bool) -> void:
	if shapes == _row and valid == _preview_valid and _preview.is_empty():
		return
	_preview.clear()
	_row = shapes.duplicate()
	_preview_valid = valid
	_rebuild_preview()


func request_rebuild() -> void:
	_mark_dirty(false)


func rebuild_now() -> void:
	_dirty = false
	_countdown = 0.0
	set_process(false)

	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var line_vertices := PackedVector3Array()
	var line_colors := PackedColorArray()

	var registry := _registry()
	if registry != null:
		for parcel in registry.get_parcels():
			_append_parcel(parcel, vertices, colors, indices, line_vertices, line_colors)

	var built := mesh as ArrayMesh
	if built == null:
		built = ArrayMesh.new()
	else:
		built.clear_surfaces()
	if not vertices.is_empty() and not indices.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		built.surface_set_material(0, _fill_material)
	if not line_vertices.is_empty():
		var line_arrays: Array = []
		line_arrays.resize(Mesh.ARRAY_MAX)
		line_arrays[Mesh.ARRAY_VERTEX] = line_vertices
		line_arrays[Mesh.ARRAY_COLOR] = line_colors
		built.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
		built.surface_set_material(built.get_surface_count() - 1, _line_material)
	mesh = built
	_rebuild_preview()


func _append_parcel(parcel: ZoneParcel, vertices: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array, line_vertices: PackedVector3Array, line_colors: PackedColorArray) -> void:
	var polygon := parcel.get_polygon()
	if polygon.size() < 3:
		return

	if _overlay_active:
		var fill := _geometry_for(parcel, polygon)
		var fill_indices: PackedInt32Array = fill["indices"]
		if not fill_indices.is_empty():
			var highlighted := parcel.id == selected_id or parcel.id == hovered_id
			var base := vertices.size()
			vertices.append_array(fill["vertices"] as PackedVector3Array)
			colors.append_array(
				(fill["highlight_colors"] if highlighted else fill["base_colors"]) as PackedColorArray
			)
			for index in fill_indices:
				indices.append(base + index)

	# Hover and selection outlines survive the fill being switched off: they are UI
	# feedback for the current pick, not the zone colouring.
	if parcel.id == selected_id:
		_append_outline(polygon, OUTLINE_SELECTED, line_vertices, line_colors)
	elif parcel.id == hovered_id:
		_append_outline(polygon, OUTLINE_HOVER, line_vertices, line_colors)
	elif parcel.is_community_lot():
		# A community lot always carries its fine hairline, so the planner's blueprint
		# stays legible when nothing is hovered. Still one mesh, one line surface.
		_append_outline(polygon, COMMUNITY_OUTLINE, line_vertices, line_colors)


## The tool preview gets its own tiny mesh: dragging then allocates four
## line vertices, not the whole parcel mesh (skill 00 §4). One node, never one per parcel.
func _rebuild_preview() -> void:
	if _preview_instance == null or not is_instance_valid(_preview_instance):
		return
	var built := ArrayMesh.new()
	if _preview.size() >= 2 or not _row.is_empty():
		var line_vertices := PackedVector3Array()
		var line_colors := PackedColorArray()
		_append_outline(_preview, PREVIEW_VALID if _preview_valid else PREVIEW_INVALID, line_vertices, line_colors)
		if not _row.is_empty():
			_append_row(built, line_vertices, line_colors)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = line_vertices
		arrays[Mesh.ARRAY_COLOR] = line_colors
		built.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
		built.surface_set_material(built.get_surface_count() - 1, _line_material)
	_preview_instance.mesh = built


func _append_row(built: ArrayMesh, lines: PackedVector3Array, colors: PackedColorArray) -> void:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var tints := PackedColorArray()
	var tint := Color("217eab") if _preview_valid else PREVIEW_INVALID
	for i in _row.size():
		var lot := _row[i]
		_append_outline(lot, Color("f3ffff") if _preview_valid else Color("ffae93"), lines, colors)
		for j in [1, 2]:
			var depth := _fill_depth(lot[0], lot[j], lot[j + 1])
			_append_fill_triangle(lot[0], lot[j], lot[j + 1], depth, vertices, indices)
		var first := tints.size()
		tints.resize(vertices.size())
		var wash := Color(tint, 0.34 if i % 2 == 0 else 0.48)
		for k in range(first, vertices.size()):
			tints[k] = wash
			vertices[k].y += 0.01
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = tints
	arrays[Mesh.ARRAY_INDEX] = indices
	built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	built.surface_set_material(0, _fill_material)


## Terrain-following fill geometry for one parcel, cached until its polygon or zone
## changes. Colours come in both alpha variants so a highlight is an array copy.
func _geometry_for(parcel: ZoneParcel, polygon: PackedVector2Array) -> Dictionary:
	var community := parcel.is_community_lot()
	var cached: Dictionary = _geometry_cache.get(parcel.id, {})
	if cached.has("polygon") and cached["polygon"] == polygon \
			and int(cached.get("zone", -1)) == int(parcel.zone) \
			and bool(cached.get("community", false)) == community:
		return cached

	_geometry_builds += 1
	var triangles := Geom2D.triangulate(polygon)
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for step in range(0, triangles.size() - 2, 3):
		var a := polygon[triangles[step]]
		var b := polygon[triangles[step + 1]]
		var c := polygon[triangles[step + 2]]
		_append_fill_triangle(a, b, c, _fill_depth(a, b, c), vertices, indices)

	var zone_colour := get_zone_color(int(parcel.zone))
	var base_colors := PackedColorArray()
	var highlight_colors := PackedColorArray()
	base_colors.resize(vertices.size())
	highlight_colors.resize(vertices.size())
	var idle_alpha := COMMUNITY_ALPHA if community else BASE_ALPHA
	var idle := Color(zone_colour, idle_alpha)
	var hot := Color(zone_colour, HIGHLIGHT_ALPHA)
	for i in vertices.size():
		base_colors[i] = idle
		highlight_colors[i] = hot

	var entry := {
		"polygon": polygon.duplicate(),
		"zone": int(parcel.zone),
		"community": community,
		"vertices": vertices,
		"indices": indices,
		"base_colors": base_colors,
		"highlight_colors": highlight_colors,
	}
	_geometry_cache[parcel.id] = entry
	return entry


## Halvings needed before every edge is at most FILL_STEP long, capped so one huge
## lot cannot explode the mesh.
static func _fill_depth(a: Vector2, b: Vector2, c: Vector2) -> int:
	var longest := maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
	if longest <= FILL_STEP:
		return 0
	return clampi(ceili(log(longest / FILL_STEP) / log(2.0)), 0, MAX_FILL_DEPTH)


## Four-way midpoint split: the sub-triangles keep the parent's winding, and the
## generated vertices sample the ground, so the fill bends with it.
func _append_fill_triangle(a: Vector2, b: Vector2, c: Vector2, depth: int, vertices: PackedVector3Array, indices: PackedInt32Array) -> void:
	if depth <= 0:
		var base := vertices.size()
		vertices.append(_lifted(a))
		vertices.append(_lifted(b))
		vertices.append(_lifted(c))
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		return
	var ab := (a + b) * 0.5
	var bc := (b + c) * 0.5
	var ca := (c + a) * 0.5
	_append_fill_triangle(a, ab, ca, depth - 1, vertices, indices)
	_append_fill_triangle(ab, b, bc, depth - 1, vertices, indices)
	_append_fill_triangle(ca, bc, c, depth - 1, vertices, indices)
	_append_fill_triangle(ab, bc, ca, depth - 1, vertices, indices)


## PRIMITIVE_LINES draws a 1 px hairline in Godot 4 — the width cannot be set on a
## line primitive. The prompt's "2 px" selected outline is therefore the skill's own
## prescribed line surface at hardware width; the strips are never quads. Each edge is
## stepped at OUTLINE_STEP so the line tracks the ground instead of chording over it.
func _append_outline(polygon: PackedVector2Array, colour: Color, line_vertices: PackedVector3Array, line_colors: PackedColorArray) -> void:
	var count := polygon.size()
	if count < 2:
		return
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var steps := maxi(1, ceili(a.distance_to(b) / OUTLINE_STEP))
		var previous := a
		for step in steps:
			var next := a.lerp(b, float(step + 1) / float(steps))
			line_vertices.append(_lifted(previous, OUTLINE_OFFSET))
			line_vertices.append(_lifted(next, OUTLINE_OFFSET))
			line_colors.append(colour)
			line_colors.append(colour)
			previous = next


func _lifted(point: Vector2, extra: float = 0.0) -> Vector3:
	return Vector3(point.x, _ground(point) + HEIGHT_OFFSET + extra, point.y)


func _ground(point: Vector2) -> float:
	if height_source.is_valid():
		return float(height_source.call(point))
	return TerrainService.get_height_at(point.x, point.y)


func _registry() -> ParcelManager:
	if manager != null and is_instance_valid(manager):
		return manager
	return ServiceLocator.get_service(&"parcels") as ParcelManager


# --- palette (UX3.2) ------------------------------------------------------------------


## The active `access/palette` value, read without importing ui/.
static func active_palette() -> StringName:
	var settings := _settings_probe()
	if settings != null:
		return _palette_id(settings.call("get_value", PALETTE_SETTING))
	return DEFAULT_PALETTE


## The HUD's live GameSettings node, found duck-typed in the scene tree. Null in bare
## headless tests, where the standard literals are the fallback.
static func _settings_probe() -> Object:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	for node in tree.root.find_children("GameSettings", "", true, false):
		if node.has_method("palette_colors") and node.has_method("get_value"):
			return node
	for node in tree.root.find_children("*", "", true, false):
		if node.has_method("palette_colors") and node.has_method("get_value"):
			return node
	return null


static func _palette_id(value: Variant) -> StringName:
	if value is StringName:
		return value as StringName
	if value is String:
		return StringName(value)
	return DEFAULT_PALETTE


## `GameSettings.palette_colors()` through the live settings node; the standard literals
## are the fallback when no settings node exists.
static func resolved_palette(palette: StringName) -> Dictionary:
	var settings := _settings_probe()
	if settings != null:
		var value: Variant = settings.call("palette_colors", palette)
		if value is Dictionary and (value as Dictionary).has(&"residential"):
			return value as Dictionary
	return FALLBACK_STANDARD.duplicate()


## The opaque zone tint for `zone_value` under `palette` (empty = active palette).
static func zone_color_for(zone_value: int, palette: StringName = &"") -> Color:
	var index := clampi(zone_value, 0, PALETTE_ZONE_KEYS.size() - 1)
	var key: StringName = PALETTE_ZONE_KEYS[index]
	if key == &"":
		return INDUSTRIAL_COLOR
	var colors := resolved_palette(palette if palette != &"" else active_palette())
	var colour: Variant = colors.get(key)
	return colour if colour is Color else INDUSTRIAL_COLOR


## The opaque zone tint for the active palette (kept for existing callers).
static func zone_color(zone_value: int) -> Color:
	return zone_color_for(zone_value)


func get_palette() -> StringName:
	return _palette if _palette != &"" else active_palette()


## The opaque zone tint currently applied to this mesh.
func get_zone_color(zone_value: int) -> Color:
	var index := clampi(zone_value, 0, PALETTE_ZONE_KEYS.size() - 1)
	var key: StringName = PALETTE_ZONE_KEYS[index]
	if key == &"":
		return INDUSTRIAL_COLOR
	var colour: Variant = _palette_colors.get(key)
	return colour if colour is Color else zone_color_for(zone_value, _palette)


## Recolour every lot from `palette` without re-triangulating or re-sampling terrain:
## cached geometry is reused and only the vertex colour arrays change.
func set_palette(palette: StringName) -> void:
	var next := palette if palette != &"" else DEFAULT_PALETTE
	var colors := resolved_palette(next)
	if next == _palette and colors == _palette_colors:
		return
	_palette = next
	_palette_colors = colors
	_recolour_cache()
	if _fill_material != null and is_inside_tree():
		rebuild_now()


## How many times a lot's fill geometry was triangulated and sampled (cache misses).
## A palette change must leave this count unchanged.
func get_geometry_builds() -> int:
	return _geometry_builds


func _refresh_palette() -> void:
	_palette = active_palette()
	_palette_colors = resolved_palette(_palette)


func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key != PALETTE_SETTING:
		return
	var palette := _palette_id(value) if (value is StringName or value is String) else active_palette()
	set_palette(palette)


## Refresh the cached colour arrays in place; `_geometry_for()` then hits the cache and
## `rebuild_now()` reuses the same ArrayMesh and vertex/index arrays.
func _recolour_cache() -> void:
	for parcel_id in _geometry_cache.keys():
		var entry: Dictionary = _geometry_cache[parcel_id]
		var vertex_count: int = (entry.get("vertices", PackedVector3Array()) as PackedVector3Array).size()
		var zone_colour := get_zone_color(int(entry.get("zone", 0)))
		var idle_alpha := COMMUNITY_ALPHA if bool(entry.get("community", false)) else BASE_ALPHA
		var base_colors := PackedColorArray()
		var highlight_colors := PackedColorArray()
		base_colors.resize(vertex_count)
		highlight_colors.resize(vertex_count)
		var idle := Color(zone_colour, idle_alpha)
		var hot := Color(zone_colour, HIGHLIGHT_ALPHA)
		for i in vertex_count:
			base_colors[i] = idle
			highlight_colors[i] = hot
		entry["base_colors"] = base_colors
		entry["highlight_colors"] = highlight_colors


func _on_parcel_changed(_parcel_id: StringName) -> void:
	_mark_dirty(true)


func _on_parcel_removed(parcel_id: StringName) -> void:
	_geometry_cache.erase(parcel_id)
	_mark_dirty(true)


## The cache holds heights sampled when a lot was last built, so the lots a terrain
## edit touches must forget them; otherwise a sculpted hill leaves a fill floating
## above it (or a fill sunk under it) for as long as the lot exists.
func _on_terrain_edited(rect: Rect2) -> void:
	if not rect.has_area() or _geometry_cache.is_empty():
		return
	# Grow by the fill step: a vertex just outside the rect still sits on ground the
	# brush may have moved.
	var padded := rect.grow(FILL_STEP)
	for parcel_id in _geometry_cache.keys():
		var polygon: PackedVector2Array = _geometry_cache[parcel_id].get("polygon", PackedVector2Array())
		if _bounds(polygon).intersects(padded):
			_geometry_cache.erase(parcel_id)
	_mark_dirty(true)


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	return bounds


## Parcel edits debounce (bulk loads would otherwise rebuild once per lot); hover,
## selection and the tool preview rebuild immediately.
func _mark_dirty(debounced: bool) -> void:
	_dirty = true
	_countdown = REBUILD_DEBOUNCE_SEC if debounced else 0.0
	if debounced:
		set_process(true)
	else:
		rebuild_now()
