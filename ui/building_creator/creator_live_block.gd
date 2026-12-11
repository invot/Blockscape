class_name CreatorLiveLotBlock
extends VBoxContainer
## BC6.3 — the live-lot price and lot-action block (lane H).
##
## One glance answers three questions: what the design is worth in Studio, what
## Apply will actually take (the current charge), and why the two differ. Below
## the money sits the line-item breakdown, the quote's status in words, and the
## controls that edit the shell, move the building or reshape the lot line.
##
## The widget prices nothing and mutates nothing. `apply()` takes a dictionary the
## HUD builds from the session snapshot, and every button leaves as
## `intent_requested(action, payload)`. Money is integer cents on the way in and
## only ever formatted here.
##
## Data keys, all optional:
##   target_label, target_meta          String
##   estimated_cents                    int   full Studio value of the proposal
##   charge_cents                       int   what Apply takes now
##   retained_cents                     int   value the old shell keeps
##   items                              Array [{id, label, cents}]
##   price_note                         String (HUD's one-line price explanation)
##   status                             StringName ready|advisory|blocking|stale|
##                                      unaffordable|review|noop|unchanged
##   status_text                        String
##   actions                            Array [{id, label, hint, enabled, tone,
##                                              action, payload}]
##
## A missing `actions` list falls back to the three discoverable defaults below,
## so a session that has not published live-lot controls yet still shows the
## entry points. Unknown actions are the session's to refuse.

signal intent_requested(action: StringName, payload: Dictionary)

const DEFAULT_ACTIONS: Array[Dictionary] = [
	{
		"id": &"edit_shell_live",
		"label": "Edit the shell",
		"hint": "Pick a structure tool to change this shell in the live draft",
		"action": &"select_tab",
		"payload": {"tab_id": &"structure"},
	},
	{
		"id": &"move_building",
		"label": "Move building",
		"hint": "Drag the building to a new spot on this lot; the quote follows",
		"action": &"lot_action",
		"payload": {"action_id": &"move"},
	},
	{
		"id": &"edit_boundary",
		"label": "Lot boundary",
		"hint": "Move or reshape the lot line before you apply",
		"action": &"lot_action",
		"payload": {"action_id": &"boundary"},
	},
]

## Darkened inks: the pure tokens drop below 4.5:1 as 11 px text on glass.
const READY_TEXT := Color("1c6b43")
const WARNING_TEXT := Color("8a6420")
const BLOCKED_TEXT := Color("a82336")
const BODY_WIDTH := 280.0

var _data: Dictionary = {}
var _title: Label = null
var _target: Label = null
var _meta: Label = null
var _estimate_caption: Label = null
var _estimate_value: Label = null
var _charge_caption: Label = null
var _charge_value: Label = null
var _retained_row: HBoxContainer = null
var _retained_value: Label = null
var _price_note: Label = null
var _breakdown_caption: Label = null
var _items_box: VBoxContainer = null
var _items_signature := "<unset>"
var _status: Label = null
var _action_row: HFlowContainer = null
var _action_buttons: Dictionary = {}
var _action_signature := "<unset>"
var _actions_are_defaults := true
var _mode_note: Label = null
var _built := false


func _enter_tree() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)


## One refresh from the HUD snapshot. An empty dictionary hides the block; the
## player is in Studio or nothing has been quoted yet.
func apply(data: Dictionary) -> void:
	_ensure_built()
	_data = data.duplicate(true)
	visible = not _data.is_empty()
	if not visible:
		return
	_title.text = str(_data.get("mode_label", "LIVE LOT")).to_upper()
	_target.text = str(_data.get("target_label", "This lot"))
	var meta := str(_data.get("target_meta", "")).strip_edges()
	_meta.text = meta
	_meta.visible = not meta.is_empty()

	var estimate := _cents("estimated_cents")
	var charge := _cents("charge_cents")
	_estimate_value.text = HudFormat.format_money(estimate)
	_charge_value.text = HudFormat.format_money(charge)
	_apply_price_tone(estimate, charge)
	var retained := _cents("retained_cents")
	_retained_row.visible = retained > 0 and retained != estimate
	_retained_value.text = HudFormat.format_money(retained)
	var note := str(_data.get("price_note", "")).strip_edges()
	_price_note.text = note
	_price_note.visible = not note.is_empty()

	_sync_items()
	_sync_status()
	_sync_actions()
	_sync_mode_note()


func is_quoting() -> bool:
	return visible and not _data.is_empty()


func get_target_text() -> String:
	_ensure_built()
	return _target.text if _target != null else ""


func get_estimate_text() -> String:
	_ensure_built()
	return _estimate_value.text if _estimate_value != null else ""


func get_charge_text() -> String:
	_ensure_built()
	return _charge_value.text if _charge_value != null else ""


func get_price_note_text() -> String:
	_ensure_built()
	return _price_note.text if _price_note != null else ""


func get_status_text() -> String:
	_ensure_built()
	return _status.text if _status != null else ""


func get_mode_note_text() -> String:
	_ensure_built()
	return _mode_note.text if _mode_note != null else ""


func get_item_texts() -> Array[String]:
	var out: Array[String] = []
	for child in _items_box.get_children():
		var row := child as HBoxContainer
		if row == null:
			continue
		var parts: Array[String] = []
		for cell in row.get_children():
			var label := cell as Label
			if label != null:
				parts.append(label.text)
		out.append("=".join(parts))
	return out


func get_item_count() -> int:
	_ensure_built()
	return _items_box.get_child_count()


func get_action_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _action_buttons.keys():
		out.append(StringName(id))
	return out


func get_action_button(id: StringName) -> Button:
	_ensure_built()
	return _action_buttons.get(id) as Button


func is_action_enabled(id: StringName) -> bool:
	var button := get_action_button(id)
	return button != null and not button.disabled


## The controls a session published, or the discoverable defaults. Public so the
## HUD and its test read one list, never two.
static func resolve_actions(raw: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw is Array:
		for entry in raw as Array:
			if not (entry is Dictionary):
				continue
			var row: Dictionary = (entry as Dictionary).duplicate(true)
			var action_id := StringName(str(row.get("id", &"")))
			var action := StringName(str(row.get("action", &"")))
			if action_id == &"" or action == &"":
				continue
			row["id"] = action_id
			row["action"] = action
			if not (row.get("payload", null) is Dictionary):
				row["payload"] = {}
			out.append(row)
	if out.is_empty():
		for entry in DEFAULT_ACTIONS:
			out.append((entry as Dictionary).duplicate(true))
	return out


# --- sync -------------------------------------------------------------------

func _sync_items() -> void:
	var items := _item_rows()
	var signature := _items_signature_for(items)
	if signature == _items_signature:
		return
	_items_signature = signature
	for child in _items_box.get_children():
		_items_box.remove_child(child)
		child.queue_free()
	if items.is_empty():
		var none := _label("No charge lines: this edit costs nothing.", Tokens.FS_TINY, Tokens.INK_800)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.size = Vector2(BODY_WIDTH, 0.0)
		_items_box.add_child(none)
		return
	for item in items:
		_add_item_row(
			str(item.get("label", "Site work")),
			_cents_of(item.get("cents", 0))
		)


func _sync_status() -> void:
	var status := StringName(str(_data.get("status", &"ready")))
	var published := str(_data.get("status_text", "")).strip_edges()
	_status.text = published if not published.is_empty() else _default_status(status)
	_status.add_theme_color_override("font_color", _status_color(status))
	_status.tooltip_text = _status.text
	_status.visible = not _status.text.is_empty()


func _sync_actions() -> void:
	var raw: Variant = _data.get("actions", null)
	_actions_are_defaults = not (raw is Array) or (raw as Array).is_empty()
	var actions := resolve_actions(raw)
	var signature := _action_signature_for(actions)
	if signature == _action_signature:
		for entry in actions:
			var button := _action_buttons.get(StringName(str(entry.get("id", &"")))) as Button
			if button != null:
				button.disabled = not bool(entry.get("enabled", true))
				button.tooltip_text = _action_hint(entry)
		return
	_action_signature = signature
	for child in _action_row.get_children():
		_action_row.remove_child(child)
		child.queue_free()
	_action_buttons.clear()
	for entry in actions:
		_add_action_button(entry)


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_title = _label("LIVE LOT", Tokens.FS_MICRO, Tokens.INK_800)
	_title.theme_type_variation = &"TrackedLabel"
	add_child(_title)

	_target = _wrapped_label("This lot", &"DisplayLabel", Tokens.FS_LABEL, Tokens.TEXT_900)
	add_child(_target)
	_meta = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	add_child(_meta)

	var prices := VBoxContainer.new()
	prices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prices.add_theme_constant_override("separation", 3)
	add_child(prices)

	var estimate_row := _price_row()
	prices.add_child(estimate_row)
	_estimate_caption = _label("Studio estimate", Tokens.FS_TINY, Tokens.INK_800)
	_estimate_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	estimate_row.add_child(_estimate_caption)
	_estimate_value = _label(HudFormat.format_money(0), Tokens.FS_TINY, Tokens.TEXT_900)
	_estimate_value.theme_type_variation = &"NumericStrong"
	_estimate_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	estimate_row.add_child(_estimate_value)

	var charge_row := _price_row()
	prices.add_child(charge_row)
	_charge_caption = _label("Current charge", Tokens.FS_TINY, Tokens.INK_800)
	_charge_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	charge_row.add_child(_charge_caption)
	_charge_value = _label(HudFormat.format_money(0), Tokens.FS_HEAD, Tokens.TEXT_900)
	_charge_value.theme_type_variation = &"NumericStrong"
	_charge_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	charge_row.add_child(_charge_value)

	_retained_row = _price_row()
	prices.add_child(_retained_row)
	var retained_caption := _label("Value you keep", Tokens.FS_TINY, Tokens.INK_800)
	retained_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_retained_row.add_child(retained_caption)
	_retained_value = _label(HudFormat.format_money(0), Tokens.FS_TINY, Tokens.TEXT_900)
	_retained_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_retained_row.add_child(_retained_value)

	_price_note = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	add_child(_price_note)

	_breakdown_caption = _label("PRICE BREAKDOWN", Tokens.FS_MICRO, Tokens.INK_800)
	_breakdown_caption.theme_type_variation = &"TrackedLabel"
	add_child(_breakdown_caption)
	_items_box = VBoxContainer.new()
	_items_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_items_box.add_theme_constant_override("separation", 2)
	add_child(_items_box)

	_status = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.TEXT_900)
	add_child(_status)

	_action_row = HFlowContainer.new()
	_action_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_row.add_theme_constant_override("h_separation", 6)
	_action_row.add_theme_constant_override("v_separation", 4)
	add_child(_action_row)

	_mode_note = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	add_child(_mode_note)
	visible = false


func _price_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	return row


func _add_item_row(label_text: String, cents: int) -> void:
	var row := _price_row()
	_items_box.add_child(row)
	var caption := _label(label_text, Tokens.FS_TINY, Tokens.INK_800)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.clip_text = true
	row.add_child(caption)
	var value := _label(HudFormat.format_money(cents), Tokens.FS_TINY, Tokens.TEXT_900)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)


func _add_action_button(entry: Dictionary) -> void:
	var action_id := StringName(str(entry.get("id", &"")))
	if action_id == &"":
		return
	var action := StringName(str(entry.get("action", &"")))
	if action == &"":
		return
	var button := Button.new()
	button.name = "LotAction_%s" % str(action_id)
	button.text = str(entry.get("label", CreatorCatalog.humanize(action_id)))
	button.tooltip_text = _action_hint(entry)
	button.theme_type_variation = &"PillButton"
	button.custom_minimum_size.y = 28.0
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	button.disabled = not bool(entry.get("enabled", true))
	var raw_payload: Variant = entry.get("payload", {})
	var payload: Dictionary = raw_payload if raw_payload is Dictionary else {}
	button.pressed.connect(_on_action_pressed.bind(action, payload))
	_action_row.add_child(button)
	_action_buttons[action_id] = button


func _on_action_pressed(action: StringName, payload: Dictionary) -> void:
	intent_requested.emit(action, payload.duplicate(true))


## The session arms pointer modes on the lot view; the block must say so or a
## pressed control looks like a no-op. A session that never publishes the flags
## shows nothing, and a published control list keeps its own labels.
func _sync_mode_note() -> void:
	var move_mode := bool(_data.get("move_mode", false))
	var boundary_mode := bool(_data.get("boundary_mode", false))
	var moving := bool(_data.get("moving", false))
	var staged := bool(_data.get("boundary_staged", false))
	var parts: Array[String] = []
	if move_mode:
		parts.append("Move mode: drag the shell to its new spot, then Apply.")
	elif boundary_mode:
		parts.append("Boundary mode: drag a rectangle to redraw the lot line.")
	if moving:
		parts.append("Relocation preview: Apply moves the shell and charges the destination site work.")
	if staged:
		parts.append("A new lot outline is staged; Apply prices it with the shell.")
	_mode_note.text = " ".join(parts)
	_mode_note.visible = not parts.is_empty()
	if not _actions_are_defaults:
		return
	var move_button := get_action_button(&"move_building")
	if move_button != null:
		move_button.text = "Stop moving" if move_mode else "Move building"
	var boundary_button := get_action_button(&"edit_boundary")
	if boundary_button != null:
		boundary_button.text = "Stop boundary" if boundary_mode else "Lot boundary"


# --- helpers ----------------------------------------------------------------

func _cents(key: String) -> int:
	return _cents_of(_data.get(key, 0))


func _cents_of(value: Variant) -> int:
	if value is int or value is float:
		return int(value)
	return 0


func _apply_price_tone(estimate: int, charge: int) -> void:
	var ink := Tokens.TEXT_900
	if charge <= 0:
		ink = READY_TEXT
	elif charge > estimate and estimate > 0:
		# A charge above the Studio value is only possible with extra site work;
		# the note below names it, so the figure stays neutral rather than alarming.
		ink = Tokens.TEXT_900
	_charge_value.add_theme_color_override("font_color", ink)


func _item_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = _data.get("items", [])
	if not (raw is Array):
		return out
	for entry in raw as Array:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var label_text := str(row.get("label", "")).strip_edges()
		var cents := _cents_of(row.get("cents", 0))
		if label_text.is_empty() or cents == 0:
			continue
		out.append({"label": label_text, "cents": cents})
	return out


func _items_signature_for(items: Array[Dictionary]) -> String:
	var parts: Array[String] = []
	for item in items:
		parts.append("%s|%d" % [str(item.get("label", "")), int(item.get("cents", 0))])
	return "\n".join(parts)


func _action_signature_for(actions: Array[Dictionary]) -> String:
	var parts: Array[String] = []
	for entry in actions:
		parts.append("%s|%s|%s|%d" % [
			str(entry.get("id", &"")),
			str(entry.get("label", "")),
			str(entry.get("action", &"")),
			int(bool(entry.get("enabled", true))),
		])
	return "\n".join(parts)


func _action_hint(entry: Dictionary) -> String:
	var hint := str(entry.get("hint", "")).strip_edges()
	return hint if not hint.is_empty() else str(entry.get("label", "Lot action"))


func _default_status(status: StringName) -> String:
	match status:
		&"blocking":
			return "Blocked: fix the listed issues before you apply."
		&"advisory":
			return "Warnings wait for your OK."
		&"stale":
			return "The quote is stale. Review the new price."
		&"review":
			return "The quote changed. Check the new price, then apply."
		&"unaffordable":
			return "The treasury cannot cover this charge."
		&"noop":
			return "Nothing has changed yet."
		&"unchanged":
			return "This edit costs nothing."
	return "Ready to apply."


func _status_color(status: StringName) -> Color:
	match status:
		&"blocking":
			return BLOCKED_TEXT
		&"advisory", &"unaffordable", &"review":
			return WARNING_TEXT
		&"stale":
			return WARNING_TEXT
		&"ready", &"unchanged":
			return READY_TEXT
	return Tokens.TEXT_900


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
	# A wrapping label reports its height at its current width; seed a real one so
	# the first minimum-size pass does not count one line per character.
	label.size = Vector2(BODY_WIDTH, 0.0)
	return label
