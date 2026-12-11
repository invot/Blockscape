class_name CreatorPalette
extends RefCounted
## Tolerant parsing for the Finishes paint palette (lane H).
##
## The session publishes `paint_palette` (colour families of named paint colours)
## and `paint_color` (the current pick) on its snapshot. The HUD shows the
## families as chips, the colours as named paint chips, and previews the pick on
## every finish swatch. Nothing here knows a colour id: the snapshot is the data.

const NATURAL := &"natural"
const NATURAL_NAME := "Natural finish"
const SLOT_TRIM := &"trim"


## {natural_id, natural_name, categories: [{id, label, colors: [{id, name, color}]}]}.
## A missing or malformed palette is {} and the HUD shows no paint section.
## Colours without a parseable hex are skipped; empty families are dropped.
static func normalize(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var palette: Dictionary = raw
	var categories: Array[Dictionary] = []
	var seen: Dictionary = {}
	var raw_categories: Variant = palette.get("categories", [])
	if raw_categories is Array:
		for raw_category in raw_categories as Array:
			if not (raw_category is Dictionary):
				continue
			var category := _normalize_category(raw_category as Dictionary, seen)
			if not category.is_empty():
				categories.append(category)
	if categories.is_empty():
		return {}
	var natural_id := StringName(str(palette.get("natural_id", NATURAL)).strip_edges())
	if natural_id == &"":
		natural_id = NATURAL
	var natural_name := str(palette.get("natural_name", NATURAL_NAME)).strip_edges()
	return {
		"natural_id": natural_id,
		"natural_name": natural_name if not natural_name.is_empty() else NATURAL_NAME,
		"categories": categories,
	}


## The colour row for `color_id`, with its family id and label, or {}.
static func find_color(palette: Dictionary, color_id: StringName) -> Dictionary:
	for raw_category in palette.get("categories", []) as Array:
		var category: Dictionary = raw_category
		for raw_color in category["colors"] as Array:
			var row: Dictionary = raw_color
			if StringName(row["id"]) == color_id:
				var out := row.duplicate()
				out["category"] = category["id"]
				out["category_label"] = category["label"]
				return out
	return {}


## The family a colour belongs to, or &"" for natural or an unknown id.
static func category_of(palette: Dictionary, color_id: StringName) -> StringName:
	var row := find_color(palette, color_id)
	return StringName(row.get("category", &""))


## The current pick from a snapshot's `paint_color`. Natural, missing or unknown
## picks are {"id": natural}; a known pick carries its Color.
static func selection(palette: Dictionary, raw: Variant) -> Dictionary:
	var natural := StringName(palette.get("natural_id", NATURAL))
	var color_id := natural
	if raw is Dictionary:
		color_id = StringName(str((raw as Dictionary).get("id", natural)).strip_edges())
	elif raw is String or raw is StringName:
		color_id = StringName(str(raw).strip_edges())
	var row := find_color(palette, color_id)
	if row.is_empty():
		return {"id": natural, "name": str(palette.get("natural_name", NATURAL_NAME))}
	return row


## `swatch` (CreatorCatalog.swatch_of) with the paint colour on its paint slot:
## the trim (a curtain wall's mullions) or, by default, the wall field. The
## pattern, scale and sheen stay the finish's own.
static func painted_swatch(swatch: Dictionary, paint: Color) -> Dictionary:
	if swatch.is_empty():
		return swatch
	var out := swatch.duplicate()
	if StringName(out.get("paint_slot", &"")) == SLOT_TRIM:
		out["trim"] = paint
	else:
		out["color"] = paint
	return out


static func _normalize_category(raw: Dictionary, seen: Dictionary) -> Dictionary:
	var category_id := StringName(str(raw.get("id", "")).strip_edges())
	if category_id == &"":
		return {}
	var label := str(raw.get("label", "")).strip_edges()
	if label.is_empty():
		label = CreatorCatalog.humanize(category_id)
	var colors: Array[Dictionary] = []
	var raw_colors: Variant = raw.get("colors", [])
	if raw_colors is Array:
		for raw_color in raw_colors as Array:
			if not (raw_color is Dictionary):
				continue
			var row: Dictionary = raw_color
			var color_id := StringName(str(row.get("id", "")).strip_edges())
			var hex := str(row.get("hex", "")).strip_edges()
			if color_id == &"" or seen.has(color_id) or hex.is_empty() or not Color.html_is_valid(hex):
				continue
			seen[color_id] = true
			var color_name := str(row.get("name", "")).strip_edges()
			colors.append({
				"id": color_id,
				"name": color_name if not color_name.is_empty() else CreatorCatalog.humanize(color_id),
				"color": Color.html(hex),
			})
	if colors.is_empty():
		return {}
	return {"id": category_id, "label": label, "colors": colors}
