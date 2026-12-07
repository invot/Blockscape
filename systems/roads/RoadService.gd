extends Node
## Road graph facade — Wave 0 STUB. Empty graph, no segments, no mesh.
## Lane R replaces the bodies behind these signatures in P1.2.
## Contract: skills/01-architecture-contracts.md §5.
##
## RoadSegment / RoadNode are created by lane R in P1.2. Until then these stubs
## return untyped arrays / Resource so the spine parses on a clean checkout; P1.2
## tightens the element and return types without changing any call site (CR-002).


func is_ready() -> bool:
	return false


func get_segments() -> Array:
	return []


func get_nodes() -> Array:
	return []


func get_segment(_segment_id: StringName) -> Resource:
	return null


## [{"segment_id": StringName, "a": Vector2, "b": Vector2, "side": int}]
func query_edges_in_rect(_rect: Rect2) -> Array[Dictionary]:
	return []


## {"segment_id": StringName, "distance": float, "point": Vector2, "tangent": Vector2}
func nearest_segment(_world_xz: Vector2, _max_distance: float = 60.0) -> Dictionary:
	return {}


func get_revision() -> int:
	return 0
