class_name RelocateBuildingCommand
extends EditorCommand
## Move one placed building to a new site as ONE undo entry (the inspector's
## "Relocate" action, B2). The shell is already owned, so only the destination is
## charged: the new site's grading plus any demolition surcharge, exactly what a
## new placement would charge for them. Nothing is refunded for the old site.
##
## The same instance object moves, so its id, blueprint and every reference to it
## survive. Undo retransforms it back, restores anything it replaced and refunds the
## recorded total, never a recomputed one (contract §4).
##
## One building only. A house with a garage moves through BuildingProperty.command().

const LinkWorld := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const PlatformGrade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")

var registry: BuildingRegistry = null
var instance: BuildingInstance = null
var target_transform := Transform3D.IDENTITY
var total_cents := 0
var grading_cents := 0
var demolition_cents := 0
var replaced: Array[BuildingInstance] = []
var terrain: Node = null
## The destination lot and the advisories the player acknowledged for it (BC5.1).
## Empty on the legacy path, which then behaves exactly as before.
var lot_id: StringName = &""
var from_parcel_id: StringName = &""
var acknowledged: Array[StringName] = []
var lot_gate: Dictionary = {}

## The pre-move transform, captured once in _init so a redo cannot overwrite it with
## the destination.
var _origin := Transform3D.IDENTITY
var _origin_seed := 0
## The shell as it was, and as it is at the new place: doors of old paths stay behind.
var _origin_blueprint: BuildingBlueprint = null
var _moved_blueprint: BuildingBlueprint = null
## Whether the shell was protected on the lot it leaves. Undo must not grant a
## lock the player never had.
var _origin_protected := true
var _moved := false
var _grading_token: Variant = null
var _platform_tokens: Array = [] ## the cut under decks and porches


func _init(
	p_registry: BuildingRegistry,
	p_instance: BuildingInstance,
	p_placement: Dictionary,
	p_gate: Dictionary = {}
) -> void:
	var cost: Dictionary = p_placement.get("cost", {})
	grading_cents = int(cost.get("grading_cents", 0))
	demolition_cents = int(cost.get("demolition_cents", 0))
	# The shell is not bought again: a move never charges base_cents.
	total_cents = grading_cents + demolition_cents
	var blockers: Variant = p_placement.get("replaced", null)
	if blockers is Array:
		for blocker in blockers:
			if blocker is BuildingInstance:
				var other := blocker as BuildingInstance
				if p_instance == null or other.id != p_instance.id:
					replaced.append(other)
	registry = p_registry
	instance = p_instance
	target_transform = p_placement.get("transform", Transform3D.IDENTITY)
	lot_gate = p_gate.duplicate(true) if p_gate is Dictionary else {}
	lot_id = StringName(str(p_placement.get("parcel_id", lot_gate.get("parcel_id", ""))))
	from_parcel_id = StringName(str(p_placement.get("from_parcel_id", "")))
	var acknowledgement: Variant = p_placement.get("acknowledged", lot_gate.get("acknowledged", []))
	if acknowledgement is Array:
		for code in acknowledgement as Array:
			var name := StringName(str(code))
			if name != &"" and not acknowledged.has(name):
				acknowledged.append(name)
	if instance != null:
		_origin = instance.transform
		_origin_seed = instance.variation_seed
		if from_parcel_id == &"":
			from_parcel_id = instance.parcel_id
		_origin_protected = _is_protected_on(from_parcel_id, instance.id)
	terrain = TerrainService
	super(&"relocate_building", -total_cents)


func execute() -> bool:
	if _moved or registry == null or instance == null:
		return false
	if not registry.has(instance.id):
		EventBus.notice_posted.emit({
			"text": "That building is no longer there. Pick another building.",
			"severity": 1,
			"focus": instance.transform.origin,
		})
		return false
	if not registry.get_accessories(instance.id).is_empty():
		EventBus.notice_posted.emit({
			"text": "This building moves together with its garage. Use Relocate on the lot.",
			"severity": 1,
			"focus": instance.transform.origin,
		})
		return false
	if not instance.is_valid():
		var invalid := {"text": "This design can't be moved. Fix its walls in the Studio, then try again.", "severity": 1}
		invalid["focus"] = instance.transform.origin
		EventBus.notice_posted.emit(invalid)
		return false
	if not _lot_gate_ok():
		return false
	var name := _name_of()
	if not EconomyManager.can_afford(total_cents):
		EventBus.insufficient_funds.emit(total_cents, EconomyManager.get_balance_cents())
		EventBus.notice_posted.emit({
			"text": PlaceBuildingCommand.not_enough_money_text(total_cents, EconomyManager.get_balance_cents()),
			"severity": 1,
			"focus": target_transform.origin,
		})
		return false
	if not EconomyManager.deduct(total_cents, "Relocate %s" % name):
		return false

	_apply_grading()
	for blocker in replaced:
		registry.remove(blocker.id)
	if not registry.move(instance.id, target_transform):
		# Put the world and the treasury back exactly; a refused command leaves no trace.
		for blocker in replaced:
			registry.restore(blocker)
		_revert_grading()
		EconomyManager.credit(total_cents, "Relocation refund")
		EventBus.notice_posted.emit({
			"text": "This spot can't hold the building. Pick another spot.",
			"severity": 1,
			"focus": target_transform.origin,
		})
		return false
	if _moved_blueprint == null:
		_origin_blueprint = instance.blueprint
		_moved_blueprint = LinkWorld.moved(instance, {"terrain": terrain, "standing": _origin_blueprint, "moved": true,
			"ignore": [instance.id], "lot": BuildingPlacer.new(registry).lot_outline(lot_id)})
	_platform_tokens = PlatformGrade.write(terrain, PlatformGrade.record_of(_origin_blueprint), PlatformGrade.record_of(_moved_blueprint), _target_footprint())
	LinkWorld.rebuild(registry, instance, _moved_blueprint)
	_move_association(true)
	_moved = true
	return true


func undo() -> bool:
	if not _moved:
		return false
	if not registry.move(instance.id, _origin):
		push_error("RelocateBuildingCommand.undo(): %s left the registry." % instance.id)
		return false
	LinkWorld.rebuild(registry, instance, _origin_blueprint)
	instance.variation_seed = _origin_seed
	_move_association(false)
	for blocker in replaced:
		registry.restore(blocker)
	_revert_grading()
	EconomyManager.credit(total_cents, "Undo relocate %s" % _name_of())
	_moved = false
	return true


func get_description() -> String:
	return "Relocate %s" % _name_of()


func to_dict() -> Dictionary:
	var basis := target_transform.basis
	var origin := target_transform.origin
	return {
		"kind": "relocate_building",
		"id": String(instance.id) if instance != null else "",
		"transform": [
			basis.x.x, basis.x.y, basis.x.z,
			basis.y.x, basis.y.y, basis.y.z,
			basis.z.x, basis.z.y, basis.z.z,
			origin.x, origin.y, origin.z,
		],
		"total_cents": total_cents,
		"grading_cents": grading_cents,
		"demolition_cents": demolition_cents,
	}


func _name_of() -> String:
	if instance != null and instance.blueprint != null:
		return instance.blueprint.name
	return "building"


## The lot association follows the shell. A manual move assigns the destination lot
## (protected) and releases the old one; undo reverses both. The manager's own rule
## keeps the lock while another protected manual building remains.
func _move_association(forward: bool) -> void:
	if instance == null:
		return
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null:
		return
	if forward:
		if lot_id != &"" and parcels.has_method("assign_building"):
			parcels.call("assign_building", lot_id, instance.id, true)
		if from_parcel_id != &"" and from_parcel_id != lot_id and parcels.has_method("release_building"):
			parcels.call("release_building", from_parcel_id, instance.id)
		instance.parcel_id = lot_id
	else:
		if lot_id != &"" and lot_id != from_parcel_id and parcels.has_method("release_building"):
			parcels.call("release_building", lot_id, instance.id)
		if from_parcel_id != &"" and parcels.has_method("assign_building"):
			parcels.call("assign_building", from_parcel_id, instance.id, _origin_protected)
		instance.parcel_id = from_parcel_id


## Read the origin lot's protection for this shell before the move. A missing lot
## or manager is "protected", which is the old behaviour.
func _is_protected_on(lot_id: StringName, building_id: StringName) -> bool:
	if lot_id == &"":
		return true
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcel"):
		return true
	var parcel: Variant = parcels.call("get_parcel", lot_id)
	if parcel == null or not (parcel is Object):
		return true
	var object: Object = parcel
	if not object.has_method("get_protected_building_ids"):
		return true
	var ids: Variant = object.call("get_protected_building_ids")
	return ids is Array and (ids as Array).has(building_id)


## The ordinary relocation path's lot gate: the staged gate must allow the move and
## a live re-check must not find a new blocking issue. No lot and no gate keeps the
## pre-Wave-5 behaviour exactly.
func _lot_gate_ok() -> bool:
	var manager := ServiceLocator.get_service(&"parcels") as ParcelManager
	if manager != null and manager.enforce_communities and lot_id == &"":
		EventBus.toast.emit(1, "Choose a vacant lot inside a community.")
		return false
	if lot_gate.is_empty() and lot_id == &"":
		return true
	if not lot_gate.is_empty() and not bool(lot_gate.get("can_apply", false)):
		_post_move_notice(_gate_reason(lot_gate, "This move has warnings. Review them, then confirm the move."), 1)
		return false
	if lot_id == &"" or instance == null or instance.blueprint == null:
		return true
	var placer := BuildingPlacer.new(registry)
	var proposal := BuildingInstance.new()
	proposal.blueprint = instance.blueprint
	proposal.transform = target_transform
	var live := placer.gate_footprint(
		instance.blueprint,
		proposal.get_footprint_world(),
		lot_id,
		acknowledged,
		{"ignore_id": instance.id, "stands_at": target_transform}
	)
	if not bool(live.get("ok", true)):
		_post_move_notice(_gate_reason(live, "This lot can't take the building. Pick another lot or change the design."), 1)
		return false
	if not bool(live.get("can_apply", true)):
		_post_move_notice(_gate_reason(live, "This move has warnings. Review them, then confirm the move."), 1)
		return false
	return true


static func _gate_reason(gate: Dictionary, fallback: String) -> String:
	for key in ["blocking", "unacknowledged", "issues"]:
		var rows: Variant = gate.get(key, null)
		if rows is Array:
			for raw in rows as Array:
				if raw is Dictionary:
					var text := str((raw as Dictionary).get("reason", ""))
					if not text.is_empty():
						return PlaceBuildingCommand.player_reason(text, fallback)
	var direct := str(gate.get("reason", ""))
	return PlaceBuildingCommand.player_reason(direct, fallback)


func _post_move_notice(text: String, severity: int) -> void:
	EventBus.notice_posted.emit({
		"text": text,
		"severity": severity,
		"focus": target_transform.origin,
	})


func _apply_grading() -> void:
	_grading_token = null
	if terrain == null or not terrain.has_method("apply_grading") or instance == null:
		return
	_grading_token = terrain.call(
		"apply_grading",
		_target_footprint(),
		target_transform.origin.y
	)


## The pad belongs where the building goes, not where it still stands.
func _target_footprint() -> PackedVector2Array:
	return LiveLotQuote.world_footprint(instance.blueprint, target_transform)


func _revert_grading() -> void:
	PlatformGrade.unwrite(terrain, _platform_tokens)
	if _grading_token == null or terrain == null:
		return
	if terrain.has_method("undo_grading"):
		terrain.call("undo_grading", _grading_token)
	_grading_token = null
