class_name PlaceBuildingCommand
extends EditorCommand
## One placement gesture. The command owns the money: execute() deducts the
## recorded total, adds the instance (and removes anything it replaces); undo()
## removes it, restores the replaced buildings and refunds the same recorded
## amount, never a recomputed one (skills/05 §6, contract §4).
##
## Grading is applied and undone through TerrainService's facade when it provides
## the hooks; the quoted total already includes the volume BuildingSitePrep billed
## on the same lattice, and a flat site records no token.

var registry: BuildingRegistry = null
var instance: BuildingInstance = null
var total_cents := 0
var grading_cents := 0
var demolition_cents := 0
var replaced: Array[BuildingInstance] = []
var terrain: Node = null
## The lot this placement targets and the advisories the player acknowledged for
## it (BC5.1). Empty on the legacy path, which then behaves exactly as before.
var lot_id: StringName = &""
var acknowledged: Array[StringName] = []
var lot_gate: Dictionary = {}

var _placed := false
var _grading_token: Variant = null
## True when this command linked the shell to its lot; undo unlinks exactly that.
var _associated := false
var _previous_parcel_id: StringName = &""


func _init(
	p_registry: BuildingRegistry,
	p_instance: BuildingInstance,
	p_placement: Dictionary,
	p_gate: Dictionary = {}
) -> void:
	var cost: Dictionary = p_placement.get("cost", {})
	total_cents = int(cost.get("total_cents", 0))
	grading_cents = int(cost.get("grading_cents", 0))
	demolition_cents = int(cost.get("demolition_cents", 0))
	var blockers: Variant = p_placement.get("replaced", null)
	if blockers is Array:
		for blocker in blockers:
			if blocker is BuildingInstance:
				replaced.append(blocker)
	lot_gate = p_gate.duplicate(true) if p_gate is Dictionary else {}
	lot_id = StringName(str(p_placement.get("parcel_id", lot_gate.get("parcel_id", ""))))
	var acknowledgement: Variant = p_placement.get("acknowledged", lot_gate.get("acknowledged", []))
	if acknowledgement is Array:
		for code in acknowledgement as Array:
			var name := StringName(str(code))
			if name != &"" and not acknowledged.has(name):
				acknowledged.append(name)
	registry = p_registry
	instance = p_instance
	terrain = TerrainService
	super(&"place_building", -total_cents)


func execute() -> bool:
	if _placed or registry == null or instance == null:
		return false
	if registry.has(instance.id):
		return false
	if not instance.is_valid():
		EventBus.toast.emit(2, "That shell is not valid and cannot be placed.")
		return false
	if not _lot_gate_ok():
		return false
	if not EconomyManager.can_afford(total_cents):
		var name := instance.blueprint.name if instance.blueprint != null else "building"
		EventBus.insufficient_funds.emit(total_cents, EconomyManager.get_balance_cents())
		EventBus.toast.emit(1, "Not enough funds for %s: need %s." % [
			name,
			EconomyManager.format_cents(total_cents),
		])
		return false
	if not EconomyManager.deduct(total_cents, "Place %s" % instance.blueprint.name):
		return false

	_apply_grading()
	# A manual placement claims its lot before it is announced, so the association
	# and the building land together (DESIGN.md: the lot is protected).
	if not _apply_association():
		_revert_grading()
		EconomyManager.credit(total_cents, "Placement refund")
		EventBus.toast.emit(1, "That lot could not take the building.")
		return false
	for blocker in replaced:
		registry.remove(blocker.id)
	if not registry.add(instance):
		# Put the world and the treasury back exactly; a refused command leaves no trace.
		_release_association()
		for blocker in replaced:
			registry.restore(blocker)
		_revert_grading()
		EconomyManager.credit(total_cents, "Placement refund")
		return false
	_placed = true
	return true


func undo() -> bool:
	if not _placed:
		return false
	var name := instance.blueprint.name if instance.blueprint != null else "building"
	registry.remove(instance.id)
	_release_association()
	for blocker in replaced:
		registry.restore(blocker)
	_revert_grading()
	EconomyManager.credit(total_cents, "Undo place %s" % name)
	_placed = false
	return true


func get_description() -> String:
	var name := instance.blueprint.name if instance.blueprint != null else "building"
	return "Place %s" % name


func to_dict() -> Dictionary:
	return {
		"kind": "place_building",
		"instance": instance.to_dict() if instance != null else {},
		"total_cents": total_cents,
		"grading_cents": grading_cents,
		"demolition_cents": demolition_cents,
		"parcel_id": String(lot_id),
	}


## The ordinary placement path's lot gate. The quote the player saw must still
## allow the edit, and a live re-check must not find a new blocking issue — a
## manual acknowledgement is honoured, a strict growth caller never supplies one.
## With no lot and no gate this is the pre-Wave-5 placement exactly.
func _lot_gate_ok() -> bool:
	if lot_gate.is_empty() and lot_id == &"":
		return true
	if not lot_gate.is_empty() and not bool(lot_gate.get("can_apply", false)):
		EventBus.toast.emit(1, _gate_reason(lot_gate, "This placement has warnings to acknowledge."))
		return false
	if lot_id == &"" or instance == null or instance.blueprint == null:
		return true
	var placer := BuildingPlacer.new(registry)
	var live := placer.gate_footprint(
		instance.blueprint,
		instance.get_footprint_world(),
		lot_id,
		acknowledged,
		{"ignore_id": instance.id}
	)
	if not bool(live.get("ok", true)):
		EventBus.toast.emit(2, _gate_reason(live, "The lot does not allow this placement."))
		return false
	if not bool(live.get("can_apply", true)):
		EventBus.toast.emit(1, _gate_reason(live, "This placement has warnings to acknowledge."))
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
						return text
	var direct := str(gate.get("reason", ""))
	return direct if not direct.is_empty() else fallback


## Link the new shell to its lot and protect it. No lot and no manager keep the
## pre-Wave-5 behaviour exactly (a service that does not exist yet is not an error).
func _apply_association() -> bool:
	_associated = false
	if instance == null or lot_id == &"":
		return true
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("assign_building"):
		return true
	_previous_parcel_id = instance.parcel_id
	if not bool(parcels.call("assign_building", lot_id, instance.id, true)):
		return false
	instance.parcel_id = lot_id
	_associated = true
	return true


func _release_association() -> void:
	if not _associated or instance == null:
		return
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("release_building"):
		parcels.call("release_building", lot_id, instance.id)
	instance.parcel_id = _previous_parcel_id
	_associated = false


func _apply_grading() -> void:
	_grading_token = null
	if terrain == null or not terrain.has_method("apply_grading") or instance == null:
		return
	_grading_token = terrain.call(
		"apply_grading",
		instance.get_footprint_world(),
		instance.get_base_y()
	)


func _revert_grading() -> void:
	if _grading_token == null or terrain == null:
		return
	if terrain.has_method("undo_grading"):
		terrain.call("undo_grading", _grading_token)
	_grading_token = null
