class_name DistrictBuildingPool
extends RefCounted
## The per-district "Allowed Building Pool" (BC5.3, lane Z).
##
## One entry pins what automatic growth may build in this district:
##   * template-wide  -> template_id only; every variant and colorway of it is allowed
##   * variant        -> template_id + variant_id; every colorway of that variant
##   * colorway       -> template_id + colorway_id; the template's selected variant
##                       (entry_allows_design(), not the raw-id entry_allows())
##
## Entries are primitives only (String ids, a bool), so they live inside
## ParcelManager's save section, not in a new autoload or a new `data/` Resource.
## A pool is owned by the district: ParcelManager creates one, persists it with the
## parcels, and restores it on load. `DistrictBuildingGrowthPolicy` reads it; BC6.3
## edits it through ParcelManager.
##
## The pool stores no geometry and resolves no template itself. It answers one
## question - "does this design id triple pass an enabled entry?" - so a stale id
## can only produce "not allowed", never a half-loaded building.

const SAVE_VERSION := 1
const MAX_ENTRIES := 256
const MAX_ID_LENGTH := 64

const SCOPE_TEMPLATE := &"template"
const SCOPE_VARIANT := &"variant"
const SCOPE_COLORWAY := &"colorway"

const REASON_BAD_TEMPLATE := &"bad_template_id"
const REASON_DUPLICATE := &"duplicate_entry"
const REASON_FULL := &"pool_full"

## Save keys. Renaming one is a save-format break (contract §5b).
const KEY_VERSION := "version"
const KEY_SEED := "seed"
const KEY_ENTRIES := "entries"
const KEY_ID := "id"
const KEY_TEMPLATE := "template_id"
const KEY_VARIANT := "variant_id"
const KEY_COLORWAY := "colorway_id"
const KEY_SCOPE := "scope"
const KEY_ENABLED := "enabled"

## Deterministic growth seed for this district. 0 means "policy caller supplies
## one"; any other value is the stable seed BC6.2 reuses every cycle.
var _seed: int = 0
var _entries: Array[Dictionary] = []


# --- district state ---------------------------------------------------------

func get_seed() -> int:
	return _seed


func set_seed(value: int) -> void:
	_seed = value


func get_count() -> int:
	return _entries.size()


func is_empty() -> bool:
	return _entries.is_empty()


## Deep copies: an editor may stage a change before committing it.
func get_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _entries:
		out.append(entry.duplicate(true))
	return out


func get_entry(entry_id: StringName) -> Dictionary:
	var index := _index_of(entry_id)
	if index < 0:
		return {}
	return _entries[index].duplicate(true)


func has_entry(entry_id: StringName) -> bool:
	return _index_of(entry_id) >= 0


# --- editing ----------------------------------------------------------------

## Add one pin. Returns {ok, reason_code, reason, entry}; a duplicate returns the
## existing entry so a caller can select it instead of adding a second copy.
func add_entry(
	template_id: StringName,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	var entry := normalize_entry({
		KEY_TEMPLATE: String(template_id),
		KEY_VARIANT: String(variant_id),
		KEY_COLORWAY: String(colorway_id),
		KEY_ENABLED: true,
	})
	if entry.is_empty():
		return _refusal(REASON_BAD_TEMPLATE, "The template id is empty or not a valid id.")
	if _entries.size() >= MAX_ENTRIES:
		return _refusal(REASON_FULL, "The pool already holds %d entries." % MAX_ENTRIES)
	var existing := _matching_entry(entry)
	if not existing.is_empty():
		var duplicate := _refusal(REASON_DUPLICATE, "That design is already in the pool.")
		duplicate[KEY_ENTRIES] = existing.duplicate(true)
		duplicate["entry"] = existing.duplicate(true)
		return duplicate
	_entries.append(entry)
	return {"ok": true, "reason_code": &"", "reason": "", "entry": entry.duplicate(true)}


func remove_entry(entry_id: StringName) -> bool:
	var index := _index_of(entry_id)
	if index < 0:
		return false
	_entries.remove_at(index)
	return true


## A disabled entry keeps its ids and position, so re-enabling it is one toggle
## and the save stays stable.
func set_entry_enabled(entry_id: StringName, enabled: bool) -> bool:
	var index := _index_of(entry_id)
	if index < 0:
		return false
	_entries[index][KEY_ENABLED] = enabled
	return true


func clear() -> void:
	_entries.clear()
	_seed = 0


func duplicate_pool() -> DistrictBuildingPool:
	var copy := DistrictBuildingPool.new()
	copy.load_state(to_state())
	return copy


# --- membership -------------------------------------------------------------

## Whether one design id triple is allowed by any enabled entry.
static func all_allows(pool: DistrictBuildingPool, template_id: StringName, variant_id: StringName, colorway_id: StringName) -> bool:
	if pool == null:
		return false
	for entry in pool._entries:
		if entry_allows(entry, template_id, variant_id, colorway_id):
			return true
	return false


## One entry against one design, by ids only. An empty entry id means "any", so a
## colourway pin with no variant answers true for every variant that carries that
## colourway. That is the raw row rule; use entry_allows_design() when the
## template's selected variant is known and a colourway pin must honour it.
static func entry_allows(
	entry: Dictionary,
	template_id: StringName,
	variant_id: StringName,
	colorway_id: StringName
) -> bool:
	if not bool(entry.get(KEY_ENABLED, true)):
		return false
	if String(entry.get(KEY_TEMPLATE, "")) != String(template_id):
		return false
	var entry_variant := str(entry.get(KEY_VARIANT, ""))
	if not entry_variant.is_empty() and entry_variant != String(variant_id):
		return false
	var entry_colorway := str(entry.get(KEY_COLORWAY, ""))
	if not entry_colorway.is_empty() and entry_colorway != String(colorway_id):
		return false
	return true


## One entry against one design with the template's selected variant supplied.
## A colourway pin means "the selected variant in this colourway": another variant
## that happens to share the colourway is not allowed. An unknown selected variant
## refuses the colourway pin, because membership must never be guessed. Template
## and variant pins ignore `selected_variant_id`.
static func entry_allows_design(
	entry: Dictionary,
	template_id: StringName,
	variant_id: StringName,
	colorway_id: StringName,
	selected_variant_id: StringName
) -> bool:
	if not entry_allows(entry, template_id, variant_id, colorway_id):
		return false
	if not str(entry.get(KEY_VARIANT, "")).is_empty():
		return true
	if str(entry.get(KEY_COLORWAY, "")).is_empty():
		return true
	var selected := String(selected_variant_id)
	if selected.is_empty():
		return false
	return selected == String(variant_id)


## Whether any enabled entry allows one design with its selected variant.
static func all_allows_design(
	pool: DistrictBuildingPool,
	template_id: StringName,
	variant_id: StringName,
	colorway_id: StringName,
	selected_variant_id: StringName
) -> bool:
	if pool == null:
		return false
	for entry in pool._entries:
		if entry_allows_design(entry, template_id, variant_id, colorway_id, selected_variant_id):
			return true
	return false


static func scope_for(variant_id: StringName, colorway_id: StringName) -> StringName:
	if not String(colorway_id).is_empty():
		return SCOPE_COLORWAY
	if not String(variant_id).is_empty():
		return SCOPE_VARIANT
	return SCOPE_TEMPLATE


# --- save contract §5b ------------------------------------------------------

func to_state() -> Dictionary:
	var rows: Array[Dictionary] = []
	for entry in _entries:
		rows.append(entry.duplicate(true))
	return {
		KEY_VERSION: SAVE_VERSION,
		KEY_SEED: _seed,
		KEY_ENTRIES: rows,
	}


## Tolerant load: a malformed row, a duplicate id or a duplicate design is
## skipped with one warning, never a failed district load. Unknown keys (a newer
## build) are ignored. A pool written by a newer build still loads its known rows.
func load_state(state: Dictionary) -> Error:
	clear()
	if state.is_empty():
		return OK
	var version := int(state.get(KEY_VERSION, 1))
	if version > SAVE_VERSION:
		push_warning(
			"DistrictBuildingPool: section version %d is newer than %d; loading the known keys."
			% [version, SAVE_VERSION]
		)
	_seed = int(state.get(KEY_SEED, 0))
	var rows: Variant = state.get(KEY_ENTRIES, [])
	if not (rows is Array):
		push_warning("DistrictBuildingPool.load_state(): 'entries' is not an array; pool stays empty.")
		return OK
	for raw in rows as Array:
		if _entries.size() >= MAX_ENTRIES:
			push_warning("DistrictBuildingPool.load_state(): more than %d entries; extras skipped." % MAX_ENTRIES)
			break
		if not (raw is Dictionary):
			push_warning("DistrictBuildingPool.load_state(): skipping a non-dictionary entry.")
			continue
		var entry := normalize_entry(raw as Dictionary)
		if entry.is_empty():
			continue
		if _index_of(StringName(str(entry[KEY_ID]))) >= 0:
			push_warning("DistrictBuildingPool.load_state(): duplicate entry id '%s'; skipped." % str(entry[KEY_ID]))
			continue
		if not _matching_entry(entry).is_empty():
			push_warning("DistrictBuildingPool.load_state(): duplicate design pin; skipped.")
			continue
		_entries.append(entry)
		Ids.observe(StringName(str(entry[KEY_ID])))
	return OK


## One canonical row from any dictionary (a save row, a UI row, an import).
## Returns {} for a missing/invalid template id. An empty id gets a fresh one.
static func normalize_entry(raw: Dictionary) -> Dictionary:
	var template := StringName(str(raw.get(KEY_TEMPLATE, "")).strip_edges())
	if not _is_valid_id(template):
		return {}
	var variant := StringName(str(raw.get(KEY_VARIANT, "")).strip_edges())
	var colorway := StringName(str(raw.get(KEY_COLORWAY, "")).strip_edges())
	if not _is_plain_id(variant) or not _is_plain_id(colorway):
		return {}
	var entry_id := StringName(str(raw.get(KEY_ID, "")).strip_edges())
	if String(entry_id).is_empty():
		entry_id = Ids.next(&"pool")
	return {
		KEY_ID: String(entry_id),
		KEY_TEMPLATE: String(template),
		KEY_VARIANT: String(variant),
		KEY_COLORWAY: String(colorway),
		KEY_SCOPE: String(scope_for(variant, colorway)),
		KEY_ENABLED: bool(raw.get(KEY_ENABLED, true)),
	}


static func _is_valid_id(value: StringName) -> bool:
	var text := String(value)
	if text.is_empty() or text.length() > MAX_ID_LENGTH:
		return false
	if text.contains("/") or text.contains("\\"):
		return false
	return true


static func _is_plain_id(value: StringName) -> bool:
	var text := String(value)
	if text.is_empty():
		return true
	if text.length() > MAX_ID_LENGTH:
		return false
	# ':' separates the parts of a design key (DistrictBuildingGrowthPolicy).
	return not text.contains(":") and not text.contains("/") and not text.contains("\\")


func _index_of(entry_id: StringName) -> int:
	var wanted := String(entry_id)
	for index in _entries.size():
		if str(_entries[index].get(KEY_ID, "")) == wanted:
			return index
	return -1


func _matching_entry(entry: Dictionary) -> Dictionary:
	for existing in _entries:
		if (
			str(existing.get(KEY_TEMPLATE, "")) == str(entry.get(KEY_TEMPLATE, ""))
			and str(existing.get(KEY_VARIANT, "")) == str(entry.get(KEY_VARIANT, ""))
			and str(existing.get(KEY_COLORWAY, "")) == str(entry.get(KEY_COLORWAY, ""))
		):
			return existing
	return {}


static func _refusal(reason_code: StringName, reason: String) -> Dictionary:
	return {"ok": false, "reason_code": reason_code, "reason": reason, "entry": {}}
