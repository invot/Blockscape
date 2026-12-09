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

var registry: BuildingRegistry = null
var instance: BuildingInstance = null
var target_transform := Transform3D.IDENTITY
var total_cents := 0
var grading_cents := 0
var demolition_cents := 0
var replaced: Array[BuildingInstance] = []
var terrain: Node = null

## The pre-move transform, captured once in _init so a redo cannot overwrite it with
## the destination.
var _origin := Transform3D.IDENTITY
var _origin_seed := 0
var _moved := false
var _grading_token: Variant = null


func _init(
	p_registry: BuildingRegistry,
	p_instance: BuildingInstance,
	p_placement: Dictionary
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
	if instance != null:
		_origin = instance.transform
		_origin_seed = instance.variation_seed
	terrain = TerrainService
	super(&"relocate_building", -total_cents)


func execute() -> bool:
	if _moved or registry == null or instance == null:
		return false
	if not registry.has(instance.id):
		EventBus.toast.emit(1, "That building is already gone.")
		return false
	if not instance.is_valid():
		EventBus.toast.emit(2, "That shell is not valid and cannot be moved.")
		return false
	var name := _name_of()
	if not EconomyManager.can_afford(total_cents):
		EventBus.insufficient_funds.emit(total_cents, EconomyManager.get_balance_cents())
		EventBus.toast.emit(1, "Not enough funds to relocate %s: need %s." % [
			name,
			EconomyManager.format_cents(total_cents),
		])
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
		EventBus.toast.emit(1, "That spot cannot take the building.")
		return false
	_moved = true
	return true


func undo() -> bool:
	if not _moved:
		return false
	if not registry.move(instance.id, _origin):
		push_error("RelocateBuildingCommand.undo(): %s left the registry." % instance.id)
		return false
	instance.variation_seed = _origin_seed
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
