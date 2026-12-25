class_name JunctionEditCommand
extends EditorCommand
## Wave 6 RB6.1: one junction upgrade is one reversible district transaction.
## Revalidates current road revision, conflicts, stale movements and funds before
## writing; undo and redo restore the whole graph and exact cents.

var network: RoadNetwork = null
var plan: Dictionary = {}

var _charge_cents: int = 0
var _before: Dictionary = {}
var _after: Dictionary = {}
var _built: bool = false
var _result: Dictionary = {}


func _init(p_network: RoadNetwork = null, p_plan: Dictionary = {}) -> void:
	super._init(&"road_junction_edit", 0)
	network = p_network
	plan = p_plan.duplicate(true)
	_charge_cents = maxi(0, int(plan.get("price_cents", plan.get("cost_cents", 0))))
	cost_cents = -_charge_cents


func get_charge_cents() -> int:
	return _charge_cents


func get_result() -> Dictionary:
	return _result.duplicate(true)


func validate() -> String:
	if network == null or not is_instance_valid(network):
		return "The district road network is unavailable."
	return RoadJunctionEdit.validate_plan(network, plan)


func execute() -> bool:
	if network == null or not is_instance_valid(network):
		EventBus.notice_posted.emit({"text": "The district road network is unavailable.", "severity": 1})
		return false
	if not _built:
		var problem := validate()
		if not problem.is_empty():
			EventBus.notice_posted.emit({"text": problem, "severity": 1})
			return false
	if not EconomyManager.can_afford(_charge_cents):
		EventBus.notice_posted.emit({"text": "Not enough money for this junction upgrade.", "severity": 1})
		return false
	if _built:
		var redo_bumps := network.set_emissions_enabled(false)
		network.apply_state(_after)
		network.set_emissions_enabled(redo_bumps)
		if _charge_cents > 0:
			EconomyManager.deduct(_charge_cents, "Road junction upgrade")
		network.notify_network_changed()
		return true
	_before = network.capture_state()
	var previous_bumps := network.set_emissions_enabled(false)
	_result = RoadJunctionEdit.apply_plan(network, plan)
	if not bool(_result.get("ok", false)):
		network.set_emissions_enabled(previous_bumps)
		network.apply_state(_before)
		EventBus.notice_posted.emit({"text": str(_result.get("reason", "Cannot apply this junction upgrade.")), "severity": 1})
		return false
	_after = network.capture_state()
	network.set_emissions_enabled(previous_bumps)
	_built = true
	if _charge_cents > 0:
		EconomyManager.deduct(_charge_cents, "Road junction upgrade")
	network.notify_network_changed()
	return true


func undo() -> bool:
	if network == null or not is_instance_valid(network) or not _built:
		return false
	var previous_bumps := network.set_emissions_enabled(false)
	network.apply_state(_before)
	network.set_emissions_enabled(previous_bumps)
	if _charge_cents > 0:
		EconomyManager.credit(_charge_cents, "Road junction refund")
	network.notify_network_changed()
	return true


func get_description() -> String:
	return "Upgrade junction"


func to_dict() -> Dictionary:
	return {
		"kind": "road_junction_edit", "charge_cents": _charge_cents,
		"node": str(plan.get("node_id", "")), "preset": str(plan.get("preset", "")),
		"state": _after.duplicate(true),
	}
