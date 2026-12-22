class_name TerrainTool
extends ToolBase
## The terrain sculpt tool (P1.1 item 6; skills/02 §3, skills/11 §9).
##
## One stroke = one TerrainCommand. Ticks run at a fixed 30 Hz regardless of frame
## rate so a stroke replays byte-identically. The tool captures the pre-stroke bytes
## for every pixel it is about to touch BEFORE touching it, expanding the capture
## rect as the pointer drags; Esc restores those bytes and pushes nothing.

signal stroke_committed(cost_cents: int)

const TICK_HZ := 30.0
const TICK_SECONDS := 1.0 / TICK_HZ
const MAX_TICKS_PER_FRAME := 8

var brush := TerrainBrush.new()

var _canvas: TerrainCanvas
var _armed := false
var _pressed := false
var _ticks := 0
var _tick_accumulator := 0.0
var _stroke_rect := Rect2i()
var _before_floats := PackedFloat32Array()
var _cut_m3 := 0.0
var _fill_m3 := 0.0
var _options: Array[ToolOption] = []


func _init() -> void:
	tool_id = &"terrain_brush"
	display_name = "Terraform"
	icon_name = &"terrain"


func _ready() -> void:
	_ensure_options()
	set_process(true)


func _process(delta: float) -> void:
	if not _pressed or not _armed:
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
	super.deactivate()


# --- pointer / stroke -------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			if not bool(ground_hit.get("hit", false)):
				EventBus.toast.emit(1, "Click the ground to sculpt terrain.")
				return true
			var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
			begin_stroke(Vector2(point.x, point.z))
			return true
		if _armed:
			commit()
			return true
		return false

	if event is InputEventMouseMotion:
		if not _armed:
			return false
		if bool(ground_hit.get("hit", false)):
			var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
			brush.center = Vector2(point.x, point.z)
		return true

	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and key.keycode == KEY_ESCAPE:
			cancel()
			return true
	return false


func begin_stroke(at: Vector2) -> bool:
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
	brush.protected_mask = TerrainProtection.build_mask(_canvas)
	brush.begin(_canvas, at)
	if TerrainProtection.covers(brush.protected_mask, _canvas, at):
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
	return true


## One fixed-dt tick. Public so tests replay a stroke without a frame loop.
func tick_stroke(tick_seconds: float) -> Dictionary:
	var empty := {"rect": Rect2(), "pixel_rect": Rect2i(), "cut_m3": 0.0, "fill_m3": 0.0, "pixels_changed": 0}
	if not _armed or get_canvas() == null:
		return empty
	# Capture the bytes for the disc BEFORE the brush writes to it.
	var next_rect := brush.get_pixel_rect(_canvas)
	_expand_capture(next_rect)
	var result := brush.tick(_canvas, tick_seconds)
	_cut_m3 += float(result.get("cut_m3", 0.0))
	_fill_m3 += float(result.get("fill_m3", 0.0))
	_ticks += 1
	return result


## Finish the stroke: build one command, charge exactly the previewed cents.
## A refusal rolls the live stroke back to the pre-stroke bytes.
func commit() -> bool:
	if not _armed or get_canvas() == null:
		return false
	if _ticks == 0:
		tick_stroke(TICK_SECONDS)
	_armed = false
	_pressed = false
	if _stroke_rect.size.x <= 0 or _stroke_rect.size.y <= 0 or _before_floats.is_empty():
		_clear_stroke()
		return false

	var canvas := get_canvas()
	var before := _before_floats.to_byte_array()
	var after := canvas.get_region_bytes(_stroke_rect)
	# A stroke wholly on protected ground moved nothing and earns no undo step.
	if before == after:
		_clear_stroke()
		return false
	var cost := SitePrepCalculator.grading_fee_cents({"cut_m3": _cut_m3, "fill_m3": _fill_m3})
	var command := TerrainCommand.new(canvas, _stroke_rect, before, after, -cost)
	command.moved_m3 = _cut_m3 + _fill_m3

	if not CommandStack.commit(command):
		canvas.set_region_bytes(_stroke_rect, before)
		_clear_stroke()
		return false

	_clear_stroke()
	stroke_committed.emit(-cost)
	return true


## Esc: discard the stroke and put the world back exactly as it was.
func cancel() -> void:
	if not _armed:
		return
	var canvas := get_canvas()
	if canvas != null and not _before_floats.is_empty() and _stroke_rect.size.x > 0:
		canvas.set_region_bytes(_stroke_rect, _before_floats.to_byte_array())
	_armed = false
	_pressed = false
	_clear_stroke()


func is_armed() -> bool:
	return _armed


## Expand the undo snapshot to cover a new disc without losing earlier bytes.
## The area added by the union was never touched (every touched pixel is inside
## the old rect), so the current heights are still the pre-stroke heights there.
func _expand_capture(next_rect: Rect2i) -> void:
	if next_rect.size.x <= 0 or next_rect.size.y <= 0:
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
	_stroke_rect = Rect2i()
	_before_floats = PackedFloat32Array()
	_cut_m3 = 0.0
	_fill_m3 = 0.0
	_ticks = 0
	_tick_accumulator = 0.0


# --- options and cost -------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	_ensure_options()
	return _options


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var index := TerrainBrush.MODE_LABELS.find(str(value))
			if index >= 0:
				brush.mode = index
		&"radius":
			brush.radius = clampf(float(value), TerrainConfig.MIN_BRUSH_RADIUS, TerrainConfig.MAX_BRUSH_RADIUS)
		&"strength":
			brush.strength = clampf(float(value), 0.0, 1.0)
		&"depth":
			brush.water_depth = clampf(float(value), 0.1, 12.0)
	_refresh_option_values()


## The same SitePrepCalculator call the command charges: one function, two consumers.
func get_cost_preview() -> Dictionary:
	var cost := SitePrepCalculator.grading_fee_cents({"cut_m3": _cut_m3, "fill_m3": _fill_m3})
	var total := -cost
	return {
		"items": [
			{"label": "Earthworks", "cents": total},
			{"label": "Demolition", "cents": 0},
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
