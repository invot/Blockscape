extends "res://tests/TestCase.gd"
## Guards the contract inbox so its numbering cannot drift again: every id is filed once, and every
## CR id cited in the docs, the skills or any script has an entry. Lane Z's comments called the
## road-edge request CR-011 for a wave while `docs/CONTRACT-REQUESTS.md` filed it as CR-010, and
## nothing failed. The protocol is skills/01 §11.

const INBOX := "res://docs/CONTRACT-REQUESTS.md"
const SOURCE_DIRS: Array[String] = [
	"res://docs", "res://skills", "res://systems", "res://ui", "res://data", "res://core", "res://tests",
]
const ID_PATTERN := "CR-\\d{3}"


func test_inbox_files_every_id_once() -> void:
	var text := FileAccess.get_file_as_string(INBOX)
	check_true(text.length() > 0, "the contract inbox is readable")
	var entries := _entry_ids(text)
	check_true(entries.size() >= 15, "the inbox lists its entries (%d)" % entries.size())
	var seen := {}
	for id in entries:
		check_false(seen.has(id), "%s is filed once" % id)
		seen[id] = true


func test_every_cited_id_has_an_entry() -> void:
	var text := FileAccess.get_file_as_string(INBOX)
	check_true(text.length() > 0, "the contract inbox is readable")
	var known := {}
	for id in _entry_ids(text):
		known[id] = true
	var missing: Array[String] = []
	var scanned := 0
	for root in SOURCE_DIRS:
		for path in _files_under(root):
			scanned += 1
			for id in _cited_ids(FileAccess.get_file_as_string(path)):
				if not known.has(id) and not missing.any(func(entry: String) -> bool: return entry.begins_with(id)):
					missing.append("%s in %s" % [id, path])
	check_true(scanned > 40, "scanned the docs, the skills and the scripts (%d files)" % scanned)
	check_true(missing.is_empty(), "every cited CR id has an entry: %s" % ", ".join(missing))


## Ids of the `### CR-nnn` entries, in file order.
func _entry_ids(text: String) -> Array[String]:
	var out: Array[String] = []
	for line in text.split("\n"):
		if line.begins_with("### CR-"):
			out.append(line.substr(4, 6))
	return out


func _cited_ids(text: String) -> Array[String]:
	var out: Array[String] = []
	var regex := RegEx.create_from_string(ID_PATTERN)
	for found in regex.search_all(text):
		var id := found.get_string()
		if not out.has(id):
			out.append(id)
	return out


## Every .gd and .md under `root`, recursively, skipping hidden directories.
func _files_under(root: String) -> Array[String]:
	var out: Array[String] = []
	var directory := DirAccess.open(root)
	if directory == null:
		return out
	directory.list_dir_begin()
	var name := directory.get_next()
	while name != "":
		if not name.begins_with("."):
			var path := root.path_join(name)
			if directory.current_is_dir():
				out.append_array(_files_under(path))
			elif name.ends_with(".gd") or name.ends_with(".md"):
				out.append(path)
		name = directory.get_next()
	directory.list_dir_end()
	return out
