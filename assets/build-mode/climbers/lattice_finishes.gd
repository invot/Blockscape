extends RefCounted
## Build mode BM8.3: the finishes of trellis laths. Preload this file; it has no
## class_name. Ids and keys are saved, never rename.
## A key is `id[:rrggbb]`; the tint replaces the finish's colour. Mapped from
## object space, so plain add_quad geometry needs no UVs.

const DIR := "res://assets/build-mode/climbers/textures/"
const GRAIN := DIR + "lattice_grain.png"
const GRAIN_NORMAL := DIR + "lattice_grain_normal.png"
const FAMILIES: Array[StringName] = [&"timber", &"paint", &"metal"]
## id: [label, family, colour, roughness, metallic, BuildingMaterials fallback]
const MATERIALS := {
	&"cl_timber_cedar": ["Cedar", &"timber", "b0683c", 0.82, 0.0, &"timber"],
	&"cl_timber_oak": ["Oak", &"timber", "bd9560", 0.75, 0.0, &"timber"],
	&"cl_timber_weathered": ["Weathered timber", &"timber", "979488", 0.95, 0.0, &"timber"],
	&"cl_paint_white": ["White paint", &"paint", "eeebe2", 0.55, 0.0, &"paint_white"],
	&"cl_paint_sage": ["Sage paint", &"paint", "8fa68a", 0.55, 0.0, &"paint_white"],
	&"cl_paint_blue": ["Blue paint", &"paint", "55788f", 0.55, 0.0, &"paint_white"],
	&"cl_paint_charcoal": ["Charcoal paint", &"paint", "3a3f45", 0.55, 0.0, &"trim"],
	&"cl_metal_black": ["Black metal", &"metal", "24262a", 0.5, 0.55, &"trim"],
	&"cl_metal_zinc": ["Zinc", &"metal", "a9b1b6", 0.38, 0.8, &"zinc"],
	&"cl_metal_verdigris": ["Verdigris copper", &"metal", "5f9686", 0.6, 0.35, &"zinc"],
}

static var _cache: Dictionary = {}


static func ids(family_id: StringName = &"") -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in MATERIALS:
		if family_id.is_empty() or MATERIALS[id][1] == family_id:
			out.append(id)
	return out


static func is_key(value: StringName) -> bool:
	return String(value).begins_with("cl_")


static func key(id: StringName, tint: Variant = null) -> StringName:
	return StringName("%s:%s" % [id, (tint as Color).to_html(false)]) if tint is Color else id


static func _parse(value: StringName) -> Array:
	var parts := String(value).split(":")
	var tint: Variant = null
	if parts.size() > 1 and parts[1].length() == 6 and parts[1].is_valid_hex_number():
		tint = Color.html(parts[1])
	return [StringName(parts[0]), tint]


static func family(value: StringName) -> StringName:
	var id: StringName = _parse(value)[0]
	return MATERIALS[id][1] if MATERIALS.has(id) else &"timber"


static func label(value: StringName) -> String:
	var id: StringName = _parse(value)[0]
	return str(MATERIALS[id][0]) if MATERIALS.has(id) else "Plain"


static func swatch(value: StringName) -> Color:
	var parts := _parse(value)
	if parts[1] != null:
		return parts[1]
	return Color(str(MATERIALS[parts[0]][2])) if MATERIALS.has(parts[0]) else Color("b0683c")


## The BuildingMaterials palette id closest to this finish.
static func fallback_id(value: StringName) -> StringName:
	var id: StringName = _parse(value)[0]
	return MATERIALS[id][5] if MATERIALS.has(id) else &"timber"


## The shared material of a key. Never null: an unknown id draws as plain timber.
static func material(value: StringName) -> Material:
	if _cache.has(value):
		return _cache[value]
	var id: StringName = _parse(value)[0]
	var row: Array = MATERIALS.get(id, MATERIALS[&"cl_timber_cedar"])
	var out := StandardMaterial3D.new()
	out.resource_name = String(value)
	out.albedo_color = swatch(value)
	out.roughness = row[3]
	out.metallic = row[4]
	if row[1] != &"metal":
		out.uv1_triplanar = true
		out.uv1_scale = Vector3(3.0, 3.0, 3.0)
		out.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if row[1] == &"timber" and ResourceLoader.exists(GRAIN):
			out.albedo_texture = load(GRAIN) as Texture2D
		if ResourceLoader.exists(GRAIN_NORMAL):
			out.normal_enabled = true
			out.normal_texture = load(GRAIN_NORMAL) as Texture2D
			out.normal_scale = 0.8 if row[1] == &"timber" else 0.3
	_cache[value] = out
	return out


## {key: Material} for MeshSurfaceSet.commit(); ids that are not cl_ are skipped.
static func materials_for(keys: Array) -> Dictionary:
	var out: Dictionary = {}
	for value: StringName in keys:
		if is_key(value):
			out[value] = material(value)
	return out
