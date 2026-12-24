extends "res://ui/build_mode/bm8_4_h/side_card.gd"
## The Garden card (BM8.4): climbing plants, trellises and pruning, with the way
## to mixed planting on the ground. It reads the session snapshot and sends the
## actions of the BM8.5 interface.

signal mixed_planting

const TABS := [[&"climbers", "Climbers"], [&"trellises", "Trellises"], [&"prune", "Pruning"]]
const STATUS_WORDS := {"moved": "moved to fit", "lost": "lost its support", "pending": "loading"}
const PRUNE_MODES := [["cut", "Prune", "Drag over a plant to cut it back"],
	["grow", "Grow back", "Drag over a cut to let it grow again"]]
const RADIUS := {"min": 0.1, "max": 1.5, "step": 0.05, "default": 0.35}

var tab := &"climbers"
var tab_buttons: Dictionary = {}
var tab_pages: Dictionary = {}
var species_buttons: Dictionary = {}
var trellis_buttons: Dictionary = {}
var mode_buttons: Dictionary = {}
var planted: HFlowContainer = null
var trellises: HFlowContainer = null
var brush: HSlider = null
var brush_reading: Label = null
var mixed: Button = null
var _species_box: HFlowContainer = null
var _preset_box: HFlowContainer = null
var _plant_hint: Label = null
var _trellis_hint: Label = null
var _planted_heading: Label = null
var _built_heading: Label = null
var _signature := ""
var _tool := &""
var _mode := "cut"


## The card belongs to the Garden tools and to a trellis being placed. An older
## session offers no climbers and gets no card.
static func offered(state: Dictionary) -> bool:
	if not state.has("climber_species") or bool(state.get("templates_open", false)):
		return false
	# The pruning tool keeps its brush size in reach even over a selected plant.
	if state.get("tool", &"") != &"prune" and not (state.get("climber", {}) as Dictionary).is_empty():
		return false
	return state.get("tool", &"") in [&"garden", &"climber", &"prune"] or placing_trellis(state)


static func placing_trellis(state: Dictionary) -> bool:
	return state.get("tool", &"") == &"attach" and str(state.get("attachment_tool", "")).begins_with("trellis")


func build() -> void:
	name = "GardenPanel"
	build_frame()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	head.add_child(row)
	for spec: Array in TABS:
		var id: StringName = spec[0]
		var button := _small(row, spec[1], "", func() -> void: show_tab(id))
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_buttons[id] = button
		tab_pages[id] = _column(pages)
	_build_climbers(tab_pages[&"climbers"])
	_build_trellises(tab_pages[&"trellises"])
	_build_prune(tab_pages[&"prune"])
	foot.add_child(HSeparator.new())
	mixed = _small(foot, "Mixed planting", "Brush flower patches on the ground; the design is kept as a draft",
		func() -> void: mixed_planting.emit(), "ti-tree")
	show_tab(tab)


func show_tab(id: StringName) -> void:
	tab = id
	for key: StringName in tab_pages:
		(tab_buttons[key] as Button).set_pressed_no_signal(key == id)
		(tab_pages[key] as Control).visible = key == id
	if scroll != null:
		scroll.scroll_vertical = 0
	fit_later()


func refresh(state: Dictionary) -> void:
	var tool: StringName = state.get("tool", &"select")
	if placing_trellis(state):
		tool = &"trellis"
	if tool != _tool:
		_tool = tool
		var wanted: StringName = {&"climber": &"climbers", &"trellis": &"trellises", &"prune": &"prune"}.get(tool, tab)
		if wanted != tab:
			show_tab(wanted)
	var species: Array = state.get("climber_species", [])
	var presets: Array = (state.get("attachment_presets", []) as Array).filter(
		func(row: Dictionary) -> bool: return str(row.get("type", "")) == "trellis")
	var plants: Array = state.get("climbers", [])
	var built: Array = (state.get("attachments", []) as Array).filter(_is_trellis)
	var signature := str([species, presets, plants, built])
	if signature != _signature:
		_signature = signature
		_rebuild(species, presets, plants, built)
		fit_later()
	var armed_species := str(state.get("climber_tool", "")) if tool == &"climber" else ""
	for id: String in species_buttons:
		(species_buttons[id] as Button).set_pressed_no_signal(id == armed_species)
	var armed_preset := str(state.get("attachment_tool", "")) if tool == &"trellis" else ""
	for id: String in trellis_buttons:
		(trellis_buttons[id] as Button).set_pressed_no_signal(id == armed_preset)
	_plant_hint.text = "Click a support to plant it. Esc leaves." if not armed_species.is_empty() \
		else "Pick a plant, then click a wall, trellis or post."
	_trellis_hint.text = "Drag out its size, or click a wall or the ground. Esc leaves." \
		if not armed_preset.is_empty() else "Pick a shape, then click a wall or open ground."
	var prune: Dictionary = state.get("prune", {})
	_mode = str(prune.get("mode", _mode))
	for id: String in mode_buttons:
		(mode_buttons[id] as Button).set_pressed_no_signal(tool == &"prune" and id == _mode)
	var radius := float(prune.get("radius_m", brush.value))
	brush.set_value_no_signal(radius)
	brush_reading.text = "%.2f m" % radius


static func _is_trellis(row: Dictionary) -> bool:
	return str(row.get("type", "")) == "trellis" or str(row.get("preset", "")).begins_with("trellis")


func _build_climbers(page: VBoxContainer) -> void:
	_species_box = _flow(page)
	_plant_hint = _note(page, "")
	_planted_heading = _overline(page, "PLANTED")
	planted = _flow(page)


func _build_trellises(page: VBoxContainer) -> void:
	_preset_box = _flow(page)
	_trellis_hint = _note(page, "")
	_built_heading = _overline(page, "BUILT")
	trellises = _flow(page)


func _build_prune(page: VBoxContainer) -> void:
	var row := _flow(page)
	for spec: Array in PRUNE_MODES:
		var id: String = spec[0]
		var button := _small(row, spec[1], spec[2], func() -> void: _arm_prune(id, brush.value))
		button.toggle_mode = true
		button.name = id
		mode_buttons[id] = button
	var line := HBoxContainer.new()
	page.add_child(line)
	var label := Label.new()
	label.text = "Brush size"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	line.add_child(label)
	brush_reading = Label.new()
	brush_reading.theme_type_variation = &"NumericStrong"
	line.add_child(brush_reading)
	brush = HSlider.new()
	brush.min_value = RADIUS["min"]
	brush.max_value = RADIUS["max"]
	brush.step = RADIUS["step"]
	brush.value = RADIUS["default"]
	brush.focus_mode = Control.FOCUS_NONE
	brush.value_changed.connect(func(value: float) -> void: _arm_prune(_mode, value))
	page.add_child(brush)
	brush_reading.text = "%.2f m" % brush.value
	_note(page, "Only plants are cut. Walls, trellises and posts stay as they are.")


func _arm_prune(mode: String, radius: float) -> void:
	_mode = mode
	send(&"set_prune_tool", {"mode": mode, "radius_m": radius})


func _rebuild(species: Array, presets: Array, plants: Array, built: Array) -> void:
	clear(_species_box)
	species_buttons.clear()
	for row: Dictionary in species:
		var id := str(row["id"])
		var button := _small(_species_box, str(row.get("label", id.capitalize())),
			"Needs a trellis or post" if bool(row.get("needs_support", true)) else "Holds on to bare walls",
			func() -> void: send(&"set_climber_tool", {"species": id}))
		button.toggle_mode = true
		button.name = id
		species_buttons[id] = button
	clear(_preset_box)
	trellis_buttons.clear()
	for row: Dictionary in presets:
		var id := str(row["id"])
		var button := _small(_preset_box, str(row.get("label", id.capitalize())), str(row.get("hint", "")),
			func() -> void: send(&"set_attachment_tool", {"preset": StringName(id)}))
		button.toggle_mode = true
		button.name = id
		button.mouse_entered.connect(func() -> void:
			if preview.is_valid():
				preview.call(&"add_attachment", {"preset": StringName(id)}))
		button.mouse_exited.connect(_end_preview)
		trellis_buttons[id] = button
	_show_rows(planted, plants, &"select_climber", "plant")
	_planted_heading.visible = planted.visible
	_show_rows(trellises, built, &"select_attachment", "built")
	_built_heading.visible = trellises.visible


## What is there already, so one that lost its support can still be picked.
func _show_rows(box: HFlowContainer, rows: Array, action: StringName, prefix: String) -> void:
	clear(box)
	for row: Dictionary in rows:
		var id: Variant = row.get("id")
		var words: String = STATUS_WORDS.get(str(row.get("status", "ok")), "")
		var text := str(row.get("label", ""))
		var on := str(row.get("host_label", ""))
		var button := _small(box, "%s%s" % [text, "" if words.is_empty() else " · " + words],
			"Select it" if on.is_empty() else "Select it (%s)" % on,
			func() -> void: send(action, {"value": id}))
		button.name = "%s_%s" % [prefix, id]
		if not words.is_empty():
			button.add_theme_color_override("font_color", Color("8a5200"))
	box.visible = box.get_child_count() > 0


func _end_preview() -> void:
	if clear_preview.is_valid():
		clear_preview.call()
