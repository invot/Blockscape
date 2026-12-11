class_name EntryNode
extends Resource
## A perimeter access point (DESIGN.md §3 Access step, §6.3 entry nodes).
##
## An entry is anchored to a boundary edge by index plus a normalised position
## `t_along_edge`, so it survives the edge's endpoints moving. `external_kind` names
## what the entry is linked to outside the community — a road node, a road segment or
## another community. Empty means "not linked yet": Gate 2 downgrades that to an
## advisory, never a crash.
##
## Ids come from `core/ids.gd` at commit time for world entities; this Resource only
## carries the plan-local id the editing modules use.

enum Mode { ROAD, BIKE, WALK }

const EXTERNAL_KINDS: Array[StringName] = [&"", &"node", &"segment", &"community"]

@export var id: StringName = &""
@export var edge_index: int = 0
@export_range(0.0, 1.0, 0.001) var t_along_edge: float = 0.5
@export var mode: Mode = Mode.ROAD
## &"", &"node", &"segment" or &"community".
@export var external_kind: StringName = &""
@export var external_id: StringName = &""
## CP6.1: the neighbour entry this one pairs with (published to StreetSynth as
## `g:pair:<pair_id>`). Additive: an old save has no key and loads empty.
@export var pair_id: StringName = &""


## Clamp the anchor and drop an unknown link kind, so a stale save cannot make the
## planner look for an external target it does not understand.
func sanitise() -> void:
	if not is_finite(t_along_edge):
		t_along_edge = 0.5
	t_along_edge = clampf(t_along_edge, 0.0, 1.0)
	edge_index = maxi(edge_index, 0)
	mode = clampi(mode, 0, Mode.size() - 1)
	if not EXTERNAL_KINDS.has(external_kind):
		external_kind = &""
		external_id = &""
	pair_id = StringName(str(pair_id))


func is_linked() -> bool:
	return external_kind != &"" and external_id != &""


func to_dict() -> Dictionary:
	return {
		"id": String(id),
		"edge_index": edge_index,
		"t_along_edge": t_along_edge,
		"mode": int(mode),
		"external_kind": String(external_kind),
		"external_id": String(external_id),
		"pair_id": String(pair_id),
	}


static func from_dict(d: Dictionary) -> EntryNode:
	var out := EntryNode.new()
	out.id = StringName(str(d.get("id", "")))
	var edge_value: Variant = d.get("edge_index")
	if edge_value is int or edge_value is float:
		out.edge_index = int(edge_value)
	var t_value: Variant = d.get("t_along_edge")
	if t_value is float or t_value is int:
		out.t_along_edge = float(t_value)
	var mode_value: Variant = d.get("mode")
	if mode_value is int or mode_value is float:
		out.mode = clampi(int(mode_value), 0, Mode.size() - 1)
	out.external_kind = StringName(str(d.get("external_kind", "")))
	out.external_id = StringName(str(d.get("external_id", "")))
	out.pair_id = StringName(str(d.get("pair_id", "")))
	out.sanitise()
	return out


func duplicate_own() -> EntryNode:
	var copy := EntryNode.new()
	copy.id = id
	copy.edge_index = edge_index
	copy.t_along_edge = t_along_edge
	copy.mode = mode
	copy.external_kind = external_kind
	copy.external_id = external_id
	copy.pair_id = pair_id
	return copy
