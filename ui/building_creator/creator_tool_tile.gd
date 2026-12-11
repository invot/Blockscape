class_name CreatorToolTile
extends Control
## One catalog tile: icon or material swatch, label, selected and available states.
##
## Same 92 x 82 pearl tile as the district flyout, with two differences the creator
## needs: an unavailable tile still explains itself through its tooltip, and the tile
## is keyboard focusable with a visible focus ring.
##
## The SVG glyphs are black, so they are tinted through icon_tint.gdshader; modulate
## cannot lighten them.
##
## A row with a `swatch` (a Finishes row) shows a FinishSwatch thumbnail of the
## material in place of the glyph, so the player sees the finish before using it.

signal pressed(id: StringName)

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
## Swatch geometry: inset from the tile edge, height, and the gap to the label.
## Two label lines still fit below it in the 82 px tile.
const SWATCH_INSET := 8.0
const SWATCH_H := 36.0
const SWATCH_GAP := 4.0
## A tile without a swatch is the district drawer's compact pill: icon beside the
## label, one content row tall (user decision 2026-12-10: the Studio's menus look
## like the other modes' menus). Finish tiles keep the tall swatch card.
const COMPACT_W := 136.0
const COMPACT_H := float(Tokens.CONTENT_ROW_H)

var id: StringName = &""
var available := true
var selected := false

var _label_text := ""
var _hint := ""
var _icon: Texture2D = null
var _icon_rect: TextureRect = null
var _icon_material: ShaderMaterial = null
var _swatch: Dictionary = {}
var _swatch_view: FinishSwatch = null
var _label: Label = null
var _box: StyleBoxFlat = null
var _focus_box: StyleBoxFlat = null
var _hovered := false


func _ready() -> void:
	if id == &"":
		custom_minimum_size = Vector2(Tokens.TOOL_TILE_W, Tokens.TOOL_TILE_H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	_layout()
	_apply()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


## `entry` is a CreatorCatalog.normalize() row.
func setup(entry: Dictionary) -> void:
	id = StringName(str(entry.get("id", &"")))
	_label_text = str(entry.get("label", CreatorCatalog.humanize(id)))
	_hint = str(entry.get("hint", ""))
	available = bool(entry.get("available", true))
	var icon_name := StringName(str(entry.get("icon", "")))
	if icon_name == &"":
		icon_name = &"ti-square-rounded"
	_icon = Icons.get_icon(icon_name)
	var swatch: Variant = entry.get("swatch", {})
	_swatch = (swatch as Dictionary).duplicate() if swatch is Dictionary else {}
	mouse_filter = Control.MOUSE_FILTER_STOP if available else Control.MOUSE_FILTER_PASS
	focus_mode = Control.FOCUS_ALL if available else Control.FOCUS_NONE
	tooltip_text = _tooltip()
	custom_minimum_size = tile_size_for(entry)
	_build()
	_apply()
	_layout()


func set_selected(value: bool) -> void:
	if selected == value:
		return
	selected = value
	_apply()
	queue_redraw()


## The tile size a catalog row asks for: the tall swatch card, or the compact pill.
static func tile_size_for(entry: Dictionary) -> Vector2:
	var swatch: Variant = entry.get("swatch", {})
	if swatch is Dictionary and not (swatch as Dictionary).is_empty():
		return Vector2(Tokens.TOOL_TILE_W, Tokens.TOOL_TILE_H)
	return Vector2(COMPACT_W, COMPACT_H)


func is_compact() -> bool:
	return not has_swatch()


## True when a click or Enter would send the tool intent.
func is_available() -> bool:
	return available


## True when the tile draws a material swatch instead of its icon.
func has_swatch() -> bool:
	return not _swatch.is_empty()


func get_swatch_view() -> FinishSwatch:
	return _swatch_view


func is_icon_visible() -> bool:
	return _icon_rect != null and _icon_rect.visible


## The fill painted right now, so a test can assert the pressed rendering.
func get_background_color() -> Color:
	if selected:
		return Tokens.INK_900
	if not available:
		return Tokens.PEARL_100
	if _hovered:
		return Tokens.PEARL_0
	return Tokens.PEARL_50


func activate() -> void:
	if available:
		pressed.emit(id)


func _build() -> void:
	if _label != null:
		return
	_icon_rect = TextureRect.new()
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The 48 px SVG import must not force a 48 px icon inside a 22 px slot.
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon_rect.material = _icon_material
	add_child(_icon_rect)

	_swatch_view = FinishSwatch.new()
	_swatch_view.visible = false
	add_child(_swatch_view)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.max_lines_visible = 2
	_label.custom_minimum_size = Vector2(60.0, 18.0)
	_label.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	add_child(_label)

	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

	_box = StyleBoxFlat.new()
	_box.set_corner_radius_all(Tokens.TOOL_TILE_RADIUS)
	_box.set_border_width_all(1)
	_focus_box = StyleBoxFlat.new()
	_focus_box.set_corner_radius_all(Tokens.TOOL_TILE_RADIUS)
	_focus_box.set_border_width_all(2)
	_focus_box.border_color = Tokens.BLUE_500
	_focus_box.bg_color = Color(1, 1, 1, 0)


func _draw() -> void:
	if _box == null:
		return
	_box.bg_color = get_background_color()
	_box.border_color = Tokens.LINE
	draw_style_box(_box, Rect2(Vector2.ZERO, size))
	if has_focus():
		draw_style_box(_focus_box, Rect2(Vector2.ZERO, size))


func _gui_input(event: InputEvent) -> void:
	if not available:
		return
	# A plain Control does not fire on Enter the way a BaseButton does, so the
	# focus ring on this tile would be decorative without this branch.
	if event.is_action_pressed(&"ui_accept"):
		activate()
		accept_event()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			activate()
			accept_event()


func _apply() -> void:
	_apply_label()
	_apply_icon()
	_apply_swatch()


func _apply_label() -> void:
	if _label == null:
		return
	_label.text = _label_text
	var color := Tokens.TEXT_900
	if not available:
		color = Tokens.TEXT_400
	elif selected:
		color = Tokens.PEARL_0
	_label.add_theme_color_override("font_color", color)


func _apply_icon() -> void:
	if _icon_rect == null:
		return
	_icon_rect.visible = not has_swatch()
	_icon_rect.texture = _icon
	if _icon_material == null:
		return
	var tint := Tokens.INK_700
	if not available:
		tint = Tokens.TEXT_400
	elif selected:
		tint = Tokens.PEARL_0
	_icon_material.set_shader_parameter("tint", tint)


## The swatch keeps full colour on an unavailable tile: seeing the material is
## the point, and the grey label and tooltip already say it cannot be picked.
func _apply_swatch() -> void:
	if _swatch_view == null:
		return
	_swatch_view.visible = has_swatch()
	if has_swatch():
		_swatch_view.setup(_swatch)


func _layout() -> void:
	if _icon_rect == null or _label == null:
		return
	# A wrapping Label measures its height at its current width; use the tile's
	# declared minimum before the container has assigned a size, or the first pass
	# reports one line per character.
	var tile_width := maxf(size.x, custom_minimum_size.x)
	var tile_height := maxf(size.y, custom_minimum_size.y)
	if is_compact():
		var small := float(Tokens.ROW_TILE_ICON)
		_icon_rect.position = Vector2(Tokens.ROW_TILE_PAD_H, (tile_height - small) * 0.5)
		_icon_rect.size = Vector2(small, small)
		var text_left := Tokens.ROW_TILE_PAD_H + small + 7.0
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_label.clip_text = true
		_label.max_lines_visible = 1
		_label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		_label.position = Vector2(text_left, 0.0)
		_label.size = Vector2(maxf(tile_width - text_left - 6.0, 8.0), tile_height)
		return
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.clip_text = false
	_label.max_lines_visible = 2
	_label.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	var icon_size := float(Tokens.TOOL_TILE_ICON)
	_icon_rect.position = Vector2((size.x - icon_size) * 0.5, 12.0)
	_icon_rect.size = Vector2(icon_size, icon_size)
	var label_top := 12.0 + icon_size + float(Tokens.TOOL_TILE_GAP)
	if has_swatch():
		_swatch_view.position = Vector2(SWATCH_INSET, SWATCH_INSET)
		_swatch_view.size = Vector2(maxf(tile_width - SWATCH_INSET * 2.0, 8.0), SWATCH_H)
		label_top = SWATCH_INSET + SWATCH_H + SWATCH_GAP
	_label.position = Vector2(6.0, label_top)
	_label.size = Vector2(maxf(tile_width - 12.0, 8.0), maxf(tile_height - label_top - 6.0, 8.0))


func _tooltip() -> String:
	if not available:
		if _hint.is_empty():
			return "%s — not available yet" % _label_text
		return "%s — not available yet. %s" % [_label_text, _hint]
	return _hint if not _hint.is_empty() else _label_text


func _on_hover(value: bool) -> void:
	_hovered = value
	queue_redraw()
