class_name FenceTool
extends ToolBase
## Draws fences and garden walls, places gates, and changes a fence's style and height
## (BM6.3). Removing is the Bulldoze tool's job.
##
##   Draw    drag a line, or click corners and finish with a double-click, Enter or a click
##           on the last corner. A click on the first corner closes the loop.
##   Gate    click a fence to open it, or a gate to change it.
##   Change  click a fence to give it the chosen style and height, or drag it up or down.

const Platforms := preload("res://systems/interaction/build_mode/bm6_3_i/FencePlatforms.gd")

enum { DRAW, GATE, CHANGE }

const TOOL_ID := &"fence"
const MODES: Array[String] = ["Draw", "Gate", "Change"]
const FORMS: Array[StringName] = [&"gate", &"arch", &"gap", &""]
const FORM_LABELS: Array[String] = ["Gate", "Arch", "Open", "Closed"]
const PICK := "fence_pick:"
const MODE_ACTIONS := {&"fence_gate": GATE, &"fence_change": CHANGE}
## A shorter drag is a click.
const DRAG_M := 1.2
const STEP_M := 0.2
const NO_FENCE := "Click a fence or a garden wall."

var field: FenceField = null
var ghost: GhostPreview = null
var mode := DRAW
var kind: StringName = &"picket"
var height := 1.0
var form := 0
var width := 1.2
var snap := true

var _corners := PackedVector2Array()
var _stroke := PackedVector2Array()
var _down := false
var _pointer := Vector2.INF
var _free := false
var _target: FenceHandle = null
var _held: FenceHandle = null ## the fence being dragged up or down
var _held_from := 0.0
var _held_screen := Vector2.INF
var _held_height := 0.0
var _picture: MeshInstance3D = null
var _tints := {}
var _stale := true
var _plan := {}
var _platforms := Platforms.new()


func _init() -> void:
	tool_id = TOOL_ID
	display_name = "Fence"
	icon_name = &"ti-fence"
	set_process(false)


func setup(p_field: FenceField, p_ghost: GhostPreview = null) -> void:
	field = p_field
	ghost = p_ghost


## An action id of the drawer. False when it is not one of mine.
func handle_action(action: StringName) -> bool:
	var text := String(action)
	if text.begins_with(PICK) and FenceCatalog.has(StringName(text.trim_prefix(PICK))):
		set_option(&"kind", StringName(text.trim_prefix(PICK)))
		set_option(&"mode", DRAW)
	elif MODE_ACTIONS.has(action):
		set_option(&"mode", MODE_ACTIONS[action])
	else:
		return false
	if not ToolService.activate_tool(self) or ToolService.get_active_tool() == self:
		EventBus.tool_options_changed.emit()
	return true


# --- ToolBase ---------------------------------------------------------------

func activate() -> void:
	_drop()


func deactivate() -> void:
	_drop()


func cancel() -> void:
	_drop()


func is_armed() -> bool:
	return _down or not _corners.is_empty()


func commit() -> bool:
	return mode == DRAW and _corners.size() >= 2 and _build()


func get_option_specs() -> Array[ToolOption]:
	var out: Array[ToolOption] = [_option(&"mode", "Mode", ToolOption.Kind.SELECT, mode, PackedStringArray(MODES))]
	if mode == GATE:
		out.append(_option(&"form", "Opening", ToolOption.Kind.SELECT, form, PackedStringArray(FORM_LABELS)))
		out.append(_slider(&"width", "Width", width, 0.8, 5.0))
		return out
	out.append(_option(&"kind", "Style", ToolOption.Kind.SELECT, FenceCatalog.IDS.find(kind), FenceCatalog.labels()))
	var row := FenceCatalog.row(kind)
	out.append(_slider(&"height", "Height", height, row["min_m"], row["max_m"]))
	if mode == DRAW:
		out.append(_option(&"snap", "Snap", ToolOption.Kind.TOGGLE, snap))
	return out


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var next := clampi(int(value), 0, MODES.size() - 1) if value is int or value is float else maxi(MODES.find(str(value)), 0)
			if next != mode:
				_drop()
				mode = next
		&"kind":
			var next: StringName = FenceCatalog.IDS[clampi(int(value), 0, FenceCatalog.IDS.size() - 1)] if value is int or value is float \
				else StringName(str(value))
			if FenceCatalog.has(next) and next != kind:
				kind = next
				height = float(FenceCatalog.row(kind)["height_m"])
		&"height":
			height = FenceCatalog.clamp_height(kind, float(value))
		&"form":
			form = clampi(int(value), 0, FORMS.size() - 1) if value is int or value is float else maxi(FORM_LABELS.find(str(value)), 0)
		&"width":
			width = clampf(snappedf(float(value), 0.1), 0.8, 5.0)
		&"snap":
			snap = bool(value)
	_look()


func get_cost_preview() -> Dictionary:
	var out := {"items": [], "total_cents": 0, "affordable": true, "valid": true, "reason": ""}
	if mode == GATE:
		if _target == null:
			out["items"] = [{"label": NO_FENCE, "cents": 0}]
		else:
			out["items"] = [{"label": "Gates cost nothing", "cents": 0}]
		return out
	var plan := _planned()
	if plan.is_empty():
		out["items"] = [{"label": NO_FENCE if mode == CHANGE else "%s per m" % EconomyManager.format_cents(
			FenceCatalog.cost_cents(kind, 1.0, height)), "cents": 0}]
		return out
	var charge := int(plan["charge_cents"])
	out["items"] = [{"label": "%.1f m, %.2f m high" % [plan["length_m"], plan["height_m"]], "cents": -charge}]
	out["total_cents"] = -charge
	out["affordable"] = EconomyManager.can_afford(charge)
	out["reason"] = str(plan["reason"])
	out["valid"] = str(plan["reason"]).is_empty()
	if out["valid"] and not out["affordable"]:
		out["valid"] = false
		out["reason"] = FenceCommand.money_text(charge)
	return out


func get_target() -> FenceHandle:
	return _target


# --- pointer and keys -------------------------------------------------------

func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	var pointer := event as InputEventMouse
	if pointer == null or not is_instance_valid(field):
		return false
	var button := event as InputEventMouseButton
	if button != null and button.button_index != MOUSE_BUTTON_LEFT:
		return false
	if ground_hit.get("hit", false):
		var at: Vector3 = ground_hit["position"]
		_pointer = Vector2(at.x, at.z)
	elif not _down:
		return false # a release off the map still ends the gesture where it last was
	_free = not snap or bool(ground_hit.get("snap_free", false)) or pointer.shift_pressed
	var used := false
	match mode:
		DRAW:
			used = _draw(button)
		GATE:
			_target = _pick(ground_hit)
			if button != null and button.pressed:
				_use_gate()
			used = button != null
		CHANGE:
			used = _change(button, ground_hit)
	_look()
	return used


func handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo or mode != DRAW or _corners.is_empty():
		return false
	if key.keycode in [KEY_ENTER, KEY_KP_ENTER] and _corners.size() >= 2:
		_build()
	elif key.keycode == KEY_BACKSPACE and not _down:
		_corners.remove_at(_corners.size() - 1)
	else:
		return false
	_look()
	return true


func _draw(button: InputEventMouseButton) -> bool:
	if button == null:
		if _down:
			if _stroke[-1].distance_to(_pointer) >= STEP_M:
				_stroke.append(_pointer)
			if _corners.size() > 1:
				_corners[-1] = _snapped(_pointer)
		return _down
	if button.pressed:
		var spot := _snapped(_pointer)
		if _corners.size() >= 2 and (button.double_click or spot.distance_to(_corners[-1]) < 0.4):
			_build()
			return true
		if _corners.size() >= 3 and spot.distance_to(_corners[0]) < 0.4:
			_corners.append(_corners[0])
			_build()
			return true
		if not _corners.is_empty() and spot.distance_to(_corners[-1]) < 0.3:
			return true
		_corners.append(spot)
		_stroke = PackedVector2Array([_pointer])
		_down = true
		return true
	if not _down:
		return false
	_down = false
	if _corners.size() > 1:
		return true # one more corner of a line of clicks
	if FenceShape.length(_stroke) + _stroke[-1].distance_to(_pointer) < DRAG_M:
		return true # a click: the next one adds a corner
	_corners = _stroke_line()
	if not _build():
		_corners.clear()
	return true


## The drag so far as the fence a release would build.
func _stroke_line() -> PackedVector2Array:
	var line := _stroke.duplicate()
	if line[-1].distance_to(_pointer) > 0.01:
		line.append(_pointer)
	line = FenceShape.smooth(line)
	line[0] = _corners[0]
	var end := _snapped(_pointer)
	# Back near where it began, the fence closes.
	if FenceShape.length(line) > 6.0 and end.distance_to(line[0]) < 1.0 and not _free:
		end = line[0]
	line[-1] = end
	return line


func _use_gate() -> void:
	if _target == null:
		EventBus.notice_posted.emit({"text": NO_FENCE, "severity": 1})
		return
	_run(field.place_gate(_target.fence_id, _target.at_m, FORMS[form], width))


func _change(button: InputEventMouseButton, ground_hit: Dictionary) -> bool:
	if button == null:
		if _held == null:
			_target = _pick(ground_hit)
			return false
		_held_height = _dragged_height(ground_hit)
		return true
	if button.pressed:
		_target = _pick(ground_hit)
		_held = _target
		_down = _held != null
		if _held == null:
			EventBus.notice_posted.emit({"text": NO_FENCE, "severity": 1})
			return true
		_held_from = float(field.peek(_held.fence_id)["height_m"])
		_held_height = _held_from
		_held_screen = ground_hit.get("screen", Vector2.INF)
		return true
	if _held == null:
		return false
	_held_height = _dragged_height(ground_hit)
	var held := _held
	_held = null
	_down = false
	if not field.has_fence(held.fence_id):
		return true
	if _was_dragged(ground_hit):
		if _run(field.change_fence(held.fence_id, field.peek(held.fence_id)["kind"], _held_height)):
			height = _held_height if field.peek(held.fence_id)["kind"] == kind else height
	else:
		_run(field.change_fence(held.fence_id, kind, height))
	return true


func _was_dragged(ground_hit: Dictionary) -> bool:
	return _held_screen.is_finite() and ground_hit.get("screen") is Vector2 \
		and absf((ground_hit["screen"] as Vector2).y - _held_screen.y) >= 5.0


## The top follows the pointer: pixels up the screen as metres at the fence.
func _dragged_height(ground_hit: Dictionary) -> float:
	var camera := _camera()
	if not _was_dragged(ground_hit):
		return _held_from
	var per_metre := 60.0
	if camera != null and not camera.is_position_behind(_held.position):
		per_metre = maxf(6.0, camera.unproject_position(_held.position).distance_to(camera.unproject_position(_held.position + Vector3.UP)))
	return FenceCatalog.clamp_height(field.peek(_held.fence_id)["kind"], _held_from + (_held_screen.y - (ground_hit["screen"] as Vector2).y) / per_metre)


func _pick(ground_hit: Dictionary) -> FenceHandle:
	var camera := _camera()
	if camera != null and ground_hit.get("screen") is Vector2:
		var screen: Vector2 = ground_hit["screen"]
		var hit := field.pick_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen), INF)
		if not hit.is_empty():
			return hit["target"]
	# From far above a fence is a hair line; an opening has nothing to hit at all.
	return field.query_at(_pointer, clampf(_reach(), 0.35, 1.5)) if ground_hit.get("hit", false) else null


# --- building ---------------------------------------------------------------

func _build() -> bool:
	_stale = true
	_down = false
	var line := _corners.duplicate()
	_stroke.clear()
	var reason := refusal(line)
	if reason.is_empty() and not EconomyManager.can_afford(FenceCatalog.cost_cents(kind, FenceShape.length(line), height)):
		var charge := FenceCatalog.cost_cents(kind, FenceShape.length(line), height)
		EventBus.insufficient_funds.emit(charge, EconomyManager.get_balance_cents())
		reason = FenceCommand.money_text(charge)
	if not reason.is_empty():
		EventBus.notice_posted.emit({"text": reason, "severity": 1, "focus": Vector3(line[-1].x, FenceField.ground_at(line[-1]), line[-1].y)})
		return false
	var command := field.build_fence(kind, height, line)
	if not _run(command):
		return false
	_corners.clear()
	field.announce_stroke(command.after[0]["id"])
	return true


func _run(command: FenceCommand) -> bool:
	if command == null or not CommandStack.commit(command):
		return false
	_stale = true
	_target = null
	EventBus.tool_options_changed.emit()
	return true


## Why no fence can stand along `line`, or "".
func refusal(line: PackedVector2Array) -> String:
	var total := FenceShape.length(line)
	if line.size() < 2 or total < FenceShape.MIN_LENGTH_M:
		return "A fence needs at least 1 m. Drag farther."
	var canvas := TerrainService.get_canvas()
	var streets: Array[Dictionary] = []
	if canvas != null and canvas.protection != null:
		canvas.protection.update()
		for row: Dictionary in canvas.protection.paving_near(FenceShape.bounds(line).grow(0.5)):
			if row["kind"] != &"path":
				streets.append(row)
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	var inside := 0.0
	var steps := maxi(2, ceili(total / 0.5))
	for i in steps + 1:
		var at := FenceShape.at(line, total * i / steps)
		if not GridManager.is_in_bounds(at):
			return "That is outside the district. Keep the fence on the map."
		if FenceField.ground_at(at) < PropCatalog.WATER_LEVEL:
			return "A fence can't stand in the water. Draw it on dry land."
		if not streets.is_empty() and ProtectionMap.on_paving(streets, at, -0.1):
			return "A fence can't cross a street. End it at the sidewalk."
		if buildings != null and buildings.has_method(&"query_at") and buildings.call(&"query_at", at) != null:
			inside += total / steps
			if inside > 0.6: # it may touch a wall it ends at
				return "A building is in the way. End the fence at its wall."
	return _platforms.refusal(line, height)


# --- snapping ---------------------------------------------------------------

## Fence ends and corners first, then lot corners, house corners, any fence, the lot line, the grid.
func _snapped(spot: Vector2) -> Vector2:
	if _free or not is_instance_valid(field):
		return spot
	var reach := clampf(_reach(), 0.4, 1.6)
	var near := Rect2(spot, Vector2.ZERO).grow(reach)
	var points := PackedVector2Array()
	if _corners.size() > 2 or (_corners.size() == 2 and not _down):
		points.append(_corners[0])
	var fences := field.get_fences(near)
	for record in fences:
		var line: PackedVector2Array = record["points"]
		for distance in FenceShape.posts(line):
			points.append(FenceShape.at(line, distance))
	var found := _closest(points, spot, reach)
	if found.is_finite():
		return found
	points.clear()
	var outlines: Array[PackedVector2Array] = []
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method(&"parcels_in_rect"):
		for lot: Object in parcels.call(&"parcels_in_rect", near):
			outlines.append(lot.call(&"get_polygon"))
	var lots := outlines.size()
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method(&"query_aabb"):
		for house: Object in buildings.call(&"query_aabb", near):
			outlines.append(house.call(&"get_footprint_world"))
	outlines.append_array(_platforms.edges(near, height))
	for outline in outlines:
		points.append_array(outline)
	found = _closest(points, spot, reach)
	if found.is_finite():
		return found
	points.clear()
	for record in fences:
		points.append(FenceShape.nearest(record["points"], spot)["at"])
	found = _closest(points, spot, reach)
	if found.is_finite():
		return found
	for i in outlines.size():
		var outline := outlines[i]
		for n in outline.size():
			points.append(Geometry2D.get_closest_point_to_segment(spot, outline[n], outline[(n + 1) % outline.size()]))
	found = _closest(points, spot, reach * (0.7 if lots > 0 else 0.5))
	return found if found.is_finite() else GridManager.snap_position(spot)


static func _closest(points: PackedVector2Array, spot: Vector2, reach: float) -> Vector2:
	var out := Vector2.INF
	var best := reach
	for point in points:
		if point.distance_to(spot) <= best:
			best = point.distance_to(spot)
			out = point
	return out


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d() if is_inside_tree() else null


## About 10 pixels, in metres at the pointer.
func _reach() -> float:
	var camera := _camera()
	if camera == null or not _pointer.is_finite():
		return 0.6
	return camera.global_position.distance_to(Vector3(_pointer.x, FenceField.ground_at(_pointer), _pointer.y)) * 0.012


# --- plan and picture -------------------------------------------------------

func _line() -> PackedVector2Array:
	if _corners.is_empty():
		return PackedVector2Array()
	if _down and _corners.size() == 1:
		return _stroke_line() if FenceShape.length(_stroke) + _stroke[-1].distance_to(_pointer) >= DRAG_M else PackedVector2Array()
	var out := _corners.duplicate()
	if not _down and _pointer.is_finite() and _pointer.distance_to(out[-1]) > 0.4:
		out.append(_snapped(_pointer))
	return out


## What a click or a release would build now: `{record, length_m, height_m, charge_cents, reason}`.
func _planned() -> Dictionary:
	if not _stale:
		return _plan
	_stale = false
	_plan = {}
	if not is_instance_valid(field):
		return _plan
	if mode == DRAW:
		var line := _line()
		if line.size() >= 2:
			_plan = {"record": {"id": &"", "kind": kind, "height_m": height, "points": line}, "length_m": FenceShape.length(line),
				"height_m": height, "charge_cents": FenceCatalog.cost_cents(kind, FenceShape.length(line), height), "reason": refusal(line)}
	elif mode == CHANGE:
		var handle := _held if _held != null else _target
		if handle != null and field.has_fence(handle.fence_id):
			var record := field.get_fence(handle.fence_id)
			var run := FenceShape.length(record["points"])
			var old := FenceCatalog.cost_cents(record["kind"], run, record["height_m"])
			if _held == null:
				record["kind"] = kind
			record["height_m"] = _held_height if _held != null else height
			_plan = {"record": record, "length_m": run, "height_m": record["height_m"], "reason": "",
				"charge_cents": maxi(0, FenceCatalog.cost_cents(record["kind"], run, record["height_m"]) - old)}
	return _plan


func _look() -> void:
	_stale = true
	set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	if ToolService.get_active_tool() == self:
		_show()


func _show() -> void:
	var plan := _planned()
	if ghost != null and is_instance_valid(ghost):
		ghost.clear()
		if mode == GATE and _target != null and field.has_fence(_target.fence_id):
			ghost.show_polygon(_gate_outline(), true)
		elif mode == DRAW and plan.is_empty() and _pointer.is_finite():
			var spot := _corners[-1] if not _corners.is_empty() else _snapped(_pointer)
			ghost.show_polygon(PackedVector2Array([spot + Vector2(-0.12, -0.12), spot + Vector2(0.12, -0.12),
				spot + Vector2(0.12, 0.12), spot + Vector2(-0.12, 0.12)]), true)
	if plan.is_empty():
		_clear_picture()
		return
	if _picture == null:
		_picture = MeshInstance3D.new()
		_picture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		field.add_child(_picture)
	var record: Dictionary = plan["record"]
	_picture.mesh = FenceMesh.build(record, FenceField.holes_of(record), Callable(), false)
	_picture.material_override = _tint(str(plan["reason"]).is_empty() and EconomyManager.can_afford(plan["charge_cents"]))


## The stretch a click would open or change.
func _gate_outline() -> PackedVector2Array:
	var record := field.peek(_target.fence_id)
	var points: PackedVector2Array = record["points"]
	var total := FenceShape.length(points)
	var link := _target.get_link()
	var middle := float(link["at_m"]) if not link.is_empty() else clampf(_target.at_m, minf(width, total) * 0.5, total - minf(width, total) * 0.5)
	var half := (float(link["width_m"]) if not link.is_empty() else width) * 0.5
	var a := FenceShape.at(points, middle - half)
	var b := FenceShape.at(points, middle + half)
	var side := a.direction_to(b).orthogonal() * 0.3
	return PackedVector2Array([a - side, b - side, b + side, a + side])


func _tint(valid: bool) -> StandardMaterial3D:
	if not _tints.has(valid):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(Color("3d72c4") if valid else Color("d1495b"), 0.6)
		_tints[valid] = material
	return _tints[valid]


func _clear_picture() -> void:
	if _picture != null and is_instance_valid(_picture):
		_picture.queue_free()
	_picture = null


func _drop() -> void:
	_platforms.forget()
	_corners.clear()
	_stroke.clear()
	_down = false
	_held = null
	_target = null
	_stale = true
	_plan = {}
	_clear_picture()
	if ghost != null and is_instance_valid(ghost):
		ghost.clear()


static func _option(id: StringName, label: String, option_kind: ToolOption.Kind, value: Variant, options := PackedStringArray()) -> ToolOption:
	var out := ToolOption.new()
	out.id = id
	out.label = label
	out.kind = option_kind
	out.value = value
	out.options = options
	return out


static func _slider(id: StringName, label: String, value: float, low: float, high: float) -> ToolOption:
	var out := _option(id, label, ToolOption.Kind.SLIDER, value)
	out.min_value = low
	out.max_value = high
	out.step = 0.1
	out.unit = " m"
	return out
