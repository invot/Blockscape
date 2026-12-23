class_name PropertyTransaction
extends EditorCommand
## One Apply for a property of several buildings: a house and its garage are built,
## changed, moved or demolished together, or not at all (CR-094).
##
## The transaction owns the price, the funds, the announcements and the undo entry.
## Its parts are ordinary commands that own the geometry of one building each. They are
## staged one by one, because a garage can only be placed once its house stands. The
## price is taken once, after the last part, so a failure never reaches the ledger.
##
## A part that costs something declares `var property_part := false`. Set to true, it
## leaves money, price checks and EventBus.building_* to the transaction and offers
## publish_applied() and publish_reverted() instead.

const PART_FLAG := &"property_part"
const TEXT_REFUSED := "This can't be built as it is. Change the design or the lot, then try again."
const TEXT_PRICE := "The price changed. Check the new price, then apply again."
const TEXT_FAILED := "The property couldn't be changed. Nothing was built. Try again."

var label := ""
var charge_cents := 0

var _approved: Dictionary = {}
var _requote := Callable()
var _stages: Array[Callable] = []
var _parts: Array[EditorCommand] = []
var _applied := false

var _registry_revision := -1
var _building_revisions: Dictionary = {} ## building -> its edit counter
var _id_counters: Dictionary = {}


## `approved` is the {charge_cents, revision} the player saw. `requote` returns the same
## keys plus can_apply and reason for the city as it is now; an invalid Callable skips
## that check. Each stage is func(parts: Array[EditorCommand]) -> EditorCommand and
## receives the parts that already stand, primary first.
static func create(
	p_label: String,
	approved: Dictionary,
	requote: Callable,
	stages: Array[Callable]
) -> PropertyTransaction:
	var out := PropertyTransaction.new()
	out.label = p_label
	out.charge_cents = int(approved.get("charge_cents", 0))
	out.cost_cents = -out.charge_cents
	out._approved = approved.duplicate()
	out._requote = requote
	out._stages = stages.duplicate()
	return out


func _init() -> void:
	super(&"property", 0)


func is_applied() -> bool:
	return _applied


## The commands of the parts, primary first. Empty until the first successful apply.
func get_parts() -> Array[EditorCommand]:
	return _parts.duplicate()


func execute() -> bool:
	if _applied or _stages.is_empty() or charge_cents < 0:
		return false
	var first := _parts.is_empty()
	if first and not _still_approved():
		return false
	if not EconomyManager.can_afford(charge_cents):
		EventBus.insufficient_funds.emit(charge_cents, EconomyManager.get_balance_cents())
		_notice("Not enough money: this costs %s and you have %s." % [
			EconomyManager.format_cents(charge_cents),
			EconomyManager.format_cents(EconomyManager.get_balance_cents()),
		])
		return false

	_open()
	var standing := 0
	for index in _stages.size():
		if first:
			var part := _stage(index)
			if part == null:
				_notice(TEXT_FAILED)
				break
			_parts.append(part)
		if not _parts[index].execute():
			break
		standing += 1
	if standing < _stages.size() or not EconomyManager.deduct(charge_cents, label):
		for index in range(standing - 1, -1, -1):
			if not _parts[index].undo():
				push_error("PropertyTransaction: part %d could not roll back." % index)
		if first:
			_parts.clear()
		_close(false)
		return false
	_close(true)
	for part in _parts:
		_publish(part, &"publish_applied")
	_applied = true
	return true


## All parts come back or none: when one refuses, the parts already reversed are
## applied again and the undo entry stays valid.
func undo() -> bool:
	if not _applied:
		return false
	_open()
	for index in range(_parts.size() - 1, -1, -1):
		if _parts[index].undo():
			continue
		for back in range(index + 1, _parts.size()):
			if not _parts[back].execute():
				push_error("PropertyTransaction: part %d could not be put back." % back)
		_close(false)
		return false
	_close(true)
	EconomyManager.credit(charge_cents, "Undo %s" % label)
	for index in range(_parts.size() - 1, -1, -1):
		_publish(_parts[index], &"publish_reverted")
	_applied = false
	return true


func get_description() -> String:
	return label


func to_dict() -> Dictionary:
	var rows: Array = []
	for part in _parts:
		rows.append(part.to_dict())
	return {"kind": "property", "label": label, "charge_cents": charge_cents, "parts": rows}


## The price and the fit the player accepted must still hold, for the whole property
## at once and before anything moves.
func _still_approved() -> bool:
	if not _requote.is_valid():
		return true
	var fresh: Dictionary = _requote.call()
	if not bool(fresh.get("can_apply", false)):
		var reason := str(fresh.get("reason", ""))
		_notice(reason if not reason.is_empty() else TEXT_REFUSED)
		return false
	if (
		int(fresh.get("charge_cents", 0)) != charge_cents
		or int(fresh.get("revision", 0)) != int(_approved.get("revision", 0))
	):
		_notice(TEXT_PRICE)
		return false
	return true


func _stage(index: int) -> EditorCommand:
	var part := _stages[index].call(_parts.duplicate()) as EditorCommand
	if part == null:
		return null
	if PART_FLAG in part:
		part.set(PART_FLAG, true)
	elif part.cost_cents != 0:
		push_error("PropertyTransaction: '%s' charges by itself and can't be a part." % part.command_name)
		return null
	return part


func _publish(part: EditorCommand, method: StringName) -> void:
	if part.has_method(method):
		part.call(method)


## Between _open() and _close() the city changes silently. A failed run also puts the
## edit counters and the id counters back, so the same quote can be applied again.
func _open() -> void:
	_id_counters = Ids.snapshot()
	_registry_revision = -1
	_building_revisions.clear()
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method(&"restore_revision"):
		_registry_revision = int(buildings.call(&"get_revision"))
		for building: Resource in buildings.call(&"get_all"):
			_building_revisions[building] = int(building.get(&"revision"))
	var lots: Object = ServiceLocator.get_service(&"parcels")
	if lots != null and lots.has_method(&"begin_batch"):
		lots.call(&"begin_batch")


func _close(committed: bool) -> void:
	if not committed:
		Ids.restore(_id_counters)
		var buildings: Object = ServiceLocator.get_service(&"buildings")
		if buildings != null and _registry_revision >= 0:
			for building: Resource in _building_revisions:
				building.set(&"revision", _building_revisions[building])
			buildings.call(&"restore_revision", _registry_revision)
	_building_revisions.clear()
	var lots: Object = ServiceLocator.get_service(&"parcels")
	if lots != null and lots.has_method(&"end_batch"):
		lots.call(&"end_batch", committed)


func _notice(text: String) -> void:
	EventBus.notice_posted.emit({"text": text, "severity": 1})
