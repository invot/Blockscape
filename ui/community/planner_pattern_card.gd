class_name PlannerPatternCard
extends Button
## One pattern card (DESIGN.md §11 `patterns`): a label and a thumbnail drawn from
## the snapshot's preview polylines. Nothing is invented: an empty preview draws the
## card frame only, so a later prompt can fill it without a UI edit.

signal pattern_selected(id: StringName)

const CARD_WIDTH := 112.0
const CARD_HEIGHT := 84.0
const THUMB_INSET := 10.0
const THUMB_TOP := 7.0
## A full 22 px band under the thumbnail: the label never touches the art, and a 12 px
## left inset plus a 7 px baseline inset keep every glyph inside the R_SM corner arc.
const LABEL_BAND := 22.0
const LABEL_INSET := 12.0
const LABEL_GAP := 3.0
const LABEL_BASELINE_INSET := 7.0
const LINE_WIDTH := 1.5
## A presets row has no thumbnail to show; a full 84 px card for a word would push
## the bottom panel past 720p (CP5.4 probe). Compact keeps the same button, tooltip
## and press path and draws one label line.
const COMPACT_HEIGHT := 28.0

var id: StringName = &""
var _label_text := ""
var _polylines: Array[PackedVector2Array] = []
var _compact := false


func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle_mode = true
	# A pill radius clips the bottom-left label off the dark fill, leaving white ink
	# on pearl; a small rounded rect keeps every glyph on its own background.
	add_theme_stylebox_override("normal", _card_box(Tokens.PEARL_50, Tokens.LINE))
	add_theme_stylebox_override("hover", _card_box(Tokens.PEARL_0, Tokens.LINE))
	add_theme_stylebox_override("pressed", _card_box(Tokens.INK_900, Color(1, 1, 1, 0)))
	add_theme_stylebox_override("hover_pressed", _card_box(Tokens.INK_900, Color(1, 1, 1, 0)))
	add_theme_stylebox_override("focus", _card_box(Color(1, 1, 1, 0), Tokens.BLUE_500, 2))
	add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	if not pressed.is_connected(_on_pressed):
		pressed.connect(_on_pressed)
	if not toggled.is_connected(_on_toggled):
		toggled.connect(_on_toggled)


func setup(card_id: StringName, label: String, preview: Variant) -> void:
	id = card_id
	_label_text = label
	_polylines = _normalise(preview)
	tooltip_text = "%s pattern" % (label if not label.is_empty() else String(card_id))
	queue_redraw()


## Label-only height, for a preset with no thumbnail polylines.
func set_compact(value: bool) -> void:
	_compact = value
	custom_minimum_size = Vector2(CARD_WIDTH, COMPACT_HEIGHT if value else CARD_HEIGHT)
	queue_redraw()


func is_compact() -> bool:
	return _compact


func _card_box(bg: Color, border: Color, border_width: int = 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(Tokens.R_SM)
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_content_margin_all(0)
	return box


func set_pattern_active(value: bool) -> void:
	if button_pressed == value:
		queue_redraw()
		return
	set_pressed_no_signal(value)
	queue_redraw()


func get_polylines() -> Array[PackedVector2Array]:
	return _polylines


func activate() -> void:
	_on_pressed()


func _on_pressed() -> void:
	pattern_selected.emit(id)


func _on_toggled(_pressed: bool) -> void:
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var ink := Tokens.PEARL_0 if button_pressed else Tokens.BLUE_600
	var card := get_card_size()
	var text_color := Tokens.PEARL_0 if button_pressed else Tokens.TEXT_900
	if _compact:
		var compact_font := get_theme_font("font")
		var compact_size := get_theme_font_size("font_size")
		draw_string(
			compact_font,
			Vector2(LABEL_INSET, floorf(card.y * 0.5 + compact_size * 0.35)),
			_label_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			maxf(card.x - LABEL_INSET * 2.0, 1.0),
			compact_size,
			text_color
		)
		return
	var thumb := get_thumbnail_rect()
	for line in _polylines:
		if line.size() < 2:
			continue
		draw_polyline(_fit(line, thumb), ink, LINE_WIDTH, true)
	var font := get_theme_font("font")
	var font_size := get_theme_font_size("font_size")
	draw_string(
		font,
		Vector2(LABEL_INSET, card.y - LABEL_BASELINE_INSET),
		_label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		maxf(card.x - LABEL_INSET * 2.0, 1.0),
		font_size,
		text_color
	)


## The size the card's own drawing uses. Before the first container pass `size` is
## zero, so the minimum size is the honest answer for geometry checks.
func get_card_size() -> Vector2:
	if size.x > 0.0 and size.y > 0.0:
		return size
	return custom_minimum_size


## The thumbnail's drawing rect, above the label band with LABEL_GAP between them.
func get_thumbnail_rect() -> Rect2:
	var card := get_card_size()
	return Rect2(
		Vector2(THUMB_INSET, THUMB_TOP),
		Vector2(
			maxf(card.x - THUMB_INSET * 2.0, 1.0),
			maxf(card.y - THUMB_TOP - LABEL_BAND - LABEL_GAP, 1.0)
		)
	)


## The label's text box. Its left inset clears the R_SM arc and its bottom keeps
## descenders off the rounded lower edge.
func get_label_rect() -> Rect2:
	var card := get_card_size()
	return Rect2(
		Vector2(LABEL_INSET, card.y - LABEL_BAND),
		Vector2(
			maxf(card.x - LABEL_INSET * 2.0, 1.0),
			LABEL_BAND - LABEL_BASELINE_INSET
		)
	)


func get_label_text() -> String:
	return _label_text


## Accept a single polyline, an array of polylines or an array of points.
func _normalise(preview: Variant) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if preview is PackedVector2Array:
		var single: PackedVector2Array = preview
		if single.size() >= 2:
			out.append(single)
		return out
	if preview is Array:
		var rows: Array = preview
		if rows.is_empty():
			return out
		if rows[0] is Vector2:
			var points := PackedVector2Array()
			for point in rows:
				if point is Vector2:
					points.append(point)
			if points.size() >= 2:
				out.append(points)
			return out
		for row in rows:
			if row is PackedVector2Array:
				var line: PackedVector2Array = row
				if line.size() >= 2:
					out.append(line)
			elif row is Array:
				var points := PackedVector2Array()
				for point in row:
					if point is Vector2:
						points.append(point)
				if points.size() >= 2:
					out.append(points)
	return out


## Scale a polyline into `rect` without distorting it; an empty extent centres.
func _fit(points: PackedVector2Array, rect: Rect2) -> PackedVector2Array:
	var min_point := points[0]
	var max_point := points[0]
	for point in points:
		min_point = min_point.min(point)
		max_point = max_point.max(point)
	var span := max_point - min_point
	var scale := minf(
		rect.size.x / maxf(span.x, 0.001),
		rect.size.y / maxf(span.y, 0.001)
	)
	var offset := rect.position + (rect.size - span * scale) * 0.5
	var out := PackedVector2Array()
	for point in points:
		out.append(offset + (point - min_point) * scale)
	return out
