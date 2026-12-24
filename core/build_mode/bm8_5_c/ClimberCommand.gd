class_name ClimberCommand
extends EditorCommand
## One change to the plants on fences: the exact rows before and after (CR-103). A new plant
## has no row before, a removed one none after.

var store: ClimberStore = null
var before: Array[Dictionary] = []
var after: Array[Dictionary] = []
var label := ""

var _applied := false


static func create(p_store: ClimberStore, p_label: String, p_before: Array[Dictionary], p_after: Array[Dictionary],
		charge_cents: int = 0) -> ClimberCommand:
	var out := ClimberCommand.new()
	out.store = p_store
	out.label = p_label
	out.before = p_before.duplicate(true)
	out.after = p_after.duplicate(true)
	out.cost_cents = -charge_cents
	return out


func _init() -> void:
	super(&"climber", 0)


func execute() -> bool:
	if _applied or not is_instance_valid(store) or (before.is_empty() and after.is_empty()) or not store.matches(before, after):
		return false
	var charge := -cost_cents
	if charge > 0:
		if not EconomyManager.can_afford(charge):
			EventBus.insufficient_funds.emit(charge, EconomyManager.get_balance_cents())
			EventBus.notice_posted.emit({"text": "Not enough money: this costs %s and you have %s." % [
				EconomyManager.format_cents(charge), EconomyManager.format_cents(EconomyManager.get_balance_cents())], "severity": 1})
			return false
		if not EconomyManager.deduct(charge, label):
			return false
	store.replace(before, after)
	_applied = true
	return true


func undo() -> bool:
	if not _applied or not is_instance_valid(store) or not store.matches(after, before):
		return false
	store.replace(after, before)
	if cost_cents < 0:
		EconomyManager.credit(-cost_cents, "Undo %s" % label.to_lower())
	_applied = false
	return true


func get_description() -> String:
	return label


func to_dict() -> Dictionary:
	return {"kind": "climber", "before": before.duplicate(true), "after": after.duplicate(true), "cost_cents": cost_cents}
