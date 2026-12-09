class_name UtilityNode
extends Resource
## One point of one utility grid: an on-site source, a perimeter import tie-in, a
## junction, or a lot's connection point. Nodes are data, never scene nodes.
##
## `position` is plan space (x, z) in metres, like every other plan-space value.
## `capacity` is dispatch capacity (kW or m³/h); `demand` is a lot's draw.

enum Kind { SOURCE, INTERCONNECT, PARCEL, JUNCTION }

@export var id: StringName = &""
@export var service: StringName = &""
@export var kind: Kind = Kind.JUNCTION
@export var position: Vector2 = Vector2.ZERO
@export var parcel_id: StringName = &""
@export var capacity: float = 0.0
@export var demand: float = 0.0
@export var tariff_cents_per_hour: int = 0
@export var active: bool = true
## Which on-site building this source is (substation / water_tower / compactor).
@export var source_kind: StringName = &""


func is_source() -> bool:
	return (kind == Kind.SOURCE or kind == Kind.INTERCONNECT) and capacity > 0.0


func get_display_name() -> String:
	match kind:
		Kind.SOURCE:
			return UtilityConfig.source_label(source_kind)
		Kind.INTERCONNECT:
			return "Import tie-in"
		Kind.PARCEL:
			return "Lot connection"
	return "Utility node"


func duplicate_node() -> UtilityNode:
	var copy := UtilityNode.new()
	copy.id = id
	copy.service = service
	copy.kind = kind
	copy.position = position
	copy.parcel_id = parcel_id
	copy.capacity = capacity
	copy.demand = demand
	copy.tariff_cents_per_hour = tariff_cents_per_hour
	copy.active = active
	copy.source_kind = source_kind
	return copy


## Save shape (contract §5b): primitives only, no Resource references.
func to_row() -> Dictionary:
	return {
		"id": String(id),
		"service": String(service),
		"kind": int(kind),
		"position": [position.x, position.y],
		"parcel_id": String(parcel_id),
		"capacity": capacity,
		"demand": demand,
		"tariff_cents_per_hour": tariff_cents_per_hour,
		"active": active,
		"source_kind": String(source_kind),
	}


## Tolerant of missing keys (an older save) and unknown values (a newer one).
static func from_row(row: Dictionary) -> UtilityNode:
	var node := UtilityNode.new()
	node.id = StringName(str(row.get("id", "")))
	if node.id == &"":
		return null
	node.service = StringName(str(row.get("service", "")))
	node.kind = clampi(int(row.get("kind", int(Kind.JUNCTION))), int(Kind.SOURCE), int(Kind.JUNCTION)) as Kind
	var raw_position: Variant = row.get("position", [0.0, 0.0])
	if raw_position is Vector2:
		node.position = raw_position
	elif raw_position is Array and (raw_position as Array).size() >= 2:
		var pair: Array = raw_position
		node.position = Vector2(float(pair[0]), float(pair[1]))
	node.parcel_id = StringName(str(row.get("parcel_id", "")))
	node.capacity = maxf(float(row.get("capacity", 0.0)), 0.0)
	node.demand = maxf(float(row.get("demand", 0.0)), 0.0)
	node.tariff_cents_per_hour = maxi(int(row.get("tariff_cents_per_hour", 0)), 0)
	node.active = bool(row.get("active", true))
	node.source_kind = StringName(str(row.get("source_kind", "")))
	return node
