class_name RuntimeBakeCache
extends RefCounted
## BC5.4 — one asset per canonical key, nothing older.
##
## The cache is the reuse rule the task asks for: the key covers the blueprint's
## feature data, the selected variant and the caller's material parameters, so two
## equal designs share one asset and an edited design never reuses the old one.
##
## A revision must not leave the old asset reachable through this object. Every
## asset records the blueprint id and generation it was built from; `prune()` drops
## every other entry for that blueprint, and `invalidate_blueprint()` drops them
## all. `RuntimeBakeInstance.sync()` and RuntimeBakeDistrict.rebuild() never hold an
## asset they did not just look up.
##
## The canonical key hashes the whole authoring tree, so it costs milliseconds on a
## tower. `get_asset()` therefore takes the caller's content revision: while that
## revision and the bake options are unchanged, the key is reused. Omit the revision
## (-1) when there is none, and the key is hashed every time.

const DEFAULT_MAX_ENTRIES := 32
const MEMO_LIMIT := 256

## Edits and undo go back and forth between designs, so a few more than stand are kept.
const SPARE := 16

var max_entries := DEFAULT_MAX_ENTRIES
var _entries: Dictionary = {}      ## String -> RuntimeAsset
var _order: Array[String] = []     ## oldest use first once the cache is nearly full
var _memo: Dictionary = {}         ## int object id -> {revision, token, key, blueprint_id}
var _builds := 0
var _hits := 0
var _key_computations := 0


## Make room for a district of `count` buildings; trim() gives it back when it shrinks. The
## district holds the assets that stand anyway, so only the spare ones cost memory.
func reserve(count: int) -> void:
	max_entries = maxi(DEFAULT_MAX_ENTRIES, count + SPARE)


func key_for(blueprint: BuildingBlueprint, options: Dictionary = {}) -> String:
	return RuntimeBake.key_for(blueprint, options)


## `revision` is the caller's content revision for this blueprint resource (for
## example `BuildingInstance.revision`). When it is >= 0 and unchanged together with
## the bake options, the canonical key is reused instead of recomputed. Pass -1 to
## force a content hash.
func get_asset(
	blueprint: BuildingBlueprint,
	options: Dictionary = {},
	assembly: Dictionary = {},
	revision: int = -1
) -> RuntimeAsset:
	var key := _key_for(blueprint, options, revision)
	if _entries.has(key):
		_hits += 1
		# Oldest use goes first, so a trim never drops what the district is drawing.
		if _entries.size() >= max_entries - SPARE:
			_order.erase(key)
			_order.append(key)
		return _entries[key] as RuntimeAsset
	var asset := RuntimeBake.build(blueprint, options, assembly, key)
	_builds += 1
	_remember(key, asset)
	return asset


## Drop one key. A caller that knows the old asset is stale uses this before a
## rebuild; `RuntimeBakeInstance.sync()` does not need it, because a new key simply
## misses.
func invalidate_key(key: String) -> bool:
	if not _entries.has(key):
		return false
	_entries.erase(key)
	_order.erase(key)
	return true


## Drop every asset for one blueprint id, whatever key it was stored under.
func invalidate_blueprint(blueprint_id: StringName) -> int:
	if String(blueprint_id).is_empty():
		return 0
	var doomed: Array[String] = []
	for key in _order:
		var asset: RuntimeAsset = _entries.get(key, null)
		if asset != null and asset.blueprint_id == blueprint_id:
			doomed.append(key)
	for key in doomed:
		_entries.erase(key)
		_order.erase(key)
	_forget_memo(blueprint_id)
	return doomed.size()


## Keep only `keep_key` for this blueprint id. Returns the number evicted.
func prune(blueprint_id: StringName, keep_key: String) -> int:
	if String(blueprint_id).is_empty():
		return 0
	var doomed: Array[String] = []
	for key in _order:
		if key == keep_key:
			continue
		var asset: RuntimeAsset = _entries.get(key, null)
		if asset != null and asset.blueprint_id == blueprint_id:
			doomed.append(key)
	for key in doomed:
		_entries.erase(key)
		_order.erase(key)
	return doomed.size()


func has_key(key: String) -> bool:
	return _entries.has(key)


func size() -> int:
	return _entries.size()


func clear() -> void:
	_entries.clear()
	_order.clear()
	_memo.clear()


func stats() -> Dictionary:
	var modes := {}
	var generations: Array[int] = []
	for key in _order:
		var asset: RuntimeAsset = _entries.get(key, null)
		if asset == null:
			continue
		var mode := String(asset.mode)
		modes[mode] = int(modes.get(mode, 0)) + 1
		generations.append(asset.generation)
	var stage := 0
	for generation in generations:
		stage = maxi(stage, generation)
	return {
		"entries": _entries.size(),
		"max_entries": max_entries,
		"builds": _builds,
		"hits": _hits,
		"key_computations": _key_computations,
		"modes": modes,
		"latest_generation": stage,
	}


func _key_for(blueprint: BuildingBlueprint, options: Dictionary, revision: int) -> String:
	if blueprint == null or revision < 0:
		_key_computations += 1
		return key_for(blueprint, options)
	var object_id := blueprint.get_instance_id()
	var token := RuntimeValueKey.of(RuntimeBake.bake_options(options))
	var memo_value: Variant = _memo.get(object_id, null)
	if memo_value is Dictionary:
		var memo: Dictionary = memo_value
		if int(memo.get("revision", -1)) == revision and str(memo.get("token", "")) == token:
			return str(memo.get("key", ""))
	var computed := key_for(blueprint, options)
	_key_computations += 1
	_memo[object_id] = {
		"revision": revision,
		"token": token,
		"key": computed,
		"blueprint_id": blueprint.id,
	}
	if _memo.size() > maxi(MEMO_LIMIT, max_entries * 2):
		_memo.clear()
	return computed


func _forget_memo(blueprint_id: StringName) -> void:
	var doomed: Array = []
	for object_id in _memo.keys():
		var memo: Dictionary = _memo[object_id]
		if StringName(str(memo.get("blueprint_id", &""))) == blueprint_id:
			doomed.append(object_id)
	for object_id in doomed:
		_memo.erase(object_id)


func _remember(key: String, asset: RuntimeAsset) -> void:
	_entries[key] = asset
	_order.append(key)
	trim()


func trim() -> void:
	while _order.size() > max_entries:
		var oldest: String = _order.pop_front()
		_entries.erase(oldest)
