class_name FenceCommand
extends EditorCommand
## One change to fences: the exact records before and after (BM6.3). A new fence has no
## record before, a removed one none after. As a part of a LinkedEdit (CR-094) it leaves
## money and announcements to that command.

var property_part := false
var field: FenceField = null
var before: Array[Dictionary] = []
var after: Array[Dictionary] = []
var label := ""

var _applied := false


static func create(p_field: FenceField, p_label: String, p_before: Array[Dictionary], p_after: Array[Dictionary],
		charge_cents := 0) -> FenceCommand:
	var out := FenceCommand.new()
	out.field = p_field
	out.label = p_label
	out.before = p_before.duplicate(true)
	out.after = p_after.duplicate(true)
	for record in out.after:
		if (record.get("links", [0]) as Array).is_empty():
			record.erase("links") # as loading has it
	out.cost_cents = -charge_cents
	return out


func _init() -> void:
	super(&"fence", 0)


func execute() -> bool:
	if _applied or not is_instance_valid(field) or (before.is_empty() and after.is_empty()):
		return false
	var charge := -cost_cents
	if not field.matches(before, after):
		_notice("The fence changed meanwhile. Try again.")
		return false
	if not property_part and charge > 0:
		if not EconomyManager.can_afford(charge):
			EventBus.insufficient_funds.emit(charge, EconomyManager.get_balance_cents())
			_notice(money_text(charge))
			return false
		if not EconomyManager.deduct(charge, label):
			return false
	field.replace(before, after, property_part)
	_applied = true
	return true


func undo() -> bool:
	if not _applied or not is_instance_valid(field) or not field.matches(after, before):
		return false
	field.replace(after, before, property_part)
	if not property_part and cost_cents < 0:
		EconomyManager.credit(-cost_cents, "Undo %s" % label.to_lower())
	_applied = false
	return true


func publish_applied() -> void:
	field.announce(before, after)


func publish_reverted() -> void:
	field.announce(after, before)


func get_description() -> String:
	return label


func to_dict() -> Dictionary:
	var ids: Array[String] = []
	for record in before + after:
		if not String(record["id"]) in ids:
			ids.append(String(record["id"]))
	return {"kind": "fence", "fences": ids, "cost_cents": cost_cents}


static func money_text(charge: int) -> String:
	return "Not enough money: this costs %s and you have %s." % [
		EconomyManager.format_cents(charge), EconomyManager.format_cents(EconomyManager.get_balance_cents())]


func _notice(text: String) -> void:
	var notice := {"text": text, "severity": 1}
	var record: Dictionary = after[0] if not after.is_empty() else before[0]
	var points: PackedVector2Array = record["points"]
	notice["focus"] = Vector3(points[0].x, FenceField.ground_at(points[0]), points[0].y)
	EventBus.notice_posted.emit(notice)
