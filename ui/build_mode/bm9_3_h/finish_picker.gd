extends VBoxContainer
## Under the choice rows of the Finish tab (BM9.3): the eyedropper, what it picked
## up, recent and favourite finishes and the player's saved palettes. Everything
## goes to the building as ordinary `choose` actions with the panel's scope, so a
## palette is a list of values and never a link.

const Swatches := preload("res://ui/build_mode/bm9_3_h/swatches.gd")
const FIELDS: Array[String] = ["wall", "trim", "accent", "frame", "roof_finish", "foundation"]
const FIELD_NAMES := {
	"wall": "Walls", "trim": "Trim", "accent": "Doors and shutters", "frame": "Window frames",
	"roof_finish": "Roof", "foundation": "Foundation",
}
const WHERE := {&"building": "Paint the building", &"part": "Paint this section", &"surface": "Paint this surface"}
const CHIP := 16
const GAME_SHELF := "user://build_shelf.cfg"
const DELETE_AGAIN := "Sure?"

var make_button: Callable
var request: Callable
var preview := Callable()
var clear_preview := Callable()
## Set by the HUD: the session, for `affected()`.
var session: Callable

var sample_button: Button = null
var sample_hint: Label = null
var picked_box: VBoxContainer = null
var picked_row: Swatches = null
var picked_line: Label = null
var star: Button = null
var apply_button: Button = null
var matching_button: Button = null
var recent_box: VBoxContainer = null
var recent_row: Swatches = null
var favourite_box: VBoxContainer = null
var favourite_row: Swatches = null
var save_button: Button = null
var palette_box: VBoxContainer = null
## Field -> finish id, what the next "Paint" lays on.
var picked: Dictionary = {}
var sampling := false

## Finish id -> {label, color}, from every choice the session has offered.
static var _looks: Dictionary = {}

var _state: Dictionary = {}
var _scope_before: StringName = &"building"
var _armed := false
var _signature := ""
var _counts_for := ""
var _counts: Array[int] = [0, 0]


func build() -> void:
	name = "FinishPicker"
	add_theme_constant_override("separation", 6)
	add_child(HSeparator.new())
	sample_button = _small(self, "Sample", "Pick up the finish of a wall or roof you click", Callable())
	sample_button.name = "sample"
	sample_button.toggle_mode = true
	sample_button.toggled.connect(_sample)
	sample_hint = _note(self)
	sample_hint.text = "Click a wall or roof in the view."
	sample_hint.visible = false

	picked_box = _column(self)
	_heading(picked_box, "PICKED UP")
	picked_row = Swatches.new()
	picked_box.add_child(picked_row)
	picked_line = _note(picked_box)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	picked_box.add_child(row)
	apply_button = _small(row, "Paint the building", "", func() -> void: _paint(picked))
	apply_button.name = "paint"
	apply_button.mouse_entered.connect(func() -> void: _preview_paint(picked, &""))
	apply_button.mouse_exited.connect(_end_preview)
	matching_button = _small(row, "Replace everywhere", "", _replace_matching)
	matching_button.name = "matching"
	matching_button.mouse_entered.connect(func() -> void: _preview_paint(picked, &"matching"))
	matching_button.mouse_exited.connect(_end_preview)
	star = _small(row, "☆ Favourite", "Keep this finish within reach", Callable())
	star.name = "star"
	star.pressed.connect(_toggle_favourite)

	recent_box = _column(self)
	_heading(recent_box, "RECENT")
	recent_row = Swatches.new()
	recent_row.name = "recent"
	recent_box.add_child(recent_row)
	favourite_box = _column(self)
	_heading(favourite_box, "FAVOURITES")
	favourite_row = Swatches.new()
	favourite_row.name = "favourites"
	favourite_box.add_child(favourite_row)
	for swatches: Swatches in [recent_row, favourite_row]:
		swatches.chosen.connect(_pick_stored)

	_heading(self, "PALETTES")
	save_button = _small(self, "Save this look", "Keep these finishes as a palette", _save)
	save_button.name = "save_palette"
	palette_box = _column(self)


## A headless run is a test: it may only write a shelf it has named itself, never
## the player's.
static func may_record() -> bool:
	return DisplayServer.get_name() != "headless" or FinishShelf.path != GAME_SHELF


## The finishes a choose sends are remembered, whichever control sent it.
static func remember(payload: Dictionary) -> void:
	if not may_record() or str(payload.get("state", "")) == "off":
		return
	var chosen: Dictionary = payload["values"] if payload.get("values") is Dictionary \
		else {str(payload.get("field", "")): payload.get("value", "")}
	for field: Variant in chosen:
		var value := str(chosen[field])
		if str(field) in FIELDS and not value.is_empty():
			FinishShelf.note_recent(FinishShelf.FINISH, _stored(str(field), value))


func refresh(state: Dictionary) -> void:
	_state = state
	var on := not (state.get("choices", []) as Array).is_empty() or sampling
	visible = on and not (state.get("families", []) as Array).is_empty()
	for row: Dictionary in state.get("choices", []):
		for option: Dictionary in row.get("options", []):
			if option.has("color"):
				_looks[str(option["id"])] = {"label": option.get("label", str(option["id"])), "color": option["color"]}
	if sampling and _armed and not (state.get("surface", {}) as Dictionary).is_empty() \
			and state.get("scope") == &"surface":
		_take(state)
		return
	_show()


## What the eyedropper reads at the clicked place.
static func worn(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for row: Dictionary in state.get("choices", []):
		var field := str(row.get("field", ""))
		if field in FIELDS and row.get("value") != null and str(row.get("state")) != "mixed":
			out[field] = str(row["value"])
	return out


func _sample(on: bool) -> void:
	if on == sampling:
		return
	sampling = on
	_armed = false
	sample_hint.visible = on
	if on:
		_scope_before = _state.get("scope", &"building")
		request.call(&"set_scope", {"value": &"surface"})
		# The next surface that is clicked is the sample.
		_armed = true
	else:
		request.call(&"set_scope", {"value": _scope_before})


func _take(state: Dictionary) -> void:
	picked = worn(state)
	sampling = false
	_armed = false
	sample_button.set_pressed_no_signal(false)
	sample_hint.visible = false
	request.call(&"set_scope", {"value": _scope_before})


func _pick_stored(stored: String) -> void:
	picked = {stored.get_slice("=", 0): stored.get_slice("=", 1)}
	_show()


static func _stored(field: String, value: String) -> StringName:
	return StringName("%s=%s" % [field, value])


func _rows_for(stored: Array) -> Array:
	var out: Array = []
	for id: StringName in stored:
		var field := String(id).get_slice("=", 0)
		var look: Dictionary = _looks.get(String(id).get_slice("=", 1), {})
		if not look.is_empty():
			out.append({"id": String(id), "color": look["color"],
				"label": "%s: %s" % [FIELD_NAMES.get(field, field), look["label"]]})
	return out


## The picked finishes this scope has a row for.
func applicable(slots: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for row: Dictionary in _state.get("choices", []):
		var field := str(row.get("field", ""))
		if slots.has(field):
			out[field] = slots[field]
	return out


func _show() -> void:
	var rows: Array = []
	var names: Array[String] = []
	for field: String in picked:
		var look: Dictionary = _looks.get(picked[field], {})
		rows.append({"id": field, "color": look.get("color", Color.GRAY),
			"label": "%s: %s" % [FIELD_NAMES.get(field, field), look.get("label", picked[field])]})
		names.append("%s: %s" % [FIELD_NAMES.get(field, field), look.get("label", picked[field])])
	picked_box.visible = not picked.is_empty() and not sampling
	var recent := _rows_for(FinishShelf.recent(FinishShelf.FINISH))
	var favourites := _rows_for(FinishShelf.favourites(FinishShelf.FINISH))
	var palettes := FinishShelf.palettes()
	var signature := str([rows, recent, favourites, palettes, _looks.size()])
	if signature != _signature:
		_signature = signature
		picked_row.show_swatches(rows)
		picked_line.text = "\n".join(names)
		recent_row.show_swatches(recent)
		favourite_row.show_swatches(favourites)
		_rebuild_palettes(palettes)
	recent_box.visible = not recent.is_empty()
	favourite_box.visible = not favourites.is_empty()
	var scope: StringName = _state.get("scope", &"building")
	var usable := applicable(picked)
	var no_surface: bool = scope == &"surface" and (_state.get("surface", {}) as Dictionary).is_empty()
	# Each count copies the plan, so they are taken again only when the answer can differ.
	var asked := str([usable, scope, _state.get("surface"), _state.get("selected"), _state.get("choices"),
		_state.get("can_undo")])
	if asked != _counts_for and picked_box.visible:
		_counts_for = asked
		_counts = [_affected(usable, &""), _affected(usable, &"matching")]
	var count := _counts[0] if picked_box.visible else 0
	apply_button.text = str(WHERE.get(scope, "Paint")) + (" (%d)" % count if count > 1 else "")
	apply_button.disabled = usable.is_empty() or no_surface
	apply_button.tooltip_text = "Click a wall or roof in the view first." if no_surface \
		else ("Nothing here takes that finish." if usable.is_empty() else "")
	var alike := _counts[1] if picked_box.visible else 0
	matching_button.visible = alike > 0
	matching_button.text = "Replace everywhere (%d)" % alike
	matching_button.tooltip_text = "Every place with the finish this one has now"
	star.visible = not picked.is_empty()
	star.text = "★ Favourite" if _all_liked() else "☆ Favourite"
	save_button.disabled = worn(_state).is_empty()
	save_button.tooltip_text = "Pick a surface or section first" if save_button.disabled else "Keep these finishes as a palette"


func _all_liked() -> bool:
	return picked.keys().all(func(field: String) -> bool:
		return FinishShelf.is_favourite(FinishShelf.FINISH, _stored(field, picked[field])))


func _toggle_favourite() -> void:
	var on := not _all_liked()
	for field: String in picked:
		FinishShelf.set_favourite(FinishShelf.FINISH, _stored(field, picked[field]), on)
	_show()


## How many places a paint would change, when the session can say.
func _affected(slots: Dictionary, scope: StringName) -> int:
	var held: Object = session.call() if session.is_valid() else null
	if held == null or not held.has_method("affected") or slots.is_empty():
		return 0
	var most := 0
	for payload in _payloads(slots, scope):
		most = maxi(most, int((held.call("affected", &"choose", payload) as Dictionary).get("count", 0)))
	return most


## What to send: one `values` choose for several finishes, one each to replace
## matching ones, since each field has its own "like".
func _payloads(slots: Dictionary, scope: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if scope != &"matching" and slots.size() > 1:
		var values := {}
		for field: String in slots:
			values[field] = StringName(slots[field])
		out.append({"values": values, "scope": _state.get("scope", &"building")})
		return out
	for field: String in slots:
		var payload := _payload(field, slots[field], scope)
		if not payload.is_empty():
			out.append(payload)
	return out


func _payload(field: String, value: String, scope: StringName) -> Dictionary:
	var out := {"field": field, "value": StringName(value), "scope": scope if scope != &"" else _state.get("scope", &"building")}
	if scope == &"matching":
		var like: Variant = worn(_state).get(field)
		if like == null or str(like) == value:
			return {}
		out["like"] = StringName(str(like))
	return out


func _paint(slots: Dictionary) -> void:
	_send_fields(applicable(slots), &"")


func _replace_matching() -> void:
	_send_fields(applicable(picked), &"matching")


## Several finishes are one gesture, so one step of Undo.
func _send_fields(slots: Dictionary, scope: StringName) -> void:
	_end_preview()
	var payloads := _payloads(slots, scope)
	if payloads.size() > 1:
		request.call(&"begin_stroke", {})
	for payload in payloads:
		request.call(&"choose", payload)
	if payloads.size() > 1:
		request.call(&"end_stroke", {})


## The affected places show on the building while the button is under the pointer.
## A replace of several shows one field: the walls.
func _preview_paint(slots: Dictionary, scope: StringName) -> void:
	var usable := applicable(slots)
	if not preview.is_valid() or usable.is_empty():
		return
	var payloads := _payloads(usable, scope)
	if not payloads.is_empty():
		preview.call(&"choose", payloads[0])


func _end_preview() -> void:
	if clear_preview.is_valid():
		clear_preview.call()


func _save() -> void:
	FinishShelf.save_palette("", worn(_state))
	_show()


func _rebuild_palettes(palettes: Array[Dictionary]) -> void:
	for child in palette_box.get_children():
		palette_box.remove_child(child)
		child.queue_free()
	for palette: Dictionary in palettes:
		var id: int = palette["id"]
		var slots: Dictionary = palette["slots"]
		var box := _column(palette_box)
		box.name = "palette_%d" % id
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 3)
		box.add_child(head)
		var name_edit := LineEdit.new()
		name_edit.name = "name"
		name_edit.text = palette["name"]
		name_edit.max_length = 40
		name_edit.flat = true
		name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_edit.tooltip_text = "Rename: type and press Enter"
		name_edit.text_submitted.connect(func(text: String) -> void:
			FinishShelf.rename_palette(id, text)
			name_edit.release_focus())
		head.add_child(name_edit)
		for field: String in FIELDS:
			if slots.has(field) and _looks.has(slots[field]):
				var chip := ColorRect.new()
				chip.color = _looks[slots[field]]["color"]
				chip.custom_minimum_size = Vector2(CHIP, CHIP)
				chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				chip.tooltip_text = "%s: %s" % [FIELD_NAMES[field], _looks[slots[field]]["label"]]
				head.add_child(chip)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		box.add_child(row)
		var use := _small(row, "Use", "Paint what the scope above says with it", func() -> void: _paint(slots))
		use.name = "use"
		use.mouse_entered.connect(func() -> void: _preview_paint(slots, &""))
		use.mouse_exited.connect(_end_preview)
		var drop := _small(row, "Delete", "Forget this palette. Buildings keep their finishes.", Callable())
		drop.name = "delete"
		drop.pressed.connect(func() -> void:
			if drop.text == DELETE_AGAIN:
				FinishShelf.remove_palette(id)
				_show.call_deferred()
			else:
				drop.text = DELETE_AGAIN)
		drop.mouse_exited.connect(func() -> void: drop.text = "Delete")


func _column(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	return box


func _heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.theme_type_variation = &"TrackedLabel"
	label.text = text
	parent.add_child(label)


func _note(parent: Control) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"NumericLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 60
	parent.add_child(label)
	return label


func _small(parent: Control, text: String, tip: String, pressed: Callable) -> Button:
	var button: Button = make_button.call(text, tip, pressed, "")
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	parent.add_child(button)
	return button
