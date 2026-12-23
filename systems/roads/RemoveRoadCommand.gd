class_name RemoveRoadCommand
extends EditorCommand
## Bulldoze one road segment (EventBus.action_requested(&"demolish", segment), sent by the
## Bulldoze tool or an inspector). Nodes left with no road are pruned. Undo is a graph
## snapshot, like RoadCommand, so the restored segment keeps its id and its neighbours'.
##
## Demolition is free and refunds nothing: the build charge bought the road, and an undo of
## the build (RoadCommand.undo) is the only path that returns it.

var network: RoadNetwork = null
var segment_id: StringName = &""

var _before: Dictionary = {}
var _after: Dictionary = {}
var _done: bool = false
var _label: String = "Road"
## Part of a LinkedEdit (BM6.5): it tells everybody when all parts stand.
var property_part := false
var _paths_before: Dictionary = {} ## path ids
var _stands := false
var _link_change: Dictionary = {}


func _init(p_network: RoadNetwork = null, p_segment_id: StringName = &"") -> void:
	super._init(&"road_remove", 0)
	network = p_network
	segment_id = p_segment_id
	if network != null:
		var segment := network.get_segment(segment_id)
		if segment != null and segment.profile != null:
			_label = segment.profile.display_name


## What this means for doors, walls and fences, as RoadCommand.get_link_change().
func get_link_change() -> Dictionary:
	if network == null or not is_instance_valid(network):
		return {}
	if _stands:
		return PathContacts.done(network, _link_change, _paths_before)
	_link_change = PathContacts.erased(network, network.get_segment(segment_id))
	return _link_change


func publish_applied() -> void:
	EventBus.road_network_changed.emit()


func publish_reverted() -> void:
	EventBus.road_network_changed.emit()


func execute() -> bool:
	if network == null or not is_instance_valid(network):
		return false
	var loud := network.set_emissions_enabled(network.are_emissions_enabled() and not property_part)
	if property_part and not _done:
		get_link_change()
		_paths_before = PathContacts.path_ids(network)
	_stands = _carry_out()
	network.set_emissions_enabled(loud)
	return _stands


func _carry_out() -> bool:
	if network.get_segment(segment_id) == null:
		EventBus.toast.emit(1, "That road is already gone.")
		return false
	var blocked := RoadClearance.removal_problem(network, network.get_segment(segment_id))
	if not blocked.is_empty():
		EventBus.notice_posted.emit({"text": blocked, "severity": 1})
		return false
	if _done:
		network.apply_state(_after)
		return true
	_before = network.capture_state()
	if not network.remove_segment(segment_id, true):
		network.apply_state(_before)
		return false
	_after = network.capture_state()
	_done = true
	return true


func undo() -> bool:
	if network == null or not is_instance_valid(network) or _before.is_empty():
		return false
	var loud := network.set_emissions_enabled(network.are_emissions_enabled() and not property_part)
	network.apply_state(_before)
	network.set_emissions_enabled(loud)
	_stands = false
	return true


func get_description() -> String:
	return "Bulldoze %s" % _label


func to_dict() -> Dictionary:
	return {"kind": "road_remove", "segment": String(segment_id)}
