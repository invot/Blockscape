extends RefCounted
## Build mode BM2.3: the ten architectural material families (ids are saved, never rename).
##
## Preload this file; it has no class_name. Every material is a Material resource under
## materials/ (walls and trim are StandardMaterial3D, roofs are ShaderMaterial), mapped
## in metres from object space, so meshes need no UVs. Each material names a fallback id
## that BuildingMaterials already draws.

const DIR := "res://assets/build-mode/styles/"
const SLOTS: Array[StringName] = [&"wall", &"roof", &"foundation", &"trim", &"frame", &"accent"]
const STYLE_IDS: Array[StringName] = [
	&"cottage", &"suburban", &"craftsman", &"victorian", &"brick",
	&"contemporary", &"urban", &"commercial", &"industrial", &"civic",
]
## BlockPlan.style values written before this manifest.
const LEGACY := {&"modern": &"contemporary", &"townhouse": &"brick", &"shop": &"commercial"}

## Texture sets: [albedo, normal, mask]. The first three reuse the Building Creator maps.
const _SHARED := "res://assets/materials/building_creator/textures/"
const TEXTURE_SETS := {
	"brick": [_SHARED + "brick_albedo.png", _SHARED + "brick_normal.png", DIR + "textures/brick_mask.png"],
	"lap": [_SHARED + "siding_albedo.png", _SHARED + "siding_normal.png", DIR + "textures/lap_mask.png"],
	"panel": [_SHARED + "panel_albedo.png", _SHARED + "panel_normal.png", DIR + "textures/panel_mask.png"],
}
## Sets drawn for this task; files are textures/<name>_{albedo,normal,mask}.png.
const OWN_SETS: Array[String] = [
	"stucco", "shake", "fishscale", "tile", "corrugated", "ashlar", "rubble", "block",
	"plank", "barrel", "shingle", "seam", "membrane", "gravel",
]

## id: [label, colour, texture set or "", tiles per metre, roughness, fallback, metallic]
const MATERIALS := {
	# Walls.
	&"bm_stucco_cream": ["Cream stucco", "f3d492", "stucco", 0.5, 0.95, &"paint_cream", 0.0],
	&"bm_stucco_butter": ["Butter stucco", "edc668", "stucco", 0.5, 0.95, &"paint_yellow", 0.0],
	&"bm_stucco_white": ["Whitewash", "eeebe0", "stucco", 0.5, 0.95, &"paint_white", 0.0],
	&"bm_lap_sky": ["Sky lap siding", "8fb6d4", "lap", 0.55, 0.85, &"paint_blue", 0.0],
	&"bm_lap_mist": ["Mist lap siding", "c9d2d6", "lap", 0.55, 0.85, &"paint_siding", 0.0],
	&"bm_lap_butter": ["Butter lap siding", "e6cf8c", "lap", 0.55, 0.85, &"paint_cream", 0.0],
	&"bm_shake_sage": ["Sage shakes", "859c68", "shake", 0.55, 0.92, &"paint_sage", 0.0],
	&"bm_shake_moss": ["Moss shakes", "5e7049", "shake", 0.55, 0.92, &"roof_green", 0.0],
	&"bm_shake_tan": ["Tan shakes", "b08a5c", "shake", 0.55, 0.92, &"paint_siding", 0.0],
	&"bm_fishscale_plum": ["Plum scallops", "875273", "fishscale", 0.6, 0.85, &"paint_plum", 0.0],
	&"bm_fishscale_rose": ["Rose scallops", "c97f87", "fishscale", 0.6, 0.85, &"paint_pink", 0.0],
	&"bm_fishscale_blue": ["Harbour scallops", "4f6f96", "fishscale", 0.6, 0.85, &"paint_blue", 0.0],
	&"bm_brick_red": ["Red brick", "a8503c", "brick", 1.0, 0.95, &"paint_brick", 0.0],
	&"bm_brick_brown": ["Brown brick", "7c5140", "brick", 1.0, 0.95, &"roof_brown", 0.0],
	&"bm_brick_buff": ["Buff brick", "c79a64", "brick", 1.0, 0.95, &"paint_siding", 0.0],
	&"bm_render_white": ["White render", "f3f2ec", "panel", 0.3, 0.8, &"porcelain", 0.0],
	&"bm_render_greige": ["Greige render", "c4bbad", "panel", 0.3, 0.8, &"concrete", 0.0],
	&"bm_panel_charcoal": ["Charcoal panel", "464b55", "panel", 0.65, 0.55, &"paint_charcoal", 0.15],
	&"bm_panel_graphite_blue": ["Graphite blue panel", "3d5068", "panel", 0.65, 0.55, &"navy", 0.15],
	&"bm_tile_teal": ["Teal glazed tile", "2f8f89", "tile", 0.8, 0.3, &"paint_teal", 0.0],
	&"bm_tile_sand": ["Sand glazed tile", "dcb67c", "tile", 0.8, 0.3, &"paint_cream", 0.0],
	&"bm_tile_coral": ["Coral glazed tile", "d5705c", "tile", 0.8, 0.3, &"paint_orange", 0.0],
	&"bm_corrugated_rust": ["Rust corrugated", "a85a32", "corrugated", 0.8, 0.6, &"terracotta", 0.25],
	&"bm_corrugated_grey": ["Grey corrugated", "8b969c", "corrugated", 0.8, 0.45, &"concrete", 0.35],
	&"bm_corrugated_ochre": ["Ochre corrugated", "b98a35", "corrugated", 0.8, 0.6, &"paint_yellow", 0.25],
	&"bm_ashlar_limestone": ["Limestone ashlar", "d6d4ca", "ashlar", 0.5, 0.9, &"limestone", 0.0],
	&"bm_ashlar_sandstone": ["Sandstone ashlar", "cfa477", "ashlar", 0.5, 0.9, &"limestone", 0.0],
	# Roofs.
	&"bm_roof_clay": ["Clay barrel tile", "bd5436", "barrel", 0.6, 0.8, &"roof_red", 0.0],
	&"bm_roof_shake_brown": ["Brown wood shake", "755038", "shake", 0.55, 0.9, &"roof_brown", 0.0],
	&"bm_roof_asphalt": ["Asphalt shingle", "565a60", "shingle", 0.6, 0.92, &"roof_slate", 0.0],
	&"bm_roof_slate_violet": ["Violet slate scallops", "463a60", "fishscale", 0.6, 0.65, &"roof_slate", 0.0],
	&"bm_roof_slate_dark": ["Dark slate", "3a4350", "shingle", 0.7, 0.6, &"roof_slate", 0.0],
	&"bm_roof_membrane_dark": ["Dark membrane", "34363a", "membrane", 0.35, 0.8, &"roof_slate", 0.0],
	&"bm_roof_zinc": ["Zinc standing seam", "5f767c", "seam", 0.6, 0.45, &"zinc", 0.35],
	&"bm_roof_gravel": ["Gravel roof", "a9a69c", "gravel", 0.5, 0.97, &"concrete", 0.0],
	&"bm_roof_seam_galv": ["Galvanised seam", "a7b1b5", "seam", 0.6, 0.4, &"concrete", 0.4],
	&"bm_roof_copper": ["Verdigris copper", "4f9a84", "seam", 0.8, 0.55, &"roof_teal", 0.2],
	&"bm_roof_lead": ["Lead sheet", "737b86", "seam", 0.5, 0.55, &"roof_slate", 0.2],
	# Foundations.
	&"bm_found_fieldstone": ["Fieldstone", "9c9180", "rubble", 0.8, 0.95, &"stone", 0.0],
	&"bm_found_riverstone": ["River stone", "7d776b", "rubble", 1.0, 0.95, &"stone", 0.0],
	&"bm_found_brick": ["Brick footing", "80463a", "brick", 1.0, 0.95, &"paint_brick", 0.0],
	&"bm_found_block": ["Concrete block", "a3a39d", "block", 0.8, 0.95, &"concrete", 0.0],
	&"bm_found_limestone": ["Limestone footing", "c3b291", "ashlar", 0.8, 0.9, &"limestone", 0.0],
	&"bm_found_granite": ["Granite", "62646a", "ashlar", 0.8, 0.55, &"stone", 0.0],
	&"bm_found_concrete_dark": ["Dark concrete", "66686a", "panel", 0.5, 0.9, &"concrete", 0.0],
	# Trim.
	&"bm_trim_white": ["White trim", "f4f2ea", "", 1.0, 0.75, &"paint_white", 0.0],
	&"bm_trim_cream": ["Cream trim", "f6e3b8", "", 1.0, 0.75, &"cream", 0.0],
	&"bm_trim_tan": ["Tan trim", "d8b886", "", 1.0, 0.75, &"limestone", 0.0],
	&"bm_trim_charcoal": ["Charcoal trim", "33373e", "", 1.0, 0.6, &"trim", 0.0],
	&"bm_trim_stone": ["Stone trim", "d9d0bd", "", 1.0, 0.85, &"limestone", 0.0],
	# Frames.
	&"bm_frame_white": ["White frame", "f7f6f0", "", 1.0, 0.55, &"paint_white", 0.0],
	&"bm_frame_walnut": ["Walnut frame", "5b3a27", "", 1.0, 0.6, &"trim", 0.0],
	&"bm_frame_black": ["Black frame", "1d2026", "", 1.0, 0.45, &"trim", 0.2],
	&"bm_frame_bronze": ["Bronze frame", "7a5634", "", 1.0, 0.4, &"bronze", 0.5],
	# Accents (doors, shutters, awnings).
	&"bm_accent_teal": ["Teal accent", "2c7f7a", "", 1.0, 0.7, &"paint_teal", 0.0],
	&"bm_accent_red": ["Red accent", "b23a34", "", 1.0, 0.7, &"paint_red", 0.0],
	&"bm_accent_ochre": ["Ochre accent", "d0902c", "", 1.0, 0.7, &"paint_orange", 0.0],
	&"bm_accent_navy": ["Navy accent", "27406b", "", 1.0, 0.7, &"paint_blue", 0.0],
	&"bm_accent_cedar": ["Cedar boards", "b9743f", "plank", 0.8, 0.8, &"timber", 0.0],
	&"bm_accent_orange": ["Orange accent", "e06a2b", "", 1.0, 0.65, &"paint_orange", 0.0],
	&"bm_accent_coral": ["Coral accent", "e8654f", "", 1.0, 0.65, &"awning", 0.0],
	&"bm_accent_yellow": ["Signal yellow", "eeb31f", "", 1.0, 0.65, &"paint_yellow", 0.0],
}

## id: [label, wall, roof, foundation, trim, frame, accent]; a slot is [fallback, choices...].
const STYLES := {
	&"cottage": ["Cottage",
		[&"paint_cream", &"bm_stucco_cream", &"bm_stucco_butter", &"bm_stucco_white"],
		[&"roof_red", &"bm_roof_clay", &"bm_roof_shake_brown"],
		[&"stone", &"bm_found_fieldstone", &"bm_found_brick"],
		[&"paint_white", &"bm_trim_white", &"bm_trim_cream"],
		[&"trim", &"bm_frame_walnut", &"bm_frame_white"],
		[&"paint_teal", &"bm_accent_teal", &"bm_accent_red"]],
	&"suburban": ["Suburban",
		[&"paint_siding", &"bm_lap_sky", &"bm_lap_mist", &"bm_lap_butter"],
		[&"roof_slate", &"bm_roof_asphalt", &"bm_roof_shake_brown"],
		[&"stone", &"bm_found_block", &"bm_found_brick"],
		[&"paint_white", &"bm_trim_white", &"bm_trim_cream"],
		[&"paint_white", &"bm_frame_white", &"bm_frame_black"],
		[&"paint_red", &"bm_accent_red", &"bm_accent_navy"]],
	&"craftsman": ["Craftsman",
		[&"paint_sage", &"bm_shake_sage", &"bm_shake_moss", &"bm_shake_tan"],
		[&"roof_brown", &"bm_roof_shake_brown", &"bm_roof_asphalt"],
		[&"stone", &"bm_found_riverstone", &"bm_found_brick"],
		[&"limestone", &"bm_trim_tan", &"bm_trim_cream"],
		[&"trim", &"bm_frame_walnut", &"bm_frame_white"],
		[&"paint_orange", &"bm_accent_ochre", &"bm_accent_cedar"]],
	&"victorian": ["Victorian",
		[&"paint_plum", &"bm_fishscale_plum", &"bm_fishscale_rose", &"bm_fishscale_blue"],
		[&"roof_slate", &"bm_roof_slate_violet", &"bm_roof_slate_dark"],
		[&"paint_brick", &"bm_found_brick", &"bm_found_limestone"],
		[&"cream", &"bm_trim_cream", &"bm_trim_white"],
		[&"paint_white", &"bm_frame_white", &"bm_frame_walnut"],
		[&"paint_teal", &"bm_accent_teal", &"bm_accent_ochre"]],
	&"brick": ["Traditional brick",
		[&"paint_brick", &"bm_brick_red", &"bm_brick_brown", &"bm_brick_buff"],
		[&"roof_slate", &"bm_roof_slate_dark", &"bm_roof_clay"],
		[&"limestone", &"bm_found_limestone", &"bm_found_granite"],
		[&"paint_white", &"bm_trim_white", &"bm_trim_stone"],
		[&"paint_white", &"bm_frame_white", &"bm_frame_black"],
		[&"paint_blue", &"bm_accent_navy", &"bm_accent_red"]],
	&"contemporary": ["Contemporary",
		[&"porcelain", &"bm_render_white", &"bm_render_greige"],
		[&"roof_slate", &"bm_roof_membrane_dark", &"bm_roof_zinc"],
		[&"concrete", &"bm_found_concrete_dark", &"bm_found_block"],
		[&"trim", &"bm_trim_charcoal", &"bm_trim_white"],
		[&"trim", &"bm_frame_black", &"bm_frame_bronze"],
		[&"timber", &"bm_accent_cedar", &"bm_accent_orange"]],
	&"urban": ["Modern urban",
		[&"paint_charcoal", &"bm_panel_charcoal", &"bm_panel_graphite_blue"],
		[&"zinc", &"bm_roof_zinc", &"bm_roof_membrane_dark"],
		[&"concrete", &"bm_found_granite", &"bm_found_concrete_dark"],
		[&"limestone", &"bm_trim_stone", &"bm_trim_charcoal"],
		[&"trim", &"bm_frame_black", &"bm_frame_bronze"],
		[&"paint_orange", &"bm_accent_orange", &"bm_accent_yellow"]],
	&"commercial": ["Commercial",
		[&"paint_teal", &"bm_tile_teal", &"bm_tile_sand", &"bm_tile_coral"],
		[&"concrete", &"bm_roof_gravel", &"bm_roof_membrane_dark"],
		[&"stone", &"bm_found_granite", &"bm_found_limestone"],
		[&"cream", &"bm_trim_cream", &"bm_trim_white"],
		[&"bronze", &"bm_frame_bronze", &"bm_frame_black"],
		[&"awning", &"bm_accent_coral", &"bm_accent_yellow"]],
	&"industrial": ["Industrial",
		[&"terracotta", &"bm_corrugated_rust", &"bm_corrugated_grey", &"bm_corrugated_ochre"],
		[&"concrete", &"bm_roof_seam_galv", &"bm_roof_zinc"],
		[&"concrete", &"bm_found_concrete_dark", &"bm_found_block"],
		[&"trim", &"bm_trim_charcoal", &"bm_trim_stone"],
		[&"trim", &"bm_frame_black", &"bm_frame_bronze"],
		[&"paint_yellow", &"bm_accent_yellow", &"bm_accent_orange"]],
	&"civic": ["Civic",
		[&"limestone", &"bm_ashlar_limestone", &"bm_ashlar_sandstone"],
		[&"roof_teal", &"bm_roof_copper", &"bm_roof_lead"],
		[&"stone", &"bm_found_granite", &"bm_found_limestone"],
		[&"limestone", &"bm_trim_stone", &"bm_trim_white"],
		[&"bronze", &"bm_frame_bronze", &"bm_frame_white"],
		[&"paint_blue", &"bm_accent_navy", &"bm_accent_red"]],
}


static func style_ids() -> Array[StringName]:
	return STYLE_IDS.duplicate()


static func resolve_style(style_id: StringName) -> StringName:
	if STYLES.has(style_id):
		return style_id
	return LEGACY.get(style_id, &"cottage")


static func style(style_id: StringName) -> Dictionary:
	if not STYLES.has(style_id):
		return {}
	var row: Array = STYLES[style_id]
	var slots: Dictionary = {}
	for index in SLOTS.size():
		var slot: Array = row[index + 1]
		var choices: Array[StringName] = []
		choices.assign(slot.slice(1))
		slots[SLOTS[index]] = {"choices": choices, "fallback": slot[0]}
	return {"id": style_id, "label": row[0], "preview": preview_path(style_id), "slots": slots}


static func label(style_id: StringName) -> String:
	return str(STYLES[style_id][0]) if STYLES.has(style_id) else ""


static func slot_choices(style_id: StringName, slot: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var index := SLOTS.find(slot)
	if index >= 0 and STYLES.has(style_id):
		out.assign((STYLES[style_id][index + 1] as Array).slice(1))
	return out


static func default_id(style_id: StringName, slot: StringName) -> StringName:
	var choices := slot_choices(style_id, slot)
	return &"" if choices.is_empty() else choices[0]


static func fallback_id(style_id: StringName, slot: StringName) -> StringName:
	var index := SLOTS.find(slot)
	if index < 0 or not STYLES.has(style_id):
		return &"render"
	return STYLES[style_id][index + 1][0]


static func material_path(material_id: StringName) -> String:
	return "%smaterials/%s.tres" % [DIR, material_id]


static func material(material_id: StringName) -> Material:
	if not MATERIALS.has(material_id) or not ResourceLoader.exists(material_path(material_id)):
		return null
	return load(material_path(material_id)) as Material


static func material_fallback(material_id: StringName) -> StringName:
	return MATERIALS[material_id][5] if MATERIALS.has(material_id) else &"render"


static func material_info(material_id: StringName) -> Dictionary:
	if not MATERIALS.has(material_id):
		return {}
	var row: Array = MATERIALS[material_id]
	var maps := texture_paths(str(row[2]))
	return {
		"id": material_id, "label": row[0], "path": material_path(material_id),
		"colour": Color(str(row[1])), "texture_set": row[2], "texture_scale": row[3],
		"roughness": row[4], "fallback": row[5], "metallic": row[6],
		"mask": "" if maps.is_empty() else str(maps[2]),
	}


## [albedo, normal, mask] paths, or empty for a flat colour.
static func texture_paths(set_name: String) -> Array:
	if TEXTURE_SETS.has(set_name):
		return TEXTURE_SETS[set_name]
	if set_name.is_empty():
		return []
	var stem := DIR + "textures/" + set_name
	return [stem + "_albedo.png", stem + "_normal.png", stem + "_mask.png"]


static func materials() -> Dictionary:
	var out: Dictionary = {}
	for material_id: StringName in MATERIALS:
		var found := material(material_id)
		if found != null:
			out[material_id] = found
	return out


static func preview_path(style_id: StringName) -> String:
	return "%spreviews/%s.png" % [DIR, style_id]


static func preview(style_id: StringName) -> Texture2D:
	var path := preview_path(style_id)
	if not STYLES.has(style_id) or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D
