class_name SplitSegmentCommand
extends EditorCommand
## Split one segment where another road or a tool gesture crosses it. Skills/03 §6
## requires a split to be one undo entry that restores the original two-node segment
## exactly; the snapshot does that, including ids.
##
## Splitting is free (cost_cents stays 0): the new road that caused the split is what
## carries the charge, in its own RoadCommand. A placement does its splits inside
## that command's snapshot, so a two-road junction is still one undo.

var network: RoadNetwork = null
var segment_id: StringName = &""
var at_xz: Vector2 = Vector2.ZERO

var _before: Dictionary = {}
var _after: Dictionary = {}
var _built: bool = false
var _result: Dictionary = {}


func _init(p_network: RoadNetwork = null, p_segment_id: StringName = &"", p_at_xz: Vector2 = Vector2.ZERO) -> void:
	super._init(&"road_split", 0)
	network = p_network
	segment_id = p_segment_id
	at_xz = p_at_xz


func get_result() -> Dictionary:
	return _result


func execute() -> bool:
	if network == null or not is_instance_valid(network):
		return false
	if _built:
		network.apply_state(_after)
		return true
	_before = network.capture_state()
	_result = network.split_segment(segment_id, at_xz)
	if not bool(_result.get("ok", false)):
		EventBus.toast.emit(1, String(_result.get("reason", "Cannot split this road.")))
		return false
	_after = network.capture_state()
	_built = true
	return true


func undo() -> bool:
	if network == null or not is_instance_valid(network) or _before.is_empty():
		return false
	network.apply_state(_before)
	return true


func get_description() -> String:
	return "Split road"
