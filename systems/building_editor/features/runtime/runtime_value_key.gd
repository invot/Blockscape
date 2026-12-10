class_name RuntimeValueKey
extends RefCounted
## BC5.4 — canonical value keys for the runtime bake cache.
##
## BuildingBlueprint.get_signature() hashes String(to_dict()). Godot can reorder
## Dictionary keys when a Resource is written and read again, so two equal
## blueprints can answer different hashes across a reload. This module encodes a
## value tree into one canonical text form — sorted dictionary keys, typed scalars,
## quantised floats — and hashes the bytes with FNV-1a. Every equal value shares a
## key, whatever order its dictionaries arrived in. The old signature is untouched.
##
## The key is content only: no object ids, no timestamps, no RNG. That is what
## makes "same design, same bake" true across a save and a fresh process.

const POSITION_QUANT := 10000.0
const NORMAL_QUANT := 1000.0


## The public key for any plain value tree: hex, stable, order independent.
static func of(value: Variant) -> String:
	return "v1:" + hash_text(canonical_text(value))


## Canonical text. Unit-separated, so "ab" + "c" never equals "a" + "bc".
static func canonical_text(value: Variant) -> String:
	var parts := PackedStringArray()
	_encode(value, parts)
	return "\u001f".join(parts)


static func hash_text(text: String) -> String:
	return hash_bytes(text.to_utf8_buffer())


## Two FNV-1a 32-bit passes with different seeds, printed as 16 hex chars. A 32-bit
## key collides too easily for a cache that lives for a whole session.
static func hash_bytes(bytes: PackedByteArray) -> String:
	return _hex32(_fnv32(bytes, 2166136261)) + _hex32(_fnv32(bytes, 16777619))


## Geometry key for one baked component: the palette material ids in surface order
## plus the index buffer and quantised vertices/normals. Two components share a
## MultiMesh only when this key is equal, so a different finish never shares.
static func geometry(mesh: ArrayMesh, material_ids: Array[StringName]) -> String:
	if mesh == null:
		return "mesh:none"
	var linked: Array[String] = []
	for material_id in material_ids:
		linked.append(String(material_id))
	var coords := PackedInt32Array()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals := PackedVector3Array()
		var normal_value: Variant = arrays[Mesh.ARRAY_NORMAL]
		if normal_value is PackedVector3Array:
			normals = normal_value
		var indices := PackedInt32Array()
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		if index_value is PackedInt32Array:
			indices = index_value
		coords.append(vertices.size())
		for i in vertices.size():
			var point := vertices[i]
			coords.append(_quantise(point.x, POSITION_QUANT))
			coords.append(_quantise(point.y, POSITION_QUANT))
			coords.append(_quantise(point.z, POSITION_QUANT))
			var normal := normals[i] if i < normals.size() else Vector3.UP
			coords.append(_quantise(normal.x, NORMAL_QUANT))
			coords.append(_quantise(normal.y, NORMAL_QUANT))
			coords.append(_quantise(normal.z, NORMAL_QUANT))
		if indices.is_empty():
			indices.resize(vertices.size())
			for i in vertices.size():
				indices[i] = i
		coords.append(indices.size())
		coords.append_array(indices)
	return "%s|%s" % [",".join(linked), hash_bytes(coords.to_byte_array())]


# --- encoding ----------------------------------------------------------------


static func _encode(value: Variant, out: PackedStringArray) -> void:
	match typeof(value):
		TYPE_NIL:
			out.append("n")
		TYPE_BOOL:
			out.append("b1" if bool(value) else "b0")
		TYPE_INT:
			out.append("i%d" % int(value))
		TYPE_FLOAT:
			out.append(_float_token(float(value)))
		TYPE_STRING, TYPE_STRING_NAME:
			_encode_string(String(value), out)
		TYPE_VECTOR2:
			var point: Vector2 = value
			out.append("v2(%s,%s)" % [_float_token(point.x), _float_token(point.y)])
		TYPE_VECTOR3:
			var space_point: Vector3 = value
			out.append("v3(%s,%s,%s)" % [
				_float_token(space_point.x),
				_float_token(space_point.y),
				_float_token(space_point.z),
			])
		TYPE_RECT2:
			var rect: Rect2 = value
			out.append("r2(%s,%s,%s,%s)" % [
				_float_token(rect.position.x),
				_float_token(rect.position.y),
				_float_token(rect.size.x),
				_float_token(rect.size.y),
			])
		TYPE_ARRAY:
			var rows: Array = value
			out.append("a%d" % rows.size())
			for row in rows:
				_encode(row, out)
		TYPE_DICTIONARY:
			_encode_dictionary(value as Dictionary, out)
		TYPE_PACKED_VECTOR2_ARRAY:
			var points: PackedVector2Array = value
			out.append("pv2:%d" % points.size())
			for point in points:
				_encode(point, out)
		TYPE_PACKED_VECTOR3_ARRAY:
			var space_points: PackedVector3Array = value
			out.append("pv3:%d" % space_points.size())
			for space_point in space_points:
				_encode(space_point, out)
		TYPE_PACKED_FLOAT32_ARRAY:
			var floats: PackedFloat32Array = value
			out.append("pf:%d" % floats.size())
			for number in floats:
				out.append(_float_token(number))
		TYPE_PACKED_INT32_ARRAY:
			var ints: PackedInt32Array = value
			out.append("pi:%d" % ints.size())
			for number in ints:
				out.append("i%d" % number)
		TYPE_PACKED_STRING_ARRAY:
			var strings: PackedStringArray = value
			out.append("ps:%d" % strings.size())
			for text in strings:
				_encode_string(text, out)
		_:
			if value is Object:
				out.append("o%s" % (value as Object).get_class())
			else:
				out.append("u")


static func _encode_dictionary(source: Dictionary, out: PackedStringArray) -> void:
	var rows: Array[Dictionary] = []
	for key in source.keys():
		rows.append({"token": _key_token(key), "key": key})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["token"]) < str(b["token"])
	)
	out.append("d%d" % rows.size())
	for row in rows:
		_encode_string(str(row["token"]), out)
		_encode(source[row["key"]], out)


static func _encode_string(text: String, out: PackedStringArray) -> void:
	out.append("s%d:%s" % [text.length(), text])


## Dictionary keys are typed, or "1" (int) and "1" (String) would collide.
static func _key_token(key: Variant) -> String:
	if key is StringName or key is String:
		return "s:" + String(key)
	if key is int or key is float:
		return "n:" + _float_token(float(key))
	return "o:" + str(key)


## Integral floats encode as ints, so a JSON or .tres reload that brings 3.0 back
## for 3 still answers the same token. Everything else is quantised to 1e-6.
static func _float_token(value: float) -> String:
	if is_nan(value):
		return "fnan"
	if is_inf(value):
		return "finf" if value > 0.0 else "f-inf"
	var rounded := snappedf(value, 0.000001)
	if rounded == 0.0:
		rounded = 0.0
	if absf(rounded) < 9000000000000000.0 and rounded == floor(rounded):
		return "i%d" % int(rounded)
	return "f%.6f" % rounded


static func _quantise(value: float, scale: float) -> int:
	if not is_finite(value):
		return 0
	return roundi(value * scale)


static func _fnv32(bytes: PackedByteArray, seed: int) -> int:
	var hash_value := seed & 0xffffffff
	for byte in bytes:
		hash_value = hash_value ^ byte
		hash_value = (hash_value * 16777619) & 0xffffffff
	return hash_value


static func _hex32(value: int) -> String:
	var masked := value & 0xffffffff
	return "%02x%02x%02x%02x" % [
		(masked >> 24) & 0xff,
		(masked >> 16) & 0xff,
		(masked >> 8) & 0xff,
		masked & 0xff,
	]
