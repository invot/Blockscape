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
		EventBus.toast.emit(1, String(plan.get("reason", "Road placement refused.")))
		return false

	if _built:
		network.apply_state(_after)
		_apply_cost()
		return true

	if not EconomyManager.can_afford(_charge_cents):
		EventBus.toast.emit(
			2, "Not enough funds: %s needed." % EconomyManager.format_cents(_charge_cents)
		)
		return false

	_before = network.capture_state()
	if not network.apply_plan(plan):
		network.apply_state(_before)
		EventBus.toast.emit(2, "Road placement failed.")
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
