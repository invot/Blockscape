class_name BlueprintLibrary
extends RefCounted
## Player shells live as .tres under user://blueprints; the stock library is read
## from assets/blueprints (lane A's folder) and falls back to StockBlueprints while
## that folder is empty. JSON export/import is for sharing only: every int is cast
## and every field is validated, and a malformed file is refused whole
## (skills/05 §5, ADR-009).

const USER_DIR := "user://blueprints"
const STOCK_DIR := "res://assets/blueprints"
const EXTENSION := ".tres"
const MAX_ID_LENGTH := 64


static func ensure_user_dir() -> bool:
	if DirAccess.dir_exists_absolute(USER_DIR):
		return true
	var error := DirAccess.make_dir_recursive_absolute(USER_DIR)
	return error == OK and DirAccess.dir_exists_absolute(USER_DIR)


static func list_stock() -> Array[BuildingBlueprint]:
	var out: Array[BuildingBlueprint] = []
	var directory := DirAccess.open(STOCK_DIR)
	if directory != null:
		var files := directory.get_files()
		files.sort()
		for file in files:
			if not file.ends_with(EXTENSION):
				continue
			var blueprint := _load_validated(STOCK_DIR.path_join(file))
			if blueprint != null:
				out.append(blueprint)
	for blueprint in StockBlueprints.all():
		if not _contains_id(out, blueprint.id):
			out.append(blueprint)
	return out


## Saved user shells; list_all() lets them shadow a stock id.
static func list_user() -> Array[BuildingBlueprint]:
	var out: Array[BuildingBlueprint] = []
	var directory := DirAccess.open(USER_DIR)
	if directory == null:
		return out
	var files := directory.get_files()
	files.sort()
	for file in files:
		if not file.ends_with(EXTENSION):
			continue
		var blueprint := _load_validated(USER_DIR.path_join(file))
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
	var stock_path := STOCK_DIR.path_join(String(id) + EXTENSION)
	if FileAccess.file_exists(stock_path):
		return _load_validated(stock_path)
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
	if FileAccess.file_exists(STOCK_DIR.path_join(String(id) + EXTENSION)):
		return true
	return StockBlueprints.find(id) != null


## True when a user copy saved under `id` shadows a stock design of the same id.
static func shadows_stock(id: StringName) -> bool:
	if String(id).is_empty() or not FileAccess.file_exists(_user_path(String(id))):
		return false
	if FileAccess.file_exists(STOCK_DIR.path_join(String(id) + EXTENSION)):
		return true
	return StockBlueprints.find(id) != null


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


static func _contains_id(blueprints: Array[BuildingBlueprint], id: StringName) -> bool:
	for blueprint in blueprints:
		if blueprint.id == id:
			return true
	return false


static func _user_path(id: String) -> String:
	return "%s/%s%s" % [USER_DIR, id, EXTENSION]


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
