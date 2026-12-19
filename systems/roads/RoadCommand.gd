class_name RoadCommand
extends EditorCommand
## One road gesture: split every crossed segment and build the whole chain. The cost
## is applied in execute() and refunded in undo(); the stack never touches money
## (contract §4). Splitting an existing road is free — only the new centreline is
## charged.
##
## Undo is a snapshot: execute() captures the graph, applies the plan, then captures
## again. A redo re-applies the after-state, so ids and lengths are identical to the
## first run and nothing that references a road id sees it change under undo/redo.

var network: RoadNetwork = null
var plan: Dictionary = {}

var _before: Dictionary = {}
var _after: Dictionary = {}
var _built: bool = false
var _charge_cents: int = 0


func _init(p_network: RoadNetwork = null, p_plan: Dictionary = {}) -> void:
	super._init(&"road_place", 0)
	network = p_network
	plan = p_plan
	_charge_cents = int(plan.get("charge_cents", 0))
	cost_cents = -_charge_cents


func get_charge_cents() -> int:
	return _charge_cents


func execute() -> bool:
	if network == null or not is_instance_valid(network):
		return false
	if not bool(plan.get("ok", false)):
		var refused := {
			"text": RoadTool.player_reason(str(plan.get("reason", ""))),
			"severity": 1,
		}
		if plan.has("end_position") or plan.has("start_position"):
			refused["focus"] = _plan_focus()
		EventBus.notice_posted.emit(refused)
		return false

	if _built:
		network.apply_state(_after)
		_apply_cost()
		return true

	if not EconomyManager.can_afford(_charge_cents):
		var refused := {
			"text": "Not enough money: this costs %s and you have %s." % [
				_whole_money(_charge_cents),
				_whole_money(EconomyManager.get_balance_cents()),
			],
			"severity": 1,
		}
		if plan.has("end_position") or plan.has("start_position"):
			refused["focus"] = _plan_focus()
		EventBus.notice_posted.emit(refused)
		return false

	_before = network.capture_state()
	if not network.apply_plan(plan):
		network.apply_state(_before)
		push_warning("RoadCommand.execute(): apply_plan refused the plan.")
		var refused := {
			"text": "The road changed while this road was being placed. Try again.",
			"severity": 1,
		}
		if plan.has("end_position") or plan.has("start_position"):
			refused["focus"] = _plan_focus()
		EventBus.notice_posted.emit(refused)
		return false
	_after = network.capture_state()
	_built = true
	_apply_cost()
	return true


func undo() -> bool:
	if network == null or not is_instance_valid(network) or _before.is_empty():
		return false
	network.apply_state(_before)
	if _charge_cents > 0:
		EconomyManager.credit(_charge_cents, "Road refund")
	return true


func get_description() -> String:
	var profile: RoadProfile = plan.get("profile")
	var label := profile.display_name if profile != null else "Road"
	return "%s, %.1f m" % [label, float(plan.get("length_m", 0.0))]


func to_dict() -> Dictionary:
	var profile: RoadProfile = plan.get("profile")
	return {
		"kind": "road_place",
		"profile": String(profile.profile_id) if profile != null else "",
		"length_m": float(plan.get("length_m", 0.0)),
		"charge_cents": _charge_cents,
	}


func _apply_cost() -> void:
	if _charge_cents <= 0:
		return
	EconomyManager.deduct(_charge_cents, "Road: %s" % get_description())


func _plan_focus() -> Vector3:
	var value: Variant = plan.get("end_position", plan.get("start_position", Vector3.ZERO))
	return value if value is Vector3 else Vector3.ZERO


static func _whole_money(cents: int) -> String:
	var units := absi(cents) / 100
	var text := EconomyManager.format_cents(units * 100)
	if cents < 0 and units > 0:
		text = "-" + text
	return text
