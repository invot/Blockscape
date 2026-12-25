extends RefCounted
## Style selection and customisation in the contextual panel (BM2.4): the scope
## switch, the illustrated families, one row per choice the session offers, and the
## actions on them. It only reads the snapshot and sends actions (BM2.2 interface).

const Styles := preload("res://assets/build-mode/styles/style_manifest.gd")

const SCOPES := [
	[&"building", "Building", "Change every section of the building"],
	[&"part", "Section", "Change only the selected section"],
	[&"surface", "Surface", "Change one wall bay or roof: click it in the view"],
]
const SCOPE_NAMES := {&"building": "the whole building", &"part": "this section", &"surface": "this surface"}
## Which tab holds which choice; anything new lands under Exterior.
const FIELD_TABS := {
	"roof": &"roof", "pitch": &"roof", "gables": &"roof", "roof_finish": &"roof", "drainage": &"roof",
	"wall": &"finish", "trim": &"finish", "accent": &"finish", "frame": &"finish", "foundation": &"finish",
}
const STATE_NAMES := {
	"auto": "Automatic", "custom": "Your choice", "locked": "Locked", "off": "Hidden", "mixed": "Mixed",
}
## The icon set has no padlock. White, so the theme colour tints it.
const LOCK_SVG := '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#ffffff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 11h14v10H5z"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>'
const HIDDEN := &"__hidden"
## Small enough that all ten show at 1280x720 with every name on whole words.
const CARD := Vector2(84, 76)
const CARD_PICTURE := 48

## `make_button.call(text, tip, pressed, icon)` and `request.call(action, payload)`.
var make_button: Callable
var request: Callable
## Shows and takes back a preview; either may be unset.
var preview := Callable()
var clear_preview := Callable()

var scope_box: VBoxContainer = null
var cards_box: VBoxContainer = null
var actions_box: VBoxContainer = null
## Family id -> card button.
var cards: Dictionary = {}
## Field -> {"row", "state", "lock", "restore", "control", "kind"}.
var rows: Dictionary = {}
var scope_buttons: Dictionary = {}
var surface_line: Label = null
var summary: Label = null
var shuffle: Button = null
var customize: Button = null
var match_button: Button = null
var lock: Button = null
var unlock: Button = null
var restore: Button = null

var _pages: Dictionary = {} ## tab id -> VBoxContainer of choice rows
var _empty_lines: Dictionary = {}
var _signature := ""
var _state: Dictionary = {}


## Whether the session speaks the style interface at all.
static func offered(state: Dictionary) -> bool:
	return not (state.get("families", []) as Array).is_empty()


## A design with a family is customised through choice rows; an old look keeps
## the Wave 1 controls.
static func has_family(state: Dictionary) -> bool:
	return offered(state) and not (state.get("choices", []) as Array).is_empty()


func build_scope(parent: Control) -> void:
	scope_box = VBoxContainer.new()
	scope_box.add_theme_constant_override("separation", 2)
	parent.add_child(scope_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	scope_box.add_child(row)
	for spec: Array in SCOPES:
		var id: StringName = spec[0]
		var button: Button = make_button.call(spec[1], spec[2],
			func() -> void: request.call(&"set_scope", {"value": id}), "")
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
		scope_buttons[id] = button
	surface_line = _note(scope_box)


func build_cards(parent: Control) -> void:
	cards_box = VBoxContainer.new()
	cards_box.add_theme_constant_override("separation", 6)
	parent.add_child(cards_box)


## The choice rows of one tab sit in their own box inside its page.
func build_page(tab: StringName, parent: Control) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	parent.add_child(box)
	_pages[tab] = box


func build_actions(parent: Control, show_tab: Callable) -> void:
	actions_box = VBoxContainer.new()
	actions_box.add_theme_constant_override("separation", 4)
	parent.add_child(actions_box)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	actions_box.add_child(flow)
	shuffle = make_button.call("Shuffle", "", func() -> void: _act(&"shuffle"), "ti-sparkles")
	customize = make_button.call("Customize", "Choose materials and details by hand",
		func() -> void: show_tab.call(first_tab_with_rows()), "ti-pencil")
	match_button = make_button.call("Match selection", "", func() -> void: _act(&"match_selection"), "")
	lock = make_button.call("Lock",
		"Keep what is shown now through shuffles, resizing and new styles",
		func() -> void: _act(&"lock"), "")
	unlock = make_button.call("Unlock", "Let locked details change again",
		func() -> void: _act(&"unlock"), "")
	restore = make_button.call("Restore automatic", "", func() -> void: _act(&"restore_automatic"), "")
	for button: Button in [shuffle, customize, match_button, lock, unlock, restore]:
		flow.add_child(button)
	summary = _note(actions_box)


func first_tab_with_rows() -> StringName:
	for tab: StringName in [&"finish", &"exterior", &"roof"]:
		for field: String in rows:
			if FIELD_TABS.get(field, &"exterior") == tab:
				return tab
	return &"finish"


## Update in place; rows are rebuilt only when what they offer changes, so a held
## slider and an open menu survive a refresh. Nothing here sends a request.
func refresh(state: Dictionary) -> void:
	_state = state
	var on := offered(state)
	scope_box.visible = on
	cards_box.visible = on
	actions_box.visible = on
	if not on:
		_rebuild_rows([])
		return
	_show_scope(state)
	_show_cards(state)
	var choices: Array = state.get("choices", [])
	var signature := str(choices.map(func(row: Dictionary) -> Array:
		return [row["field"], row.get("kind"), row.get("can_hide", false),
			(row.get("options", []) as Array).map(func(o: Dictionary) -> Variant: return o["id"])]))
	if signature != _signature:
		_signature = signature
		_rebuild_rows(choices)
	for row: Dictionary in choices:
		_show_row(row)
	for tab: StringName in _empty_lines:
		var line: Label = _empty_lines[tab]
		line.visible = has_family(state) and not _has_rows(tab)
	_show_actions(state)


func _show_scope(state: Dictionary) -> void:
	var scope: StringName = state.get("scope", &"building")
	for id: StringName in scope_buttons:
		(scope_buttons[id] as Button).set_pressed_no_signal(id == scope)
	(scope_buttons[&"part"] as Button).disabled = (state.get("selected", {}) as Dictionary).is_empty()
	var surface: Dictionary = state.get("surface", {})
	surface_line.visible = scope == &"surface"
	surface_line.text = "Click a wall or roof in the view." if surface.is_empty() \
		else "Selected: %s" % surface.get("label", "")


# --- families -------------------------------------------------------------------


func _show_cards(state: Dictionary) -> void:
	var families: Array = state.get("families", [])
	if families.map(func(f: Dictionary) -> StringName: return f["id"]) != cards.keys():
		_rebuild_cards(families)
	var current: StringName = state.get("family", &"")
	for id: StringName in cards:
		(cards[id] as Button).set_pressed_no_signal(id == current)


func _rebuild_cards(families: Array) -> void:
	for child in cards_box.get_children():
		cards_box.remove_child(child)
		child.queue_free()
	cards.clear()
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 3)
	cards_box.add_child(grid)
	for family: Dictionary in families:
		var id: StringName = family["id"]
		var label: String = family.get("label", String(id).capitalize())
		var card: Button = make_button.call(label, "%s style" % label,
			func() -> void: _act(&"set_family", {"value": id}), "")
		card.toggle_mode = true
		card.custom_minimum_size = CARD
		card.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.clip_text = true
		card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		card.add_theme_constant_override("icon_max_width", CARD_PICTURE)
		var art := art_for(id)
		# Without art the card keeps its name and a house mark.
		card.icon = art if art != null else Icons.get_icon(&"ti-home")
		card.set_meta("fallback_art", art == null)
		_hover(card, &"set_family", {"value": id})
		grid.add_child(card)
		_narrow_padding(card)
		cards[id] = card


## The pill's side padding would break a long family name in the middle.
func _narrow_padding(card: Button) -> void:
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var box := card.get_theme_stylebox(state).duplicate() as StyleBox
		box.content_margin_left = 2
		box.content_margin_right = 2
		box.content_margin_top = 2
		box.content_margin_bottom = 2
		card.add_theme_stylebox_override(state, box)


## The flat swatch, until the toolbar has drawn the family's sample house.
func art_for(id: StringName) -> Texture2D:
	return Styles.preview(id)


func _hover(control: Control, action: StringName, payload: Dictionary) -> void:
	control.mouse_entered.connect(func() -> void:
		if preview.is_valid() and not (control is BaseButton and (control as BaseButton).disabled):
			preview.call(action, _scoped(payload)))
	control.mouse_exited.connect(func() -> void:
		if clear_preview.is_valid():
			clear_preview.call())


# --- choices --------------------------------------------------------------------


func _rebuild_rows(choices: Array) -> void:
	if choices.is_empty():
		_signature = ""
	rows.clear()
	_empty_lines.clear()
	for tab: StringName in _pages:
		var box: VBoxContainer = _pages[tab]
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	for row: Dictionary in choices:
		var field: String = row["field"]
		var tab: StringName = FIELD_TABS.get(field, &"exterior")
		if _pages.has(tab):
			_add_row(_pages[tab], tab, row)
	if choices.is_empty():
		return
	for tab: StringName in _pages:
		var line := _note(_pages[tab])
		line.text = "Nothing to change here for this surface."
		_empty_lines[tab] = line


func _has_rows(tab: StringName) -> bool:
	for field: String in rows:
		if FIELD_TABS.get(field, &"exterior") == tab:
			return true
	return false


func _add_row(parent: Control, tab: StringName, row: Dictionary) -> void:
	var field: String = row["field"]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	parent.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	box.add_child(head)
	var label: String = row.get("label", field.capitalize())
	var name_label := Label.new()
	name_label.theme_type_variation = &"TrackedLabel"
	# The tab already says "Roof"; its row does not say it again.
	name_label.text = "SHAPE" if label.to_lower() == String(tab) else label.to_upper()
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	var lock_button: Button = make_button.call("", "", func() -> void: _toggle_lock(field), "")
	lock_button.toggle_mode = true
	_lock_art(lock_button)
	head.add_child(lock_button)
	var restore_button: Button = make_button.call("", "Back to automatic",
		func() -> void: _act(&"restore_automatic", {"field": field}), "ti-arrow-back-up")
	head.add_child(restore_button)
	var kind := str(row.get("kind", "choice"))
	var control: Control
	match kind:
		"material":
			control = _swatches(field, row.get("options", []))
		"range":
			control = _slider(field)
		"toggle":
			var toggle := CheckButton.new()
			toggle.text = "Shown"
			toggle.focus_mode = Control.FOCUS_NONE
			toggle.toggled.connect(func(on: bool) -> void:
				_act(&"choose", {"field": field, "value": _row_value(field)} if on
					else {"field": field, "value": _row_value(field), "state": "off"}))
			control = toggle
		_:
			control = _menu(field, row)
	box.add_child(control)
	# Under the control, where a long material name has the panel's width.
	var state_label := _note(box)
	box.move_child(state_label, 1)
	rows[field] = {"row": box, "state": state_label, "lock": lock_button,
		"restore": restore_button, "control": control, "kind": kind}


## Drawn white, so it takes the colour of the words beside it, selected or not.
func _lock_art(button: Button) -> void:
	var image := Image.new()
	if image.load_svg_from_string(LOCK_SVG) != OK:
		button.text = "Lock"
		return
	button.icon = ImageTexture.create_from_image(image)
	button.add_theme_constant_override("icon_max_width", 16)
	for state in ["icon_normal_color", "icon_hover_color"]:
		button.add_theme_color_override(state, Tokens.TEXT_900)
	for state in ["icon_pressed_color", "icon_hover_pressed_color"]:
		button.add_theme_color_override(state, Tokens.PEARL_0)


func _menu(field: String, row: Dictionary) -> OptionButton:
	var menu := OptionButton.new()
	menu.theme_type_variation = &"PillButton"
	menu.focus_mode = Control.FOCUS_NONE
	for option: Dictionary in row.get("options", []):
		menu.add_item(option.get("label", String(option["id"]).capitalize()))
		menu.set_item_metadata(menu.item_count - 1, option["id"])
	if bool(row.get("can_hide", false)):
		menu.add_item("Hidden")
		menu.set_item_metadata(menu.item_count - 1, HIDDEN)
	menu.item_selected.connect(func(index: int) -> void:
		var id: Variant = menu.get_item_metadata(index)
		if id is StringName and id == HIDDEN:
			_act(&"choose", {"field": field, "value": _row_value(field), "state": "off"})
		else:
			_act(&"choose", {"field": field, "value": id}))
	return menu


func _slider(field: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	var reading := Label.new()
	reading.name = "Reading"
	box.add_child(reading)
	var slider := HSlider.new()
	slider.name = "Slider"
	slider.min_value = float(_state.get("pitch_min", 15.0))
	slider.max_value = float(_state.get("pitch_max", 60.0))
	slider.step = 1.0
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value: float) -> void:
		_act(&"choose", {"field": field, "value": value}))
	slider.drag_started.connect(func() -> void: request.call(&"begin_stroke", {}))
	slider.drag_ended.connect(func(_changed: bool) -> void: request.call(&"end_stroke", {}))
	box.add_child(slider)
	return box


func _swatches(field: String, options: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 5)
	for option: Dictionary in options:
		var id: StringName = option["id"]
		var button := Button.new()
		button.custom_minimum_size = Vector2(26, 26)
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = option.get("label", String(id).capitalize())
		button.set_meta("id", id)
		button.set_meta("color", option.get("color", Color.WHITE))
		paint_swatch(button, false)
		button.pressed.connect(func() -> void: _act(&"choose", {"field": field, "value": id}))
		_hover(button, &"choose", {"field": field, "value": id})
		flow.add_child(button)
	return flow


## The chosen swatch is told apart by a thick ring and a tick, not by colour.
static func paint_swatch(button: Button, chosen: bool) -> void:
	if button.has_meta("chosen") and button.get_meta("chosen") == chosen:
		return # Its colour never changes: a refresh repaints only the two that swapped.
	var color: Color = button.get_meta("color")
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(13)
	box.set_border_width_all(3 if chosen else 1)
	box.border_color = Tokens.INK_900 if chosen else Tokens.LINE_STRONG
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(state, box)
	button.text = "✓" if chosen else ""
	var ink := Tokens.INK_900 if color.get_luminance() > 0.45 else Tokens.PEARL_0
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, ink)
	button.set_meta("chosen", chosen)


func _row_data(field: String) -> Dictionary:
	for row: Dictionary in _state.get("choices", []):
		if row["field"] == field:
			return row
	return {}


func _row_value(field: String) -> Variant:
	return _row_data(field).get("value")


func _show_row(row: Dictionary) -> void:
	var field: String = row["field"]
	if not rows.has(field):
		return
	var held: Dictionary = rows[field]
	var state := str(row.get("state", "auto"))
	var value: Variant = row.get("value")
	var names := str(STATE_NAMES.get(state, state.capitalize()))
	var label := held["state"] as Label
	label.text = names
	var locked := state == "locked"
	var lock_button := held["lock"] as Button
	lock_button.set_pressed_no_signal(locked)
	lock_button.tooltip_text = "Locked. Press to unlock." if locked else "Lock this choice"
	(held["restore"] as Button).visible = state in ["custom", "locked", "off", "mixed"]
	var control: Control = held["control"]
	match str(held["kind"]):
		"material":
			for button: Button in control.get_children():
				paint_swatch(button, state != "mixed" and String(button.get_meta("id")) == str(value))
				if button.get_meta("chosen"):
					label.text = "%s · %s" % [button.tooltip_text, names]
		"range":
			var mixed := state == "mixed" or value == null
			var slider := control.get_node("Slider") as HSlider
			if not mixed:
				slider.set_value_no_signal(float(value))
			(control.get_node("Reading") as Label).text = "Pitch varies" if mixed \
				else "%d°" % roundi(float(value))
		"toggle":
			var toggle := control as CheckButton
			toggle.set_pressed_no_signal(state != "off")
			toggle.text = "Hidden" if state == "off" else "Shown"
		_:
			var menu := control as OptionButton
			var wanted := String(HIDDEN) if state == "off" else str(value)
			var found := -1
			for i in menu.item_count:
				if state != "mixed" and str(menu.get_item_metadata(i)) == wanted:
					found = i
			menu.select(found)
			if found < 0:
				menu.text = "Mixed"


func _toggle_lock(field: String) -> void:
	_act(&"unlock" if str(_row_data(field).get("state")) == "locked" else &"lock", {"field": field})


# --- actions --------------------------------------------------------------------


func _show_actions(state: Dictionary) -> void:
	var scope: StringName = state.get("scope", &"building")
	var where: String = SCOPE_NAMES.get(scope, "the whole building")
	var family := has_family(state)
	var counts: Dictionary = state.get("counts", {})
	var custom := int(counts.get("custom", 0))
	var locked := int(counts.get("locked", 0))
	var no_surface: bool = scope == &"surface" and (state.get("surface", {}) as Dictionary).is_empty()
	shuffle.tooltip_text = "New automatic details for %s (X). Your choices and locks stay." % where
	shuffle.disabled = no_surface
	for button: Button in [customize, match_button, lock, restore]:
		button.visible = family
	unlock.visible = family and locked > 0
	customize.disabled = no_surface
	lock.disabled = no_surface
	unlock.disabled = no_surface
	match_button.disabled = scope == &"building" or no_surface
	match scope:
		&"part":
			match_button.tooltip_text = "Make the other sections look like this one. Locked details stay."
		&"surface":
			match_button.tooltip_text = "Give the other bays of this wall the same opening. Locked bays stay."
		_:
			match_button.tooltip_text = "Pick Section or Surface first: there is nothing to copy from the whole building."
	# A locked detail goes only when that very detail is selected.
	restore.disabled = no_surface or (custom == 0 and not (scope == &"surface" and locked > 0))
	restore.tooltip_text = "Nothing in %s was set by hand." % where if restore.disabled \
		else "Drop your own choices in %s. Locked ones stay unless a surface is selected." % where
	if not family:
		summary.text = "This design keeps its original look. Pick a style to customize more."
	elif custom == 0 and locked == 0:
		summary.text = "All automatic in %s." % where
	else:
		summary.text = "%d your choice, %d locked in %s. Shuffle keeps them." % [custom, locked, where]


func _scoped(payload: Dictionary) -> Dictionary:
	var out := payload.duplicate()
	out["scope"] = _state.get("scope", &"building")
	return out


func _act(action: StringName, payload: Dictionary = {}) -> void:
	request.call(action, _scoped(payload))


func _note(parent: Control) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"NumericLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 60
	parent.add_child(label)
	return label
