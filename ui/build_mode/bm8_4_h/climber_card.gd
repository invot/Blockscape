extends "res://ui/build_mode/bm8_4_h/side_card.gd"
## The selected climbing plant (BM8.4): another species, bloom colour, how far it
## grows, pruning, reset and removal, and what to do when its support is gone.

const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const MenuFit := preload("res://ui/build_mode/bm8_4_h/menu_fit.gd")
## The order of the controls; species and bloom have their own.
const ORDER := ["coverage", "height_m", "spread_m", "maturity", "density", "direction"]
const LABELS := {"coverage": "Coverage", "height_m": "Height", "spread_m": "Spread",
	"maturity": "Maturity", "density": "Density", "direction": "Direction"}
const FULL := {"maturity": 1.0, "coverage": 1.0, "height_m": 0.0, "spread_m": 0.0}
const SWATCH := 26.0

var title: Label = null
var place: Label = null
var species_menu: OptionButton = null
var issues: VBoxContainer = null
var bloom_heading: Label = null
var blooms: HFlowContainer = null
var swatches: Dictionary = {}
var rows: Dictionary = {} ## id -> {"box", "slider", "reading"}
var full: CheckButton = null
var prune_button: Button = null
var restore_button: Button = null
var reset_button: Button = null
var remove_button: Button = null
var close_button: Button = null
var _properties: VBoxContainer = null
var _data: Dictionary = {}
var _species: Array = []
var _id: Variant = 0
var _rows_signature := ""
var _issue_signature := ""
var _bloom_signature := ""


func build() -> void:
	name = "ClimberCard"
	build_frame()
	var top := HBoxContainer.new()
	head.add_child(top)
	title = Label.new()
	title.theme_type_variation = &"DisplayLabel"
	title.clip_text = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	close_button = _small(top, "", "Leave this plant and work on the house again",
		func() -> void: send(&"select_climber", {"value": 0}), "ti-x")
	place = _note(head, "")
	species_menu = OptionButton.new()
	species_menu.theme_type_variation = &"PillButton"
	species_menu.focus_mode = Control.FOCUS_NONE
	species_menu.tooltip_text = "Another plant in the same place"
	species_menu.item_selected.connect(func(index: int) -> void:
		_change("species", species_menu.get_item_metadata(index)))
	head.add_child(species_menu)
	MenuFit.attach(species_menu)
	issues = _column(head)
	bloom_heading = _overline(pages, "BLOOM")
	blooms = _flow(pages)
	_properties = _column(pages)
	full = CheckButton.new()
	full.text = "Show fully grown"
	full.tooltip_text = "A look ahead only; nothing changes"
	full.focus_mode = Control.FOCUS_NONE
	full.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	full.toggled.connect(_show_full)
	pages.add_child(full)
	foot.add_child(HSeparator.new())
	var actions := _flow(foot)
	prune_button = _small(actions, "Prune", "Drag over it to cut it back",
		func() -> void: send(&"set_prune_tool", {"mode": "cut"}))
	restore_button = _small(actions, "Regrow", "Let every cut of this plant grow again",
		func() -> void: send(&"unprune_climber", {"id": _id}))
	reset_button = _small(actions, "Reset", "This plant's growth and colour back to the start; cuts stay",
		_reset, "ti-arrow-back-up")
	remove_button = _small(actions, "Remove", "Take it out (Del)",
		func() -> void: send(&"remove_climber", {"id": _id}), "ti-trash")


func refresh(state: Dictionary) -> void:
	_data = state.get("climber", {})
	if _data.is_empty():
		_forget()
		return
	_species = state.get("climber_species", [])
	if str(_data.get("id", 0)) != str(_id):
		_forget()
		_id = _data.get("id", 0)
		scroll.scroll_vertical = 0
	var lost := str(_data.get("status", "ok")) == "lost"
	var words: Array[String] = []
	if not str(_data.get("host_label", "")).is_empty():
		words.append(("Was on %s" if lost else "On %s") % str(_data["host_label"]).to_lower())
	words.append("No charge while it doesn't grow" if lost
		else "Costs %s" % HudFormat.format_money_whole(int(_data.get("cost_cents", 0))))
	place.text = "  ·  ".join(words)
	_show_species()
	# The menu under the title names the plant; the title then does not.
	title.text = "Climbing plant" if species_menu.visible else str(_data.get("label", ""))
	_show_issues(_data.get("issues", []), lost)
	_show_blooms()
	_show_properties(_data.get("properties", []))
	var growing := not lost
	full.visible = growing
	prune_button.visible = growing
	restore_button.visible = growing
	restore_button.disabled = int(_data.get("pruned", 0)) == 0
	fit_later()


func _forget() -> void:
	if full != null and full.button_pressed:
		full.set_pressed_no_signal(false)
		_show_full(false)
	_id = 0


func _show_species() -> void:
	var ids := _species.map(func(row: Dictionary) -> String: return str(row["id"]))
	if str(ids) != str(species_menu.get_meta("ids", [])):
		species_menu.set_meta("ids", ids)
		species_menu.clear()
		for row: Dictionary in _species:
			species_menu.add_item(str(row.get("label", row["id"])))
			species_menu.set_item_metadata(species_menu.item_count - 1, str(row["id"]))
	species_menu.select(ids.find(str(_data.get("species", ""))))
	species_menu.visible = ids.size() > 1


func _show_blooms() -> void:
	var colours: Array = []
	for row: Dictionary in _species:
		if str(row["id"]) == str(_data.get("species", "")):
			colours = row.get("colours", [])
	var chosen := ""
	for row: Dictionary in _data.get("properties", []):
		if str(row["id"]) == "bloom":
			chosen = str(row.get("value", ""))
	if chosen.is_empty() and not colours.is_empty():
		chosen = str(colours[0]["id"])
	bloom_heading.visible = colours.size() > 1
	blooms.visible = bloom_heading.visible
	var signature := str(colours)
	if signature != _bloom_signature:
		_bloom_signature = signature
		clear(blooms)
		swatches.clear()
		for colour: Dictionary in colours:
			var id := str(colour["id"])
			var button := Button.new()
			button.name = id
			button.focus_mode = Control.FOCUS_NONE
			button.custom_minimum_size = Vector2(SWATCH, SWATCH)
			button.tooltip_text = str(colour.get("label", id.capitalize()))
			button.pressed.connect(func() -> void: _change("bloom", id))
			button.mouse_entered.connect(func() -> void:
				if preview.is_valid():
					preview.call(&"set_climber", {"id": _id, "key": "bloom", "value": id}))
			button.mouse_exited.connect(_end_preview)
			button.set_meta("colour", colour["color"])
			blooms.add_child(button)
			swatches[id] = button
	for id: String in swatches:
		_paint(swatches[id], id == chosen)


static func _paint(button: Button, chosen: bool) -> void:
	for state: String in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = button.get_meta("colour")
		box.set_corner_radius_all(int(SWATCH / 2.0))
		box.set_border_width_all(3 if chosen else 1)
		box.border_color = Tokens.INK_900 if chosen or state == "hover" else Tokens.LINE_STRONG
		button.add_theme_stylebox_override(state, box)


func _show_properties(properties: Array) -> void:
	var by_id: Dictionary = {}
	for row: Dictionary in properties:
		by_id[str(row["id"])] = row
	var signature := str(ORDER.filter(func(id: String) -> bool: return by_id.has(id)).map(func(id: String) -> Array:
		return [id, by_id[id].get("min"), by_id[id].get("max")]))
	if signature != _rows_signature:
		_rows_signature = signature
		clear(_properties)
		rows.clear()
		for id: String in ORDER:
			if by_id.has(id):
				_add_row(by_id[id])
	for id: String in rows:
		var row: Dictionary = by_id[id]
		var held: Dictionary = rows[id]
		var slider: HSlider = held["slider"]
		slider.set_value_no_signal(float(row.get("value", 0.0)))
		slider.editable = bool(row.get("enabled", true))
		(held["box"] as Control).tooltip_text = str(row.get("why", ""))
		(held["reading"] as Label).text = text_of(id, float(row.get("value", 0.0)))


func _add_row(row: Dictionary) -> void:
	var id := str(row["id"])
	var box := _column(_properties)
	box.name = "property_" + id
	box.add_theme_constant_override("separation", 1)
	var line := HBoxContainer.new()
	box.add_child(line)
	var label := Label.new()
	label.text = str(row.get("label", LABELS.get(id, id.capitalize())))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	line.add_child(label)
	var reading := Label.new()
	reading.theme_type_variation = &"NumericStrong"
	line.add_child(reading)
	var slider := HSlider.new()
	slider.min_value = float(row.get("min", 0.0))
	slider.max_value = float(row.get("max", 1.0))
	slider.step = float(row.get("step", 0.05))
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value: float) -> void: _change(id, value))
	slider.drag_started.connect(func() -> void: send(&"begin_stroke"))
	slider.drag_ended.connect(func(_changed: bool) -> void: send(&"end_stroke"))
	box.add_child(slider)
	rows[id] = {"box": box, "slider": slider, "reading": reading}


static func text_of(id: String, value: float) -> String:
	match id:
		"height_m", "spread_m":
			return "As far as it gets" if value <= 0.0 else "%.1f m" % value
		"direction":
			if absf(value) < 0.025:
				return "Up"
			return "%s %d %%" % ["Left" if value < 0.0 else "Right", roundi(absf(value) * 100.0)]
	return "%d %%" % roundi(value * 100.0)


func _show_issues(list: Array, lost: bool) -> void:
	var signature := str([_id, list, lost])
	if signature == _issue_signature:
		return
	_issue_signature = signature
	clear(issues)
	for issue: Dictionary in list:
		var line := Feedback.line(issues)
		var text := ("%s %s" % [issue.get("reason", ""), issue.get("remedy", "")]).strip_edges()
		Feedback.show_line(line, Feedback.FAILURE if str(issue.get("severity", "")) == "blocking" else Feedback.WARNING, text)
		var label := line.get_node("Text") as Label
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = WIDTH - 24.0
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	if lost:
		var move := _small(_flow(issues), "Move", "Put it on the best support there is",
			func() -> void: send(&"move_climber", {"id": _id, "rehost": true}))
		move.name = "move"


func _change(key: String, value: Variant) -> void:
	full.set_pressed_no_signal(false)
	send(&"set_climber", {"id": _id, "key": key, "value": value})


func _reset() -> void:
	var values: Dictionary = {}
	for key: String in ClimberRules.SETTINGS:
		values[key] = ClimberRules.SETTINGS[key]["default"]
	full.set_pressed_no_signal(false)
	send(&"set_climber", {"id": _id, "values": values})


func _show_full(on: bool) -> void:
	if on and preview.is_valid():
		preview.call(&"set_climber", {"id": _id, "values": FULL.duplicate()})
	elif not on:
		_end_preview()


func _end_preview() -> void:
	if full != null and full.button_pressed:
		return
	if clear_preview.is_valid():
		clear_preview.call()
