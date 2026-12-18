class_name CreatorTemplatesPanel
extends VBoxContainer
## BC6.3 — the Templates tab surface (lane H).
##
## Browse the library, open a design, choose an elevation (a facade variant),
## flip its openings between Shared and Custom, and pick a colorway swatch.
## Switching a variant or a colorway never touches the draft: it sends one named
## intent and the session decides what the next gesture uses.
##
## Every button is one of DESIGN.md's frozen template intents:
##   open_template, select_variant, select_colorway, duplicate_variant,
##   set_opening_layout, save_template. The Community pool has its own panel and
##   receives `pool_requested`, which the HUD forwards on the approved action bus.
##
## Data keys, all optional:
##   rows          Array[Dictionary]  TemplateLibrary.list_templates() browse rows
##   selected_id   StringName         the open template
##   variant_id    StringName         the chosen elevation
##   colorway_id   StringName         the chosen colorway
##   layout        StringName         shared | custom
##   can_save      bool
##   can_duplicate bool
##   dirty         bool
##   empty_text    String             replaces the default empty sentence

signal intent_requested(action: StringName, payload: Dictionary)
signal pool_requested()

const LAYOUT_SHARED := &"shared"
const LAYOUT_CUSTOM := &"custom"
const BODY_WIDTH := 300.0

var _data: Dictionary = {}
var _rows: Array[Dictionary] = []
var _selected_id: StringName = &""
var _variant_id: StringName = &""
var _colorway_id: StringName = &""
var _layout: StringName = &""

var _empty: Label = null
var _browse_caption: Label = null
var _browse_row: HFlowContainer = null
var _browse_buttons: Dictionary = {}
var _summary: Label = null
var _variant_caption: Label = null
var _variant_row: HFlowContainer = null
var _variant_buttons: Dictionary = {}
var _layout_caption: Label = null
var _layout_row: HFlowContainer = null
var _layout_buttons: Dictionary = {}
var _colorway_caption: Label = null
var _colorway_row: HFlowContainer = null
var _colorway_buttons: Dictionary = {}
var _hint: Label = null
var _action_row: HFlowContainer = null
var _save_button: Button = null
var _duplicate_button: Button = null
var _pool_button: Button = null
var _built := false
var _browse_signature_value := "<unset>"
var _variant_signature_value := "<unset>"
var _colorway_signature_value := "<unset>"


func _enter_tree() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)


## One refresh from the snapshot's `templates` block. An empty `rows` list still
## shows the empty state, because a connected session with no saved designs is a
## different thing from no Templates wiring at all.
func apply(data: Dictionary) -> void:
	_ensure_built()
	_data = data.duplicate(true)
	_rows = _parse_rows(_data.get("rows", []))
	_selected_id = StringName(str(_data.get("selected_id", &"")))
	_variant_id = StringName(str(_data.get("variant_id", &"")))
	_colorway_id = StringName(str(_data.get("colorway_id", &"")))
	_layout = StringName(str(_data.get("layout", &"")))
	visible = not _data.is_empty()
	if not visible:
		return
	_sync_empty()
	_sync_browse()
	_sync_summary()
	_sync_variants()
	_sync_layouts()
	_sync_colorways()
	_sync_actions()


## True when a session publishes template rows. Named apart from Object's own
## `is_connected(signal, callable)` so the panel never shadows an engine method.
func is_library_connected() -> bool:
	return visible and not _data.is_empty()


func get_template_count() -> int:
	return _rows.size()


func get_template_button(template_id: StringName) -> Button:
	_ensure_built()
	return _browse_buttons.get(template_id) as Button


func get_variant_button(variant_id: StringName) -> Button:
	_ensure_built()
	return _variant_buttons.get(variant_id) as Button


func get_layout_button(layout: StringName) -> Button:
	_ensure_built()
	return _layout_buttons.get(layout) as Button


func get_colorway_button(colorway_id: StringName) -> Button:
	_ensure_built()
	return _colorway_buttons.get(colorway_id) as Button


func get_save_button() -> Button:
	_ensure_built()
	return _save_button


func get_duplicate_button() -> Button:
	_ensure_built()
	return _duplicate_button


func get_pool_button() -> Button:
	_ensure_built()
	return _pool_button


func get_empty_text() -> String:
	_ensure_built()
	return _empty.text if _empty != null else ""


func get_summary_text() -> String:
	_ensure_built()
	return _summary.text if _summary != null else ""


func get_hint_text() -> String:
	_ensure_built()
	return _hint.text if _hint != null else ""


## A template browse row by id. Reads the row shape BC4.3 publishes, so a session
## can forward TemplateLibrary.list_templates() without reshaping it.
func get_row(template_id: StringName) -> Dictionary:
	for row in _rows:
		if StringName(str(row.get("template_id", &""))) == template_id:
			return row
	return {}


## The row this panel has selected, or the first one. A publish without a
## selected_id still shows a usable surface, and the press on a row selects it.
func selected_row() -> Dictionary:
	var found := get_row(_selected_id)
	if not found.is_empty():
		return found
	return _rows[0] if not _rows.is_empty() else {}


func get_variant_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in _variants_of(selected_row()):
		out.append(StringName(str(raw.get("variant_id", &""))))
	return out


func get_colorway_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in _colorways_of(selected_row()):
		out.append(StringName(str(raw.get("colorway_id", &""))))
	return out


# --- sync -------------------------------------------------------------------

func _sync_empty() -> void:
	_empty.visible = _rows.is_empty()
	_empty.text = str(_data.get("empty_text", "")).strip_edges()
	if _empty.text.is_empty():
		_empty.text = (
			"No saved designs yet. Build a shell, then choose Save to Library "
			+ "to reuse it here."
		)


func _sync_browse() -> void:
	_browse_caption.visible = not _rows.is_empty()
	_browse_row.visible = not _rows.is_empty()
	var signature := _browse_signature()
	if signature != _browse_signature_value:
		_browse_signature_value = signature
		for child in _browse_row.get_children():
			_browse_row.remove_child(child)
			child.queue_free()
		_browse_buttons.clear()
		for row in _rows:
			var template_id := StringName(str(row.get("template_id", &"")))
			if template_id == &"":
				continue
			var button := _pill(
				"Template_%s" % str(template_id),
				_template_label(row),
				"Open %s" % _template_label(row)
			)
			button.pressed.connect(_on_template_pressed.bind(template_id))
			_browse_row.add_child(button)
			_browse_buttons[template_id] = button
	_sync_browse_selection()


func _sync_browse_selection() -> void:
	for id in _browse_buttons:
		var button := _browse_buttons[id] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(id) == _selected_id)


func _sync_summary() -> void:
	var row := selected_row()
	if row.is_empty():
		_summary.text = ""
		_summary.visible = false
		return
	var variants := _variants_of(row)
	var colorways := _colorways_of(row)
	_summary.visible = true
	_summary.text = "%s · %d %s · %d %s" % [
		_template_label(row),
		variants.size(),
		"elevation" if variants.size() == 1 else "elevations",
		colorways.size(),
		"colorway" if colorways.size() == 1 else "colorways",
	]
	if bool(row.get("stock_only", false)):
		_summary.text += " · stock design"


func _sync_variants() -> void:
	var variants := _variants_of(selected_row())
	_variant_caption.visible = not variants.is_empty()
	_variant_row.visible = not variants.is_empty()
	var signature := _variant_signature()
	if signature != _variant_signature_value:
		_variant_signature_value = signature
		for child in _variant_row.get_children():
			_variant_row.remove_child(child)
			child.queue_free()
		_variant_buttons.clear()
		for raw in variants:
			var variant_id := StringName(str(raw.get("variant_id", &"")))
			if variant_id == &"":
				continue
			var label_text := str(raw.get("name", "")).strip_edges()
			if label_text.is_empty():
				label_text = CreatorCatalog.humanize(variant_id)
			var detail := _variant_detail(raw)
			var button := _pill("Variant_%s" % str(variant_id), label_text, detail)
			button.pressed.connect(_on_variant_pressed.bind(variant_id))
			_variant_row.add_child(button)
			_variant_buttons[variant_id] = button
	_sync_variant_selection()


func _sync_variant_selection() -> void:
	for id in _variant_buttons:
		var button := _variant_buttons[id] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(id) == _variant_id)


## Shared is the default (DESIGN.md). A variant-less design shows the pair
## disabled: there is no layout to choose without an elevation.
func _sync_layouts() -> void:
	var has_variant := _variant_id != &"" or not _variants_of(selected_row()).is_empty()
	_layout_caption.visible = not _rows.is_empty()
	_layout_row.visible = not _rows.is_empty()
	for layout in [LAYOUT_SHARED, LAYOUT_CUSTOM]:
		if not _layout_buttons.has(layout):
			var button := _pill("Layout_%s" % str(layout), String(layout).capitalize(), _layout_hint(layout))
			button.pressed.connect(_on_layout_pressed.bind(layout))
			_layout_row.add_child(button)
			_layout_buttons[layout] = button
	for layout in _layout_buttons:
		var button := _layout_buttons[layout] as Button
		if button == null:
			continue
		button.disabled = not has_variant
		button.set_pressed_no_signal(StringName(layout) == _active_layout())


func _sync_colorways() -> void:
	var colorways := _colorways_of(selected_row())
	_colorway_caption.visible = not colorways.is_empty()
	_colorway_row.visible = not colorways.is_empty()
	var signature := _colorway_signature(colorways)
	if signature != _colorway_signature_value:
		_colorway_signature_value = signature
		for child in _colorway_row.get_children():
			_colorway_row.remove_child(child)
			child.queue_free()
		_colorway_buttons.clear()
		for raw in colorways:
			var colorway_id := StringName(str(raw.get("colorway_id", &"")))
			if colorway_id == &"":
				continue
			var label_text := str(raw.get("name", "")).strip_edges()
			if label_text.is_empty():
				label_text = CreatorCatalog.humanize(colorway_id)
			var hex := _colorway_hex(raw)
			var button: Button
			if hex.is_empty():
				button = _pill("Colorway_%s" % str(colorway_id), label_text, "Choose the %s colorway" % label_text)
			else:
				button = _swatch(
					"Colorway_%s" % str(colorway_id),
					Color.from_string(hex, Tokens.PEARL_200),
					label_text
				)
			button.pressed.connect(_on_colorway_pressed.bind(colorway_id))
			_colorway_row.add_child(button)
			_colorway_buttons[colorway_id] = button
	_sync_colorway_selection()


func _sync_colorway_selection() -> void:
	for id in _colorway_buttons:
		var button := _colorway_buttons[id] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(id) == _colorway_id)


func _sync_actions() -> void:
	var has_row := not selected_row().is_empty()
	_save_button.disabled = not bool(_data.get("can_save", true))
	_duplicate_button.disabled = not has_row or not bool(_data.get("can_duplicate", true))
	_duplicate_button.visible = has_row
	var dirty := bool(_data.get("dirty", false))
	_save_button.text = "Save changes" if dirty else "Save to Library"
	_hint.text = _hint_copy()
	_hint.visible = not _hint.text.is_empty()
	# The row stays even with an empty library: its Save button is the one the
	# empty-state copy points at, and the pool is worth reaching before a design
	# exists. Duplicate needs a row and hides itself.
	_action_row.visible = true


func _hint_copy() -> String:
	if _rows.is_empty():
		return ""
	if _variant_id == &"" and get_variant_ids().size() > 1:
		return "Pick an elevation to switch roof, facade and openings."
	if _active_layout() == LAYOUT_CUSTOM:
		return "Custom openings start from a copy; switching to Shared parks them."
	return "Switching a style keeps your draft."


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_empty = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	add_child(_empty)

	_browse_caption = _label("LIBRARY", Tokens.FS_MICRO, Tokens.INK_800)
	_browse_caption.theme_type_variation = &"TrackedLabel"
	add_child(_browse_caption)
	_browse_row = _flow()
	add_child(_browse_row)

	_summary = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	add_child(_summary)

	_variant_caption = _label("ELEVATION", Tokens.FS_MICRO, Tokens.INK_800)
	_variant_caption.theme_type_variation = &"TrackedLabel"
	add_child(_variant_caption)
	_variant_row = _flow()
	add_child(_variant_row)

	_layout_caption = _label("OPENINGS", Tokens.FS_MICRO, Tokens.INK_800)
	_layout_caption.theme_type_variation = &"TrackedLabel"
	add_child(_layout_caption)
	_layout_row = _flow()
	add_child(_layout_row)

	_colorway_caption = _label("COLORWAY", Tokens.FS_MICRO, Tokens.INK_800)
	_colorway_caption.theme_type_variation = &"TrackedLabel"
	add_child(_colorway_caption)
	_colorway_row = _flow()
	add_child(_colorway_row)

	_hint = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	add_child(_hint)

	_action_row = _flow()
	add_child(_action_row)
	_save_button = _pill("TemplatesSave", "Save to Library", "Save this design to the library", false)
	_save_button.theme_type_variation = &"PillButton"
	_save_button.pressed.connect(_on_save_pressed)
	_action_row.add_child(_save_button)
	_duplicate_button = _pill(
		"TemplatesDuplicate",
		"Duplicate elevation",
		"Save a copy of this elevation under a new name",
		false
	)
	_duplicate_button.pressed.connect(_on_duplicate_pressed)
	_action_row.add_child(_duplicate_button)
	_pool_button = _pill(
		"TemplatesPool",
		"Community pool…",
		"Choose which designs automatic growth may build",
		false
	)
	_pool_button.pressed.connect(_on_pool_pressed)
	_action_row.add_child(_pool_button)
	visible = false


func _flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	return flow


func _pill(node_name: String, text: String, tooltip: String, toggle: bool = true) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.tooltip_text = tooltip
	button.toggle_mode = toggle
	button.theme_type_variation = &"PillButton"
	button.custom_minimum_size.y = 26.0
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	return button


func _swatch(node_name: String, color: Color, label_text: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = ""
	button.tooltip_text = "%s colorway" % label_text
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(30.0, 26.0)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(7)
	box.set_border_width_all(1)
	box.border_color = Tokens.LINE_STRONG
	button.add_theme_stylebox_override("normal", box)
	var press := box.duplicate() as StyleBoxFlat
	press.border_width_left = 3
	press.border_width_top = 3
	press.border_width_right = 3
	press.border_width_bottom = 3
	press.border_color = Tokens.INK_900
	button.add_theme_stylebox_override("pressed", press)
	button.add_theme_stylebox_override("hover_pressed", press)
	var focus := StyleBoxFlat.new()
	focus.set_corner_radius_all(7)
	focus.set_border_width_all(2)
	focus.border_color = Tokens.BLUE_500
	focus.bg_color = Color(1, 1, 1, 0)
	button.add_theme_stylebox_override("focus", focus)
	return button


# --- handlers ---------------------------------------------------------------

func _on_template_pressed(template_id: StringName) -> void:
	_selected_id = template_id
	_sync_browse_selection()
	_sync_summary()
	_sync_variants()
	_sync_layouts()
	_sync_colorways()
	_sync_actions()
	intent_requested.emit(&"open_template", {"template_id": template_id})


func _on_variant_pressed(variant_id: StringName) -> void:
	_variant_id = variant_id
	_sync_variant_selection()
	_sync_layouts()
	_sync_actions()
	intent_requested.emit(&"select_variant", {
		"template_id": _selected_id,
		"variant_id": variant_id,
	})


func _on_layout_pressed(layout: StringName) -> void:
	_layout = layout
	_sync_layouts()
	_sync_actions()
	intent_requested.emit(&"set_opening_layout", {
		"template_id": _selected_id,
		"variant_id": _variant_id,
		"layout": layout,
	})


func _on_colorway_pressed(colorway_id: StringName) -> void:
	_colorway_id = colorway_id
	_sync_colorway_selection()
	intent_requested.emit(&"select_colorway", {
		"template_id": _selected_id,
		"colorway_id": colorway_id,
	})


func _on_save_pressed() -> void:
	intent_requested.emit(&"save_template", {})


func _on_duplicate_pressed() -> void:
	intent_requested.emit(&"duplicate_variant", {
		"template_id": _selected_id,
		"variant_id": _variant_id,
	})


func _on_pool_pressed() -> void:
	pool_requested.emit()


# --- helpers ----------------------------------------------------------------

func _active_layout() -> StringName:
	if _layout != LAYOUT_SHARED and _layout != LAYOUT_CUSTOM:
		return LAYOUT_SHARED
	return _layout


func _layout_hint(layout: StringName) -> String:
	if layout == LAYOUT_CUSTOM:
		return "Custom openings start from a deep copy and move independently"
	return "Shared openings follow the template's own positions"


func _template_label(row: Dictionary) -> String:
	var label_text := str(row.get("name", "")).strip_edges()
	if not label_text.is_empty():
		return label_text
	var template_id := StringName(str(row.get("template_id", &"")))
	return CreatorCatalog.humanize(template_id)


func _variant_detail(raw: Dictionary) -> String:
	var parts: Array[String] = []
	var roof := str(raw.get("roof", "")).strip_edges()
	var facade := str(raw.get("facade", "")).strip_edges()
	var layout := str(raw.get("layout", "")).strip_edges()
	if not roof.is_empty():
		parts.append("%s roof" % roof)
	if not facade.is_empty():
		parts.append("%s facade" % facade)
	if not layout.is_empty():
		parts.append("%s openings" % layout)
	return " · ".join(parts) if not parts.is_empty() else "Elevation"


func _variants_of(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = row.get("variants", [])
	if not (raw is Array):
		return out
	for entry in raw as Array:
		if entry is Dictionary:
			out.append(entry)
	return out


func _colorways_of(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = row.get("colorways", [])
	if not (raw is Array):
		return out
	for entry in raw as Array:
		if entry is Dictionary:
			out.append(entry)
	return out


## A colorway's own swatch, when the producer sends one. BC4.3's row carries slot
## names only, so the panel falls back to a named pill rather than guessing a colour.
func _colorway_hex(raw: Dictionary) -> String:
	for key in ["color", "swatch", "hex"]:
		var hex := str(raw.get(key, "")).strip_edges()
		if not hex.is_empty():
			return hex
	return ""


func _parse_rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (value is Array):
		return out
	for entry in value as Array:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var template_id := StringName(str(row.get("template_id", row.get("id", &""))))
		if template_id == &"":
			continue
		var copy: Dictionary = row.duplicate(true)
		copy["template_id"] = template_id
		out.append(copy)
	return out


func _browse_signature() -> String:
	var parts: Array[String] = []
	for row in _rows:
		parts.append("%s|%s|%d|%d|%d" % [
			str(row.get("template_id", &"")),
			_template_label(row),
			_variants_of(row).size(),
			_colorways_of(row).size(),
			int(bool(row.get("stock_only", false))),
		])
	return "\n".join(parts)


func _variant_signature() -> String:
	var parts: Array[String] = [str(_selected_id)]
	for raw in _variants_of(selected_row()):
		parts.append("%s|%s|%s" % [
			str(raw.get("variant_id", &"")),
			str(raw.get("name", "")),
			_variant_detail(raw),
		])
	return "\n".join(parts)


func _colorway_signature(colorways: Array[Dictionary]) -> String:
	var parts: Array[String] = [str(_selected_id)]
	for raw in colorways:
		parts.append("%s|%s|%s" % [
			str(raw.get("colorway_id", &"")),
			str(raw.get("name", "")),
			_colorway_hex(raw),
		])
	return "\n".join(parts)


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _wrapped_label(text: String, variation: StringName, font_size: int, color: Color) -> Label:
	var label := _label(text, font_size, color)
	if variation != &"":
		label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size = Vector2(BODY_WIDTH, 0.0)
	return label
