extends VBoxContainer
## Deck, Porch and Balcony at the top of the Exterior tab (BM7.3): one button each,
## the chosen one's presets under it, and what is already built. Reads only the
## snapshot (BM7.1 interface).

const TYPES := [[&"deck", "Deck"], [&"porch", "Porch"], [&"balcony", "Balcony"]]
const STATUS_WORDS := {"moved": "moved to fit", "lost": "lost its wall", "blocked": "blocked"}
const WIDTH := 250.0

## `make_button.call(text, tip, pressed, icon)` and `request.call(action, payload)`.
var make_button: Callable
var request: Callable
var preview := Callable()
var clear_preview := Callable()

var type_buttons: Dictionary = {}
var preset_box: HFlowContainer = null
var preset_buttons: Dictionary = {}
var built_box: HFlowContainer = null
var built_heading: Label = null
var hint: Label = null
var _open: StringName = &""
var _presets: Array = []
var _state: Dictionary = {}
var _built_signature := ""
var _armed: StringName = &""


func build() -> void:
	name = "AttachEntries"
	add_theme_constant_override("separation", 6)
	visible = false
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	for spec: Array in TYPES:
		var id: StringName = spec[0]
		var button: Button = make_button.call(spec[1], "Choose a %s to build" % String(spec[1]).to_lower(),
			func() -> void: open(&"" if _open == id else id), "")
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
		type_buttons[id] = button
	preset_box = _flow()
	hint = Label.new()
	hint.theme_type_variation = &"NumericLabel"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = WIDTH
	add_child(hint)
	built_heading = Label.new()
	built_heading.theme_type_variation = &"TrackedLabel"
	built_heading.text = "BUILT"
	add_child(built_heading)
	built_box = _flow()


func open(type: StringName) -> void:
	_open = type
	_show_presets()


func refresh(state: Dictionary) -> void:
	_state = state
	var presets: Array = state.get("attachment_presets", [])
	visible = not presets.is_empty()
	var armed: StringName = StringName(str(state.get("attachment_tool", ""))) \
		if state.get("tool", &"") == &"attach" else &""
	if str(presets) != str(_presets):
		_presets = presets.duplicate(true)
		_show_presets()
	if armed != _armed:
		_armed = armed
		for preset: Dictionary in _presets:
			if StringName(str(preset["id"])) == armed:
				_open = StringName(str(preset["type"]))
		_show_presets()
	_show_built(state.get("attachments", []))


func _show_presets() -> void:
	for id: StringName in type_buttons:
		(type_buttons[id] as Button).set_pressed_no_signal(id == _open)
	for child in preset_box.get_children():
		preset_box.remove_child(child)
		child.queue_free()
	preset_buttons.clear()
	for preset: Dictionary in _presets:
		if StringName(str(preset["type"])) != _open:
			continue
		var id := StringName(str(preset["id"]))
		var button := _small(preset_box, str(preset["label"]), str(preset.get("hint", "")),
			func() -> void: request.call(&"set_attachment_tool", {"preset": id}))
		button.toggle_mode = true
		button.set_pressed_no_signal(id == _armed)
		button.mouse_entered.connect(func() -> void:
			if preview.is_valid():
				preview.call(&"add_attachment", {"preset": id}))
		button.mouse_exited.connect(func() -> void:
			if clear_preview.is_valid():
				clear_preview.call())
		preset_buttons[id] = button
	preset_box.visible = not preset_buttons.is_empty()
	hint.visible = preset_box.visible
	hint.text = "Drag out its floor, or click a wall, a roof or the ground. Esc leaves." \
		if _armed != &"" else "Pick a kind, then drag or click in the view."


## Everything already built, so one that lost its wall can still be picked.
func _show_built(rows: Array) -> void:
	var signature := str(rows)
	if signature == _built_signature:
		return
	_built_signature = signature
	for child in built_box.get_children():
		built_box.remove_child(child)
		child.queue_free()
	for row: Dictionary in rows:
		var id := int(row.get("id", 0))
		var words: String = STATUS_WORDS.get(str(row.get("status", "ok")), "")
		var button := _small(built_box, "%s%s" % [row.get("label", ""), "" if words.is_empty() else " · " + words],
			"Select it", func() -> void: request.call(&"select_attachment", {"value": id}))
		button.name = "built_%d" % id
		if not words.is_empty():
			button.add_theme_color_override("font_color", Color("8a5200"))
	built_box.visible = built_box.get_child_count() > 0
	built_heading.visible = built_box.visible


func _flow() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	row.visible = false
	add_child(row)
	return row


func _small(parent: Control, text: String, tip: String, pressed: Callable) -> Button:
	var button: Button = make_button.call(text, tip, pressed, "")
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	parent.add_child(button)
	return button
