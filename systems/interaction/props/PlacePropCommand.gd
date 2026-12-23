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
		_post_record_notice("That prop isn't available. Pick a different prop.", 1)
		return false
	var charge := absi(cost_cents)
	if not EconomyManager.can_afford(charge):
		EventBus.insufficient_funds.emit(charge, EconomyManager.get_balance_cents())
		_post_record_notice("Not enough money: this costs %s and you have %s." % _amounts(charge, EconomyManager.get_balance_cents()), 1)
		return false
	if not EconomyManager.deduct(charge, "Place %s" % label):
		return false
	if not field.add_prop(record):
		EconomyManager.credit(charge, "Placement refund")
		_post_record_notice("That prop couldn't be placed here. Pick another spot.", 1)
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


func _post_record_notice(text: String, severity: int) -> void:
	var notice := {"text": text, "severity": severity}
	var value: Variant = record.get("position", null)
	if value is Vector3:
		notice["focus"] = value
	EventBus.notice_posted.emit(notice)


## Whole units, with the cents where only they differ.
static func _amounts(cost: int, have: int) -> Array[String]:
	var out: Array[String] = [_whole_money(cost), _whole_money(have)]
	if out[0] == out[1]:
		out = [EconomyManager.format_cents(cost), EconomyManager.format_cents(have)]
	return out


static func _whole_money(cents: int) -> String:
	var units := absi(cents) / 100
	var text := EconomyManager.format_cents(units * 100)
	if cents < 0 and units > 0:
		text = "-" + text
	return text
