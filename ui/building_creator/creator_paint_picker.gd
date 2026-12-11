class_name CreatorPaintPicker
extends VBoxContainer
## The Finishes tab's paint colour picker (lane H).
##
## Colour families as chips (Greys, Reds, Blues, ...), the family's named paint
## colours as paint chips, and a "Natural finish" choice that keeps every finish
## in its own colours. Picking a colour emits `color_picked`; the HUD sends the
## intent and the session's next snapshot is the truth, so the picker never marks
## a colour the session has not taken.
##
## The family being browsed is view state only. It starts on the picked colour's
## family and stays where the player put it until another colour is picked.

signal color_picked(color_id: StringName)

const SWATCH_PX := 16
const CHIP_HEIGHT := 26.0
const COLUMNS := 2

var _palette: Dictionary = {}
var _palette_signature := "<unset>"
var _selected_id: StringName = &""
var _category: StringName = &""
## The family and palette the colour chips were built for; a snapshot that
## changes neither only re-marks the pressed chip, so hover and focus survive.
var _colors_key := "<unset>"

var _readout: Label = null
var _natural_button: Button = null
var _category_row: HFlowContainer = null
var _color_scroll: ScrollContainer = null
var _color_grid: GridContainer = null
var _category_buttons: Dictionary = {}
var _color_buttons: Dictionary = {}

static var _swatch_cache: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	_build()


## `palette` is CreatorPalette.normalize(); `selection` is CreatorPalette.selection().
func apply(palette: Dictionary, selection: Dictionary) -> void:
	var signature := str(palette)
	if signature != _palette_signature:
		_palette_signature = signature
		_palette = palette.duplicate(true)
		_rebuild_categories()
	var natural := StringName(_palette.get("natural_id", CreatorPalette.NATURAL))
	var picked := StringName(selection.get("id", natural))
	if picked != _selected_id or _category == &"":
		_selected_id = picked
		var family := StringName(selection.get("category", &""))
		if family != &"":
			_category = family
		elif _category == &"" or not _category_buttons.has(_category):
			_category = _first_category()
	if not _category_buttons.has(_category):
		_category = _first_category()
	_readout.text = _readout_text(selection)
	_natural_button.text = str(_palette.get("natural_name", CreatorPalette.NATURAL_NAME))
	_natural_button.set_pressed_no_signal(_selected_id == natural)
	_sync_categories()
	_sync_colors()


## Browse a colour family without picking a colour.
func select_category(category_id: StringName) -> void:
	if not _category_buttons.has(category_id):
		return
	_category = category_id
	_sync_categories()
	_sync_colors()


func get_category() -> StringName:
	return _category


func get_category_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _category_buttons:
		out.append(StringName(id))
	return out


func get_category_button(category_id: StringName) -> Button:
	return _category_buttons.get(category_id) as Button


## The paint chip for `color_id` in the family being browsed, or null.
func get_color_button(color_id: StringName) -> Button:
	return _color_buttons.get(color_id) as Button


func get_visible_color_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _color_buttons:
		out.append(StringName(id))
	return out


func get_natural_button() -> Button:
	return _natural_button


func get_selected_id() -> StringName:
	return _selected_id


func get_readout_text() -> String:
	return _readout.text


## The colour list scrolls inside the side panel; the HUD hands it the spare height.
func get_color_scroll() -> ScrollContainer:
	return _color_scroll


func _build() -> void:
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	add_child(head)
	var caption := _label("PAINT COLOR", &"TrackedLabel", Tokens.FS_MICRO)
	head.add_child(caption)
	_readout = _label("", &"NumericStrong", Tokens.FS_TINY)
	_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_readout.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_readout.clip_text = true
	head.add_child(_readout)

	_natural_button = _chip_button(CreatorPalette.NATURAL_NAME)
	_natural_button.name = "PaintNatural"
	_natural_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_natural_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_natural_button.icon = _natural_icon()
	_natural_button.tooltip_text = "Keep each finish in its own colours"
	_natural_button.pressed.connect(_on_natural_pressed)
	add_child(_natural_button)

	_category_row = HFlowContainer.new()
	_category_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_category_row.add_theme_constant_override("h_separation", 4)
	_category_row.add_theme_constant_override("v_separation", 4)
	add_child(_category_row)

	_color_scroll = ScrollContainer.new()
	_color_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_color_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_color_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_color_scroll.follow_focus = true
	_color_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The colours take most of the side panel's spare height; the story list keeps
	# its own share and its minimum.
	_color_scroll.size_flags_stretch_ratio = 3.0
	_color_scroll.custom_minimum_size.y = CHIP_HEIGHT * 2.0 + 4.0
	add_child(_color_scroll)
	_color_grid = GridContainer.new()
	_color_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_color_grid.columns = COLUMNS
	_color_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_grid.add_theme_constant_override("h_separation", 4)
	_color_grid.add_theme_constant_override("v_separation", 4)
	_color_scroll.add_child(_color_grid)


func _rebuild_categories() -> void:
	for child in _category_row.get_children():
		_category_row.remove_child(child)
		child.queue_free()
	_category_buttons.clear()
	for raw in _palette.get("categories", []) as Array:
		var category: Dictionary = raw
		var category_id := StringName(category["id"])
		var button := _chip_button(str(category["label"]))
		button.name = "PaintFamily_%s" % category_id
		# Family names are short; a flow row must size the chip to its whole label.
		button.clip_text = false
		button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		var colors: Array = category["colors"]
		button.tooltip_text = "%s — %d colours" % [str(category["label"]), colors.size()]
		# The family's middle colour marks the chip, so the row reads as colour.
		if not colors.is_empty():
			button.icon = _swatch_icon((colors[floori(colors.size() * 0.5)] as Dictionary)["color"])
		button.pressed.connect(select_category.bind(category_id))
		_category_row.add_child(button)
		_category_buttons[category_id] = button


func _sync_categories() -> void:
	for id in _category_buttons:
		(_category_buttons[id] as Button).set_pressed_no_signal(StringName(id) == _category)


func _sync_colors() -> void:
	var key := "%s|%s" % [_category, _palette_signature]
	if key != _colors_key:
		_colors_key = key
		_rebuild_colors()
		return
	for id in _color_buttons:
		(_color_buttons[id] as Button).set_pressed_no_signal(StringName(id) == _selected_id)


func _rebuild_colors() -> void:
	var keep_focus := &""
	var focused: Control = null
	if is_inside_tree():
		focused = get_viewport().gui_get_focus_owner()
	for id in _color_buttons:
		if _color_buttons[id] == focused:
			keep_focus = StringName(id)
	for child in _color_grid.get_children():
		_color_grid.remove_child(child)
		child.queue_free()
	_color_buttons.clear()
	var category := _category_row_data(_category)
	for raw in category.get("colors", []) as Array:
		var row: Dictionary = raw
		var color_id := StringName(row["id"])
		var button := _chip_button(str(row["name"]))
		button.name = "Paint_%s" % color_id
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.icon = _swatch_icon(row["color"])
		button.tooltip_text = "%s · %s" % [str(row["name"]), str(category.get("label", ""))]
		button.set_pressed_no_signal(color_id == _selected_id)
		button.pressed.connect(_on_color_pressed.bind(color_id))
		_color_grid.add_child(button)
		_color_buttons[color_id] = button
	if keep_focus != &"" and _color_buttons.has(keep_focus):
		(_color_buttons[keep_focus] as Button).grab_focus()


func _category_row_data(category_id: StringName) -> Dictionary:
	for raw in _palette.get("categories", []) as Array:
		var category: Dictionary = raw
		if StringName(category["id"]) == category_id:
			return category
	return {}


func _first_category() -> StringName:
	var categories: Array = _palette.get("categories", [])
	return StringName((categories[0] as Dictionary)["id"]) if not categories.is_empty() else &""


func _readout_text(selection: Dictionary) -> String:
	var family := str(selection.get("category_label", ""))
	var color_name := str(selection.get("name", CreatorPalette.NATURAL_NAME))
	return color_name if family.is_empty() else "%s · %s" % [color_name, family]


func _on_color_pressed(color_id: StringName) -> void:
	# The session decides; until its snapshot lands the old pick stays marked.
	var button := _color_buttons.get(color_id) as Button
	if button != null:
		button.set_pressed_no_signal(color_id == _selected_id)
	color_picked.emit(color_id)


func _on_natural_pressed() -> void:
	var natural := StringName(_palette.get("natural_id", CreatorPalette.NATURAL))
	_natural_button.set_pressed_no_signal(_selected_id == natural)
	color_picked.emit(natural)


func _chip_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size.y = CHIP_HEIGHT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.clip_text = true
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	button.add_theme_constant_override("icon_max_width", SWATCH_PX)
	button.add_theme_constant_override("h_separation", 6)
	return button


func _label(text: String, variation: StringName, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Tokens.INK_800)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## A round paint dot with a thin dark rim, so white still reads on the pearl glass.
static func _swatch_icon(color: Color) -> Texture2D:
	var key := color.to_html(false)
	if _swatch_cache.has(key):
		return _swatch_cache[key] as Texture2D
	var image := Image.create(SWATCH_PX, SWATCH_PX, false, Image.FORMAT_RGBA8)
	var rim := Color(0.04, 0.13, 0.25, 0.35)
	var center := Vector2(SWATCH_PX, SWATCH_PX) * 0.5
	var radius := float(SWATCH_PX) * 0.5 - 0.5
	for y in SWATCH_PX:
		for x in SWATCH_PX:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center)
			var cover := clampf(radius - d + 0.5, 0.0, 1.0)
			var pixel := color if d < radius - 1.0 else rim.blend(Color(color, 0.5))
			pixel.a = cover
			image.set_pixel(x, y, pixel)
	var texture := ImageTexture.create_from_image(image)
	_swatch_cache[key] = texture
	return texture


## Natural: half of each dot is a different material colour, read as "as supplied".
static func _natural_icon() -> Texture2D:
	var key := "natural"
	if _swatch_cache.has(key):
		return _swatch_cache[key] as Texture2D
	var image := Image.create(SWATCH_PX, SWATCH_PX, false, Image.FORMAT_RGBA8)
	var center := Vector2(SWATCH_PX, SWATCH_PX) * 0.5
	var radius := float(SWATCH_PX) * 0.5 - 0.5
	var brick := Color("b2705a")
	var timber := Color("a9784f")
	var render := Color("e8e2d6")
	for y in SWATCH_PX:
		for x in SWATCH_PX:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(center)
			var pixel := render
			if p.x < center.x and p.y >= center.y * 0.7:
				pixel = brick
			elif p.x >= center.x and p.y >= center.y * 0.7:
				pixel = timber
			pixel.a = clampf(radius - d + 0.5, 0.0, 1.0)
			image.set_pixel(x, y, pixel)
	var texture := ImageTexture.create_from_image(image)
	_swatch_cache[key] = texture
	return texture
