extends RefCounted
## The Shape page of the builder's panel (BM3.3): exact size and place of the
## selected part or cut-out, copies, mirroring, grouping and the eaves. It reads
## BM3.1's snapshot keys and sends its actions; nothing here changes the plan.

const NumberField := preload("res://ui/build_mode/bm3_3_h/number_field.gd")
const DIRECTIONS := [["Left", 3], ["Right", 1], ["Front", 0], ["Back", 2]]
const CUT_ROOFS := [[&"terrace", "Terrace"], [&"flat", "Flat"], [&"parapet", "Parapet"]]
const MAX_COPIES := 8

## `make_button.call(text, tip, pressed, icon)` and `request.call(action, payload)`.
var make_button: Callable
var request: Callable

var page: VBoxContainer = null
var eaves: VBoxContainer = null ## lives on the Roof page
var part_box: VBoxContainer = null
var cut_box: VBoxContainer = null
var count_line: Label = null
var width: NumberField = null
var depth: NumberField = null
var left: NumberField = null
var front: NumberField = null
var cut_width: NumberField = null
var cut_depth: NumberField = null
var cut_left: NumberField = null
var cut_front: NumberField = null
var cut_base: NumberField = null
var cut_floors: NumberField = null
var cut_roof: OptionButton = null
var copies: NumberField = null
var copy_buttons: Array[Button] = []
var mirror_x: Button = null
var mirror_z: Button = null
var twin: CheckButton = null
var group: Button = null
var reasons: Label = null
var overhang: NumberField = null

var _copy_count := 1
var _state: Dictionary = {}


## Whether the session speaks the manipulation interface at all.
static func offered(state: Dictionary) -> bool:
	return state.has("can") and state.has("area")


static func cut_of(state: Dictionary) -> Dictionary:
	return state.get("cut", {}) if offered(state) else {}


func build(parent: Control, roof_page: Control) -> void:
	page = VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	parent.add_child(page)

	part_box = _box(page)
	count_line = _note(part_box)
	width = _field(part_box, "Width, m", 0.5, func(v: float, t: Variant) -> void: _area("w", v, t))
	depth = _field(part_box, "Depth, m", 0.5, func(v: float, t: Variant) -> void: _area("d", v, t))
	left = _field(part_box, "Left edge at, m", 0.5, func(v: float, t: Variant) -> void: _area("x", v, t))
	front = _field(part_box, "Front edge at, m", 0.5, func(v: float, t: Variant) -> void: _area("z", v, t))
	_heading(part_box, "Copy in a row")
	copies = _field(part_box, "How many", 1.0, func(v: float, _t: Variant) -> void:
		_copy_count = clampi(roundi(v), 1, MAX_COPIES)
		copies.show_value(_copy_count, copies.target), 0)
	var row := _row(part_box)
	for spec: Array in DIRECTIONS:
		var dir: int = spec[1]
		var button := _action(row, spec[0], "Aligned copies to the %s" % str(spec[0]).to_lower(),
			func() -> void: request.call(&"duplicate_mass", {"count": _copy_count, "dir": dir}))
		copy_buttons.append(button)
	_heading(part_box, "Mirror")
	row = _row(part_box)
	mirror_x = _action(row, "Left to right", "Flip the selection across", func() -> void: _mirror(&"x"))
	mirror_z = _action(row, "Front to back", "Flip the selection front to back", func() -> void: _mirror(&"z"))
	twin = CheckButton.new()
	twin.text = "As a twin, keeping this one"
	twin.focus_mode = Control.FOCUS_NONE
	part_box.add_child(twin)
	group = make_button.call("Group", "", func() -> void:
		request.call(&"ungroup" if bool(_state.get("grouped", false)) else &"group", {}), "")
	part_box.add_child(group)
	reasons = _note(part_box)

	cut_box = _box(page)
	cut_width = _field(cut_box, "Width, m", 0.5, func(v: float, t: Variant) -> void: _cut("w", v, t))
	cut_depth = _field(cut_box, "Depth, m", 0.5, func(v: float, t: Variant) -> void: _cut("d", v, t))
	cut_left = _field(cut_box, "Left edge at, m", 0.5, func(v: float, t: Variant) -> void: _cut("x", v, t))
	cut_front = _field(cut_box, "Front edge at, m", 0.5, func(v: float, t: Variant) -> void: _cut("z", v, t))
	cut_base = _field(cut_box, "From storey", 1.0, func(v: float, t: Variant) -> void:
		_cut("base", maxi(0, roundi(v) - 1), t), 0)
	cut_floors = _field(cut_box, "Storeys cut", 1.0, func(v: float, t: Variant) -> void:
		_cut("floors", maxi(1, roundi(v)), t), 0)
	cut_roof = OptionButton.new()
	cut_roof.theme_type_variation = &"PillButton"
	cut_roof.focus_mode = Control.FOCUS_NONE
	cut_roof.tooltip_text = "What the floor of the cut-out becomes"
	for spec: Array in CUT_ROOFS:
		cut_roof.add_item(spec[1])
	cut_roof.item_selected.connect(func(index: int) -> void:
		request.call(&"set_cut", {"roof": CUT_ROOFS[index][0]}))
	cut_box.add_child(cut_roof)
	row = _row(cut_box)
	_action(row, "Back to the part", "Stop editing the cut-out",
		func() -> void: request.call(&"select_cut", {"value": 0}))

	eaves = VBoxContainer.new()
	roof_page.add_child(eaves)
	overhang = _field(eaves, "Eaves overhang, m", 0.1, func(v: float, t: Variant) -> void:
		if _same(t, _state.get("selected_id")):
			request.call(&"set_mass", {"key": "overhang", "value": clampf(v,
				float(_state.get("overhang_min", 0.0)), float(_state.get("overhang_max", 2.0)))}), 2)


func refresh(state: Dictionary) -> void:
	_state = state
	var on := offered(state)
	page.visible = on
	eaves.visible = on and float(state.get("overhang", -1.0)) >= 0.0 and cut_of(state).is_empty()
	if not on:
		return
	var id: Variant = state.get("selected_id", 0)
	if eaves.visible:
		overhang.show_value(float(state["overhang"]), id)
	var cut := cut_of(state)
	cut_box.visible = not cut.is_empty()
	part_box.visible = cut.is_empty()
	if cut_box.visible:
		var of: Variant = cut.get("id", 0)
		cut_width.show_value(float(cut.get("w", 0.0)), of)
		cut_depth.show_value(float(cut.get("d", 0.0)), of)
		cut_left.show_value(float(cut.get("x", 0.0)), of)
		cut_front.show_value(float(cut.get("z", 0.0)), of)
		cut_base.show_value(int(cut.get("base", 0)) + 1, of)
		cut_floors.show_value(int(cut.get("floors", 1)), of)
		for i in CUT_ROOFS.size():
			if CUT_ROOFS[i][0] == StringName(str(cut.get("roof", ""))):
				cut_roof.select(i)
		return
	var area: Dictionary = state.get("area", {})
	width.show_value(float(area.get("w", 0.0)), id)
	depth.show_value(float(area.get("d", 0.0)), id)
	left.show_value(float(area.get("x", 0.0)), id)
	front.show_value(float(area.get("z", 0.0)), id)
	copies.show_value(_copy_count, id)
	var count := (state.get("selection", []) as Array).size()
	count_line.visible = count > 1
	count_line.text = "%d parts selected%s" % [count, ", grouped" if state.get("grouped", false) else ""]
	var can: Dictionary = state.get("can", {})
	var why: Array[String] = []
	for button: Button in copy_buttons:
		_allow(button, can, "duplicate_mass", why)
	_allow(mirror_x, can, "mirror", why)
	_allow(mirror_z, can, "mirror", why)
	var grouped := bool(state.get("grouped", false))
	# One part alone has nothing to group with, so the button stays away.
	group.visible = grouped or count > 1
	group.text = "Ungroup" if grouped else "Group"
	group.tooltip_text = "Move these parts one by one again" if grouped else "Move and copy these parts together"
	if group.visible:
		_allow(group, can, "ungroup" if grouped else "group", why)
	# With one of several selected, say how a second one joins it.
	if count == 1 and int(state.get("parts", 1)) > 1 and can.has("group"):
		why.append(str(can["group"]))
	reasons.visible = not why.is_empty()
	reasons.text = "\n".join(why)


# --- sending ----------------------------------------------------------------------


func _area(key: String, value: float, of: Variant) -> void:
	if _same(of, _state.get("selected_id")):
		request.call(&"set_area", {key: value})


func _cut(key: String, value: Variant, of: Variant) -> void:
	if _same(of, cut_of(_state).get("id")):
		request.call(&"set_cut", {key: value})


func _mirror(axis: StringName) -> void:
	request.call(&"mirror", {"axis": axis, "copy": twin.button_pressed})


static func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b


## A refused action is off, and says why once, in words as well as a tooltip.
func _allow(button: Button, can: Dictionary, action: String, why: Array[String]) -> void:
	var reason := str(can.get(action, ""))
	button.disabled = not reason.is_empty()
	if button.disabled:
		button.tooltip_text = reason
		if not why.has(reason):
			why.append(reason)


# --- construction -----------------------------------------------------------------


func _box(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	return box


func _row(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	parent.add_child(row)
	return row


func _action(row: Control, text: String, tip: String, pressed: Callable) -> Button:
	var button: Button = make_button.call(text, tip, pressed, "")
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(button)
	return button


func _field(parent: Control, title: String, step: float, on_value: Callable, decimals: int = 1) -> NumberField:
	var field := NumberField.new()
	parent.add_child(field)
	field.setup(title, step, decimals, make_button)
	field.committed.connect(on_value)
	return field


func _heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.theme_type_variation = &"TrackedLabel"
	label.text = text.to_upper()
	parent.add_child(label)


func _note(parent: Control) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"NumericLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 200
	parent.add_child(label)
	return label
