class_name BuildDraftStore
extends RefCounted
## Unfinished Build work on disk, one file per edited thing (CR-091).
##
## ServiceLocator key &"build_drafts", registered by SaveService. This file owns where
## a draft lives and how it is written; the builder owns what is inside the payload.
## Drafts sit outside the district save, under the district's own id, so closing the
## game never commits them and one district never sees another's.

const SERVICE_KEY := &"build_drafts"
## Drafts of the title screen's stand-alone builder, which has no district.
const SCOPE_LIBRARY := "library"
## Only a change an older build cannot read bumps this. A new payload key does not.
const FORMAT_VERSION := 1
const EXTENSION := ".res"
const TEMPORARY := ".tmp.res"
const META_KEY := &"build_draft"
const MAX_SUBJECT_LENGTH := 200
const SLUG_LENGTH := 48
## Subjects of work without a home start with this. The builder's shelf offers them.
const KEPT_PREFIX := "design:kept-"
## Which save file holds which district: {save path: district id}.
const SAVED_FILE := "saved.res"

## Test runs point this at a folder of their own (tests/run_tests.gd).
static var root_dir := "user://drafts"


## The open district's id. Hold it for as long as an editing session lasts and pass it
## to every call, so a late write still reaches the district it was made in.
func current_scope() -> String:
	return GameState.district_uid


## Write a draft, replacing the earlier one for the same subject. False leaves the
## earlier draft exactly as it was.
func put(kind: StringName, subject: String, payload: Dictionary, base_digest: String, scope: String = "") -> bool:
	var home := _scope_or_current(scope)
	if not _is_valid_key(kind, subject, home):
		push_warning("BuildDraftStore.put(): invalid key %s / %s / %s." % [home, kind, subject])
		return false
	if not _is_plain(payload):
		push_warning("BuildDraftStore.put(): the payload of %s holds an object." % subject)
		return false
	var path := _path_for(kind, subject, home)
	if int(_read(path).get("version", 0)) > FORMAT_VERSION:
		return false
	if SaveSlots.ensure_parent(path) != OK:
		push_warning("BuildDraftStore.put(): cannot create %s." % path.get_base_dir())
		return false
	var file := Resource.new()
	file.set_meta(META_KEY, {
		"version": FORMAT_VERSION,
		"kind": kind,
		"subject": subject,
		"scope": home,
		"payload": payload.duplicate(true),
		"base_digest": base_digest,
		"saved_unix": int(Time.get_unix_time_from_system()),
	})
	return _write(file, path)


# --- districts that are gone --------------------------------------------------


## A save file now holds this district. SaveService says so after each save and load.
func note_saved(save_path: String, district_uid: String) -> void:
	var saved := _saved_districts()
	if saved.get(save_path, "") == district_uid:
		return
	saved[save_path] = district_uid
	var file := Resource.new()
	file.set_meta(META_KEY, saved)
	if SaveSlots.ensure_parent(root_dir.path_join(SAVED_FILE)) != OK or not _write(file, root_dir.path_join(SAVED_FILE)):
		push_warning("BuildDraftStore.note_saved(): cannot write the list of saved districts.")


## Move the drafts of districts no save file holds into the title screen's builder, as
## free designs: a district left without saving, or whose only save was replaced or
## deleted, can never be opened again. Call it only while no district is open. Returns
## how many moved; a draft that cannot be moved stays where it is.
func rescue_abandoned() -> int:
	var directory := DirAccess.open(root_dir)
	if directory == null:
		return 0
	var kept := {SCOPE_LIBRARY: true}
	var saved := _saved_districts()
	for path: String in saved:
		if FileAccess.file_exists(path):
			kept[saved[path]] = true
	var moved := 0
	for scope in directory.get_directories():
		if kept.has(scope):
			continue
		for row in list(scope):
			var found := fetch(row["kind"], row["subject"], scope)
			var subject := KEPT_PREFIX + (scope + "|" + str(row["subject"])).sha256_text().left(16)
			if put(row["kind"], subject, found.get("payload", {}), "", SCOPE_LIBRARY):
				discard(row["kind"], row["subject"], scope)
				moved += 1
		directory.remove(scope) # refused while anything unreadable is left inside
	return moved


static func _saved_districts() -> Dictionary:
	return _read(root_dir.path_join(SAVED_FILE))


## The draft with its payload, or {} when there is none that this build can read.
func fetch(kind: StringName, subject: String, scope: String = "") -> Dictionary:
	var home := _scope_or_current(scope)
	if not _is_valid_key(kind, subject, home):
		return {}
	var row := _row(_read(_path_for(kind, subject, home)), home)
	# The file states whose it is; a copied or renamed file is not trusted.
	if row.is_empty() or row["kind"] != kind or row["subject"] != subject:
		return {}
	return row


## Every readable draft of the scope, newest first, without payloads.
func list(scope: String = "") -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var home := _scope_or_current(scope)
	var directory := DirAccess.open(root_dir.path_join(home)) if _is_name(home, 64) else null
	if directory == null:
		return rows
	for file_name in directory.get_files():
		if not file_name.ends_with(EXTENSION) or file_name.ends_with(TEMPORARY):
			continue
		var path := directory.get_current_dir().path_join(file_name)
		var row := _row(_read(path), home)
		if row.is_empty() or _path_for(row["kind"], row["subject"], home).get_file() != file_name:
			continue
		row.erase("payload")
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["saved_unix"]) != int(b["saved_unix"]):
			return int(a["saved_unix"]) > int(b["saved_unix"])
		return str(a["subject"]) < str(b["subject"])
	)
	return rows


## True when no draft is left for the subject, whether or not there was one.
func discard(kind: StringName, subject: String, scope: String = "") -> bool:
	var home := _scope_or_current(scope)
	if not _is_valid_key(kind, subject, home):
		return false
	var path := _path_for(kind, subject, home)
	return not FileAccess.file_exists(path) or DirAccess.remove_absolute(path) == OK


# --- digest -------------------------------------------------------------------


## A fingerprint of plain data that survives a save and load: dictionary key order,
## String against StringName, typed against untyped arrays and 1 against 1.0 make no
## difference. Array order does.
static func digest(value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	_feed(context, value)
	return context.finish().hex_encode()


static func _feed(context: HashingContext, value: Variant) -> void:
	match typeof(value):
		TYPE_DICTIONARY:
			var source: Dictionary = value
			var keys := {}
			for key: Variant in source:
				var is_text := key is String or key is StringName
				keys[("s:" if is_text else "%d:" % typeof(key)) + str(key)] = key
			var names := keys.keys()
			names.sort()
			context.update(("{%d" % names.size()).to_utf8_buffer())
			for name: String in names:
				_feed(context, name)
				_feed(context, source[keys[name]])
		TYPE_ARRAY:
			var rows: Array = value
			context.update(("[%d" % rows.size()).to_utf8_buffer())
			for row: Variant in rows:
				_feed(context, row)
		TYPE_STRING, TYPE_STRING_NAME:
			var text := str(value).to_utf8_buffer()
			context.update(("s%d:" % text.size()).to_utf8_buffer())
			if not text.is_empty():
				context.update(text)
		TYPE_INT:
			context.update(("n%d;" % int(value)).to_utf8_buffer())
		TYPE_FLOAT:
			var number: float = value
			if number == floorf(number) and absf(number) < 9.0e15:
				context.update(("n%d;" % int(number)).to_utf8_buffer())
			else:
				context.update("f".to_utf8_buffer())
				context.update(var_to_bytes(number))
		TYPE_OBJECT:
			var object: Object = value
			if object != null and object.has_method("to_dict"):
				_feed(context, object.call("to_dict"))
			else:
				context.update("o".to_utf8_buffer())
		_:
			context.update(var_to_bytes(value))


# --- internals ----------------------------------------------------------------


func _scope_or_current(scope: String) -> String:
	return current_scope() if scope.is_empty() else scope


static func _is_valid_key(kind: StringName, subject: String, scope: String) -> bool:
	return _is_name(String(kind), 32) and _is_name(scope, 64) \
		and not subject.is_empty() and subject.length() <= MAX_SUBJECT_LENGTH


## Lower-case letters, digits and `_`: safe as a path part on every system.
static func _is_name(text: String, longest: int) -> bool:
	return not text.is_empty() and text.length() <= longest and _slug(text) == text


static func _slug(text: String) -> String:
	var out := ""
	for i in text.length():
		var code := text.unicode_at(i)
		var plain := (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
		out += text[i] if plain else "_"
	return out


## The readable part can collide (`lot:a` and `lot_a`), the hash of the exact subject
## cannot.
static func _path_for(kind: StringName, subject: String, scope: String) -> String:
	return root_dir.path_join(scope).path_join("%s_%s_%s%s" % [
		kind, _slug(subject.left(SLUG_LENGTH)), subject.sha256_text().left(12), EXTENSION,
	])


## ResourceSaver truncates its target first, so an earlier file is replaced only by one
## that is already complete.
static func _write(file: Resource, path: String) -> bool:
	var temporary := path.trim_suffix(EXTENSION) + TEMPORARY
	var error := ResourceSaver.save(file, temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path)
	if error != OK:
		push_warning("BuildDraftStore: cannot write %s (%d)." % [path, error])
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
	return error == OK


## The stored dictionary, or {} for a missing or unreadable file.
static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if file == null or not file.has_meta(META_KEY):
		return {}
	var stored: Variant = file.get_meta(META_KEY)
	return stored if stored is Dictionary else {}


## A checked copy in the shape callers read, or {} for one this build must not use.
static func _row(stored: Dictionary, scope: String) -> Dictionary:
	var version := int(stored.get("version", 0))
	if version < 1 or version > FORMAT_VERSION or str(stored.get("scope", "")) != scope:
		return {}
	var payload: Variant = stored.get("payload")
	if not (payload is Dictionary):
		return {}
	return {
		"kind": StringName(str(stored.get("kind", ""))),
		"subject": str(stored.get("subject", "")),
		"scope": scope,
		"payload": (payload as Dictionary).duplicate(true),
		"base_digest": str(stored.get("base_digest", "")),
		"saved_unix": int(stored.get("saved_unix", 0)),
	}


## True for data that means the same after a restart.
static func _is_plain(value: Variant) -> bool:
	match typeof(value):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return false
		TYPE_ARRAY:
			for row: Variant in value as Array:
				if not _is_plain(row):
					return false
		TYPE_DICTIONARY:
			for key: Variant in value as Dictionary:
				if not _is_plain(key) or not _is_plain((value as Dictionary)[key]):
					return false
	return true
