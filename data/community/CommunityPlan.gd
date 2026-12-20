class_name CommunityPlan
extends Resource
## One community plan: the authored boundary, its access entries, parameters, custom
## zones, manual-edit records and committed id maps (DESIGN.md §6, §12).
##
## Generated geometry is NEVER stored here. `overrides` holds the typed edit records
## from DESIGN.md §6.6 and the pipeline is `generate -> apply overrides -> tile ->
## validate`; a plan regenerates identically from its data and its seed.
##
## Two plain-data exits, both recursively free of Object/Resource references:
## `to_snapshot()` for the preview worker, `to_save_dict()` for the registry's save
## provider (version 1). Both round-trip through `from_snapshot()` /
## `from_save_dict()`, which tolerate missing keys (older save) and unknown keys
## (newer save) — the save entry point warns once per load, the rest is silent.
##
## Committed ids live in `key_to_*_ids` maps keyed by plan key, which is how a
## revision diffs new work against what already exists.

const SAVE_VERSION := 1
const MIN_CLOSING_EDGES := 3
## Ends closer than this are the same vertex: shared community edges are exact, but a
## save round-trip through floats must still compare equal.
const EDGE_JOIN_TOLERANCE_M := 0.01

const SAVE_KEYS: Array[StringName] = [
	&"version",
	&"id",
	&"name",
	&"edges",
	&"entries",
	&"params",
	&"zones",
	&"overrides",
	&"manual_counter",
	&"is_committed",
	&"is_draft",
	&"key_to_segment_ids",
	&"key_to_node_ids",
	&"key_to_parcel_ids",
]

@export var id: StringName = &""
@export var name: String = ""
@export var edges: Array[CommunityEdge] = []
@export var entries: Array[EntryNode] = []
@export var params: PlanParams = PlanParams.new()
@export var zones: Array[CustomZonePlan] = []
## DESIGN.md §6.6 records, each `{kind: StringName, ...}`. Validated by PlanRecords.
@export var overrides: Array[Dictionary] = []
## Source of `CommunityKeys.next_manual_key()`. Monotonic across save and load.
@export var manual_counter: int = 0
@export var is_committed: bool = false
@export var is_draft: bool = false
## Plan key -> committed entity ids. Saved with the plan; never regenerated.
@export var key_to_segment_ids: Dictionary = {}
@export var key_to_node_ids: Dictionary = {}
@export var key_to_parcel_ids: Dictionary = {}

## Diagnostics for the last from_snapshot()/from_save_dict() call: one entry per
## tolerated problem, so a test (or a debug HUD) can see what the load skipped.
static var last_warnings: Array[String] = []


## Normalise every stored handle and counter into its legal domain. Called after a load
## and after any bulk edit, so the generator never sees an illegal value. Stored edges go
## through `sanitise_stored()`: curve_t clamps and non-finite bulges reset, but a finite
## derived sub-arc (CP1.2 exact split) survives instead of being snapped straight.
func sanitise() -> void:
	id = StringName(str(id))
	manual_counter = maxi(manual_counter, 0)
	for edge in edges:
		if edge != null:
			edge.sanitise_stored()
	for entry in entries:
		if entry != null:
			entry.sanitise()
	_split_shared_entry_ids()
	for zone in zones:
		if zone != null:
			zone.sanitise()
	if params == null:
		params = PlanParams.new()
	params.sanitise()


## Two entrances under one id become one junction and pull the streets across the area. Plans
## saved while "Accept all" handed out the same id are repaired here.
func _split_shared_entry_ids() -> void:
	var used := {}
	for entry in entries:
		if entry != null and not used.has(entry.id):
			used[entry.id] = entry
	for entry in entries:
		if entry == null or used[entry.id] == entry:
			continue
		var index := 1
		while used.has(StringName("entry_%d" % index)):
			index += 1
		entry.id = StringName("entry_%d" % index)
		used[entry.id] = entry


# --- plain data -------------------------------------------------------------

## Plain data only: no Object and no Resource anywhere, recursively. This is the
## worker handoff and the draft snapshot the HUD reads.
func to_snapshot() -> Dictionary:
	return {
		"id": String(id),
		"name": name,
		"edges": _edge_rows(),
		"entries": _entry_rows(),
		"params": (params if params != null else PlanParams.new()).to_dict(),
		"zones": _zone_rows(),
		"overrides": _plain_overrides(overrides),
		"manual_counter": manual_counter,
		"is_committed": is_committed,
		"is_draft": is_draft,
		"key_to_segment_ids": _plain_key_map(key_to_segment_ids),
		"key_to_node_ids": _plain_key_map(key_to_node_ids),
		"key_to_parcel_ids": _plain_key_map(key_to_parcel_ids),
	}


static func from_snapshot(d: Dictionary) -> CommunityPlan:
	last_warnings.clear()
	var plan := _from_plain(d)
	plan.sanitise()
	return plan


## The registry's save section. `version` is required for a save, absent from a
## snapshot; otherwise the two shapes are identical.
func to_save_dict() -> Dictionary:
	var out := to_snapshot()
	out["version"] = SAVE_VERSION
	return out


static func from_save_dict(d: Dictionary) -> CommunityPlan:
	last_warnings.clear()
	var version := SAVE_VERSION
	var version_value: Variant = d.get("version")
	if version_value is int or version_value is float:
		version = int(version_value)
	if version > SAVE_VERSION:
		_note("save version %d is newer than %d; unknown keys are skipped" % [version, SAVE_VERSION])
	var unknown: Array[String] = []
	for key in d.keys():
		var key_text := String(key)
		if not SAVE_KEYS.has(StringName(key_text)):
			unknown.append(key_text)
	var missing: Array[String] = []
	for key in SAVE_KEYS:
		if not d.has(String(key)) and not d.has(StringName(key)):
			missing.append(String(key))
	if not unknown.is_empty():
		_note("ignoring unknown save keys: %s" % ", ".join(unknown))
	if not missing.is_empty():
		_note("save is missing keys, defaults used: %s" % ", ".join(missing))
	var plan := _from_plain(d)
	plan.sanitise()
	return plan


## Deep and independent: no edge, zone, param or override is shared with this plan.
## Used by the session's draft/committed pair and by an undo snapshot.
func duplicate_plan() -> CommunityPlan:
	var copy := CommunityPlan.new()
	copy.id = id
	copy.name = name
	for edge in edges:
		if edge != null:
			copy.edges.append(edge.duplicate_own())
	for entry in entries:
		if entry != null:
			copy.entries.append(entry.duplicate_own())
	copy.params = params.duplicate_own() if params != null else PlanParams.new()
	for zone in zones:
		if zone != null:
			copy.zones.append(zone.duplicate_own())
	copy.overrides.assign(_plain_overrides(overrides))
	copy.manual_counter = manual_counter
	copy.is_committed = is_committed
	copy.is_draft = is_draft
	copy.key_to_segment_ids = _copy_key_map(key_to_segment_ids)
	copy.key_to_node_ids = _copy_key_map(key_to_node_ids)
	copy.key_to_parcel_ids = _copy_key_map(key_to_parcel_ids)
	return copy


## A closed boundary is three or more edges whose ends chain (each edge's end meets
## the next edge's start). Fewer than three edges can never enclose an area.
func is_closed() -> bool:
	if edges.size() < MIN_CLOSING_EDGES:
		return false
	for index in edges.size():
		var current: CommunityEdge = edges[index]
		var following: CommunityEdge = edges[(index + 1) % edges.size()]
		if current == null or following == null:
			return false
		if current.end.distance_to(following.start) > EDGE_JOIN_TOLERANCE_M:
			return false
	return true


# --- internals --------------------------------------------------------------

static func _from_plain(d: Dictionary) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = StringName(str(d.get("id", "")))
	plan.name = str(d.get("name", ""))
	var edge_rows: Variant = d.get("edges")
	if edge_rows is Array:
		for row in edge_rows as Array:
			if row is Dictionary:
				plan.edges.append(CommunityEdge.from_dict(row))
	var entry_rows: Variant = d.get("entries")
	if entry_rows is Array:
		for row in entry_rows as Array:
			if row is Dictionary:
				plan.entries.append(EntryNode.from_dict(row))
	var param_rows: Variant = d.get("params")
	plan.params = PlanParams.from_dict(param_rows if param_rows is Dictionary else {})
	var zone_rows: Variant = d.get("zones")
	if zone_rows is Array:
		for row in zone_rows as Array:
			if row is Dictionary:
				plan.zones.append(CustomZonePlan.from_dict(row))
	var override_rows: Variant = d.get("overrides")
	if override_rows is Array:
		plan.overrides.assign(_plain_overrides(override_rows))
	var counter_value: Variant = d.get("manual_counter")
	if counter_value is int or counter_value is float:
		plan.manual_counter = int(counter_value)
	plan.is_committed = _flag(d, "is_committed", false)
	plan.is_draft = _flag(d, "is_draft", false)
	plan.key_to_segment_ids = _read_key_map(d.get("key_to_segment_ids"))
	plan.key_to_node_ids = _read_key_map(d.get("key_to_node_ids"))
	plan.key_to_parcel_ids = _read_key_map(d.get("key_to_parcel_ids"))
	return plan


func _edge_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for edge in edges:
		if edge != null:
			rows.append(edge.to_dict())
	return rows


func _entry_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for entry in entries:
		if entry != null:
			rows.append(entry.to_dict())
	return rows


func _zone_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for zone in zones:
		if zone != null:
			rows.append(zone.to_dict())
	return rows


static func _plain_overrides(source: Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for row in source:
		if row is Dictionary:
			var copied: Variant = PlanParams.copy_plain(row)
			if copied is Dictionary:
				rows.append(copied)
	return rows


## StringName keys and StringName id arrays in memory; Strings in plain data, so a
## save survives a reload without a Resource or a typed-array surprise.
## `{String(key): [String(id)]}`. Canonical arrays stay arrays; a historical **scalar**
## id (`{key: "parcel_3"}`), written before CP5.1, is stored as a one-element list so a
## save/load no longer erases it.
static func _plain_key_map(source: Dictionary) -> Dictionary:
	var out := {}
	for key in source.keys():
		var ids: Array[String] = []
		var values: Variant = source[key]
		if values is Array:
			for value in values as Array:
				ids.append(str(value))
		elif values != null:
			var scalar := str(values)
			if not scalar.is_empty():
				ids.append(scalar)
		out[str(key)] = ids
	return out


static func _copy_key_map(source: Dictionary) -> Dictionary:
	var out := {}
	for key in source.keys():
		var ids: Array[StringName] = []
		var values: Variant = source[key]
		if values is Array:
			for value in values as Array:
				ids.append(StringName(str(value)))
		elif values != null:
			# A historical scalar map (`key_to_parcel_ids: {key: "parcel_3"}`) reads as
			# the canonical one-element list.
			var scalar := StringName(str(values))
			if scalar != &"":
				ids.append(scalar)
		out[StringName(str(key))] = ids
	return out


static func _read_key_map(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	return _copy_key_map(value as Dictionary)


static func _flag(source: Dictionary, key: String, fallback: bool) -> bool:
	var value: Variant = source.get(key)
	return value if value is bool else fallback


static func _note(message: String) -> void:
	last_warnings.append(message)
	push_warning("CommunityPlan: " + message)
