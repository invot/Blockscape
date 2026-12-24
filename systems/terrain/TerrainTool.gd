class_name TerrainTool
extends ToolBase
## The terrain sculpt tool (P1.1 item 6; skills/02 §3, skills/11 §9).
##
## Sculpt at 30 Hz or space landscape stamps by distance. Both gestures capture
## one undo region for the whole stroke. Esc restores it and pushes nothing.

signal stroke_committed(cost_cents: int)
## The player has just planted here (world x and z): new plants there may grow in.
signal planted(area: Rect2)

const TICK_HZ := 30.0
const TICK_SECONDS := 1.0 / TICK_HZ
const MAX_TICKS_PER_FRAME := 8
const STROKES: Array[String] = ["Plant", "Remove"]
## A held brush reports a change this often, milliseconds.
const REPORT_MS := 160
## What a mode moves or plants, as the sounds and the dust know it. Others move soil.
const MATERIALS := {
	TerrainBrush.Mode.DESERT: &"sand_soil", TerrainBrush.Mode.BEACH: &"sand_soil", TerrainBrush.Mode.PLAZA: &"flagstone",
	TerrainBrush.Mode.TRAIL: &"dirt", TerrainBrush.Mode.WOODLAND: &"tree", TerrainBrush.Mode.EVERGREENS: &"tree",
	TerrainBrush.Mode.ORCHARD: &"tree", TerrainBrush.Mode.FLOWERS: &"flower", TerrainBrush.Mode.CLEARING: &"vegetation",
}

var brush := TerrainBrush.new()

var _canvas: TerrainCanvas
var _armed := false
var _pressed := false
var _ticks := 0
var _tick_accumulator := 0.0
var _stroke_rect := Rect2i()
var _before_floats := PackedFloat32Array()
var _before_cover: Image
var _last_stamp := Vector2.ZERO
var _hover := Vector2.INF
var _radii: Dictionary = {}
## The brush has one `strength`; as "Density" of the planting modes it is a value of its own.
## planting? -> what was last set there.
var _strengths := {false: brush.strength, true: brush.strength}
var _cut_m3 := 0.0
var _fill_m3 := 0.0
var _options: Array[ToolOption] = []
var _reported_ms := 0


func _init() -> void:
	tool_id = &"terrain_brush"
	display_name = "Terraform"
	icon_name = &"terrain"


func _ready() -> void:
	_ensure_options()
	set_process(true)


func _process(delta: float) -> void:
	if not _pressed or not _armed or brush.is_stamp() or _hover == Vector2.INF:
		return
	_tick_accumulator += delta
	var ticks := 0
	while _tick_accumulator >= TICK_SECONDS and ticks < MAX_TICKS_PER_FRAME:
		_tick_accumulator -= TICK_SECONDS
		tick_stroke(TICK_SECONDS)
		ticks += 1
	if ticks >= MAX_TICKS_PER_FRAME:
		_tick_accumulator = 0.0


## Tests and the fallback input bridge supply the canvas directly; in the real
## tree the service owns it.
func set_canvas(canvas: TerrainCanvas) -> void:
	_canvas = canvas


func get_canvas() -> TerrainCanvas:
	if _canvas == null or not is_instance_valid(_canvas):
		_canvas = TerrainService.get_canvas()
	return _canvas


func activate() -> void:
	_ensure_options()
	_canvas = get_canvas()
	_tick_accumulator = 0.0


func deactivate() -> void:
	cancel()
	_preview(Vector2.INF)
	super.deactivate()


func _preview(at: Vector2) -> void:
	_hover = at
	if is_instance_valid(_canvas) and _canvas.is_inside_tree():
		var ring := Vector3.ZERO if at == Vector2.INF else Vector3(at.x, at.y, brush.radius)
		_canvas.get_surface_material().set_shader_parameter(&"brush", ring)


func _drag_to(at: Vector2) -> void:
	if brush.is_stamp():
		# Fill gaps even if a fast drag crosses the district in one input event.
		var stride := maxf(brush.radius * 0.27, _canvas.get_pixel_spacing())
		var start := _last_stamp
		var delta := at - start
		var direction := delta.normalized()
		for i in range(1, floori(delta.length() / stride) + 1):
			brush.center = start + direction * stride * i
			tick_stroke(TICK_SECONDS)
	brush.center = at


# --- pointer / stroke -------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventMouse:
		var pos: Vector3 = ground_hit.get("position", Vector3.ZERO)
		var at := Vector2(pos.x, pos.z)
		_preview(at if ground_hit.get("hit", false) and GridManager.is_in_bounds(at) else Vector2.INF)
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			if _hover == Vector2.INF:
				EventBus.toast.emit(1, "Click the ground to sculpt terrain.")
				return true
			begin_stroke(_hover)
			return true
		if _armed:
			if _hover != Vector2.INF:
				_drag_to(_hover)
			commit()
			return true
		return false

	if event is InputEventMouseMotion:
		if not _armed:
			return false
		if _hover != Vector2.INF:
			_drag_to(_hover)
		return true

	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and key.keycode == KEY_ESCAPE:
			cancel()
			return true
	return false


func begin_stroke(at: Vector2) -> bool:
	if _armed or not GridManager.is_in_bounds(at):
		return false
	_canvas = get_canvas()
	if _canvas == null:
		push_warning("TerrainTool.begin_stroke(): no terrain canvas is available.")
		EventBus.notice_posted.emit({
			"text": "That tool isn't available in this game.",
			"severity": 1,
			"focus": Vector3(at.x, TerrainService.get_height_at(at.x, at.y), at.y),
		})
		return false
	brush.clamp_settings()
	if brush.mode in [TerrainBrush.Mode.WATER, TerrainBrush.Mode.RIVER, TerrainBrush.Mode.LAKE]:
		brush.protected_mask = TerrainProtection.water_mask(_canvas)
	elif brush.is_garden():
		brush.protected_mask = TerrainProtection.planting_mask(_canvas)
		brush.ground_cover = ServiceLocator.get_service(GroundCover.SERVICE_KEY) as GroundCover
	else:
		brush.protected_mask = TerrainProtection.build_mask(_canvas)
	brush.begin(_canvas, at)
	if not brush.is_garden() and TerrainProtection.covers(brush.protected_mask, _canvas, at):
		EventBus.notice_posted.emit({
			"text": "Roads and lots with buildings keep their level. Remove them first to reshape this ground.",
			"severity": 0,
		})
	_armed = true
	_pressed = true
	_ticks = 0
	_tick_accumulator = 0.0
	_stroke_rect = Rect2i()
	_before_floats = PackedFloat32Array()
	_cut_m3 = 0.0
	_fill_m3 = 0.0
	_preview(at)
	if brush.is_stamp():
		tick_stroke(TICK_SECONDS)
	return true


## One fixed-dt tick. Public so tests replay a stroke without a frame loop.
func tick_stroke(tick_seconds: float) -> Dictionary:
	var empty := {"rect": Rect2(), "pixel_rect": Rect2i(), "cut_m3": 0.0, "fill_m3": 0.0, "pixels_changed": 0}
	if not _armed or get_canvas() == null:
		return empty
	# Capture the bytes for the disc BEFORE the brush writes to it.
	var next_rect := brush.get_pixel_rect(_canvas)
	_expand_capture(next_rect)
	var result: Dictionary
	if brush.is_stamp():
		_last_stamp = brush.center
		result = brush.stamp(_canvas, _before_floats, _before_cover)
	else:
		result = brush.tick(_canvas, tick_seconds)
	_cut_m3 += float(result.get("cut_m3", 0.0))
	_fill_m3 += float(result.get("fill_m3", 0.0))
	_ticks += 1
	if int(result.get("pixels_changed", 0)) > 0:
		if _sows():
			planted.emit(result["rect"])
		if Time.get_ticks_msec() - _reported_ms >= REPORT_MS:
			_reported_ms = Time.get_ticks_msec()
			_report(&"stroke", 0.3)
	return result


## Painting that adds plants, rather than taking them away.
func _sows() -> bool:
	return _plants(brush.mode) and not _clears()


## Only the garden brush can take away; `removes` stays set while another mode is chosen.
func _clears() -> bool:
	return brush.mode == TerrainBrush.Mode.CLEARING or (brush.removes and brush.mode == TerrainBrush.Mode.FLOWERS)


## For dust and sound (BM10.5.interface.md, 4). Nothing depends on it.
func _report(phase: StringName, strength: float) -> void:
	var clears := _clears()
	var at := brush.center
	GroundEvents.post(&"remove" if clears else &"plant" if _sows() else &"terrain", phase,
		&"vegetation" if clears else MATERIALS.get(brush.mode, &"soil"),
		Vector3(at.x, TerrainService.get_height_at(at.x, at.y), at.y), strength, &"terrain",
		{"reach_m": minf(brush.radius * 0.7, 5.0)})


## Finish the stroke: build one command, charge exactly the previewed cents.
## A refusal rolls the live stroke back to the pre-stroke bytes.
func commit() -> bool:
	if not _armed or get_canvas() == null:
		return false
	if _ticks == 0 or (brush.is_stamp() and brush.center != _last_stamp):
		tick_stroke(TICK_SECONDS)
	_armed = false
	_pressed = false
	if _stroke_rect.size.x <= 0 or _stroke_rect.size.y <= 0 or _before_floats.is_empty():
		_clear_stroke()
		return false

	var canvas := get_canvas()
	var before := _original_heights()
	var after := canvas.get_region_bytes(_stroke_rect)
	var old_cover := PackedByteArray()
	var new_cover := PackedByteArray()
	if _before_cover != null:
		old_cover = _before_cover.get_region(_stroke_rect).get_data()
		new_cover = canvas.cover.get_region(_stroke_rect).get_data()
	# A stroke wholly on protected ground moved nothing and earns no undo step.
	if before == after and old_cover == new_cover:
		_clear_stroke()
		return false
	var cost := SitePrepCalculator.grading_fee_cents({"cut_m3": _cut_m3, "fill_m3": _fill_m3})
	var command := TerrainCommand.new(canvas, _stroke_rect, before, after, -cost)
	command.before_cover = old_cover
	command.after_cover = new_cover
	command.moved_m3 = _cut_m3 + _fill_m3

	if not CommandStack.commit(command):
		if before != after:
			canvas.set_region_bytes(_stroke_rect, before)
		canvas.restore_cover(_stroke_rect, old_cover)
		_clear_stroke()
		return false

	if _sows():
		# Committing wrote the same paint once more.
		planted.emit(canvas.get_pixel_world_rect(command.pixel_rect))
	_report(&"accepted", clampf(brush.radius / 20.0, 0.25, 1.0))
	_clear_stroke()
	stroke_committed.emit(-cost)
	return true


## Esc: discard the stroke and put the world back exactly as it was.
func cancel() -> void:
	if not _armed:
		return
	var canvas := get_canvas()
	if canvas != null and not _before_floats.is_empty() and _stroke_rect.size.x > 0:
		canvas.set_region_bytes(_stroke_rect, _original_heights())
		if _before_cover != null:
			canvas.restore_cover(_stroke_rect, _before_cover.get_region(_stroke_rect).get_data())
	_armed = false
	_pressed = false
	_report(&"cancelled", 0.0)
	_clear_stroke()


func is_armed() -> bool:
	return _armed


func _original_heights() -> PackedByteArray:
	if _before_cover == null:
		return _before_floats.to_byte_array()
	var res := _canvas.get_resolution()
	var image := Image.create_from_data(res, res, false, Image.FORMAT_RF, _before_floats.to_byte_array())
	return image.get_region(_stroke_rect).get_data()


## Expand the undo snapshot to cover a new disc without losing earlier bytes.
## The area added by the union was never touched (every touched pixel is inside
## the old rect), so the current heights are still the pre-stroke heights there.
func _expand_capture(next_rect: Rect2i) -> void:
	if next_rect.size.x <= 0 or next_rect.size.y <= 0:
		return
	if brush.is_stamp():
		# A long river can span hundreds of stamps. Take one immutable source
		# instead of recopying a growing rectangle at every step. Only the
		# affected region is kept in history.
		if _before_cover == null:
			_before_cover = _canvas.cover.duplicate()
			_before_floats = _canvas.get_height_bytes().to_float32_array()
			_stroke_rect = next_rect
		else:
			_stroke_rect = _stroke_rect.merge(next_rect)
		return
	if _stroke_rect.size.x <= 0 or _stroke_rect.size.y <= 0:
		_stroke_rect = next_rect
		_before_floats = _canvas.get_height_region(next_rect)
		return

	var union := _stroke_rect.merge(next_rect)
	if union == _stroke_rect:
		return
	var values := _canvas.get_height_region(union)
	var old_width := _stroke_rect.size.x
	var old_height := _stroke_rect.size.y
	var new_width := union.size.x
	var offset_x := _stroke_rect.position.x - union.position.x
	var offset_y := _stroke_rect.position.y - union.position.y
	for row in old_height:
		var source := row * old_width
		var target := (row + offset_y) * new_width + offset_x
		for column in old_width:
			values[target + column] = _before_floats[source + column]
	_before_floats = values
	_stroke_rect = union


func _clear_stroke() -> void:
	_before_cover = null
	_stroke_rect = Rect2i()
	_before_floats = PackedFloat32Array()
	_cut_m3 = 0.0
	_fill_m3 = 0.0
	_ticks = 0
	_tick_accumulator = 0.0


# --- options and cost -------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	_ensure_options()
	var specs: Array[ToolOption] = [_options[0], _options[1]]
	match brush.mode:
		TerrainBrush.Mode.WATER, TerrainBrush.Mode.RIVER, TerrainBrush.Mode.LAKE:
			specs.append(_options[3])
		TerrainBrush.Mode.BEACH, TerrainBrush.Mode.TRAIL, TerrainBrush.Mode.CLEARING, TerrainBrush.Mode.PLAZA:
			pass
		TerrainBrush.Mode.FLOWERS:
			# Density keeps its place, third in every planting brush.
			if not brush.removes:
				_options[2].label = "Density"
				specs.append(_options[2])
			specs.append(_options[4])
		_:
			_options[2].label = "Density" if _plants(brush.mode) else "Strength"
			specs.append(_options[2])
	return specs


static func _plants(mode: int) -> bool:
	return mode >= TerrainBrush.Mode.WOODLAND


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var index := TerrainBrush.MODE_LABELS.find(str(value))
			if index < 0:
				index = TerrainBrush.OLD_LABELS.get(str(value), -1)
			if index >= 0 and index != brush.mode:
				cancel()
				_radii[brush.mode] = brush.radius
				_strengths[_plants(brush.mode)] = brush.strength
				brush.mode = index
				brush.strength = _strengths[_plants(index)]
				brush.radius = _radii.get(index, TerrainBrush.DEFAULT_RADII[index])
				if index in [TerrainBrush.Mode.RIVER, TerrainBrush.Mode.LAKE] and is_instance_valid(_canvas):
					brush.radius = maxf(brush.radius, 2.0 * _canvas.get_quad_spacing())
		&"radius":
			brush.radius = clampf(float(value), TerrainConfig.MIN_BRUSH_RADIUS, TerrainConfig.MAX_BRUSH_RADIUS)
		&"strength":
			brush.strength = clampf(float(value), 0.0, 1.0)
		&"depth":
			brush.water_depth = clampf(float(value), 0.1, 12.0)
		&"stroke":
			cancel()
			brush.removes = str(value) == STROKES[1] or (value is int and value == 1)
	_refresh_option_values()
	_preview(_hover)


## The same SitePrepCalculator call the command charges: one function, two consumers.
func get_cost_preview() -> Dictionary:
	var cost := SitePrepCalculator.grading_fee_cents({"cut_m3": _cut_m3, "fill_m3": _fill_m3})
	var total := -cost
	return {
		"items": [
			{"label": "%s · %s m radius" % [TerrainBrush.MODE_LABELS[brush.mode], str(brush.radius)], "cents": total},
		],
		"total_cents": total,
		"affordable": EconomyManager.can_afford(cost),
		"volume_m3": _cut_m3 + _fill_m3,
		"stroking": _armed,
	}


func _ensure_options() -> void:
	if not _options.is_empty():
		return
	_options = [
		_make_option(&"mode", "Mode", ToolOption.Kind.SELECT, TerrainBrush.MODE_LABELS[brush.mode], 0.0, 0.0, 0.0, PackedStringArray(TerrainBrush.MODE_LABELS), ""),
		_make_option(&"radius", "Radius", ToolOption.Kind.SLIDER, brush.radius, TerrainConfig.MIN_BRUSH_RADIUS, TerrainConfig.MAX_BRUSH_RADIUS, 1.0, PackedStringArray(), "m"),
		_make_option(&"strength", "Strength", ToolOption.Kind.SLIDER, brush.strength, 0.0, 1.0, 0.05, PackedStringArray(), ""),
		_make_option(&"depth", "Water depth", ToolOption.Kind.SLIDER, brush.water_depth, 0.5, 6.0, 0.5, PackedStringArray(), "m"),
		_make_option(&"stroke", "Stroke", ToolOption.Kind.SELECT, STROKES[0], 0.0, 0.0, 0.0, PackedStringArray(STROKES), ""),
	]


func _make_option(
	id: StringName,
	label: String,
	kind: ToolOption.Kind,
	value: Variant,
	min_value: float,
	max_value: float,
	step: float,
	option_labels: PackedStringArray,
	unit: String
) -> ToolOption:
	var option := ToolOption.new()
	option.id = id
	option.label = label
	option.kind = kind
	option.value = value
	option.min_value = min_value
	option.max_value = max_value
	option.step = step
	option.options = option_labels
	option.unit = unit
	return option


func _refresh_option_values() -> void:
	if _options.is_empty():
		return
	for option in _options:
		match option.id:
			&"mode":
				option.value = TerrainBrush.MODE_LABELS[brush.mode]
			&"radius":
				option.value = brush.radius
			&"strength":
				option.value = brush.strength
			&"depth":
				option.value = brush.water_depth
			&"stroke":
				option.value = STROKES[int(brush.removes)]
