class_name PlaceUtilityNodeCommand
extends EditorCommand
## Place one utility node (an on-site source or a perimeter tie-in). The capital cost
## is applied inside execute() and reversed inside undo(); the caller never touches
## EconomyManager (contract §4).

const REASON := "Utility source"

var service: UtilityService = null
var node: UtilityNode = null
var label_text: String = "Utility source"
var _paid := false


func _init(p_service: UtilityService = null, p_node: UtilityNode = null, p_cost_cents: int = 0, p_label: String = "") -> void:
	super(&"utility_place", -absi(p_cost_cents))
	service = p_service
	node = p_node
	label_text = p_label if not p_label.is_empty() else (node.get_display_name() if node != null else "Utility node")


func execute() -> bool:
	if service == null or not is_instance_valid(service) or node == null:
		return false
	if service.get_utility_node(node.service, node.id) != null:
		return false
	var price := -cost_cents
	if price > 0:
		if not EconomyManager.deduct(price, _reason()):
			EventBus.toast.emit(1, "Not enough money: this costs %s and you have %s. Raise money, then try again." % [
				EconomyManager.format_cents(price),
				EconomyManager.format_cents(EconomyManager.get_balance_cents()),
			])
			return false
		_paid = true
	if not service.insert_node(node):
		if price > 0:
			EconomyManager.credit(price, "Utility refund")
			_paid = false
		EventBus.toast.emit(2, "This utility can't be placed here. Pick a clear spot inside the district.")
		return false
	return true


func undo() -> bool:
	if service == null or not is_instance_valid(service):
		return false
	# An attached cable is removed with its node (LIFO undo removes the cable first,
	# so this is the source-then-connect replay case, not the normal one).
	service.remove_node(node.service, node.id)
	if _paid:
		EconomyManager.credit(-cost_cents, "Undo utility")
		_paid = false
	return true


func get_description() -> String:
	return "Place %s" % label_text


func to_dict() -> Dictionary:
	return {
		"kind": "utility_place",
		"cost_cents": cost_cents,
		"node": node.to_row() if node != null else {},
	}


func _reason() -> String:
	return REASON
