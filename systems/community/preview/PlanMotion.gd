class_name PlanMotion
extends RefCounted
## CP5.2 - the plan's after-regeneration motion (DESIGN.md §2.1, §2.6).
##
## Pure state machine: `PlanOverlay` calls `begin(previous, current)` when a newer result
## arrives, `advance(delta)` from `_process`, and asks `grow_scale()` / `fade_alpha()` while
## drawing. Changed lots grow from their frontage line over `DURATION_S` (150 ms, the prompt's
## ceiling) and removed lots fade over the same window. Nothing here waits: input, drags and
## the preview pipeline run exactly as before, and a new result simply restarts the window.
##
## Reduced motion: `read_reduced_motion()` asks an optional `&"settings"` service (three
## tolerated method spellings) and then `ProjectSettings`; when set, `begin()` finishes the
## window immediately so nothing animates.

const DURATION_S := 0.15
const EPSILON := 0.000001
const SETTING_PATH := "blockscape/accessibility/reduce_motion"

var _reduced := false
## The preference read when the window was last synced. An explicit `set_reduced_motion()`
## holds until the preference itself changes, so a probe or a HUD toggle is not undone by the
## next frame.
var _preference := false
var _elapsed := 0.0
var _animating := false
var _grown: Array[StringName] = []
var _removed: Array[StringName] = []
var _origins: Dictionary = {}
var _removed_polygons: Dictionary = {}


func _init() -> void:
	_preference = read_reduced_motion()
	_reduced = _preference


## Read once per overlay; tests set it directly.
static func read_reduced_motion() -> bool:
	var settings: Object = null
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var locator := tree.root.get_node_or_null("ServiceLocator")
		if locator != null and locator.has_method("get_service"):
			var service: Variant = locator.call("get_service", &"settings")
			settings = service if service is Object else null
	if settings != null:
		for method in ["is_reduce_motion", "get_reduce_motion", "is_reduced_motion"]:
			if settings.has_method(method):
				var value: Variant = settings.call(method)
				if value is bool:
					return value
	return bool(ProjectSettings.get_setting(SETTING_PATH, false))


func set_reduced_motion(on: bool) -> void:
	_reduced = on
	if on:
		_finish()


func is_reduced_motion() -> bool:
	return _reduced


## Re-read the accessibility preference and adopt it when it changed since the last sync.
## Returns true when it changed (and the window was therefore finished if now reduced).
func sync_preference() -> bool:
	var current := read_reduced_motion()
	if current == _preference:
		return false
	_preference = current
	set_reduced_motion(current)
	return true


## Diff the previous result's lots against the newest one. New or reshaped lots grow from
## their frontage; missing lots fade. Under reduced motion the window is skipped.
func begin(previous: Dictionary, current: Dictionary) -> void:
	_grown.clear()
	_removed.clear()
	_origins.clear()
	_removed_polygons.clear()
	_elapsed = 0.0
	var before := _lot_map(previous)
	var after := _lot_map(current)
	for key in after.keys():
		var polygon: PackedVector2Array = after[key]
		var changed := not before.has(key)
		if not changed:
			var old: PackedVector2Array = before[key]
			changed = old != polygon
		if not changed:
			continue
		_grown.append(key)
		_origins[key] = _frontage_mid(current, key)
	for key in before.keys():
		if after.has(key):
			continue
		_removed.append(key)
		_removed_polygons[key] = before[key]
	_animating = not _grown.is_empty() or not _removed.is_empty()
	if _reduced:
		_finish()


## Advance the window. Returns true while it is still running.
func advance(delta: float) -> bool:
	if not _animating:
		return false
	_elapsed = minf(_elapsed + maxf(delta, 0.0), DURATION_S)
	if _elapsed >= DURATION_S - EPSILON:
		_finish()
		return false
	return true


func is_animating() -> bool:
	return _animating


func get_elapsed() -> float:
	return _elapsed


func get_progress(key: StringName) -> float:
	if _grown.has(key):
		return clampf(_elapsed / DURATION_S, 0.0, 1.0) if _animating else 1.0
	return 1.0


## Depth scale from the frontage: 0 at the frontage line, 1 when grown. `x` stays 1.
func grow_scale(key: StringName) -> Vector2:
	return Vector2(1.0, get_progress(key))


func fade_alpha(key: StringName) -> float:
	if _removed.has(key):
		return 0.15 if _animating else 0.0
	return 1.0


func get_grown_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(_grown)
	return out


func get_removed_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(_removed)
	return out


func get_removed_polygon(key: StringName) -> PackedVector2Array:
	var value: Variant = _removed_polygons.get(key, PackedVector2Array())
	return value if value is PackedVector2Array else PackedVector2Array()


## The frontage midpoint a lot grows from, in plan space.
func origin_of(key: StringName) -> Vector2:
	var value: Variant = _origins.get(key, Vector2.ZERO)
	return value if value is Vector2 else Vector2.ZERO


func _finish() -> void:
	_animating = false
	_elapsed = DURATION_S
	# The removed keys stay queryable (`fade_alpha` answers 0 for them); only the geometry a
	# fade needed is dropped, so a finished window costs nothing per frame.
	_removed_polygons.clear()


func _frontage_mid(result: Dictionary, key: StringName) -> Vector2:
	var graph := _dict(result.get("street_graph", {}))
	for raw in _rows(graph.get("edges", [])):
		if StringName(str(raw.get("key", &""))) != key:
			continue
		var points := _polyline(raw.get("points", PackedVector2Array()))
		if points.size() >= 2:
			return (points[0] + points[points.size() - 1]) * 0.5
	for raw in _rows(result.get("lots", [])):
		if StringName(str(raw.get("key", &""))) != key:
			continue
		var polygon := _polyline(raw.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3:
			return (polygon[0] + polygon[polygon.size() - 1]) * 0.5
	return Vector2.ZERO


func _lot_map(result: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in _rows(result.get("lots", [])):
		var polygon := _polyline(raw.get("polygon", PackedVector2Array()))
		if polygon.size() < 3:
			continue
		out[StringName(str(raw.get("key", &"")))] = polygon
	return out


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _polyline(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw as Vector2)
	return out
