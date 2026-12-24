extends RefCounted
## Build mode BM9.1: BM9.2's items as DetailRules asks for them: which slots each may fill and
## what suits a building. The library knows shapes, colours and prices.

const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")

## Which slots an item may fill by itself. One without any is only placed by the player, as the
## post mailbox: the garden of a house has one (LotGardens).
const ROLES := {
	&"pot_round": ["door_side", "pot"], &"pot_tall": ["door_side", "pot"], &"pot_cluster": ["door_side"],
	&"planter_box": ["planter"], &"planter_trough": ["planter"], &"window_box": ["window_box"], &"hanging_basket": ["wall_light"],
	&"shutter_louvre": ["shutter"], &"shutter_board": ["shutter"],
	&"light_lantern": ["door_light", "wall_light"], &"light_globe": ["door_light", "wall_light"], &"light_gooseneck": ["door_light", "wall_light"],
	&"light_bollard": ["door_side"],
	&"mailbox_wall": ["mailbox"], &"mailbox_bank": ["mailbox"], &"house_number": ["number"],
	&"bench": ["seat"], &"chair_bistro": ["chair"], &"chair_slat": ["chair"], &"table_round": ["table"], &"table_square": ["table"],
	&"menu_aframe": ["menu_board"], &"menu_wall": ["menu_board"], &"display_stand": ["display"], &"display_rack": ["display"],
	&"sign_blade": ["sign"], &"sign_plaque": ["sign"], &"canopy_glass": ["canopy"], &"canopy_slab": ["canopy"],
	&"vent_wall": ["vent"], &"ac_unit": ["vent"], &"vent_roof": ["roof_vent"],
	&"meter_box": ["service"], &"bins": ["yard"], &"pallet_stack": ["yard"], &"drum": ["yard"],
}
const BLOOMS: Array[String] = ["d8506a", "e0a12e", "f2f0e6", "8d6fc4", "e4607a"]
const GONE := "Item not available"

static var _items := {}


static func has(id: String) -> bool:
	return Decor.has(StringName(id))


## Every item by id: what info() says, with `id` and `sets` as text and `roles`. Shared, not to be changed.
static func by_id() -> Dictionary:
	if _items.is_empty():
		for id in Decor.ids():
			var about := Decor.info(id)
			about["id"] = String(id)
			about["roles"] = ROLES.get(id, [])
			_items[String(id)] = about
	return _items


static func items() -> Array:
	return by_id().values()


static func item(id: String) -> Dictionary:
	return by_id().get(id, {})


static func label_of(id: String) -> String:
	return str(item(id).get("label", GONE))


static func cents_of(id: String) -> int:
	return int(item(id).get("cents", 0))


## Whether it stands on something instead of hanging on a wall.
static func stands(about: Dictionary) -> bool:
	return about.get("mount", &"") in [&"ground", &"roof"]


static func sets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in Decor.collections():
		out.append({"id": String(id), "label": Decor.collection(id)["label"]})
	return out


## The set a building gets by itself. There is no use of its own for offices.
static func set_for(plan: BlockPlan) -> String:
	match plan.use_tag:
		&"civic":
			return "office"
		&"industrial":
			return "industrial"
		&"commercial", &"mixed_use":
			if plan.level_count() > 3 and plan.use_tag == &"commercial":
				return "office"
			return "cafe" if BuildDetail.roll(plan.seed_value, 0, 0, 0, 0, &"cafe") % 3 == 0 else "shop"
	return "apartment" if plan.level_count() > 3 else "cottage"


static func color_of(finish: String) -> Color:
	return Color.from_string(finish, Color.WHITE) if finish.begins_with("#") else BuildingMaterials.swatch(StringName(finish))


## One colour of flowers for a building.
static func bloom_of(seed_value: int) -> Color:
	return Color(BLOOMS[BuildDetail.roll(seed_value, 0, 0, 0, 0, &"bloom") % BLOOMS.size()])


## {slot: Color}: the player's finishes, else what goes with the building. `base`: the colours of its set.
static func colours(about: Dictionary, finishes: Dictionary, base: Dictionary, look: Dictionary) -> Dictionary:
	var out := {}
	for slot: Dictionary in about["slots"]:
		var id: StringName = slot["id"]
		var chosen := str(finishes.get(String(id), ""))
		if not chosen.is_empty():
			out[id] = color_of(chosen)
		elif about["family"] == &"shutter" and id == &"paint" and look.has("accent"):
			out[id] = BuildingMaterials.swatch(look["accent"])
		else:
			out[id] = base.get(id, slot["color"])
	return out
