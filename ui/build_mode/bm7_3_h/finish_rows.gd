extends VBoxContainer
## One finish per part of the selected deck, porch or balcony (BM7.3): floor,
## posts, rails and so on. The open part offers its materials, a tint and the
## grain; hovering one previews it on that very part. Below: copy, paste, apply to
## all of the same kind, and reset.

const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const WIDTH := 250.0
const SWATCH := 26.0

## What "Copy finish" took: component -> key. Kept while the game runs.
static var _copied: Dictionary = {}

var make_button: Callable
var request: Callable
var preview := Callable()
var clear_preview := Callable()

var rows: Dictionary = {} ## slot id -> {"head": Button, "body": VBoxContainer}
var copy_button: Button = null
var paste_button: Button = null
var all_button: Button = null
var reset_button: Button = null
var open_slot := ""
var _data: Dictionary = {}
var _paints: Array = []
var _signature := ""


func build() -> void:
	name = "FinishRows"
	add_theme_constant_override("separation", 4)


func refresh(attachment: Dictionary, paints: Array) -> void:
	_data = attachment
	_paints = paints
	var signature := str([attachment.get("id"), attachment.get("slots", []), open_slot, _copied,
		attachment.get("matching", [])])
	if signature == _signature:
		return
	_signature = signature
	_rebuild()


func open(slot_id: String) -> void:
	open_slot = "" if open_slot == slot_id else slot_id
	_end_preview()
	refresh(_data, _paints)


## Only what the player chose travels: an automatic part never overwrites a choice.
static func chosen_of(attachment: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for slot: Dictionary in attachment.get("slots", []):
		if bool(slot.get("chosen", false)):
			out[str(slot["id"])] = slot["value"]
	return out


## The copied finishes this one has a part for.
func pastable() -> Dictionary:
	var out: Dictionary = {}
	for slot: Dictionary in _data.get("slots", []):
		if _copied.has(str(slot["id"])):
			out[str(slot["id"])] = _copied[str(slot["id"])]
	return out


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	rows.clear()
	for slot: Dictionary in _data.get("slots", []):
		_add_slot(slot)
	var mine := chosen_of(_data)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 4)
	actions.add_theme_constant_override("v_separation", 4)
	add_child(actions)
	copy_button = _small(actions, "Copy finish",
		"Keep the materials you chose here" if not mine.is_empty() else "Choose a material first",
		func() -> void:
			_copied = chosen_of(_data)
			_signature = ""
			refresh(_data, _paints))
	copy_button.disabled = mine.is_empty()
	paste_button = _small(actions, "Paste finish", "Give this one the copied materials",
		func() -> void: request.call(&"set_attachment_finish", {"finishes": pastable()}))
	paste_button.visible = not pastable().is_empty()
	var matching: Array = _data.get("matching", [])
	var kind := str(_data.get("type", "one"))
	all_button = _small(actions, "Apply to all %s" % _plural(kind),
		"Give every %s the materials you chose here" % kind,
		func() -> void: request.call(&"set_attachment_finish",
			{"finishes": chosen_of(_data), "ids": _data.get("matching", [])}))
	all_button.visible = matching.size() > 1
	all_button.disabled = mine.is_empty()
	reset_button = _small(actions, "Reset finish", "Back to the automatic materials",
		func() -> void: request.call(&"reset_attachment", {}))
	reset_button.disabled = mine.is_empty()


static func _plural(kind: String) -> String:
	return {"deck": "decks", "porch": "porches", "balcony": "balconies"}.get(kind, kind)


func _add_slot(slot: Dictionary) -> void:
	var id := str(slot["id"])
	var key := StringName(str(slot.get("value", "")))
	var used := bool(slot.get("used", true))
	var head: Button = make_button.call("%s · %s" % [slot.get("label", id.capitalize()), _name_of(key)],
		"Choose its material" if used else "Nothing of this part is built right now",
		func() -> void: open(id), "")
	head.name = "slot_" + id
	head.toggle_mode = true
	head.set_pressed_no_signal(open_slot == id)
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.clip_text = true
	head.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	head.icon = _chip(_colour(key))
	if not used:
		head.modulate.a = 0.55
	add_child(head)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	body.visible = open_slot == id
	add_child(body)
	rows[id] = {"head": head, "body": body}
	if body.visible:
		_fill(body, slot, key)


func _fill(body: VBoxContainer, slot: Dictionary, key: StringName) -> void:
	var id := str(slot["id"])
	var now := Finishes.parse(key)
	var materials := _flow(body)
	for offered: Variant in slot.get("choices", []):
		var parts := Finishes.parse(StringName(str(offered)))
		# Keep the tint and grain the player has while changing the material.
		var wanted: StringName = Finishes.key(parts["id"], parts["turn"] or (now["turn"] and _boards(parts["id"])),
			now["tint"]) if Finishes.is_key(StringName(str(offered))) else StringName(str(offered))
		var button := _swatch(materials, _colour(StringName(str(offered))), _name_of(StringName(str(offered))),
			id, wanted)
		button.name = "material_" + str(parts["id"])
		button.set_meta("chosen", parts["id"] == now["id"])
		_ring(button, parts["id"] == now["id"])
	if not Finishes.is_key(key):
		return
	var tints := _flow(body)
	var plain := _swatch(tints, Finishes.swatch(Finishes.key(now["id"])), "Its own colour", id,
		Finishes.key(now["id"], now["turn"]))
	plain.name = "tint_own"
	_ring(plain, now["tint"] == null)
	for paint: Dictionary in _paints:
		var colour: Color = paint["color"]
		var button := _swatch(tints, colour, "Tint " + String(paint["id"]).trim_prefix("paint_").capitalize().to_lower(),
			id, Finishes.key(now["id"], now["turn"], colour))
		button.name = "tint_" + String(paint["id"])
		_ring(button, now["tint"] != null and (now["tint"] as Color).to_html(false) == colour.to_html(false))
	var extra := _flow(body)
	if _boards(now["id"]):
		var turned := Finishes.key(now["id"], not now["turn"], now["tint"])
		var grain := _small(extra, "Turn the boards", "Run the boards the other way",
			func() -> void: _change(id, turned))
		grain.name = "turn"
		_hover(grain, id, turned)
	var auto := _small(extra, "Automatic", "Back to the material that comes with it",
		func() -> void: _change(id, &""))
	auto.name = "auto"
	auto.disabled = not bool(slot.get("chosen", false))


static func _boards(material_id: StringName) -> bool:
	return String(material_id).begins_with("bx_board_")


static func _name_of(key: StringName) -> String:
	return Finishes.label(key) if Finishes.is_key(key) else String(key).trim_prefix("paint_").capitalize()


static func _colour(key: StringName) -> Color:
	return Finishes.swatch(key) if Finishes.is_key(key) else BuildingMaterials.ALBEDO.get(key, Color.GRAY)


func _change(slot_id: String, key: StringName) -> void:
	_end_preview()
	request.call(&"set_attachment_finish", {"slot": slot_id, "value": key})


func _hover(control: Button, slot_id: String, key: StringName) -> void:
	control.mouse_entered.connect(func() -> void:
		if preview.is_valid():
			preview.call(&"set_attachment_finish", {"slot": slot_id, "value": key}))
	control.mouse_exited.connect(_end_preview)


func _end_preview() -> void:
	if clear_preview.is_valid():
		clear_preview.call()


func _swatch(parent: Control, colour: Color, tip: String, slot_id: String, key: StringName) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(SWATCH, SWATCH)
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = tip
	button.set_meta("colour", colour)
	button.set_meta("key", key)
	_ring(button, false)
	button.pressed.connect(func() -> void: _change(slot_id, key))
	_hover(button, slot_id, key)
	parent.add_child(button)
	return button


## The chosen one is told apart by a thick ring and a tick, not by colour alone.
func _ring(button: Button, chosen: bool) -> void:
	var colour: Color = button.get_meta("colour")
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(13)
	box.set_border_width_all(3 if chosen else 1)
	box.border_color = Tokens.INK_900 if chosen else Tokens.LINE_STRONG
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(state, box)
	button.text = "✓" if chosen else ""
	var ink := Tokens.INK_900 if colour.get_luminance() > 0.45 else Tokens.PEARL_0
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, ink)


func _chip(colour: Color) -> Texture2D:
	var image := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	image.fill(Tokens.LINE_STRONG)
	image.fill_rect(Rect2i(1, 1, 12, 12), colour)
	return ImageTexture.create_from_image(image)


func _flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 5)
	row.add_theme_constant_override("v_separation", 5)
	parent.add_child(row)
	return row


func _small(parent: Control, text: String, tip: String, pressed: Callable) -> Button:
	var button: Button = make_button.call(text, tip, pressed, "")
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	parent.add_child(button)
	return button
