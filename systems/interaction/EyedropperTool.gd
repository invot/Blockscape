class_name EyedropperTool
extends ToolBase
## Sample: click a thing and copy its authoring data into a clip (skills/11 §9).
##
##   building  -> BuildingBlueprint.duplicate_blueprint()
##   road      -> RoadProfile.copy()
##   lot       -> ZoneParcel.duplicate_parcel()
##   prop      -> the catalogue entry
##
## Each clone is produced by the owner's own copy API, so the eyedropper never
## re-implements another lane's clone rules and never mutates the source. The clip is
## exposed through get_clip(); a prop clip is adopted straight into the Detailing
## tool. A building or road clip is announced on EventBus.action_requested as
## `eyedropper_copy` so its owning lane can adopt it when it grows a handler — lane I
## cannot arm a tool it does not own (CR-022).

const TOOL_ID := &"eyedropper"
const COPY_ACTION := &"eyedropper_copy"

## (ground_hit: Dictionary) -> Object, injected by InteractionRoot.
var picker: Callable = Callable()
## (entry: Dictionary) -> void, injected by InteractionRoot to arm the Detailing tool.
var adopt_prop: Callable = Callable()

var _clip: Dictionary = {}
var _pressed := false


func _init() -> void:
	tool_id = TOOL_ID
	display_name = "Sample"
	icon_name = &"ti-color-picker"


func deactivate() -> void:
	_pressed = false


func cancel() -> void:
	_pressed = false


func is_armed() -> bool:
	return _pressed


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if not (event is InputEventMouseButton):
		return false
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT:
		return false
	if button.pressed:
		_pressed = true
		return true
	if not _pressed:
		return false
	_pressed = false
	var target: Object = picker.call(ground_hit) if picker.is_valid() else null
	copy_from(target)
	return true


## Copy `target` into the clip. Returns the clip (empty when nothing was copied).
func copy_from(target: Object) -> Dictionary:
	_clip = {}
	if target == null or not is_instance_valid(target):
		EventBus.toast.emit(0, "Nothing to sample.")
		return _clip
	if target is BuildingInstance:
		var building := target as BuildingInstance
		if building.blueprint == null:
			EventBus.toast.emit(1, "That shell has no blueprint to copy.")
			return _clip
		_set_clip(&"building", building.blueprint.duplicate_blueprint(), building.get_inspect_title(), target)
	elif target is RoadInspectTarget:
		var segment := (target as RoadInspectTarget).segment
		if segment == null or segment.profile == null:
			EventBus.toast.emit(1, "That road has no profile to copy.")
			return _clip
		_set_clip(&"road", segment.profile.copy(), segment.profile.display_name, target)
	elif target is PropHandle:
		var entry := PropCatalog.find((target as PropHandle).entry_id)
		if entry.is_empty():
			EventBus.toast.emit(1, "That prop is not in the catalogue.")
			return _clip
		_set_clip(&"prop", entry, str(entry.get("label", "Prop")), target)
		if adopt_prop.is_valid():
			adopt_prop.call(entry)
	elif target is ZoneParcel:
		var parcel := target as ZoneParcel
		_set_clip(&"parcel", parcel.duplicate_parcel(), parcel.get_inspect_title(), target)
	else:
		EventBus.toast.emit(0, "Nothing to sample there.")
		return _clip
	EventBus.action_requested.emit(COPY_ACTION, target)
	return _clip


func get_clip() -> Dictionary:
	return _clip.duplicate(true)


func has_clip() -> bool:
	return not _clip.is_empty()


func get_clip_kind() -> StringName:
	return StringName(_clip.get("kind", &""))


func get_cost_preview() -> Dictionary:
	if _clip.is_empty():
		return {
			"items": [{"label": "Sample a building, road, lot or prop", "cents": 0}],
			"total_cents": 0,
			"affordable": true,
		}
	return {
		"items": [
			{"label": "Copied %s" % str(_clip.get("label", "")), "cents": 0},
			{"label": "Stored for the next %s" % _kind_use(StringName(_clip.get("kind", &""))), "cents": 0},
		],
		"total_cents": 0,
		"affordable": true,
	}


func _set_clip(kind: StringName, clone: Variant, label: String, source: Object) -> void:
	_clip = {"kind": kind, "clone": clone, "label": label, "source": source}
	EventBus.toast.emit(0, "Copied %s." % label)


func _kind_use(kind: StringName) -> String:
	match kind:
		&"building":
			return "saved shell"
		&"road":
			return "road profile"
		&"prop":
			return "prop placement"
		&"parcel":
			return "lot tool"
	return "tool"
