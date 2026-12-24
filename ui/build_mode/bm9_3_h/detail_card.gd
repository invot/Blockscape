extends "res://ui/build_mode/bm8_4_h/side_card.gd"
## The selected small detail (BM9.3): which item it is, whether the game or the
## player chose it, its colours and size, and what can be done with it. Reads the
## snapshot's `detail` and sends the actions of the BM9.1 interface.

const MenuFit := preload("res://ui/build_mode/bm8_4_h/menu_fit.gd")
const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const Swatches := preload("res://ui/build_mode/bm9_3_h/swatches.gd")

const STATE_WORDS := {
	"auto": "Automatic", "custom": "Your choice", "locked": "Locked",
	"off": "Removed", "detached": "Detached", "placed": "Added",
}
## `can` key, button, action, what it does.
const ACTIONS := [
	["lock", "Lock", &"lock_detail", "Keep it exactly like this"],
	["unlock", "Unlock", &"unlock_detail", "Let it change with the building again"],
	["detach", "Detach", &"detach_detail", "Make it yours: it stays when the building is shuffled"],
	["duplicate", "Copy", &"duplicate_detail", "One more like it, beside it"],
	["remove", "Remove", &"remove_detail", "Take it away; Shuffle won't bring it back (Del)"],
	["restore", "Restore automatic", &"restore_detail", "Let the game choose this one again"],
]

var item_menu: OptionButton = null
var state_line: Label = null
var note: Label = null
var reach_row: HBoxContainer = null
var one_button: Button = null
var all_button: Button = null
var colour_box: VBoxContainer = null
var property_box: VBoxContainer = null
var buttons: Dictionary = {} ## `can` key -> Button
var colour_rows: Dictionary = {} ## slot id -> Swatches row
var sliders: Dictionary = {} ## property id -> {"slider", "reading"} or {"edit"}
var rehost: Button = null
## Changes go to every item like the selected one.
var all_like := false

var _detail: Dictionary = {}
var _paints: Array = []
var _signature := ""


func build() -> void:
	name = "DetailCard"
	build_frame()
	item_menu = OptionButton.new()
	item_menu.theme_type_variation = &"PillButton"
	item_menu.focus_mode = Control.FOCUS_NONE
	item_menu.tooltip_text = "Another item in the same place"
	item_menu.item_selected.connect(func(index: int) -> void:
		_change({"item": item_menu.get_item_metadata(index)}))
	head.add_child(item_menu)
	MenuFit.attach(item_menu)
	state_line = _note(head, "")
	note = _note(head, "")
	rehost = _small(head, "Put it back", "Stand it at the nearest place with room",
		func() -> void: send(&"move_detail", {"rehost": true}))
	reach_row = HBoxContainer.new()
	reach_row.add_theme_constant_override("separation", 4)
	head.add_child(reach_row)
	one_button = _small(reach_row, "This one", "Changes go to this item only", func() -> void: _reach(false))
	all_button = _small(reach_row, "All alike", "", func() -> void: _reach(true))
	for button: Button in [one_button, all_button]:
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all_button.mouse_entered.connect(func() -> void: _show_reach(true))
	all_button.mouse_exited.connect(func() -> void: _show_reach(false))
	colour_box = _column(pages)
	property_box = _column(pages)
	foot.add_child(HSeparator.new())
	var row := _flow(foot)
	for spec: Array in ACTIONS:
		var action: StringName = spec[2]
		var button := _small(row, spec[1], spec[3], func() -> void: send(action))
		button.name = "do_" + str(spec[0])
		buttons[spec[0]] = button


func refresh(state: Dictionary) -> void:
	var detail: Dictionary = state.get("detail", {})
	visible = not detail.is_empty() and not bool(state.get("templates_open", false))
	if detail.is_empty():
		_detail = {}
		_signature = ""
		return
	if str(detail.get("id")) != str(_detail.get("id")):
		all_like = false
		scroll.scroll_vertical = 0
	_detail = detail
	_paints = state.get("paints", [])
	var signature := str([detail.get("id"), detail.get("items"),
		(detail.get("properties", []) as Array).map(func(p: Dictionary) -> Array: return [p.get("id"), p.get("kind")]),
		(detail.get("slots", []) as Array).map(func(s: Dictionary) -> Variant: return s.get("id"))])
	if signature != _signature:
		_signature = signature
		_rebuild()
	_show()
	fit_later()


## The ids a change goes to: this one, or every one like it.
func targets() -> Array:
	return _alike() if all_like else [_detail.get("id")]


## The selected one and every other like it.
func _alike() -> Array:
	var out: Array = [_detail.get("id")]
	for id: Variant in _detail.get("matching", []):
		if str(id) != str(_detail.get("id")):
			out.append(id)
	return out


func _rebuild() -> void:
	item_menu.clear()
	for row: Dictionary in _detail.get("items", []):
		item_menu.add_item(str(row.get("label", row.get("id"))))
		item_menu.set_item_metadata(item_menu.item_count - 1, row.get("id"))
	clear(colour_box)
	clear(property_box)
	colour_rows.clear()
	sliders.clear()
	var colours: Array = []
	for paint: Dictionary in _paints:
		colours.append({"id": "#" + (paint["color"] as Color).to_html(false), "color": paint["color"],
			"label": String(paint["id"]).trim_prefix("paint_").capitalize()})
	for slot: Dictionary in _detail.get("slots", []):
		var id := str(slot.get("id"))
		_overline(colour_box, str(slot.get("label", id)).to_upper())
		var row := Swatches.new()
		row.name = "colour_" + id
		colour_box.add_child(row)
		var all: Array = [{"id": "", "color": slot.get("color", Color.GRAY), "label": "Automatic", "text": "A"}]
		all.append_array(colours)
		row.show_swatches(all)
		row.chosen.connect(func(picked: String) -> void:
			_change({"finish:" + id: picked}))
		row.hovered.connect(func(picked: String) -> void:
			if preview.is_valid():
				preview.call(&"set_details", {"ids": targets(), "values": {"finish:" + id: picked}}))
		row.left.connect(_end_preview)
		colour_rows[id] = row
	for property: Dictionary in _detail.get("properties", []):
		_add_property(property)


func _add_property(property: Dictionary) -> void:
	var id := str(property.get("id"))
	var head_row := HBoxContainer.new()
	property_box.add_child(head_row)
	var label := Label.new()
	label.theme_type_variation = &"TrackedLabel"
	label.text = str(property.get("label", id)).to_upper()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(label)
	if str(property.get("kind")) == "text":
		var edit := LineEdit.new()
		edit.name = "text_" + id
		edit.max_length = 4
		edit.placeholder_text = "Automatic"
		edit.text_submitted.connect(func(text: String) -> void:
			_change({id: text})
			edit.release_focus())
		property_box.add_child(edit)
		sliders[id] = {"edit": edit}
		return
	var reading := Label.new()
	reading.theme_type_variation = &"NumericLabel"
	head_row.add_child(reading)
	var slider := HSlider.new()
	slider.name = "slider_" + id
	slider.min_value = float(property.get("min", 0.0))
	slider.max_value = float(property.get("max", 1.0))
	slider.step = float(property.get("step", 0.05))
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value: float) -> void: _change({id: value}))
	slider.drag_started.connect(func() -> void: send(&"begin_stroke"))
	slider.drag_ended.connect(func(_changed: bool) -> void: send(&"end_stroke"))
	property_box.add_child(slider)
	sliders[id] = {"slider": slider, "reading": reading}


func _show() -> void:
	var id := str(_detail.get("item"))
	for i in item_menu.item_count:
		if str(item_menu.get_item_metadata(i)) == id:
			item_menu.select(i)
	item_menu.visible = item_menu.item_count > 0
	var words: Array[String] = [str(STATE_WORDS.get(str(_detail.get("state")), "")),
		str(_detail.get("host_label", ""))]
	var cents := int(_detail.get("cost_cents", 0))
	words.append(HudFormat.format_money_whole(cents) if cents > 0 else "Free")
	state_line.text = " · ".join(words.filter(func(w: String) -> bool: return not w.is_empty()))
	var status := str(_detail.get("status", "ok"))
	var reason := str(_detail.get("reason", ""))
	if status == "lost" and reason.is_empty():
		reason = "There is no room for it here. It isn't shown."
	elif status == "missing" and reason.is_empty():
		reason = "Item not available. Replace or remove it."
	note.text = reason
	note.visible = not reason.is_empty()
	rehost.visible = status == "lost"
	var alike := _alike().size()
	reach_row.visible = alike > 1
	all_button.text = "All %d alike" % alike
	all_button.tooltip_text = "Item and colours go to all %d of these on the building" % alike
	one_button.set_pressed_no_signal(not all_like)
	all_button.set_pressed_no_signal(all_like)
	for slot: Dictionary in _detail.get("slots", []):
		var row: Swatches = colour_rows.get(str(slot.get("id")))
		if row != null:
			row.mark("#" + (slot.get("color", Color.GRAY) as Color).to_html(false) if bool(slot.get("chosen", false)) else "")
	for property: Dictionary in _detail.get("properties", []):
		var held: Dictionary = sliders.get(str(property.get("id")), {})
		if held.has("edit"):
			var edit := held["edit"] as LineEdit
			if not edit.has_focus():
				edit.text = str(property.get("value", ""))
		elif held.has("slider"):
			var value := float(property.get("value", 0.0))
			(held["slider"] as HSlider).set_value_no_signal(value)
			(held["reading"] as Label).text = "%s %s" % [String.num(value, 2), property.get("unit", "")]
	var can: Dictionary = _detail.get("can", {})
	var state := str(_detail.get("state"))
	for key: String in buttons:
		var button := buttons[key] as Button
		var why: Variant = can.get(key)
		# Lock and unlock swap places; an action the game never offers is not shown.
		button.visible = why != null and not (key == "unlock" and state != "locked") \
			and not (key == "lock" and state == "locked")
		button.disabled = why != null and not str(why).is_empty()
		for spec: Array in ACTIONS:
			if spec[0] == key:
				button.tooltip_text = str(why) if button.disabled else str(spec[3])


func _reach(all: bool) -> void:
	all_like = all
	_end_preview()
	_show()


## Hovering "All alike" says which ones would change by their number; the colours
## preview on them when hovered.
func _show_reach(on: bool) -> void:
	if not preview.is_valid():
		return
	if not on:
		_end_preview()
		return
	var values := {}
	for slot: Dictionary in _detail.get("slots", []):
		if bool(slot.get("chosen", false)):
			values["finish:" + str(slot["id"])] = str(slot.get("value", ""))
	if not values.is_empty():
		preview.call(&"set_details", {"ids": _alike(), "values": values})


func _change(values: Dictionary) -> void:
	_end_preview()
	var ids := targets()
	if ids.size() > 1:
		send(&"set_details", {"ids": ids, "values": values})
	else:
		send(&"set_detail", {"values": values})


func _end_preview() -> void:
	if clear_preview.is_valid():
		clear_preview.call()
