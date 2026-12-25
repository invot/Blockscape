extends RefCounted
## Build mode BM11.2: the shadow of a finished building as one surface. A house is drawn once a
## material; its shadow needs no materials, so all solid, plain surfaces go into one that only
## casts. Whatever a light may see otherwise (glass, cut-outs, faces drawn from both sides,
## shaders that move or drop anything) stays a surface of its own with its own material.

const META := &"shadow_mesh"

static var _plain: Dictionary = {} ## Shader -> whether it draws every corner where it is


## Leave the shadow of what `sink` holds with its committed mesh, for whoever mounts it.
static func note(sink: RefCounted, mesh: ArrayMesh) -> void:
	var made := of(sink, mesh)
	if made != null:
		mesh.set_meta(META, made)


## Null when there is nothing to win.
static func of(sink: RefCounted, mesh: ArrayMesh) -> ArrayMesh:
	var keys: Array = sink.materials_used()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b)) # As commit() orders them.
	if keys.size() != mesh.get_surface_count():
		return null
	var solid := PackedVector3Array()
	var own: Array[int] = []
	for i in keys.size():
		if is_plain(mesh.surface_get_material(i)):
			solid.append_array(sink.corners_of(keys[i]))
		else:
			own.append(i)
	if keys.size() - own.size() < 2:
		return null
	var out := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = solid
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	for i in own:
		arrays[Mesh.ARRAY_VERTEX] = sink.corners_of(keys[i])
		arrays[Mesh.ARRAY_NORMAL] = sink.normals_of(keys[i])
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(i))
	return out


## Whether a light sees this material as it sees a surface without one.
static func is_plain(material: Material) -> bool:
	if material == null:
		return true
	if material.next_pass != null:
		return false
	if material is BaseMaterial3D:
		var base := material as BaseMaterial3D
		return base.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and base.cull_mode == BaseMaterial3D.CULL_BACK \
			and not base.grow and base.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED and not base.no_depth_test \
			and base.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_DISABLED and not base.fixed_size \
			and base.blend_mode == BaseMaterial3D.BLEND_MODE_MIX
	if material is ShaderMaterial and (material as ShaderMaterial).shader != null:
		var shader := (material as ShaderMaterial).shader
		if not _plain.has(shader):
			_plain[shader] = _is_plain_code(shader.code)
		return _plain[shader]
	return false


static func _is_plain_code(code: String) -> bool:
	code = RegEx.create_from_string("//[^\\n]*|/\\*[\\s\\S]*?\\*/").sub(code, "", true)
	# Anything that can leave a pixel or a corner out of its place, seen from a light. An
	# included file might, so it counts as if it did.
	return RegEx.create_from_string("\\bdiscard\\b|\\bALPHA|#include|\\bcull_(disabled|front)\\b|\\bblend_|\\bdepth_|\\bDEPTH\\b|\\bLIGHT_VERTEX\\b" +
		"|\\bPOSITION\\b|\\bVERTEX(\\.\\w+)?\\s*[-+*/]?=[^=]|\\bskip_vertex_transform\\b|\\bworld_vertex_coords\\b|\\bshadows_disabled\\b|\\bMODELVIEW\\w*\\s*[-+*/]?=[^=]").search(code) == null
