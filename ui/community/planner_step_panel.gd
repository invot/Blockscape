class_name PlannerStepPanel
extends VBoxContainer
## The step-specific half of the planner's bottom panel (CP3.5). One row of cards and
## one row of controls for the active step; everything it shows comes from the
## snapshot or from the district's grid settings, and every control reports one
## intent. It never mutates the plan.
##
## Built once per (step, control-set) signature and only re-valued otherwise, so a
## stream of quote-only snapshots cannot rebuild it.

signal intent(action: StringName, payload: Dictionary)

const ACCESS_MODES: Array[Dictionary] = [
	{"id": &"road", "label": "Road", "icon": &"ti-road"},
	{"id": &"bike", "label": "Bike", "icon": &"ti-bike"},
	{"id": &"walk", "label": "Walk", "icon": &"ti-walk"},
]

## DESIGN.md §6.6 categories, in the order the mock shows them.
const ZONE_CATEGORIES: Array[Dictionary] = [
	{"id": &"residential", "label": "Residential"},
	{"id": &"commercial", "label": "Commercial"},
	{"id": &"park", "label": "Park"},
	{"id": &"civic", "label": "Civic"},
]

const SNAP_SPEC := {
	"id": &"snap_step_m", "label": "Grid snap", "kind": "select",
	"value": 1.0, "options": ["0.25", "0.5", "1", "2", "5"], "unit": "m",
}
const BRUSH_SPEC := {
	"id": &"brush_width_m", "label": "Brush width", "kind": "slider",
	"value": 20.0, "min_value": 9.0, "max_value": 40.0, "step": 0.5,
	"unit": "m", "show_feet": true,
	"hint": "Lot brush width in metres. Narrower: [ · Wider: ]",
}
const GAP_WIDTH_SPEC := {
	"id": &"gap_width_m", "label": "Gap width", "kind": "slider",
	"value": 6.0, "min_value": 3.0, "max_value": 30.0, "step": 0.5,
	"unit": "m", "show_feet": true,
}
const GAP_KIND_SPEC := {
	"id": &"gap_kind", "label": "Kind", "kind": "select",
	"value": &"green", "options": ["green", "walk", "easement"],
}

## Per-category parameters until CP3.4/CP2.5 publish their own specs. Lot sizes and
## setbacks carry the imperial measure in parentheses (DESIGN.md §3).
const ZONE_DEFAULT_PARAMS := {
	&"residential": [
		{"id": &"lot_width_m", "label": "Lot width", "kind": "slider", "value": 15.2,
			"min_value": 9.1, "max_value": 36.5, "step": 0.1, "unit": "m", "show_feet": true},
		{"id": &"lot_depth_m", "label": "Lot depth", "kind": "slider", "value": 33.5,
			"min_value": 15.2, "max_value": 60.9, "step": 0.5, "unit": "m", "show_feet": true},
		{"id": &"setback_front_m", "label": "Setback", "kind": "slider", "value": 7.6,
			"min_value": 6.1, "max_value": 9.1, "step": 0.1, "unit": "m", "show_feet": true},
	],
	&"commercial": [
		{"id": &"lot_width_m", "label": "Lot width", "kind": "slider", "value": 18.3,
			"min_value": 12.2, "max_value": 45.7, "step": 0.1, "unit": "m", "show_feet": true},
		{"id": &"lot_depth_m", "label": "Lot depth", "kind": "slider", "value": 40.0,
			"min_value": 20.0, "max_value": 80.0, "step": 0.5, "unit": "m", "show_feet": true},
		{"id": &"setback_front_m", "label": "Setback", "kind": "slider", "value": 6.1,
			"min_value": 3.0, "max_value": 12.2, "step": 0.1, "unit": "m", "show_feet": true},
	],
	&"park": [
		{"id": &"canopy_pct", "label": "Canopy", "kind": "slider", "value": 35.0,
			"min_value": 0.0, "max_value": 100.0, "step": 1.0, "unit": "%"},
		{"id": &"path_density", "label": "Trail density", "kind": "slider", "value": 0.8,
			"min_value": 0.0, "max_value": 2.0, "step": 0.1, "unit": "km/ha"},
	],
	&"civic": [
		{"id": &"lot_width_m", "label": "Lot width", "kind": "slider", "value": 45.7,
			"min_value": 20.0, "max_value": 91.4, "step": 0.5, "unit": "m", "show_feet": true},
		{"id": &"lot_depth_m", "label": "Lot depth", "kind": "slider", "value": 60.9,
			"min_value": 30.0, "max_value": 121.9, "step": 0.5, "unit": "m", "show_feet": true},
		{"id": &"expansion_pct", "label": "Reserved", "kind": "slider", "value": 15.0,
			"min_value": 0.0, "max_value": 50.0, "step": 1.0, "unit": "%"},
	],
}

const STEP_HINTS := {
	&"area": "Click the map to place corners. Three corners make a shape.",
	&"access": "Pick a mode, then click the perimeter; or accept the suggestions.",
	&"streets": "Pick a pattern, then drag a node or draw an extra street.",
	&"lots": "Drag a lot line, or place a lot on a frontage.",
	&"gaps_alleys": "Open a gap between lots or turn on rear alleys.",
	&"zones": "Draw a zone inside the community and set its parameters.",
	&"review": "Check the layout and the price, then build it.",
}

var _step: StringName = &""
var _signature := ""
var _builds := 0
var _snapshot: Dictionary = {}
var _active_mode: StringName = &"road"
var _active_category: StringName = &"residential"
var _quote_signature := ""

var _hint: Label = null
var _hint_visible := true
var _review_visible := true
var _lead: HFlowContainer = null
var _rows_line: HFlowContainer = null
var _suggestion_label: Label = null
var _accept_button: Button = null
var _review_label: Label = null
var _quote_box: HBoxContainer = null
var _cards: Dictionary = {}
var _rows: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 2)


## Rebuild only when the step or its control set changed; otherwise just re-value.
func setup(step: StringName, snapshot: Dictionary) -> void:
	_snapshot = snapshot.duplicate(true)
	var next := _signature_for(step, snapshot)
	if _hint == null or next != _signature:
		_signature = next
		_rebuild(step, snapshot)
		_builds += 1
	_apply_values(snapshot)


func get_step() -> StringName:
	return _step


func get_build_count() -> int:
	return _builds


## HV3.1: the planner mounted in the catalog shows the hint once, in its strip.
func set_hint_visible(value: bool) -> void:
	_hint_visible = value
	if _hint != null:
		_hint.visible = value


## The review card beside the panel already lists the issues and the costs.
func set_review_visible(value: bool) -> void:
	_review_visible = value
	if _review_label != null:
		_review_label.visible = value
		_quote_box.visible = value


func get_hint_text() -> String:
	return _hint.text if _hint != null else ""


func get_row(id: StringName) -> PlannerParamRow:
	return _rows.get(id) as PlannerParamRow


func get_row_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in _rows.keys():
		out.append(StringName(str(key)))
	return out


func get_card(card_id: StringName) -> Button:
	return _cards.get(card_id) as Button


func get_suggestion_count_text() -> String:
	return _suggestion_label.text if _suggestion_label != null else ""


func get_accept_button() -> Button:
	return _accept_button


func get_review_summary_text() -> String:
	return _review_label.text if _review_label != null else ""


func get_quote_line_count() -> int:
	return _quote_box.get_child_count() if _quote_box != null else 0


func get_visible_rows() -> int:
	var count := 0
	for key in _rows.keys():
		var row := _rows[key] as PlannerParamRow
		if row != null and row.is_visible_in_tree():
			count += 1
	return count


# --- build ------------------------------------------------------------------

func _signature_for(step: StringName, snapshot: Dictionary) -> String:
	if step == &"zones":
		return "%s|%s" % [String(step), _zone_spec_signature(snapshot)]
	if step == &"access":
		return "%s|%d" % [String(step), _suggestions(snapshot).size()]
	return String(step)


func _rebuild(step: StringName, snapshot: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_cards.clear()
	_rows.clear()
	_suggestion_label = null
	_accept_button = null
	_review_label = null
	_quote_box = null
	_quote_signature = ""
	_step = step
	_active_mode = _mode(snapshot)
	_active_category = _zone_category(snapshot)

	var lead_line := HBoxContainer.new()
	lead_line.name = "StepLead"
	lead_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lead_line.add_theme_constant_override("separation", 8)
	add_child(lead_line)

	_hint = Label.new()
	_hint.name = "StepHint"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.text = str(snapshot.get("hint", STEP_HINTS.get(step, "")))
	_hint.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_hint.add_theme_color_override("font_color", Tokens.INK_800)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint.visible = _hint_visible
	lead_line.add_child(_hint)

	_lead = HFlowContainer.new()
	_lead.name = "StepCards"
	_lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Room to run along the line; without it every card drops to a row of its own.
	_lead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lead.size_flags_stretch_ratio = 3.0
	_lead.add_theme_constant_override("h_separation", 6)
	_lead.add_theme_constant_override("v_separation", 4)
	lead_line.add_child(_lead)

	_rows_line = HFlowContainer.new()
	_rows_line.name = "StepRows"
	_rows_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows_line.add_theme_constant_override("h_separation", 10)
	_rows_line.add_theme_constant_override("v_separation", 4)
	add_child(_rows_line)

	match step:
		&"area":
			_add_row(SNAP_SPEC)
		&"access":
			_build_access(snapshot)
		&"lots":
			_add_row(BRUSH_SPEC)
		&"gaps_alleys":
			_add_row(GAP_WIDTH_SPEC)
			_add_row(GAP_KIND_SPEC)
		&"zones":
			_build_zones(snapshot)
		&"review":
			_build_review()
		_:
			pass
	_rows_line.visible = _rows.size() > 0 or step == &"review"


func _build_access(snapshot: Dictionary) -> void:
	for entry in ACCESS_MODES:
		var mode: StringName = entry.get("id", &"")
		var card := _make_card(
			StringName("Mode_%s" % String(mode)),
			str(entry.get("label", mode)),
			StringName(str(entry.get("icon", &"ti-sign-right"))),
			true
		)
		card.set_meta("mode", mode)
		card.pressed.connect(_on_mode_pressed.bind(mode))
		_lead.add_child(card)
		_cards[StringName("mode_%s" % String(mode))] = card
	_suggestion_label = _label("", Tokens.FS_MICRO)
	_suggestion_label.name = "SuggestionCount"
	_lead.add_child(_suggestion_label)
	_accept_button = _text_button("Accept all", "Add every suggested access point")
	_accept_button.name = "AcceptAll"
	_accept_button.pressed.connect(_on_accept_all)
	_lead.add_child(_accept_button)
	# The quickest way on leads the step, so a short window never hides it under the modes.
	_lead.move_child(_accept_button, 0)
	_lead.move_child(_suggestion_label, 0)


func _build_zones(snapshot: Dictionary) -> void:
	for entry in ZONE_CATEGORIES:
		var category: StringName = entry.get("id", &"")
		var card := _make_card(
			StringName("Category_%s" % String(category)),
			str(entry.get("label", category)),
			&"ti-square",
			true
		)
		card.pressed.connect(_on_category_pressed.bind(category))
		_lead.add_child(card)
		_cards[category] = card
	# Every category's rows are built once and only the active category's are shown,
	# so choosing a category never rebuilds (and never frees the button being pressed).
	for entry in ZONE_CATEGORIES:
		var category: StringName = entry.get("id", &"")
		for spec in _zone_specs(snapshot, category):
			_add_row(spec)


func _build_review() -> void:
	_review_label = _label("", Tokens.FS_CAPTION)
	_review_label.name = "ReviewSummary"
	_lead.add_child(_review_label)
	_quote_box = HBoxContainer.new()
	_quote_box.name = "ReviewQuote"
	_quote_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quote_box.add_theme_constant_override("separation", 12)
	_rows_line.add_child(_quote_box)
	set_review_visible(_review_visible)


func _add_row(spec: Dictionary) -> void:
	var id := StringName(str(spec.get("id", &"")))
	if id == &"":
		return
	var row := PlannerParamRow.new()
	row.name = "Row_%s" % String(id)
	row.setup(spec)
	row.changed.connect(_on_row_changed)
	_rows_line.add_child(row)
	_rows[id] = row


# --- values -----------------------------------------------------------------

func _apply_values(snapshot: Dictionary) -> void:
	if _hint != null:
		var hint := str(snapshot.get("hint", ""))
		_hint.text = hint if not hint.is_empty() else str(STEP_HINTS.get(_step, ""))
	match _step:
		&"area":
			_set_row_value(&"snap_step_m", GridManager.snap_increment)
		&"access":
			_apply_access(snapshot)
		&"lots":
			_set_row_value(&"brush_width_m", _param(snapshot, &"brush_width_m", 20.0))
		&"gaps_alleys":
			_set_row_value(&"gap_width_m", _param(snapshot, &"gap_width_m", 6.0))
			_set_row_value(&"gap_kind", _param(snapshot, &"gap_kind", &"green"))
		&"zones":
			_apply_zones(snapshot)
		&"review":
			_apply_review(snapshot)
		_:
			pass


func _apply_access(snapshot: Dictionary) -> void:
	_active_mode = _mode(snapshot)
	for entry in ACCESS_MODES:
		var mode: StringName = entry.get("id", &"")
		var card := _cards.get(StringName("mode_%s" % String(mode))) as Button
		if card != null:
			card.set_pressed_no_signal(_active_mode == mode)
	var count := _suggestions(snapshot).size()
	if _suggestion_label != null:
		_suggestion_label.text = "%d suggested access %s" % [count, "point" if count == 1 else "points"]
		_suggestion_label.add_theme_color_override(
			"font_color", Tokens.TEXT_900 if count > 0 else Tokens.TEXT_500
		)
		_suggestion_label.visible = count > 0
	if _accept_button != null:
		_accept_button.disabled = count <= 0
		_accept_button.visible = count > 0


func _apply_zones(snapshot: Dictionary) -> void:
	_active_category = _zone_category(snapshot)
	for entry in ZONE_CATEGORIES:
		var category: StringName = entry.get("id", &"")
		var card := _cards.get(category) as Button
		if card != null:
			card.set_pressed_no_signal(_active_category == category)
		for spec in _zone_specs(snapshot, category):
			var id := StringName(str((spec as Dictionary).get("id", &"")))
			var row := _rows.get(id) as PlannerParamRow
			if row == null:
				continue
			row.visible = category == _active_category
			_set_row_value(id, _param(snapshot, id, (spec as Dictionary).get("value")))


func _apply_review(snapshot: Dictionary) -> void:
	var issues: Array = []
	var raw_issues: Variant = snapshot.get("issues", [])
	if raw_issues is Array:
		issues = raw_issues
	var blocking := 0
	var advisory := 0
	for entry in issues:
		if not entry is Dictionary:
			continue
		# Same rule as the Review card and ValidationGates.advisory_groups: only
		# `advisory` rows are advisories; `info` housekeeping is neither.
		var severity := String(str((entry as Dictionary).get("severity", "advisory")))
		if severity == "blocking":
			blocking += 1
		elif severity == "advisory":
			advisory += 1
	if _review_label != null:
		_review_label.text = "%d blocking · %d advisory" % [blocking, advisory]
		_review_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_refresh_quote(snapshot)


func _refresh_quote(snapshot: Dictionary) -> void:
	if _quote_box == null:
		return
	var quote: Dictionary = {}
	var raw_quote: Variant = snapshot.get("quote", {})
	if raw_quote is Dictionary:
		quote = raw_quote
	var items: Array = []
	var raw_items: Variant = quote.get("items", [])
	if raw_items is Array:
		items = raw_items
	var signature := "%d|%d" % [int(quote.get("total_cents", 0)), items.size()]
	for entry in items:
		if entry is Dictionary:
			signature += "|%s:%d" % [
				str((entry as Dictionary).get("label", "")), int((entry as Dictionary).get("cents", 0))
			]
	if signature == _quote_signature:
		return
	_quote_signature = signature
	for child in _quote_box.get_children():
		_quote_box.remove_child(child)
		child.queue_free()
	var total := 0
	for entry in items:
		if not entry is Dictionary:
			continue
		var row: Dictionary = entry
		var cents := int(row.get("cents", 0))
		total += cents
		_quote_box.add_child(_quote_chip(str(row.get("label", "Item")), cents))
	if items.is_empty():
		total = int(quote.get("total_cents", 0))
	_quote_box.add_child(_quote_chip("Total", total, true))


func _quote_chip(label: String, cents: int, strong: bool = false) -> Label:
	var text := _label(
		"%s %s" % [label, HudFormat.format_money_whole(cents)],
		Tokens.FS_CAPTION if strong else Tokens.FS_MICRO
	)
	text.add_theme_color_override("font_color", Tokens.INK_900 if strong else Tokens.INK_800)
	return text


# --- helpers ----------------------------------------------------------------

func _set_row_value(id: StringName, value: Variant) -> void:
	var row := _rows.get(id) as PlannerParamRow
	if row != null and value != null:
		row.set_value(value)


func _param(snapshot: Dictionary, id: StringName, fallback: Variant) -> Variant:
	var params: Variant = snapshot.get("params", {})
	if params is Dictionary:
		var data: Dictionary = params
		if data.has(id):
			return data.get(id)
		if data.has(String(id)):
			return data.get(String(id))
	return fallback


func _mode(snapshot: Dictionary) -> StringName:
	var value := StringName(str(_param(snapshot, &"access_mode", &"road")))
	for entry in ACCESS_MODES:
		if StringName(str(entry.get("id", &""))) == value:
			return value
	return &"road"


func _zone_category(snapshot: Dictionary) -> StringName:
	var value := StringName(str(_param(snapshot, &"zone_category", &"residential")))
	for entry in ZONE_CATEGORIES:
		if StringName(str(entry.get("id", &""))) == value:
			return value
	return &"residential"


func _suggestions(snapshot: Dictionary) -> Array:
	var raw: Variant = snapshot.get("access_suggestions", snapshot.get("suggestions", []))
	return raw if raw is Array else []


func _zone_specs(snapshot: Dictionary, category: StringName) -> Array:
	var published: Variant = snapshot.get("zone_params", {})
	if published is Dictionary:
		var rows: Variant = (published as Dictionary).get(category)
		if rows is Array and not (rows as Array).is_empty():
			return rows as Array
	var fallback: Array = ZONE_DEFAULT_PARAMS.get(category, [])
	var out: Array = []
	for spec in fallback:
		var row: Dictionary = (spec as Dictionary).duplicate(true)
		var key := StringName(str(row.get("id", &"")))
		row["id"] = StringName("zone_%s_%s" % [String(category), String(key)])
		out.append(row)
	return out


func _zone_spec_signature(snapshot: Dictionary) -> String:
	var text := ""
	for entry in ZONE_CATEGORIES:
		var category: StringName = entry.get("id", &"")
		for spec in _zone_specs(snapshot, category):
			if spec is Dictionary:
				text += "%s;" % str((spec as Dictionary).get("id", ""))
	return text


func _make_card(card_id: StringName, text: String, icon: StringName, toggle: bool) -> Button:
	var button := Button.new()
	button.name = String(card_id).capitalize().replace(" ", "")
	button.text = text
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.toggle_mode = toggle
	button.tooltip_text = "%s · %s" % [text, "on" if toggle else "apply"]
	if toggle:
		button.button_pressed = false
	return button


func _text_button(text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.tooltip_text = tooltip
	return button


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Tokens.INK_800)
	return label


# --- intents ----------------------------------------------------------------

func _on_row_changed(id: StringName, value: Variant) -> void:
	if id == &"snap_step_m":
		intent.emit(&"set_snap", {"value": float(value)})
		return
	intent.emit(&"set_param", {"id": id, "value": value})


func _on_mode_pressed(mode: StringName) -> void:
	_active_mode = mode
	for entry in ACCESS_MODES:
		var other: StringName = entry.get("id", &"")
		var card := _cards.get(StringName("mode_%s" % String(other))) as Button
		if card != null:
			card.set_pressed_no_signal(other == mode)
	intent.emit(&"set_param", {"id": &"access_mode", "value": mode})


func _on_category_pressed(category: StringName) -> void:
	_active_category = category
	for entry in ZONE_CATEGORIES:
		var other: StringName = entry.get("id", &"")
		var card := _cards.get(other) as Button
		if card != null:
			card.set_pressed_no_signal(other == category)
	for entry in ZONE_CATEGORIES:
		var other: StringName = entry.get("id", &"")
		for spec in _zone_specs(_snapshot, other):
			var row := _rows.get(StringName(str((spec as Dictionary).get("id", &"")))) as PlannerParamRow
			if row != null:
				row.visible = other == category
	intent.emit(&"set_param", {"id": &"zone_category", "value": category})


func _on_accept_all() -> void:
	intent.emit(&"set_param", {"id": &"accept_suggestions", "value": true})
