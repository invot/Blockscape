class_name DemolishBuildingCommand
extends EditorCommand
## Bulldoze one placed building (EventBus.action_requested(&"demolish", instance), sent by the
## Bulldoze tool or an inspector). Undo puts the same instance object back through
## BuildingRegistry.restore(), so its id and every reference to it survive.
##
## Free and refund-free, like road removal. The site grading stays: the flattened pad is a
## terrain edit of its own, and the next building on the lot reuses it.

var registry: BuildingRegistry = null
var instance: BuildingInstance = null

var _removed := false


func _init(p_registry: BuildingRegistry = null, p_instance: BuildingInstance = null) -> void:
	super._init(&"demolish_building", 0)
	registry = p_registry
	instance = p_instance


func execute() -> bool:
	if _removed or registry == null or instance == null:
		return false
	if not registry.has(instance.id):
		EventBus.toast.emit(1, "That building is already gone.")
		return false
	if registry.remove(instance.id) == null:
		return false
	_removed = true
	return true


func undo() -> bool:
	if not _removed or registry == null or instance == null:
		return false
	if not registry.restore(instance):
		return false
	_removed = false
	return true


func get_description() -> String:
	var name := instance.blueprint.name if instance != null and instance.blueprint != null else "building"
	return "Bulldoze %s" % name


func to_dict() -> Dictionary:
	return {"kind": "demolish_building", "instance": String(instance.id) if instance != null else ""}
