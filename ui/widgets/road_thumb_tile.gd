class_name RoadThumbTile
extends Control
## One cell of the Landscape > Roads picker: a top-down picture of the cross-section
## (sidewalks, parking, lanes, median) drawn from the variant's profile numbers, and
## the type and width under it. Two drawer rows tall, so a row of them reads as a
## grid of thumbnails. Emits pressed(id); the drawer turns that into the action.

signal pressed(id: StringName)

const WIDTH := 132.0
const HEIGHT := 88.0
const PAD := 5.0
const IMAGE_H := 44.0

const C_SIDEWALK := Color(0.82, 0.81, 0.78)
const C_CURB := Color(0.66, 0.66, 0.64)
const C_ASPHALT := Color(0.26, 0.27, 0.30)
const C_PARKING := Color(0.34, 0.35, 0.38)
const C_PAINT := Color(0.96, 0.96, 0.94)
const C_YELLOW := Color(0.95, 0.78, 0.25)
const C_GRASS := Color(0.42, 0.62, 0.30)
const C_RAISED := Color(0.72, 0.72, 0.70)
const C_PAVING := Color(0.78, 0.66, 0.55)
const C_BIKE := Color(0.62, 0.32, 0.28)

var id: StringName = &""
var selected := false

var _type_text := ""
var _width_text := ""
var _profile: Dictionary = {}
var _hovered := false


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func() -> void: _set_hover(true))
	mouse_exited.connect(func() -> void: _set_hover(false))


## `row` is a RoadService.get_picker_variants() entry.
func setup(row: Dictionary) -> void:
	id = StringName(str(row.get("id", "")))
	_type_text = str(row.get("type", ""))
	var profile: Variant = row.get("profile", {})
	_profile = (profile as Dictionary).duplicate() if profile is Dictionary else {}
	var width := float(_profile.get("width_m", 0.0))
	_width_text = "%s · %.1f m" % [str(row.get("width_label", "")), width]
	tooltip_text = "%s, %s. Click the start and end, or drag to draw." % [_type_text, _width_text]
	queue_redraw()


func set_selected(value: bool) -> void:
	selected = value
	queue_redraw()


func get_type_text() -> String:
	return _type_text


func get_width_text() -> String:
	return _width_text


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
			accept_event()
			pressed.emit(id)


func _set_hover(value: bool) -> void:
	_hovered = value
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(Tokens.TOOL_TILE_RADIUS)
	box.bg_color = Tokens.PEARL_0 if not _hovered else Color(1, 1, 1)
	box.border_color = Tokens.INK_900 if selected else Tokens.LINE
	box.set_border_width_all(3 if selected else 1)
	draw_style_box(box, rect)

	var image := Rect2(PAD, PAD, size.x - PAD * 2.0, IMAGE_H)
	draw_rect(image, C_GRASS.lerp(Color.WHITE, 0.15))
	_draw_section(image)

	var font := get_theme_default_font()
	var y := image.end.y + 15.0
	var compact := size.x < 116
	var width := "%.1f m" % float(_profile.get("width_m", 0.0)) if compact else _width_text
	draw_string(font, Vector2(PAD, y), _type_text, HORIZONTAL_ALIGNMENT_CENTER, size.x - PAD * 2.0, Tokens.FS_CAPTION if compact else Tokens.FS_LABEL, Tokens.TEXT_900)
	draw_string(font, Vector2(PAD, y + 15.0), width, HORIZONTAL_ALIGNMENT_CENTER, size.x - PAD * 2.0, Tokens.FS_CAPTION, Tokens.INK_800)


## The cross-section, left curb at the top: bands are stacked downward at a scale
## that fits the widest variant in the image height, so widths compare at a glance.
func _draw_section(image: Rect2) -> void:
	var kind := int(_profile.get("kind", 0))
	var lane_w := float(_profile.get("lane_width", 3.4))
	var side_l := float(_profile.get("sidewalk_l", 0.0))
	var side_r := float(_profile.get("sidewalk_r", 0.0))
	var bands: Array = [] ## [width_m, kind]
	if kind == RoadProfile.Kind.WALKWAY or kind == RoadProfile.Kind.BIKE:
		# Paths: a paved strip with soft verges, no lanes.
		bands.append([side_l, &"verge"])
		bands.append([lane_w, &"bike" if kind == 2 else &"paving"])
		bands.append([side_r, &"verge"])
	else:
		var park_l := _parking_width(int(_profile.get("parking_l", 0)))
		var park_r := _parking_width(int(_profile.get("parking_r", 0)))
		var median_type := int(_profile.get("median_type", 0))
		var median_w := float(_profile.get("median_width", 0.0)) if median_type != 0 else 0.0
		bands.append([side_l, &"sidewalk"])
		bands.append([park_l, &"parking"])
		for i in int(_profile.get("lane_back", 1)):
			bands.append([lane_w, &"lane_back"])
		bands.append([median_w, StringName("median_%d" % median_type)])
		for i in int(_profile.get("lane_fwd", 1)):
			bands.append([lane_w, &"lane_fwd"])
		bands.append([park_r, &"parking"])
		bands.append([side_r, &"sidewalk"])
	var total := 0.0
	for band in bands:
		total += float(band[0])
	if total <= 0.0:
		return
	# Compare every cross-section against the widest street.
	var scale := image.size.y / maxf(total, 16.8)
	var y := image.position.y + (image.size.y - total * scale) * 0.5
	var previous := &""
	for band in bands:
		var height := float(band[0]) * scale
		if height <= 0.0:
			continue
		var band_rect := Rect2(image.position.x, y, image.size.x, height)
		var band_kind: StringName = band[1]
		_draw_band(band_rect, band_kind, previous)
		previous = band_kind
		y += height


func _draw_band(rect: Rect2, kind: StringName, previous: StringName) -> void:
	match kind:
		&"sidewalk":
			draw_rect(rect, C_SIDEWALK)
		&"verge":
			draw_rect(rect, C_GRASS)
		&"paving":
			draw_rect(rect, C_PAVING)
		&"bike":
			draw_rect(rect, C_BIKE)
			_dashes(rect.position.y + rect.size.y * 0.5, rect, C_PAINT, 4.0, 3.0)
		&"parking":
			draw_rect(rect, C_PARKING)
			var x := rect.position.x + 3.0
			while x < rect.end.x:
				draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), C_PAINT, 1.0)
				x += 9.0
		&"lane_back", &"lane_fwd":
			draw_rect(rect, C_ASPHALT)
			if previous == kind:
				# Same direction as the lane above: a white broken line between them.
				_dashes(rect.position.y, rect, C_PAINT, 5.0, 4.0)
			elif previous == &"lane_back" and kind == &"lane_fwd" \
					and int(_profile.get("lane_fwd", 1)) + int(_profile.get("lane_back", 1)) > 2:
				# Residential streets have no centre line.
				draw_line(Vector2(rect.position.x, rect.position.y - 0.6), Vector2(rect.end.x, rect.position.y - 0.6), C_YELLOW, 1.0)
				draw_line(Vector2(rect.position.x, rect.position.y + 0.6), Vector2(rect.end.x, rect.position.y + 0.6), C_YELLOW, 1.0)
		&"median_1":
			draw_rect(rect, C_ASPHALT)
			draw_rect(rect, C_YELLOW, false, 1.0)
		&"median_2":
			draw_rect(rect, C_RAISED)
		&"median_3":
			draw_rect(rect, C_GRASS)
			var x2 := rect.position.x + 5.0
			while x2 < rect.end.x:
				draw_circle(Vector2(x2, rect.position.y + rect.size.y * 0.5), minf(rect.size.y * 0.45, 3.0), C_GRASS.darkened(0.35))
				x2 += 12.0
	if kind == &"sidewalk" and rect.size.y > 1.0:
		draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y), C_CURB, 1.0)


func _dashes(y: float, rect: Rect2, color: Color, dash: float, gap: float) -> void:
	var x := rect.position.x
	while x < rect.end.x:
		draw_line(Vector2(x, y), Vector2(minf(x + dash, rect.end.x), y), color, 1.0)
		x += dash + gap


static func _parking_width(kind: int) -> float:
	match kind:
		1:
			return 2.4
		2:
			return 4.8
	return 0.0
