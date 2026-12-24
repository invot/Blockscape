class_name ApplyLotEditCommand
extends EditorCommand
## BC5.1 — one atomic city command for a live-lot edit: new construction, an
## existing shell revision, a relocation, and an optional boundary change.
##
## Staging is clean: prepare() computes the quote and stages the lot plan without
## touching the treasury, the registry, the parcels, the terrain or the history.
## execute() re-quotes against the live city, refuses a stale target, a changed
## price, a new blocking issue, an overlap or a short treasury, and only then
## mutates. Every substep that lands is recorded; a failure anywhere reverts the
## terrain, the registry/display state, the parcel associations and protection and
## the cents, and returns false so CommandStack pushes nothing. Undo reverses the
## same steps exactly once, and redo re-applies the saved transaction after a live
## stale check.
##
## The command never commits a nested command and never opens a group: it holds
## ParcelBoundaryEdit and a caller-supplied road/site plan as plain staging objects
## (CR-056 handoff). Final notifications are published only after the last substep
## succeeded.
##
## Request keys are LiveLotQuote's, plus:
##   boundary ....... {polygon: PackedVector2Array, kind: StringName,
##                     acknowledged: Array[StringName]} — optional lot outline
##   site_plan ...... object with is_stale()/get_quote()/apply()/revert() — optional
##   fault_injection  test seam: &"registry", &"parcel", &"boundary" or &"site"
##                     forces that substep to fail after the treasury and terrain
##                     changed, which is how the rollback path is exercised.
##   primary_id ..... the main building a new garage belongs to (CR-094) — optional
##   staged_quote ... a LiveLotQuote.compute() result to use as it is — optional
##
## As one part of a PropertyTransaction (`property_part`) the command leaves the fit,
## the price, the funds and the announcements to the transaction (BM3.5 interface 2).

const LinkWorld := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const PlatformGrade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
const LotRoster := preload("res://systems/building_editor/build_mode/bm3_1_b/LotRoster.gd")

const EDIT_NEW := &"new"
const EDIT_REVISION := &"revision"
const EDIT_RELOCATE := &"relocate"

const FAULT_REGISTRY := &"registry"
const FAULT_PARCEL := &"parcel"
const FAULT_BOUNDARY := &"boundary"
const FAULT_SITE := &"site"

var kind: StringName = LiveLotQuote.KIND_NEW
var registry: BuildingRegistry = null
var parcels: Object = null
var terrain: Node = null

var request: Dictionary = {}
var quote: Dictionary = {}
var charge_cents := 0

## Set by PropertyTransaction before the first execute().
var property_part := false

var building_id: StringName = &""
var parcel_id: StringName = &""
var from_parcel_id: StringName = &""
var instance: BuildingInstance = null
var boundary_plan: ParcelBoundaryEdit = null
var site_plan: Object = null
var replaced: Array[BuildingInstance] = []

## Test seam. Empty in production; see the class comment.
var fault_injection: StringName = &""

var _blueprint: BuildingBlueprint = null
var _previous_blueprint: BuildingBlueprint = null
var _previous_transform := Transform3D.IDENTITY
var _previous_parcel_id: StringName = &""
## The live edit counters when this command first touched the building and the
## registry. A failed apply restores both exactly; an undo never does (BC6 G1).
var _previous_building_revision := -1
var _registry_revision_before := -1
var _target_transform := Transform3D.IDENTITY
var _target_footprint := PackedVector2Array()
var _target_y := 0.0

var _has_committed := false
var _applied := false
var _deducted := false
var _building_applied := false
var _replaced_detached := false
var _boundary_applied := false
var _boundary_applied_plan: ParcelBoundaryEdit = null
var _site_applied := false
var _grading_token: Variant = null
var _platform_tokens: Array = [] ## the cut under decks and porches, see PlatformGrade.write()
var _plan_grading_cents := 0
var _parcel_before: Dictionary = {}
## Per-lot redo guards: this transaction's own lots only, so a touch on an
## unrelated lot cannot block a valid redo (BC5 review D9).
var _redo_lots: Dictionary = {}
var _redo_building := ""
## True while this command holds an open ParcelManager batch window.
var _parcel_batch := false
## The reason the live boundary re-stage refused, so the player hears it.
var _boundary_refusal := ""


## Stage one transaction. Pure: the quote is computed, the boundary plan is
## prepared and nothing else happens. A malformed request yields a command whose
## quote is not ok, so execute() refuses with the reason.
static func prepare(p_request: Dictionary) -> ApplyLotEditCommand:
	return ApplyLotEditCommand.new(p_request)


func _init(p_request: Dictionary = {}) -> void:
	request = p_request.duplicate(true)
	kind = LiveLotQuote.kind_of(request)
	registry = _resolve_buildings()
	parcels = _resolve_parcels()
	terrain = _resolve_terrain()
	site_plan = request.get("site_plan", null)
	building_id = StringName(str(request.get("building_id", "")))
	parcel_id = StringName(str(request.get("parcel_id", "")))
	from_parcel_id = StringName(str(request.get("from_parcel_id", "")))
	boundary_plan = _stage_boundary()
	var staged: Variant = request.get("staged_quote", null)
	quote = staged if staged is Dictionary else LiveLotQuote.compute(_quote_request())
	_absorb_quote()
	super(&"apply_lot_edit", -charge_cents)


# --- staging ----------------------------------------------------------------


## The quote this staged transaction would charge. A copy, so a HUD cannot edit the
## staged record. Recompute it whenever the draft changes; prepare() a fresh command
## instead of editing this one.
func get_quote() -> Dictionary:
	return quote.duplicate(true)


func get_quote_revision() -> int:
	return int(quote.get("revision", 0))


func is_applied() -> bool:
	return _applied


## The building this transaction creates or changes. For new construction the id
## is assigned at the first execute so a preview never burns an id.
func get_building_id() -> StringName:
	if instance != null:
		return instance.id
	return building_id


func get_lot_id() -> StringName:
	return parcel_id


## True when the proposal is identical to the live lot: same shell, same place,
## no boundary change, nothing to pay. execute() refuses it and history stays clean.
func is_noop() -> bool:
	return bool(quote.get("is_noop", false))


## A one-line refusal for the HUD. Empty when the quote can apply.
func get_reason() -> String:
	return str(quote.get("reason", ""))


# --- command ----------------------------------------------------------------


func execute() -> bool:
	if registry == null:
		push_warning("ApplyLotEditCommand.execute(): no building manager is available.")
		_toast(1, "That tool isn't available in this game.")
		return false
	if _has_committed:
		return _apply_redo()
	return _apply_first()



func undo() -> bool:
	if not _applied:
		return false
	_begin_parcels()
	# The outline first: a refusal here has changed nothing yet.
	var boundary_reverted: ParcelBoundaryEdit = null
	if _boundary_applied and _boundary_applied_plan != null:
		if not _boundary_applied_plan.revert():
			_end_parcels(false)
			push_error("ApplyLotEditCommand.undo(): the lot outline could not be restored.")
			_toast(2, "The lot outline couldn't be restored, so nothing was undone. Try undoing again.")
			return false
		boundary_reverted = _boundary_applied_plan
		_boundary_applied = false
		_boundary_applied_plan = null
	# Then the road plan, before anything else moves: a curb that cannot be removed
	# must leave the building, the pad, the lot and the cents as they are, and the
	# undo entry must stay on the stack (BC5 review D6).
	if not _revert_site_plan():
		if boundary_reverted != null:
			if not boundary_reverted.apply():
				push_error("ApplyLotEditCommand.undo(): the lot outline could not be re-applied.")
			else:
				_boundary_applied = true
				_boundary_applied_plan = boundary_reverted
		_end_parcels(false)
		_toast(2, "The driveway couldn't be removed, so nothing was undone. Try undoing again.")
		return false
	_revert_building()
	if _replaced_detached:
		_restore_replaced()
	_revert_grading()
	_restore_parcel_states(_parcel_before)
	# One announcement per touched lot, after the final state is in place.
	_end_parcels(true)
	_refund()
	if not property_part:
		publish_reverted()
	_applied = false
	_record_redo_guards()
	return true


func get_description() -> String:
	match kind:
		LiveLotQuote.KIND_REVISION:
			return "Revise building on lot"
		LiveLotQuote.KIND_RELOCATE:
			return "Relocate building"
	return "Build on lot"


func to_dict() -> Dictionary:
	return {
		"kind": "apply_lot_edit",
		"edit": String(kind),
		"building": String(get_building_id()),
		"parcel": String(parcel_id),
		"charge_cents": charge_cents,
		"quote_revision": int(quote.get("revision", 0)),
		"footprint": LiveLotQuote.flatten(_target_footprint),
	}


func can_merge_with(_other: EditorCommand) -> bool:
	return false


# --- apply ------------------------------------------------------------------


func _apply_first() -> bool:
	if not _prepare_instance():
		return false
	if kind == LiveLotQuote.KIND_NEW and registry.has(get_building_id()):
		_toast(1, "That building already exists. Try placing it again.")
		return false

	var fresh := quote if property_part else LiveLotQuote.compute(_quote_request())
	if not property_part and not _still_approved(fresh):
		return false
	charge_cents = int(fresh.get("charge_cents", 0))
	cost_cents = -charge_cents
	if not _funds_ok():
		return false

	_store_plan(fresh)
	_parcel_before = _capture_parcel_states()
	if not _apply_body():
		return false
	if not property_part:
		publish_applied()
	_has_committed = true
	_applied = true
	return true


## The city must still be the one this quote was shown for.
func _still_approved(fresh: Dictionary) -> bool:
	if bool(fresh.get("site_stale", false)):
		_toast(1, "The road changed. Check the new price, then apply again.")
		return false
	if bool(fresh.get("stale", false)):
		_toast(1, "The lot or building changed. Check the new price, then apply again.")
		return false
	if not bool(fresh.get("ok", false)):
		_toast(1, _reason_of(fresh, "This lot change can't be done. Change the design or the lot, then try again."))
		return false
	if not bool(fresh.get("can_apply", false)):
		_toast(1, _reason_of(fresh, "This lot change has warnings. Review them, then apply again."))
		return false
	if int(fresh.get("revision", 0)) != int(quote.get("revision", 0)):
		_toast(1, "The price changed. Check the new price, then apply again.")
		return false
	if bool(fresh.get("is_noop", false)):
		_toast(1, "Nothing changed. Edit the building or the lot first.")
		return false
	return true


func _funds_ok() -> bool:
	if property_part or EconomyManager.can_afford(charge_cents):
		return true
	EventBus.insufficient_funds.emit(charge_cents, EconomyManager.get_balance_cents())
	_toast(1, PlaceBuildingCommand.not_enough_money_text(charge_cents, EconomyManager.get_balance_cents()))
	return false


## Redo. The saved transaction is re-applied, never re-priced; the live city must
## still be exactly where our own undo left it.
func _apply_redo() -> bool:
	if _applied:
		return false
	# A road edit after undo must be caught before anything moves, with a message
	# that names the road (BC5 review D7).
	if site_plan != null and site_plan.has_method("is_stale") and bool(site_plan.call("is_stale")):
		_toast(1, "The road changed. Check the new price, then apply again.")
		return false
	if not _redo_guard_ok():
		_toast(1, "The city changed. Check the new price, then apply again.")
		return false
	if not _funds_ok():
		return false
	# Redo starts from the state the undo left: the exact-rollback snapshot must
	# name that state, or a failed redo would also hide the undo's revision bump.
	if instance != null:
		_previous_building_revision = instance.revision
	if not _apply_body():
		return false
	if not property_part:
		publish_applied()
	_applied = true
	return true


func _apply_body() -> bool:
	_deducted = false
	_building_applied = false
	_replaced_detached = false
	_boundary_applied = false
	_site_applied = false
	_grading_token = null
	_platform_tokens = []
	# One snapshot for the whole synchronous window: no other writer can land
	# between here and a rollback, so restoring it cannot hide an external edit.
	_registry_revision_before = registry.get_revision()

	# Every lot write lands inside one batch: a failure announces nothing and bumps
	# no revision, so a failed apply is invisible (BC5 review D4).
	_begin_parcels()
	if charge_cents > 0 and not property_part:
		if not EconomyManager.deduct(charge_cents, _money_reason()):
			_end_parcels(false)
			return false
		_deducted = true
	if not _apply_site_plan():
		_toast(2, _site_refusal())
		_rollback()
		return false
	if not _apply_grading():
		_toast(2, "The terrain couldn't be graded. Try a flatter spot.")
		_rollback()
		return false
	if not _detach_replaced():
		_toast(2, "The buildings in the way couldn't be cleared. Remove them first, then try again.")
		_rollback()
		return false
	if not _apply_building():
		_toast(2, _building_failure())
		_rollback()
		return false
	# The association lands before the outline: the boundary policy reads the lot's
	# own buildings, so a new shell must be one of them, not a neighbour.
	if not _apply_parcel():
		_toast(2, "The lot couldn't take the building. Pick another lot or change the design.")
		_rollback()
		return false
	if not _apply_boundary():
		_toast(2, _boundary_failure())
		_rollback()
		return false
	_end_parcels(true)
	return true


func _rollback() -> void:
	if _boundary_applied and _boundary_applied_plan != null:
		_boundary_applied_plan.revert()
		_boundary_applied = false
		_boundary_applied_plan = null
	if _building_applied:
		# Exact restore: a failed apply must leave the same content and the same
		# counters, or the identical retry with its original stamp would be stale.
		_revert_building(true)
	elif instance != null and kind != LiveLotQuote.KIND_NEW:
		# _store_plan() moved the live record before the first substep failed. The
		# registry still holds the old shell, so put the record back on the old spot.
		instance.transform = _previous_transform
	if _replaced_detached:
		_restore_replaced()
	_revert_grading()
	# A curb that cannot be removed keeps its charge: the city still has the work.
	var site_ok := _revert_site_plan()
	_restore_parcel_states(_parcel_before)
	_restore_registry_revision()
	_end_parcels(false)
	if site_ok:
		_refund()
	else:
		push_error("ApplyLotEditCommand: the site work could not be reversed; the charge stays.")
		_toast(2, "The driveway couldn't be reversed, so the charge stays. Reload your save if this keeps happening.")


func _prepare_instance() -> bool:
	match kind:
		LiveLotQuote.KIND_NEW:
			var value: Variant = request.get("blueprint", null)
			if value is BuildingBlueprint:
				_blueprint = _settled(value)
			if _blueprint == null or _blueprint.floors.is_empty():
				_toast(1, "No design was picked. Pick a design, then try again.")
				return false
			if instance == null:
				instance = BuildingInstance.new()
				instance.blueprint = _blueprint
				instance.blueprint_id = _blueprint.id
				instance.transform = _target_transform
				instance.variation_seed = _seed_for(instance.transform.origin)
				instance.primary_id = StringName(str(request.get("primary_id", "")))
			var id := StringName(str(request.get("building_id", "")))
			if id == &"" and instance.id == &"":
				id = Ids.next(&"bld")
			if id != &"":
				instance.id = id
			if instance.id == &"":
				push_warning("ApplyLotEditCommand: the new building has no id.")
				_toast(2, "The new building couldn't be created. Try again.")
				return false
			building_id = instance.id
		LiveLotQuote.KIND_REVISION:
			instance = registry.get_instance(building_id)
			if instance == null:
				_toast(1, "That building is no longer there. Pick another building.")
				return false
			_previous_blueprint = instance.blueprint
			_previous_transform = instance.transform
			_previous_parcel_id = instance.parcel_id
			_previous_building_revision = instance.revision
			var value: Variant = request.get("blueprint", null)
			if value is BuildingBlueprint:
				_blueprint = _settled(value)
			if _blueprint == null:
				_toast(1, "No design was picked. Pick a design, then try again.")
				return false
		LiveLotQuote.KIND_RELOCATE:
			instance = registry.get_instance(building_id)
			if instance == null:
				_toast(1, "That building is no longer there. Pick another building.")
				return false
			_previous_blueprint = instance.blueprint
			_previous_transform = instance.transform
			_previous_parcel_id = instance.parcel_id
			_previous_building_revision = instance.revision
			_blueprint = instance.blueprint
		_:
			_toast(1, "That change isn't available. Pick another action.")
			return false
	return true


## The design as the quote priced it: with its decks and porches on the ground there.
func _settled(asked: BuildingBlueprint) -> BuildingBlueprint:
	var quoted: Variant = quote.get("settled_blueprint")
	return quoted if quoted is BuildingBlueprint and quoted.id == asked.id else asked


## Copy the quote's live geometry into this command. The target transform and the
## replaced list come from the fresh quote, never from a stale staging value.
func _store_plan(fresh: Dictionary) -> void:
	_target_transform = fresh.get("transform", Transform3D.IDENTITY)
	_target_footprint = fresh.get("footprint", PackedVector2Array())
	_target_y = float(fresh.get("target_y", _target_transform.origin.y))
	_plan_grading_cents = int(fresh.get("grading_cents", 0)) - int(fresh.get("platform_cents", 0))
	var settled: Variant = fresh.get("settled_blueprint")
	if kind != LiveLotQuote.KIND_RELOCATE and _blueprint != null and settled is BuildingBlueprint and settled.id == _blueprint.id:
		_blueprint = settled
		if kind == LiveLotQuote.KIND_NEW and instance != null:
			instance.blueprint = _blueprint
	replaced.clear()
	for entry in fresh.get("replaced", []) as Array:
		if entry is BuildingInstance:
			replaced.append(entry as BuildingInstance)
	if instance != null:
		# The live quote owns the transform for every kind: a resized shell may need
		# the newly levelled base, and a move needs the destination.
		instance.transform = _target_transform


func _apply_site_plan() -> bool:
	if site_plan == null:
		return true
	if fault_injection == FAULT_SITE:
		return false
	# A plan without apply() is a pricing-only object. Refusing it is the fix for a
	# lot committed with no driveway and no curb fee (BC5 review D1).
	if not site_plan.has_method("apply"):
		return false
	if not bool(site_plan.call("apply")):
		return false
	_site_applied = true
	return true


## -> true when there is no site plan, or its revert succeeded. A failed revert
## leaves _site_applied set, so a retry can still remove the work.
func _revert_site_plan() -> bool:
	if not _site_applied or site_plan == null:
		return true
	if not site_plan.has_method("revert"):
		return false
	if not bool(site_plan.call("revert")):
		return false
	_site_applied = false
	return true


func _site_refusal() -> String:
	var fallback := "The driveway couldn't be built. Check the lot and try again."
	if site_plan != null and site_plan.has_method("get_reason"):
		return PlaceBuildingCommand.player_reason(str(site_plan.call("get_reason")), fallback)
	return fallback


func _building_failure() -> String:
	match kind:
		LiveLotQuote.KIND_REVISION:
			return "The building couldn't be changed. Try again."
		LiveLotQuote.KIND_RELOCATE:
			return "The building couldn't be moved. Try again."
	return "The building couldn't be placed. Try again."


func _boundary_failure() -> String:
	var fallback := "The lot outline couldn't be changed. Try another edit."
	if not _boundary_refusal.is_empty():
		return PlaceBuildingCommand.player_reason(_boundary_refusal, fallback)
	var reason := _boundary_reason(boundary_plan)
	return PlaceBuildingCommand.player_reason(reason, fallback)


## The first refusal reason a boundary plan carries: blocking first, then any
## issue. Empty when the plan has none.
func _boundary_reason(plan: ParcelBoundaryEdit) -> String:
	if plan == null:
		return ""
	for issue in plan.blocking:
		var text := str(issue.get("reason", ""))
		if not text.is_empty():
			return text
	for issue in plan.issues:
		var text := str(issue.get("reason", ""))
		if not text.is_empty():
			return text
	return ""


func _apply_grading() -> bool:
	_grading_token = null
	if terrain == null:
		return true
	if not terrain.has_method("apply_grading"):
		return false
	if _target_footprint.size() < 3:
		return true
	_grading_token = terrain.call("apply_grading", _target_footprint, _target_y)
	if _grading_token == null and _plan_grading_cents > 0:
		return false
	if kind != LiveLotQuote.KIND_RELOCATE:
		_cut_for_platforms()
	return true


## The ground of the old platforms comes back, that of the new ones is levelled.
func _cut_for_platforms() -> void:
	_platform_tokens = PlatformGrade.write(terrain, PlatformGrade.record_of(_previous_blueprint),
		PlatformGrade.record_of(_blueprint), _target_footprint)


func _revert_grading() -> void:
	PlatformGrade.unwrite(terrain, _platform_tokens)
	if _grading_token == null:
		return
	if terrain != null and terrain.has_method("undo_grading"):
		terrain.call("undo_grading", _grading_token)
	_grading_token = null


func _detach_replaced() -> bool:
	if fault_injection == FAULT_REGISTRY and not replaced.is_empty():
		return false
	for blocker in replaced:
		if registry.has(blocker.id):
			registry.detach(blocker.id)
	_replaced_detached = true
	return true


func _restore_replaced() -> void:
	for blocker in replaced:
		if not registry.has(blocker.id):
			registry.restore(blocker)
	_replaced_detached = false


func _apply_building() -> bool:
	if fault_injection == FAULT_REGISTRY:
		return false
	match kind:
		LiveLotQuote.KIND_NEW:
			instance.parcel_id = parcel_id
			if not registry.restore(instance):
				return false
			_building_applied = true
		LiveLotQuote.KIND_REVISION:
			if _blueprint == null or not registry.replace_blueprint(building_id, _blueprint, _target_transform):
				return false
			_building_applied = true
		LiveLotQuote.KIND_RELOCATE:
			if not registry.move(building_id, _target_transform):
				return false
			_building_applied = true
			if not _has_committed:
				_blueprint = LinkWorld.moved(instance, quote.get("platform_site", {}))
			_cut_for_platforms()
			if not LinkWorld.rebuild(registry, instance, _blueprint):
				return false
		_:
			return false
	return true


## Undo reverses the steps and keeps the new counters, so a quote stamped before
## the edit stays stale. `exact` is only for a failed apply's rollback, which must
## put the same content and the same counters back in place (BC6 G1).
func _revert_building(exact := false) -> void:
	if not _building_applied or instance == null:
		return
	match kind:
		LiveLotQuote.KIND_NEW:
			registry.detach(instance.id)
			instance.parcel_id = &""
		LiveLotQuote.KIND_REVISION:
			if _previous_blueprint != null:
				registry.replace_blueprint(building_id, _previous_blueprint, _previous_transform)
			instance.parcel_id = _previous_parcel_id
		LiveLotQuote.KIND_RELOCATE:
			registry.move(building_id, _previous_transform)
			LinkWorld.rebuild(registry, instance, _previous_blueprint)
			instance.parcel_id = _previous_parcel_id
	_building_applied = false
	if exact and _previous_building_revision >= 0:
		instance.revision = _previous_building_revision


## Put the registry counter back after the content it counted was restored. A
## registry without the additive API keeps its old monotonic behaviour.
func _restore_registry_revision() -> void:
	if _registry_revision_before < 0 or registry == null:
		return
	registry.restore_revision(_registry_revision_before)


func _apply_boundary() -> bool:
	if boundary_plan == null:
		return true
	if fault_injection == FAULT_BOUNDARY:
		return false
	# Re-stage the same proposal against the live lot: the batch keeps the revision
	# still, but the association changed the lot's own buildings, and the plan's fit
	# must be the one the live lot allows. The plan still owns apply/revert, never a
	# nested commit.
	if parcels == null or not (parcels is ParcelManager):
		return false
	_boundary_refusal = ""
	var staged := ParcelBoundaryEdit.prepare(
		parcels as ParcelManager,
		parcel_id,
		boundary_plan.get_after_polygon(),
		_boundary_options()
	)
	if staged == null or not staged.can_apply():
		_boundary_refusal = _boundary_reason(staged)
		return false
	if not staged.apply():
		_boundary_refusal = _boundary_reason(staged)
		return false
	_boundary_applied_plan = staged
	_boundary_applied = true
	return true


func _boundary_options() -> Dictionary:
	var options := {"kind": ParcelBoundaryEdit.KIND_SET}
	if boundary_plan != null:
		options["kind"] = boundary_plan.kind
	var value: Variant = request.get("boundary", null)
	if value is Dictionary:
		var row: Dictionary = value
		if row.has("acknowledged"):
			options["acknowledged"] = _string_name_array(row.get("acknowledged", []))
	if request.has("rules"):
		options["rules"] = request.get("rules")
	if request.has("road_service"):
		options["road_service"] = request.get("road_service")
	return options


func _apply_parcel() -> bool:
	if fault_injection == FAULT_PARCEL:
		return false
	var target := get_building_id()
	if instance != null and parcel_id != &"":
		instance.parcel_id = parcel_id
	if parcels == null or target == &"":
		return true
	if parcel_id != &"":
		var manager: Object = parcels
		if manager.has_method("assign_building"):
			if not bool(manager.call("assign_building", parcel_id, target, true)):
				return false
		# The shells this proposal demolished leave their lot with their shell.
		# Assign first, so the new protected building keeps the lock, then release
		# each phantom from the lot that named it (BC5.1 fix audit, correctness 1).
		if manager.has_method("release_building"):
			for blocker in replaced:
				if blocker.id == target:
					continue
				var owner_lot := blocker.parcel_id if blocker.parcel_id != &"" else parcel_id
				manager.call("release_building", owner_lot, blocker.id)
	if from_parcel_id != &"" and from_parcel_id != parcel_id:
		var manager: Object = parcels
		if manager.has_method("release_building"):
			manager.call("release_building", from_parcel_id, target)
	return true


func _capture_parcel_states() -> Dictionary:
	var out := {}
	if parcels == null:
		return out
	var lots: Array[StringName] = [parcel_id, from_parcel_id]
	# A replaced shell may belong to another lot; its association changes too, so
	# the rollback must know what to put back.
	for blocker in replaced:
		lots.append(blocker.parcel_id)
	for lot_id in lots:
		if lot_id == &"" or out.has(lot_id):
			continue
		out[lot_id] = _parcel_state(lot_id)
	return out


func _parcel_state(lot_id: StringName) -> Dictionary:
	var manager: Object = parcels
	if manager == null or not manager.has_method("get_parcel"):
		return {}
	var parcel: Variant = manager.call("get_parcel", lot_id)
	if parcel == null or not (parcel is Object):
		return {}
	var object: Object = parcel
	if not object.has_method("get_building_ids"):
		return {}
	var ids: Array[StringName] = []
	var ids_value: Variant = object.call("get_building_ids")
	if ids_value is Array:
		for raw in ids_value as Array:
			ids.append(StringName(str(raw)))
	var protected: Array[StringName] = []
	if object.has_method("get_protected_building_ids"):
		var protected_value: Variant = object.call("get_protected_building_ids")
		if protected_value is Array:
			for raw in protected_value as Array:
				protected.append(StringName(str(raw)))
	var locked := false
	if object.has_method("is_locked"):
		locked = bool(object.call("is_locked"))
	return {"ids": ids, "protected": protected, "locked": locked}


## Put every touched lot back exactly: associations, manual protection and the
## lock flag. The building transform is never touched here (undo restores that).
func _restore_parcel_states(states: Dictionary) -> void:
	if parcels == null or states.is_empty():
		return
	var manager: Object = parcels
	if not manager.has_method("get_parcel"):
		return
	for lot_id in states.keys():
		var parcel: Variant = manager.call("get_parcel", lot_id)
		if parcel == null or not (parcel is Object):
			continue
		var object: Object = parcel
		if not object.has_method("get_building_ids"):
			continue
		var before: Dictionary = states[lot_id]
		var before_ids: Array[StringName] = []
		for raw in before.get("ids", []) as Array:
			before_ids.append(StringName(str(raw)))
		var before_protected: Array[StringName] = []
		for raw in before.get("protected", []) as Array:
			before_protected.append(StringName(str(raw)))
		var current: Array[StringName] = []
		var current_value: Variant = object.call("get_building_ids")
		if current_value is Array:
			for raw in current_value as Array:
				current.append(StringName(str(raw)))
		for id in current:
			if not before_ids.has(id) and manager.has_method("release_building"):
				manager.call("release_building", lot_id, id)
		for id in before_ids:
			if not current.has(id) and manager.has_method("assign_building"):
				manager.call("assign_building", lot_id, id, before_protected.has(id))
		LotRoster.reorder(manager, lot_id, before_ids, before_protected)
		if manager.has_method("set_parcel_locked"):
			manager.call("set_parcel_locked", lot_id, bool(before.get("locked", false)))


func _refund() -> void:
	if not _deducted:
		return
	_deducted = false
	if charge_cents > 0:
		EconomyManager.credit(charge_cents, "Lot edit refund")


## Redo is valid while this transaction's own lots and building are exactly what our
## undo left. Content is compared, not edit counters: undoing and redoing an earlier
## edit of the same lot counts up without changing anything (BM3.5 interface 2).
func _redo_guard_ok() -> bool:
	for raw_id in _redo_lots.keys():
		var lot_id := StringName(str(raw_id))
		if _parcel_digest(lot_id) != str(_redo_lots[lot_id]):
			return false
	if kind != LiveLotQuote.KIND_NEW:
		if not registry.has(building_id) or _building_digest() != _redo_building:
			return false
	elif registry.has(get_building_id()):
		return false
	for blocker in replaced:
		if registry.has(blocker.id):
			return false
	return true


func _record_redo_guards() -> void:
	_redo_lots.clear()
	for lot_id in [parcel_id, from_parcel_id]:
		if lot_id == &"" or _redo_lots.has(lot_id):
			continue
		_redo_lots[lot_id] = _parcel_digest(lot_id)
	_redo_building = _building_digest()


## What a redo needs of the building it changes, as one comparable string.
func _building_digest() -> String:
	var live := registry.get_instance(building_id)
	if live == null or live.blueprint == null:
		return "missing"
	return "%d|%s|%s" % [live.blueprint.get_signature(), var_to_str(live.transform), live.primary_id]


## Every piece of lot state a redo depends on, as one comparable string.
func _parcel_digest(lot_id: StringName) -> String:
	if parcels == null or not parcels.has_method("get_parcel"):
		return "missing"
	var parcel: Variant = parcels.call("get_parcel", lot_id)
	if parcel == null or not (parcel is Object):
		return "missing"
	var object: Object = parcel
	if not object.has_method("get_building_ids"):
		return "missing"
	var parts := PackedStringArray()
	var ids: Variant = object.call("get_building_ids")
	if ids is Array:
		for raw in (ids as Array).duplicate():
			parts.append(String(raw))
	parts.append("|")
	if object.has_method("get_protected_building_ids"):
		var protected_ids: Variant = object.call("get_protected_building_ids")
		if protected_ids is Array:
			for raw in (protected_ids as Array).duplicate():
				parts.append(String(raw))
	parts.append("|")
	var locked := object.has_method("is_locked") and bool(object.call("is_locked"))
	parts.append("1" if locked else "0")
	parts.append("|")
	var zone_value: Variant = object.get("zone")
	parts.append(str(int(zone_value)) if zone_value is int else "-1")
	parts.append("|")
	if object.has_method("get_polygon"):
		var polygon: Variant = object.call("get_polygon")
		if polygon is PackedVector2Array:
			for point in polygon as PackedVector2Array:
				parts.append("%.3f,%.3f" % [point.x, point.y])
	return "\n".join(parts)


func _begin_parcels() -> void:
	_parcel_batch = false
	if parcels != null and parcels.has_method("begin_batch"):
		parcels.call("begin_batch")
		_parcel_batch = true


func _end_parcels(commit: bool) -> void:
	if not _parcel_batch:
		if commit:
			_announce_lot()
		return
	_parcel_batch = false
	parcels.call("end_batch", commit)


## Building notifications only. The lot is announced by the batch commit, after the
## final state, and only once per lot (BC5 review D4/N1).
func publish_applied() -> void:
	match kind:
		LiveLotQuote.KIND_NEW:
			EventBus.building_placed.emit(get_building_id())
	for blocker in replaced:
		EventBus.building_removed.emit(blocker.id)


func publish_reverted() -> void:
	match kind:
		LiveLotQuote.KIND_NEW:
			EventBus.building_removed.emit(get_building_id())
	for blocker in replaced:
		if registry.has(blocker.id):
			EventBus.building_placed.emit(blocker.id)


## The lot manager owns parcel_changed (contract §3), so the command asks it to
## touch the lots it committed instead of emitting the signal itself.
func _announce_lot() -> void:
	if parcels == null:
		return
	var manager: Object = parcels
	if not manager.has_method("touch"):
		return
	if parcel_id != &"":
		manager.call("touch", parcel_id)
	if from_parcel_id != &"" and from_parcel_id != parcel_id:
		manager.call("touch", from_parcel_id)


func _absorb_quote() -> void:
	charge_cents = int(quote.get("charge_cents", 0))
	cost_cents = -charge_cents
	_plan_grading_cents = int(quote.get("grading_cents", 0))
	replaced.clear()
	for entry in quote.get("replaced", []) as Array:
		if entry is BuildingInstance:
			replaced.append(entry as BuildingInstance)
	_target_footprint = quote.get("footprint", PackedVector2Array())
	_target_transform = quote.get("transform", Transform3D.IDENTITY)
	_target_y = float(quote.get("target_y", _target_transform.origin.y))


func _quote_request() -> Dictionary:
	var value := request.duplicate(true)
	value["registry"] = registry
	value["parcels"] = parcels
	value["terrain"] = terrain
	value["building_id"] = building_id
	value["parcel_id"] = parcel_id
	value["kind"] = kind
	if boundary_plan != null:
		value["boundary_plan"] = boundary_plan
	if site_plan != null:
		value["site_plan"] = site_plan
	return value


func _stage_boundary() -> ParcelBoundaryEdit:
	var value: Variant = request.get("boundary", null)
	if not (value is Dictionary):
		return null
	if parcels == null or parcel_id == &"":
		return null
	var manager: Object = parcels
	if not manager.has_method("get_parcel"):
		return null
	var row: Dictionary = value
	var points: Variant = row.get("polygon", null)
	if not (points is PackedVector2Array):
		return null
	var options := {
		"kind": StringName(str(row.get("kind", ParcelBoundaryEdit.KIND_MOVE))),
		"acknowledged": _string_name_array(row.get("acknowledged", [])),
	}
	if row.has("rules"):
		options["rules"] = row.get("rules")
	elif request.has("rules"):
		options["rules"] = request.get("rules")
	if request.has("road_service"):
		options["road_service"] = request.get("road_service")
	return ParcelBoundaryEdit.prepare(manager as ParcelManager, parcel_id, points as PackedVector2Array, options)


func _money_reason() -> String:
	match kind:
		LiveLotQuote.KIND_REVISION:
			return "Revise building"
		LiveLotQuote.KIND_RELOCATE:
			return "Relocate building"
	return "Build on lot"


func _reason_of(value: Dictionary, fallback: String) -> String:
	return PlaceBuildingCommand.player_reason(str(value.get("reason", "")), fallback)


func _toast(severity: int, message: String) -> void:
	var notice := {"text": message, "severity": severity}
	var focus := _focus_point()
	if focus != Vector3.ZERO:
		notice["focus"] = focus
	EventBus.notice_posted.emit(notice)


func _focus_point() -> Vector3:
	if _target_footprint.size() >= 3:
		var sum := Vector2.ZERO
		for point in _target_footprint:
			sum += point
		var center := sum / float(_target_footprint.size())
		return Vector3(center.x, _target_y, center.y)
	if _target_transform.origin != Vector3.ZERO:
		return _target_transform.origin
	if parcels != null and parcel_id != &"" and parcels.has_method("get_parcel"):
		var parcel: Variant = parcels.call("get_parcel", parcel_id)
		if parcel is ZoneParcel:
			var centroid: Vector2 = (parcel as ZoneParcel).get_centroid()
			return Vector3(centroid.x, TerrainService.get_height_at(centroid.x, centroid.y), centroid.y)
	return Vector3.ZERO


func _seed_for(origin: Vector3) -> int:
	return absi(int(origin.x * 1000.0)) * 31 + absi(int(origin.z * 1000.0)) * 17


func _resolve_buildings() -> BuildingRegistry:
	var value: Variant = request.get("registry", null)
	if value is BuildingRegistry:
		return value as BuildingRegistry
	return ServiceLocator.get_service(&"buildings")


func _resolve_parcels() -> Object:
	var value: Variant = request.get("parcels", null)
	if value is Object and is_instance_valid(value):
		return value as Object
	return ServiceLocator.get_service(&"parcels")


func _resolve_terrain() -> Node:
	var value: Variant = request.get("terrain", null)
	if value is Node and is_instance_valid(value):
		return value as Node
	return TerrainService


static func _string_name_array(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not (value is Array):
		return out
	for raw in value as Array:
		var name := StringName(str(raw))
		if name != &"" and not out.has(name):
			out.append(name)
	return out
