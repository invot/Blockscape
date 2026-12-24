extends PanelContainer
## The card of the selected deck, porch or balcony (BM7.3): its preset, what is
## wrong with it, size and cover, posts and rails, access, and a finish for every
## part. With nothing selected it lists those that lost their wall. It only reads
## the snapshot and sends actions (BM7.1 interface).

const FinishRows := preload("res://ui/build_mode/bm7_3_h/finish_rows.gd")
const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const MenuFit := preload("res://ui/build_mode/bm8_4_h/menu_fit.gd")
const TrellisPlanting := preload("res://ui/build_mode/bm8_4_h/trellis_planting.gd")
const WIDTH := 260.0
## Property groups per tab, in order.
const TABS := [
	["shape", "Shape", ["size", "cover"]], ["frame", "Frame", ["posts", "rails"]],
	["access", "Access", ["access"]], ["finish", "Finish", []],
]

var make_button: Callable
var request: Callable
var preview := Callable()
var clear_preview := Callable()

var title: Label = null
var price: Label = null
var preset_menu: OptionButton = null
var issues: VBoxContainer = null
var tab_row: HBoxContainer = null
var tabs: Dictionary = {} ## id -> [button, page]
var rows: Dictionary = {} ## property id -> {"box", "control", "why", "kind", "reading"}
var finish: FinishRows = null
var drag_hint: Label = null
var planting: TrellisPlanting = null
var actions: HFlowContainer = null
var scroll: ScrollContainer = null
var lost: VBoxContainer = null
var _rule: HSeparator = null
var _pages: VBoxContainer = null
var _head: VBoxContainer = null
var _tab := "shape"
var _signature := ""
var _issue_signature := ""
var _data: Dictionary = {}
var _id := 0


## What the card shows for this state: &"selected", &"lost" or nothing.
static func mode_of(state: Dictionary) -> StringName:
	if not (state.get("attachment", {}) as Dictionary).is_empty():
		return &"selected"
	for row: Dictionary in state.get("attachments", []):
		if str(row.get("status", "ok")) == "lost":
			return &"lost"
	return &""


func build() -> void:
	name = "AttachPanel"
	theme_type_variation = &"CardPanel"
	visible = false
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	add_child(outer)
	_head = VBoxContainer.new()
	_head.add_theme_constant_override("separation", 4)
	outer.add_child(_head)
	title = Label.new()
	title.theme_type_variation = &"DisplayLabel"
	title.clip_text = true
	_head.add_child(title)
	price = Label.new()
	price.theme_type_variation = &"NumericLabel"
	_head.add_child(price)
	preset_menu = OptionButton.new()
	preset_menu.theme_type_variation = &"PillButton"
	preset_menu.focus_mode = Control.FOCUS_NONE
	preset_menu.tooltip_text = "Another kind of the same, keeping its place and materials"
	preset_menu.item_selected.connect(func(index: int) -> void:
		request.call(&"set_attachment_preset", {"value": preset_menu.get_item_metadata(index)}))
	_head.add_child(preset_menu)
	MenuFit.attach(preset_menu)
	issues = VBoxContainer.new()
	issues.add_theme_constant_override("separation", 4)
	_head.add_child(issues)
	tab_row = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	outer.add_child(tab_row)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	_pages = VBoxContainer.new()
	_pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A part that opens makes the page taller; the card follows.
	_pages.minimum_size_changed.connect(_fit_later)
	scroll.add_child(_pages)
	for spec: Array in TABS:
		var id: String = spec[0]
		var tab: Button = make_button.call(spec[1], "%s of this one" % spec[1],
			func() -> void: show_tab(id), "")
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		tab_row.add_child(tab)
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 6)
		page.custom_minimum_size.x = WIDTH
		_pages.add_child(page)
		tabs[id] = [tab, page]
	finish = FinishRows.new()
	finish.make_button = make_button
	finish.request = request
	finish.preview = preview
	finish.clear_preview = clear_preview
	finish.build()
	(tabs["finish"][1] as Control).add_child(finish)
	planting = TrellisPlanting.new()
	planting.make_button = make_button
	planting.request = request
	planting.build()
	_pages.add_child(planting)
	lost = VBoxContainer.new()
	lost.add_theme_constant_override("separation", 6)
	_pages.add_child(lost)
	drag_hint = _note(outer, "Drag its dots in the view: size, height and steps.")
	_rule = HSeparator.new()
	outer.add_child(_rule)
	actions = HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	outer.add_child(actions)
	_small(actions, "Reset", "Size, choices and materials back to the preset",
		func() -> void: request.call(&"reset_attachment", {"what": "all"}), "ti-arrow-back-up").name = "reset"
	_small(actions, "Remove", "Take it down (Del)",
		func() -> void: request.call(&"remove_attachment", {}), "ti-trash").name = "remove"
	show_tab(_tab)


func show_tab(id: String) -> void:
	_tab = id
	for key: String in tabs:
		(tabs[key][0] as Button).set_pressed_no_signal(key == id)
		(tabs[key][1] as Control).visible = key == id and tab_row.visible
	if drag_hint != null:
		drag_hint.visible = tab_row.visible and id != "finish"
	if scroll != null:
		scroll.scroll_vertical = 0
	_fit_later()


func refresh(state: Dictionary) -> void:
	var mode := mode_of(state)
	var selected := mode == &"selected"
	_data = state.get("attachment", {})
	planting.refresh(state)
	preset_menu.visible = selected
	price.visible = selected
	tab_row.visible = selected
	drag_hint.visible = selected
	actions.visible = selected
	_rule.visible = selected
	issues.visible = selected
	lost.visible = mode == &"lost"
	for key: String in tabs:
		(tabs[key][1] as Control).visible = selected and key == _tab
	if mode == &"lost":
		_show_lost(state.get("attachments", []))
	if not selected:
		_id = 0
		_fit_later()
		return
	if int(_data.get("id", 0)) != _id:
		_id = int(_data.get("id", 0))
		finish.open_slot = ""
		scroll.scroll_vertical = 0
	price.text = "Costs %s  ·  %.1f m²" % [HudFormat.format_money_whole(int(_data.get("cost_cents", 0))),
		float(_data.get("area_m2", 0.0))]
	_show_presets(state.get("attachment_presets", []))
	# The menu under the title names the preset; the title then names only the kind.
	title.text = (str(_data.get("type", "")).capitalize() if preset_menu.visible else str(_data.get("label", ""))) + _size_of(_data)
	_show_issues(_data.get("issues", []))
	_show_properties(_data.get("properties", []))
	finish.refresh(_data, state.get("paints", []))
	show_tab_quietly()
	drag_hint.text = "Drag its dots in the view: size and height." if str(_data.get("type", "")) == "trellis" \
		else "Drag its dots in the view: size, height and steps."
	drag_hint.visible = _tab != "finish"
	_fit_later()


func show_tab_quietly() -> void:
	for key: String in tabs:
		(tabs[key][0] as Button).set_pressed_no_signal(key == _tab)


static func _size_of(data: Dictionary) -> String:
	var values: Dictionary = {}
	for row: Dictionary in data.get("properties", []):
		values[str(row["id"])] = row.get("value")
	if not values.has("width_m") or not values.has("depth_m"):
		return ""
	return "  ·  %.1f × %.1f m" % [float(values["width_m"]), float(values["depth_m"])]


func _show_presets(presets: Array) -> void:
	var same := presets.filter(func(row: Dictionary) -> bool: return str(row["type"]) == str(_data.get("type", "")))
	preset_menu.visible = same.size() > 1
	var ids := same.map(func(row: Dictionary) -> String: return str(row["id"]))
	if str(ids) != str(preset_menu.get_meta("ids", [])):
		preset_menu.set_meta("ids", ids)
		preset_menu.clear()
		for row: Dictionary in same:
			preset_menu.add_item(str(row["label"]))
			preset_menu.set_item_metadata(preset_menu.item_count - 1, StringName(str(row["id"])))
	preset_menu.select(ids.find(str(_data.get("preset", ""))))


func _show_issues(list: Array) -> void:
	var signature := str([_id, list])
	if signature == _issue_signature:
		return
	_issue_signature = signature
	_clear(issues)
	for issue: Dictionary in list:
		_issue(issues, issue, _id)


func _issue(parent: Control, issue: Dictionary, id: int) -> void:
	var line := Feedback.line(parent)
	var words := str(issue.get("reason", ""))
	var remedy := str(issue.get("remedy", ""))
	if not remedy.is_empty():
		words += " " + remedy
	Feedback.show_line(line, Feedback.FAILURE if str(issue.get("severity", "")) == "blocking" else Feedback.WARNING, words)
	var label := line.get_node("Text") as Label
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH - 24.0
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	if str(issue.get("code", "")) == "attachment_lost":
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		parent.add_child(flow)
		var move := _small(flow, "Move", "Put it on the best wall there is",
			func() -> void: request.call(&"move_attachment", {"id": id, "rehost": true}))
		move.name = "move"
		var away := _small(flow, "Remove", "Take it out of the design",
			func() -> void: request.call(&"remove_attachment", {"id": id}))
		away.name = "remove_lost"
		# The card of a selected one has its own Remove below.
		away.visible = lost.visible


func _show_lost(list: Array) -> void:
	title.text = "Without a wall"
	_clear(lost)
	for row: Dictionary in list:
		if str(row.get("status", "")) != "lost":
			continue
		var issue := {"code": "attachment_lost", "severity": "advisory",
			"reason": "%s: the wall it stood on is gone." % row.get("label", ""),
			"remedy": "Move it or remove it."}
		for given: Dictionary in row.get("issues", []):
			if str(given.get("code", "")) == "attachment_lost":
				issue = given
		_issue(lost, issue, int(row.get("id", 0)))


func _show_properties(properties: Array) -> void:
	var signature := str([_id, properties.map(func(row: Dictionary) -> Array:
		return [row["id"], row.get("group"), row.get("kind"), row.get("min"), row.get("max"), row.get("options", [])])])
	if signature != _signature:
		_signature = signature
		_rebuild(properties)
	for row: Dictionary in properties:
		_show_value(row)
	for spec: Array in TABS:
		if spec[0] == "finish":
			continue
		var has := properties.any(func(row: Dictionary) -> bool: return str(row.get("group", "")) in spec[2])
		(tabs[spec[0]][0] as Button).visible = has
		if not has and _tab == spec[0]:
			_tab = "shape"


func _rebuild(properties: Array) -> void:
	rows.clear()
	for spec: Array in TABS:
		if spec[0] == "finish":
			continue
		var page: VBoxContainer = tabs[spec[0]][1]
		_clear(page)
		for group: String in spec[2]:
			for row: Dictionary in properties:
				if str(row.get("group", "")) == group:
					_add_property(page, row)


func _add_property(parent: Control, row: Dictionary) -> void:
	var id := str(row["id"])
	var kind := str(row.get("kind", "slider"))
	var box := VBoxContainer.new()
	box.name = "property_" + id
	box.add_theme_constant_override("separation", 1)
	parent.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var label := Label.new()
	label.text = str(row.get("label", id.capitalize()))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	head.add_child(label)
	var reading: Label = null
	var control: Control
	match kind:
		"toggle":
			var toggle := CheckButton.new()
			toggle.focus_mode = Control.FOCUS_NONE
			toggle.toggled.connect(func(on: bool) -> void: _change(id, on))
			head.add_child(toggle)
			control = toggle
		"select":
			var menu := OptionButton.new()
			menu.theme_type_variation = &"PillButton"
			menu.focus_mode = Control.FOCUS_NONE
			menu.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
			menu.custom_minimum_size.x = 130
			for option: Dictionary in row.get("options", []):
				menu.add_item(str(option.get("label", option["id"])))
				menu.set_item_metadata(menu.item_count - 1, option["id"])
			menu.item_selected.connect(func(index: int) -> void: _change(id, menu.get_item_metadata(index)))
			head.add_child(menu)
			MenuFit.attach(menu)
			control = menu
		"stepper":
			var step := float(row.get("step", 1.0))
			var less := _small(head, "", "Less", func() -> void: _step(id, -step), "ti-minus")
			less.name = "less"
			reading = Label.new()
			reading.theme_type_variation = &"NumericStrong"
			head.add_child(reading)
			var more := _small(head, "", "More", func() -> void: _step(id, step), "ti-plus")
			more.name = "more"
			control = head
		_:
			reading = Label.new()
			reading.theme_type_variation = &"NumericStrong"
			head.add_child(reading)
			var slider := HSlider.new()
			slider.min_value = float(row.get("min", 0.0))
			slider.max_value = float(row.get("max", 1.0))
			slider.step = float(row.get("step", 0.1))
			slider.focus_mode = Control.FOCUS_NONE
			slider.value_changed.connect(func(value: float) -> void: _change(id, value))
			slider.drag_started.connect(func() -> void: request.call(&"begin_stroke", {}))
			slider.drag_ended.connect(func(_changed: bool) -> void: request.call(&"end_stroke", {}))
			box.add_child(slider)
			control = slider
	rows[id] = {"box": box, "control": control, "kind": kind, "reading": reading, "why": _note(box, "")}


func _show_value(row: Dictionary) -> void:
	var id := str(row["id"])
	if not rows.has(id):
		return
	var held: Dictionary = rows[id]
	var enabled := bool(row.get("enabled", true))
	var why := str(row.get("why", ""))
	var control: Control = held["control"]
	var value: Variant = row.get("value")
	var reading: Label = held["reading"]
	if reading != null:
		reading.text = text_of(row)
	match str(held["kind"]):
		"toggle":
			var toggle := control as CheckButton
			toggle.set_pressed_no_signal(bool(value))
			toggle.disabled = not enabled
		"select":
			var menu := control as OptionButton
			for i in menu.item_count:
				if str(menu.get_item_metadata(i)) == str(value):
					menu.select(i)
			menu.disabled = not enabled
		"stepper":
			(control.get_node("less") as Button).disabled = not enabled or float(value) <= float(row.get("min", -INF))
			(control.get_node("more") as Button).disabled = not enabled or float(value) >= float(row.get("max", INF))
		_:
			var slider := control as HSlider
			slider.set_value_no_signal(float(value))
			slider.editable = enabled
	(held["box"] as Control).tooltip_text = why
	var note := held["why"] as Label
	note.text = why
	note.visible = not enabled and not why.is_empty()


static func text_of(row: Dictionary) -> String:
	var value: Variant = row.get("value")
	var unit := str(row.get("unit", ""))
	if value is bool:
		return "On" if value else "Off"
	var number := float(value)
	# A place along an edge is a share of it.
	if unit.is_empty() and float(row.get("step", 1.0)) < 1.0:
		return "%d %%" % roundi(number * 100.0)
	var text := "%.2f" % number if unit == "m" else str(roundi(number))
	return text if unit.is_empty() else "%s %s" % [text, unit]


func _change(id: String, value: Variant) -> void:
	request.call(&"set_attachment", {"key": id, "value": value})


func _step(id: String, by: float) -> void:
	for row: Dictionary in _data.get("properties", []):
		if str(row["id"]) == id:
			_change(id, clampf(float(row["value"]) + by, float(row.get("min", -INF)), float(row.get("max", INF))))


## As tall as what it holds; past `room` the middle scrolls.
func fit(room: float) -> void:
	scroll.custom_minimum_size.y = 0.0
	var chrome := get_combined_minimum_size().y
	scroll.custom_minimum_size.y = clampf(_pages.get_combined_minimum_size().y, 0.0, maxf(0.0, room - chrome))
	size = Vector2(size.x, 0.0)


var _fit_queued := false


func _fit_later() -> void:
	if not _fit_queued and is_inside_tree():
		_fit_queued = true
		# A method, not a lambda: a panel freed first drops the call quietly.
		_fit_queued_now.call_deferred()


func _fit_queued_now() -> void:
	_fit_queued = false
	fit(float(get_meta("room", 600.0)))


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _note(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"NumericLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH
	label.text = text
	label.visible = not text.is_empty()
	parent.add_child(label)
	return label


func _small(parent: Control, text: String, tip: String, pressed: Callable, icon: String = "") -> Button:
	var button: Button = make_button.call(text, tip, pressed, icon)
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	parent.add_child(button)
	return button
