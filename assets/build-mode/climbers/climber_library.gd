extends RefCounted
## The six climbing species of BM8.3: stems, leaf and flower clusters and hanging
## sections in real metres, one material per season and bloom colour. Preload this
## file; it has no class_name. Species ids, part ids and colour ids are saved.
## Meshes are built on first use and shared: never edit one per plant.
## Frames: stem +y from 0 to 1; leaf and flower +z out of the support, +y world up;
## hang drops along -y from the origin.

const Shapes := preload("res://assets/build-mode/climbers/climber_shapes.gd")
const SHADER := preload("res://assets/build-mode/climbers/climber.gdshader")

const PARTS: Array[StringName] = [&"stem", &"leaf", &"flower", &"hang"]
const SEASONS: Array[StringName] = [&"spring", &"summer", &"autumn", &"winter"]
const LEVELS := 2
const ENDS: Array = [25.0, 140.0]

## habit: cling holds bare masonry; twine, tie and tendril need a support.
const SPECIES := {
	&"ivy": {"label": "English ivy", "habit": &"cling", "needs_support": false, "max_height_m": 9.0, "max_spread_m": 4.0,
		"vigour": 1.0, "spacing_m": 0.14, "flower_share": 0.0, "hang_share": 0.08, "stem_radius": 0.008,
		"evergreen": true, "bloom_seasons": [], "bark": "5e4c38"},
	&"clematis": {"label": "Clematis", "habit": &"twine", "needs_support": true, "max_height_m": 4.0, "max_spread_m": 2.0,
		"vigour": 1.0, "spacing_m": 0.18, "flower_share": 0.45, "hang_share": 0.05, "stem_radius": 0.006,
		"evergreen": false, "bloom_seasons": [&"summer", &"autumn"], "bark": "7a5c40"},
	&"rose": {"label": "Climbing rose", "habit": &"tie", "needs_support": true, "max_height_m": 5.0, "max_spread_m": 3.0,
		"vigour": 0.8, "spacing_m": 0.18, "flower_share": 0.4, "hang_share": 0.06, "stem_radius": 0.012,
		"evergreen": false, "bloom_seasons": [&"spring", &"summer", &"autumn"], "bark": "55603a"},
	&"wisteria": {"label": "Wisteria", "habit": &"twine", "needs_support": true, "max_height_m": 9.0, "max_spread_m": 8.0,
		"vigour": 1.3, "spacing_m": 0.24, "flower_share": 0.1, "hang_share": 0.3, "stem_radius": 0.022,
		"evergreen": false, "bloom_seasons": [&"spring", &"summer"], "bark": "847663"},
	&"honeysuckle": {"label": "Honeysuckle", "habit": &"twine", "needs_support": true, "max_height_m": 5.0, "max_spread_m": 3.0,
		"vigour": 1.2, "spacing_m": 0.16, "flower_share": 0.35, "hang_share": 0.08, "stem_radius": 0.008,
		"evergreen": true, "bloom_seasons": [&"summer"], "bark": "8a6248"},
	&"grape": {"label": "Grapevine", "habit": &"tendril", "needs_support": true, "max_height_m": 6.0, "max_spread_m": 5.0,
		"vigour": 1.1, "spacing_m": 0.24, "flower_share": 0.0, "hang_share": 0.18, "stem_radius": 0.018,
		"evergreen": false, "bloom_seasons": [&"summer", &"autumn"], "bark": "6b5140"},
}

## The foliage of each species. count: leaves in a cluster at each stage.
const LEAVES := {
	&"ivy": {"form": &"single", "outline": &"ivy", "length": 0.09, "count": [5, 9, 13], "spread": Vector2(0.23, 0.25),
		"green": Color("2e5226"), "rib": Color("7f9a55"), "stalk": Color("5c5232")},
	&"clematis": {"form": &"trefoil", "outline": &"leaflet", "length": 0.072, "count": [3, 5, 6], "spread": Vector2(0.24, 0.23),
		"green": Color("52782f"), "rib": Color("91ab58"), "stalk": Color("6d5a36")},
	&"rose": {"form": &"pinnate", "outline": &"serrate", "length": 0.056, "count": [2, 3, 4], "spread": Vector2(0.2, 0.2),
		"rachis": 0.1, "pairs": 2, "green": Color("37602c"), "rib": Color("6d8a42"), "stalk": Color("6b4a30")},
	&"wisteria": {"form": &"pinnate", "outline": &"lance", "length": 0.066, "count": [1, 2, 3], "spread": Vector2(0.24, 0.2),
		"rachis": 0.2, "pairs": 4, "green": Color("5f8a37"), "rib": Color("9bb45e"), "stalk": Color("7b8a42")},
	&"honeysuckle": {"form": &"pairs", "outline": &"oval", "length": 0.062, "count": [3, 5, 7], "spread": Vector2(0.21, 0.22),
		"green": Color("4a7a56"), "rib": Color("96b488"), "stalk": Color("8a5a48")},
	&"grape": {"form": &"single", "outline": &"grape", "length": 0.15, "count": [2, 4, 5], "spread": Vector2(0.26, 0.24),
		"green": Color("55822c"), "rib": Color("a7bd5c"), "stalk": Color("7a6a34"), "tendrils": true},
}
const _FLOWER_FORMS := {&"clematis": &"star", &"rose": &"rosette", &"wisteria": &"pea", &"honeysuckle": &"tubes"}
## Bloom or fruit colours, the first is the default: [id, label, colour].
const COLOURS := {
	&"ivy": [],
	&"clematis": [[&"violet", "Violet", "7c4fc0"], [&"magenta", "Magenta", "bd3b88"], [&"blue", "Blue", "5578d0"], [&"white", "White", "f2efe6"]],
	&"rose": [[&"crimson", "Crimson", "c01f3c"], [&"pink", "Pink", "ee8aa8"], [&"apricot", "Apricot", "f3a266"], [&"white", "White", "f6eee2"], [&"yellow", "Yellow", "f2cd3e"]],
	&"wisteria": [[&"lilac", "Lilac", "a48ad8"], [&"violet", "Violet", "7457bc"], [&"white", "White", "eeeade"], [&"pink", "Pink", "dc98be"]],
	&"honeysuckle": [[&"coral", "Coral", "ee7148"], [&"cream", "Cream", "f8d968"], [&"rose", "Rose", "dc5878"]],
	&"grape": [[&"purple", "Purple", "552d70"], [&"green", "Green", "bccc58"], [&"red", "Red", "93293f"]],
}
## season: [colour, share] that foliage turns; ivy and the rest differ in autumn.
const _SPRING := ["9dbb45", 0.3]
const _AUTUMN := {&"ivy": ["5c3626", 0.22], &"clematis": ["b0903a", 0.65], &"rose": ["9a5a28", 0.4],
	&"wisteria": ["d8ac2c", 0.85], &"honeysuckle": ["a08c36", 0.4], &"grape": ["b8442a", 0.85]}
const _WINTER := {&"ivy": ["46382a", 0.3], &"honeysuckle": ["6a5c38", 0.5]}

static var _meshes := {}
static var _materials := {}
static var _unbound: Array[ShaderMaterial] = []


static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(SPECIES.keys())
	return out


static func has(id: StringName) -> bool:
	return SPECIES.has(id)


static func info(id: StringName) -> Dictionary:
	if not SPECIES.has(id):
		return {}
	var row: Dictionary = (SPECIES[id] as Dictionary).duplicate(true)
	row.erase("bark")
	row["ends"] = ENDS.duplicate()
	return row


static func variants(id: StringName, part: StringName) -> int:
	if not SPECIES.has(id) or part not in PARTS:
		return 0
	return 0 if part == &"flower" and not _FLOWER_FORMS.has(id) else 2


static func stages(id: StringName, part: StringName) -> int:
	if variants(id, part) == 0:
		return 0
	return 3 if part == &"leaf" else (2 if part == &"flower" else 1)


static func stage_of(part: StringName, maturity: float) -> int:
	if part == &"leaf":
		return clampi(floori(maturity * 3.0), 0, 2)
	return 1 if part == &"flower" and maturity >= 0.6 else 0


static func shows(id: StringName, part: StringName, season: StringName) -> bool:
	if variants(id, part) == 0:
		return false
	var row: Dictionary = SPECIES[id]
	if part == &"stem":
		return true
	if part == &"flower" or (part == &"hang" and (id == &"wisteria" or id == &"grape")):
		return season in row.bloom_seasons
	return season != &"winter" or row.evergreen


static func colours(id: StringName) -> Array:
	var out := []
	for row: Array in COLOURS.get(id, []):
		out.append({"id": row[0], "label": row[1], "color": Color(str(row[2]))})
	return out


## The mesh of one piece, or null where the species has no such part.
static func mesh(id: StringName, part: StringName, stage := 2, variant := 0, level := 0) -> ArrayMesh:
	if variants(id, part) == 0:
		return null
	stage = clampi(stage, 0, stages(id, part) - 1)
	variant = clampi(variant, 0, variants(id, part) - 1)
	level = clampi(level, 0, LEVELS - 1)
	var cache := "%s/%s/%d/%d/%d" % [id, part, stage, variant, level]
	if not _meshes.has(cache):
		_meshes[cache] = _build(id, part, stage, variant, level)
	return _meshes[cache]


static func _build(id: StringName, part: StringName, stage: int, variant: int, level: int) -> ArrayMesh:
	var row: Dictionary = SPECIES[id]
	# One seed for both levels, so the far mesh keeps the near one's outline.
	var shapes := Shapes.new("%s/%s/%d" % [id, part, variant], level)
	match part:
		&"stem":
			shapes.stem(row.stem_radius, Color(str(row.bark)), id == &"wisteria", id == &"rose", variant)
		&"leaf":
			shapes.leaves(LEAVES[id], stage)
		&"flower":
			shapes.flowers(_FLOWER_FORMS[id], stage)
		&"hang":
			if id == &"wisteria":
				shapes.raceme(variant)
			elif id == &"grape":
				shapes.grapes(variant)
			else:
				shapes.strand(LEAVES[id], variant)
	var out := ArrayMesh.new()
	shapes.w.commit(out, null, "climber")
	out.resource_name = "%s_%s_%d_%d_%d" % [id, part, stage, variant, level]
	out.custom_aabb = out.get_aabb().grow(0.08)
	return out


## Width, height and depth of the mature near mesh (the stem: one metre of it).
static func size(id: StringName, part: StringName) -> Vector3:
	var found := mesh(id, part, 9, 1 if part == &"hang" else 0, 0)
	return found.get_aabb().size if found != null else Vector3.ZERO


## One shared material for every part of a species in a season and bloom colour.
## Set it as material_override. Unknown seasons and colours fall back to defaults.
static func material(id: StringName, season: StringName = &"summer", colour: StringName = &"") -> ShaderMaterial:
	if not SPECIES.has(id):
		return null
	if season not in SEASONS:
		season = &"summer"
	var bloom := Color.WHITE
	var picked := &""
	for row: Array in COLOURS[id]:
		if picked.is_empty() or row[0] == colour:
			picked = row[0]
			bloom = Color(str(row[2]))
	var cache := "%s/%s/%s" % [id, season, picked]
	if not _materials.has(cache):
		var made := ShaderMaterial.new()
		made.shader = SHADER
		made.set_shader_parameter(&"bloom_colour", bloom)
		var turn: Array = [null, 0.0]
		if season == &"spring":
			turn = _SPRING
		elif season == &"autumn":
			turn = _AUTUMN[id]
		elif season == &"winter":
			turn = _WINTER.get(id, ["6a5030", 0.7])
		if turn[0] != null:
			made.set_shader_parameter(&"season_colour", Color(str(turn[0])))
		made.set_shader_parameter(&"season_mix", turn[1])
		_materials[cache] = made
		_unbound.append(made)
	if not _unbound.is_empty():
		_bind()
	return _materials[cache]


## Each shared material joins the wind once. Without the service plants stand still.
static func _bind() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var locator := tree.root.get_node_or_null(^"ServiceLocator") if tree != null else null
	var environment: Object = locator.call(&"get_service", &"environment") if locator != null and locator.is_inside_tree() else null
	if environment == null:
		return
	for made in _unbound:
		environment.call(&"bind", made)
	_unbound.clear()
