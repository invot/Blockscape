extends RefCounted
## The two camera pivot preferences (BM1.3 interface §3). Kept in settings.cfg
## beside the other controls (GameSettings keeps keys it does not know) and
## announced on EventBus, which is how the camera hears every control setting.

const SECTION := "controls"
const ZOOM_TO_CURSOR := &"controls/zoom_to_cursor"
const ORBIT_CURSOR := &"controls/orbit_cursor"
const DEFAULTS := {ZOOM_TO_CURSOR: true, ORBIT_CURSOR: false}

## Tests point this at their own file.
static var path := "user://settings.cfg"


static func read(key: StringName) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	var value: Variant = config.get_value(SECTION, _name(key), DEFAULTS.get(key, false))
	return value if value is bool else bool(DEFAULTS.get(key, false))


static func write(key: StringName, value: bool) -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(SECTION, _name(key), value)
	var error := config.save(path)
	EventBus.setting_changed.emit(key, value)
	return error


## Hand the stored values to whoever listens (the camera, at start-up).
static func publish() -> void:
	for key: StringName in DEFAULTS:
		EventBus.setting_changed.emit(key, read(key))


static func _name(key: StringName) -> String:
	return String(key).get_slice("/", 1)
