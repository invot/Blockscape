class_name CommunityCommitCommand
extends EditorCommand
## CP4.1 - the one command a community commit creates (DESIGN.md §8; skills/12 §2.4).
##
## One `CommandStack` entry, one charge, one refund. `execute()` re-checks the revisions
## the quote was prepared against; when the world moved it re-prepares through the
## session's callable, and refuses - with a toast, so the HUD asks again - when the new
## quote or the new issue set differs. Only then does it check the treasury and let the
## transaction write. `undo()` reverses exactly what `execute()` wrote; `redo()` goes
## through `execute()` again, which re-applies the stored after-states instead of
## re-deriving them, so segment, node and parcel ids are identical.
##
## The command never commits another command (contract §4.4): the transaction writes
## roads, parcels, registry and treasury, and the stack owns the undo entry.

const COMMAND_NAME := &"community_commit"
const REFUSAL_STALE := "The plan or the world changed. Review the new quote and confirm again."
const REFUSAL_FUNDS := "Not enough funds: %s is needed."

## The plan being committed. Kept as the session's object so ids stored here are the
## ones the planner shows afterwards.
var plan: CommunityPlan = null
## A `CommunityTransaction.prepare()` result for this plan.
var prepared: Dictionary = {}
## `func() -> Dictionary`, the session's prepare seam. Called only when the world moved.
var prepare_callable: Callable = Callable()
var registry: CommunityRegistry = null

var _transaction := CommunityTransaction.new()
var _refusal: String = ""
## True once this command has written the community. A redo (the stack re-runs
## execute()) must re-apply the stored states, not re-quote and re-write fresh ones.
var _has_committed := false


func _init() -> void:
	super(COMMAND_NAME, 0)


## skills/01 §4: re-check, re-prepare, affordability, apply. Returns false on refusal
## after emitting `EventBus.toast`; a refused command is never pushed.
func execute() -> bool:
	_refusal = ""
	if _has_committed:
		return _redo()
	if plan == null:
		return _refuse("There is no plan to commit.")
	var current := CommunityTransaction.current_revisions()
	var fresh := prepared
	if _world_changed(current):
		if not prepare_callable.is_valid():
			return _refuse(REFUSAL_STALE)
		var again: Variant = prepare_callable.call()
		if not (again is Dictionary) or (again as Dictionary).is_empty():
			return _refuse(REFUSAL_STALE)
		fresh = again as Dictionary
		if not bool(fresh.get("ok", false)):
			return _refuse(str(fresh.get("reason", "The plan can no longer be committed.")))
		if not _same_quote_and_issues(fresh):
			# The HUD re-reads the snapshot and opens the confirm again with the new
			# total; nothing has been written yet.
			prepared = fresh
			return _refuse(REFUSAL_STALE)
	if fresh.is_empty() or not bool(fresh.get("ok", false)):
		return _refuse(str(fresh.get("reason", "There is nothing to commit.")))
	prepared = fresh
	var committed_plan: CommunityPlan = prepared.get("plan") as CommunityPlan
	if committed_plan != null:
		plan = committed_plan
	var total := _quote_total(prepared)
	cost_cents = -total
	if not EconomyManager.can_afford(total):
		return _refuse(REFUSAL_FUNDS % _money(total))
	var result := _transaction.apply(prepared, registry)
	if not bool(result.get("ok", false)):
		return _refuse(str(result.get("reason", "The community could not be built.")))
	_has_committed = true
	return true


## Exactly what `execute()` wrote, in reverse: treasury, registry, parcels, roads.
func undo() -> bool:
	if not _transaction.revert():
		EventBus.toast.emit(1, "The community cannot be undone here; the world changed.")
		return false
	cost_cents = 0
	return true


func get_description() -> String:
	var name := plan.name if plan != null else ""
	return "Community built: %s" % name


## Plain data only (contract §4.7): ids, cents and the plan's own save dictionary. The
## parcel ids come from the transaction, because `prepare()` stages id-free rows and the
## ids exist only once `execute()` has written the community.
func to_dict() -> Dictionary:
	var ids: Array = []
	for id in _transaction.parcel_ids():
		ids.append(String(id))
	return {
		"command": String(COMMAND_NAME),
		"name": get_description(),
		"plan_id": String(plan.id) if plan != null else "",
		"quote_cents": _quote_total(prepared),
		"quote_revision": int(_quote_of(prepared).get("revision", 0)),
		"parcel_ids": ids,
		"plan": plan.to_save_dict() if plan != null else {},
	}


func get_last_refusal() -> String:
	return _refusal


# --- internals --------------------------------------------------------------

func _redo() -> bool:
	var total := _transaction.charged_cents()
	if total > 0 and not EconomyManager.can_afford(total):
		return _refuse(REFUSAL_FUNDS % _money(total))
	if not _transaction.reapply():
		return _refuse(REFUSAL_STALE)
	cost_cents = -total
	return true


func _world_changed(current: Dictionary) -> bool:
	var quoted: Variant = prepared.get("revisions", {})
	if not (quoted is Dictionary):
		return true
	for key in (quoted as Dictionary).keys():
		if int(current.get(key, -1)) != int((quoted as Dictionary)[key]):
			return true
	return false


## The quote total and the issue signature are what the player actually confirmed.
func _same_quote_and_issues(fresh: Dictionary) -> bool:
	if _quote_total(fresh) != _quote_total(prepared):
		return false
	var before := ValidationGates.signature(prepared.get("issues", []))
	var after := ValidationGates.signature(fresh.get("issues", []))
	return before == after


func _quote_of(source: Dictionary) -> Dictionary:
	var quote: Variant = source.get("quote", {})
	return quote if quote is Dictionary else {}


func _quote_total(source: Dictionary) -> int:
	return maxi(int(_quote_of(source).get("total_cents", 0)), 0)


func _money(cents: int) -> String:
	return "$%d.%02d" % [absi(cents) / 100, absi(cents) % 100]


func _refuse(reason: String) -> bool:
	_refusal = reason
	EventBus.toast.emit(1, "Community not built: %s" % reason)
	return false
