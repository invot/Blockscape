class_name BuildingMaterials
extends RefCounted
## The greybox material set. One instance per id for the whole session, so every
## building that shares a blueprint also shares its materials (contract: one mesh
## per blueprint type).

const IDS: Array[StringName] = [
	&"brick", &"concrete", &"render", &"timber", &"glass", &"trim", &"roof", &"glazing", &"awning",
	&"terracotta", &"zinc", &"limestone", &"bronze", &"porcelain", &"sage", &"navy", &"cream",
	&"sky_glazing", &"smoke_glazing",
	# Block Builder paints, roof colours and decor.
	&"paint_white", &"paint_cream", &"paint_yellow", &"paint_orange", &"paint_red",
	&"paint_pink", &"paint_plum", &"paint_blue", &"paint_teal", &"paint_sage",
	&"paint_charcoal", &"paint_brick", &"paint_siding",
	&"roof_red", &"roof_slate", &"roof_teal", &"roof_brown", &"roof_green",
	&"stone", &"leaf", &"leaf_dark", &"bark", &"flower_pink", &"flower_yellow",
	&"lamp_glow", &"window_warm",
]

# Original, tileable project textures. Metre-based triplanar mapping keeps
# courses aligned across wall segments, including walls without authored UVs.
const TEXTURES := "res://assets/materials/building_creator/textures/"
const FINISHES := {
	&"brick": ["brick", 1.0, Color.WHITE],
	&"concrete": ["panel", 0.28, Color("eedfd1")],
	&"timber": ["siding", 0.55, Color("cf9867")],
	&"sage": ["siding", 0.55, Color("a1ceac")],
	&"navy": ["siding", 0.55, Color("547391")],
	&"zinc": ["panel", 0.65, Color("4e878c")],
	&"paint_brick": ["brick", 1.0, Color("fff2ea")],
	&"paint_siding": ["siding", 0.55, Color("d9a06b")],
}

## Wall materials a block building can wear in any paint: ids read "<finish>|<paint>".
## texture, tiling, and the texture's average colour, which the paint is divided by.
const PAINTED_FINISHES := {
	&"brick": ["brick", 1.0, Color8(161, 112, 95)],
	&"siding": ["siding", 0.55, Color8(165, 177, 186)],
	&"stone": ["panel", 0.65, Color8(174, 177, 172)],
}

const ALBEDO := {
	&"paint_white": Color("eeebe2"),
	&"paint_cream": Color("efd9a4"),
	&"paint_yellow": Color("e5ac3a"),
	&"paint_orange": Color("d97a41"),
	&"paint_red": Color("b04a3f"),
	&"paint_pink": Color("dd9694"),
	&"paint_plum": Color("7a5070"),
	&"paint_blue": Color("5585b8"),
	&"paint_teal": Color("3a8781"),
	&"paint_sage": Color("8fa984"),
	&"paint_charcoal": Color("474d57"),
	&"paint_brick": Color("9c5a4a"),
	&"paint_siding": Color("a57a50"),
	&"roof_red": Color("a84632"),
	&"roof_slate": Color("49525f"),
	&"roof_teal": Color("36696a"),
	&"roof_brown": Color("6e4a32"),
	&"roof_green": Color("587044"),
	&"stone": Color("a99f91"),
	&"leaf": Color("5f9142"),
	&"leaf_dark": Color("3e6b35"),
	&"bark": Color("664733"),
	&"flower_pink": Color("e0668f"),
	&"flower_yellow": Color("f0c03c"),
	&"lamp_glow": Color("ffd489"),
	&"window_warm": Color("e9b668"),
	&"terracotta": Color("ac5235"),
	&"limestone": Color("d2bda7"),
	&"bronze": Color("865838"),
	&"porcelain": Color("f3f1e8"),
	&"sky_glazing": Color("537a8d"),
	&"smoke_glazing": Color("223848"),
	&"cream": Color("fae6bb"),
	&"glazing": Color("31556a"),
	&"awning": Color("22776e"),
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

## The ten style families' own materials (BM2.3), by the ids saved in block plans.
const Exteriors := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const STYLE_MATERIALS := preload("res://assets/build-mode/styles/style_manifest.gd")
const Lattice := preload("res://assets/build-mode/climbers/lattice_finishes.gd")
const BankLawn := preload("res://systems/building_editor/build_mode/bm7_1_b/BankLawn.gd")

## The district's lawn where it stays in place behind a retaining edge (BM7.1). Not a choice.
const LAWN := &"lawn_bank"

static var _cache: Dictionary = {}
static var _style_cache: Dictionary = {}


## The material of any wall, roof or trim id a building can carry, whatever its class.
## A family material that is missing or cannot be loaded falls back to the plain one it
## names, so a building is never drawn without a surface.
static func surface(material_id: StringName) -> Material:
	if material_id == LAWN:
		return BankLawn.material()
	if Exteriors.is_key(material_id):
		if not _style_cache.has(material_id):
			var exterior: Material = Exteriors.material(material_id)
			_style_cache[material_id] = exterior if exterior != null else get_material(Exteriors.fallback_id(material_id))
		return _style_cache[material_id]
	if Lattice.is_key(material_id):
		return Lattice.material(material_id)
	if not STYLE_MATERIALS.MATERIALS.has(material_id):
		return get_material(material_id)
	if not _style_cache.has(material_id):
		var found: Material = STYLE_MATERIALS.material(material_id)
		_style_cache[material_id] = found if found != null \
			else get_material(STYLE_MATERIALS.material_fallback(material_id))
	return _style_cache[material_id]


## Average colour of any such id, for swatches.
static func swatch(material_id: StringName) -> Color:
	if Exteriors.is_key(material_id):
		return Exteriors.swatch(material_id)
	if Lattice.is_key(material_id):
		return Lattice.swatch(material_id)
	if STYLE_MATERIALS.MATERIALS.has(material_id):
		return STYLE_MATERIALS.material_info(material_id)["colour"]
	return ALBEDO.get(material_id, Color(0.6, 0.6, 0.6))


static func get_material(material_id: StringName) -> StandardMaterial3D:
	if _cache.has(material_id):
		return _cache[material_id] as StandardMaterial3D

	var material := StandardMaterial3D.new()
	material.albedo_color = ALBEDO.get(material_id, Color(0.6, 0.6, 0.6))
	material.roughness = 0.9
	material.metallic = 0.0
	var parts := String(material_id).split("|")
	if parts.size() == 2 and PAINTED_FINISHES.has(StringName(parts[0])):
		var painted: Array = PAINTED_FINISHES[StringName(parts[0])]
		var stem := TEXTURES + str(painted[0])
		material.albedo_texture = load(stem + "_albedo.png")
		material.roughness_texture = load(stem + "_roughness.png")
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * float(painted[1])
		var want: Color = (ALBEDO.get(StringName(parts[1]), Color.GRAY) as Color).srgb_to_linear()
		var base: Color = (painted[2] as Color).srgb_to_linear()
		material.albedo_color = Color(want.r / base.r, want.g / base.g, want.b / base.b).linear_to_srgb()
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	elif FINISHES.has(material_id):
		var finish: Array = FINISHES[material_id]
		var path := TEXTURES + str(finish[0])
		material.albedo_texture = load(path + "_albedo.png")
		material.roughness_texture = load(path + "_roughness.png")
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * float(finish[1])
		material.albedo_color = finish[2]
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	match material_id:
		&"glazing", &"sky_glazing", &"smoke_glazing":
			material.roughness = 0.22
			material.metallic = 0.25
		&"glass":
			material.albedo_color = Color(0.45, 0.62, 0.72, 0.55)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.roughness = 0.12
			material.metallic = 0.25
		&"lamp_glow", &"window_warm":
			material.roughness = 0.3
			material.emission_enabled = true
			material.emission = material.albedo_color
			material.emission_energy_multiplier = 0.9 if material_id == &"lamp_glow" else 0.35
		&"roof", &"roof_red", &"roof_slate", &"roof_teal", &"roof_brown", &"roof_green":
			material.roughness = 0.75
		&"trim":
			material.roughness = 0.6
	_cache[material_id] = material
	return material


## A known palette id, or the fallback. Feature rows can name an id from an older
## catalog; a committed surface must still resolve to a real material.
## Windows light up as night comes on, 0 by day to 1.
static func set_night(night: float) -> void:
	for id: StringName in [&"glazing", &"sky_glazing", &"smoke_glazing"]:
		var material := get_material(id) as StandardMaterial3D
		material.emission_enabled = night > 0.01
		material.emission = Color("ffc268")
		material.emission_energy_multiplier = night * 1.1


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
	# Family materials join once a building uses them.
	out.merge(_style_cache)
	return out

