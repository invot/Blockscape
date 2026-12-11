extends "res://tests/TestCase.gd"
## Architecture gate (skills/08 §5, ADR-017). Walks the real tree, so it catches the
## failure that actually happens: an agent imports a sibling lane "just this once".

## Lane-bound UI files that may legitimately live under ui/ but know a systems script.
## They are owned by lanes I/S3/scenario/economy (skills/10 §1), not by H.
const UI_SCENE_EXCEPTIONS := [
	"res://ui/ToolOptionsBar.tscn",
	"res://ui/CursorToolbar.tscn",
	"res://ui/CitizenCard.tscn",
]
const UI_EXCEPTION_PREFIXES := ["res://ui/scenario/", "res://ui/economy/"]


func test_ui_does_not_reference_systems() -> void:
	check_true(DirAccess.open("res://ui") != null, "ui/ exists")
	for path in _files_under("res://ui", [".gd", ".tscn"]):
		if _is_ui_exception(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		check_false(text.contains("res://systems/"), "%s references res://systems/" % path)


func test_systems_do_not_reference_ui() -> void:
	var files := _files_under("res://systems", [".gd", ".tscn"])
	check_true(files.size() > 0, "systems/ has files to scan")
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		for exception in UI_SCENE_EXCEPTIONS:
			text = text.replace(exception, "")
		text = text.replace("res://ui/scenario/", "").replace("res://ui/economy/", "")
		check_false(text.contains("res://ui/"), "%s references res://ui/" % path)


func test_data_is_pure() -> void:
	var files := _files_under("res://data", [".gd", ".tscn"])
	check_true(files.size() > 0, "data/ has files to scan")
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		check_false(text.contains("res://systems/"), "%s references res://systems/" % path)
		check_false(text.contains("res://ui/"), "%s references res://ui/" % path)


## `_files_under()` recurses through `_collect()`. Prove it reaches one known nested
## fixture by name. Do not constrain every JSON under data/: a scenario, fixture or
## lookup table elsewhere is legitimate and must not fail the architecture gate.
func test_directory_scan_recurses_into_subfolders() -> void:
	var probe := "res://data/scenarios/retail_boulevard_mall.json"
	check_true(FileAccess.file_exists(probe), "the nested recursion probe exists: %s" % probe)
	var scanned := _files_under("res://data", [".json"])
	check_true(scanned.has(probe), "the data/ scan includes the nested probe: %s" % probe)


func test_autoloads_exist_and_match_contract() -> void:
	var contract := _contract_autoloads()
	check_eq(contract.size(), 13, "contract §2 lists 13 autoloads")
	var text := FileAccess.get_file_as_string("res://project.godot")
	var marker := text.find("[autoload]")
	check_true(marker >= 0, "project.godot has an [autoload] section")

	var actual: Array[String] = []
	var paths: Dictionary = {}
	if marker >= 0:
		var tail := text.substr(marker + "[autoload]".length())
		for raw_line in tail.split("\n"):
			var line := raw_line.strip_edges()
			if line.begins_with("["):
				break
			if line.is_empty() or line.begins_with(";"):
				continue
			var separator := line.find("=")
			if separator <= 0:
				continue
			var name := line.substr(0, separator).strip_edges()
			var value := line.substr(separator + 1).strip_edges()
			if value.begins_with("\""):
				value = value.substr(1, value.length() - 2)
			actual.append(name)
			paths[name] = value.trim_prefix("*")

	check_eq(actual, contract, "autoload names and order match contract §2")
	for name in contract:
		var path: String = str(paths.get(name, ""))
		check_true(path.begins_with("res://"), "%s has a res:// path" % name)
		check_true(FileAccess.file_exists(path), "%s file exists (%s)" % [name, path])


func test_no_cross_lane_private_access() -> void:
	var regex := RegEx.new()
	regex.compile("[A-Z][A-Za-z0-9_]*\\._[a-z]")
	var files := _files_under("res://systems", [".gd"])
	files.append_array(_files_under("res://ui", [".gd"]))
	files.append_array(_files_under("res://scenes", [".gd"]))
	files.append_array(_files_under("res://core", [".gd"]))
	files.append_array(_files_under("res://data", [".gd"]))
	for path in files:
		var violation := ""
		for raw_line in FileAccess.get_file_as_string(path).split("\n"):
			var line := raw_line.strip_edges()
			if line.begins_with("#"):
				continue
			var found := regex.search(line)
			if found != null:
				violation = found.get_string()
				break
		check_true(violation.is_empty(), "%s accesses private member %s" % [path, violation])


## The contract is the source of truth; a third hardcoded list would silently drift.
func _contract_autoloads() -> Array[String]:
	var out: Array[String] = []
	var text := FileAccess.get_file_as_string("res://skills/01-architecture-contracts.md")
	var marker := text.find("[autoload]")
	if marker < 0:
		return out
	for raw_line in text.substr(marker).split("\n"):
		var line := raw_line.strip_edges()
		if line.begins_with("```"):
			break
		var separator := line.find("=")
		if separator > 0:
			out.append(line.substr(0, separator).strip_edges())
	return out


func _files_under(root: String, extensions: Array[String]) -> Array[String]:
	var out: Array[String] = []
	_collect(root, extensions, out)
	out.sort()
	return out


func _collect(root: String, extensions: Array[String], out: Array[String]) -> void:
	var directory := DirAccess.open(root)
	if directory == null:
		return
	for file_name in directory.get_files():
		for extension in extensions:
			if file_name.ends_with(extension):
				out.append(root.path_join(file_name))
				break
	for subdirectory in directory.get_directories():
		_collect(root.path_join(subdirectory), extensions, out)


func _is_ui_exception(path: String) -> bool:
	if path in UI_SCENE_EXCEPTIONS:
		return true
	for prefix in UI_EXCEPTION_PREFIXES:
		if path.begins_with(prefix):
			return true
	return false
