class_name RoadNode
extends Resource
## A junction or end point. A segment owns exactly two nodes; a node with three or
## more incident segments is a junction. skills/03-roads-geometry.md §1.
##
## Position is world space (1 unit = 1 m, +Y up). `elevation` is a view on position.y
## because 0.1 has no separate vertical profile.

var id: StringName = &""
var position: Vector3 = Vector3.ZERO
var segment_ids: Array[StringName] = []
## Turning head at a dead end: the radius of its whole right of way, sidewalk included.
## 0 is a plain road end. Ignored while more than one road meets here.
var turnaround_m: float = 0.0
## Wave 6: authored junction record (preset, priority, manual turns, phases,
## crossings, stop line, ring). Empty means the automatic crossing.
var junction: Dictionary = {}

var elevation: float:
	get:
		return position.y
	set(value):
		position.y = value


func get_position_2d() -> Vector2:
	return Vector2(position.x, position.z)


func add_segment(segment_id: StringName) -> void:
	if segment_id.is_empty() or segment_ids.has(segment_id):
		return
	segment_ids.append(segment_id)


func remove_segment(segment_id: StringName) -> void:
	segment_ids.erase(segment_id)


func incident_count() -> int:
	return segment_ids.size()


