class_name ScenarioLibrary
extends RefCounted
## The scenario catalog: every data/scenarios/*.json parsed into a ScenarioDef.
## Strict per file (ScenarioDef.from_dict), tolerant per directory: one broken file
## is recorded and skipped, the other five still play (P6.1 fuzzes this path).
##
## JSON is content, not a save format (ADR-009): every number arrives as a float and
## ScenarioDef/ScenarioObjective cast and range-check every int they read.

const CONTENT_DIR := "res://data/scenarios"
const MAX_FILES := 64

var _defs: Dictionary = {} ## StringName -> ScenarioDef
var _order: Array[StringName] = []
var _errors: Array[String] = []


## Reload the directory. Returns the number of usable scenarios; check get_errors()
## for the names that were refused.
func load_all() -> int:
	_defs.clear()
	_order.clear()
	_errors.clear()
	var directory := DirAccess.open(CONTENT_DIR)
	if directory == null:
		push_warning("ScenarioLibrary: cannot open %s." % CONTENT_DIR)
		return 0
	var file_names: Array[String] = []
	for file_name in directory.get_files():
		if file_name.ends_with(".json") and not file_name.ends_with(".import"):
			file_names.append(file_name)
	file_names.sort()
	for file_name in file_names:
		if _order.size() >= MAX_FILES:
			_errors.append("%s: over the %d file cap" % [file_name, MAX_FILES])
			break
		var text := FileAccess.get_file_as_string(CONTENT_DIR.path_join(file_name))
		var def := parse_def(text)
		if def == null:
			_errors.append("%s: refused" % file_name)
			continue
		if _defs.has(def.id):
			_errors.append("%s: duplicate id '%s'" % [file_name, def.id])
			continue
		_defs[def.id] = def
		_order.append(def.id)
	return _order.size()


static func parse_def(text: String) -> ScenarioDef:
	if text.strip_edges().is_empty():
		return null
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return null
	return ScenarioDef.from_dict(parsed as Dictionary)


func get_def(scenario_id: StringName) -> ScenarioDef:
	return _defs.get(scenario_id) as ScenarioDef


func has_scenario(scenario_id: StringName) -> bool:
	return _defs.has(scenario_id)


func get_all() -> Array[ScenarioDef]:
	var out: Array[ScenarioDef] = []
	for scenario_id in _order:
		var def := get_def(scenario_id)
		if def != null:
			out.append(def)
	return out


func get_ids() -> Array[StringName]:
	return _order.duplicate()


func get_errors() -> Array[String]:
	return _errors.duplicate()


func size() -> int:
	return _order.size()
