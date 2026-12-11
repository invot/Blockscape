class_name CreatorCatalog
extends RefCounted
## Static copy and tolerant parsing for the Building Creator catalog (BC1.4).
##
## The seven tab ids are the frozen ones in docs/building-creator/DESIGN.md. The
## HUD renders whatever the session snapshot supplies; with no catalog it shows an
## empty state that names the module still to land. Nothing here knows a tool class.

## DESIGN.md tab order. Never reorder: it is the player's reading order.
const TAB_IDS: Array[StringName] = [
	&"structure",
	&"roofs",
	&"openings",
	&"finishes",
	&"details",
	&"site",
	&"templates",
]

const LABELS := {
	&"structure": "Structure",
	&"roofs": "Roofs",
	&"openings": "Openings",
	&"finishes": "Finishes",
	&"details": "Exterior Details",
	&"site": "Site",
	&"templates": "Templates",
}

const ICONS := {
	&"structure": &"ti-square-rounded",
	&"roofs": &"ti-home-2",
	&"openings": &"ti-square",
	&"finishes": &"ti-droplet",
	&"details": &"ti-armchair",
	&"site": &"ti-road",
	&"templates": &"ti-grid-dots",
}

const HINTS := {
	&"structure": "Blocks and walls draw the exterior shell.",
	&"roofs": "Roof pieces cap each storey and its eaves.",
	&"openings": "Doors, windows and storefronts cut the facade.",
	&"finishes": "Swatches recolor the named material slots.",
	&"details": "Porches, rails, balconies and exterior signs.",
	&"site": "Driveways, parking and curb transitions.",
	&"templates": "Saved designs, their variants and colorways.",
}

const EMPTY_TITLES := {
	&"structure": "Structure tools are not connected yet",
	&"roofs": "Roof tools are not connected yet",
	&"openings": "Opening tools are not connected yet",
	&"finishes": "Finish tools are not connected yet",
	&"details": "Detail tools are not connected yet",
	&"site": "Site tools are not connected yet",
	&"templates": "The template library is not connected yet",
}

const EMPTY_BODIES := {
	&"structure": "Blocks, full walls, half walls and fences appear here when the structure module lands.",
	&"roofs": "Gable, hip, flat and parapet roof pieces appear here.",
	&"openings": "Residential and commercial doors and windows appear here.",
	&"finishes": "Stucco, siding, masonry and curtain-wall finishes appear here.",
	&"details": "Porches, decks, rails, columns and awnings appear here.",
	&"site": "Garages, driveways, parking stamps and curb cuts appear here.",
	&"templates": "Saved templates, facade variants and colorways appear here.",
}


static func has_tab(id: StringName) -> bool:
	return TAB_IDS.has(id)


static func tab_label(id: StringName) -> String:
	return str(LABELS.get(id, LABELS[&"structure"]))


static func tab_icon(id: StringName) -> StringName:
	return StringName(ICONS.get(id, ICONS[&"structure"]))


static func tab_hint(id: StringName) -> String:
	return str(HINTS.get(id, HINTS[&"structure"]))


static func empty_title(id: StringName) -> String:
	return str(EMPTY_TITLES.get(id, EMPTY_TITLES[&"structure"]))


static func empty_body(id: StringName) -> String:
	return str(EMPTY_BODIES.get(id, EMPTY_BODIES[&"structure"]))


## Tool rows for one tab. Accepts the snapshot's `catalog` dictionary
## (tab id -> array) and a flat array whose rows carry a `tab` key.
static func entries_for(catalog: Variant, tab_id: StringName) -> Array[Dictionary]:
	if catalog is Dictionary:
		var by_tab: Dictionary = catalog
		if by_tab.has(tab_id):
			return normalize(by_tab[tab_id])
		if by_tab.has(String(tab_id)):
			return normalize(by_tab[String(tab_id)])
		return []
	if catalog is Array:
		var rows: Array = []
		for raw in catalog as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			if StringName(str(row.get("tab", &""))) == tab_id:
				rows.append(row)
		return normalize(rows)
	return []


## Normalized tool rows: id, label, icon, available, hint, plus every extra key
## the producer sent (family, controls, swatches, swatch, slots, …). Extras are
## kept verbatim so the HUD can render a descriptor without a second channel.
## Unknown shapes are skipped, a bare id string is accepted, and every base field
## has a safe default.
static func normalize(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in _as_rows(value):
		var row := _normalize_row(raw)
		if not row.is_empty():
			out.append(row)
	return out


## True when the snapshot carries at least one tool row in any tab. An early
## session may publish a tool id before its catalog; the HUD then keeps the
## humanised name instead of claiming a tool the active tab does not own.
static func has_any_entries(catalog: Variant) -> bool:
	if catalog is Dictionary:
		for key in (catalog as Dictionary).keys():
			if not normalize((catalog as Dictionary)[key]).is_empty():
				return true
		return false
	if catalog is Array:
		return not normalize(catalog).is_empty()
	return false


## "half_wall" -> "Half wall". Stable fallback for an id the catalog omits.
static func humanize(id: StringName) -> String:
	var text := String(id).replace("_", " ").strip_edges()
	if text.is_empty():
		return ""
	return text.substr(0, 1).to_upper() + text.substr(1)


static func _as_rows(value: Variant) -> Array:
	if value is Array:
		return value as Array
	if value is Dictionary:
		# A single tab may be given as {tool_id: descriptor}. Keep insertion order.
		var rows: Array = []
		var by_id: Dictionary = value
		for key in by_id.keys():
			var entry: Variant = by_id[key]
			if entry is Dictionary:
				var row: Dictionary = (entry as Dictionary).duplicate()
				if not row.has("id"):
					row["id"] = key
				rows.append(row)
			elif entry is String:
				rows.append({"id": key, "label": str(entry)})
			else:
				rows.append({"id": key})
		return rows
	return []


static func _normalize_row(raw: Variant) -> Dictionary:
	var tool_id := &""
	var label := ""
	var icon := &""
	var available := true
	var hint := ""
	var out: Dictionary = {}
	if raw is Dictionary:
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		out = row
		tool_id = StringName(str(row.get("id", row.get("tool_id", &""))).strip_edges())
		label = str(row.get("label", row.get("name", ""))).strip_edges()
		icon = StringName(str(row.get("icon", "")).strip_edges())
		if row.has("available"):
			available = bool(row.get("available", true))
		elif row.has("disabled"):
			available = not bool(row.get("disabled", false))
		hint = str(row.get("hint", row.get("description", ""))).strip_edges()
	elif raw is String or raw is StringName:
		tool_id = StringName(str(raw).strip_edges())
	if tool_id == &"":
		return {}
	if label.is_empty():
		label = humanize(tool_id)
	out["id"] = tool_id
	out["label"] = label
	out["icon"] = icon
	out["available"] = available
	out["hint"] = hint
	# The tile draws the parsed material; the raw hex stays beside it because the
	# tool strip's finish chips read the hex string. A row that is already
	# normalized (the HUD merges two catalogs, then reads a tab) must survive a
	# second pass, so a material dictionary passes through unchanged.
	var raw_swatch: Variant = out.get("swatch", null)
	var material: Dictionary = {}
	if raw_swatch is Dictionary:
		material = (raw_swatch as Dictionary).duplicate(true)
	else:
		material = swatch_of(out)
	var hex := str(out.get("swatch_hex", ""))
	if not material.is_empty():
		var field: Variant = material.get("color", null)
		if field is Color:
			hex = "#" + (field as Color).to_html(false)
	out["swatch"] = material
	out["swatch_hex"] = hex
	return out


## The row for one tool inside one tab, or {} when the tab does not own it.
static func entry_for(catalog: Variant, tab_id: StringName, tool_id: StringName) -> Dictionary:
	if tool_id == &"":
		return {}
	for row in entries_for(catalog, tab_id):
		if StringName(str(row.get("id", &""))) == tool_id:
			return row
	return {}


## The row for one tool in the tab that owns it: {tab, row}, or {}.
## A tab switch keeps the armed tool, so the title and strip must resolve the
## descriptor from the tool's own tab, never from whichever tab is on screen.
static func entry_with_tab(catalog: Variant, tool_id: StringName) -> Dictionary:
	if tool_id == &"":
		return {}
	for tab_id in TAB_IDS:
		var row := entry_for(catalog, tab_id, tool_id)
		if not row.is_empty():
			return {"tab": tab_id, "row": row}
	return {}


## The item families a tab publishes, in first-seen order. Empty when the
## producer sends flat rows; the HUD then hides its family filter.
static func families(entries: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for row in entries:
		var family := StringName(str(row.get("family", &"")))
		if family != &"" and not out.has(family):
			out.append(family)
	return out


## Rows for one family. An empty family is the "All" filter and returns the list.
static func filter_family(entries: Array[Dictionary], family: StringName) -> Array[Dictionary]:
	if family == &"":
		return entries
	var out: Array[Dictionary] = []
	for row in entries:
		if StringName(str(row.get("family", &""))) == family:
			out.append(row)
	return out


## A quantity with its unit, for the context panel. Strings pass through; a
## number gains the tab's unit so the player never reads a bare figure.
static func format_quantity(value: Variant, unit: String = "") -> String:
	if value is int or value is float:
		var number := float(value)
		if unit.is_empty():
			return str(int(value)) if value is int else "%.2f" % number
		match unit:
			"m", "m²", "m2":
				return "%.2f %s" % [number, "m²" if unit == "m2" else unit]
			"deg", "°":
				return "%.0f°" % number
			"stories", "count", "items":
				return "%d %s" % [int(roundf(number)), unit]
			"ratio":
				return "%.0f%%" % (number * 100.0)
		return "%.2f %s" % [number, unit]
	var text := str(value).strip_edges()
	if unit.is_empty() or text.ends_with(unit):
		return text
	return "%s %s" % [text, unit]


## The material a finish row shows on its tile, or {} when the row has no
## parseable `swatch` colour. Every other key is optional: no pattern draws flat,
## no `trim_swatch` derives a lighter joint colour from the field.
static func swatch_of(row: Dictionary) -> Dictionary:
	if not _is_color(row.get("swatch", null)):
		return {}
	var field := _to_color(row["swatch"])
	var trim := field.lightened(0.35)
	if _is_color(row.get("trim_swatch", null)):
		trim = _to_color(row["trim_swatch"])
	var pattern := StringName(str(row.get("pattern", "")).strip_edges())
	if pattern == &"":
		pattern = &"flat"
	return {
		"color": field,
		"trim": trim,
		"pattern": pattern,
		"scale_m": clampf(_number(row.get("pattern_scale_m", 1.0), 1.0), 0.02, 20.0),
		"metallic": clampf(_number(row.get("metallic", 0.0), 0.0), 0.0, 1.0),
		"roughness": clampf(_number(row.get("roughness", 0.8), 0.8), 0.0, 1.0),
		# The slot a paint colour recolours (CreatorPalette.painted_swatch).
		"paint_slot": StringName(str(row.get("paint_slot", "wall_field")).strip_edges()),
	}


## True when a normalized row carries a material, whatever form `swatch` took.
static func has_swatch(row: Dictionary) -> bool:
	var material: Variant = row.get("swatch", {})
	if material is Dictionary:
		return not (material as Dictionary).is_empty()
	return _is_color(material)


static func _is_color(value: Variant) -> bool:
	if value is Color:
		return true
	if value is String or value is StringName:
		var text := str(value).strip_edges()
		return not text.is_empty() and Color.html_is_valid(text)
	return false


static func _to_color(value: Variant) -> Color:
	if value is Color:
		return value
	return Color.html(str(value).strip_edges())


static func _number(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		return float(value)
	return fallback
