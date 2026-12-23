class_name FenceHandle
extends Resource
## A fence, or one gate in it, as picked in the district. It stores ids and a place; the
## field holds the data, so a handle stays right after undo and redo.

var fence_id: StringName = &""
var link_id := -1 ## the gate, or -1 for the fence
var at_m := 0.0 ## where along the fence it was picked
var position := Vector3.ZERO
var field: FenceField = null


static func make(p_field: FenceField, p_fence_id: StringName, p_at_m: float, p_link_id := -1) -> FenceHandle:
	var out := FenceHandle.new()
	out.field = p_field
	out.fence_id = p_fence_id
	out.at_m = p_at_m
	out.link_id = p_link_id
	var record := p_field.peek(p_fence_id)
	if not record.is_empty():
		var at := FenceShape.at(record["points"], p_at_m)
		out.position = Vector3(at.x, FenceField.ground_at(at), at.y)
	return out


## Every pick is a fresh handle; this tells whether it names the same thing.
func is_same(other: Object) -> bool:
	return other is FenceHandle and (other as FenceHandle).fence_id == fence_id and (other as FenceHandle).link_id == link_id


func is_live() -> bool:
	if not is_instance_valid(field) or not field.has_fence(fence_id):
		return false
	return link_id < 0 or not get_link().is_empty()


func get_link() -> Dictionary:
	if link_id < 0 or not is_instance_valid(field):
		return {}
	return LinkRules.find(field.peek(fence_id).get("links", []), link_id)


func get_inspect_kind() -> StringName:
	return &"gate" if link_id > 0 else &"fence"


func get_inspect_anchor() -> Vector3:
	return position


func get_world_anchor() -> Vector3:
	return position


func get_inspect_title() -> String:
	if link_id > 0:
		return {&"arch": "Garden arch", &"gap": "Opening"}.get(FenceField.form_of(get_link()), "Garden gate")
	return FenceCatalog.title(StringName(field.peek(fence_id).get("kind", &""))) if is_live() else "Fence"


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not is_live():
		return rows
	var link := get_link()
	if not link.is_empty():
		rows.append({"label": "Width", "value": "%.1f m" % float(link["width_m"]), "tone": 0})
		return rows
	var record := field.peek(fence_id)
	rows.append({"label": "Length", "value": "%.1f m" % FenceShape.length(record["points"]), "tone": 0})
	rows.append({"label": "Height", "value": "%.2f m" % float(record["height_m"]), "tone": 0})
	return rows


func get_inspect_actions() -> Array[Dictionary]:
	return []
