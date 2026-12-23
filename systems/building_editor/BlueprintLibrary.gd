class_name BlueprintLibrary
extends RefCounted
## Player shells live as .tres under user://blueprints; the stock library is read
## from assets/blueprints (lane A's folder) and falls back to StockBlueprints while
## that folder is empty. JSON export/import is for sharing only: every int is cast
## and every field is validated, and a malformed file is refused whole
## (skills/05 §5, ADR-009).

const USER_DIR := "user://blueprints"
## Where player designs are read and written. The test runner points this at a folder
## of its own, so a test run never fills the player's "My designs".
static var user_dir := USER_DIR
const STOCK_DIR := "res://assets/blueprints"
## BC6.1: the creator's own stock folder (BC5.5). It ships beside the original
## stock catalog and is scanned in the same pass, so the three creator templates
## are discoverable without moving or duplicating them.
const CREATOR_DIR := "res://assets/blueprints/creator"
const STOCK_DIRS: Array[String] = [STOCK_DIR, CREATOR_DIR]
const EXTENSION := ".tres"
const MAX_ID_LENGTH := 64
static var _shipped_records: Dictionary = {}


static func ensure_user_dir() -> bool:
	if DirAccess.dir_exists_absolute(user_dir):
		return true
	var error := DirAccess.make_dir_recursive_absolute(user_dir)
	return error == OK and DirAccess.dir_exists_absolute(user_dir)


static func list_stock() -> Array[BuildingBlueprint]:
	var out: Array[BuildingBlueprint] = []
	for directory_path in STOCK_DIRS:
		var directory := DirAccess.open(directory_path)
		if directory == null:
			continue
		var files := directory.get_files()
		files.sort()
		for file in files:
			if not file.ends_with(EXTENSION):
				continue
			var blueprint := _as_blocks(_load_validated(directory_path.path_join(file)))
			if blueprint != null and not _contains_id(out, blueprint.id):
				out.append(blueprint)
	for blueprint in StockBlueprints.all():
		if not _contains_id(out, blueprint.id):
			out.append(blueprint)
	return out


## Saved user shells; list_all() lets them shadow a stock id.
static func list_user() -> Array[BuildingBlueprint]:
	var out: Array[BuildingBlueprint] = []
	var directory := DirAccess.open(user_dir)
	if directory == null:
		return out
	var files := directory.get_files()
	files.sort()
	for file in files:
		if not file.ends_with(EXTENSION):
			continue
		var blueprint := _load_validated(user_dir.path_join(file))
		if blueprint != null:
			out.append(blueprint)
	return out


## Stock first, user copies shadowing a stock id (the "save to library" flow).
## P1.5's library panel lists this; list_stock() alone hides saved copies.
static func list_all() -> Array[BuildingBlueprint]:
	var out := list_stock()
	for blueprint in list_user():
		var replaced := false
		for i in out.size():
			if out[i].id == blueprint.id:
				out[i] = blueprint
				replaced = true
				break
		if not replaced:
			out.append(blueprint)
	return out


static func load_blueprint(id: StringName) -> BuildingBlueprint:
	if String(id).is_empty():
		return null
	var user_path := _user_path(String(id))
	if FileAccess.file_exists(user_path):
		return _load_validated(user_path)
	for stock_path in _stock_paths(String(id)):
		if FileAccess.file_exists(stock_path):
			return _as_blocks(_load_validated(stock_path))
	return StockBlueprints.find(id)


static func save_user(blueprint: BuildingBlueprint) -> Error:
	if blueprint == null:
		return ERR_INVALID_PARAMETER
	blueprint.ensure_id()
	if not blueprint.validate():
		return ERR_INVALID_DATA
	if not _is_safe_id(String(blueprint.id)):
		return ERR_INVALID_PARAMETER
	if not ensure_user_dir():
		return ERR_CANT_CREATE

	# Save a copy so a later studio edit cannot rewrite the stored file in memory.
	var copy := blueprint.duplicate_blueprint()
	copy.save_version = BuildingBlueprint.SAVE_VERSION
	for i in copy.floors.size():
		copy.floors[i].floor_index = i
	copy.rebuild_slabs()
	return ResourceSaver.save(copy, _user_path(String(copy.id)))


## True when `id` names a stock design and no user copy of it is saved. Saving an
## edit under such an id would shadow the stock entry for good (list_all() lets a
## user file win and nothing restores it), so the Studio forks a fresh id instead.
static func is_stock_only(id: StringName) -> bool:
	if String(id).is_empty():
		return false
	if FileAccess.file_exists(_user_path(String(id))):
		return false
	for stock_path in _stock_paths(String(id)):
		if FileAccess.file_exists(stock_path):
			return true
	return StockBlueprints.find(id) != null


## True when a user copy saved under `id` shadows a stock design of the same id.
static func shadows_stock(id: StringName) -> bool:
	if String(id).is_empty() or not FileAccess.file_exists(_user_path(String(id))):
		return false
	for stock_path in _stock_paths(String(id)):
		if FileAccess.file_exists(stock_path):
			return true
	return StockBlueprints.find(id) != null


## How a design was made, which decides what the Block Builder may do to it (CR-090):
## &"authored" in the detailed editor, &"blocks" in the Block Builder, or &"plain", an
## older shell with neither. A detailed record wins: blocks cannot express it. Only a
## shipped design's record gives way: that building is drawn from its blocks, and the
## record itself stays in the library whatever is done to the copy that stands.
static func shell_kind(blueprint: BuildingBlueprint) -> StringName:
	if blueprint == null:
		return &""
	if not blueprint.authoring.is_empty():
		return &"blocks" if not blueprint.blocks.is_empty() and _is_shipped_record(blueprint) else &"authored"
	return &"plain" if blueprint.blocks.is_empty() else &"blocks"


## What saving blocks under `id` would replace: &"" nothing, &"stock" a shipped design
## it would hide for good, &"unreadable" a file this build refuses, else shell_kind().
static func would_replace(id: StringName) -> StringName:
	if is_stock_only(id):
		return &"stock"
	if not FileAccess.file_exists(_user_path(String(id))):
		return &""
	var stored := _load_validated(_user_path(String(id)))
	if stored == null:
		return &"unreadable"
	# In a file of the player's own even a shipped record is theirs by now.
	return &"authored" if stored.has_authoring() else shell_kind(stored)


## True when a building still carries the record of a design from CREATOR_DIR as it
## was shipped, not one somebody has worked on since.
static func _is_shipped_record(blueprint: BuildingBlueprint) -> bool:
	for id: StringName in BlockTemplates.CREATOR:
		if not _shipped_records.has(id):
			var shipped := _load_validated(CREATOR_DIR.path_join(String(id) + EXTENSION))
			_shipped_records[id] = shipped.authoring if shipped != null else {}
		if not (_shipped_records[id] as Dictionary).is_empty() and _shipped_records[id] == blueprint.authoring:
			return true
	return false


## An id no saved or shipped design uses. The counter restarts with the game, so a
## plain Ids.next() could name an earlier save.
static func fresh_id() -> StringName:
	while true:
		var id := Ids.next(&"bp")
		if would_replace(id) == &"":
			return id
	return &""


static func delete_user(id: StringName) -> Error:
	var path := _user_path(String(id))
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	return DirAccess.remove_absolute(path)


static func export_json(blueprint: BuildingBlueprint) -> String:
	if blueprint == null:
		return ""
	return blueprint.to_json()


## Null on unparseable JSON or any invalid field. Never a half-loaded shell.
static func import_json(text: String) -> BuildingBlueprint:
	if text.strip_edges().is_empty():
		return null
	return BuildingBlueprint.from_json(text)


static func _load_validated(path: String) -> BuildingBlueprint:
	if not ResourceLoader.exists(path):
		return null
	var resource := ResourceLoader.load(path)
	var blueprint := resource as BuildingBlueprint
	if blueprint == null:
		return null
	if not blueprint.validate():
		return null
	return blueprint


## A shipped .tres is drawn with blocks like every other template. A copy carries
## the plan, so the loaded resource itself is never changed.
static func _as_blocks(blueprint: BuildingBlueprint) -> BuildingBlueprint:
	if blueprint == null or not blueprint.blocks.is_empty():
		return blueprint
	var plan := BlockTemplates.restyle(blueprint)
	if plan == null:
		return blueprint
	var copy := blueprint.duplicate_blueprint()
	copy.blocks = plan.to_dict()
	return copy


static func _contains_id(blueprints: Array[BuildingBlueprint], id: StringName) -> bool:
	for blueprint in blueprints:
		if blueprint.id == id:
			return true
	return false


static func _user_path(id: String) -> String:
	return "%s/%s%s" % [user_dir, id, EXTENSION]


## Every read-only path a stock id may live at, original catalog first. A new
## creator folder never shadows a legacy stock file of the same id.
static func _stock_paths(id: String) -> PackedStringArray:
	var out := PackedStringArray()
	for directory_path in STOCK_DIRS:
		out.append(directory_path.path_join(id + EXTENSION))
	return out


static func _is_safe_id(id: String) -> bool:
	if id.is_empty() or id.length() > MAX_ID_LENGTH:
		return false
	for i in id.length():
		var character := id[i]
		var lower := character.to_lower()
		var alpha := lower >= "a" and lower <= "z"
		var digit := character >= "0" and character <= "9"
		if i == 0 and not (alpha or digit):
			return false
		if not (alpha or digit or character == "_" or character == "-"):
			return false
	return true


# --- BC4.3 template endpoints ------------------------------------------------
#
## The public template surface for the Templates tab (BC4.5) and for placement,
## growth and persistence (BC5.3, BC6.1). Every function returns a Dictionary
## whose first key is `ok`; read `reason_code` and `reason` on a refusal. The
## resolver returns an independent deep copy of the blueprint, never the stored
## resource, so a caller may edit the result freely.


static func user_path(id: StringName) -> String:
	return _user_path(String(id))


## Every library design that carries a valid template record, as a browse row:
## {template_id, blueprint_id, name, style_id, stock_only, variant_count,
##  colorway_count, variants, colorways, selected}. A legacy shell is skipped.
static func list_templates() -> Array[Dictionary]:
	return TemplateLibrary.list_templates()


static func template_row(template_id: StringName) -> Dictionary:
	return TemplateLibrary.summary(template_id)


## Build a template record from an assembled shell (its shared openings, roof,
## facade and style) without saving. Keys: ok, template, template_id, reason.
static func capture_template(blueprint: BuildingBlueprint, template_name: String = "") -> Dictionary:
	return TemplateLibrary.capture(blueprint, template_name)


static func save_template(blueprint: BuildingBlueprint, template: Dictionary) -> Dictionary:
	return TemplateLibrary.save(blueprint, template)


## Save the template under fresh blueprint and template ids. The source and any
## stock entry stay untouched.
static func save_template_copy(
	blueprint: BuildingBlueprint,
	template: Dictionary,
	new_name: String = ""
) -> Dictionary:
	return TemplateLibrary.save_copy(blueprint, template, new_name)


static func rename_template(template_id: StringName, new_name: String) -> Dictionary:
	return TemplateLibrary.rename(template_id, new_name)


## Persist the chosen variant and colorway on the stored template.
static func select_template(
	template_id: StringName,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	return TemplateLibrary.select(template_id, variant_id, colorway_id)


static func add_template_variant(
	template_id: StringName,
	variant_name: String,
	roof: StringName,
	facade: StringName,
	layout: StringName = TemplateSchema.LAYOUT_SHARED
) -> Dictionary:
	return TemplateLibrary.add_variant(template_id, variant_name, roof, facade, layout)


static func duplicate_template_variant(
	template_id: StringName,
	variant_id: StringName,
	new_name: String = ""
) -> Dictionary:
	return TemplateLibrary.duplicate_variant(template_id, variant_id, new_name)


## Switch one stored variant between shared and custom openings.
static func set_template_opening_layout(
	template_id: StringName,
	variant_id: StringName,
	layout: StringName
) -> Dictionary:
	return TemplateLibrary.set_opening_layout(template_id, variant_id, layout)


## Add a colorway that remaps named material slots only.
static func add_template_colorway(
	template_id: StringName,
	colorway_name: String,
	slots: Dictionary
) -> Dictionary:
	return TemplateLibrary.add_colorway(template_id, colorway_name, slots)


## Replace one story's custom opening rows on a stored variant.
static func set_template_custom_openings(
	template_id: StringName,
	variant_id: StringName,
	story_id: StringName,
	rows: Array
) -> Dictionary:
	return TemplateLibrary.set_custom_openings(template_id, variant_id, story_id, rows)


static func template_colorway_slots(template_id: StringName, colorway_id: StringName) -> Dictionary:
	return TemplateLibrary.colorway_slots(template_id, colorway_id)


## Resolve a stored template by either published handle: the blueprint id or the
## record's template_id. Keys on success: ok, blueprint, template_id, variant_id,
## colorway_id, style_id, roof, facade, slots, openings_layout, attachments,
## story_ids, heights, geometry_signature, signature, shell_cents, issues,
## template. On a refusal `blueprint` is null and `reason_code` names why.
static func resolve_template(
	template_id: StringName,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	return TemplateLibrary.resolve(template_id, variant_id, colorway_id)


## Resolve from a blueprint already in hand: an open Studio shell or a placed
## building whose authoring still carries the template record.
static func resolve_variant(
	blueprint: BuildingBlueprint,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	return TemplateLibrary.resolve_blueprint(blueprint, variant_id, colorway_id)
