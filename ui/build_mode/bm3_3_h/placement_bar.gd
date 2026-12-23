extends VBoxContainer
## What the next placement will be (BM3.3): repeat, extension or detached
## building, how deep a cut goes, and which building of the lot is being edited.

const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const SHAPE_TOOLS: Array[StringName] = [&"box", &"l", &"u", &"tower"]
const CUT_DEPTHS := 6

var make_button: Callable
var request: Callable

var options: HFlowContainer = null
var repeat: Button = null
var extension: Button = null
var accessory: Button = null
var depth: OptionButton = null
var add: Button = null ## a detached building in one press, while selecting
var structures: HFlowContainer = null
var structure_buttons: Dictionary = {}
var remove: Button = null
var reason: HBoxContainer = null


func build() -> void:
	add_theme_constant_override("separation", 2)
	structures = _flow()
	options = _flow()
	repeat = make_button.call("Keep placing", "The tool stays armed after each drop",
		func() -> void: request.call(&"set_repeat", {"value": repeat.button_pressed}), "")
	repeat.toggle_mode = true
	options.add_child(repeat)
	extension = _place(&"extension", "Extension", "On the ground, join the building")
	accessory = _place(&"accessory", "Detached building", "On the ground, a separate garage or shed")
	add = make_button.call("Add detached building", "A garage or shed beside the house",
		func() -> void: request.call(&"add_accessory", {}), "ti-plus")
	options.add_child(add)
	depth = OptionButton.new()
	depth.theme_type_variation = &"PillButton"
	depth.focus_mode = Control.FOCUS_NONE
	depth.tooltip_text = "How many storeys a new cut takes"
	depth.add_item("Depth: automatic")
	for i in range(1, CUT_DEPTHS + 1):
		depth.add_item("Depth: %d storey%s" % [i, "" if i == 1 else "s"])
	depth.item_selected.connect(func(index: int) -> void: request.call(&"set_cut_floors", {"value": index}))
	options.add_child(depth)
	reason = Feedback.line(self)
	var text := reason.get_node("Text") as Label
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func refresh(state: Dictionary) -> void:
	var tool: StringName = state.get("tool", &"select")
	var shaping := tool in SHAPE_TOOLS
	var cutting := tool == &"cut"
	var rows: Array = state.get("structures", [])
	var adding := tool == &"select" and state.has("structures")
	options.visible = adding or (state.has("repeat") and (shaping or cutting))
	repeat.visible = shaping or cutting
	add.visible = adding
	repeat.text = "Keep cutting" if cutting else "Keep placing"
	repeat.set_pressed_no_signal(bool(state.get("repeat", false)))
	var place: StringName = state.get("place_as", &"extension")
	var blocked := str((state.get("can", {}) as Dictionary).get("add_accessory", ""))
	for pair: Array in [[extension, &"extension"], [accessory, &"accessory"]]:
		var button: Button = pair[0]
		button.visible = shaping and state.has("place_as")
		button.set_pressed_no_signal(place == pair[1])
	accessory.disabled = not blocked.is_empty() and place != &"accessory"
	accessory.tooltip_text = blocked if not blocked.is_empty() else "On the ground, a separate garage or shed"
	add.disabled = not blocked.is_empty()
	add.tooltip_text = blocked if add.disabled else "A garage or shed beside the house"
	depth.visible = cutting
	depth.select(clampi(int(state.get("cut_floors", 0)), 0, CUT_DEPTHS))
	var why := blocked if shaping and options.visible else ""
	_show_structures(rows)
	for row: Dictionary in rows:
		if not bool(row.get("ok", true)):
			why = "%s: %s" % [row.get("name", "Building"), row.get("reason", "")]
			break
	Feedback.show_line(reason, Feedback.FAILURE, why, false)
	visible = options.visible or structures.visible or reason.visible


## A lot with one building needs no list of buildings.
func _show_structures(rows: Array) -> void:
	structures.visible = rows.size() > 1
	var signature := str(rows.map(func(r: Dictionary) -> Array: return [r.get("key"), r.get("name"), r.get("role")]))
	if signature != str(structures.get_meta("signature", "")):
		structures.set_meta("signature", signature)
		for child in structures.get_children():
			structures.remove_child(child)
			child.queue_free()
		structure_buttons.clear()
		remove = null
		if rows.size() < 2:
			return
		for row: Dictionary in rows:
			var key: Variant = row.get("key")
			var button: Button = make_button.call(str(row.get("name", "Building")),
				"Main building" if row.get("role") == &"primary" else "Detached building",
				func() -> void: request.call(&"select_structure", {"value": key}), "")
			button.toggle_mode = true
			# The cross of a building that does not fit: red on pale, white on the chosen one.
			for state: String in ["icon_normal_color", "icon_hover_color", "icon_focus_color"]:
				button.add_theme_color_override(state, Feedback.COLORS[Feedback.FAILURE])
			for state: String in ["icon_pressed_color", "icon_hover_pressed_color"]:
				button.add_theme_color_override(state, Tokens.PEARL_0)
			button.add_theme_constant_override("icon_max_width", 16)
			structures.add_child(button)
			structure_buttons[key] = button
		remove = make_button.call("Remove detached", "Take this detached building away (undoable)",
			Callable(), "ti-trash")
		remove.pressed.connect(func() -> void:
			request.call(&"remove_structure", {"value": remove.get_meta("key")}))
		structures.add_child(remove)
	if remove == null:
		return
	remove.visible = false
	for row: Dictionary in rows:
		var button: Button = structure_buttons[row.get("key")]
		var active := bool(row.get("active", false))
		var fits := bool(row.get("ok", true))
		button.set_pressed_no_signal(active)
		button.icon = null if fits else Icons.get_mask(&"ti-x")
		if active and row.get("role") == &"accessory":
			remove.visible = true
			remove.set_meta("key", row.get("key"))


func _place(value: StringName, text: String, tip: String) -> Button:
	var button: Button = make_button.call(text, tip,
		func() -> void: request.call(&"set_place_as", {"value": value}), "")
	button.toggle_mode = true
	options.add_child(button)
	return button


func _flow() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 4)
	add_child(row)
	return row
