extends VBoxContainer
## The doors and gates of what is selected, each with why it is there and the
## buttons that change it (BM6.4). It only shows rows and reports the click.

signal chosen(row: Dictionary, verb: StringName, value: Variant)

const Text := preload("res://ui/build_mode/bm6_4_h/link_text.gd")
const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const WIDTH := 250.0

## Off where "Show" would frame the wrong view (the builder's own stage).
var can_show := true
## (point) -> bool, for a view that is not the district's own camera.
var framer := Callable()
## Off on a card that already carries the thing's name.
var titled := true
var _signature := ""


func _init() -> void:
	name = "LinkList"
	add_theme_constant_override("separation", 6)
	visible = false


func show_rows(rows: Array) -> void:
	var signature := str([titled, can_show, rows])
	if signature == _signature:
		return
	_signature = signature
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var names: Dictionary = {}
	for row: Variant in rows:
		if row is Dictionary:
			var name := Text.name_of(row)
			names[name] = int(names.get(name, 0)) + 1
	for row: Variant in rows:
		if row is Dictionary:
			_add(row, int(names[Text.name_of(row)]) > 1)
	visible = get_child_count() > 0


func _add(row: Dictionary, among: bool) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	add_child(box)
	_line(box, "Title", Text.line(row, among) if titled else Text.line_named(row), &"")
	var issue := Text.issue_of(row)
	if not issue.is_empty():
		var line := Feedback.line(box)
		line.name = "Issue"
		Feedback.show_line(line, Feedback.FAILURE if issue["blocking"] else Feedback.WARNING, issue["text"])
		var label := line.get_node("Text") as Label
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = WIDTH - 24.0
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var flow := HFlowContainer.new()
	flow.name = "Actions"
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	box.add_child(flow)
	for action in Text.actions(row):
		var verb: StringName = action["verb"]
		var others: Array = action["variants"]
		if others.is_empty():
			var value: Variant = action["value"]
			var button := _button(flow, action["label"], action["tip"])
			button.name = String(verb)
			button.pressed.connect(func() -> void: chosen.emit(row, verb, value))
			continue
		var menu := MenuButton.new()
		menu.name = String(verb)
		menu.text = action["label"]
		menu.flat = false
		menu.theme_type_variation = &"PillButton"
		menu.focus_mode = Control.FOCUS_NONE
		for i in others.size():
			menu.get_popup().add_item(str(others[i]["label"]), i)
		menu.get_popup().id_pressed.connect(func(id: int) -> void: chosen.emit(row, verb, others[id]["id"]))
		flow.add_child(menu)
	var point := Text.focus_of(row)
	if can_show and point != Vector3.INF:
		var show := _button(flow, "Show", "Look at it")
		show.name = "show"
		show.pressed.connect(func() -> void: look_at_point(point))


## The same framing a notice's "Show me" uses.
func look_at_point(point: Vector3) -> bool:
	if framer.is_valid():
		return framer.call(point)
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or not camera.has_method(&"frame_position"):
		var refs := WorldRefs.current
		camera = refs.camera if refs != null and is_instance_valid(refs) else null
	if camera == null or not camera.has_method(&"frame_position"):
		return false
	camera.call(&"frame_position", point, 12.0)
	return true


func _line(parent: Control, id: String, text: String, variation: StringName) -> void:
	var label := Label.new()
	label.name = id
	label.text = text
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH
	if variation == &"":
		label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		label.add_theme_color_override("font_color", Tokens.TEXT_900)
	parent.add_child(label)


func _button(parent: Control, text: String, tip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tip
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	parent.add_child(button)
	return button
