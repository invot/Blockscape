class_name FinishShelf
extends RefCounted
## The player's own shelf in the builder: recent and favourite finishes and items, and saved
## palettes. A preference of this computer, never part of a district or a design. A palette is
## a list of values: using one writes ordinary choices, so changing it later changes no building.

const FINISH := &"finish"
const ITEM := &"item"
const MOST_RECENT := 12
const MOST_PALETTES := 40
const PALETTES := "palettes"

## Tests point this at their own file.
static var path := "user://build_shelf.cfg"


static func recent(kind: StringName) -> Array[StringName]:
	return _ids(_open().get_value("recent", String(kind), []))


static func note_recent(kind: StringName, id: StringName) -> void:
	if id == &"":
		return
	var list := recent(kind)
	if not list.is_empty() and list[0] == id:
		return
	list.erase(id)
	list.push_front(id)
	_write("recent", String(kind), _texts(list.slice(0, MOST_RECENT)))


static func favourites(kind: StringName) -> Array[StringName]:
	return _ids(_open().get_value("favourites", String(kind), []))


static func is_favourite(kind: StringName, id: StringName) -> bool:
	return id in favourites(kind)


static func set_favourite(kind: StringName, id: StringName, on: bool) -> void:
	var list := favourites(kind)
	if id == &"" or (id in list) == on:
		return
	if on:
		list.append(id)
	else:
		list.erase(id)
	_write("favourites", String(kind), _texts(list))


## Without the ids this build doesn't have. They stay on the shelf.
static func known(list: Array[StringName], has: Callable) -> Array[StringName]:
	return list.filter(func(id: StringName) -> bool: return bool(has.call(id)))


## [{id: int, name, slots: {field: finish id}}] in the order they were saved.
static func palettes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Variant = _open().get_value(PALETTES, "rows", [])
	if rows is Array:
		for row: Variant in rows:
			if row is Dictionary and row.get("id") is int and row.get("name") is String and row.get("slots") is Dictionary:
				out.append((row as Dictionary).duplicate(true))
	return out


## The number of the new palette, or 0 when there is nothing to save or no room.
static func save_palette(name: String, slots: Dictionary) -> int:
	var rows := palettes()
	var clean := {}
	for slot: Variant in slots:
		if not str(slots[slot]).is_empty():
			clean[str(slot)] = str(slots[slot])
	if clean.is_empty() or rows.size() >= MOST_PALETTES:
		return 0
	var id := 1
	for row in rows:
		id = maxi(id, int(row["id"]) + 1)
	rows.append({"id": id, "name": _name(name, id), "slots": clean})
	return id if _write(PALETTES, "rows", rows) == OK else 0


static func rename_palette(id: int, name: String) -> bool:
	var rows := palettes()
	for row in rows:
		if row["id"] == id:
			row["name"] = _name(name, id)
			return _write(PALETTES, "rows", rows) == OK
	return false


static func remove_palette(id: int) -> bool:
	var rows := palettes()
	var kept := rows.filter(func(row: Dictionary) -> bool: return row["id"] != id)
	return kept.size() < rows.size() and _write(PALETTES, "rows", kept) == OK


static func _name(name: String, id: int) -> String:
	var text := name.strip_edges().left(40)
	return text if not text.is_empty() else "Palette %d" % id


static func _ids(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array or value is PackedStringArray:
		for id: Variant in value:
			if (id is String or id is StringName) and not str(id).is_empty() and not StringName(id) in out:
				out.append(StringName(id))
	return out


static func _texts(list: Array[StringName]) -> Array:
	return list.map(func(id: StringName) -> String: return String(id))


static func _open() -> ConfigFile:
	var config := ConfigFile.new()
	config.load(path) # No file yet: an empty shelf.
	return config


static func _write(section: String, key: String, value: Variant) -> Error:
	var config := _open()
	config.set_value(section, key, value)
	return config.save(path)
