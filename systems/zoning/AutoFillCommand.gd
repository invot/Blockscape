class_name AutoFillCommand
extends EditorCommand
## Turn self-filling on or off for one lot type. A command, so the choice can be
## undone and marks the city as unsaved like any other change to it. Free.

var manager: ParcelManager = null
var zone: int = 0
var enabled := true


func _init(p_manager: ParcelManager = null, p_zone: int = 0, p_enabled: bool = true) -> void:
	super(&"auto_fill", 0)
	manager = p_manager
	zone = p_zone
	enabled = p_enabled


func execute() -> bool:
	return manager != null and is_instance_valid(manager) and manager.set_auto_fill(zone, enabled)


func undo() -> bool:
	return manager != null and is_instance_valid(manager) and manager.set_auto_fill(zone, not enabled)


func get_description() -> String:
	return "%s %s lots filling themselves" % ["Start" if enabled else "Stop", ZoneParcel.zone_name(zone)]


func to_dict() -> Dictionary:
	return {"kind": "auto_fill", "zone": zone, "enabled": enabled}
