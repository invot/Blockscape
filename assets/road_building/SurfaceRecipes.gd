extends RefCounted
## Read-only SVG-derived sRGB pages. Callers own geometry, UV phase and tint.

const TABLE := preload("res://assets/road_building/surface_table.gd").RECORDS
const BASE := "res://assets/road_building/pages/rb_"


static func keys() -> PackedStringArray:
	return PackedStringArray(TABLE.keys())


## Unmatched shapes use the same asphalt tile under clipped component marks.
## Consumers request these separately so no overlay needs a second depth writer.
static func resolve(requested: String) -> Dictionary:
	var key := requested if TABLE.has(requested) else "asphalt"
	var row: Array = TABLE[key]
	var texture := load(BASE + key + ".png") as Texture2D
	var fixed := "both" if row[7] > 0.0 else "none"
	if key.begins_with("add_") or key.begins_with("end_"):
		fixed = "lower" if key.ends_with("left") else "upper"
	return {
		"key": key, "source": row[0], "view_box": row[1], "sha256": row[6],
		"left": row[2], "right": row[3], "top": row[4], "bottom": row[5],
		"repeat_m": row[7], "fixed_edge": fixed, "texture": texture,
		"mask": "alpha", "transform": "rotate", "color_space": "sRGB",
		"fallback": key != requested,
		"components": ["paint_white", "paint_yellow", "dash_white", "crossing", "stop", "sidewalk"] if key != requested else [],
	}
