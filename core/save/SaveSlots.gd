class_name SaveSlots
extends RefCounted
## Where player saves live and the small file bookkeeping around them.
##
## ADR-009: player saves are binary `.res` under `user://saves/`, never JSON and
## never `.tres` (`.tres` is for authored, diffable content). Slot names are
## validated here so a slot can never walk out of the save directory.

const SAVE_DIR := "user://saves"
const EXTENSION := ".res"
const DEFAULT_SLOT := &"autosave"
const MAX_SLOT_LENGTH := 40


## `autosave`, `slot-2`, `2026_12_08` — lower-case letters, digits, `_` and `-`.
## Uppercase, spaces, dots and path separators are refused, so `path_for()` cannot
## escape SAVE_DIR with `../` or point at a hidden file.
static func is_valid_slot(slot: StringName) -> bool:
	var text := String(slot)
	if text.is_empty() or text.length() > MAX_SLOT_LENGTH:
		return false
	for i in text.length():
		var code := text.unicode_at(i)
		var allowed := (code >= 97 and code <= 122) \
			or (code >= 48 and code <= 57) \
			or code == 95 \
			or code == 45
		if not allowed:
			return false
	return true


static func path_for(slot: StringName) -> String:
	return SAVE_DIR.path_join(String(slot) + EXTENSION)


## Make the directory a save path needs. Missing directory is the only failure:
## creating `user://saves` on the first save is normal, not an error.
static func ensure_parent(path: String) -> Error:
	var directory := path.get_base_dir()
	if directory.is_empty() or DirAccess.dir_exists_absolute(directory):
		return OK
	return DirAccess.make_dir_recursive_absolute(directory)


## Bytes on disk, or -1 when the file is missing or unreadable.
static func size_bytes(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -1
	var size := int(file.get_length())
	file.close()
	return size


## Remove a slot. ERR_FILE_NOT_FOUND when it was never written (a caller deleting
## a slot it is about to overwrite can ignore that).
static func delete_slot(slot: StringName) -> Error:
	if not is_valid_slot(slot):
		return ERR_INVALID_PARAMETER
	var path := path_for(slot)
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	return DirAccess.remove_absolute(path)
