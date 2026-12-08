extends Node
## Road graph facade — real delegation (P1.2). The graph itself lives in the RoadRoot
## scene; with no root in the tree every query answers the Wave 0 defaults, so
## ParcelManager, the minimap and the HUD keep working with zero roads
## (contract §5, skills/01 §1).
##
## Types are tightened from the stub's Array / Resource to Array[RoadSegment] /
## RoadSegment with no call-site change (CR-002). Save hooks delegate to the network
## so P2.2 does not have to special-case a road graph (§5b).

const SAVE_KEY := &"roads"

var _network: RoadNetwork = null


func _ready() -> void:
	SaveService.register_provider(SAVE_KEY, self)


func _exit_tree() -> void:
	SaveService.unregister_provider(SAVE_KEY)


## Called by RoadRoot in _ready() and cleared in its _exit_tree().
func set_network(network: RoadNetwork) -> void:
	_network = network


func get_network() -> RoadNetwork:
	if _network != null and not is_instance_valid(_network):
		_network = null
	return _network


func is_ready() -> bool:
	return get_network() != null


func get_segments() -> Array[RoadSegment]:
	var network := get_network()
	if network == null:
		return []
	return network.get_segments()


func get_nodes() -> Array[RoadNode]:
	var network := get_network()
	if network == null:
		return []
	return network.get_nodes()


func get_segment(segment_id: StringName) -> RoadSegment:
	var network := get_network()
	if network == null:
		return null
	return network.get_segment(segment_id)


## [{"segment_id": StringName, "a": Vector2, "b": Vector2, "side": int,
##   "half_width": float, "sidewalk_width": float}]
func query_edges_in_rect(rect: Rect2) -> Array[Dictionary]:
	var network := get_network()
	if network == null:
		return []
	return network.query_edges_in_rect(rect)


## {"segment_id": StringName, "distance": float, "point": Vector2, "tangent": Vector2}
func nearest_segment(world_xz: Vector2, max_distance: float = 60.0) -> Dictionary:
	var network := get_network()
	if network == null:
		return {}
	return network.nearest_segment(world_xz, max_distance)


func get_revision() -> int:
	var network := get_network()
	if network == null:
		return 0
	return network.get_revision()


# --- persistence (contract §5b) --------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	var network := get_network()
	if network == null:
		return {}
	return network.save_state()


func load_state(state: Dictionary) -> Error:
	var network := get_network()
	if network == null:
		return ERR_UNAVAILABLE
	return network.load_state(state)
