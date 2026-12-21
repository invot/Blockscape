class_name PlanOverlay
extends Node3D
## CP2.2 - the planner's translucent blueprint over the world (DESIGN.md §2.7, §7).
##
## Seven MeshInstance3D children, one per layer (`boundary`, `streets`, `lots`, `lines`,
## `handles`, `issues`, `guides`), each holding exactly one ArrayMesh. The geometry comes from
## `OverlayLayers.build()`, lifted to `TerrainService.get_height_at() + 0.08 m` on the main
## thread - the worker never touches the terrain. With a terrain canvas the height comes
## through `TerrainDrape`, so fills and lines follow the rendered mesh over bumps.
##
## `set_result()` takes `PlanEvaluator.evaluate()`'s result; `set_highlights()` takes the
## session snapshot and re-draws the hover/selection outline. `clear()` blanks every layer
## without destroying them, so a later result reuses the same ArrayMesh objects.
##
## CP5.2 adds the in-world feel layer, all of it reused rather than allocated per frame:
##   * `GuideLines` - dashed alignment guides (`AlignmentGuides` + `GuideMesh`) clipped to the
##     plan bounds and sampled against the terrain, so a guide spans the plan (never a multiple
##     of it) and cannot sink under a crest;
##   * `DimensionLabels` - a 64-label `Label3D` pool, billboarded and camera-distance scaled;
##   * `PlanMotion` - changed lots grow from their frontage for at most 150 ms after a result,
##     skipped under reduced motion;
##   * a refusal nudge on the handle layer, so a refused gesture is not silent.
##
## The plan layers themselves are unchanged: `set_result()` still draws the newest evaluator
## result, and an out-of-order revision is ignored (DESIGN §7 "a result whose revision is not
## the latest is discarded").

const LIFT_M := 0.08
const LAYER_NAMES: Array[StringName] = OverlayLayers.LAYER_ORDER
const LAYER_PRIORITY := {
	&"boundary": 0,
	&"lots": 1,
	&"streets": 2,
	&"lines": 3,
	&"guides": 4,
	&"handles": 5,
	&"issues": 6,
}
## The plan layers are drawn this far closer to the camera along each view ray than their
## geometry, so a draped fill that `TerrainDrape` let sit up to `CLEARANCE_M` under quad-scale
## bumps still draws. Moving along the ray keeps every vertex's screen position; only depth
## changes, so a hill or building more than this far in front still hides the fill.
const DEPTH_PULL_M := 0.6
const LAYER_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_opaque;

uniform float depth_pull = 0.6;

void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	bool ortho = PROJECTION_MATRIX[3][3] > 0.5;
	float dist = length(view.xyz);
	vec3 ray = ortho ? vec3(0.0, 0.0, -1.0) : view.xyz / max(dist, 0.0001);
	float pull = ortho ? depth_pull : min(depth_pull, dist * 0.5);
	view.xyz -= ray * pull;
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
"""
static var _layer_shader: Shader = null
## Labels sit above the blueprint lift so a dimension reads over its own lot line.
const LABEL_LIFT_M := 0.55
const NUDGE_S := 0.18
const NUDGE_M := 0.35

var _instances: Dictionary = {}
var _materials: Dictionary = {}
var _drape: TerrainDrape = null
var _drape_key: Array = []
## UX3.2: the active `access/palette`; empty until resolved, then the layer meshes are
## recoloured in place from the existing result.
var _palette: StringName = &""
## Per layer: one role array per mesh surface, matching `_combined_surfaces()`. A role
## tells `_recolour_layers()` which vertex colours come from the palette; -1 is fixed.
var _layer_roles: Dictionary = {}
## How many times the layer geometry was built (triangulated and height-sampled).
## A palette switch must leave this count unchanged.
var _geometry_builds: int = 0
var _result: Dictionary = {}
var _highlights: Dictionary = {}
## The newest revision drawn so far; an older delivery is dropped.
var _revision: int = -1
var _previous_result: Dictionary = {}

var _guides: Array = []
## Reference geometry for the guides, rebuilt only when the plan result changes: the drag
## path then does arithmetic instead of re-scanning 120 lots' edges every frame.
var _reference: Dictionary = {}
var _guide_instance: MeshInstance3D = null
var _guide_mesh: ArrayMesh = null
var _guide_material: StandardMaterial3D = null
var _guide_vertex_total := 0
var _guide_footprint := Rect2()

var _labels: DimensionLabels = null
var _motion: PlanMotion = null
var _motion_instance: MeshInstance3D = null
var _motion_mesh: ArrayMesh = null
var _motion_material: ShaderMaterial = null

var _drag: Dictionary = {}
var _nudge_elapsed := -1.0
var _nudge_direction := Vector2.ZERO
## CP5.2 follow-up: the last refusal the hover reported, so one refused gesture nudges once
## (the seam is the snapshot the session already publishes, not a new call).
var _last_refusal := ""
var _last_drag_position := Vector2.ZERO
## CP5.2 review-fix: how many times the guide geometry was rebuilt. A static hover must not
## rebuild, so tests and the probe can see an idle pointer cost nothing.
var _guide_builds := 0


func _ready() -> void:
	_palette = OverlayLayers.active_palette()
	if not EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.connect(_on_setting_changed)
	_ensure_layers()
	_ensure_feel()


func _exit_tree() -> void:
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)


func _process(delta: float) -> void:
	tick(delta)


## One advance for both the regeneration window and the refusal nudge. Public so a headless
## test can drive it without a frame loop.
func tick(delta: float) -> void:
	if _ensure_motion():
		_refresh_reduced_motion()
		if _motion.is_animating():
			if _motion.advance(delta):
				_rebuild_motion()
			else:
				_clear_motion()
				_rebuild()
	if _labels != null:
		_labels.update_view(_camera())
	if _nudge_elapsed >= 0.0:
		_nudge_elapsed += maxf(delta, 0.0)
		if _nudge_elapsed >= NUDGE_S:
			_nudge_elapsed = -1.0
			_nudge_direction = Vector2.ZERO
		if _instances.has(&"handles"):
			var offset := get_nudge_offset()
			(_instances[&"handles"] as MeshInstance3D).position = Vector3(offset.x, 0.0, offset.y)


## `result` is `PlanEvaluator.evaluate()`'s output. `session_snapshot` is optional: when
## supplied, its `selection` / `hover` keys become the highlight outline and the drag guides.
func set_result(result: Dictionary, session_snapshot: Dictionary = {}) -> void:
	var revision := int(result.get("revision", -1))
	if revision >= 0 and _revision >= 0 and revision < _revision:
		return
	_revision = maxi(revision, _revision)
	_previous_result = _result
	_result = result
	_reference = AlignmentGuides.context(result)
	if not session_snapshot.is_empty():
		_highlights = _extract_highlights(session_snapshot)
	if _ensure_motion():
		# The first result is the plan as it already is: nothing grows in.
		if _previous_result.is_empty():
			_motion.begin({}, {})
		else:
			_motion.begin(_previous_result, _result)
		_rebuild()
		if not _motion.is_animating():
			_clear_motion()
	_refresh_guides(session_snapshot)


## Re-draw only the hover/selection highlight, without re-evaluating the plan.
func set_highlights(session_snapshot: Dictionary) -> void:
	_highlights = _extract_highlights(session_snapshot)
	_rebuild()
	_refresh_guides(session_snapshot)


## The hover/selection payload the session publishes (DESIGN §11), so the world draws the
## guides and the dimension labels for whatever the player is holding.
func set_drag(session_snapshot: Dictionary) -> void:
	_refresh_guides(session_snapshot)


## The magnetic point for a raw drag position, in plan space. Modules and later prompts call
## this with the newest result already handed to `set_result()`; `suspend` is Shift.
func snap_point(point: Vector2, suspend: bool = false) -> Dictionary:
	return AlignmentGuides.build({"point": point}, _reference_or_build(), {"suspend": suspend})


func set_reduced_motion(on: bool) -> void:
	if _ensure_motion():
		_motion.set_reduced_motion(on)


## Adopt the current accessibility preference unless it changed since the last sync, so a
## setting toggled while the planner is open reaches the live overlay.
func _refresh_reduced_motion() -> void:
	if _motion != null:
		_motion.sync_preference()


func is_reducing_motion() -> bool:
	return _motion != null and _motion.is_reduced_motion()


## Shake the handle layer for a refused gesture: `direction` is the attempted drag direction.
func nudge(direction: Vector2) -> void:
	_nudge_direction = direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	_nudge_elapsed = 0.0


func get_nudge_offset() -> Vector2:
	if _nudge_elapsed < 0.0:
		return Vector2.ZERO
	var t := clampf(_nudge_elapsed / NUDGE_S, 0.0, 1.0)
	return _nudge_direction * sin(t * PI) * NUDGE_M * (1.0 - t)


func is_nudging() -> bool:
	return _nudge_elapsed >= 0.0


func clear() -> void:
	_result = {}
	_previous_result = {}
	_highlights = {}
	_drag = {}
	_guides = []
	_reference = {}
	_last_refusal = ""
	_revision = -1
	_layer_roles.clear()
	_ensure_layers()
	for layer_name in LAYER_NAMES:
		var instance: MeshInstance3D = _instances[layer_name]
		var mesh: ArrayMesh = instance.mesh
		mesh.clear_surfaces()
	if _guide_mesh != null:
		_guide_mesh.clear_surfaces()
	_guide_vertex_total = 0
	_guide_footprint = Rect2()
	if _labels != null:
		_labels.clear()
	_clear_motion()


func has_result() -> bool:
	return not _result.is_empty()


func get_layer_names() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(LAYER_NAMES)
	return out


func get_layer_mesh(layer_name: StringName) -> ArrayMesh:
	if not _instances.has(layer_name):
		return null
	var instance: MeshInstance3D = _instances[layer_name]
	return instance.mesh


func get_layer_instance(layer_name: StringName) -> MeshInstance3D:
	if not _instances.has(layer_name):
		return null
	return _instances[layer_name]


func get_result() -> Dictionary:
	return _result


func get_palette() -> StringName:
	return _palette if _palette != &"" else OverlayLayers.active_palette()


## Recolour the live blueprint immediately: the seven layer nodes and their ArrayMesh
## resources stay, and only the palette-driven vertex colour arrays are rewritten.
## There is no re-triangulation and no terrain sampling: `_geometry_builds` does not
## change.
func set_palette(palette: StringName) -> void:
	var next := palette if palette != &"" else OverlayLayers.DEFAULT_PALETTE
	if next == _palette:
		return
	_palette = next
	if not _result.is_empty() and _instances.has(&"lots"):
		_recolour_layers()


func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key != OverlayLayers.PALETTE_SETTING:
		return
	var palette := OverlayLayers.DEFAULT_PALETTE
	if value is StringName:
		palette = value
	elif value is String:
		palette = StringName(value)
	else:
		palette = OverlayLayers.active_palette()
	set_palette(palette)


func get_highlights() -> Dictionary:
	return _highlights


func get_guides() -> Array:
	return _guides


func get_guide_layer() -> MeshInstance3D:
	_ensure_feel()
	return _guide_instance


func get_guide_vertex_count() -> int:
	return _guide_vertex_total


func get_guide_build_count() -> int:
	return _guide_builds


## How many times `OverlayLayers.build()` ran (full layer geometry build). A palette
## switch rewrites colours in place and must leave this count unchanged.
func get_geometry_builds() -> int:
	return _geometry_builds


## The plan-space rectangle the current guide segments span: clipped to the plan bounds by
## `AlignmentGuides`, which is the footprint guarantee the wave-3 notes asked for.
func get_guide_footprint() -> Rect2:
	return _guide_footprint


func get_label_pool() -> DimensionLabels:
	_ensure_feel()
	return _labels


func get_motion() -> PlanMotion:
	_ensure_motion()
	return _motion


# --- internals -----------------------------------------------------------------------------

func _ensure_layers() -> void:
	for layer_name in LAYER_NAMES:
		if _instances.has(layer_name):
			continue
		var instance := MeshInstance3D.new()
		instance.name = "Layer_" + String(layer_name)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mesh := ArrayMesh.new()
		instance.mesh = mesh
		instance.material_override = _material_for(layer_name)
		add_child(instance)
		_instances[layer_name] = instance


func _ensure_feel() -> void:
	if _guide_instance != null:
		return
	_guide_instance = MeshInstance3D.new()
	_guide_instance.name = "GuideLines"
	_guide_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_guide_mesh = ArrayMesh.new()
	_guide_instance.mesh = _guide_mesh
	_guide_material = StandardMaterial3D.new()
	_guide_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_guide_material.vertex_color_use_as_albedo = true
	_guide_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Depth test stays ON: a guide is a ground truth line, not a HUD element, and the
	# terrain-following samples keep it above the surface without drawing through hills.
	_guide_material.no_depth_test = false
	_guide_material.render_priority = 4
	_guide_instance.material_override = _guide_material
	add_child(_guide_instance)
	_labels = DimensionLabels.new()
	_labels.name = "DimensionLabels"
	add_child(_labels)
	_labels.ensure_pool()


func _ensure_motion() -> bool:
	if _motion == null:
		_motion = PlanMotion.new()
		_motion.set_reduced_motion(_motion.read_reduced_motion())
	if _motion_instance == null:
		_motion_instance = MeshInstance3D.new()
		_motion_instance.name = "PlanMotion"
		_motion_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_motion_mesh = ArrayMesh.new()
		_motion_instance.mesh = _motion_mesh
		_motion_material = _layer_material(3)
		_motion_instance.material_override = _motion_material
		add_child(_motion_instance)
	return true


func _rebuild() -> void:
	_ensure_layers()
	_geometry_builds += 1
	var palette := _palette if _palette != &"" else OverlayLayers.active_palette()
	_refresh_drape()
	if _drape != null:
		_drape.begin_build()
	var layers := OverlayLayers.build(_static_result(), _highlights, _surface_height(), palette)
	for layer_name in LAYER_NAMES:
		var instance: MeshInstance3D = _instances[layer_name]
		var mesh: ArrayMesh = instance.mesh
		mesh.clear_surfaces()
		var role_arrays: Array = []
		var surfaces: Variant = layers.get(layer_name, [])
		if surfaces is Array:
			# Godot caps a mesh at 8 surfaces; a 120-lot plan has hundreds of small pieces.
			# Merge them into at most one triangle surface and one line surface per layer.
			for surface in _combined_surfaces(surfaces as Array):
				role_arrays.append(surface.get("roles", PackedInt32Array()))
				mesh.add_surface_from_arrays(
					int(surface.get("primitive", Mesh.PRIMITIVE_TRIANGLES)),
					_surface_arrays(surface)
				)
				mesh.surface_set_material(mesh.get_surface_count() - 1, _material_for(layer_name))
		_layer_roles[layer_name] = role_arrays


## Rewrite the palette-driven vertex colours of the existing layer meshes from `_palette`.
## Vertices keep their position and indices (arrays are read back from the same mesh and
## re-added to the same ArrayMesh); fixed-colour vertices keep their old colour.
func _recolour_layers() -> void:
	var colors := OverlayLayers.resolved_palette(_palette)
	for layer_name in LAYER_NAMES:
		if not _instances.has(layer_name) or not _layer_roles.has(layer_name):
			continue
		var instance: MeshInstance3D = _instances[layer_name]
		var mesh: ArrayMesh = instance.mesh
		var role_arrays: Array = _layer_roles[layer_name]
		if mesh.get_surface_count() != role_arrays.size():
			continue
		var surfaces: Array = []
		for index in mesh.get_surface_count():
			var primitive := mesh.surface_get_primitive_type(index)
			var arrays := mesh.surface_get_arrays(index)
			var old_colours: Variant = arrays[Mesh.ARRAY_COLOR]
			var roles: PackedInt32Array = role_arrays[index]
			if old_colours is PackedColorArray and old_colours != null:
				var old := old_colours as PackedColorArray
				var count := mini(roles.size(), old.size())
				var colours := PackedColorArray()
				colours.resize(old.size())
				for vertex in old.size():
					var role := roles[vertex] if vertex < count else OverlayLayers.PALETTE_ROLE_FIXED
					colours[vertex] = old[vertex] if role < 0 else OverlayLayers.role_color(role, colors)
				arrays[Mesh.ARRAY_COLOR] = colours
			surfaces.append({"primitive": primitive, "arrays": arrays})
		mesh.clear_surfaces()
		for entry in surfaces:
			mesh.add_surface_from_arrays(int(entry["primitive"]), entry["arrays"] as Array)
			mesh.surface_set_material(mesh.get_surface_count() - 1, _material_for(layer_name))


## While lots are growing in, the static layers leave them out: the motion mesh is their only
## drawing, so a changed lot never appears twice.
func _static_result() -> Dictionary:
	if _motion == null or not _motion.is_animating():
		return _result
	var skip: Dictionary = {}
	for key in _motion.get_grown_keys():
		skip[key] = true
	for key in _motion.get_removed_keys():
		skip[key] = true
	var filtered: Dictionary = _result.duplicate(false)
	var lots: Array = []
	for raw in _result.get("lots", []):
		if raw is Dictionary and skip.has(StringName(str(raw.get("key", &"")))):
			continue
		lots.append(raw)
	filtered["lots"] = lots
	return filtered


func _rebuild_motion() -> void:
	if not _ensure_motion() or _motion == null:
		return
	var scales: Dictionary = {}
	var origins: Dictionary = {}
	for key in _motion.get_grown_keys():
		scales[key] = _motion.grow_scale(key)
		origins[key] = _motion.origin_of(key)
	_motion_mesh.clear_surfaces()
	if scales.is_empty():
		return
	var rows: Array[Dictionary] = []
	for raw in _result.get("lots", []):
		if raw is Dictionary:
			rows.append(raw as Dictionary)
	var built := OverlayLayers.motion_lots(rows, scales, origins, _surface_height())
	var surfaces: Array = []
	surfaces.append_array(built.get("fills", []))
	surfaces.append_array(built.get("outlines", []))
	var combined := _combined_surfaces(surfaces)
	for index in combined.size():
		var surface: Dictionary = combined[index]
		_motion_mesh.add_surface_from_arrays(
			int(surface.get("primitive", Mesh.PRIMITIVE_TRIANGLES)), _surface_arrays(surface)
		)
		_motion_mesh.surface_set_material(index, _motion_material)


func _clear_motion() -> void:
	if _motion_mesh != null:
		_motion_mesh.clear_surfaces()


## Guides and dimension labels for the current hover: the module's own guide rows (a lot
## width label, an arc stem, a gap polygon) plus the alignment constraints of the dragged
## point against the plan's boundary, streets and lot lines.
func _refresh_guides(session_snapshot: Dictionary) -> void:
	_ensure_feel()
	_guide_builds += 1
	_refresh_reduced_motion()
	var hover := _hover_of(session_snapshot)
	_drag = hover
	_track_refusal(hover)
	var guides: Array = []
	var position := AlignmentGuides.drag_point(hover)
	if not position.is_empty():
		var built := AlignmentGuides.build(
			position, _reference_or_build(), {"suspend": bool(hover.get("suspend", false))}
		)
		for raw in built.get("guides", []):
			guides.append(raw)
	for raw in (hover.get("guides", []) if hover.get("guides", []) is Array else []):
		if raw is PackedVector2Array:
			var points: PackedVector2Array = raw
			if points.size() >= 2 and points[0].distance_to(points[points.size() - 1]) >= 0.05:
				guides.append({
					"kind": &"dimension", "a": points[0], "b": points[points.size() - 1],
					"target_key": StringName(str(hover.get("key", &""))), "distance_m": 0.0,
				})
	_guides = guides
	_write_guides()
	_write_labels(hover)


## One nudge per refused gesture: the hover's own `refused` flag (Lot/Street modules) or a
## refusal cursor, keyed so repeated motion inside the refusal does not shake every frame.
func _track_refusal(hover: Dictionary) -> void:
	var refused := bool(hover.get("refused", false)) \
		or AlignmentGuides.cursor_for(hover) == AlignmentGuides.CURSOR_REFUSE
	if not refused:
		_last_refusal = ""
		return
	var position := AlignmentGuides.drag_point(hover)
	var at: Variant = position.get("point", null)
	if at is Vector2:
		_last_drag_position = at
	var key := "%s|%s|%s" % [
		str(hover.get("key", "")), str(hover.get("handle", "")),
		str(hover.get("reason", hover.get("cursor_hint", ""))),
	]
	if key == _last_refusal:
		return
	_last_refusal = key
	var direction := Vector2.RIGHT
	var from: Variant = hover.get("from", null)
	if from is Vector2:
		direction = _last_drag_position - (from as Vector2)
	nudge(direction)


func _reference_or_build() -> Dictionary:
	if _reference.is_empty() and not _result.is_empty():
		_reference = AlignmentGuides.context(_result)
	return _reference


func _write_guides() -> void:
	_guide_mesh.clear_surfaces()
	_guide_vertex_total = 0
	_guide_footprint = Rect2()
	if _guides.is_empty():
		return
	var built := GuideMesh.build(_guides, Callable(self, "_height_at"))
	var vertices: PackedVector3Array = built.get("vertices", PackedVector3Array())
	var colors: PackedColorArray = built.get("colors", PackedColorArray())
	if vertices.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	_guide_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_guide_mesh.surface_set_material(0, _guide_material)
	_guide_vertex_total = vertices.size()
	var bounds := Rect2()
	var first := true
	for raw in _guides:
		if not (raw is Dictionary):
			continue
		var a: Variant = raw.get("a", null)
		var b: Variant = raw.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var start: Vector2 = a
		var end: Vector2 = b
		if first:
			bounds = Rect2(start, Vector2.ZERO)
			first = false
		bounds = bounds.expand(start).expand(end)
	_guide_footprint = bounds


func _write_labels(hover: Dictionary) -> void:
	var items := AlignmentGuides.dimension_items(_result, hover)
	var rows: Array = []
	for raw in items:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var point: Variant = row.get("point", null)
		if not (point is Vector2):
			continue
		var at: Vector2 = point
		rows.append({
			"text": str(row.get("text", "")),
			"position": Vector3(at.x, _height_at(at.x, at.y) + LABEL_LIFT_M, at.y),
		})
	_labels.set_items(rows)
	_labels.update_view(_camera())


func _hover_of(session_snapshot: Dictionary) -> Dictionary:
	if session_snapshot.is_empty():
		return {}
	var value: Variant = session_snapshot.get("hover", null)
	if value is Dictionary:
		var row: Dictionary = value
		if not row.is_empty():
			return row
	return {}


static func _camera() -> Camera3D:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	for node in tree.root.find_children("*", "Camera3D", true, false):
		var camera := node as Camera3D
		if camera != null and camera.current:
			return camera
	return null


## Concatenates every piece of one primitive into one array set: vertices and colours are
## appended, indices are rebased. Two primitives means at most two surfaces per layer.
static func _combined_surfaces(surfaces: Array) -> Array[Dictionary]:
	var triangles := {
		"vertices": PackedVector3Array(), "colors": PackedColorArray(),
		"indices": PackedInt32Array(), "roles": PackedInt32Array(),
		"primitive": Mesh.PRIMITIVE_TRIANGLES,
	}
	var lines := {
		"vertices": PackedVector3Array(), "colors": PackedColorArray(),
		"indices": PackedInt32Array(), "roles": PackedInt32Array(),
		"primitive": Mesh.PRIMITIVE_LINES,
	}
	for raw in surfaces:
		if not (raw is Dictionary):
			continue
		var surface: Dictionary = raw
		var primitive := int(surface.get("primitive", Mesh.PRIMITIVE_TRIANGLES))
		var target: Dictionary = triangles if primitive == Mesh.PRIMITIVE_TRIANGLES else lines
		var vertices: PackedVector3Array = target["vertices"]
		var base := vertices.size()
		var incoming: Variant = surface.get("vertices", PackedVector3Array())
		if not (incoming is PackedVector3Array) or (incoming as PackedVector3Array).is_empty():
			continue
		var incoming_vertices := incoming as PackedVector3Array
		vertices.append_array(incoming_vertices)
		target["vertices"] = vertices
		var roles: PackedInt32Array = target["roles"]
		var role := int(surface.get("palette_role", OverlayLayers.PALETTE_ROLE_FIXED))
		for _vertex in incoming_vertices.size():
			roles.append(role)
		target["roles"] = roles
		var colors: PackedColorArray = target["colors"]
		var incoming_colors: Variant = surface.get("colors", PackedColorArray())
		if incoming_colors is PackedColorArray:
			colors.append_array(incoming_colors as PackedColorArray)
		target["colors"] = colors
		var incoming_indices: Variant = surface.get("indices", PackedInt32Array())
		if incoming_indices is PackedInt32Array and (incoming_indices as PackedInt32Array).size() >= 3:
			var indices: PackedInt32Array = target["indices"]
			for index in (incoming_indices as PackedInt32Array):
				indices.append(index + base)
			target["indices"] = indices
	var out: Array[Dictionary] = []
	if not (triangles["vertices"] as PackedVector3Array).is_empty():
		out.append(triangles)
	if not (lines["vertices"] as PackedVector3Array).is_empty():
		out.append(lines)
	return out


static func _surface_arrays(surface: Dictionary) -> Array:
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = surface.get("vertices", PackedVector3Array())
	out[Mesh.ARRAY_COLOR] = surface.get("colors", PackedColorArray())
	var indices: Variant = surface.get("indices", PackedInt32Array())
	if indices is PackedInt32Array and (indices as PackedInt32Array).size() >= 3:
		out[Mesh.ARRAY_INDEX] = indices
	return out


func _material_for(layer_name: StringName) -> ShaderMaterial:
	if _materials.has(layer_name):
		return _materials[layer_name]
	var material := _layer_material(int(LAYER_PRIORITY.get(layer_name, 0)))
	_materials[layer_name] = material
	return material


## Unshaded, vertex-coloured, alpha-blended, back-face culled and depth-tested like the
## old StandardMaterial3D, plus the `DEPTH_PULL_M` view-ray pull.
static func _layer_material(priority: int) -> ShaderMaterial:
	if _layer_shader == null:
		_layer_shader = Shader.new()
		_layer_shader.code = LAYER_SHADER_CODE
	var material := ShaderMaterial.new()
	material.shader = _layer_shader
	material.set_shader_parameter(&"depth_pull", DEPTH_PULL_M)
	material.render_priority = priority
	return material


## Terrain height plus the blueprint lift. Called on the main thread only.
func _height_at(x: float, z: float) -> float:
	return TerrainService.get_height_at(x, z) + LIFT_M


## The height Callable the plan layers are built with: the terrain mesh drape when a terrain
## canvas exists (fills and lines follow every bump), else the plain lifted sampler.
func _surface_height() -> Callable:
	_refresh_drape()
	return _drape.callable() if _drape != null else Callable(self, "_height_at")


## Keeps one drape over the live terrain mesh lattice while the terrain is unchanged, so its
## height and geometry caches carry across rebuilds; a terrain edit (revision bump) or a new
## canvas replaces it.
func _refresh_drape() -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	if canvas == null or canvas.config == null:
		_drape = null
		_drape_key = []
		return
	var key := [canvas.get_instance_id(), TerrainService.get_revision(), canvas.get_revision()]
	if _drape != null and key == _drape_key:
		return
	var half := float(canvas.config.district_size) * 0.5
	_drape = TerrainDrape.new(
		Callable(self, "_height_at"), canvas.get_quad_spacing(), Vector2(-half, -half),
		canvas.config.mesh_grid + 1
	)
	_drape_key = key


## The drape the last rebuild used (null without terrain).
func get_drape() -> TerrainDrape:
	return _drape


static func _extract_highlights(session_snapshot: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in ["selection", "hover"]:
		var value: Variant = session_snapshot.get(key, null)
		if value is Dictionary:
			var row: Dictionary = value
			var inner: Variant = row.get("key", null)
			if inner is StringName or inner is String:
				out[key] = inner
		elif value is StringName or value is String:
			out[key] = value
	for key in ["selection_key", "hover_key"]:
		var value: Variant = session_snapshot.get(key, null)
		if value is StringName or value is String:
			out[key] = value
	return out
