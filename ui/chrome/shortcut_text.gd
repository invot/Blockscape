class_name ShortcutText
extends RefCounted
## Player-facing key names read from InputMap at runtime, so a tooltip never drifts
## from project.godot. A tooltip with a bound action reads "Name (Key)"; an action
## with no event (or no action at all) keeps the plain "Name".


## The first bound key of an action in player words ("Ctrl+Z", "Ctrl+Shift+Z",
## "Space", "F", "1", "Wheel up"), or "" when the action is missing or unbound.
static func key_for(action: StringName) -> String:
	if action == &"" or not InputMap.has_action(action):
		return ""
	for event in InputMap.action_get_events(action):
		var label := _event_label(event)
		if not label.is_empty():
			return label
	return ""


## "Name (Key)" when the action has a key, else "Name".
static func with_key(label: String, action: StringName) -> String:
	var key := key_for(action)
	if key.is_empty():
		return label
	return "%s (%s)" % [label, key]


static func _event_label(event: InputEvent) -> String:
	if event is InputEventKey:
		return _key_label(event as InputEventKey)
	if event is InputEventMouseButton:
		return _mouse_label((event as InputEventMouseButton).button_index)
	return ""


static func _key_label(event: InputEventKey) -> String:
	var code := event.keycode if event.keycode != 0 else event.physical_keycode
	if code == 0:
		return ""
	var parts := PackedStringArray()
	if event.ctrl_pressed:
		parts.append("Ctrl")
	if event.alt_pressed:
		parts.append("Alt")
	if event.shift_pressed:
		parts.append("Shift")
	parts.append(OS.get_keycode_string(code))
	return "+".join(parts)


static func _mouse_label(button: int) -> String:
	match button:
		MOUSE_BUTTON_LEFT:
			return "Left click"
		MOUSE_BUTTON_RIGHT:
			return "Right click"
		MOUSE_BUTTON_MIDDLE:
			return "Middle click"
		MOUSE_BUTTON_WHEEL_UP:
			return "Wheel up"
		MOUSE_BUTTON_WHEEL_DOWN:
			return "Wheel down"
	return ""
