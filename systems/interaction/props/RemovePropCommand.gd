class_name RemovePropCommand
extends EditorCommand
## Bulldoze one placed prop (EventBus.action_requested(&"demolish", PropHandle), sent
## by the Demolish tool or an inspector that targets a prop). Demolition is free and
## refunds nothing: undoing the placement is the only path that returns its cost, the
## same rule roads and buildings follow.
##
## Undo restores the exact record, so the prop keeps its id, rotation and lot.

var field: PropField = null
var record: Dictionary = {}

var _removed := false


func _init(p_field: PropField = null, p_handle: PropHandle = null) -> void:
	field = p_field
	if p_handle != null:
		record = p_handle.to_record()
	super(&"remove_prop", 0)


func execute() -> bool:
	if _removed or field == null or record.is_empty():
		return false
	var prop_id := StringName(record.get("id", &""))
	if not field.has_prop(prop_id):
		var notice := {"text": "That prop is already gone. Pick another prop.", "severity": 1}
		var value: Variant = record.get("position", null)
		if value is Vector3:
			notice["focus"] = value
		EventBus.notice_posted.emit(notice)
		return false
	if field.remove_prop(prop_id).is_empty():
		return false
	_removed = true
	return true


func undo() -> bool:
	if not _removed or field == null:
		return false
	if not field.restore_prop(record):
		return false
	_removed = false
	return true


func get_description() -> String:
	var label := PropCatalog.display_name(StringName(record.get("entry_id", &"")))
	return "Bulldoze %s" % (label if not label.is_empty() else "prop")


func to_dict() -> Dictionary:
	return {"kind": "remove_prop", "id": String(record.get("id", &""))}
