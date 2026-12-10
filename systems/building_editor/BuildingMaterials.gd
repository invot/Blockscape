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

## Feature modules name their material slots, not palette ids. One mapping keeps
## a glass pane glass and a trim strip trim, and falls back to the finish's own
## palette material for a wall, reveal or panel.
const SLOT_MATERIALS := {
	&"glass": &"glass",
	&"frame": &"trim",
	&"trim": &"trim",
	&"cornice": &"trim",
	&"coping": &"trim",
	&"gutter": &"trim",
	&"downspout": &"trim",
	&"roof": &"roof",
	&"panel": &"timber",
	&"reveal": &"render",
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


## A known palette id, or the fallback. Feature rows can name an id from an older
## catalog; a committed surface must still resolve to a real material.
static func resolve(material_id: StringName, fallback: StringName = &"render") -> StringName:
	if IDS.has(material_id):
		return material_id
	if IDS.has(fallback):
		return fallback
	return IDS[0]


## Map one named feature slot to the palette id that draws it. `base_material` is
## the finish's own wall material, used for a wall field, reveal or panel that has
## no dedicated palette entry.
static func slot_material(slot: StringName, base_material: StringName = &"render") -> StringName:
	if SLOT_MATERIALS.has(slot):
		return resolve(StringName(SLOT_MATERIALS[slot]), base_material)
	return resolve(base_material, &"render")


static func all() -> Dictionary:
	var out: Dictionary = {}
	for material_id in IDS:
		out[material_id] = get_material(material_id)
	return out

