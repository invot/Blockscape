extends "res://tests/TestCase.gd"
## Guards the contract inbox so its numbering cannot drift again: every id is filed once, and every
## CR id cited in the docs, the skills or any script has an entry. Lane Z's comments called the
## road-edge request CR-011 for a wave while `docs/CONTRACT-REQUESTS.md` filed it as CR-010, and
## nothing failed. The protocol is skills/01 §11.

const INBOX := "res://docs/CONTRACT-REQUESTS.md"
const ID_PATTERN := "CR-\\d{1,3}"


func test_inbox_files_every_id_once() -> void:
	var text := FileAccess.get_file_as_string(INBOX)
	check_true(text.length() > 0, "the contract inbox is readable")
	var entries := _entry_ids(text)
	check_true(entries.size() >= 15, "the inbox lists its entries (%d)" % entries.size())
	var seen := {}
	for id in entries:
		check_false(seen.has(id), "%s is filed once" % id)
		seen[id] = true
	check_eq(_entry_ids("### CR-7 — short id\nbody"), ["CR-007"], "a short id is padded, not lost")
	# Built from pieces so this file's own text is not a citation the walk below has to accept.
	check_eq(_cited_ids("see " + "CR-" + "999"), ["CR-" + "999"], "the citation scan finds ids")


func test_every_cited_id_has_an_entry() -> void:
	var text := FileAccess.get_file_as_string(INBOX)
	var known := {}
	for id in _entry_ids(text):
		known[id] = true
	check_false(known.is_empty(), "the inbox has entries to check against")
	var missing := {}
	var scanned := 0
	for path in _files_under("res://"):
		scanned += 1
		for id in _cited_ids(FileAccess.get_file_as_string(path)):
			if not known.has(id):
				missing["%s in %s" % [id, path]] = true
	check_true(scanned > 40, "scanned the docs, the skills and the scripts (%d files)" % scanned)
	check_true(missing.is_empty(), "every cited CR id has an entry: %s" % ", ".join(missing.keys()))


## The inbox is split by status: `## Open` holds open and accepted entries only, `## Resolved`
## holds the rest. A CR left under Open after it shipped (or an unresolved one parked under
## Resolved) misleads every reader and every follow-up agent, so section and status must agree.
func test_section_and_status_agree() -> void:
	var text := FileAccess.get_file_as_string(INBOX)
	var entries := _sectioned_entries(text)
	check_true(entries.size() >= 40, "the inbox parses its entries (%d)" % entries.size())
	var open_seen := 0
	var resolved_seen := 0
	for entry in entries:
		var id: String = entry["id"]
		var section: String = entry["section"]
		var status: String = entry["status"]
		check_false(status.is_empty(), "%s has a Status line" % id)
		if section == "open":
			open_seen += 1
			check_true(
				status == "open" or status == "accepted",
				"%s under Open says open/accepted (says '%s')" % [id, status]
			)
		elif section == "resolved":
			resolved_seen += 1
			check_false(
				status == "open" or status.is_empty(),
				"%s under Resolved is closed (says '%s')" % [id, status]
			)
	check_true(open_seen >= 10, "the Open section holds its entries (%d)" % open_seen)
	check_true(resolved_seen >= 10, "the Resolved section holds its entries (%d)" % resolved_seen)


## {id, section, status} for every `### CR-nnn` entry, in file order. `section` is "open" or
## "resolved" for entries under those headings, and "" anywhere else (the format example).
func _sectioned_entries(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var section := ""
	var current: Dictionary = {}
	for line in text.split("\n"):
		if line.begins_with("## "):
			if not current.is_empty():
				out.append(current)
				current = {}
			var heading := line.substr(3).strip_edges().to_lower()
			section = heading if heading == "open" or heading == "resolved" else ""
			continue
		if line.begins_with("### CR-"):
			if not current.is_empty():
				out.append(current)
			var id := ""
			var parts := line.substr(4).split(" ", false)
			if not parts.is_empty():
				var digits := parts[0].trim_prefix("CR-")
				if digits.is_valid_int():
					id = "CR-%03d" % int(digits)
			current = {"id": id, "section": section, "status": ""}
			continue
		if not current.is_empty() and line.begins_with("- **Status:**"):
			current["status"] = _status_word(line)
	if not current.is_empty():
		out.append(current)
	return out


## The first word of a status line, lower-cased: open, accepted, resolved, rejected, superseded.
func _status_word(line: String) -> String:
	var marker := line.find("**Status:**")
	if marker < 0:
		return ""
	var rest := line.substr(marker + 11).strip_edges().to_lower()
	var word := ""
	for character in rest:
		if character == " " or character == "\t" or character == "," or character == "(":
			break
		word += character
	return word


## Every `path.gd:line` citation in the inbox must name a real file and a line inside it. A wrong
## line sends the next lane to code that is not the thing the CR resolved (CR-015 once cited the
## Lot rules tile instead of the Lots tool tile).
func test_every_citation_points_inside_its_file() -> void:
	var text := FileAccess.get_file_as_string(INBOX)
	var regex := RegEx.create_from_string(
		"([A-Za-z0-9_][A-Za-z0-9_./]*\\.gd):(\\d{1,5})(?:-(\\d{1,5}))?"
	)
	var seen := 0
	var bad: Array[String] = []
	for found in regex.search_all(text):
		var path: String = found.get_string(1)
		var start := int(found.get_string(2))
		var end := start
		if found.get_string(3) != "":
			end = int(found.get_string(3))
		seen += 1
		if not FileAccess.file_exists("res://" + path):
			bad.append("%s does not exist" % path)
			continue
		var line_count := FileAccess.get_file_as_string("res://" + path).split("\n").size()
		if start < 1 or end < start or end > line_count:
			bad.append("%s:%d-%d is outside 1..%d" % [path, start, end, line_count])
	check_true(seen >= 40, "the inbox cites code by file:line (%d)" % seen)
	check_true(bad.is_empty(), "every citation points inside its file: %s" % ", ".join(bad))


## Ids of the `### CR-nnn` entries, in file order, normalised to three digits.
func _entry_ids(text: String) -> Array[String]:
	var out: Array[String] = []
	for line in text.split("\n"):
		if not line.begins_with("### CR-"):
			continue
		var parts := line.substr(4).split(" ", false)
		if parts.is_empty():
			continue
		var digits := parts[0].trim_prefix("CR-")
		if digits.is_valid_int():
			out.append("CR-%03d" % int(digits))
	return out


func _cited_ids(text: String) -> Array[String]:
	var out: Array[String] = []
	var regex := RegEx.create_from_string(ID_PATTERN)
	for found in regex.search_all(text):
		var id: String = found.get_string()
		if id.length() < 6:
			id = "CR-%03d" % int(id.trim_prefix("CR-"))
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
