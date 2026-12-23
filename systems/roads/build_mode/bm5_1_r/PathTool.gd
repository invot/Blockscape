class_name PathTool
extends ToolBase
## Draws, edits, replaces and erases pedestrian paths (BM5.1). Options, action ids and
## gestures: agent-runs/build-mode/wave-5/BM5.1.interface.md, section 2.
##
## The tool changes nothing itself. PathPlan works out what a gesture would build and cost;
## the same plan goes to RoadCommand when the button is released, as one undo step.

enum { DRAW, EDIT, REPLACE, ERASE }

const MODES: Array[String] = ["Draw", "Edit points", "Replace", "Erase"]
const SHAPES: Array[String] = ["Curve", "Straight"]
const PICK := "path_pick:"
const MODE_ACTIONS := {&"path_edit": EDIT, &"path_replace": REPLACE, &"path_erase": ERASE}
## A shorter drag is a click.
const DRAG_M := 1.5
const STROKE_STEP_M := 0.25
const SNAP_END_M := 1.2
const SNAP_DOOR_M := 2.0
const SNAP_WALK_M := 1.0
## Dragging the width slider is one change once it rests this long, seconds.
const SETTLE_S := 0.35

var network: RoadNetwork
var preview: PathPreview
var mode := DRAW
var surface: StringName = PathSurfaces.BRICK
var edge: StringName = &""
var width := 1.6
var straight := false
var snap := true

var _grips := PackedVector2Array() ## the points of the line being drawn or edited
var _widths := PackedFloat32Array()
var _stroke := PackedVector2Array()
var _down := false
var _pointer := Vector2.INF
var _free := false ## the pointer does not snap now
var _piece: StringName = &"" ## the graph piece whose points are shown
var _point := -1
var _knob := 0 ## -1, 1: the width knob held; 0: the point itself
var _touched := false ## the shown points differ from the graph
var _settle := 0.0
var _plan: Dictionary = {}
var _stale := true
var _busy := false


func _init() -> void:
	tool_id = &"path"
	display_name = "Paths"
	icon_name = &"ti-walk"
	pick(surface)


func setup(p_network: RoadNetwork, p_preview: PathPreview) -> void:
	network = p_network
	preview = p_preview
	EventBus.road_network_changed.connect(_network_changed)


func _exit_tree() -> void:
	if EventBus.road_network_changed.is_connected(_network_changed):
		EventBus.road_network_changed.disconnect(_network_changed)


## The menu's ids. False for an id that is not one of them.
func handle_action(action: StringName) -> bool:
	var text := String(action)
	if text.begins_with(PICK) and PathSurfaces.has(StringName(text.trim_prefix(PICK))):
		_put_away()
		mode = DRAW
		pick(StringName(text.trim_prefix(PICK)))
	elif MODE_ACTIONS.has(action):
		_put_away()
		mode = MODE_ACTIONS[action]
	else:
		return false
	if not ToolService.activate_tool(self):
		return true
	_look()
	EventBus.tool_options_changed.emit()
	return true


func pick(id: StringName) -> void:
	surface = id
	var facts := PathSurfaces.row(id)
	width = float(facts["width_m"])
	edge = PathSurfaces.edge_or_default(id, &"")


# --- ToolBase --------------------------------------------------------------------


func activate() -> void:
	_look()


func deactivate() -> void:
	_put_away()


func is_armed() -> bool:
	return _down or (mode == DRAW and not _grips.is_empty())


func cancel() -> void:
	_down = false
	_settle = 0.0
	_stroke.clear()
	if mode == EDIT and not _piece.is_empty():
		_load(_piece)
	else:
		_grips.clear()
		_widths.clear()
	_look()


func commit() -> bool:
	if mode == DRAW and _grips.size() >= 2:
		return _build()
	return false


func get_option_specs() -> Array[ToolOption]:
	var out: Array[ToolOption] = [_option(&"mode", "Mode", ToolOption.Kind.SELECT, mode, PackedStringArray(MODES))]
	if mode == DRAW or mode == REPLACE:
		var labels := PackedStringArray()
		for id in PathSurfaces.IDS:
			labels.append(PathSurfaces.label(id))
		out.append(_option(&"surface", "Surface", ToolOption.Kind.SELECT, PathSurfaces.IDS.find(surface), labels))
		var edges: Array = PathSurfaces.row(surface)["edges"]
		if edges.size() > 1:
			var names := PackedStringArray()
			for id: StringName in edges:
				names.append(String(id).capitalize())
			out.append(_option(&"edge", "Edge", ToolOption.Kind.SELECT, edges.find(edge), names))
	if mode == DRAW or mode == EDIT:
		var slider := _option(&"width", "Width", ToolOption.Kind.SLIDER, snappedf(_shown_width(), 0.1))
		slider.min_value = PathSurfaces.WIDTH_MIN_M
		slider.max_value = PathSurfaces.WIDTH_MAX_M
		slider.step = 0.1
		slider.unit = "m"
		out.append(slider)
	if mode == DRAW:
		out.append(_option(&"shape", "Shape", ToolOption.Kind.SELECT, 1 if straight else 0, PackedStringArray(SHAPES)))
	if mode == DRAW or mode == EDIT:
		out.append(_option(&"snap", "Snap", ToolOption.Kind.TOGGLE, snap))
	return out


static func _option(id: StringName, label: String, kind: ToolOption.Kind, value: Variant, options := PackedStringArray()) -> ToolOption:
	var out := ToolOption.new()
	out.id = id
	out.label = label
	out.kind = kind
	out.value = value
	out.options = options
	return out


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var next := clampi(int(value), DRAW, ERASE)
			if next != mode:
				_put_away()
				mode = next
		&"surface":
			var picked: StringName = &""
			if value is String or value is StringName:
				picked = StringName(value)
			elif int(value) >= 0 and int(value) < PathSurfaces.IDS.size():
				picked = PathSurfaces.IDS[int(value)]
			if PathSurfaces.has(picked) and picked != surface:
				pick(picked)
		&"edge":
			var edges: Array = PathSurfaces.row(surface)["edges"]
			if value is String or value is StringName:
				edge = PathSurfaces.edge_or_default(surface, StringName(value))
			elif int(value) >= 0 and int(value) < edges.size():
				edge = edges[int(value)]
		&"width":
			var wanted := clampf(float(value), PathSurfaces.WIDTH_MIN_M, PathSurfaces.WIDTH_MAX_M)
			if mode == EDIT and not _piece.is_empty():
				for i in _widths.size():
					if _point < 0 or i == _point:
						_widths[i] = wanted
				_touched = true
				_settle = SETTLE_S
			else:
				width = wanted
				_widths.fill(wanted)
		&"shape":
			straight = int(value) == 1
		&"snap":
			snap = bool(value)
	_look()


func get_cost_preview() -> Dictionary:
	var plan := _planned()
	var valid := bool(plan.get("ok", false))
	var charge := int(plan.get("charge_cents", 0)) if valid else 0
	var items: Array[Dictionary] = []
	if valid:
		var profile: RoadProfile = plan["profile"]
		items.append({"label": "%s, %.1f m" % [profile.display_name, float(plan["length_m"])], "cents": -charge})
		var linked := int(get_link_preview().get("charge_cents", 0))
		if linked != 0:
			items.append({"label": "Doors and gates", "cents": -linked})
			charge += linked
	# The bar prints a reason only for a quote that is not valid, so too little money is one.
	var affordable := EconomyManager.can_afford(charge)
	return {"items": items, "total_cents": -charge, "affordable": affordable,
		"valid": valid and affordable and _reason().is_empty(), "reason": _reason()}


## What the gesture would do to doors and gates if it ended now: LinkedEdit.preview(), or {}
## without an accepted plan. Worked out once per plan.
func get_link_preview() -> Dictionary:
	var plan := _planned()
	if not bool(plan.get("ok", false)) or (mode == EDIT and not _touched):
		return {}
	if not plan.has("links"):
		plan["links"] = LinkedEdit.preview(RoadCommand.new(network, plan).get_link_change())
	return plan["links"]


## The state of the gesture for the menu and the readout beside the pointer.
func get_status() -> Dictionary:
	var plan := _planned()
	var piece := network.get_segment(_piece) if network != null else null
	return {"mode": mode, "surface": surface, "edge": edge, "width_m": _shown_width(),
		"length_m": float(plan.get("length_m", 0.0)), "private": not String(plan.get("lot_id", &"")).is_empty(),
		"point": _point, "points": _grips.size(),
		"path_id": piece.path_id if piece != null else StringName(plan.get("path_id", &"")), "reason": _reason()}


func _reason() -> String:
	var plan := _planned()
	if bool(plan.get("ok", false)):
		var links := get_link_preview()
		var blocking: Dictionary = links.get("blocking", {})
		if not blocking.is_empty():
			return ("%s %s" % [blocking.get("text", ""), blocking.get("remedy", "")]).strip_edges()
		var charge := int(plan["charge_cents"]) + int(links.get("charge_cents", 0))
		return "" if EconomyManager.can_afford(charge) else "Not enough money: this costs %s." % EconomyManager.format_cents(charge)
	return str(plan.get("reason", ""))


func _shown_width() -> float:
	if mode == EDIT and not _widths.is_empty():
		return _widths[_point] if _point >= 0 and _point < _widths.size() else _widths[0]
	return width


# --- pointer and keys --------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	var pointer := event as InputEventMouse
	if pointer == null or network == null:
		return false
	var button := event as InputEventMouseButton
	if button != null and button.button_index != MOUSE_BUTTON_LEFT:
		return false
	if ground_hit.get("hit", false):
		var at: Vector3 = ground_hit["position"]
		_pointer = Vector2(at.x, at.z)
	elif button == null or button.pressed or not _down:
		return false # a release off the map still ends the gesture where it last was
	var free := not snap or pointer.shift_pressed
	_free = free
	var used := false
	match mode:
		DRAW:
			used = _draw(button, free)
		EDIT:
			used = _edit(button, free)
		_:
			used = button != null and button.pressed and _use_target()
	_look()
	return used or button != null


func handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	if key.keycode in [KEY_ENTER, KEY_KP_ENTER] and mode == DRAW and _grips.size() >= 2:
		_build()
	elif key.keycode == KEY_BACKSPACE and mode == DRAW and not _grips.is_empty() and not _down:
		_grips.remove_at(_grips.size() - 1)
		_widths.remove_at(_widths.size() - 1)
	elif key.keycode == KEY_BACKSPACE and mode == EDIT and _point >= 0:
		_remove_point()
	else:
		return false
	_look()
	return true


## Delete belongs to the bulldozer everywhere else; with a point selected it is ours.
func _shortcut_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or ToolService.get_active_tool() != self \
			or not (key.keycode == KEY_DELETE or key.physical_keycode == KEY_DELETE):
		return
	if mode == EDIT and _point >= 0 and not _down:
		_remove_point()
		_look()
		get_viewport().set_input_as_handled()


func _draw(button: InputEventMouseButton, free: bool) -> bool:
	if button == null:
		if _down:
			if _stroke[-1].distance_to(_pointer) >= STROKE_STEP_M:
				_stroke.append(_pointer)
			if _grips.size() > 1:
				_grips[-1] = _snapped(_pointer, free)
		return _down
	if button.pressed:
		var spot := _snapped(_pointer, free)
		if _grips.size() >= 2 and (button.double_click or spot.distance_to(_grips[-1]) < maxf(0.6, width * 0.5)):
			_build()
			return true
		if not _grips.is_empty() and spot.distance_to(_grips[-1]) < PathShape.MIN_HANDLE_GAP_M:
			return true
		_grips.append(spot)
		_widths.append(width)
		_stroke = PackedVector2Array([_pointer])
		_down = true
		return true
	if not _down:
		return false
	_down = false
	if _grips.size() > 1:
		return true # one more corner of a line of clicks
	if _stroke[0].distance_to(_pointer) < DRAG_M and PathShape.lengths(_stroke)[-1] < DRAG_M * 2.0:
		return true # a click: the next one adds a corner
	var from := _grips[0]
	var to := _snapped(_pointer, free)
	_grips = PackedVector2Array([from, to])
	if not straight:
		_stroke.append(_pointer)
		_grips = PathShape.handles_of_stroke(_stroke)
		_grips[0] = from
		_grips[-1] = to
	_widths.resize(_grips.size())
	_widths.fill(width)
	if not _build():
		_grips.clear()
		_widths.clear()
	return true


func _edit(button: InputEventMouseButton, free: bool) -> bool:
	if button == null:
		if not _down or _point < 0:
			return false
		if _knob != 0:
			var along := (_grips[mini(_point + 1, _grips.size() - 1)] - _grips[maxi(_point - 1, 0)]).normalized()
			_widths[_point] = clampf(snappedf(absf((_pointer - _grips[_point]).dot(along.orthogonal())) * 2.0, 0.1),
				PathSurfaces.WIDTH_MIN_M, PathSurfaces.WIDTH_MAX_M)
		else:
			_grips[_point] = _snapped(_pointer, free)
		_touched = true
		return true
	if not button.pressed:
		if _down:
			_down = false
			_apply_edit()
		return true
	_apply_edit() # a width from the slider that has not settled yet
	var reach := _grab_radius()
	if not _piece.is_empty():
		for i in _grips.size():
			if _grips[i].distance_to(_pointer) <= reach:
				_grab(i, 0)
				return true
		for i in _grips.size():
			for side: int in [-1, 1]:
				if _side(i, side).distance_to(_pointer) <= reach:
					_grab(i, side)
					return true
		var line := _line()
		if line.size() >= 2:
			var near := PathShape.nearest(line, _pointer)
			if float(near["distance"]) <= maxf(reach, _shown_width() * 0.5):
				var handles: PackedInt32Array = PathShape.build(_grips, _widths, _is_curved())["handles"]
				var after := 1
				while after < handles.size() - 1 and handles[after] <= int(near["index"]):
					after += 1
				_grips.insert(after, near["point"])
				_widths.insert(after, lerpf(_widths[after - 1], _widths[after], 0.5))
				_grab(after, 0)
				return true
	var other := _path_at(_pointer)
	_put_away()
	if other != null:
		if other.is_bridge:
			EventBus.notice_posted.emit({"text": "A bridge keeps its shape. Pick a path on the ground.", "severity": 1})
		elif not other.profile.is_surfaced():
			EventBus.notice_posted.emit({"text": "Give this old path a surface with Replace, then edit its points.", "severity": 1})
		else:
			_load(other.id)
	EventBus.tool_options_changed.emit()
	return true


func _grab(index: int, knob: int) -> void:
	var changed := index != _point
	_point = index
	_knob = knob
	_down = true
	if changed:
		EventBus.tool_options_changed.emit()


func _remove_point() -> void:
	if _grips.size() <= 2:
		EventBus.notice_posted.emit({"text": "A path needs two points. Use Erase to remove it.", "severity": 1})
		return
	_grips.remove_at(_point)
	_widths.remove_at(_point)
	_point = -1
	_touched = true
	_apply_edit()


## Send the shown points to the graph as one step. Back to the graph's own when refused.
func _apply_edit() -> void:
	_settle = 0.0
	if not _touched or _piece.is_empty():
		return
	_touched = false
	_stale = true
	var plan := _planned()
	var piece := network.get_segment(_piece)
	var path_id := piece.path_id if piece != null else &""
	var at := _grips[_point] if _point >= 0 else _grips[0]
	var point := _point
	if bool(plan.get("ok", false)):
		_run(RoadCommand.new(network, plan))
	else:
		EventBus.notice_posted.emit({"text": str(plan.get("reason", "")), "severity": 1})
	# A new crossing cuts the piece in two: go on with the part that was in hand.
	if network.get_segment(_piece) == null:
		var best := INF
		_piece = &""
		for part in PathPlan.pieces_of(network, path_id):
			var away := float(PathShape.nearest(PathShape.flat(part.control_points), at)["distance"])
			if away < best:
				best = away
				_piece = part.id
	_load(_piece)
	_point = point if point < _grips.size() else -1
	_stale = true


func _use_target() -> bool:
	var target := _path_at(_pointer)
	if target == null:
		return false
	if mode == ERASE:
		_run(RemoveRoadCommand.new(network, target.id))
		return true
	var plan := PathPlan.replace(network, target.path_id, surface, edge)
	if not plan["ok"]:
		EventBus.notice_posted.emit({"text": plan["reason"], "severity": 1})
		return true
	_run(RoadCommand.new(network, plan))
	return true


## Build the drawn line. The points stay after a refusal by clicks, so it can be mended.
func _build() -> bool:
	_stale = true
	_stroke.clear()
	_down = false
	var plan := PathPlan.stroke(network, _request(_grips))
	if not plan["ok"]:
		var notice := {"text": plan["reason"], "severity": 1}
		if plan.has("end_position"):
			notice["focus"] = plan["end_position"]
		EventBus.notice_posted.emit(notice)
		return false
	if not _run(RoadCommand.new(network, plan)):
		return false
	_grips.clear()
	_widths.clear()
	EventBus.tool_options_changed.emit()
	return true


func _run(command: EditorCommand) -> bool:
	_busy = true
	var done := CommandStack.commit(LinkedEdit.wrap(command))
	_busy = false
	_stale = true
	return done


# --- what is under the pointer --------------------------------------------------------


## The nearest path under the pointer, public or private.
func _path_at(spot: Vector2) -> RoadSegment:
	var best: RoadSegment = null
	var nearest := INF
	var slack := _grab_radius()
	for segment in network.get_segments():
		if segment.profile == null or not segment.profile.is_path() or segment.control_points.size() < 2:
			continue
		var line := PathShape.flat(segment.control_points)
		if not StreetZones.bounds(line).grow(segment.get_total_width() * 0.5 + slack).has_point(spot):
			continue
		var place := PathShape.nearest(line, spot)
		var gap := float(place["distance"]) - PathShape.value_at(PathShape.widths_of(segment), PathShape.lengths(line), place["d"]) * 0.5
		if gap <= slack * 0.5 and float(place["distance"]) < nearest:
			nearest = place["distance"]
			best = segment
	return best


## How near the pointer must come to a knob: about the same on screen at every distance.
func _grab_radius() -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or not _pointer.is_finite():
		return 0.5
	var away := camera.global_position.distance_to(Vector3(_pointer.x, TerrainService.get_height_at(_pointer.x, _pointer.y), _pointer.y))
	return clampf(away * 0.012, 0.25, 2.5)


func _snapped(spot: Vector2, free: bool) -> Vector2:
	if free:
		return spot
	for door in PathDoors.near(spot, SNAP_DOOR_M):
		return door["at"]
	var best := SNAP_END_M
	var found := Vector2.INF
	for node in network.get_nodes():
		var at := node.get_position_2d()
		if at.distance_to(spot) < best and node.segment_ids.any(func(id: StringName) -> bool:
				var segment := network.get_segment(id)
				return id != _piece and segment != null and segment.profile != null and segment.profile.is_path()):
			best = at.distance_to(spot)
			found = at
	if found.is_finite():
		return found
	# Just short of a sidewalk: onto it. Farther in, the plan finds the street itself.
	var zones := StreetZones.of(network).near(Rect2(spot, Vector2.ZERO).grow(SNAP_WALK_M + 0.5))
	if not zones.is_empty():
		if StreetZones.covers(zones, spot):
			return spot
		for ring: float in [0.25, 0.5, 0.75, SNAP_WALK_M]:
			for i in 16:
				var probe := spot + Vector2.from_angle(TAU * i / 16.0) * (ring + 0.1)
				if StreetZones.covers(zones, probe):
					return probe
	return GridManager.snap_position(spot)


func _is_curved() -> bool:
	if mode == EDIT:
		var piece := network.get_segment(_piece)
		return piece != null and piece.is_curve
	return not straight


func _request(grips: PackedVector2Array) -> Dictionary:
	var out := {"grips": grips, "width": width, "surface": surface, "edge": edge, "curved": _is_curved()}
	if mode == EDIT:
		var piece := network.get_segment(_piece)
		out["widths"] = _widths
		out["piece"] = _piece
		out["surface"] = piece.profile.surface
		out["edge"] = piece.profile.edge
	return out


## Show the points of a graph piece.
func _load(id: StringName) -> void:
	var piece := network.get_segment(id) if network != null else null
	_grips.clear()
	_widths.clear()
	_touched = false
	_settle = 0.0
	if piece == null or piece.profile == null:
		_piece = &""
		_point = -1
		return
	if _piece != id:
		_point = -1
	_piece = id
	var full := PathShape.widths_of(piece)
	for index in PathShape.handles_of(piece):
		_grips.append(Vector2(piece.control_points[index].x, piece.control_points[index].z))
		_widths.append(full[index])
	if _point >= _grips.size():
		_point = -1


func _put_away() -> void:
	if _settle > 0.0 and not _down:
		_apply_edit()
	_down = false
	_piece = &""
	_point = -1
	_knob = 0
	_touched = false
	_settle = 0.0
	_stroke.clear()
	_grips.clear()
	_widths.clear()
	_stale = true
	if preview != null:
		preview.clear()


## Undo, redo or somebody else's edit: show what is there now.
func _network_changed() -> void:
	_stale = true
	if _busy or _down or mode != EDIT or _piece.is_empty():
		return
	_load(_piece)
	_look()


# --- plan and picture -------------------------------------------------------------------


func _look() -> void:
	_stale = true
	set_process(true)


func _process(delta: float) -> void:
	if _settle > 0.0:
		_settle -= delta
		if _settle <= 0.0:
			_apply_edit()
	elif not _stale:
		set_process(false)
		return
	if ToolService.get_active_tool() == self:
		_planned()
		_show()


## What a release would build now. Worked out once per change.
func _planned() -> Dictionary:
	if not _stale:
		return _plan
	_stale = false
	_plan = {}
	if network == null or not _pointer.is_finite() and _grips.is_empty():
		return _plan
	match mode:
		DRAW:
			var line := _drawn()
			if line.size() >= 2:
				_plan = PathPlan.stroke(network, _request(line))
		EDIT:
			if not _piece.is_empty() and _grips.size() >= 2:
				_plan = PathPlan.stroke(network, _request(_grips))
		REPLACE:
			var target := _path_at(_pointer)
			if target != null:
				_plan = PathPlan.replace(network, target.path_id, surface, edge)
	return _plan


## The points the line would have if the gesture ended here, snapped as the release snaps
## them: the price shown is the price charged.
func _drawn() -> PackedVector2Array:
	if _grips.is_empty():
		return PackedVector2Array()
	if _down and _grips.size() == 1:
		if _stroke[0].distance_to(_pointer) < DRAG_M and PathShape.lengths(_stroke)[-1] < DRAG_M * 2.0:
			return PackedVector2Array()
		var to := _snapped(_pointer, _free)
		if straight:
			return PackedVector2Array([_grips[0], to])
		var line := _stroke.duplicate()
		line.append(_pointer)
		line = PathShape.handles_of_stroke(line)
		line[0] = _grips[0]
		line[-1] = to
		return line
	var out := _grips.duplicate()
	if not _down and _pointer.is_finite() and _pointer.distance_to(out[-1]) > maxf(0.6, width * 0.5):
		out.append(_snapped(_pointer, _free))
	return out


func _line() -> PackedVector2Array:
	return PathShape.build(_grips, _widths, _is_curved())["points"] if _grips.size() >= 2 else PackedVector2Array()


func _side(index: int, side: int) -> Vector2:
	var along := (_grips[mini(index + 1, _grips.size() - 1)] - _grips[maxi(index - 1, 0)]).normalized()
	return _grips[index] + along.orthogonal() * side * (_widths[index] * 0.5 + _grab_radius() * 0.8)


func _show() -> void:
	if preview == null:
		return
	preview.begin()
	var ok := bool(_plan.get("ok", false))
	var size := _grab_radius() * 0.55
	if mode == DRAW:
		if _plan.has("draft"):
			preview.strip(PathShape.flat(_plan["draft"]), _plan["widths"], PathPreview.VALID if ok else PathPreview.INVALID)
		for grip in _grips:
			preview.knob(grip, size, PathPreview.KNOB)
	elif mode == EDIT:
		if _grips.size() >= 2:
			var built := PathShape.build(_grips, _widths, _is_curved())
			preview.strip(built["points"], built["widths"], PathPreview.VALID if ok else PathPreview.INVALID)
			for i in _grips.size():
				preview.knob(_grips[i], size, PathPreview.CHOSEN if i == _point else PathPreview.KNOB)
				for side: int in [-1, 1]:
					preview.knob(_side(i, side), size * 0.7, PathPreview.CHOSEN if i == _point else PathPreview.KNOB, 4)
		else:
			_mark(_path_at(_pointer) if _pointer.is_finite() else null, false, PathPreview.TARGET)
	elif _pointer.is_finite():
		_mark(_path_at(_pointer), mode == REPLACE, PathPreview.INVALID if mode == ERASE else PathPreview.TARGET)


func _mark(target: RoadSegment, whole: bool, color: Color) -> void:
	if target == null:
		return
	for piece: RoadSegment in PathPlan.pieces_of(network, target.path_id) if whole else [target]:
		preview.strip(PathShape.flat(piece.control_points), PathShape.widths_of(piece), color)
