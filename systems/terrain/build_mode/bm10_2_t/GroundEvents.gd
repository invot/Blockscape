class_name GroundEvents
extends Node
## BM10.2: tells PresentationService what happened on the ground (BM10.5.interface.md, 4).
## The brush and the climber tool post their own gestures through post(). Paths and fences
## are read here from what their services announce during a player's command, so neither the
## path tool nor the fence tool knows about presentation. Undo, redo and loading post nothing.

const PATHS := &"path_surfaces"
const FENCES := &"fences"
## Places along a new path or fence that may raise dust.
const MAX_SPOTS := 24
const SPOT_M := 1.5
## Commands that change paths or fences only because something else moved.
const OTHERS: Array[StringName] = [&"place_building", &"relocate_building", &"apply_lot_edit", &"terrain", &"climber",
	&"auto_fill", &"platform_ground_back"]

var _paths: Object = null
var _fences: Object = null
var _laid := {} ## path id -> surface
var _kinds := {} ## fence id -> kind
var _changed_fences: Array = []
var _path_area := Rect2()
var _fence_area := Rect2()
var _accepted := false
var _paths_moved := false
var _waiting := false


static func post(verb: StringName, phase: StringName, material: StringName, at: Vector3, strength: float,
		source: StringName, extra := {}) -> void:
	var stage: Object = ServiceLocator.get_service(&"presentation")
	if stage == null or not stage.has_method(&"post"):
		return
	var more := extra.duplicate()
	more["source"] = source
	stage.call(&"post", BuildFeedback.event(verb, phase, material, at, strength, more))


func _init() -> void:
	name = "GroundEvents"


func _ready() -> void:
	EventBus.command_committed.connect(_on_committed)
	EventBus.road_network_changed.connect(_bind)
	EventBus.tool_activated.connect(_bind.unbind(1))
	_bind.call_deferred()


func _exit_tree() -> void:
	EventBus.command_committed.disconnect(_on_committed)
	EventBus.road_network_changed.disconnect(_bind)
	EventBus.tool_activated.disconnect(_bind.unbind(1))
	_leave()


func _bind() -> void:
	var paths: Object = ServiceLocator.get_service(PATHS)
	var fences: Object = ServiceLocator.get_service(FENCES)
	if paths == _paths and fences == _fences:
		return
	_leave()
	_paths = paths
	_fences = fences
	if _paths != null and _paths.has_signal(&"surfaces_changed"):
		_paths.connect(&"surfaces_changed", _on_paths)
		_laid = _all_paths()
	if _fences != null and _fences.has_signal(&"fences_changed"):
		_fences.connect(&"fences_changed", _on_fences)
		_kinds = {}
		for record: Dictionary in _fences.call(&"get_fences"):
			_kinds[StringName(str(record["id"]))] = StringName(str(record["kind"]))


func _leave() -> void:
	if is_instance_valid(_paths) and _paths.is_connected(&"surfaces_changed", _on_paths):
		_paths.disconnect(&"surfaces_changed", _on_paths)
	if is_instance_valid(_fences) and _fences.is_connected(&"fences_changed", _on_fences):
		_fences.disconnect(&"fences_changed", _on_fences)
	_paths = null
	_fences = null


func _on_paths(area: Rect2) -> void:
	_path_area = area
	_paths_moved = true
	_later()


func _on_fences(area: Rect2, ids: Array) -> void:
	_fence_area = area
	_changed_fences.append_array(ids)
	_later()


func _on_committed(cmd: EditorCommand) -> void:
	_accepted = _accepted or cmd != null and cmd.command_name not in OTHERS
	_later()


## Path rows may settle right after the command was announced: read once, at the end of
## the same frame.
func _later() -> void:
	if not _waiting:
		_waiting = true
		_flush.call_deferred()


func _flush() -> void:
	_waiting = false
	var accepted := _accepted
	var ids := _changed_fences
	var moved := _paths_moved
	_accepted = false
	_changed_fences = []
	_paths_moved = false
	# A gate that a new path made is part of the path.
	if moved and is_instance_valid(_paths) and _tell_paths(accepted):
		accepted = false
	if is_instance_valid(_fences):
		_tell_fences(ids, accepted)


func _rows() -> Array:
	return _paths.call(&"get_ribbons", GridManager.get_bounds().grow(50.0))


func _all_paths() -> Dictionary:
	var out := {}
	for row: Dictionary in _rows():
		out[row["path_id"]] = StringName(str(row["surface"]))
	return out


func _tell_paths(accepted: bool) -> bool:
	var before := _laid
	_laid = _all_paths()
	if not accepted:
		return false
	var spots := PackedVector3Array()
	var surface := &""
	var length := 0.0
	var half := 0.6
	for row: Dictionary in _rows():
		if before.get(row["path_id"], &"") == _laid[row["path_id"]]:
			continue
		var line: PackedVector2Array = row["points"]
		surface = _laid[row["path_id"]]
		half = float((row["half_widths"] as PackedFloat32Array)[0]) if not (row["half_widths"] as PackedFloat32Array).is_empty() else half
		length += _length(line)
		spots.append_array(_spots_on(line))
	if not spots.is_empty():
		_post_line(&"path", surface, spots, length, half, &"path")
		return true
	for id: Variant in before:
		if not _laid.has(id):
			post(&"remove", &"accepted", before[id], _middle(_path_area), 0.3, &"path", {"nowhere": true})
			return true
	return false


## Where something went away. Its line is gone, so there is a sound but no dust.
static func _middle(area: Rect2) -> Vector3:
	var p := area.get_center()
	return Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y)


func _tell_fences(ids: Array, accepted: bool) -> void:
	var spots := PackedVector3Array()
	var kind := &""
	var length := 0.0
	var gone := &""
	for id: Variant in ids:
		var key := StringName(str(id))
		var record: Dictionary = _fences.call(&"get_fence", key)
		if record.is_empty():
			gone = _kinds.get(key, &"picket")
			_kinds.erase(key)
			continue
		_kinds[key] = StringName(str(record["kind"]))
		var line: PackedVector2Array = record["points"]
		kind = _kinds[key]
		length += _length(line)
		spots.append_array(_spots_on(line))
	if not accepted:
		return
	if not spots.is_empty():
		_post_line(&"fence", kind, spots, length, 0.12, &"fence")
	elif gone != &"":
		post(&"remove", &"accepted", gone, _middle(_fence_area), 0.3, &"fence", {"nowhere": true})


func _post_line(verb: StringName, material: StringName, spots: PackedVector3Array, length: float, reach: float, source: StringName) -> void:
	var few := PackedVector3Array()
	var step := maxf(1.0, spots.size() / float(MAX_SPOTS))
	var i := 0.0
	while int(i) < spots.size():
		few.append(spots[int(i)])
		i += step
	post(verb, &"accepted", material, few[few.size() / 2], clampf(length / 25.0, 0.2, 1.0), source, {"points": few, "reach_m": reach})


static func _length(line: PackedVector2Array) -> float:
	var out := 0.0
	for i in range(1, line.size()):
		out += line[i - 1].distance_to(line[i])
	return out


## On the ground every SPOT_M along a line.
static func _spots_on(line: PackedVector2Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var rest := 0.0
	for i in range(1, line.size()):
		var a := line[i - 1]
		var long := a.distance_to(line[i])
		while rest <= long and long > 0.0:
			var p := a.lerp(line[i], rest / long)
			out.append(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))
			rest += SPOT_M
		rest -= long
	return out
