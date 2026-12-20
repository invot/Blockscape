class_name TemplateLibrary
extends RefCounted
## BC4.3 — the template library endpoint over the existing Resource paths.
##
## A template is a BuildingBlueprint whose authoring block carries a
## TemplateSchema record. Saving a template writes a copy through
## BlueprintLibrary.save_user(), so the code path, the id rules, the stock fork
## protection and the version migration are the ones the library already has.
##
## No call touches a stock .tres: a stock id is refused (stock_locked) and
## save_copy() mints fresh ids instead, so res://assets/blueprints can never be
## shadowed by mistake.
##
## Browse rows publish ids and labels only, never opening rows or geometry, so a
## HUD can render the Templates tab from one call.

const CODE_BLUEPRINT_MISSING := &"blueprint_missing"
const CODE_TEMPLATE_MISSING := &"template_missing"
const CODE_NO_AUTHORING := &"template_no_authoring"
const CODE_STOCK_LOCKED := &"stock_locked"
const CODE_SAVE_FAILED := &"save_failed"
const CODE_SAVE_VERIFY := &"save_verify_failed"


# --- capture and save --------------------------------------------------------


## Build a record from an assembled shell: its shared openings, its roof, facade
## and style. The caller may edit the record before save().
static func capture(blueprint: BuildingBlueprint, name: String = "") -> Dictionary:
	if blueprint == null:
		return TemplateLibrary.refusal(CODE_BLUEPRINT_MISSING, "There is no design to capture.")
	if not blueprint.has_authoring():
		return TemplateLibrary.refusal(CODE_NO_AUTHORING,
			"This shell has no authored stories. Open it in the Studio and save it once.")
	var record := TemplateSchema.capture(blueprint, &"", name)
	if record.is_empty():
		return TemplateLibrary.refusal(CODE_NO_AUTHORING, "This shell cannot become a template.")
	var check := TemplateSchema.validate(record)
	if not bool(check["ok"]):
		return TemplateLibrary.refusal(StringName(str(check["reason_code"])), str(check["reason"]))
	return {
		"ok": true,
		"reason_code": &"",
		"reason": "",
		"template": record,
		"template_id": StringName(str(record["template_id"])),
	}


## Save a template under its own blueprint id. Refused for a stock id, because
## the stock fork protection keeps a shipping preset from being shadowed.
static func save(blueprint: BuildingBlueprint, record: Dictionary) -> Dictionary:
	if blueprint == null:
		return TemplateLibrary.refusal(CODE_BLUEPRINT_MISSING, "There is no design to save.")
	var check := TemplateSchema.validate(record)
	if not bool(check["ok"]):
		return TemplateLibrary.refusal(StringName(str(check["reason_code"])), str(check["reason"]))
	if not blueprint.has_authoring():
		return TemplateLibrary.refusal(CODE_NO_AUTHORING, "A template needs authored stories.")
	var id := blueprint.id
	if String(id).is_empty():
		return TemplateLibrary.refusal(CODE_BLUEPRINT_MISSING, "The design has no id yet.")
	if BlueprintLibrary.is_stock_only(id):
		return TemplateLibrary.refusal(CODE_STOCK_LOCKED,
			"This design ships with the game. Save a copy to change it.")
	# A capture mints its template id from the process-local counter, so after a
	# restart that id may already belong to another stored template. The saved
	# record takes a free id instead of sharing one.
	var stored_record := record.duplicate(true)
	if _template_id_taken(str(stored_record.get("template_id", "")), id):
		var fresh_id := _fresh_template_id(stored_record)
		if String(fresh_id).is_empty():
			return TemplateLibrary.refusal(CODE_TEMPLATE_MISSING,
				"The library could not find a free template id.")
		stored_record["template_id"] = String(fresh_id)
	return _persist(blueprint, stored_record, id)


## Save a copy with fresh template and blueprint ids. The source resource, its
## stock entry and its user file are untouched.
static func save_copy(
	blueprint: BuildingBlueprint,
	record: Dictionary,
	new_name: String = ""
) -> Dictionary:
	if blueprint == null:
		return TemplateLibrary.refusal(CODE_BLUEPRINT_MISSING, "There is no design to copy.")
	var check := TemplateSchema.validate(record)
	if not bool(check["ok"]):
		return TemplateLibrary.refusal(StringName(str(check["reason_code"])), str(check["reason"]))
	if not blueprint.has_authoring():
		return TemplateLibrary.refusal(CODE_NO_AUTHORING, "A template needs authored stories.")
	var copy := record.duplicate(true)
	copy["template_id"] = String(_fresh_template_id(copy))
	var wanted := new_name.strip_edges()
	if not wanted.is_empty():
		copy["name"] = wanted.substr(0, TemplateSchema.MAX_NAME_LENGTH)
	var copy_id := _fresh_blueprint_id(blueprint.id)
	if String(copy["template_id"]).is_empty() or String(copy_id).is_empty():
		return TemplateLibrary.refusal(CODE_SAVE_FAILED, "The library could not find a free id.")
	return _persist(blueprint, copy, copy_id)


# --- browse ------------------------------------------------------------------


static func list_templates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for blueprint in BlueprintLibrary.list_all():
		var row := row_for(blueprint)
		if not row.is_empty():
			out.append(row)
	return out


## One template's browse row, or {} when the design carries no valid record.
## A legacy shell is simply not a template; it stays in list_all() untouched.
static func row_for(blueprint: BuildingBlueprint) -> Dictionary:
	var record := TemplateSchema.read(blueprint)
	if record.is_empty():
		return {}
	if not bool(TemplateSchema.validate(record)["ok"]):
		return {}
	# Browsing is how BC6.1 learns the ids it will write with, so the counters
	# must already be past every id the listed template holds.
	TemplateSchema.observe_ids(record)
	var variant_rows: Array[Dictionary] = []
	for variant in TemplateSchema.variants(record):
		var attachments: Variant = variant.get("attachments", [])
		variant_rows.append({
			"variant_id": StringName(str(variant.get("variant_id", ""))),
			"name": str(variant.get("name", "")),
			"style_id": StringName(str(variant.get("style_id", ""))),
			"roof": StringName(str(variant.get("roof", ""))),
			"facade": StringName(str(variant.get("facade", ""))),
			"layout": StringName(str(variant.get("layout", ""))),
			"attachment_count": (attachments as Array).size() if attachments is Array else 0,
		})
	var colorway_rows: Array[Dictionary] = []
	for colorway in TemplateSchema.colorways(record):
		var slots: Variant = colorway.get("slots", {})
		colorway_rows.append({
			"colorway_id": StringName(str(colorway.get("colorway_id", ""))),
			"name": str(colorway.get("name", "")),
			"slot_count": (slots as Dictionary).size() if slots is Dictionary else 0,
		})
	var selection := TemplateSchema.selected(record)
	return {
		"template_id": StringName(str(record.get("template_id", ""))),
		"blueprint_id": blueprint.id,
		"name": str(record.get("name", "")),
		"style_id": StringName(str(record.get("style_id", ""))),
		"stock_only": BlueprintLibrary.is_stock_only(blueprint.id),
		"variant_count": variant_rows.size(),
		"colorway_count": colorway_rows.size(),
		"variants": variant_rows,
		"colorways": colorway_rows,
		"selected": {
			"variant_id": StringName(str(selection["variant_id"])),
			"colorway_id": StringName(str(selection["colorway_id"])),
		},
	}


static func summary(template_id: StringName) -> Dictionary:
	if String(template_id).is_empty():
		return {}
	var blueprint := _find_blueprint(template_id)
	if blueprint == null:
		return {}
	return row_for(blueprint)


# --- record mutations on the stored resource --------------------------------


static func rename(template_id: StringName, new_name: String) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.rename(loaded["template"], new_name)
	if not bool(changed["ok"]):
		return changed
	return _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)


## Persist the selected variant and colorway. This is the only per-session choice
## a template stores, and it rides the blueprint value round trip.
static func select(
	template_id: StringName,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.select(loaded["template"], variant_id, colorway_id)
	if not bool(changed["ok"]):
		return changed
	return _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)


static func add_variant(
	template_id: StringName,
	name: String,
	roof: StringName,
	facade: StringName,
	layout: StringName = TemplateSchema.LAYOUT_SHARED
) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.add_variant(loaded["template"], name, roof, facade, layout)
	if not bool(changed["ok"]):
		return changed
	var saved := _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)
	if bool(saved["ok"]):
		saved["variant_id"] = changed.get("variant_id", &"")
	return saved


## A variant copy owns fresh opening and attachment ids, so editing it never
## changes the source variant.
static func duplicate_variant(
	template_id: StringName,
	variant_id: StringName,
	new_name: String = ""
) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.duplicate_variant(loaded["template"], variant_id, new_name)
	if not bool(changed["ok"]):
		return changed
	var saved := _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)
	if bool(saved["ok"]):
		saved["variant_id"] = changed.get("variant_id", &"")
	return saved


## Switch one variant between Shared and Custom openings and store the result.
## Switching to Shared keeps the custom rows parked in the saved record.
static func set_opening_layout(
	template_id: StringName,
	variant_id: StringName,
	layout: StringName
) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.set_layout(loaded["template"], variant_id, layout)
	if not bool(changed["ok"]):
		return changed
	return _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)


## Replace one story's custom opening rows on a stored variant, and switch the
## variant to custom. The caller passes the full row list, so moving, adding,
## removing or resizing an opening is a new list; an empty list removes every
## opening on that story, and the parked shared layout is not touched.
static func set_custom_openings(
	template_id: StringName,
	variant_id: StringName,
	story_id: StringName,
	rows: Array
) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.set_custom_openings(loaded["template"], variant_id, story_id, rows)
	if not bool(changed["ok"]):
		return changed
	return _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)


## Add a colorway that remaps named material slots only.
static func add_colorway(template_id: StringName, name: String, slots: Dictionary) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return loaded
	var locked := _stock_refusal(loaded["blueprint"])
	if not locked.is_empty():
		return locked
	var changed := TemplateSchema.add_colorway(loaded["template"], name, slots)
	if not bool(changed["ok"]):
		return changed
	var saved := _persist(loaded["blueprint"], changed["template"], loaded["blueprint"].id)
	if bool(saved["ok"]):
		saved["colorway_id"] = changed.get("colorway_id", &"")
	return saved


# --- resolution --------------------------------------------------------------


## Resolve a stored template id. A template that only ships in code resolves
## read-only; changing it requires save_copy().
static func resolve(
	template_id: StringName,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	if String(template_id).is_empty():
		return VariantResolver.refusal(CODE_BLUEPRINT_MISSING, "No template id was given.")
	var blueprint := _find_blueprint(template_id)
	if blueprint == null:
		return VariantResolver.refusal(CODE_BLUEPRINT_MISSING,
			"No design is stored under '%s'." % String(template_id))
	return VariantResolver.resolve(blueprint, variant_id, colorway_id)


## Resolve from a blueprint the caller already holds (an open Studio shell or a
## placed building). The result is an independent copy.
static func resolve_blueprint(
	blueprint: BuildingBlueprint,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	return VariantResolver.resolve(blueprint, variant_id, colorway_id)


static func colorway_slots(template_id: StringName, colorway_id: StringName) -> Dictionary:
	var loaded := _load(template_id)
	if not bool(loaded["ok"]):
		return {}
	return TemplateSchema.colorway_slots(loaded["template"], colorway_id)


# --- internals ---------------------------------------------------------------


## A template is reachable by either handle its browse row publishes: the
## blueprint id (the .tres name) and the record's own template_id. The blueprint
## id is tried first because that is the file the library loads; the scan only
## runs when that misses.
static func _find_blueprint(id: StringName) -> BuildingBlueprint:
	if String(id).is_empty():
		return null
	var blueprint := BlueprintLibrary.load_blueprint(id)
	if blueprint != null:
		TemplateSchema.observe_ids(TemplateSchema.read(blueprint))
		return blueprint
	for candidate in BlueprintLibrary.list_all():
		var record := TemplateSchema.read(candidate)
		if record.is_empty():
			continue
		TemplateSchema.observe_ids(record)
		if StringName(str(record.get("template_id", ""))) == id:
			return candidate
	return null


## Empty when the design may be edited; a stock refusal otherwise. The check runs
## on the loaded blueprint's id, never on the template handle: every write lands
## on the blueprint file, so that file's id is the one the stock rule names.
static func _stock_refusal(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint != null and not BlueprintLibrary.is_stock_only(blueprint.id):
		return {}
	return TemplateLibrary.refusal(CODE_STOCK_LOCKED,
		"This template ships with the game. Save a copy to change it.")


static func _load(template_id: StringName) -> Dictionary:
	if String(template_id).is_empty():
		return TemplateLibrary.refusal(CODE_TEMPLATE_MISSING, "No template id was given.")
	var blueprint := _find_blueprint(template_id)
	if blueprint == null:
		return TemplateLibrary.refusal(CODE_BLUEPRINT_MISSING,
			"No design is stored under '%s'." % String(template_id))
	var record := TemplateSchema.read(blueprint)
	if record.is_empty():
		return TemplateLibrary.refusal(CODE_TEMPLATE_MISSING,
			"Design '%s' is not a template." % String(template_id))
	return {"ok": true, "reason_code": &"", "reason": "", "blueprint": blueprint, "template": record}


## Write a copy through the one library save path, then read it back. A failed
## read-back is a refusal, not a success with a warning: the caller must not
## believe a template is stored when it is not.
static func _persist(blueprint: BuildingBlueprint, record: Dictionary, forced_id: StringName) -> Dictionary:
	# Validate the whole transformed record before anything touches the disk: a
	# duplicate id becomes a refusal, never a malformed .tres.
	var check := TemplateSchema.validate(record)
	if not bool(check["ok"]):
		return TemplateLibrary.refusal(StringName(str(check["reason_code"])), str(check["reason"]))
	var stored := blueprint.duplicate_blueprint()
	if stored == null:
		return TemplateLibrary.refusal(CODE_SAVE_FAILED, "The design could not be copied.")
	var target := forced_id
	if String(target).is_empty():
		target = stored.id
	if String(target).is_empty():
		return TemplateLibrary.refusal(CODE_BLUEPRINT_MISSING, "The design has no id yet.")
	# One canonical file per design: a template handle is a browse id, so the
	# blueprint id names the path and the stock rule.
	if BlueprintLibrary.is_stock_only(target):
		return TemplateLibrary.refusal(CODE_STOCK_LOCKED,
			"This template ships with the game. Save a copy to change it.")
	stored.id = target
	var authoring := TemplateSchema.attach(stored.authoring, record)
	if authoring.is_empty():
		return TemplateLibrary.refusal(CODE_NO_AUTHORING, "A template needs authored stories.")
	stored.authoring = authoring
	stored.style_id = StringName(str(record.get("style_id", stored.style_id)))
	stored.name = str(record.get("name", stored.name))
	var error := BlueprintLibrary.save_user(stored)
	if error != OK:
		return TemplateLibrary.refusal(CODE_SAVE_FAILED,
			"Could not save the template. Check that the disk has room, then try again.")
	# Read the file back from disk and replace the loader's cached copy: a second
	# save under the same id must be visible to the next load_blueprint() in this
	# process, or a renamed or reselected template would read as stale.
	var reloaded_resource: Resource = ResourceLoader.load(
		BlueprintLibrary.user_path(stored.id), "", ResourceLoader.CACHE_MODE_REPLACE)
	var reloaded := reloaded_resource as BuildingBlueprint
	if reloaded == null or not reloaded.validate():
		return TemplateLibrary.refusal(CODE_SAVE_VERIFY, "The saved template could not be read back.")
	var persisted := TemplateSchema.read(reloaded)
	if persisted.is_empty():
		return TemplateLibrary.refusal(CODE_SAVE_VERIFY, "The saved design lost its template data.")
	var persisted_check := TemplateSchema.validate(persisted)
	if not bool(persisted_check["ok"]):
		return TemplateLibrary.refusal(CODE_SAVE_VERIFY,
			"The saved template is not valid: %s" % str(persisted_check["reason"]))
	return {
		"ok": true,
		"reason_code": &"",
		"reason": "",
		"error": OK,
		"blueprint_id": stored.id,
		"template_id": StringName(str(persisted.get("template_id", ""))),
		"path": BlueprintLibrary.user_path(stored.id),
		"template": persisted,
	}


## True when another stored blueprint already owns `template_id`. Saving the same
## design again keeps its id, so only a different blueprint id counts as a clash.
static func _template_id_taken(template_id: String, own_blueprint_id: StringName) -> bool:
	if template_id.is_empty():
		return true
	for row in list_templates():
		if str(row.get("template_id", "")) != template_id:
			continue
		if StringName(str(row.get("blueprint_id", ""))) == own_blueprint_id:
			continue
		return true
	return false


## A fresh template id that no stored record and no library file already uses.
## The record about to be written is in `extra`; its own id counts as taken.
static func _fresh_template_id(extra: Dictionary = {}) -> StringName:
	var taken := {}
	for row in list_templates():
		taken[str(row.get("template_id", ""))] = true
	if not extra.is_empty():
		taken[str(extra.get("template_id", ""))] = true
	for _attempt in 4096:
		var candidate := Ids.next(&"tmpl")
		if taken.has(String(candidate)):
			continue
		if BlueprintLibrary.load_blueprint(candidate) != null:
			continue
		return candidate
	return &""


## A fresh blueprint id that no library path holds and that is not the source.
## Ids counters are process-local, so after a restart the first mint can name an
## existing file and save_user() would overwrite it. `reserved` also keeps an
## imported, never-saved design from giving its in-memory id to the copy.
static func _fresh_blueprint_id(reserved: StringName = &"") -> StringName:
	for _attempt in 4096:
		var candidate := Ids.next(&"bp")
		if candidate == reserved:
			continue
		if BlueprintLibrary.load_blueprint(candidate) == null:
			return candidate
	return &""


## The one refusal shape every endpoint returns, so a caller checks `ok` first.
static func refusal(code: StringName, reason: String) -> Dictionary:
	return {
		"ok": false,
		"reason_code": code,
		"reason": reason,
		"error": ERR_INVALID_PARAMETER,
		"blueprint_id": &"",
		"template_id": &"",
		"path": "",
		"template": {},
	}
