class_name PlannerPatternCard
extends Button
## One pattern card (DESIGN.md §11 `patterns`): a label and a thumbnail drawn from
## the snapshot's preview polylines. Nothing is invented: an empty preview draws the
## card frame only, so a later prompt can fill it without a UI edit.

signal pattern_selected(id: StringName)

const CARD_WIDTH := 110.0
const CARD_HEIGHT := 78.0
const THUMB_INSET := 8.0
const THUMB_TOP := 6.0
const LABEL_HEIGHT := 18.0
const LINE_WIDTH := 1.5

var id: StringName = &""
var _label_text := ""
var _polylines: Array[PackedVector2Array] = []


func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle_mode = true
	theme_type_variation = &"PillButton"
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
	var thumb := Rect2(
		Vector2(THUMB_INSET, THUMB_TOP),
		Vector2(maxf(size.x - THUMB_INSET * 2.0, 1.0), maxf(size.y - THUMB_TOP - LABEL_HEIGHT, 1.0))
	)
	for line in _polylines:
		if line.size() < 2:
			continue
		draw_polyline(_fit(line, thumb), ink, LINE_WIDTH, true)
	var font := get_theme_font("font")
	var font_size := get_theme_font_size("font_size")
	var text_color := Tokens.PEARL_0 if button_pressed else Tokens.TEXT_900
	draw_string(
		font,
		Vector2(THUMB_INSET, size.y - 5.0),
		_label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		maxf(size.x - THUMB_INSET * 2.0, 1.0),
		font_size,
		text_color
	)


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
