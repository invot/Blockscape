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

var _placed := false
var _grading_token: Variant = null


func _init(
	p_registry: BuildingRegistry,
	p_instance: BuildingInstance,
	p_placement: Dictionary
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
	for blocker in replaced:
		registry.remove(blocker.id)
	if not registry.add(instance):
		# Put the world and the treasury back exactly; a refused command leaves no trace.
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
	}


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
