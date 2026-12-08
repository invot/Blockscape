class_name BuildingMaterials
extends RefCounted
## The greybox material set. One instance per id for the whole session, so every
## building that shares a blueprint also shares its materials (contract: one mesh
## per blueprint type).

const IDS: Array[StringName] = [&"brick", &"concrete", &"render", &"timber", &"glass", &"trim", &"roof"]

const ALBEDO := {
	&"brick": Color(0.55, 0.35, 0.29),
	&"concrete": Color(0.62, 0.62, 0.60),
	&"render": Color(0.82, 0.78, 0.70),
	&"timber": Color(0.45, 0.33, 0.22),
	&"glass": Color(0.45, 0.62, 0.72),
	&"trim": Color(0.22, 0.24, 0.27),
	&"roof": Color(0.26, 0.28, 0.31),
}

static var _cache: Dictionary = {}


static func get_material(material_id: StringName) -> StandardMaterial3D:
	if _cache.has(material_id):
		return _cache[material_id] as StandardMaterial3D

	var material := StandardMaterial3D.new()
	material.albedo_color = ALBEDO.get(material_id, Color(0.6, 0.6, 0.6))
	material.roughness = 0.9
	material.metallic = 0.0
	match material_id:
		&"glass":
			material.albedo_color = Color(0.45, 0.62, 0.72, 0.55)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.roughness = 0.12
			material.metallic = 0.25
		&"roof":
			material.roughness = 0.75
		&"trim":
			material.roughness = 0.6
	_cache[material_id] = material
	return material


static func all() -> Dictionary:
	var out: Dictionary = {}
	for material_id in IDS:
		out[material_id] = get_material(material_id)
	return out

