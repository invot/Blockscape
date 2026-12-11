class_name PaintPalette
extends RefCounted
## Named exterior paint colours for the Finishes tab, grouped by colour family.
##
## Pure data plus lookups, like FacadeCatalog. A paint colour recolours one named
## slot of a finish (FacadeCatalog `paint_slot`): the wall field for render,
## siding, masonry, timber and metal, the mullion frame for a curtain wall. The
## pattern and its shading stay the finish's own.
##
## Ids are published once and never renamed: a paint record will reference them
## by name once the Studio paints (BC4.1), so a rename is a save-format break
## (skills/01 §5b). `natural` is not a colour: it keeps each finish's own colours.
##
## Greys run white to black; every other family runs light to dark.

const NATURAL := &"natural"
const NATURAL_NAME := "Natural finish"

const CATEGORIES: Array[Dictionary] = [
	{
		"id": &"greys",
		"label": "Greys",
		"colors": [
			{"id": &"fresh_snow", "name": "Fresh Snow", "hex": "#f6f5f1"},
			{"id": &"warm_linen", "name": "Warm Linen", "hex": "#ece8df"},
			{"id": &"stone_mist", "name": "Stone Mist", "hex": "#d3cfc6"},
			{"id": &"harbor_fog", "name": "Harbor Fog", "hex": "#bdbbb4"},
			{"id": &"silver_gull", "name": "Silver Gull", "hex": "#a5a5a0"},
			{"id": &"ashen_path", "name": "Ashen Path", "hex": "#8c8e8a"},
			{"id": &"pewter_row", "name": "Pewter Row", "hex": "#71736f"},
			{"id": &"basalt_grey", "name": "Basalt Grey", "hex": "#565854"},
			{"id": &"iron_dusk", "name": "Iron Dusk", "hex": "#3a3c3a"},
			{"id": &"soot_hollow", "name": "Soot Hollow", "hex": "#232423"},
		],
	},
	{
		"id": &"reds",
		"label": "Reds",
		"colors": [
			{"id": &"faded_rose", "name": "Faded Rose", "hex": "#e6c9c1"},
			{"id": &"rose_plaster", "name": "Rose Plaster", "hex": "#c68a7c"},
			{"id": &"poppy_field", "name": "Poppy Field", "hex": "#c0473c"},
			{"id": &"barn_red", "name": "Barn Red", "hex": "#a94a3f"},
			{"id": &"brick_ember", "name": "Brick Ember", "hex": "#8e3a31"},
			{"id": &"oxbow_gate", "name": "Oxbow Gate", "hex": "#742f2c"},
			{"id": &"wine_cellar", "name": "Wine Cellar", "hex": "#5a2426"},
			{"id": &"bitter_cherry", "name": "Bitter Cherry", "hex": "#451d20"},
		],
	},
	{
		"id": &"oranges",
		"label": "Oranges",
		"colors": [
			{"id": &"apricot_cream", "name": "Apricot Cream", "hex": "#f0dcc0"},
			{"id": &"peach_sand", "name": "Peach Sand", "hex": "#ebc79e"},
			{"id": &"amber_dune", "name": "Amber Dune", "hex": "#e0a96b"},
			{"id": &"copper_kettle", "name": "Copper Kettle", "hex": "#ce8a4e"},
			{"id": &"rust_lantern", "name": "Rust Lantern", "hex": "#b96b39"},
			{"id": &"pumpkin_hill", "name": "Pumpkin Hill", "hex": "#a2562d"},
			{"id": &"cinnamon_bark", "name": "Cinnamon Bark", "hex": "#8a4726"},
			{"id": &"burnt_clay", "name": "Burnt Clay", "hex": "#6e371f"},
		],
	},
	{
		"id": &"yellows",
		"label": "Yellows",
		"colors": [
			{"id": &"vanilla_chalk", "name": "Vanilla Chalk", "hex": "#f4ead0"},
			{"id": &"soft_butter", "name": "Soft Butter", "hex": "#f0e1ae"},
			{"id": &"dried_straw", "name": "Dried Straw", "hex": "#e7d48f"},
			{"id": &"mimosa_path", "name": "Mimosa Path", "hex": "#dfc46a"},
			{"id": &"old_gold", "name": "Old Gold", "hex": "#d0ae55"},
			{"id": &"mustard_hill", "name": "Mustard Hill", "hex": "#bc9540"},
			{"id": &"bronze_wheat", "name": "Bronze Wheat", "hex": "#a07c33"},
			{"id": &"aged_brass", "name": "Aged Brass", "hex": "#856627"},
		],
	},
	{
		"id": &"greens",
		"label": "Greens",
		"colors": [
			{"id": &"pale_sage", "name": "Pale Sage", "hex": "#dce3d2"},
			{"id": &"celery_haze", "name": "Celery Haze", "hex": "#c9d6b8"},
			{"id": &"sage_hedge", "name": "Sage Hedge", "hex": "#a9bc96"},
			{"id": &"olive_grove", "name": "Olive Grove", "hex": "#8a9e6e"},
			{"id": &"fern_hollow", "name": "Fern Hollow", "hex": "#6b8455"},
			{"id": &"pine_thicket", "name": "Pine Thicket", "hex": "#4e6a45"},
			{"id": &"laurel_shade", "name": "Laurel Shade", "hex": "#38523a"},
			{"id": &"spruce_dusk", "name": "Spruce Dusk", "hex": "#26382c"},
		],
	},
	{
		"id": &"blues",
		"label": "Blues",
		"colors": [
			{"id": &"powder_mist", "name": "Powder Mist", "hex": "#d8e2e8"},
			{"id": &"cornflower", "name": "Cornflower", "hex": "#b9cbd8"},
			{"id": &"washed_denim", "name": "Washed Denim", "hex": "#93aec2"},
			{"id": &"slate_tide", "name": "Slate Tide", "hex": "#6e90ab"},
			{"id": &"delft_tile", "name": "Delft Tile", "hex": "#52779a"},
			{"id": &"storm_shingle", "name": "Storm Shingle", "hex": "#3e5f80"},
			{"id": &"admiral_deep", "name": "Admiral Deep", "hex": "#2c4763"},
			{"id": &"midnight_cove", "name": "Midnight Cove", "hex": "#1e3247"},
		],
	},
	{
		"id": &"purples",
		"label": "Purples",
		"colors": [
			{"id": &"lilac_mist", "name": "Lilac Mist", "hex": "#dcd3e0"},
			{"id": &"wisteria_bloom", "name": "Wisteria Bloom", "hex": "#c6b6ce"},
			{"id": &"dusty_mauve", "name": "Dusty Mauve", "hex": "#ac96ae"},
			{"id": &"heather_hill", "name": "Heather Hill", "hex": "#8e7594"},
			{"id": &"grape_stem", "name": "Grape Stem", "hex": "#6f5878"},
			{"id": &"plum_velvet", "name": "Plum Velvet", "hex": "#574260"},
			{"id": &"aubergine", "name": "Aubergine", "hex": "#402f48"},
			{"id": &"nightshade", "name": "Nightshade", "hex": "#2c2135"},
		],
	},
	{
		"id": &"browns",
		"label": "Browns",
		"colors": [
			{"id": &"sand_bar", "name": "Sand Bar", "hex": "#e9ddc6"},
			{"id": &"wheat_sheaf", "name": "Wheat Sheaf", "hex": "#dcc9a6"},
			{"id": &"almond_husk", "name": "Almond Husk", "hex": "#cbb188"},
			{"id": &"camel_saddle", "name": "Camel Saddle", "hex": "#b99767"},
			{"id": &"toasted_nut", "name": "Toasted Nut", "hex": "#a07c4e"},
			{"id": &"chestnut_hill", "name": "Chestnut Hill", "hex": "#85603a"},
			{"id": &"walnut_shell", "name": "Walnut Shell", "hex": "#66472c"},
			{"id": &"dark_roast", "name": "Dark Roast", "hex": "#4a3220"},
		],
	},
]


static func categories() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in CATEGORIES:
		out.append((raw as Dictionary).duplicate(true))
	return out


## True for `natural` and for every palette colour id.
static func has_color(color_id: StringName) -> bool:
	return color_id == NATURAL or not color(color_id).is_empty()


## {id, name, hex, category, category_label} for one colour, or {} when unknown
## (including `natural`, which has no hex).
static func color(color_id: StringName) -> Dictionary:
	for raw in CATEGORIES:
		var category: Dictionary = raw
		for entry in category["colors"] as Array:
			var row: Dictionary = entry
			if StringName(str(row["id"])) == color_id:
				return {
					"id": color_id,
					"name": str(row["name"]),
					"hex": str(row["hex"]),
					"category": StringName(str(category["id"])),
					"category_label": str(category["label"]),
				}
	return {}


static func color_count() -> int:
	var count := 0
	for raw in CATEGORIES:
		count += ((raw as Dictionary)["colors"] as Array).size()
	return count


## The palette as the HUD snapshot publishes it.
static func snapshot() -> Dictionary:
	return {
		"natural_id": NATURAL,
		"natural_name": NATURAL_NAME,
		"categories": categories(),
	}


## The `paint_color` snapshot row for the session's current pick.
static func selection(color_id: StringName) -> Dictionary:
	var row := color(color_id)
	if row.is_empty():
		return {"id": NATURAL, "name": NATURAL_NAME, "hex": "", "category": &""}
	return row
