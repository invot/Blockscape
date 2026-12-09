class_name PlacePropCommand
extends EditorCommand
## One prop placement. The command owns the money: execute() deducts the recorded
## cost and inserts the prop; undo() removes it and refunds the same amount. A
## refused command leaves no trace (contract §4).

var field: PropField = null
var record: Dictionary = {}

var _placed := false


func _init(p_field: PropField = null, p_record: Dictionary = {}, p_cost_cents: int = -1) -> void:
	var entry_id := StringName(p_record.get("entry_id", &""))
	var resolved := p_cost_cents
	if resolved < 0:
		resolved = PropCatalog.cost_cents(entry_id)
	field = p_field
	record = p_record.duplicate(true)
	super(&"place_prop", -resolved)


func execute() -> bool:
	if _placed or field == null or record.is_empty():
		return false
	var label := PropCatalog.display_name(StringName(record.get("entry_id", &"")))
	if label.is_empty():
		EventBus.toast.emit(2, "That prop is not in the catalogue.")
		return false
	var charge := absi(cost_cents)
	if not EconomyManager.can_afford(charge):
		EventBus.insufficient_funds.emit(charge, EconomyManager.get_balance_cents())
		EventBus.toast.emit(1, "Not enough funds for a %s: need %s." % [
			label.to_lower(),
			EconomyManager.format_cents(charge),
		])
		return false
	if not EconomyManager.deduct(charge, "Place %s" % label):
		return false
	if not field.add_prop(record):
		EconomyManager.credit(charge, "Placement refund")
		return false
	_placed = true
	return true


func undo() -> bool:
	if not _placed or field == null:
		return false
	var removed := field.remove_prop(StringName(record.get("id", &"")))
	if removed.is_empty():
		return false
	var label := PropCatalog.display_name(StringName(record.get("entry_id", &"")))
	EconomyManager.credit(absi(cost_cents), "Undo place %s" % label)
	_placed = false
	return true


func get_description() -> String:
	var label := PropCatalog.display_name(StringName(record.get("entry_id", &"")))
	return "Place %s" % (label if not label.is_empty() else "prop")


func to_dict() -> Dictionary:
	return {
		"kind": "place_prop",
		"id": String(record.get("id", &"")),
		"entry_id": String(record.get("entry_id", &"")),
		"cost_cents": cost_cents,
	}
