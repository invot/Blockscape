class_name LinkedEdit
extends PropertyTransaction
## A path edit together with the doors and gates that follow it (CR-100): one price, one
## undo entry, everything or nothing.
##
## The path is the cause and runs first. Then the buildings and the fences are asked what
## changes for them, and each change is one ordinary command that joins as a part
## (CR-094 protocol: it leaves money and announcements to this command). Nobody outside
## hears of the edit before every part stands and the price is taken.
##
## Interface and rules: agent-runs/build-mode/wave-6/BM6.5.interface.md.

## Who answers a path, in this order. Undo runs the other way round.
const SERVICES: Array[StringName] = [&"building_links", &"fence_links"]
const TEXT_CHANGED := "The entrances or gates here changed while you were drawing. Try again."
const TEXT_LINK_FAILED := "The entrances or gates here couldn't be changed, so the path wasn't either. Try again."

var cause: EditorCommand = null

var _blocking: Dictionary = {}
var _spent := false ## failed after the path had run: ids are back, so it must not run again


## The command to commit for a path edit. Returns `p_cause` itself when nothing is linked
## to it. The cause offers get_link_change(): what is planned before execute(), what stands
## after it, {} when it links nothing.
static func wrap(p_cause: EditorCommand) -> EditorCommand:
	if p_cause == null or not p_cause.has_method(&"get_link_change"):
		return p_cause
	var change: Dictionary = p_cause.call(&"get_link_change")
	if change.is_empty():
		return p_cause
	var seen := preview(change)
	if not bool(seen["changed"]) and (seen["blocking"] as Dictionary).is_empty():
		return p_cause
	if not PART_FLAG in p_cause:
		push_error("LinkedEdit: '%s' charges by itself and can't be linked." % p_cause.command_name)
		return p_cause
	var out := LinkedEdit.new()
	out.cause = p_cause
	out.label = p_cause.get_description()
	out.charge_cents = -p_cause.cost_cents + int(seen["charge_cents"])
	out.cost_cents = -out.charge_cents
	out._blocking = seen["blocking"]
	return out


## What a path edit would do to buildings and fences:
## {rows, issues, charge_cents, changed, blocking}. `blocking` is the first issue that
## refuses the edit, or {}. Changes nothing; cheap enough for every new plan of a stroke.
static func preview(change: Dictionary) -> Dictionary:
	var out := {"rows": [], "issues": [], "charge_cents": 0, "changed": false, "blocking": {}}
	if change.is_empty():
		return out
	for key in SERVICES:
		var service: Object = ServiceLocator.get_service(key)
		if service == null or not service.has_method(&"preview_links"):
			continue
		var part: Dictionary = service.call(&"preview_links", change)
		for row: Dictionary in part.get("rows", []):
			out["rows"].append(row)
			if StringName(row.get("change", LinkRules.KEPT)) != LinkRules.KEPT:
				out["changed"] = true
		out["charge_cents"] += int(part.get("charge_cents", 0))
		for issue: Dictionary in part.get("issues", []):
			out["issues"].append(issue)
			if StringName(issue.get("severity", &"")) == LinkRules.BLOCKING and (out["blocking"] as Dictionary).is_empty():
				out["blocking"] = issue
	if int(out["charge_cents"]) != 0:
		out["changed"] = true
	return out


func _init() -> void:
	super()
	command_name = &"linked_edit"


func execute() -> bool:
	if _applied or _spent or cause == null or charge_cents < 0:
		return false
	if not _blocking.is_empty():
		_refuse(_blocking)
		return false
	if not EconomyManager.can_afford(charge_cents):
		EventBus.insufficient_funds.emit(charge_cents, EconomyManager.get_balance_cents())
		_notice(_no_money_text())
		return false
	var first := _parts.is_empty()
	var ok := _first_run() if first else _again()
	if not ok:
		return false
	for part in _parts:
		_publish(part, &"publish_applied")
	_applied = true
	return true


func to_dict() -> Dictionary:
	var out := super()
	out["kind"] = "linked_edit"
	return out


# --- internals ----------------------------------------------------------------


func _first_run() -> bool:
	_open()
	cause.set(PART_FLAG, true)
	if not cause.execute():
		_close(false)
		return false
	_parts.append(cause)
	var reason := _stand_links()
	if reason.is_empty() and _total_cents() != charge_cents:
		reason = TEXT_CHANGED
	if reason.is_empty() and not EconomyManager.deduct(charge_cents, label):
		reason = TEXT_LINK_FAILED
	if reason.is_empty():
		_close(true)
		return true
	_take_back(_parts.size())
	_parts.clear()
	_spent = true
	_close(false)
	if reason != "-":
		_notice(reason)
	return false


## Every link in turn, each staged once the ones before it stand. Returns why it failed,
## "-" when the part has told the player already, "" when all stand.
func _stand_links() -> String:
	var change: Dictionary = cause.call(&"get_link_change")
	for key in SERVICES:
		var service: Object = ServiceLocator.get_service(key)
		if service == null or not service.has_method(&"stage_links"):
			continue
		for part: EditorCommand in service.call(&"stage_links", change):
			if part == null or not PART_FLAG in part or part is PropertyTransaction:
				push_error("LinkedEdit: %s staged a command that can't be a part." % key)
				return TEXT_LINK_FAILED
			part.set(PART_FLAG, true)
			if not part.execute():
				return "-"
			_parts.append(part)
	return ""


## Redo: the same parts with the same ids.
func _again() -> bool:
	_open()
	var standing := 0
	while standing < _parts.size() and _parts[standing].execute():
		standing += 1
	if standing == _parts.size() and EconomyManager.deduct(charge_cents, label):
		_close(true)
		return true
	_take_back(standing)
	_close(false)
	return false


func _take_back(count: int) -> void:
	for index in range(count - 1, -1, -1):
		if not _parts[index].undo():
			push_error("LinkedEdit: '%s' could not roll back." % _parts[index].command_name)


func _total_cents() -> int:
	var total := 0
	for part in _parts:
		total -= part.cost_cents
	return total


func _refuse(issue: Dictionary) -> void:
	var text := "%s %s" % [str(issue.get("text", TEXT_REFUSED)), str(issue.get("remedy", ""))]
	var notice := {"text": text.strip_edges(), "severity": 1}
	if issue.get("focus") is Vector3:
		notice["focus"] = issue["focus"]
	EventBus.notice_posted.emit(notice)


func _no_money_text() -> String:
	return "Not enough money: this costs %s and you have %s." % [
		EconomyManager.format_cents(charge_cents),
		EconomyManager.format_cents(EconomyManager.get_balance_cents()),
	]
