class_name CommunityRegistry
extends Node
## Committed community plans and kept drafts, and their save provider (DESIGN.md §10,
## §12; skills/12 §4).
##
## Registered as the ServiceLocator service `&"communities"` and as the save provider
## `&"communities"`. It never builds geometry: a plan is exactly its authored data,
## boundary edges, entries, params, zones, overrides and key-to-id maps. `plans` holds
## committed plans by `CommunityPlan.id`; `drafts` holds uncommitted plans a player
## chose to keep when leaving the planner.
##
## Both collections save through `CommunityPlan.to_save_dict()` (version 1) and load
## through `from_save_dict()`, which tolerates missing and unknown keys. Only commit
## commands may call `add()`/`replace()`/`remove()`, so a draft never reaches the
## committed map by accident.

const SAVE_VERSION := 1
const SAVE_KEY := &"communities"
const SAVE_KEYS: Array[StringName] = [&"version", &"plans", &"drafts"]

## Committed plans by id. Insertion order is presentation order.
var _plans: Dictionary = {} ## StringName -> CommunityPlan
var _drafts: Array[CommunityPlan] = []


# --- reads ------------------------------------------------------------------

func get_communities() -> Array[CommunityPlan]:
	var out: Array[CommunityPlan] = []
	for value in _plans.values():
		var plan := value as CommunityPlan
		if plan != null:
			out.append(plan)
	return out


func get_community(id: StringName) -> CommunityPlan:
	if id == &"":
		return null
	return _plans.get(id) as CommunityPlan


## The committed plan whose boundary contains `xz`, or null. Uses the sampled
## boundary and `Geom2D.point_in_polygon()`, so the answer matches what is drawn.
func community_at(xz: Vector2) -> CommunityPlan:
	for value in _plans.values():
		var plan := value as CommunityPlan
		if plan == null:
			continue
		var polygon := WorldSnapshot.plan_polygon(plan)
		if polygon.size() >= 3 and Geom2D.point_in_polygon(xz, polygon):
			return plan
	return null


func get_drafts() -> Array[CommunityPlan]:
	var out: Array[CommunityPlan] = []
	for plan in _drafts:
		if plan != null:
			out.append(plan)
	return out


func get_draft(id: StringName) -> CommunityPlan:
	for plan in _drafts:
		if plan != null and plan.id == id:
			return plan
	return null


func has_community(id: StringName) -> bool:
	return get_community(id) != null


func count() -> int:
	return _plans.size()


# --- writes (commit commands, and the session's keep_draft) ------------------

## Add a committed plan. False for a null plan or an empty id, and for an id that is
## already present (use `replace()` for a revision).
func add(plan: CommunityPlan) -> bool:
	if plan == null or plan.id == &"":
		return false
	if _plans.has(plan.id):
		return false
	_plans[plan.id] = plan
	return true


## Replace an existing plan (a revision). False for a null plan, an empty id or an
## id this registry does not know — a revision never quietly becomes a new plan.
func replace(plan: CommunityPlan) -> bool:
	if plan == null or plan.id == &"":
		return false
	if not _plans.has(plan.id):
		return false
	_plans[plan.id] = plan
	return true


func remove(id: StringName) -> bool:
	if not _plans.has(id):
		return false
	_plans.erase(id)
	return true


## Keep an uncommitted plan as a draft. An empty id is refused (a save load would
## drop that row), and one draft per plan id: a later keep replaces the earlier copy
## instead of accumulating duplicates.
func add_draft(plan: CommunityPlan) -> bool:
	if plan == null or plan.id == &"":
		return false
	plan.is_draft = true
	for index in _drafts.size():
		if _drafts[index] != null and _drafts[index].id == plan.id:
			_drafts[index] = plan
			return true
	_drafts.append(plan)
	return true


func remove_draft(id: StringName) -> bool:
	for index in _drafts.size():
		if _drafts[index] != null and _drafts[index].id == id:
			_drafts.remove_at(index)
			return true
	return false


func clear() -> void:
	_plans.clear()
	_drafts.clear()


# --- persistence (contract §5b) ---------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var plans: Array[Dictionary] = []
	for value in _plans.values():
		var plan := value as CommunityPlan
		if plan != null:
			plans.append(plan.to_save_dict())
	var drafts: Array[Dictionary] = []
	for plan in _drafts:
		if plan != null:
			drafts.append(plan.to_save_dict())
	return {"version": SAVE_VERSION, "plans": plans, "drafts": drafts}


## Replaces both collections. Missing keys clear, unknown keys are skipped and a
## malformed row is dropped, never fatal: one bad plan must not fail a load.
func load_state(state: Dictionary) -> Error:
	_plans.clear()
	_drafts.clear()
	var version := int(state.get("version", SAVE_VERSION))
	if version > SAVE_VERSION:
		push_warning("CommunityRegistry: save version %d is newer than %d; unknown keys skipped." % [version, SAVE_VERSION])
	var plan_rows: Variant = state.get("plans")
	if plan_rows is Array:
		for row in plan_rows as Array:
			if not _is_plan_row(row):
				continue
			var plan := CommunityPlan.from_save_dict(row)
			if plan.id == &"":
				continue
			plan.is_committed = true
			plan.is_draft = false
			_plans[plan.id] = plan
			Ids.observe(plan.id)
	var draft_rows: Variant = state.get("drafts")
	if draft_rows is Array:
		for row in draft_rows as Array:
			if not _is_plan_row(row):
				continue
			var plan := CommunityPlan.from_save_dict(row)
			if plan.id == &"":
				continue
			plan.is_draft = true
			# A hand-edited or double-written save can carry the same draft twice; the
			# later row wins, exactly as a live re-keep does.
			var replaced := false
			for index in _drafts.size():
				if _drafts[index] != null and _drafts[index].id == plan.id:
					_drafts[index] = plan
					replaced = true
					break
			if not replaced:
				_drafts.append(plan)
			Ids.observe(plan.id)
	return OK


## A row worth handing to `CommunityPlan.from_save_dict()`: a dictionary with a
## non-empty id. Garbage rows are dropped silently instead of warning about every
## missing key of an empty dictionary.
static func _is_plan_row(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	var dictionary: Dictionary = row
	return not str(dictionary.get("id", "")).is_empty()
