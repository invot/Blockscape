class_name PlanOverlay
extends Node3D
## CP2.2 - the planner's translucent blueprint over the world (DESIGN.md §2.7, §7).
##
## Seven MeshInstance3D children, one per layer (`boundary`, `streets`, `lots`, `lines`,
## `handles`, `issues`, `guides`), each holding exactly one ArrayMesh. The geometry comes from
## `OverlayLayers.build()`, lifted to `TerrainService.get_height_at() + 0.08 m` on the main
## thread - the worker never touches the terrain.
##
## `set_result()` takes `PlanEvaluator.evaluate()`'s result; `set_highlights()` takes the
## session snapshot and re-draws the hover/selection outline. `clear()` blanks every layer
## without destroying them, so a later result reuses the same ArrayMesh objects.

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

var _instances: Dictionary = {}
var _materials: Dictionary = {}
var _result: Dictionary = {}
var _highlights: Dictionary = {}


func _ready() -> void:
	_ensure_layers()


## `result` is `PlanEvaluator.evaluate()`'s output. `session_snapshot` is optional: when
## supplied, its `selection` / `hover` keys become the highlight outline.
func set_result(result: Dictionary, session_snapshot: Dictionary = {}) -> void:
	_result = result
	if not session_snapshot.is_empty():
		_highlights = _extract_highlights(session_snapshot)
	_rebuild()


## Re-draw only the hover/selection highlight, without re-evaluating the plan.
func set_highlights(session_snapshot: Dictionary) -> void:
	_highlights = _extract_highlights(session_snapshot)
	_rebuild()


func clear() -> void:
	_result = {}
	_highlights = {}
	_ensure_layers()
	for layer_name in LAYER_NAMES:
		var instance: MeshInstance3D = _instances[layer_name]
		var mesh: ArrayMesh = instance.mesh
		mesh.clear_surfaces()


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


func get_highlights() -> Dictionary:
	return _highlights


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


func _rebuild() -> void:
	_ensure_layers()
	var layers := OverlayLayers.build(_result, _highlights, Callable(self, "_height_at"))
	for layer_name in LAYER_NAMES:
		var instance: MeshInstance3D = _instances[layer_name]
		var mesh: ArrayMesh = instance.mesh
		mesh.clear_surfaces()
		var surfaces: Variant = layers.get(layer_name, [])
		if not (surfaces is Array):
			continue
		# Godot caps a mesh at 8 surfaces; a 120-lot plan has hundreds of small pieces.
		# Merge them into at most one triangle surface and one line surface per layer.
		for surface in _combined_surfaces(surfaces as Array):
			mesh.add_surface_from_arrays(
				int(surface.get("primitive", Mesh.PRIMITIVE_TRIANGLES)),
				_surface_arrays(surface)
			)
			mesh.surface_set_material(mesh.get_surface_count() - 1, _material_for(layer_name))


## Concatenates every piece of one primitive into one array set: vertices and colours are
## appended, indices are rebased. Two primitives means at most two surfaces per layer.
static func _combined_surfaces(surfaces: Array) -> Array[Dictionary]:
	var triangles := {
		"vertices": PackedVector3Array(), "colors": PackedColorArray(),
		"indices": PackedInt32Array(), "primitive": Mesh.PRIMITIVE_TRIANGLES,
	}
	var lines := {
		"vertices": PackedVector3Array(), "colors": PackedColorArray(),
		"indices": PackedInt32Array(), "primitive": Mesh.PRIMITIVE_LINES,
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
		vertices.append_array(incoming as PackedVector3Array)
		target["vertices"] = vertices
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


func _material_for(layer_name: StringName) -> StandardMaterial3D:
	if _materials.has(layer_name):
		return _materials[layer_name]
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_BACK
	material.no_depth_test = false
	material.render_priority = int(LAYER_PRIORITY.get(layer_name, 0))
	_materials[layer_name] = material
	return material


## Terrain height plus the blueprint lift. Called on the main thread only.
func _height_at(x: float, z: float) -> float:
	return TerrainService.get_height_at(x, z) + LIFT_M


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
