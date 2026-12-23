class_name PropHandle
extends Resource
## One placed prop, addressed by id (contract §7, §8). The field stores primitives;
## this handle is the object a pick, a command or an inspector names. It implements
## the duck-typed inspect contract so a prop can be selected and read, and it
## carries the plan position the camera needs to frame it.

const KIND := &"prop"

var id: StringName = &""
var entry_id: StringName = &""
var position: Vector3 = Vector3.ZERO
var rotation_deg: float = 0.0
var parcel_id: StringName = &""


static func from_record(record: Dictionary) -> PropHandle:
	if record.is_empty():
		return null
	var handle := PropHandle.new()
	handle.id = StringName(record.get("id", &""))
	handle.entry_id = StringName(record.get("entry_id", &""))
	var raw: Variant = record.get("position", Vector3.ZERO)
	handle.position = raw if raw is Vector3 else Vector3.ZERO
	handle.rotation_deg = float(record.get("rotation_deg", 0.0))
	handle.parcel_id = StringName(record.get("parcel_id", &""))
	return handle


func to_record() -> Dictionary:
	return {
		"id": id,
		"entry_id": entry_id,
		"position": position,
		"rotation_deg": rotation_deg,
		"parcel_id": parcel_id,
	}


func get_inspect_kind() -> StringName:
	return KIND


## Where the info card opens. Without it the HUD centres the card on the screen.
func get_inspect_anchor() -> Vector3:
	return position


func get_inspect_title() -> String:
	var label := PropCatalog.display_name(entry_id)
	return label if not label.is_empty() else "Prop"


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var entry := PropCatalog.find(entry_id)
	rows.append({
		"label": "Cost",
		"value": EconomyManager.format_cents(int(entry.get("cost_cents", 0))),
		"tone": 0,
	})
	rows.append({
		"label": "At",
		"value": "%.1f, %.1f" % [position.x, position.z],
		"tone": 0,
	})
	if parcel_id != &"":
		rows.append({"label": "Lot", "value": String(parcel_id), "tone": 0})
	return rows


func get_inspect_actions() -> Array[Dictionary]:
	return []
