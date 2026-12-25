class_name RoadTool
extends ToolBase
## Road authoring per skills/03 §7: Straight / Curve, node + grid snapping, 45/90/free
## angle steps, the cross-section draft (P1.2 §5b) and profile save (§5b), plus the
## lane-less WALKWAY / BIKE profiles (§5c).
##
## Gesture. Straight: click, move, click. Curve: click, move to the far end, then hold
## SHIFT and move sideways to bend the cubic, then click to place. Shift-drag is the
## "drag normal" of skills/03 §7 without inventing a ToolOption the table forbids.
## Move: press on a marked road end or junction and drag, or click it, move and click.
##
## The tool never mutates the graph and never charges. It asks the network for a plan
## (plan_placement) and gives that same plan to RoadCommand, so the cost preview and
## the charge are literally one function with two consumers.

const MODE_OPTIONS := ["Straight", "Curve", "Move", "Replace", "Bridge", "Map entry", "Through"]
const BRIDGE := 4
const ENTRY := 5
const ENTRY_RANGE := 24.0
const MOVE_END := 2
const REPLACE := 3
const THROUGH := 6
## A bend grip is grabbed inside this plan-world radius around the midpoint.
const GRIP_RADIUS_MIN_M := 1.6
const GRIP_MOVE_M := 0.25
var _move_graph: RoadNetwork
var _moving: RoadSegment
var _moving_tip: StringName
var _source_revision: int
var _press_position: Vector3
## A junction or the end of a curve being moved (BM11.6); _moving is the loose straight end.
var _node_move: RoadNodeMove
var _anchors: Array = []
var _lines: Array = []
var _needed := false
const ANGLE_OPTIONS := ["45", "90", "Free"]
const ANGLE_VALUES := [45.0, 90.0, 0.0]
const PARKING_OPTIONS := ["None", "Parallel", "Angled"]
const MEDIAN_OPTIONS := ["None", "Painted", "Raised", "Planted"]
const ELEVATION_MIN := -2.0
const ELEVATION_MAX := 2.0
## Keyboard fallback for the options bar P2.1 has not built (same shape as ParcelRoot's `L`):
## without it a pointer-only player can author neither a curve nor a 90 degree corner.
const KEY_MODE := KEY_M
const KEY_ANGLE := KEY_A
const KEY_PROFILE := KEY_P
## A drag shorter than this on release is a click: the tool stays armed.
const DRAG_COMMIT_M := 2.0
## Snapping onto an existing road: a node within NODE_SNAP_M, else the nearest point
## on a centreline when the pointer is over that road's carriageway.
const NODE_SNAP_M := 5.0
const SEGMENT_SNAP_SEARCH_M := 16.0
const MOVE_REACH_M := 9.0

var network: RoadNetwork = null
var preview: RoadPreview = null
var library: RoadProfileLibrary = null

var mode: int = 0
var bridge_style := 0
var snap_enabled: bool = true
var magnets_enabled := true
var guides_enabled := true
var force_free := false
var _grid_chosen := false
var _angle_chosen := false
const DraftSession = preload("res://systems/roads/RoadDraft.gd")
var _session: DraftSession
var _graph: RoadNetwork:
	get:
		return _session.graph if _session != null else network
var angle_step: int = 0
## Bridge groundwork (0.4); stored and shown, deliberately inert in 0.1.
var elevation_step: float = 0.0
var draft: RoadProfile = null

var _armed := false
var _start_node_id: StringName = &""
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _end_node_id: StringName = &""
var _bulge := 0.0
var _through := Vector3.ZERO
var _through_set := false
var _through_corner := false
var _grip_drag := false
var _grip_moved := false
var _grip_origin := Vector3.ZERO
var _anchor_edit: Dictionary = {}
var _last_snap: StringName = &"free"
var _plan: Dictionary = {}
var _reason := ""
## True between the press that armed the tool and its release (the drag gesture).
var _press_armed := false
var _warned_no_network := false
var _active := false
var _locks := {} ## node id -> why it is fixed, for the state in _locks_at
var _locks_at: Array = []


func _init() -> void:
	tool_id = &"road"
	display_name = "Roads"
	icon_name = &"ti-road"
	RoadAngles.chosen = angle_step
	draft = RoadProfileLibrary.builtin_profiles()[0]


func setup(p_network: RoadNetwork, p_preview: RoadPreview, p_library: RoadProfileLibrary = null) -> void:
	network = p_network
	preview = p_preview
	if p_library != null:
		library = p_library
	if library == null:
		library = RoadProfileLibrary.new()
	if draft == null:
		draft = library.get_at(0)
	if draft == null:
		draft = RoadProfileLibrary.builtin_profiles()[0]


# --- ToolBase ---------------------------------------------------------------

func activate() -> void:
	_active = true
	_refresh()
	_show_nodes()


func deactivate() -> void:
	_active = false
	cancel()
	_close_session()


func begin_road_plan() -> void:
	cancel()
	_close_session()
	if not _grid_chosen:
		snap_enabled = false
	_session = DraftSession.new(network)
	_default_angle()
	_show_nodes()


## Until the player picks an angle, roads are drawn freely and moved at clean angles.
func _default_angle() -> void:
	if _session != null and not _angle_chosen:
		angle_step = 0 if mode == MOVE_END else 2


func road_plan_snapshot() -> Dictionary:
	if _session == null:
		return {}
	var state := _session.snapshot()
	state.grid = snap_enabled
	state.magnets = magnets_enabled
	state.guides = guides_enabled
	state.free = force_free
	state.snap_source = _last_snap
	state.moves_nodes = mode == MOVE_END
	var shows_curve := _has_curve_preview()
	if not shows_curve:
		for raw_id in _session.changed():
			var staged_segment := _session.graph.get_segment(raw_id)
			if staged_segment != null and staged_segment.is_authored_curve():
				shows_curve = true
				break
	state.curve = shows_curve
	state.can_straighten = _armed and bool(_plan.get("ok", false)) and _has_curve_preview()
	state.can_finish = _armed and bool(_plan.get("ok", false))
	state.bend_grip = get_bend_grip()
	state.grips = get_curve_grips()
	return state


func road_plan_history(redo: bool) -> bool:
	if _session == null:
		return false
	cancel()
	if not _session.history(redo):
		return false
	_show_plan()
	return true


func road_plan_command() -> EditorCommand:
	return _session.command() if _session != null else null


## Stage one accepted lane edit into the open road plan (CR-212). Apply builds it
## with the rest of the plan; the plan's Undo button takes it back step by step.
func stage_lane_plan(lane_plan: Dictionary) -> String:
	if _session == null:
		return "The road plan is not open."
	cancel()
	var issue := _session.stage({"lane_plan": lane_plan})
	if not issue.is_empty():
		return issue
	_show_plan()
	return ""


func _close_session() -> void:
	if _session != null:
		if is_instance_valid(preview):
			preview.clear_plan()
			preview.view().show_leaving([], [])
		_session.graph.free()
		_session = null


func _show_plan() -> void:
	if not is_instance_valid(preview):
		return
	var was: Array = []
	for road in network.get_segments():
		var now := _graph.get_segment(road.id)
		if now == null or not PathShape.flat(now.control_points) == PathShape.flat(road.control_points):
			was.append(road)
	preview.show_plan(_graph, _session.changed(), _session.sampler(), 0.0 if was.is_empty() else RoadMoveMeshes.LIFT_M)
	preview.view().show_leaving(was, _session.changed().keys().map(func(id: StringName) -> RoadSegment: return _graph.get_segment(id)))


## The marks leave with the pointer. InteractionController sends it again when the camera or
## `get_view_key()` changes under a resting one.
func _process(_delta: float) -> void:
	if _active and preview != null and is_inside_tree() and _pointer_on_interface():
		_leave_map()
	if not _armed and _anchor_edit.is_empty():
		_freshen_plan()


## A plan with nothing in it has nothing to lose when the district changes: it starts afresh.
func _freshen_plan() -> void:
	if _session == null or _session.frames.size() > 1 or RoadService.get_network() != network \
			or DraftSession.Transaction.issue(network, _session.stamp).is_empty():
		return
	_close_session()
	_session = DraftSession.new(network)
	_show_nodes()


## Added lanes are drawn on their road (CR-212): the plus handles open the lane panel.
static var lanes_are_drawn := true


## The lane handles rest while a road is begun, and where a click on a road means something else.
func offers_lanes() -> bool:
	return lanes_are_drawn and not _armed and mode not in [MOVE_END, REPLACE, ENTRY] and (_session == null or _session.cursor == 0)


## Changes when the marks under a resting pointer may be out of date. Empty: leave them.
func get_view_key() -> Array:
	return [] if network == null or _armed and not _is_moving() else [mode, _graph.get_revision()]


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_leave_map()


## The same question InteractionController asks before a tool hears of the pointer.
func _pointer_on_interface() -> bool:
	var over := get_tree().root.gui_get_hovered_control()
	var host := get_viewport().get_parent() as Control
	return over != null and host != null and over != host


func _leave_map() -> void:
	if preview == null or _armed:
		return
	preview.view().hide_start()
	preview.view().show_text("", Vector3.ZERO)


## The options bar stays short (user decision 2026-12-10): the road type and width
## are picked from the thumbnail grid in Landscape > Roads, so only the gesture
## choices remain here. set_option() still accepts every cross-section id, so a
## picker variant or a test can edit the draft directly.
func get_option_specs() -> Array[ToolOption]:
	var specs: Array[ToolOption] = []
	specs.append(_option(&"mode", "Mode", ToolOption.Kind.SELECT, mode, 0.0, 0.0, 0.0, PackedStringArray(MODE_OPTIONS), ""))
	if mode == BRIDGE:
		var choices := _bridge_profiles()
		var labels := PackedStringArray()
		var picked := 0
		for profile in choices:
			if profile.profile_id == draft.profile_id:
				picked = labels.size()
			labels.append(profile.display_name)
		specs.append(_option(&"bridge_profile", "Crossing", ToolOption.Kind.SELECT, picked, 0, 0, 0, labels, ""))
		specs.append(_option(&"bridge_style", "Style", ToolOption.Kind.SELECT, bridge_style, 0, 0, 0, PackedStringArray(BridgeStructure.LABELS), ""))
	specs.append(_option(&"snap", "Grid" if _session != null else "Grid + road", ToolOption.Kind.TOGGLE, snap_enabled, 0.0, 1.0, 0.0, PackedStringArray(), ""))
	if _session != null:
		specs.append(_option(&"magnets", "Road magnets", ToolOption.Kind.TOGGLE, magnets_enabled, 0, 1, 0, PackedStringArray(), ""))
	specs.append(_option(&"angle_step", "Angle", ToolOption.Kind.SELECT, angle_step, 0.0, 0.0, 0.0, PackedStringArray(ANGLE_OPTIONS), "°"))
	return specs


func _bridge_profiles() -> Array[RoadProfile]:
	var choices: Array[RoadProfile] = []
	var ids := {}
	for row in RoadProfileLibrary.picker_variants():
		choices.append(RoadProfile.from_dict(row.profile))
		ids[row.id] = true
	if library != null:
		for profile in library.get_profiles():
			if not ids.has(profile.profile_id):
				choices.append(profile)
	return choices


## Use `profile` (a picker variant) as the draft. The tool keeps its own copy.
func use_profile(profile: RoadProfile) -> void:
	if profile == null:
		return
	draft = profile.copy()
	draft.sanitise()
	draft.recompute_cost()
	if _armed:
		_refresh()
	EventBus.tool_options_changed.emit()


func set_option(id: StringName, value: Variant) -> void:
	if draft == null:
		return
	match id:
		&"bridge_style":
			bridge_style = BridgeStructure.style_index(_index_of(value, BridgeStructure.LABELS, bridge_style))
		&"bridge_profile":
			var choices := _bridge_profiles()
			var index := int(value)
			if index >= 0 and index < choices.size():
				use_profile(choices[index])
			return
		&"mode":
			var next := clampi(_index_of(value, MODE_OPTIONS, mode), 0, MODE_OPTIONS.size() - 1)
			if next != mode and (mode >= MOVE_END or next >= MOVE_END):
				cancel()
			mode = next
			_default_angle()
			if preview != null and not _armed:
				preview.view().clear()
				_show_nodes()
		&"magnets":
			magnets_enabled = bool(value)
		&"guides":
			guides_enabled = bool(value)
		&"free":
			force_free = bool(value)
		&"snap":
			_grid_chosen = true
			snap_enabled = bool(value)
		&"angle_step":
			_angle_chosen = true
			angle_step = clampi(_index_of(value, ANGLE_OPTIONS, angle_step), 0, 2)
			RoadAngles.chosen = angle_step
		&"elevation_step":
			elevation_step = clampf(float(value), ELEVATION_MIN, ELEVATION_MAX)
		&"profile":
			_select_profile(_index_of(value, _profile_labels(), _profile_index()))
		&"lane_fwd":
			draft.lane_fwd = clampi(int(value), 1, RoadProfile.LANE_COUNT_MAX)
		&"lane_back":
			draft.lane_back = clampi(int(value), 1, RoadProfile.LANE_COUNT_MAX)
		&"lane_width":
			draft.lane_width = clampf(float(value), RoadProfile.LANE_WIDTH_MIN, RoadProfile.LANE_WIDTH_MAX)
		&"sidewalk_l":
			draft.sidewalk_l = clampf(float(value), RoadProfile.SIDEWALK_MIN, RoadProfile.SIDEWALK_MAX)
		&"sidewalk_r":
			draft.sidewalk_r = clampf(float(value), RoadProfile.SIDEWALK_MIN, RoadProfile.SIDEWALK_MAX)
		&"parking_l":
			draft.parking_l = clampi(_index_of(value, PARKING_OPTIONS, int(draft.parking_l)), 0, 2)
		&"parking_r":
			draft.parking_r = clampi(_index_of(value, PARKING_OPTIONS, int(draft.parking_r)), 0, 2)
		&"median_type":
			draft.median_type = clampi(_index_of(value, MEDIAN_OPTIONS, int(draft.median_type)), 0, 3)
		&"median_width":
			# CR-011: `ToolOption` has no `enabled` flag, so the options bar cannot grey this slider
			# out; the value is clamped here instead.
			draft.median_width = clampf(float(value), 0.0, RoadProfile.MEDIAN_WIDTH_MAX)
		&"save_profile":
			_save_profile()
			return
	_after_profile_edit()


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if mode == ENTRY and network != null:
		if event is InputEventMouseMotion:
			_preview_entry(ground_hit)
			return true
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_preview_entry(ground_hit)
			_commit()
			return true
		return false
	if event is InputEventMouseMotion:
		if _grip_drag:
			if not ground_hit.get("hit", false):
				return true
			var grip_resolved := _resolve_point(ground_hit, _start, false)
			var grip_point: Vector3 = grip_resolved["position"]
			if grip_point.distance_to(_grip_origin) >= GRIP_MOVE_M:
				if _preview_bend(grip_point):
					_grip_moved = true
			return true
		return _on_motion(event as InputEventMouseMotion, ground_hit)
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_RIGHT:
			if button.pressed and (_armed or not _anchor_edit.is_empty()):
				cancel()
				return true
			return false
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if not button.pressed:
			if _grip_drag:
				_press_armed = false
				if _grip_moved and bool(_plan.get("ok", false)):
					_grip_drag = false
					_commit()
				else:
					_grip_drag = false
					_through_set = false
					_refresh()
				return true
			# Press, drag, release: a release far enough from the start places the
			# segment. A release in place leaves the tool armed, so click, move,
			# click still works.
			if _armed and _press_armed and _is_moving() and ground_hit.get("hit", false):
				_on_motion(InputEventMouseMotion.new(), ground_hit)
				if _press_armed and _far_enough(ground_hit):
					_press_armed = false
					_commit()
					return true
			elif _armed and _press_armed and _press_position.distance_to(_end) >= DRAG_COMMIT_M:
				_press_armed = false
				_commit()
				return true
			_press_armed = false
			return false
		if not ground_hit.get("hit", false) or network == null:
			return false
		if mode == REPLACE:
			_preview_replacement(ground_hit)
			return _commit()
		if _armed:
			if mode == THROUGH and _through_set:
				_on_motion(InputEventMouseMotion.new(), ground_hit)
				return _commit()
			if mode == THROUGH and not _through_set:
				var through_resolved := _resolve_point(ground_hit, _start, false)
				var through_point: Vector3 = through_resolved["position"]
				if Vector2(through_point.x - _start.x, through_point.z - _start.z).length() < RoadCurve.MIN_KNOT_GAP_M:
					_reason = "Move the bend farther from the start."
					_notify(_reason, 1, _end)
					_press_armed = false
					return true
				_through = through_point
				_through_set = true
				_through_corner = false
				_end = through_point
				_end_node_id = &""
				_press_armed = false
				_refresh()
				return true
			if mode == 0 and not _through_set:
				var grip := get_bend_grip()
				if not grip.is_empty():
					var hit_point: Vector3 = ground_hit.get("position", Vector3.ZERO)
					var grip_point: Vector3 = grip["position"]
					var radius_m := float(grip["radius"])
					# Short previews have no room for a grip: the click must still place the end.
					var chord_m := Vector2(_end.x - _start.x, _end.z - _start.z).length()
					if chord_m >= radius_m * 2.0 + 0.25 and Vector2(hit_point.x - grip_point.x, hit_point.z - grip_point.z).length() <= radius_m:
						_grip_drag = true
						_grip_moved = false
						_grip_origin = grip_point
						_through = _through_at_chord_mid()
						_through_set = true
						_through_corner = false
						_press_armed = false
						_refresh()
						return true
			if mode != 1:
				_on_motion(InputEventMouseMotion.new(), ground_hit)
			return _commit()
		var armed := _arm_move(ground_hit) if mode == MOVE_END else _arm(ground_hit)
		_press_position = ground_hit["position"] if armed and mode == MOVE_END else _end
		_press_armed = armed
		return armed
	return false


## Keyboard fallback for the missing options bar: M cycles Straight/Curve, A cycles the
## 45/90/free angle step, P cycles the profile. Gated by the owning root to BUILD mode with this
## tool active, so it never competes with ParcelRoot's `L` or PlaceBuildingTool's `R`.
func handle_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	match event.keycode:
		KEY_MODE:
			set_option(&"mode", (mode + 1) % MODE_OPTIONS.size())
			_notify("Road shape set to %s." % MODE_OPTIONS[mode], 0)
			return true
		KEY_ANGLE:
			set_option(&"angle_step", (angle_step + 1) % ANGLE_OPTIONS.size())
			_notify("Road angle set to %s." % ANGLE_OPTIONS[angle_step], 0)
			return true
		KEY_PROFILE:
			var labels := _profile_labels()
			if labels.is_empty():
				return false
			set_option(&"profile", (_profile_index() + 1) % labels.size())
			_notify("Road type set to %s." % labels[_profile_index()], 0)
			return true
	return false


## Same numbers the command will charge: plan_placement() is the one function.
func get_cost_preview() -> Dictionary:
	var profile: RoadProfile = _plan.get("profile", draft) if _is_moving() else draft
	var valid := bool(_plan.get("ok", false)) or _is_unbegun()
	var length := float(_plan.get("length_m", 0.0)) if valid else 0.0
	var charge := int(_plan.get("charge_cents", 0)) if valid else 0
	return {
		"items": [
			{"label": "%s — %.1f m" % [profile.display_name, length], "cents": -charge},
			{"label": "Width %.1f m" % profile.get_total_width(), "cents": 0},
		],
		"total_cents": -charge,
		"affordable": EconomyManager.can_afford(charge),
		"valid": valid,
		"reason": "" if _is_unbegun() else _reason,
	}


## Only the first click is down: there is no road yet, and so nothing to refuse.
func _is_unbegun() -> bool:
	return _armed and not _is_moving() and _start.distance_to(_end) < RoadNetwork.MIN_SEGMENT_LENGTH_M


func commit() -> bool:
	return _commit()


func _exit_tree() -> void:
	_clear_move()
	_close_session()


func _clear_move() -> void:
	if _move_graph != null:
		_move_graph.free()
		_move_graph = null
	_moving = null
	if _node_move != null:
		_node_move.close()
		_node_move = null
	_anchors = []
	_lines = []


func _is_moving() -> bool:
	return _moving != null or _node_move != null


func cancel() -> void:
	_clear_move()
	_armed = false
	_press_armed = false
	_through = Vector3.ZERO
	_through_set = false
	_through_corner = false
	_grip_drag = false
	_grip_moved = false
	_anchor_edit.clear()
	_plan = {}
	_reason = ""
	if preview != null:
		preview.clear()
		preview.view().clear()
		_show_nodes()


func is_armed() -> bool:
	return _armed


# --- curve editing public surface (Wave 3) ----------------------------------

func curve_intents() -> PackedStringArray:
	return PackedStringArray(["curve", "straighten", "corner", "finish", "cancel"])


## Public curve actions for the HUD and input lanes: curve, straighten, corner, finish, cancel.
func curve_intent(action: StringName) -> bool:
	match action:
		&"curve":
			if not _anchor_edit.is_empty():
				cancel_anchor_drag()
			if not _armed:
				mode = THROUGH
				return true
			mode = THROUGH
			_through = _start
			_through_set = false
			_through_corner = false
			_grip_drag = false
			_refresh()
			return true
		&"straighten":
			if not _armed:
				return false
			_through = Vector3.ZERO
			_through_set = false
			_through_corner = false
			_grip_drag = false
			_grip_moved = false
			_bulge = 0.0
			if mode == THROUGH:
				mode = 0
			_refresh()
			return bool(_plan.get("ok", false))
		&"corner":
			if not _armed or not _through_set:
				return false
			_through_corner = not _through_corner
			_refresh()
			return true
		&"finish":
			if not _anchor_edit.is_empty():
				return finish_anchor_drag()
			if not _armed:
				return false
			return _commit()
		&"cancel":
			cancel()
			return true
	return false


## The midpoint bend grip of an armed straight preview, or {} when none is shown.
func get_bend_grip() -> Dictionary:
	if not _armed:
		return {}
	if not (_grip_drag or (mode == 0 and not _through_set)):
		return {}
	var position := _through_at_chord_mid()
	if _grip_drag:
		position = _through
	elif bool(_plan.get("ok", false)) and _plan.get("draft") is PackedVector3Array:
		var points: PackedVector3Array = _plan["draft"]
		if points.size() >= 2:
			position = _point_half(points)
	var width := draft.get_total_width() if draft != null else 8.0
	return {
		"kind": &"bend", "role": &"bend", "position": position,
		"radius": maxf(GRIP_RADIUS_MIN_M, width * 0.25), "editable": true,
	}


## Visible grips and rings of the current preview: bend grip, through/corner knots and
## continuation rings. Rows: {kind, role, position, index, editable}.
func get_curve_grips() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _armed or _is_moving():
		return out
	if bool(_plan.get("authored", false)) and _plan.get("curve_knots") is PackedVector3Array:
		var knots: PackedVector3Array = _plan["curve_knots"]
		var corners: PackedInt32Array = _plan.get("curve_corners", PackedInt32Array())
		for i in knots.size():
			var kind: StringName = &"start" if i == 0 else (&"continue" if i == knots.size() - 1 else (&"corner" if corners.has(i) else &"through"))
			out.append({
				"kind": kind, "role": kind, "position": knots[i], "index": i,
				"editable": i > 0 and i < knots.size() - 1,
			})
		return out
	out.append({"kind": &"start", "role": &"continue", "position": _start, "index": 0, "editable": false})
	var grip := get_bend_grip()
	if not grip.is_empty():
		out.append({"kind": &"bend", "role": &"bend", "position": grip["position"], "index": 1, "editable": true})
	out.append({"kind": &"continue", "role": &"continue", "position": _end, "index": 2, "editable": false})
	return out


## Nearest editable anchor of an existing road segment within `radius_m` of the hit.
func pick_anchor(ground_hit: Dictionary, radius_m: float = 2.5) -> Dictionary:
	if not ground_hit.get("hit", false) or network == null:
		return {}
	var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
	if mode == MOVE_END and _node_at(point) != null:
		return {}
	return get_anchor_near(Vector2(point.x, point.z), radius_m)


func get_anchor_near(xz: Vector2, radius_m: float = 2.5) -> Dictionary:
	if network == null:
		return {}
	var graph := _graph
	var best: Dictionary = {}
	var best_distance := radius_m
	for segment in graph.get_segments():
		var rows := RoadCurve.anchors(segment)
		for row in rows:
			if not bool(row.get("editable", false)):
				continue
			var at: Vector3 = row["position"]
			var distance := xz.distance_to(Vector2(at.x, at.z))
			if distance <= best_distance:
				best_distance = distance
				best = {
					"segment_id": segment.id, "index": int(row["index"]),
					"position": at, "kind": row["kind"], "distance": distance,
				}
	return best


func is_anchor_dragging() -> bool:
	return not _anchor_edit.is_empty()


## Start moving one editable anchor of an existing road. The graph itself stays
## untouched until finish_anchor_drag() stages or commits one plan.
func begin_anchor_drag(anchor: Dictionary) -> bool:
	if anchor.is_empty() or network == null:
		return false
	var segment_id := StringName(anchor.get("segment_id", &""))
	var segment := _graph.get_segment(segment_id)
	if segment == null:
		return false
	var rows := RoadCurve.anchors(segment)
	var index := int(anchor.get("index", -1))
	if index < 0 or index >= rows.size() or not bool(rows[index].get("editable", false)):
		return false
	if _armed:
		cancel()
	_anchor_edit = {
		"segment_id": segment_id, "index": index, "moved": false,
		"start_position": rows[index]["position"],
	}
	_reason = ""
	return true


## Move the stored anchor to `point`. Invalid or blocked moves keep the last valid preview.
func drag_anchor(point: Vector3) -> bool:
	if _anchor_edit.is_empty():
		return false
	var id := StringName(_anchor_edit["segment_id"])
	var segment := _graph.get_segment(id)
	if segment == null:
		return false
	var moved := RoadCurve.move_anchor(segment, int(_anchor_edit["index"]), point)
	if not bool(moved.get("ok", false)):
		_reason = player_reason(String(moved.get("reason", "")), "This bend can't go there.")
		return false
	var points: PackedVector3Array = moved["points"]
	var start_node := _graph.get_road_node(segment.start_node_id)
	var end_node := _graph.get_road_node(segment.end_node_id)
	if start_node == null or end_node == null:
		return false
	points[0] = start_node.position
	points[points.size() - 1] = end_node.position
	var old_length := segment.get_length()
	var new_length := RoadCurve.length_of(points)
	var plan := {
		"ok": true, "reason": "", "profile": segment.profile, "edited_id": id,
		"curve_edit": true, "source_revision": _graph.get_revision(), "draft": points,
		"length_m": new_length,
		"charge_cents": maxi(0, segment.profile.get_cost_cents(new_length) - segment.profile.get_cost_cents(old_length)),
		"is_curve": bool(moved.get("authored", false)) or segment.is_curve,
	}
	if bool(moved.get("authored", false)):
		plan["authored"] = true
		plan["curve_version"] = RoadCurve.VERSION
		plan["curve_knots"] = moved["curve_knots"]
		plan["curve_corners"] = moved["curve_corners"]
		plan["curve_tangents"] = moved["curve_tangents"]
	var blocked := RoadClearance.plan_problem(plan, _graph)
	if not blocked.is_empty():
		_reason = blocked
		return false
	_plan = plan
	_anchor_edit["moved"] = true
	_anchor_edit["position"] = point
	_reason = ""
	if preview != null:
		preview.show_draft(points, segment.profile, true)
	return true


func finish_anchor_drag() -> bool:
	if _anchor_edit.is_empty():
		return false
	if not bool(_anchor_edit.get("moved", false)):
		cancel_anchor_drag()
		return false
	var ok := _commit()
	cancel_anchor_drag()
	return ok


func cancel_anchor_drag() -> void:
	if _anchor_edit.is_empty():
		return
	_anchor_edit.clear()
	_plan = {}
	_reason = ""
	if preview != null:
		preview.clear()


func _has_curve_preview() -> bool:
	if not _armed:
		return false
	if bool(_plan.get("authored", false)):
		return true
	return mode == 1 and absf(_bulge) > 0.001


func _point_half(points: PackedVector3Array) -> Vector3:
	var total := RoadCurve.length_of(points)
	if total <= 0.001:
		return points[0]
	var target := total * 0.5
	var walked := 0.0
	for i in range(1, points.size()):
		var span := points[i].distance_to(points[i - 1])
		if walked + span >= target:
			return points[i - 1].lerp(points[i], (target - walked) / maxf(span, 0.0001))
		walked += span
	return points[points.size() - 1]


func _through_at_chord_mid() -> Vector3:
	var mid := _start.lerp(_end, 0.5)
	mid.y = TerrainService.get_height_at(mid.x, mid.z)
	return mid


func _preview_bend(point: Vector3) -> bool:
	var previous_through := _through
	var previous_plan := _plan
	_through = point
	_refresh()
	if bool(_plan.get("ok", false)):
		return true
	var failed_reason := _reason
	_through = previous_through
	_plan = previous_plan
	_reason = failed_reason
	if preview != null and previous_plan.get("draft") is PackedVector3Array:
		preview.show_draft(previous_plan["draft"], draft, false)
	return false


func _curve_tangents_for(knots: PackedVector3Array) -> PackedVector3Array:
	var tangents := PackedVector3Array()
	for i in knots.size():
		tangents.append(Vector3.ZERO)
	if knots.size() < 2:
		return tangents
	if not _start_node_id.is_empty():
		var start_dir := _continuation_tangent(_start_node_id, knots[1] - knots[0])
		if start_dir.length_squared() > 0.01:
			tangents[0] = start_dir
	if not _end_node_id.is_empty():
		var end_dir := _arrival_tangent(_end_node_id, knots[knots.size() - 1] - knots[knots.size() - 2])
		if end_dir.length_squared() > 0.01:
			tangents[tangents.size() - 1] = end_dir
	return tangents


## Direction of travel to continue smoothly past `node_id` into a new road toward `toward`.
func _continuation_tangent(node_id: StringName, toward: Vector3) -> Vector3:
	var graph := _graph
	if graph == null:
		return Vector3.ZERO
	var node := graph.get_road_node(node_id)
	if node == null:
		return Vector3.ZERO
	var aim := Vector2(toward.x, toward.z)
	if aim.length_squared() < 0.000001:
		return Vector3.ZERO
	aim = aim.normalized()
	var best := Vector3.ZERO
	var best_align := 0.5
	for raw_id in node.segment_ids:
		var segment := graph.get_segment(raw_id)
		if segment == null:
			continue
		var other := graph.get_road_node(segment.get_other_node_id(node_id))
		if other == null:
			continue
		var direction := Vector2(node.position.x - other.position.x, node.position.z - other.position.z)
		if direction.length_squared() < 0.000001:
			continue
		direction = direction.normalized()
		var align := direction.dot(aim)
		if align > best_align:
			best_align = align
			best = Vector3(direction.x, 0.0, direction.y)
	return best


## Direction of travel arriving at `node_id` that continues smoothly along an existing road.
func _arrival_tangent(node_id: StringName, approach: Vector3) -> Vector3:
	var graph := _graph
	if graph == null:
		return Vector3.ZERO
	var node := graph.get_road_node(node_id)
	if node == null:
		return Vector3.ZERO
	var aim := Vector2(approach.x, approach.z)
	if aim.length_squared() < 0.000001:
		return Vector3.ZERO
	aim = aim.normalized()
	var best := Vector3.ZERO
	var best_align := 0.5
	for raw_id in node.segment_ids:
		var segment := graph.get_segment(raw_id)
		if segment == null:
			continue
		var other := graph.get_road_node(segment.get_other_node_id(node_id))
		if other == null:
			continue
		var direction := Vector2(other.position.x - node.position.x, other.position.z - node.position.z)
		if direction.length_squared() < 0.000001:
			continue
		direction = direction.normalized()
		var align := direction.dot(aim)
		if align > best_align:
			best_align = align
			best = Vector3(direction.x, 0.0, direction.y)
	return best


## Cursor tooltip source for P2.1's toolbar; the toast is the visible refusal today.
# --- gesture ----------------------------------------------------------------

## The node a press at `at` would take: the one its mark lights up for.
func _node_at(at: Vector3) -> RoadNode:
	var node := _graph.find_node_within(Vector2(at.x, at.z), MOVE_REACH_M)
	return node if node != null and _is_road_node(node) else null


## Front walks belong to their lots and show no marks.
func _is_road_node(node: RoadNode) -> bool:
	return node.segment_ids.any(func(id: StringName) -> bool:
		var segment := _graph.get_segment(id)
		return segment != null and not segment.is_private())


## Why a node is fixed. Asked once for every node and state of the district.
func _locked(node: RoadNode) -> String:
	var parcels := ServiceLocator.get_service(&"parcels")
	var now := [_graph, _graph.get_revision(), RoadService.get_curb_revision(),
		parcels.call(&"get_revision") if parcels != null and parcels.has_method(&"get_revision") else 0]
	if now != _locks_at:
		_locks_at = now
		_locks.clear()
	if not _locks.has(node.id):
		_locks[node.id] = RoadNodeMove.locked(_graph, node, RoadService.get_network() == network,
			_session.frames[_session.cursor].owners if _session != null else {})
	return _locks[node.id]


func _arm_move(hit: Dictionary) -> bool:
	var point: Vector3 = hit["position"]
	var node := _node_at(point)
	if node == null:
		_notify("Press on a marked road end or junction to move it.", 1, point)
		return false
	var why := _locked(node)
	if not why.is_empty():
		_notify(why, 1, point)
		return false
	_moving_tip = node.id
	_end = node.position
	_end_node_id = &""
	_bulge = 0.0
	_source_revision = _graph.get_revision()
	_anchors = RoadNodeMove.anchors(_graph, node)
	if RoadNodeMove.is_loose(_graph, node):
		_moving = _graph.get_segment(node.segment_ids[0])
		_needed = RoadNodeMove.is_needed(_moving)
		_start_node_id = _moving.get_other_node_id(node.id)
		_start = _graph.get_road_node(_start_node_id).position
		_move_graph = _graph.duplicate_for_dry_run()
		_move_graph.remove_node(node.id)
	else:
		_node_move = RoadNodeMove.new(_graph, node)
	_armed = true
	_refresh()
	return true


func _far_enough(hit: Dictionary) -> bool:
	return _press_position.distance_to(hit["position"]) >= DRAG_COMMIT_M


## Every node that can move, the one under the pointer lit, and why a fixed one is fixed.
func _show_nodes(at: Variant = null) -> void:
	if mode != MOVE_END or network == null or preview == null or not (_active or at != null):
		return
	var over := _node_at(at) if at is Vector3 and not _armed else null
	var why := _locked(over) if over != null else ""
	var rows: Array = []
	for node in _graph.get_nodes():
		if not _is_road_node(node) or _armed and node.id == _moving_tip:
			continue
		var fixed := not _locked(node).is_empty()
		var mark := RoadMoveView.Mark.FIXED if fixed else RoadMoveView.Mark.OVER if node == over else RoadMoveView.Mark.FREE
		rows.append([node.position, mark])
	if _armed:
		rows.append([_end, RoadMoveView.Mark.HELD])
	preview.view().show_nodes(rows)
	if not _armed:
		preview.view().show_text(why, over.position if over != null else Vector3.ZERO)


func _preview_replacement(hit: Dictionary) -> void:
	_plan = {}
	_reason = "Point at a road to change its type."
	if preview != null:
		preview.clear()
	if not hit.get("hit", false) or network == null:
		return
	var pos: Vector3 = hit["position"]
	var near := _graph.nearest_segment(Vector2(pos.x, pos.z), SEGMENT_SNAP_SEARCH_M)
	var segment := _graph.get_segment(near.get("segment_id", &""))
	if segment == null or float(near["distance"]) > maxf(3.0, segment.get_total_width() * 0.5):
		return
	if draft.get_total_width() > RoadProfile.MAX_STREET_WIDTH + 0.0001:
		_reason = "This road is too wide to replace a street. Choose a road up to 16.8 m wide."
		return
	if RoadService.get_network() == network and not RoadService.get_curb_cuts_for_segment(segment.id).is_empty():
		_reason = "This road has driveways. Disconnect them before changing the road type."
		return
	if segment.profile.signature() == draft.signature():
		_reason = "This road already has that type. Pick another road type."
		return
	var length := segment.get_length()
	_reason = ""
	_plan = {
		"ok": true, "replace_profile": true, "edited_id": segment.id,
		"source_revision": _graph.get_revision(), "profile": draft.copy(), "length_m": length,
		"charge_cents": maxi(0, draft.get_cost_cents(length) - segment.profile.get_cost_cents(length)),
	}
	_apply_clearance(_graph)
	if preview != null:
		preview.show_draft(segment.control_points, draft, _reason.is_empty())


func _arm(ground_hit: Dictionary) -> bool:
	if network == null:
		push_warning("RoadTool: no road network is available.")
		var hit_value: Variant = ground_hit.get("position", null)
		_notify("That tool isn't available in this game.", 1, hit_value if hit_value is Vector3 else null)
		return false
	var resolved := _start_spot(ground_hit)
	if resolved.has("reason"):
		_notify(resolved["reason"], 1, resolved["position"])
		return false
	if preview != null:
		preview.view().hide_start()
	_start = resolved["position"]
	_start_node_id = resolved["node_id"]
	_end = _start
	_end_node_id = _start_node_id
	_bulge = 0.0
	_through = _start
	_through_set = false
	_through_corner = false
	_grip_drag = false
	_grip_moved = false
	_anchor_edit.clear()
	_armed = true
	_refresh()
	return true


## Where a road would start: what a click takes and what the marker shows (BM11.6).
## `{position, node_id, kind, along}`, with a `reason` where none can start.
func _start_spot(hit: Dictionary) -> Dictionary:
	var spot := _resolve_point(hit, Vector3.ZERO, false)
	var at := Vector2(spot["position"].x, spot["position"].z)
	spot["kind"] = RoadMoveView.Start.GROUND
	spot["along"] = Vector2.RIGHT
	if not StringName(spot["node_id"]).is_empty():
		spot["kind"] = RoadMoveView.Start.NODE
		return spot
	# plan_placement() joins a road this close even with Shift held.
	var near := _graph.nearest_segment(at, 0.6)
	var road := _graph.get_segment(near.get("segment_id", &""))
	if road != null:
		var point: Vector2 = near["point"]
		# So near its end no road is split: take the end, or two of them lie on one spot.
		var end := _graph.find_node_within(point, RoadNetwork.JACKKNIFE_GUARD_M)
		if end != null:
			spot["position"] = end.position
			spot["node_id"] = end.id
			spot["kind"] = RoadMoveView.Start.NODE
			return spot
		if road.is_bridge:
			spot["reason"] = "Roads join a bridge at its ends. Start there."
		spot["position"] = Vector3(point.x, spot["position"].y, point.y)
		spot["kind"] = RoadMoveView.Start.ROAD
		spot["along"] = _direction_at(road, point)
		return spot
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var homes := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if homes != null and homes.query_at(at) != null:
		spot["reason"] = "A road can't start in a building. Pick a point outside."
	elif parcels != null and parcels.parcel_at(at) != null:
		spot["reason"] = "A road can't start on a lot. Pick a point outside."
	elif snap_enabled and GridManager.grid_enabled and not force_free and not (bool(hit.get("snap_free", false)) and mode != 1):
		spot["kind"] = RoadMoveView.Start.GRID
	return spot


static func _direction_at(road: RoadSegment, point: Vector2) -> Vector2:
	var line := road.get_plan_polyline()
	var best := INF
	var out := Vector2.RIGHT
	for i in line.size() - 1:
		var off := Geometry2D.get_closest_point_to_segment(point, line[i], line[i + 1]).distance_to(point)
		if off < best:
			best = off
			out = line[i].direction_to(line[i + 1])
	return out


func _show_start(hit: Dictionary) -> void:
	if preview == null or network == null:
		return
	var at: Vector3 = hit.get("position", Vector3.ZERO)
	if not hit.get("hit", false) or not GridManager.is_in_bounds(Vector2(at.x, at.z)):
		preview.view().hide_start()
		return
	var spot := _start_spot(hit)
	if spot.has("reason"):
		preview.view().hide_start()
	else:
		preview.view().show_start(spot["position"], spot["kind"], draft.get_total_width(), spot["along"])


func _on_motion(motion: InputEventMouseMotion, ground_hit: Dictionary) -> bool:
	if mode == REPLACE:
		_preview_replacement(ground_hit)
		return true
	if not _armed:
		if mode == MOVE_END:
			_show_nodes(ground_hit["position"] if ground_hit.get("hit", false) else Vector3.INF)
		elif mode != ENTRY:
			_show_start(ground_hit)
		return false
	if not ground_hit.get("hit", false):
		return false
	# A click with a shaky hand takes the node and moves nothing.
	if _is_moving() and _press_armed and not _far_enough(ground_hit):
		return true
	var resolved := _resolve_point(ground_hit, _start, true)
	if mode == 1 and motion.shift_pressed:
		var point: Vector3 = resolved["position"]
		var chord := Vector2(_end.x - _start.x, _end.z - _start.z)
		if chord.length() > 0.5:
			var normal := Vector2(-chord.y, chord.x).normalized()
			var cursor := Vector2(point.x - _start.x, point.z - _start.z)
			_bulge = (cursor - chord * 0.5).dot(normal)
	else:
		_end = resolved["position"]
		_end_node_id = resolved["node_id"]
	_refresh()
	return true


func _commit() -> bool:
	if mode != REPLACE and mode != ENTRY and _anchor_edit.is_empty():
		_refresh()
	if not bool(_plan.get("ok", false)):
		var text := _reason if not _reason.is_empty() else "Click a start point first."
		if _armed:
			_notify(text, 1, _end)
		else:
			_notify(text, 1)
		return false
	if _is_moving() and _end.distance_to(_graph.get_road_node(_moving_tip).position) < 0.05:
		cancel()
		return true
	if _session != null:
		var issue := _session.stage(_plan)
		if not issue.is_empty():
			_reason = issue
			_notify(issue, 1)
			return false
		_show_plan()
	else:
		var command: EditorCommand = MoveNodeCommand.new(network, _plan) if _node_move != null else RoadCommand.new(network, _plan)
		if not CommandStack.commit(LinkedEdit.wrap(command)):
			return false
	cancel()
	EventBus.tool_options_changed.emit()
	return true


func _refresh() -> void:
	if network == null:
		_plan = {}
		_reason = ""
		if not _warned_no_network:
			_warned_no_network = true
			push_warning("RoadTool: no road network is available.")
		return
	if not _anchor_edit.is_empty():
		return
	if not _armed:
		_plan = {}
		_reason = ""
		if preview != null:
			preview.clear()
		return
	if _node_move != null:
		_refresh_node_move()
		return
	var graph := _move_graph if _moving != null else _graph
	var profile := _moving.profile if _moving != null else draft
	var curve_data: Dictionary = {}
	if _through_set and (mode == THROUGH or mode == 0 or _grip_drag):
		var knots := PackedVector3Array([_start, _through, _end])
		var corners := PackedInt32Array()
		if _through_corner:
			corners.append(1)
		curve_data = {
			"knots": knots, "corners": corners,
			"tangents": _curve_tangents_for(knots), "is_curve": true,
		}
	if not curve_data.is_empty():
		_plan = graph.plan_placement(_start_node_id, _start, _end, profile, true, 0.0, _end_node_id, curve_data)
	else:
		_plan = graph.plan_placement(_start_node_id, _start, _end, profile, mode == 1, _bulge, _end_node_id)
	if mode == BRIDGE and _plan.get("ok", false):
		_shape_bridge()
	if _moving != null:
		if _source_revision != _graph.get_revision():
			cancel()
			_reason = "The road changed. Pick an end point again."
			return
		_plan["source_revision"] = _source_revision
		_plan["edited_id"] = _moving.id
		_plan["moved_node"] = _moving_tip
		_plan["charge_cents"] = maxi(0, int(_plan.get("charge_cents", 0)) - profile.get_cost_cents(_moving.get_length()))
		var lanes := RoadNodeMove.lane_problem(_moving, float(_plan.get("length_m", 0.0)))
		if _plan.get("ok", false) and not lanes.is_empty():
			_plan["ok"] = false
			_plan["reason"] = lanes
	_apply_clearance(_graph)
	if bool(_plan.get("ok", false)):
		_reason = ""
	else:
		_reason = player_reason(String(_plan.get("reason", "")), "This road can't be placed here. Pick another start or end point.")
	if preview != null:
		var points := PackedVector3Array()
		if _plan.has("draft"):
			points = _plan["draft"]
		if points.size() < 2:
			points = PackedVector3Array([_start, _end])
		if _moving != null:
			var road := RoadSegment.new()
			road.control_points = points
			road.profile = profile
			road.start_node_id = _start_node_id
			road.end_node_id = _moving_tip
			_show_move([road], [_moving], not _end_node_id.is_empty() or not (_plan.get("end_split", {}) as Dictionary).is_empty())
			return
		preview.show_draft(points, profile, _reason.is_empty() or _is_unbegun())
		if mode == BRIDGE and _plan.get("ok", false):
			preview.show_bridge(points, profile.get_total_width(), bridge_style)


func _refresh_node_move() -> void:
	if _node_move.revision != _graph.get_revision():
		cancel()
		_reason = player_reason("The road changed")
		return
	_plan = _node_move.plan(_end)
	_reason = _plan["reason"]
	if preview != null:
		_show_move(_plan["rows"], _node_move.get_segments())


func _show_move(now: Array, was: Array, joins := false) -> void:
	var view := preview.view()
	view.show_move(now, was, _end, _reason.is_empty(), _lines, joins)
	_show_nodes(_end)
	view.show_text(_reason, _end)


## A short in-bounds stub is the only editable part. Its perpendicular end on
## the boundary is enough for RoadRoot to reproduce the approach after a load.
func _preview_entry(hit: Dictionary) -> void:
	_plan = {}
	_reason = "Choose a dry edge within 24 m of the district border."
	if preview != null:
		preview.clear()
	var value: Variant = hit.get("position") if hit.get("hit", false) else hit.get("beyond")
	if not value is Vector3:
		return
	var p := Vector2(value.x, value.z)
	var half := GridManager.get_bounds().end.x
	var axis := Vector2.RIGHT * signf(p.x) if absf(p.x) > absf(p.y) else Vector2.DOWN * signf(p.y)
	var gap := half - p.dot(axis)
	if gap > ENTRY_RANGE or gap < -6.0:
		return
	if axis == Vector2.DOWN and GridManager.border == "water":
		_reason = "Choose a land edge. The coast opens onto the sea."
		return
	if absf(p.dot(axis.orthogonal())) > half - draft.get_total_width():
		_reason = "Move the entrance away from the corner."
		return
	var edge := p + axis * gap
	var tip := edge - axis * ENTRY_RANGE
	_start = Vector3(edge.x, TerrainService.get_height_at(edge.x, edge.y), edge.y)
	_end = Vector3(tip.x, TerrainService.get_height_at(tip.x, tip.y), tip.y)
	for i in 25:
		var probe := edge - axis * i
		if TerrainService.get_height_at(probe.x, probe.y) < -0.1:
			_reason = "Choose a dry approach or raise the shoreline first."
			return
	if _graph.find_node_within(edge, draft.get_total_width()) != null:
		_reason = "Leave space between entrances."
		return
	_plan = _graph.plan_placement(&"", _start, _end, draft)
	_apply_clearance(_graph)
	_reason = "" if _plan.get("ok", false) else player_reason(_plan.get("reason", ""))
	if preview != null:
		var outside := _start + Vector3(axis.x, 0, axis.y) * 32.0
		preview.show_draft(PackedVector3Array([outside, _start, _end]), draft, _reason.is_empty())


## Store the arch as actual control points so road traffic follows the deck.
func _shape_bridge() -> void:
	var a: Vector3 = _plan.start_position
	var b: Vector3 = _plan.end_position
	var span := Vector2(b.x - a.x, b.z - a.z).length()
	if span < 6.0 or minf(a.y, b.y) < -0.1 or absf(a.y - b.y) > span * 0.25:
		_plan.ok = false
		_plan.reason = "Choose two dry banks at similar heights, at least 6 m apart."
		return
	var points := PackedVector3Array([a])
	var steps := maxi(16, ceili(span / 1.5))
	var right := (b - a).cross(Vector3.UP).normalized() * (draft.get_total_width() * 0.5 + 0.3)
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var point := a.lerp(b, t)
		point.y += BridgeStructure.rise(bridge_style, span) * sin(PI * t)
		if i != steps:
			for side: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
				var probe := point + right * side
				point.y = maxf(point.y, TerrainService.get_height_at(probe.x, probe.z) + 0.08)
		points.append(point)
	# Feather a high bank back along the span instead of letting the drape
	# turn one protruding rock into a step. Preserve both connection heights.
	var max_step := span * 0.28 / steps
	for i in range(1, steps):
		points[i].y = maxf(points[i].y, points[i - 1].y - max_step)
	for i in range(steps - 1, 0, -1):
		points[i].y = maxf(points[i].y, points[i + 1].y - max_step)
	if points[1].y > a.y + max_step + 0.35 or points[-2].y > b.y + max_step + 0.35:
		_plan.ok = false
		_plan.reason = "The approach is too steep. Start farther back on level ground."
		return
	var length := 0.0
	for i in steps:
		length += points[i].distance_to(points[i + 1])
	for crossing in _plan.crossings:
		var host := _graph.get_segment(crossing.segment_id)
		var station := clampf(float(crossing.d) / span * steps, 0.0, steps)
		var index := mini(floori(station), steps - 1)
		var deck := lerpf(points[index].y, points[index + 1].y, station - index)
		if deck - float(crossing.host_y) < RoadNetwork.DECK_CLEARANCE_M or host.is_bridge:
			_plan.ok = false
			_plan.reason = "Keep the bridge clear of junctions. Connect roads at the ends."
			return
	_plan.crossings = []
	_plan.draft = points
	_plan.bridge = true
	_plan.bridge_style = bridge_style
	_plan.length_m = length
	_plan.break_distances = PackedFloat32Array([0, length])
	_plan.charge_cents = draft.get_cost_cents(length)


## Say a road cannot go through lots and buildings while it is still a preview.
func _apply_clearance(graph: RoadNetwork) -> void:
	if not bool(_plan.get("ok", false)):
		return
	var blocked := ""
	if _moving != null and not _needed and _plan["draft"] is PackedVector3Array:
		blocked = RoadClearance.corridor_problem(PathShape.flat(_plan["draft"]), _moving.get_total_width())
	else:
		blocked = RoadClearance.plan_problem(_plan, graph)
	if blocked.is_empty():
		return
	_plan["ok"] = false
	_plan["reason"] = blocked
	_reason = blocked


func _resolve_point(ground_hit: Dictionary, reference: Vector3, use_angle: bool) -> Dictionary:
	if not bool(ground_hit.get("hit", false)):
		return {"position": reference, "node_id": &""}
	var position: Variant = ground_hit.get("position")
	if not (position is Vector3):
		return {"position": reference, "node_id": &""}
	var hit: Vector3 = position
	var xz := GridManager.clamp_to_bounds(Vector2(hit.x, hit.z))
	# Shift or the Free option releases roads, magnets, grid and angle; in legacy Curve
	# mode Shift still bends the cubic instead (_on_motion).
	var legacy_bend := mode == 1 and bool(ground_hit.get("snap_free", false))
	var free := (bool(ground_hit.get("snap_free", false)) or force_free) and not legacy_bend
	_last_snap = &"free"
	if free:
		var hinted := StringName(ground_hit.get("snap_source", &""))
		if not hinted.is_empty():
			_last_snap = hinted
	if _is_moving():
		return _resolve_move(xz, free)
	if (magnets_enabled if _session != null else snap_enabled) and not free and network != null:
		var graph := _move_graph if _moving != null else _graph
		var node := graph.find_node_within(xz, NODE_SNAP_M)
		if node != null:
			_last_snap = &"node"
			return {"position": node.position, "node_id": node.id}
		var on_road := snap_to_road(xz)
		if not on_road.is_empty():
			_last_snap = &"road"
			return on_road
	if snap_enabled and not free:
		var snapped := GridManager.snap_position(xz)
		if snapped.distance_to(xz) > 0.0001:
			_last_snap = &"grid"
		xz = snapped
	var point := Vector3(xz.x, TerrainService.get_height_at(xz.x, xz.y), xz.y)
	if use_angle and mode == 0 and not free:
		var shaped := _apply_angle_step(reference, point)
		if shaped.distance_to(point) > 0.0001:
			_last_snap = &"angle"
		point = shaped
	return {"position": point, "node_id": &""}


## A moved node: a road or a road end it may join, else the grid, and then the clean angles
## of the roads that follow it.
func _resolve_move(xz: Vector2, free: bool) -> Dictionary:
	_lines = []
	var step := 0.0 if free else RoadAngles.STEPS[angle_step]
	if _moving != null and not free and (magnets_enabled if _session != null else snap_enabled):
		var node := _move_graph.find_node_within(xz, NODE_SNAP_M)
		if node != null:
			_last_snap = &"node"
			return {"position": node.position, "node_id": node.id}
		var on_road := snap_to_road(xz)
		if not on_road.is_empty():
			_last_snap = &"road"
			var host := _move_graph.get_segment(_move_graph.nearest_segment(xz, SEGMENT_SNAP_SEARCH_M)["segment_id"])
			var spot: Vector3 = on_road["position"]
			var fit: Variant = null
			if not _anchors.is_empty():
				fit = RoadAngles.on_line(Vector2(spot.x, spot.z), _anchors[0], host.get_plan_polyline(), step, NODE_SNAP_M)
			if fit != null:
				on_road["position"] = Vector3(fit.x, TerrainService.get_height_at(fit.x, fit.y), fit.y)
				_lines = [[_anchors[0]["pos"], fit]]
			return on_road
	if snap_enabled and not free:
		xz = GridManager.snap_position(xz)
		_last_snap = &"grid"
	var clean := RoadAngles.snap(xz, _anchors, step)
	if GridManager.is_in_bounds(clean["point"]):
		xz = clean["point"]
		_lines = clean["lines"]
		if not _lines.is_empty():
			_last_snap = &"angle"
	return {"position": Vector3(xz.x, TerrainService.get_height_at(xz.x, xz.y), xz.y), "node_id": &""}


## The nearest point on an existing road's centreline when `xz` is over that road
## (within half its width, never less than the old 3 m snap), as a resolved point
## with no node id: plan_placement() turns it into a T junction by splitting the
## host. Empty when no road is under the pointer.
func snap_to_road(xz: Vector2) -> Dictionary:
	if network == null:
		return {}
	var graph := _move_graph if _moving != null else _graph
	var near := graph.nearest_segment(xz, SEGMENT_SNAP_SEARCH_M)
	if near.is_empty():
		return {}
	var segment := graph.get_segment(near.get("segment_id", &""))
	if segment == null or segment.profile == null:
		return {}
	var reach := maxf(segment.profile.get_total_width() * 0.5, RoadNetwork.SNAP_RADIUS_M)
	if float(near.get("distance", INF)) > reach:
		return {}
	var point: Vector2 = near["point"]
	var height := TerrainService.get_height_at(point.x, point.y)
	return {"position": Vector3(point.x, height, point.y), "node_id": &""}


func _apply_angle_step(from: Vector3, to: Vector3) -> Vector3:
	var index := clampi(angle_step, 0, ANGLE_VALUES.size() - 1)
	var step: float = ANGLE_VALUES[index]
	if step <= 0.0:
		return to
	var delta := Vector2(to.x - from.x, to.z - from.z)
	if delta.length() < 0.01:
		return to
	var snapped := roundf(atan2(delta.y, delta.x) / deg_to_rad(step)) * deg_to_rad(step)
	var xz := Vector2(from.x, from.z) + Vector2(cos(snapped), sin(snapped)) * delta.length()
	xz = GridManager.clamp_to_bounds(xz)
	return Vector3(xz.x, TerrainService.get_height_at(xz.x, xz.y), xz.y)


# --- cross-section authoring ------------------------------------------------

func _after_profile_edit() -> void:
	draft.sanitise()
	draft.recompute_cost()
	if _armed:
		_refresh()


func _select_profile(index: int) -> void:
	if library == null:
		return
	var profile := library.get_at(index)
	if profile == null:
		return
	draft = profile.copy()
	draft.sanitise()
	draft.recompute_cost()


func _save_profile() -> void:
	if library == null:
		push_warning("RoadTool: no profile library is available.")
		_notify("That tool isn't available in this game.", 1)
		return
	var copy := draft.copy()
	# One custom profile per draft, re-saved on every click: strip our own suffix so the name does
	# not compound, and keep the id so the library overwrites its file instead of piling up copies
	# (a built-in id still gets a free derived id inside save_user_profile()/`_unique_id`).
	var base := String(copy.display_name)
	while base.ends_with(" (custom)"):
		base = base.trim_suffix(" (custom)")
	copy.display_name = "%s (custom)" % base
	var error := library.save_user_profile(copy)
	if error != OK:
		push_warning("RoadTool: save failed with error %d." % error)
		_notify("Couldn't save the road type. Check that the disk has space, then try again.", 2)
		return
	# save_user_profile() writes the id and name it landed on back onto the resource, so the
	# draft becomes exactly the saved profile rather than "whatever was appended last".
	draft = copy
	_notify("Road type saved. Pick it from the road type list to use it again.", 0)


# --- helpers ----------------------------------------------------------------

func _profile_labels() -> PackedStringArray:
	if library == null:
		return PackedStringArray()
	return library.get_labels()


func _profile_index() -> int:
	if library == null or draft == null:
		return 0
	var index := library.index_of_id(draft.profile_id)
	return index if index >= 0 else 0


func _option(
	id: StringName,
	label: String,
	kind: ToolOption.Kind,
	value: Variant,
	min_value: float,
	max_value: float,
	step: float,
	options: PackedStringArray,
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
	option.options = options
	option.unit = unit
	option.live_preview = true
	return option


func _index_of(value: Variant, labels: Variant, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	var index: int = labels.find(String(value))
	return index if index >= 0 else fallback


func _notify(text: String, severity: int, focus: Variant = null) -> void:
	var notice := {"text": text, "severity": severity}
	if focus is Vector3:
		notice["focus"] = focus
	EventBus.notice_posted.emit(notice)


## Turns the road network's refusal reasons into player words: the cause and the
## next step. Shared with RoadCommand so the preview and the commit say one thing.
static func player_reason(reason_text: String, fallback: String = "A road can't be placed here. Pick another start or end point.") -> String:
	var raw := reason_text.strip_edges()
	if raw.is_empty():
		return fallback
	if raw.begins_with("Angle too acute"):
		return "Roads must join at 45° or wider. Move the end point."
	if raw.begins_with("Road too short"):
		return "Roads need to be at least 2 m long. Drag farther."
	if raw.begins_with("Outside the district"):
		return "Roads must stay inside the district. Move the end point inside the map."
	if raw.begins_with("Too close to an existing junction"):
		return "This is too close to a junction. Leave at least 2 m before the next corner."
	if raw.begins_with("Elevation mismatch"):
		return "The road ends at a different height from the street. Route it to level ground or another point."
	if raw.begins_with("A road cannot loop back"):
		return "A road can't end where it started. Pick another end point."
	if raw.begins_with("Road too wide"):
		return "This road is too wide for a street. Choose a road up to 16.8 m wide."
	if raw.begins_with("Road profile has no width"):
		return "Pick a road type with lanes or a sidewalk."
	if raw.begins_with("No road profile"):
		return "Pick a road type first."
	if raw.begins_with("The road changed"):
		return "The road changed while this road was being placed. Try again."
	return raw
