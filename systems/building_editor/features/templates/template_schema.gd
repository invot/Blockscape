class_name TemplateSchema
extends RefCounted
## BC4.3 — the template record stored inside BuildingBlueprint.authoring["template"].
##
## A template shares its plan, story heights and massing (the authoring `stories`)
## across facade variants. A variant may change its roof, its exterior style and
## finish slots, and its exterior attachments. Openings are either `shared` (the
## template's positions and dimensions) or `custom` (a deep copy the player may
## move, add, remove or resize on its own); switching back to `shared` parks the
## custom layout instead of deleting it.
##
## Everything here is value data: String, StringName-free String keys, float,
## int, bool, Array and Dictionary. The record survives .tres, to_dict()/from_dict()
## and a JSON export because no Resource id is ever stored, and because
## BuildingBlueprint.validate() ignores unknown authoring keys. The serializer in
## data/ is read-only for this task.
##
## Stable ids: template_id, variant_id and colorway_id are minted once by
## Ids.next() and never rebuilt from geometry. A duplicated record mints fresh ids
## for the copy's template, variant, opening rows and attachments, so no two
## records share an identity.

const KEY := "template"
const VERSION := 1

const MAX_ID_LENGTH := 64
const MAX_NAME_LENGTH := 60
const MAX_VARIANTS := 12
const MAX_COLORWAYS := 12
const MAX_ATTACHMENTS := 16
const MAX_STORY_MAPS := 20
const MAX_ROWS_PER_STORY := 256

const LAYOUT_SHARED := &"shared"
const LAYOUT_CUSTOM := &"custom"
const LAYOUTS: Array[StringName] = [LAYOUT_SHARED, LAYOUT_CUSTOM]

## Named material slots (BC3.2's FacadeCatalog.palette ids). A colorway remaps
## these names and nothing else. `trim` is the wall trim band finish here; an
## opening's trim profile is a separate catalog and stays on the opening row.
const SLOT_WALL_FIELD := &"wall_field"
const SLOT_WALL_BASE := &"wall_base"
const SLOT_TRIM := &"trim"
const SLOT_CORNICE := &"cornice"
const SLOT_FRAME := &"frame"
const SLOT_GLASS := &"glass"
const SLOT_IDS: Array[StringName] = [
	SLOT_WALL_FIELD, SLOT_WALL_BASE, SLOT_TRIM, SLOT_CORNICE, SLOT_FRAME, SLOT_GLASS,
]
const PAINT_SLOTS: Array[StringName] = [SLOT_WALL_FIELD, SLOT_WALL_BASE, SLOT_TRIM, SLOT_CORNICE]

const CODE_MALFORMED := &"template_malformed"
const CODE_NO_AUTHORING := &"template_no_authoring"
const CODE_BAD_ID := &"template_bad_id"
const CODE_BAD_NAME := &"template_bad_name"
const CODE_BAD_STYLE := &"template_bad_style"
const CODE_BAD_VARIANT := &"template_bad_variant"
const CODE_BAD_COLORWAY := &"template_bad_colorway"
const CODE_BAD_SLOT := &"colorway_bad_slot"
const CODE_BAD_FINISH := &"colorway_bad_finish"
const CODE_LAYOUT := &"variant_bad_layout"
const CODE_LIMIT := &"template_limit"
const CODE_VARIANT_MISSING := &"variant_missing"
const CODE_COLORWAY_MISSING := &"colorway_missing"


# --- records -----------------------------------------------------------------


## A valid one-variant template with no openings, attachments or extra colorways.
static func empty(
	template_id: StringName,
	name: String,
	style_id: StringName,
	facade: StringName = &"brick"
) -> Dictionary:
	var id_text := String(template_id)
	if id_text.is_empty():
		id_text = String(Ids.next(&"tmpl"))
	var safe_style := String(style_id)
	if safe_style.is_empty():
		safe_style = "greybox"
	var record := {
		"version": VERSION,
		"template_id": id_text,
		"name": name.strip_edges(),
		"style_id": safe_style,
		"shared_openings": {},
		"variants": [],
		"colorways": [],
	}
	var variant := _new_variant(name, safe_style, &"FLAT", facade, LAYOUT_SHARED, {})
	(record["variants"] as Array).append(variant)
	record["selected"] = {"variant_id": str(variant["variant_id"]), "colorway_id": ""}
	return record


## A template built from an assembled blueprint: its shared openings become the
## `shared` layout, and the first variant mirrors the shell's roof, facade and
## style. Empty for a legacy shell with no authoring (it has no stories to share).
static func capture(blueprint: BuildingBlueprint, template_id: StringName, name: String) -> Dictionary:
	if blueprint == null or not blueprint.has_authoring():
		return {}
	var resolved_name := name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = blueprint.name
	if resolved_name.strip_edges().is_empty():
		resolved_name = "Untitled template"
	var style_id := String(blueprint.style_id)
	if style_id.is_empty():
		style_id = "greybox"
	var facade := ExteriorAssembly.facade_option({"facade": blueprint.facade_material_id})
	var record := empty(template_id, resolved_name, StringName(style_id), facade)
	record["shared_openings"] = shared_openings_from(blueprint.authoring)
	var variant: Dictionary = (record["variants"] as Array)[0]
	variant["roof"] = ExteriorAssembly.roof_name(blueprint.roof_type)
	variant["facade"] = String(facade)
	# The default colorway names no slot: it is the design's own look, so
	# selecting it is a no-op and a variant's own facade still drives the
	# finish. A colorway never invents geometry.
	var colorway_id := String(Ids.next(&"cw"))
	(record["colorways"] as Array).append({
		"colorway_id": colorway_id,
		"name": "Default",
		"slots": {},
	})
	record["selected"] = {"variant_id": str(variant["variant_id"]), "colorway_id": colorway_id}
	return record


## The record carried by a blueprint, or {} when it has none. The copy is deep,
## so a caller can transform it without touching the resource.
static func read(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint == null or not blueprint.has_authoring():
		return {}
	return read_authoring(blueprint.authoring)


static func read_authoring(authoring: Dictionary) -> Dictionary:
	if not authoring.has(KEY):
		return {}
	var raw: Variant = authoring[KEY]
	if not (raw is Dictionary):
		return {}
	return (raw as Dictionary).duplicate(true)


## A new authoring Dictionary with the record attached. The input is untouched.
## A legacy authoring block with no stories is returned as-is: a template needs
## stories to share, and BuildingBlueprint.validate() would refuse the result.
static func attach(authoring: Dictionary, record: Dictionary) -> Dictionary:
	var out := authoring.duplicate(true)
	if out.is_empty() or not out.has("stories"):
		return out
	out[KEY] = record.duplicate(true)
	return out


## Every story's `openings` bucket, keyed by story id. The storage shape is a
## plain Dictionary so it survives JSON.
static func shared_openings_from(authoring: Dictionary) -> Dictionary:
	var out := {}
	var stories: Variant = authoring.get("stories", [])
	if not (stories is Array):
		return out
	for raw in stories as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		var story_id := str(story.get("story_id", ""))
		if story_id.is_empty():
			continue
		var features: Variant = story.get("features", {})
		var rows: Array[Dictionary] = []
		if features is Dictionary:
			var stored: Variant = (features as Dictionary).get("openings", [])
			if stored is Array:
				for item in stored as Array:
					if item is Dictionary:
						rows.append((item as Dictionary).duplicate(true))
		out[story_id] = rows
	return out


# --- validation --------------------------------------------------------------


## Structural validation with a player-readable reason. `ok` false never means
## "partly valid": callers refuse the whole record.
static func validate(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return _refusal(CODE_MALFORMED, "A template must be a record.")
	var record: Dictionary = value
	if int(record.get("version", 0)) != VERSION:
		return _refusal(CODE_MALFORMED, "This template has an unknown version.")
	var template_id := str(record.get("template_id", ""))
	if template_id.is_empty() or template_id.length() > MAX_ID_LENGTH or not _is_safe_id(template_id):
		return _refusal(CODE_BAD_ID, "A template needs a stable id.")
	var name := str(record.get("name", "")).strip_edges()
	if name.is_empty() or name.length() > MAX_NAME_LENGTH:
		return _refusal(CODE_BAD_NAME, "A template needs a name of at most %d characters." % MAX_NAME_LENGTH)
	if str(record.get("style_id", "")).strip_edges().is_empty():
		return _refusal(CODE_BAD_STYLE, "A template needs a stable style id.")
	if not (record.get("shared_openings", null) is Dictionary):
		return _refusal(CODE_MALFORMED, "The shared opening layout is not a map.")
	var shared_ok := _validate_opening_map(record.get("shared_openings", {}))
	if not shared_ok.is_empty():
		return _refusal(CODE_MALFORMED, shared_ok)

	var variants: Variant = record.get("variants", null)
	if not (variants is Array) or (variants as Array).is_empty():
		return _refusal(CODE_BAD_VARIANT, "A template needs at least one variant.")
	if (variants as Array).size() > MAX_VARIANTS:
		return _refusal(CODE_LIMIT, "A template holds at most %d variants." % MAX_VARIANTS)
	var seen_variants: Dictionary = {}
	for raw in variants as Array:
		if not (raw is Dictionary):
			return _refusal(CODE_BAD_VARIANT, "A variant row is not a record.")
		var variant: Dictionary = raw
		var variant_id := str(variant.get("variant_id", ""))
		if variant_id.is_empty() or variant_id.length() > MAX_ID_LENGTH or not _is_safe_id(variant_id):
			return _refusal(CODE_BAD_VARIANT, "A variant needs a stable id.")
		if seen_variants.has(variant_id):
			return _refusal(CODE_BAD_VARIANT, "Two variants share the id '%s'." % variant_id)
		seen_variants[variant_id] = true
		var variant_name := str(variant.get("name", "")).strip_edges()
		if variant_name.is_empty() or variant_name.length() > MAX_NAME_LENGTH:
			return _refusal(CODE_BAD_VARIANT, "Variant '%s' needs a name." % variant_id)
		if str(variant.get("style_id", "")).strip_edges().is_empty():
			return _refusal(CODE_BAD_STYLE, "Variant '%s' needs a stable style id." % variant_id)
		if not _valid_roof(str(variant.get("roof", ""))):
			return _refusal(CODE_BAD_VARIANT, "Variant '%s' names an unknown roof." % variant_id)
		if not BuildingCosts.is_known_facade(StringName(str(variant.get("facade", "")))):
			return _refusal(CODE_BAD_VARIANT, "Variant '%s' names an unknown facade." % variant_id)
		if not LAYOUTS.has(StringName(str(variant.get("layout", "")))):
			return _refusal(CODE_LAYOUT, "Variant '%s' is neither shared nor custom." % variant_id)
		if not (variant.get("custom_openings", null) is Dictionary):
			return _refusal(CODE_MALFORMED, "Variant '%s' has no custom opening map." % variant_id)
		var custom_ok := _validate_opening_map(variant.get("custom_openings", {}))
		if not custom_ok.is_empty():
			return _refusal(CODE_MALFORMED, custom_ok)
		var slots: Variant = variant.get("slots", {})
		if not (slots is Dictionary):
			return _refusal(CODE_BAD_VARIANT, "Variant '%s' has no slot map." % variant_id)
		var slot_problem := _validate_slot_map(slots, variant_id)
		if not str(slot_problem["reason"]).is_empty():
			return _refusal(StringName(str(slot_problem["code"])), str(slot_problem["reason"]))
		var attachments: Variant = variant.get("attachments", [])
		if not (attachments is Array):
			return _refusal(CODE_BAD_VARIANT, "Variant '%s' has no attachment list." % variant_id)
		if (attachments as Array).size() > MAX_ATTACHMENTS:
			return _refusal(CODE_LIMIT, "A variant holds at most %d attachments." % MAX_ATTACHMENTS)
		for raw_attachment in attachments as Array:
			if not (raw_attachment is Dictionary):
				return _refusal(CODE_BAD_VARIANT, "An attachment row is not a record.")
			var attachment: Dictionary = raw_attachment
			if str(attachment.get("placement_id", "")).is_empty():
				return _refusal(CODE_BAD_VARIANT, "An attachment needs a stable id.")
			if str(attachment.get("story_id", "")).is_empty():
				return _refusal(CODE_BAD_VARIANT, "An attachment needs a story id.")
			var descriptor_id := str(attachment.get("descriptor_id", ""))
			if descriptor_id.is_empty() or DetailsCatalog.descriptor(StringName(descriptor_id)) == null:
				return _refusal(CODE_BAD_VARIANT, "Attachment '%s' names an unknown detail." % descriptor_id)
			if DetailPlacement.from_dict(attachment) == null:
				return _refusal(CODE_BAD_VARIANT, "Attachment '%s' has an invalid anchor." % descriptor_id)

	var colorways: Variant = record.get("colorways", null)
	if not (colorways is Array):
		return _refusal(CODE_BAD_COLORWAY, "A template needs a colorway list.")
	if (colorways as Array).size() > MAX_COLORWAYS:
		return _refusal(CODE_LIMIT, "A template holds at most %d colorways." % MAX_COLORWAYS)
	var seen_colorways: Dictionary = {}
	for raw in colorways as Array:
		if not (raw is Dictionary):
			return _refusal(CODE_BAD_COLORWAY, "A colorway row is not a record.")
		var colorway: Dictionary = raw
		var colorway_id := str(colorway.get("colorway_id", ""))
		if colorway_id.is_empty() or colorway_id.length() > MAX_ID_LENGTH or not _is_safe_id(colorway_id):
			return _refusal(CODE_BAD_COLORWAY, "A colorway needs a stable id.")
		if seen_colorways.has(colorway_id):
			return _refusal(CODE_BAD_COLORWAY, "Two colorways share the id '%s'." % colorway_id)
		seen_colorways[colorway_id] = true
		var colorway_name := str(colorway.get("name", "")).strip_edges()
		if colorway_name.is_empty() or colorway_name.length() > MAX_NAME_LENGTH:
			return _refusal(CODE_BAD_COLORWAY, "Colorway '%s' needs a name." % colorway_id)
		var slots: Variant = colorway.get("slots", {})
		if not (slots is Dictionary):
			return _refusal(CODE_BAD_COLORWAY, "Colorway '%s' has no slot map." % colorway_id)
		var slot_problem := _validate_slot_map(slots, colorway_id)
		if not str(slot_problem["reason"]).is_empty():
			return _refusal(StringName(str(slot_problem["code"])), str(slot_problem["reason"]))

	var selected: Variant = record.get("selected", {})
	if not (selected is Dictionary):
		return _refusal(CODE_MALFORMED, "The selection is not a record.")
	return {"ok": true, "reason_code": &"", "reason": ""}


# --- reading rows ------------------------------------------------------------


static func variants(record: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = record.get("variants", [])
	if raw is Array:
		for item in raw as Array:
			if item is Dictionary:
				out.append((item as Dictionary).duplicate(true))
	return out


static func colorways(record: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = record.get("colorways", [])
	if raw is Array:
		for item in raw as Array:
			if item is Dictionary:
				out.append((item as Dictionary).duplicate(true))
	return out


## Index into `variants` for a variant id; -1 when it is not there.
static func variant_index(record: Dictionary, variant_id: StringName) -> int:
	var raw: Variant = record.get("variants", [])
	if not (raw is Array):
		return -1
	var list: Array = raw
	for index in list.size():
		var row: Variant = list[index]
		if row is Dictionary and str((row as Dictionary).get("variant_id", "")) == String(variant_id):
			return index
	return -1


static func find_variant(record: Dictionary, variant_id: StringName) -> Dictionary:
	var index := variant_index(record, variant_id)
	if index < 0:
		return {}
	var rows := variants(record)
	if index >= rows.size():
		return {}
	return rows[index]


static func find_colorway(record: Dictionary, colorway_id: StringName) -> Dictionary:
	var raw: Variant = record.get("colorways", [])
	if not (raw is Array):
		return {}
	for item in raw as Array:
		if item is Dictionary and str((item as Dictionary).get("colorway_id", "")) == String(colorway_id):
			return (item as Dictionary).duplicate(true)
	return {}


## The stored selection. An empty variant id means "no explicit choice".
static func selected(record: Dictionary) -> Dictionary:
	var raw: Variant = record.get("selected", {})
	if not (raw is Dictionary):
		return {"variant_id": "", "colorway_id": ""}
	var selection: Dictionary = raw
	return {
		"variant_id": str(selection.get("variant_id", "")),
		"colorway_id": str(selection.get("colorway_id", "")),
	}


## The opening rows a variant resolves to, deep-copied. `shared` reads the
## template layout; `custom` reads the variant's parked map (which may be empty
## because the player removed every opening).
static func opening_rows(record: Dictionary, variant_id: StringName, story_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var variant := find_variant(record, variant_id)
	if variant.is_empty():
		return out
	var map_value: Variant = record.get("shared_openings", {})
	if StringName(str(variant.get("layout", ""))) == LAYOUT_CUSTOM:
		map_value = variant.get("custom_openings", {})
	if not (map_value is Dictionary):
		return out
	var rows: Variant = (map_value as Dictionary).get(String(story_id), [])
	if not (rows is Array):
		return out
	for item in rows as Array:
		if item is Dictionary:
			out.append((item as Dictionary).duplicate(true))
	return out


## The merged slot map a resolved blueprint receives: the variant's assignments
## first, the colorway on top. String keys, String values.
static func slot_map(record: Dictionary, variant_id: StringName, colorway_id: StringName) -> Dictionary:
	var out := {}
	var variant := find_variant(record, variant_id)
	if not variant.is_empty():
		out = _plain_slots(variant.get("slots", {}))
	var colorway := find_colorway(record, colorway_id)
	if not colorway.is_empty():
		var slots := _plain_slots(colorway.get("slots", {}))
		for key in slots.keys():
			out[key] = slots[key]
	return out


## One colorway's named slots, deep-copied. Empty for an unknown id.
static func colorway_slots(record: Dictionary, colorway_id: StringName) -> Dictionary:
	var colorway := find_colorway(record, colorway_id)
	if colorway.is_empty():
		return {}
	return _plain_slots(colorway.get("slots", {}))


## Every attachment id any variant owns. The resolver strips these rows from the
## shared detail buckets before it adds the chosen variant's attachments, so a
## second resolve is identical and another variant's porch never leaks through.
static func owned_attachment_ids(record: Dictionary) -> Dictionary:
	var out := {}
	for variant in variants(record):
		var raw: Variant = variant.get("attachments", [])
		if not (raw is Array):
			continue
		for item in raw as Array:
			if item is Dictionary:
				var id := str((item as Dictionary).get("placement_id", ""))
				if not id.is_empty():
					out[id] = true
	return out


## Move the process-wide Ids counters past every id this record already holds.
## Ids.next() counters start at zero in a new process, so without this pass the
## first copy, variant or colorway after a restart reuses `tmpl_1` / `var_1` /
## `cw_1` and writes a duplicate id into the stored file. Reading a record is the
## one place a stored id enters the running game, so every read path calls this.
static func observe_ids(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var record: Dictionary = value
	_observe_id(str(record.get("template_id", "")))
	_observe_opening_map(record.get("shared_openings", {}))
	var raw_variants: Variant = record.get("variants", [])
	if raw_variants is Array:
		for raw in raw_variants as Array:
			if not (raw is Dictionary):
				continue
			var variant: Dictionary = raw
			_observe_id(str(variant.get("variant_id", "")))
			_observe_opening_map(variant.get("custom_openings", {}))
			var raw_attachments: Variant = variant.get("attachments", [])
			if raw_attachments is Array:
				for item in raw_attachments as Array:
					if item is Dictionary:
						_observe_id(str((item as Dictionary).get("placement_id", "")))
	var raw_colorways: Variant = record.get("colorways", [])
	if raw_colorways is Array:
		for raw in raw_colorways as Array:
			if raw is Dictionary:
				_observe_id(str((raw as Dictionary).get("colorway_id", "")))


static func _observe_opening_map(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var map: Dictionary = value
	for key in map.keys():
		var rows: Variant = map[key]
		if not (rows is Array):
			continue
		for item in rows as Array:
			if item is Dictionary:
				_observe_id(str((item as Dictionary).get("opening_id", "")))


static func _observe_id(text: String) -> void:
	if not text.is_empty():
		Ids.observe(StringName(text))


## A shape-only hash: heights, blocks, components and the resolved roof. Ids,
## color slots and finish assignments are deliberately absent, so a duplicated
## story, a colorway change or a renamed id cannot move it while a real shape or
## roof change can.
static func geometry_signature(authoring: Dictionary, roof: String = "") -> int:
	var rows: Array = []
	var stories: Variant = authoring.get("stories", [])
	if stories is Array:
		for raw in stories as Array:
			if not (raw is Dictionary):
				continue
			var story: Dictionary = raw
			var blocks: Array = []
			var raw_blocks: Variant = story.get("blocks", [])
			if raw_blocks is Array:
				for block_raw in raw_blocks as Array:
					if not (block_raw is Dictionary):
						continue
					var rect_value: Variant = (block_raw as Dictionary).get("rect", null)
					if rect_value is Rect2:
						var rect: Rect2 = rect_value
						blocks.append([
							rect.position.x, rect.position.y, rect.size.x, rect.size.y,
						])
			var components: Array = []
			var raw_components: Variant = story.get("components", [])
			if raw_components is Array:
				for component_raw in raw_components as Array:
					if not (component_raw is Dictionary):
						continue
					var component: Dictionary = component_raw
					var a: Variant = component.get("a", null)
					var b: Variant = component.get("b", null)
					if not (a is Vector2) or not (b is Vector2):
						continue
					components.append([
						str(component.get("kind", "")),
						(a as Vector2).x, (a as Vector2).y,
						(b as Vector2).x, (b as Vector2).y,
						float(component.get("height", 0.0)),
						float(component.get("thickness", 0.0)),
					])
			rows.append([
				float(story.get("height", 0.0)),
				blocks,
				components,
			])
	return hash(var_to_bytes([rows, roof.strip_edges().to_upper()]))


# --- record transforms -------------------------------------------------------


## Store a selection. An empty id means "keep the current one"; an unknown id is
## refused so a stale row cannot silently point at nothing.
static func select(record: Dictionary, variant_id: StringName, colorway_id: StringName) -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	var copy := record.duplicate(true)
	var current := selected(copy)
	var next_variant := String(variant_id)
	if next_variant.is_empty():
		next_variant = str(current["variant_id"])
	if variant_index(copy, StringName(next_variant)) < 0:
		return _record_refusal(_refusal(CODE_VARIANT_MISSING, "That variant is not in this template."))
	var next_colorway := String(colorway_id)
	if next_colorway.is_empty():
		next_colorway = str(current["colorway_id"])
	if not next_colorway.is_empty() and find_colorway(copy, StringName(next_colorway)).is_empty():
		return _record_refusal(_refusal(CODE_COLORWAY_MISSING, "That colorway is not in this template."))
	copy["selected"] = {"variant_id": next_variant, "colorway_id": next_colorway}
	return {"ok": true, "template": copy, "reason_code": &"", "reason": ""}


## Switch one variant between Shared and Custom. Switching to Custom seeds a deep
## copy of the shared rows when no custom layout exists yet. Switching to Shared
## only changes the flag: the custom rows stay parked in the record.
static func set_layout(record: Dictionary, variant_id: StringName, layout: StringName) -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	if not LAYOUTS.has(layout):
		return _record_refusal(_refusal(CODE_LAYOUT, "An opening layout is shared or custom."))
	var index := variant_index(record, variant_id)
	if index < 0:
		return _record_refusal(_refusal(CODE_VARIANT_MISSING, "That variant is not in this template."))
	var copy := record.duplicate(true)
	var variant: Dictionary = (copy["variants"] as Array)[index]
	if StringName(str(variant.get("layout", ""))) == layout:
		return {"ok": true, "template": copy, "reason_code": &"", "reason": ""}
	if layout == LAYOUT_CUSTOM and (variant.get("custom_openings", {}) as Dictionary).is_empty():
		variant["custom_openings"] = _copy_openings(copy.get("shared_openings", {}), false)
	variant["layout"] = String(layout)
	return {"ok": true, "template": copy, "reason_code": &"", "reason": ""}


static func rename(record: Dictionary, name: String) -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	var trimmed := name.strip_edges()
	if trimmed.is_empty() or trimmed.length() > MAX_NAME_LENGTH:
		return _record_refusal(_refusal(CODE_BAD_NAME,
			"A template name is 1 to %d characters." % MAX_NAME_LENGTH))
	var copy := record.duplicate(true)
	copy["name"] = trimmed
	return {"ok": true, "template": copy, "reason_code": &"", "reason": ""}


## Replace one story's custom opening rows and make the variant custom. This is
## the move/add/remove/resize seam: the caller passes the full row list, the
## schema validates it and switches the layout. An empty list is a legal custom
## layout (every opening removed), and the shared rows stay untouched.
static func set_custom_openings(
	record: Dictionary,
	variant_id: StringName,
	story_id: StringName,
	rows: Array
) -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	var index := variant_index(record, variant_id)
	if index < 0:
		return _record_refusal(_refusal(CODE_VARIANT_MISSING, "That variant is not in this template."))
	if String(story_id).is_empty():
		return _record_refusal(_refusal(CODE_MALFORMED, "A custom layout needs a story id."))
	var probe := {String(story_id): rows}
	var problem := _validate_opening_map(probe)
	if not problem.is_empty():
		return _record_refusal(_refusal(CODE_MALFORMED, problem))
	var copy := record.duplicate(true)
	var variant: Dictionary = (copy["variants"] as Array)[index]
	if not (variant.get("custom_openings", {}) is Dictionary):
		variant["custom_openings"] = {}
	var custom: Dictionary = variant["custom_openings"]
	custom[String(story_id)] = _copy_rows(rows)
	variant["layout"] = String(LAYOUT_CUSTOM)
	return {"ok": true, "template": copy, "reason_code": &"", "reason": ""}


## Append a colorway that remaps named material slots only. The slots are
## validated against the catalogs; nothing about the plan or the openings moves.
static func add_colorway(record: Dictionary, name: String, slots: Dictionary) -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	if (record["colorways"] as Array).size() >= MAX_COLORWAYS:
		return _record_refusal(_refusal(CODE_LIMIT,
			"A template holds at most %d colorways." % MAX_COLORWAYS))
	var trimmed := name.strip_edges()
	if trimmed.is_empty() or trimmed.length() > MAX_NAME_LENGTH:
		return _record_refusal(_refusal(CODE_BAD_NAME,
			"A colorway name is 1 to %d characters." % MAX_NAME_LENGTH))
	var problem := _validate_slot_map(slots, trimmed)
	if not str(problem["reason"]).is_empty():
		return _record_refusal(_refusal(StringName(str(problem["code"])), str(problem["reason"])))
	# A record read from disk may hold ids this process has not minted yet.
	observe_ids(record)
	var copy := record.duplicate(true)
	var colorway := {
		"colorway_id": String(Ids.next(&"cw")),
		"name": trimmed,
		"slots": _plain_slots(slots),
	}
	(copy["colorways"] as Array).append(colorway)
	var output_check := validate(copy)
	if not bool(output_check["ok"]):
		return _record_refusal(output_check)
	return {
		"ok": true,
		"template": copy,
		"colorway_id": StringName(str(colorway["colorway_id"])),
		"reason_code": &"",
		"reason": "",
	}


## Append a variant that shares the template's style id and starts from the
## shared opening layout (seeded into a custom map when `layout` is custom).
static func add_variant(
	record: Dictionary,
	name: String,
	roof: StringName,
	facade: StringName,
	layout: StringName = LAYOUT_SHARED
) -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	if (record["variants"] as Array).size() >= MAX_VARIANTS:
		return _record_refusal(_refusal(CODE_LIMIT, "A template holds at most %d variants." % MAX_VARIANTS))
	var trimmed := name.strip_edges()
	if trimmed.is_empty() or trimmed.length() > MAX_NAME_LENGTH:
		return _record_refusal(_refusal(CODE_BAD_NAME,
			"A variant name is 1 to %d characters." % MAX_NAME_LENGTH))
	if not LAYOUTS.has(layout):
		return _record_refusal(_refusal(CODE_LAYOUT, "An opening layout is shared or custom."))
	if not BuildingCosts.is_known_facade(facade):
		return _record_refusal(_refusal(CODE_BAD_VARIANT, "That facade is not in the price table."))
	observe_ids(record)
	var copy := record.duplicate(true)
	var variant := _new_variant(trimmed, StringName(str(copy.get("style_id", "greybox"))),
		roof, facade, layout, {})
	if layout == LAYOUT_CUSTOM:
		variant["custom_openings"] = _copy_openings(copy.get("shared_openings", {}), false)
	(copy["variants"] as Array).append(variant)
	var output_check := validate(copy)
	if not bool(output_check["ok"]):
		return _record_refusal(output_check)
	return {"ok": true, "template": copy, "variant_id": StringName(str(variant["variant_id"])),
		"reason_code": &"", "reason": ""}


## Deep copy of one variant under fresh ids: the variant, its custom opening rows
## and its attachments. The copy is independent of its source in identity and in
## value, so editing one never changes the other.
static func duplicate_variant(record: Dictionary, variant_id: StringName, name: String = "") -> Dictionary:
	var check := validate(record)
	if not bool(check["ok"]):
		return _record_refusal(check)
	if (record["variants"] as Array).size() >= MAX_VARIANTS:
		return _record_refusal(_refusal(CODE_LIMIT, "A template holds at most %d variants." % MAX_VARIANTS))
	var index := variant_index(record, variant_id)
	if index < 0:
		return _record_refusal(_refusal(CODE_VARIANT_MISSING, "That variant is not in this template."))
	observe_ids(record)
	var copy := record.duplicate(true)
	var source: Dictionary = (copy["variants"] as Array)[index]
	var duplicated := source.duplicate(true)
	duplicated["variant_id"] = String(Ids.next(&"var"))
	var source_name := str(source.get("name", "Variant"))
	var wanted := name.strip_edges()
	duplicated["name"] = wanted if not wanted.is_empty() else "%s copy" % source_name
	if duplicated["name"].length() > MAX_NAME_LENGTH:
		duplicated["name"] = str(duplicated["name"]).substr(0, MAX_NAME_LENGTH)
	duplicated["custom_openings"] = _copy_openings(source.get("custom_openings", {}), true)
	duplicated["attachments"] = _remint_attachments(source.get("attachments", []))
	(copy["variants"] as Array).insert(index + 1, duplicated)
	var output_check := validate(copy)
	if not bool(output_check["ok"]):
		return _record_refusal(output_check)
	return {"ok": true, "template": copy, "variant_id": StringName(str(duplicated["variant_id"])),
		"reason_code": &"", "reason": ""}


# --- internals ---------------------------------------------------------------


static func _new_variant(
	name: String,
	style_id: StringName,
	roof: StringName,
	facade: StringName,
	layout: StringName,
	slots: Dictionary
) -> Dictionary:
	return {
		"variant_id": String(Ids.next(&"var")),
		"name": name.strip_edges(),
		"style_id": String(style_id),
		"roof": String(roof),
		"facade": String(facade),
		"layout": String(layout),
		"custom_openings": {},
		"attachments": [],
		"slots": slots.duplicate(true),
	}


## Deep copy of an opening map. `remint` mints a fresh opening id per row and
## keeps the anchor, so a duplicated variant owns its own rows.
static func _copy_openings(value: Variant, remint: bool) -> Dictionary:
	var out := {}
	if not (value is Dictionary):
		return out
	var map: Dictionary = value
	for key in map.keys():
		var rows: Variant = map[key]
		var copied: Array = []
		if rows is Array:
			for item in rows as Array:
				if not (item is Dictionary):
					continue
				var row: Dictionary = (item as Dictionary).duplicate(true)
				if remint:
					row["opening_id"] = String(Ids.next(&"open"))
				copied.append(row)
		out[str(key)] = copied
	return out


static func _copy_rows(rows: Array) -> Array:
	var out: Array = []
	for item in rows:
		if item is Dictionary:
			out.append((item as Dictionary).duplicate(true))
	return out


static func _remint_attachments(value: Variant) -> Array:
	var out: Array = []
	if not (value is Array):
		return out
	for item in value as Array:
		if not (item is Dictionary):
			continue
		var row: Dictionary = (item as Dictionary).duplicate(true)
		row["placement_id"] = String(Ids.next(&"detail"))
		out.append(row)
	return out


static func _plain_slots(value: Variant) -> Dictionary:
	var out := {}
	if not (value is Dictionary):
		return out
	var map: Dictionary = value
	for key in map.keys():
		var text := str(map[key])
		if not text.is_empty():
			out[str(key)] = text
	return out


## Keys: code (StringName), reason (String). An empty reason means the map is fine.
static func _validate_slot_map(value: Variant, owner: String) -> Dictionary:
	if not (value is Dictionary):
		return {"code": CODE_BAD_SLOT, "reason": "The slot map of '%s' is not a record." % owner}
	var map: Dictionary = value
	for key in map.keys():
		var problem := _slot_problem(str(key), str(map[key]))
		if not bool(problem["ok"]):
			return {
				"code": StringName(str(problem["code"])),
				"reason": "In '%s': %s" % [owner, str(problem["reason"])],
			}
	return {"code": &"", "reason": ""}


## Keys: ok, code, reason. A slot either names a catalog entry for that slot or
## it does not; there is no silent fallback.
static func _slot_problem(slot_text: String, value_text: String) -> Dictionary:
	var slot := StringName(slot_text)
	if not SLOT_IDS.has(slot):
		return {"ok": false, "code": CODE_BAD_SLOT,
			"reason": "Slot '%s' is not a named material slot." % slot_text}
	if value_text.is_empty():
		return {"ok": false, "code": CODE_BAD_SLOT,
			"reason": "Slot '%s' has no material." % slot_text}
	var value := StringName(value_text)
	if PAINT_SLOTS.has(slot):
		if not FacadeCatalog.has_finish(value):
			return {"ok": false, "code": CODE_BAD_FINISH, "reason": "'%s' is not a finish." % value_text}
		if not FacadeCatalog.has_finish_slot(value, slot):
			return {"ok": false, "code": CODE_BAD_FINISH,
				"reason": "Finish '%s' has no '%s' slot." % [value_text, slot_text]}
		return {"ok": true, "code": &"", "reason": ""}
	if slot == SLOT_FRAME:
		if FacadeCatalog.has_frame(value):
			return {"ok": true, "code": &"", "reason": ""}
		return {"ok": false, "code": CODE_BAD_FINISH,
			"reason": "'%s' is not a frame profile." % value_text}
	if slot == SLOT_GLASS:
		if FacadeCatalog.has_glass(value):
			return {"ok": true, "code": &"", "reason": ""}
		return {"ok": false, "code": CODE_BAD_FINISH, "reason": "'%s' is not a glass." % value_text}
	return {"ok": false, "code": CODE_BAD_SLOT,
		"reason": "Slot '%s' is not a named material slot." % slot_text}


## Empty string when the map is fine, else the first problem in words.
static func _validate_opening_map(value: Variant) -> String:
	if not (value is Dictionary):
		return "An opening layout is not a map."
	var map: Dictionary = value
	if map.size() > MAX_STORY_MAPS:
		return "An opening layout covers at most %d stories." % MAX_STORY_MAPS
	for key in map.keys():
		if str(key).is_empty():
			return "An opening layout row has no story id."
		var rows: Variant = map[key]
		if not (rows is Array):
			return "Story '%s' has no opening row list." % str(key)
		if (rows as Array).size() > MAX_ROWS_PER_STORY:
			return "Story '%s' has more than %d openings." % [str(key), MAX_ROWS_PER_STORY]
		for item in rows as Array:
			if not (item is Dictionary):
				return "Story '%s' has a malformed opening row." % str(key)
			var row: Dictionary = item
			if str(row.get("opening_id", "")).is_empty():
				return "An opening in story '%s' has no id." % str(key)
			if str(row.get("kind", "")).is_empty():
				return "An opening in story '%s' has no kind." % str(key)
	return ""


static func _valid_roof(text: String) -> bool:
	return BuildingBlueprint.RoofType.keys().has(text.strip_edges().to_upper())


static func _is_safe_id(id: String) -> bool:
	for i in id.length():
		var character := id[i]
		var lower := character.to_lower()
		var alpha := lower >= "a" and lower <= "z"
		var digit := character >= "0" and character <= "9"
		if i == 0 and not (alpha or digit):
			return false
		if not (alpha or digit or character == "_" or character == "-"):
			return false
	return not id.is_empty()


static func _refusal(code: StringName, reason: String) -> Dictionary:
	return {"ok": false, "reason_code": code, "reason": reason}


static func _record_refusal(check: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"reason_code": StringName(str(check.get("reason_code", CODE_MALFORMED))),
		"reason": str(check.get("reason", "This template is not valid.")),
	}
