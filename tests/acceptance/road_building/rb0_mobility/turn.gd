class_name Rb0MobilityFixture
extends RefCounted
## Local copy of the graph setup order in MobilityRoot. No scene or service registration.

const WEST := Vector2(-80, 0)
const NORTH := Vector2(0, -80)

var nodes: Array[RoadNode] = []
var segments: Array[RoadSegment] = []
var walk := SidewalkGraph.new()
var lanes := LaneGraph.new()
var traffic := TrafficSim.new()
var overlay := TrafficOverlayProvider.new()
var service := MobilityService.new()


func _init() -> void:
	var west := _node(&"west", WEST)
	var junction := _node(&"t", Vector2.ZERO)
	var north := _node(&"north", NORTH)
	var east := _node(&"east", Vector2(80, 0))
	var profiles := RoadProfileLibrary.new(false)
	_link(&"approach", west, junction, profiles.get_profile(&"avenue"))
	_link(&"exit", junction, north, profiles.get_profile(&"street"))
	var path := _link(&"diagonal", west, north, profiles.get_profile(&"walkway"))
	path.lot_id = &"corner_lot"
	path.path_id = &"garden_walk"
	_link(&"straight", junction, east, profiles.get_profile(&"street"))
	service.setup(walk, lanes, traffic)
	rebuild()


func rebuild() -> void:
	walk.build(nodes, segments)
	lanes.build(nodes, segments)
	traffic.setup(lanes)
	overlay.setup(traffic, segments)


func disconnect_east() -> void:
	for node in nodes:
		node.remove_segment(&"straight")
	segments.pop_back()
	rebuild()


func pixel(position: Vector2) -> Color:
	var image := overlay.build_image()
	if image == null:
		return Color.TRANSPARENT
	var cell := (position - GridManager.get_bounds().position) / TrafficOverlayProvider.CELL_SIZE_M
	return image.get_pixelv(Vector2i(cell.floor()))


func _node(id: StringName, xz: Vector2) -> RoadNode:
	var node := RoadNode.new()
	node.id = id
	node.position = Vector3(xz.x, 0, xz.y)
	nodes.append(node)
	return node


func _link(id: StringName, a: RoadNode, b: RoadNode, profile: RoadProfile) -> RoadSegment:
	var road := RoadSegment.new()
	road.id = id
	road.start_node_id = a.id
	road.end_node_id = b.id
	road.control_points = PackedVector3Array([a.position, b.position])
	road.profile = profile
	road.speed_limit_kph = 36.0
	a.add_segment(id)
	b.add_segment(id)
	segments.append(road)
	return road
