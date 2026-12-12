class_name CatalogTree
extends RefCounted
## HUD v2 (PROPOSAL §8.3): the catalog's collapse rule, written once for any data.
##
## A tree is `[{id, label, icon, enabled, disabled_reason, cta, subs, items}]`. After
## `normalize()`:
##   * a sub-category with no items is dropped;
##   * a category left with exactly one sub shows that sub's items directly (no level
##     with one child is drawn);
##   * a sub whose label equals its category's label is a repeated label: the category's
##     subs fold into one item list instead;
##   * an enabled category with no items, no subs and no placeholder is dropped (a
##     disabled one stays: its reason and call to action are the content);
##   * a category whose label equals the mode's label takes the place of the mode level:
##     when it is the only category the drawer draws no category column at all.
## Every category ends with `subs` or `items`, never both, and every key present.


static func normalize(tree: Array, parent_label: String = "") -> Array:
	var out: Array = []
	for raw in tree:
		if not (raw is Dictionary):
			continue
		var category := _category(raw as Dictionary)
		var label := str(category["label"])
		var subs: Array = []
		for raw_sub in category["subs"]:
			if not (raw_sub is Dictionary):
				continue
			var sub: Dictionary = raw_sub
			var items: Array = sub.get("items", []) if sub.get("items", []) is Array else []
			if items.is_empty():
				continue
			subs.append({
				"id": StringName(str(sub.get("id", &""))),
				"label": str(sub.get("label", "")),
				"items": items.duplicate(true),
			})
		var repeats := false
		for sub in subs:
			if _same(str(sub["label"]), label):
				repeats = true
		if subs.size() == 1 or repeats:
			var lifted: Array = (category["items"] as Array).duplicate(true)
			for sub in subs:
				lifted.append_array(sub["items"])
			category["items"] = lifted
			subs = []
		category["subs"] = subs
		if not subs.is_empty():
			category["items"] = []
		var empty := subs.is_empty() and (category["items"] as Array).is_empty()
		if empty and bool(category["enabled"]):
			continue
		out.append(category)
	# One category that only repeats the mode's own label: its level is not drawn.
	if out.size() == 1 and parent_label != "" and _same(str(out[0]["label"]), parent_label):
		out[0]["label"] = ""
	return out


## True when the renderer should draw the category column (more than one category).
static func shows_categories(tree: Array) -> bool:
	return tree.size() > 1


## Every (parent label, child label) pair in a normalized tree, for the no-repeat test.
static func label_pairs(tree: Array, mode_label: String) -> Array:
	var pairs: Array = []
	for category in tree:
		pairs.append([mode_label, str(category.get("label", ""))])
		for sub in category.get("subs", []):
			pairs.append([str(category.get("label", "")), str(sub.get("label", ""))])
			for item in sub.get("items", []):
				pairs.append([str(sub.get("label", "")), item_label(item)])
		for item in category.get("items", []):
			pairs.append([str(category.get("label", "")), item_label(item)])
	return pairs


static func item_label(item: Variant) -> String:
	if not (item is Dictionary):
		return ""
	var row: Dictionary = item
	for key in ["label", "title", "text"]:
		if row.has(key):
			return str(row[key])
	return ""


static func _category(raw: Dictionary) -> Dictionary:
	var subs: Variant = raw.get("subs", [])
	var items: Variant = raw.get("items", [])
	return {
		"id": StringName(str(raw.get("id", &""))),
		"label": str(raw.get("label", "")),
		"icon": StringName(str(raw.get("icon", ""))),
		"enabled": bool(raw.get("enabled", true)),
		"disabled_reason": str(raw.get("disabled_reason", "")),
		"cta": (raw.get("cta", {}) as Dictionary).duplicate(true) if raw.get("cta", {}) is Dictionary else {},
		"subs": (subs as Array).duplicate(true) if subs is Array else [],
		"items": (items as Array).duplicate(true) if items is Array else [],
	}


static func _same(a: String, b: String) -> bool:
	return a.strip_edges().to_lower() == b.strip_edges().to_lower() and a.strip_edges() != ""
