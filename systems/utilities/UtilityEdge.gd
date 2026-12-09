class_name UtilityEdge
extends Resource
## One undirected line of one utility grid. An edge carries no capacity of its own:
## a grid is sized by the sources in the same connected component.

@export var id: StringName = &""
@export var service: StringName = &""
@export var node_a: StringName = &""
@export var node_b: StringName = &""


## The node at the other end, or &"" for an edge that does not touch `node_id`.
func other(node_id: StringName) -> StringName:
	if node_id == node_a:
		return node_b
	if node_id == node_b:
		return node_a
	return &""


func touches(node_id: StringName) -> bool:
	return node_id == node_a or node_id == node_b


func duplicate_edge() -> UtilityEdge:
	var copy := UtilityEdge.new()
	copy.id = id
	copy.service = service
	copy.node_a = node_a
	copy.node_b = node_b
	return copy


func to_row() -> Dictionary:
	return {
		"id": String(id),
		"service": String(service),
		"node_a": String(node_a),
		"node_b": String(node_b),
	}


static func from_row(row: Dictionary) -> UtilityEdge:
	var edge := UtilityEdge.new()
	edge.id = StringName(str(row.get("id", "")))
	edge.service = StringName(str(row.get("service", "")))
	edge.node_a = StringName(str(row.get("node_a", "")))
	edge.node_b = StringName(str(row.get("node_b", "")))
	if edge.id == &"" or edge.node_a == &"" or edge.node_b == &"":
		return null
	return edge
