extends RefCounted
## Build mode BM7.2: the finishes of porches, decks, balconies and their parts.
## Preload this file; it has no class_name. Ids and keys are saved, never rename.
##
## A key is `id[:turn][:rrggbb]`: `turn` rotates the grain by 90 degrees, `rrggbb` tints
## the tintable region. Everything is mapped in metres from object space (no mesh UVs).

const DIR := "res://assets/build-mode/exteriors/"
const _STYLES := "res://assets/build-mode/styles/textures/"
const _SHARED := "res://assets/materials/building_creator/textures/"

## Texture sets: [albedo, normal, mask or ""].
const TEXTURE_SETS := {
	"cedar": [DIR + "textures/cedar_albedo.png", DIR + "textures/cedar_normal.png", ""],
	"oak": [DIR + "textures/oak_albedo.png", DIR + "textures/oak_normal.png", ""],
	"weathered": [DIR + "textures/weathered_albedo.png", DIR + "textures/weathered_normal.png", ""],
	"painted": [DIR + "textures/painted_albedo.png", DIR + "textures/painted_normal.png", ""],
	"composite": [DIR + "textures/composite_albedo.png", DIR + "textures/composite_normal.png", ""],
	"concrete": [DIR + "textures/concrete_albedo.png", DIR + "textures/concrete_normal.png", ""],
	"canvas": [DIR + "textures/canvas_albedo.png", DIR + "textures/canvas_normal.png", ""],
	"stripe": [DIR + "textures/canvas_albedo.png", DIR + "textures/canvas_normal.png", DIR + "textures/stripe_mask.png"],
	"lattice": [DIR + "textures/lattice_albedo.png", "", ""],
	"pavers": [_STYLES + "ashlar_albedo.png", _STYLES + "ashlar_normal.png", _STYLES + "ashlar_mask.png"],
	"brick": [_SHARED + "brick_albedo.png", _SHARED + "brick_normal.png", _STYLES + "brick_mask.png"],
	"shingle": [_STYLES + "shingle_albedo.png", _STYLES + "shingle_normal.png", ""],
	"tile": [_STYLES + "barrel_albedo.png", _STYLES + "barrel_normal.png", ""],
	"seam": [_STYLES + "seam_albedo.png", _STYLES + "seam_normal.png", ""],
}

## id: [label, colour, texture set or "", tile size m, roughness, metallic, fallback, kind, alpha]
## kind "surface" uses finish.gdshader; "flat", "glass" and "cutout" are standard materials.
const MATERIALS := {
	&"bx_board_cedar": ["Cedar boards", "b0683c", "cedar", Vector2(1.8, 0.56), 0.82, 0.0, &"timber", "surface", 1.0],
	&"bx_board_oak": ["Oak boards", "bd9560", "oak", Vector2(1.8, 0.56), 0.75, 0.0, &"timber", "surface", 1.0],
	&"bx_board_weathered": ["Weathered boards", "979488", "weathered", Vector2(1.8, 0.56), 0.95, 0.0, &"timber", "surface", 1.0],
	&"bx_board_painted": ["Painted boards", "eeebe2", "painted", Vector2(1.8, 0.56), 0.6, 0.0, &"paint_white", "surface", 1.0],
	&"bx_composite": ["Composite", "7d6656", "composite", Vector2(1.8, 0.56), 0.65, 0.0, &"roof_brown", "surface", 1.0],
	&"bx_deck_concrete": ["Concrete", "bcb9b1", "concrete", Vector2(2.0, 2.0), 0.92, 0.0, &"concrete", "surface", 1.0],
	&"bx_deck_stone": ["Stone pavers", "b9ad98", "pavers", Vector2(2.0, 2.0), 0.9, 0.0, &"stone", "surface", 1.0],
	&"bx_brick": ["Brick", "a8503c", "brick", Vector2(1.0, 1.0), 0.95, 0.0, &"brick", "surface", 1.0],
	&"bx_metal_painted": ["Painted metal", "333940", "", Vector2.ONE, 0.45, 0.35, &"trim", "flat", 1.0],
	&"bx_metal_steel": ["Steel", "c3c9ce", "", Vector2.ONE, 0.3, 0.85, &"zinc", "flat", 1.0],
	&"bx_iron": ["Wrought iron", "24262a", "", Vector2.ONE, 0.6, 0.5, &"trim", "flat", 1.0],
	&"bx_glass": ["Clear glass", "a9d6dc", "", Vector2.ONE, 0.05, 0.2, &"glass", "glass", 0.3],
	&"bx_glass_frosted": ["Frosted glass", "dde8e8", "", Vector2.ONE, 0.55, 0.0, &"glass", "glass", 0.68],
	&"bx_lattice": ["Lattice", "ece7da", "lattice", Vector2(0.6, 0.6), 0.75, 0.0, &"paint_white", "cutout", 1.0],
	&"bx_cover_shingle": ["Shingle cover", "62666e", "shingle", Vector2(1.67, 1.67), 0.92, 0.0, &"roof_slate", "surface", 1.0],
	&"bx_cover_tile": ["Tile cover", "bd5a3a", "tile", Vector2(1.67, 1.67), 0.8, 0.0, &"roof_red", "surface", 1.0],
	&"bx_cover_metal": ["Metal cover", "6d8288", "seam", Vector2(1.67, 1.67), 0.45, 0.35, &"zinc", "surface", 1.0],
	&"bx_cover_fabric": ["Canvas", "e6d5ae", "canvas", Vector2(0.5, 0.5), 0.95, 0.0, &"cream", "surface", 1.0],
	&"bx_cover_stripe": ["Striped canvas", "2f7f72", "stripe", Vector2(0.8, 0.8), 0.95, 0.0, &"awning", "surface", 1.0],
}

## What the tint leaves alone, by texture set.
const FIXED_COLOURS := {"brick": "c9c0b2", "pavers": "8d8578", "stripe": "f1e9d4"}

const COMPONENTS: Array[StringName] = [
	&"floor", &"underside", &"trim", &"post", &"bracket", &"skirt", &"infill", &"rail", &"stair", &"roof",
]
## component: [label, ids offered; the first is the default]
const _OFFERS := {
	&"floor": ["Floor", [&"bx_board_cedar", &"bx_board_oak", &"bx_board_weathered", &"bx_board_painted",
		&"bx_composite", &"bx_deck_concrete", &"bx_deck_stone", &"bx_brick"]],
	&"underside": ["Underside", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_weathered", &"bx_composite"]],
	&"trim": ["Trim", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak", &"bx_composite", &"bx_metal_painted"]],
	&"post": ["Posts", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak", &"bx_board_weathered",
		&"bx_metal_painted", &"bx_iron", &"bx_brick"]],
	&"bracket": ["Brackets", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak", &"bx_metal_painted", &"bx_iron"]],
	&"skirt": ["Skirt", [&"bx_lattice", &"bx_board_painted", &"bx_board_cedar", &"bx_board_weathered",
		&"bx_brick", &"bx_deck_stone"]],
	&"infill": ["Infill", [&"bx_board_painted", &"bx_board_cedar", &"bx_metal_painted", &"bx_metal_steel",
		&"bx_glass", &"bx_glass_frosted", &"bx_iron", &"bx_lattice", &"bx_brick"]],
	&"rail": ["Rail", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak", &"bx_metal_painted",
		&"bx_metal_steel", &"bx_iron"]],
	&"stair": ["Stair", [&"bx_board_cedar", &"bx_board_oak", &"bx_board_weathered", &"bx_board_painted",
		&"bx_composite", &"bx_deck_concrete", &"bx_deck_stone", &"bx_brick"]],
	&"roof": ["Cover", [&"bx_cover_shingle", &"bx_cover_tile", &"bx_cover_metal", &"bx_cover_fabric",
		&"bx_cover_stripe", &"bx_glass", &"bx_board_cedar"]],
}
const _UNKNOWN_COLOUR := "b0683c"

static var _cache: Dictionary = {}


static func is_key(value: StringName) -> bool:
	return String(value).begins_with("bx_")


static func key(id: StringName, turn := false, tint: Variant = null) -> StringName:
	var out := String(id)
	if turn:
		out += ":turn"
	if tint is Color:
		out += ":" + (tint as Color).to_html(false)
	return StringName(out)


static func parse(value: StringName) -> Dictionary:
	var parts := String(value).split(":")
	var out := {"id": StringName(parts[0]), "turn": false, "tint": null}
	for i in range(1, parts.size()):
		if parts[i] == "turn":
			out["turn"] = true
		elif parts[i].length() == 6 and parts[i].is_valid_hex_number():
			out["tint"] = Color.html(parts[i])
	return out


static func label(value: StringName) -> String:
	var id: StringName = parse(value)["id"]
	return str(MATERIALS[id][0]) if MATERIALS.has(id) else "Plain"


static func swatch(value: StringName) -> Color:
	var parts := parse(value)
	if parts["tint"] != null:
		return parts["tint"]
	var id: StringName = parts["id"]
	return Color(str(MATERIALS[id][1])) if MATERIALS.has(id) else Color(_UNKNOWN_COLOUR)


## The BuildingMaterials palette id closest to this finish.
static func fallback_id(value: StringName) -> StringName:
	var id: StringName = parse(value)["id"]
	return MATERIALS[id][6] if MATERIALS.has(id) else &"timber"


static func component_label(component: StringName) -> String:
	return str(_OFFERS[component][0]) if _OFFERS.has(component) else ""


static func choices(component: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if _OFFERS.has(component):
		out.assign(_OFFERS[component][1])
	return out


## True where boards stand upright.
static func turns(component: StringName) -> bool:
	return component == &"post" or component == &"skirt"


static func default_key(component: StringName) -> StringName:
	var offered := choices(component)
	if offered.is_empty():
		return &"bx_board_cedar"
	return key(offered[0], turns(component) and String(offered[0]).begins_with("bx_board_"))


static func material_path(id: StringName) -> String:
	return "%smaterials/%s.tres" % [DIR, id]


## The shared material of a key. Never null: a missing file or an unknown id draws as a
## flat colour, so no part is ever left without a surface.
static func material(value: StringName) -> Material:
	if _cache.has(value):
		return _cache[value]
	var parts := parse(value)
	var id: StringName = parts["id"]
	var base: Material = null
	if MATERIALS.has(id) and ResourceLoader.exists(material_path(id)):
		base = load(material_path(id)) as Material
	var out := base
	if base == null:
		var plain := StandardMaterial3D.new()
		plain.albedo_color = swatch(value)
		if MATERIALS.has(id) and MATERIALS[id][7] == "glass":
			plain.albedo_color.a = MATERIALS[id][8]
			plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		out = plain
	elif parts["turn"] or parts["tint"] != null:
		out = base.duplicate() as Material
		if out is ShaderMaterial:
			(out as ShaderMaterial).set_shader_parameter("turn", parts["turn"])
			if parts["tint"] != null:
				(out as ShaderMaterial).set_shader_parameter("tint", parts["tint"])
		elif parts["tint"] != null:
			var standard := out as StandardMaterial3D
			standard.albedo_color = Color(parts["tint"] as Color, standard.albedo_color.a)
	_cache[value] = out
	return out


## {key: Material} for MeshSurfaceSet/RoofSurfaceSet.commit(); other ids are skipped.
static func materials_for(keys: Array) -> Dictionary:
	var out: Dictionary = {}
	for value: StringName in keys:
		if is_key(value):
			out[value] = material(value)
	return out
