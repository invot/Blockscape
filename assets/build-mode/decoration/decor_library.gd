extends RefCounted
## Build mode BM9.2: the small details of buildings. Preload; no class_name. Item and slot
## ids are saved, never rename. Frames: +x right, +y up, +z out of the wall or front; see
## agent-runs/build-mode/wave-9/BM9.2.interface.md.

const Shapes := preload("res://assets/build-mode/decoration/decor_shapes.gd")
const Layout := preload("res://assets/build-mode/decoration/decor_layout.gd")
const SHADER := preload("res://assets/build-mode/decoration/decor.gdshader")

const LEVELS := 2
## Catalogue version of these items; DetailRules offers newer ones only to newer rules.
const GEN := 1
## Price of an item the player adds or copies.
const CENTS := {
	&"pot_round": 3500, &"pot_tall": 5500, &"pot_cluster": 8000, &"planter_box": 7500, &"planter_trough": 16000,
	&"window_box": 6000, &"hanging_basket": 4500, &"shutter_louvre": 9000, &"shutter_board": 8000,
	&"light_lantern": 8500, &"light_globe": 7000, &"light_gooseneck": 9500, &"light_bollard": 12000,
	&"mailbox_post": 9000, &"mailbox_wall": 6500, &"mailbox_bank": 30000, &"house_number": 2500,
	&"bench": 18000, &"chair_bistro": 7000, &"chair_slat": 6500, &"table_round": 11000, &"table_square": 12000,
	&"parasol": 14000, &"menu_aframe": 6000, &"menu_wall": 5000, &"display_stand": 20000, &"display_rack": 16000,
	&"sign_fascia": 25000, &"sign_blade": 15000, &"sign_plaque": 7000, &"canopy_glass": 90000, &"canopy_slab": 120000,
	&"vent_wall": 6000, &"vent_roof": 14000, &"ac_unit": 45000, &"meter_box": 8000, &"downpipe": 4000,
	&"bins": 9000, &"pallet_stack": 3000, &"drum": 4000,
}
## Level 0 up to the first distance (m), level 1 up to the second, then hidden.
const ENDS: Array[float] = [25.0, 80.0]
## Large items stay longer.
const FAR_ENDS: Array[float] = [35.0, 160.0]
const SLOT_LABELS := {&"paint": "Paint", &"metal": "Metal", &"accent": "Accent", &"pot": "Pots",
	&"bloom": "Flowers", &"fabric": "Fabric"}
const SLOT_DEFAULTS := {&"paint": "5f7f6a", &"metal": "33383d", &"accent": "d9b36a", &"pot": "b5653f",
	&"bloom": "d8506a", &"fabric": "c8553d"}

## id: [label, family, mount, size, low corner, slots, scale x, scale y, free floor in front]
const ITEMS := {
	&"pot_round": ["Round pot", &"pot", &"ground", Vector3(0.42, 0.60, 0.42), Vector3(-0.21, 0, -0.21), [&"pot", &"bloom"], Vector2.ONE, Vector2.ONE, 0.0],
	&"pot_tall": ["Tall pot", &"pot", &"ground", Vector3(0.40, 1.05, 0.40), Vector3(-0.2, 0, -0.2), [&"pot", &"bloom"], Vector2.ONE, Vector2.ONE, 0.0],
	&"pot_cluster": ["Pot group", &"pot", &"ground", Vector3(0.85, 0.60, 0.45), Vector3(-0.425, 0, -0.225), [&"pot", &"bloom"], Vector2.ONE, Vector2.ONE, 0.0],
	&"planter_box": ["Planter box", &"planter", &"ground", Vector3(1.0, 0.65, 0.35), Vector3(-0.5, 0, -0.175), [&"paint", &"bloom"], Vector2(0.6, 2.0), Vector2.ONE, 0.0],
	&"planter_trough": ["Metal trough", &"planter", &"ground", Vector3(1.4, 0.80, 0.45), Vector3(-0.7, 0, -0.225), [&"metal", &"bloom"], Vector2(0.7, 2.0), Vector2.ONE, 0.0],
	&"window_box": ["Window box", &"planter", &"sill", Vector3(1.0, 0.40, 0.24), Vector3(-0.5, -0.2, 0), [&"paint", &"bloom"], Vector2(0.5, 2.2), Vector2.ONE, 0.0],
	&"hanging_basket": ["Hanging basket", &"planter", &"wall", Vector3(0.42, 0.70, 0.50), Vector3(-0.21, -0.65, 0), [&"metal", &"bloom"], Vector2.ONE, Vector2.ONE, 0.0],
	&"shutter_louvre": ["Louvred shutter", &"shutter", &"shutter", Vector3(0.45, 1.20, 0.05), Vector3.ZERO, [&"paint"], Vector2(0.7, 1.4), Vector2(0.5, 2.0), 0.0],
	&"shutter_board": ["Board shutter", &"shutter", &"shutter", Vector3(0.45, 1.20, 0.05), Vector3.ZERO, [&"paint", &"metal"], Vector2(0.7, 1.4), Vector2(0.5, 2.0), 0.0],
	&"light_lantern": ["Wall lantern", &"light", &"wall", Vector3(0.22, 0.42, 0.26), Vector3(-0.11, -0.21, 0), [&"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"light_globe": ["Globe light", &"light", &"wall", Vector3(0.22, 0.34, 0.28), Vector3(-0.11, -0.17, 0), [&"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"light_gooseneck": ["Gooseneck lamp", &"light", &"wall", Vector3(0.34, 0.36, 0.58), Vector3(-0.17, -0.18, 0), [&"metal", &"accent"], Vector2.ONE, Vector2.ONE, 0.0],
	&"light_bollard": ["Bollard light", &"light", &"ground", Vector3(0.18, 0.85, 0.18), Vector3(-0.09, 0, -0.09), [&"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"mailbox_post": ["Post mailbox", &"mailbox", &"ground", Vector3(0.28, 1.22, 0.46), Vector3(-0.14, 0, -0.23), [&"paint", &"accent"], Vector2.ONE, Vector2.ONE, 0.6],
	&"mailbox_wall": ["Wall mailbox", &"mailbox", &"wall", Vector3(0.38, 0.44, 0.14), Vector3(-0.19, -0.22, 0), [&"paint", &"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"mailbox_bank": ["Flat mailboxes", &"mailbox", &"wall", Vector3(1.0, 0.70, 0.16), Vector3(-0.5, -0.35, 0), [&"metal", &"paint"], Vector2(0.7, 1.5), Vector2.ONE, 0.0],
	&"house_number": ["House number", &"number", &"wall", Vector3(0.34, 0.20, 0.03), Vector3(-0.17, -0.1, 0), [&"paint", &"accent"], Vector2.ONE, Vector2.ONE, 0.0],
	&"bench": ["Bench", &"seating", &"ground", Vector3(1.4, 0.86, 0.55), Vector3(-0.7, 0, -0.275), [&"paint", &"metal"], Vector2(0.8, 1.4), Vector2.ONE, 0.5],
	&"chair_bistro": ["Bistro chair", &"seating", &"ground", Vector3(0.44, 0.88, 0.48), Vector3(-0.22, 0, -0.24), [&"metal", &"accent"], Vector2.ONE, Vector2.ONE, 0.0],
	&"chair_slat": ["Slat chair", &"seating", &"ground", Vector3(0.46, 0.86, 0.50), Vector3(-0.23, 0, -0.25), [&"paint", &"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"table_round": ["Round table", &"table", &"ground", Vector3(0.70, 0.75, 0.70), Vector3(-0.35, 0, -0.35), [&"accent", &"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"table_square": ["Square table", &"table", &"ground", Vector3(0.70, 0.75, 0.70), Vector3(-0.35, 0, -0.35), [&"paint", &"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"parasol": ["Parasol", &"table", &"ground", Vector3(1.9, 2.40, 1.9), Vector3(-0.95, 0, -0.95), [&"fabric", &"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"menu_aframe": ["Sidewalk menu", &"menu", &"ground", Vector3(0.60, 0.95, 0.55), Vector3(-0.3, 0, -0.275), [&"paint"], Vector2.ONE, Vector2.ONE, 0.0],
	&"menu_wall": ["Menu board", &"menu", &"wall", Vector3(0.55, 0.75, 0.05), Vector3(-0.275, -0.375, 0), [&"paint"], Vector2.ONE, Vector2.ONE, 0.0],
	&"display_stand": ["Produce stand", &"display", &"ground", Vector3(1.2, 0.95, 0.70), Vector3(-0.6, 0, -0.35), [&"paint", &"accent"], Vector2(0.7, 1.6), Vector2.ONE, 0.6],
	&"display_rack": ["Goods rack", &"display", &"ground", Vector3(0.90, 1.40, 0.45), Vector3(-0.45, 0, -0.225), [&"metal", &"accent"], Vector2.ONE, Vector2.ONE, 0.6],
	&"sign_fascia": ["Shop sign", &"sign", &"wall", Vector3(2.4, 0.45, 0.08), Vector3(-1.2, -0.225, 0), [&"paint", &"accent"], Vector2(0.6, 2.5), Vector2.ONE, 0.0],
	&"sign_blade": ["Hanging sign", &"sign", &"wall", Vector3(0.08, 0.55, 0.75), Vector3(-0.04, -0.275, 0), [&"paint", &"accent"], Vector2.ONE, Vector2.ONE, 0.0],
	&"sign_plaque": ["Name plaque", &"sign", &"wall", Vector3(0.60, 0.40, 0.03), Vector3(-0.3, -0.2, 0), [&"metal", &"paint"], Vector2.ONE, Vector2.ONE, 0.0],
	&"canopy_glass": ["Glass canopy", &"canopy", &"overhead", Vector3(2.4, 0.50, 1.10), Vector3(-1.2, -0.25, 0), [&"metal"], Vector2(0.7, 2.0), Vector2.ONE, 0.0],
	&"canopy_slab": ["Office canopy", &"canopy", &"overhead", Vector3(2.4, 0.30, 1.20), Vector3(-1.2, -0.15, 0), [&"paint", &"accent"], Vector2(0.7, 2.5), Vector2.ONE, 0.0],
	&"vent_wall": ["Wall vent", &"vent", &"wall", Vector3(0.50, 0.40, 0.10), Vector3(-0.25, -0.2, 0), [&"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"vent_roof": ["Roof vent", &"vent", &"roof", Vector3(0.60, 0.55, 0.60), Vector3(-0.3, 0, -0.3), [&"metal"], Vector2.ONE, Vector2.ONE, 0.0],
	&"ac_unit": ["Air conditioner", &"vent", &"wall", Vector3(0.85, 0.62, 0.34), Vector3(-0.425, -0.31, 0), [&"paint"], Vector2.ONE, Vector2.ONE, 0.0],
	&"meter_box": ["Meter box", &"service", &"wall", Vector3(0.45, 0.65, 0.18), Vector3(-0.225, -0.325, 0), [&"metal", &"accent"], Vector2.ONE, Vector2.ONE, 0.6],
	&"downpipe": ["Downpipe", &"service", &"wall", Vector3(0.16, 3.0, 0.14), Vector3(-0.08, 0, 0), [&"metal"], Vector2.ONE, Vector2(0.4, 5.0), 0.0],
	&"bins": ["Wheelie bins", &"service", &"ground", Vector3(1.30, 1.10, 0.70), Vector3(-0.65, 0, -0.35), [&"paint", &"accent"], Vector2.ONE, Vector2.ONE, 0.6],
	&"pallet_stack": ["Pallet stack", &"service", &"ground", Vector3(1.2, 0.75, 0.80), Vector3(-0.6, 0, -0.4), [&"paint"], Vector2.ONE, Vector2.ONE, 0.0],
	&"drum": ["Drum", &"service", &"ground", Vector3(0.60, 0.90, 0.60), Vector3(-0.3, 0, -0.3), [&"paint"], Vector2.ONE, Vector2.ONE, 0.0],
}

## id: [label, items, one colour for every slot name]
const COLLECTIONS := {
	&"cottage": ["Cottage",
		[&"shutter_board", &"shutter_louvre", &"window_box", &"pot_round", &"pot_cluster", &"planter_box",
			&"hanging_basket", &"light_lantern", &"mailbox_post", &"house_number", &"bench"],
		{&"paint": "5f7f6a", &"metal": "33383d", &"accent": "e0bd78", &"pot": "b5653f", &"bloom": "d8506a", &"fabric": "d9a066"}],
	&"apartment": ["Apartment",
		[&"shutter_louvre", &"window_box", &"planter_box", &"pot_tall", &"light_globe", &"mailbox_bank",
			&"mailbox_wall", &"house_number", &"canopy_glass", &"vent_wall", &"ac_unit", &"bins", &"downpipe", &"bench"],
		{&"paint": "3f5c73", &"metal": "4a5057", &"accent": "cfc6b4", &"pot": "8f9498", &"bloom": "e0a12e", &"fabric": "3f5c73"}],
	&"shop": ["Shop",
		[&"sign_fascia", &"sign_blade", &"display_stand", &"display_rack", &"light_gooseneck", &"planter_box",
			&"pot_tall", &"menu_aframe", &"house_number", &"downpipe"],
		{&"paint": "274a3f", &"metal": "2b2e31", &"accent": "e3b04b", &"pot": "3b4046", &"bloom": "f0e2c2", &"fabric": "2f7f72"}],
	&"cafe": ["Café",
		[&"chair_bistro", &"chair_slat", &"table_round", &"table_square", &"parasol", &"menu_aframe", &"menu_wall",
			&"pot_tall", &"planter_box", &"hanging_basket", &"light_globe", &"sign_blade", &"sign_fascia"],
		{&"paint": "7a3b33", &"metal": "2e3033", &"accent": "e8d3a8", &"pot": "c07a52", &"bloom": "e4607a", &"fabric": "b8402f"}],
	&"office": ["Office",
		[&"canopy_slab", &"canopy_glass", &"planter_trough", &"pot_tall", &"light_bollard", &"sign_plaque",
			&"house_number", &"vent_roof", &"vent_wall", &"ac_unit", &"bench"],
		{&"paint": "d7d9da", &"metal": "5b646c", &"accent": "2f6f8f", &"pot": "4a4f54", &"bloom": "f2f0e6", &"fabric": "5b646c"}],
	&"industrial": ["Industrial",
		[&"vent_wall", &"vent_roof", &"ac_unit", &"meter_box", &"downpipe", &"bins", &"pallet_stack", &"drum",
			&"light_gooseneck", &"light_bollard", &"sign_plaque", &"house_number"],
		{&"paint": "4d6a86", &"metal": "8b9298", &"accent": "e2a11d", &"pot": "6d7277", &"bloom": "d9d3c0", &"fabric": "e2a11d"}],
}

static var _meshes := {}
static var _materials := {}
static var _instanced: ShaderMaterial


static func ids(family := &"", collection := &"") -> Array[StringName]:
	var out: Array[StringName] = []
	var from: Array = ITEMS.keys() if collection == &"" else COLLECTIONS.get(collection, ["", []])[1]
	for id: StringName in from:
		if family == &"" or ITEMS[id][1] == family:
			out.append(id)
	return out


static func has(id: StringName) -> bool:
	return ITEMS.has(id)


static func info(id: StringName) -> Dictionary:
	if not ITEMS.has(id):
		return {}
	var row: Array = ITEMS[id]
	var slots: Array[Dictionary] = []
	for slot: StringName in row[5]:
		slots.append({"id": slot, "label": SLOT_LABELS[slot], "color": Color(SLOT_DEFAULTS[slot])})
	var within: Array[StringName] = []
	for set_id: StringName in COLLECTIONS:
		if id in COLLECTIONS[set_id][1]:
			within.append(set_id)
	var extent := box(id)
	return {"id": id, "label": row[0], "family": row[1], "mount": row[2], "size": row[3], "box": extent,
		"footprint": Rect2(extent.position.x, extent.position.z, extent.size.x, extent.size.z),
		"slots": slots, "cents": CENTS[id], "gen": GEN, "sets": within,
		"stands": row[2] if row[2] == &"ground" or row[2] == &"roof" else &"wall",
		"tris": mesh(id).surface_get_array_index_len(0) / 3, "scale_x": row[6], "scale_y": row[7], "walk_clear": row[8], "collections": within,
		"ends": (FAR_ENDS if maxf(row[3].x, row[3].y) >= 1.2 else ENDS).duplicate()}


## The local extent, for placement and overlap tests. Empty for an unknown id.
static func box(id: StringName, scale := Vector3.ONE, text := "") -> AABB:
	if not ITEMS.has(id):
		return AABB()
	var size: Vector3 = ITEMS[id][3]
	var low: Vector3 = ITEMS[id][4]
	if id == &"house_number":
		size.x = 0.12 + 0.11 * Shapes.number_text(text).length()
		low.x = -size.x * 0.5
	return AABB(low * scale, size * scale)


## Shared, one surface; null for an unknown id. Never edit the result.
static func mesh(id: StringName, level := 0, text := "") -> ArrayMesh:
	if not ITEMS.has(id):
		return null
	level = clampi(level, 0, LEVELS - 1)
	var written := Shapes.number_text(text) if id == &"house_number" else ""
	var key := "%s|%d|%s" % [id, level, written]
	if not _meshes.has(key):
		_meshes[key] = Shapes.build(id, level, written)
	return _meshes[key]


## `colours` is {slot id: Color}; slots not named keep their default. Cached per colour set.
static func material(id: StringName, colours := {}) -> ShaderMaterial:
	if not ITEMS.has(id):
		return null
	var chosen := tints(id, colours)
	var key := chosen[0].to_html(false) + chosen[1].to_html(false)
	if not _materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = SHADER
		made.set_shader_parameter(&"tint_1", chosen[0])
		made.set_shader_parameter(&"tint_2", chosen[1])
		_materials[key] = made
	return _materials[key]


## One material for every item in a batch, in any colours. MultiMesh with use_colors and
## use_custom_data: instance colour = first slot of info.slots, custom data = second.
static func instanced_material() -> ShaderMaterial:
	if _instanced == null:
		_instanced = ShaderMaterial.new()
		_instanced.shader = SHADER
		_instanced.set_shader_parameter(&"instanced", true)
	return _instanced


## The two tints of an item for a batch, as material() would use them.
static func tints(id: StringName, colours := {}) -> Array[Color]:
	var out: Array[Color] = []
	if ITEMS.has(id):
		for slot: StringName in ITEMS[id][5]:
			var value: Variant = colours.get(slot, colours.get(String(slot), SLOT_DEFAULTS[slot]))
			out.append(value if value is Color else Color(str(value)))
	while out.size() < 2:
		out.append(Color.WHITE)
	return out


## 0 or 1 for the mesh level, -1 = too far to draw.
static func level_for(distance_m: float, id := &"") -> int:
	var ends: Array[float] = ENDS
	if ITEMS.has(id) and maxf(ITEMS[id][3].x, ITEMS[id][3].y) >= 1.2:
		ends = FAR_ENDS
	return 0 if distance_m <= ends[0] else 1 if distance_m <= ends[1] else -1


static func collections() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(COLLECTIONS.keys())
	return out


static func collection(id: StringName) -> Dictionary:
	if not COLLECTIONS.has(id):
		return {}
	var colours := {}
	for slot: StringName in COLLECTIONS[id][2]:
		colours[slot] = Color(COLLECTIONS[id][2][slot])
	return {"id": id, "label": COLLECTIONS[id][0], "items": ids(&"", id), "colours": colours}


## A deterministic example set on a facade; see the interface file for the fields.
static func arrange(collection_id: StringName, facade: Dictionary) -> Array[Dictionary]:
	return Layout.arrange(collection_id, facade, box)


static func keep_clear(facade: Dictionary) -> AABB:
	return Layout.keep_clear(facade)
