class_name ZoneShapeModule
extends PlanEditModule
## CP3.1 - draw and edit a custom zone polygon (DESIGN.md §3 Zones row, §6.7).
##
## The Zones step module, sharing `PolygonDrawController` with the Area step. A zone is a
## `CustomZonePlan`: a closed arc-edged polygon, a category, and that category's parameters.
## It must stay inside the community boundary and must not overlap another zone; both are
## refused with a reason here, before anything reaches the session.
##
## Gestures:
##   * draw: click-to-add with the shared controller; a point outside the boundary is
##     refused ("Points must stay inside the area"), closing emits one `set_zone` record;
##   * click an existing zone to select it, drag one of its vertices to reshape it
##     (one `set_zone` record per drag);
##   * Del removes the selected (or hovered) zone through one `remove_zone` record;
##   * the category comes from the `zone_category` option.
##
## Record payload: `{kind: "set_zone", key, category, edges, params}`. `PlanRecords` validates
## the frozen `key` + `category` pair and the additive `edges`/`params` keys, and the session
## creates or replaces the `CustomZonePlan` in one mutation, so a draw or a drag is one undo.

const MODULE_ID := &"zone_edit"
const STEP := &"zones"

const VERTEX_PICK_M := PolygonDrawController.VERTEX_RADIUS_M
const ZONE_PICK_M := 0.0
const MIN_OVERLAP_M2 := 1.0
const CATEGORY_NAMES: Array[String] = ["residential", "commercial", "park", "civic"]
const LABEL_DRAW := "Draw zone"
const LABEL_EDIT := "Reshape zone"

var controller := PolygonDrawController.new()

var _category: int = CustomZonePlan.Category.RESIDENTIAL
var _edit_key: StringName = &""
## Per-category parameter values chosen before a zone exists (`zone_<cat>_<param>`).
var _param_defaults: Dictionary = {}
var _drag: Dictionary = {}
var _hover: Dictionary = {}
var _last_reason: String = ""


func get_module_id() -> StringName:
	return MODULE_ID


func get_step() -> StringName:
	return STEP


func activate(context: Object) -> void:
	super.activate(context)
	controller.reset()
	_category = CustomZonePlan.Category.RESIDENTIAL
	_edit_key = &""
	_drag = {}
	_last_reason = ""
	_hover = _idle_hover()


func deactivate() -> void:
	_drag = {}
	_edit_key = &""
	controller.reset()
	_hover = _idle_hover()
	super.deactivate()


func is_gesture_open() -> bool:
	return controller.is_drawing() or not _drag.is_empty()


func get_last_refusal() -> String:
	return _last_reason


func get_selection() -> Dictionary:
	if _edit_key == &"":
		return {}
	return {"kind": &"zone", "key": _edit_key}


func get_draft_count() -> int:
	return controller.point_count()


func step_back() -> bool:
	return controller.remove_last()


func finish_drawing() -> bool:
	if controller.point_count() < 3:
		return false
	var result := controller.finish()
	if StringName(str(result.get("action", &""))) != &"close":
		_last_reason = str(result.get("reason", ""))
		return false
	return _close_drawing(result["points"]) and not controller.is_drawing()


func get_shape_view() -> Dictionary:
	if controller.is_drawing():
		return {
			"draft": controller.points, "cursor": controller.cursor,
			"closing": controller.is_over_first(),
			"valid": controller.points.size() < 3 or controller.can_close(),
			"hint": str(controller.hover.get("cursor_hint", "")), "pointer": controller.cursor,
		}
	var handles: Array = []
	for zone in _zones():
		if _edit_key != &"" and StringName(str(zone.get("key", &""))) != _edit_key:
			continue
		var edges := _zone_edges(zone)
		if not _drag.is_empty() and StringName(str(zone.get("key", &""))) == _edit_key and _drag.has("live"):
			edges = _drag["live"]
		for index in edges.size():
			var at: Vector2 = (edges[index] as Dictionary)["start"]
			handles.append({"kind": &"corner", "point": at, "hot": at.distance_to(_hover.get("pointer", Vector2.INF)) <= _vertex_pick(at)})
	return {
		"handles": handles, "hint": str(_hover.get("cursor_hint", "")),
		"pointer": _hover.get("pointer", Vector2.INF),
	}


func _vertex_pick(at: Vector2) -> float:
	return pick_radius(at, PolygonDrawController.PICK_PX, VERTEX_PICK_M)


func cancel() -> void:
	_drag = {}
	_edit_key = &""
	controller.reset()
	_last_reason = ""
	_hover = _idle_hover()


# --- pointer ----------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if ctx == null:
		return false
	var point := plan_point(ground_hit)
	controller.pick_radius = _vertex_pick(point)
	controller.close_radius = pick_radius(point, PolygonDrawController.CLOSE_PX, PolygonDrawController.CLOSE_RADIUS_M)
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	if not _drag.is_empty():
		return _drag_pointer(event, point)
	if controller.is_drawing():
		return _draw_pointer(event, point)
	return _edit_pointer(event, point)


## World-space ground hit to plan space `(x, z)`.
static func plan_point(ground_hit: Dictionary) -> Vector2:
	var position: Variant = ground_hit.get("position", Vector3.ZERO)
	if not (position is Vector3):
		return Vector2.ZERO
	var world: Vector3 = position
	return Vector2(world.x, world.z)


func _draw_pointer(event: InputEvent, point: Vector2) -> bool:
	var result := controller.handle_pointer(event, point, _draw_context())
	var action := StringName(str(result.get("action", &"")))
	match action:
		&"close":
			return _close_drawing(result.get("points", PackedVector2Array()))
		&"refuse":
			_last_reason = str(result.get("reason", ""))
			return true
		&"add":
			_last_reason = ""
			return true
		&"backspace":
			return true
	return bool(result.get("consumed", false))


func _edit_pointer(event: InputEvent, point: Vector2) -> bool:
	if event is InputEventMouseMotion:
		_update_hover(point)
		return false
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return false
	if controller.recently_closed():
		return true

	var vertex := _nearest_zone_vertex(point)
	if not vertex.is_empty():
		var zone := _zone_by_key(StringName(str(vertex.get("key", &""))))
		if not zone.is_empty():
			_edit_key = StringName(str(zone.get("key", &"")))
			_drag = {
				"key": _edit_key,
				"index": int(vertex.get("index", -1)),
				"category": int(zone.get("category", _category)),
				"params": zone.get("params", {}),
				"start_edges": PolygonDrawController.copy_edges(_zone_edges(zone)),
			}
			return true

	var under := _zone_under(point)
	if not under.is_empty():
		_edit_key = StringName(str(under.get("key", &"")))
		_category = int(under.get("category", _category))
		_last_reason = ""
		return true

	if not Geom2D.point_in_polygon(point, _boundary()):
		_last_reason = "Click inside the community area to draw a zone."
		return false
	return _draw_pointer(event, point)


func _drag_pointer(event: InputEvent, point: Vector2) -> bool:
	if event is InputEventMouseMotion:
		var candidate := _drag_candidate(point)
		if candidate.is_empty():
			return true
		_last_reason = str(candidate.get("reason", ""))
		_drag["live"] = candidate["edges"]
		ctx.preview_edit(candidate["record"])
		return true
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index != MOUSE_BUTTON_LEFT or button.pressed:
		return false
	# The candidate is computed from the live gesture state, so `_drag` is cleared after it.
	var candidate := _drag_candidate(point)
	_drag = {}
	if candidate.is_empty():
		_abort()
		return true
	return _commit(candidate["record"], LABEL_EDIT)


func _drag_candidate(point: Vector2) -> Dictionary:
	var drag := _drag
	var edges: Array = drag.get("start_edges", [])
	var index := int(drag.get("index", -1))
	if index < 0 or index >= edges.size():
		return {}
	var moved := PolygonDrawController.move_vertex(edges, index, _snap_point(point))
	var reason := _zone_problem(moved, StringName(str(drag.get("key", &""))))
	var record := {
		"kind": &"set_zone",
		"key": StringName(str(drag.get("key", &""))),
		"category": int(drag.get("category", _category)),
		"edges": PolygonDrawController.rows(moved),
		"params": drag.get("params", {}),
	}
	return {"record": record, "reason": reason, "edges": moved}


func _handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	if key.keycode == KEY_BACKSPACE or key.physical_keycode == KEY_BACKSPACE:
		return controller.remove_last()
	if key.keycode != KEY_DELETE and key.physical_keycode != KEY_DELETE:
		return false
	var target := _edit_key
	if target == &"":
		var hovered := _zone_under(_hover.get("pointer", Vector2.ZERO))
		target = StringName(str(hovered.get("key", &"")))
	if target == &"":
		_last_reason = "Select a zone to delete."
		return true
	if not _commit({"kind": &"remove_zone", "key": target}, "Remove zone"):
		return true
	if _edit_key == target:
		_edit_key = &""
	return true


# --- gestures ---------------------------------------------------------------


func _close_drawing(polygon: PackedVector2Array) -> bool:
	if polygon.size() < 3:
		_last_reason = "A zone needs at least three points."
		return true
	var edges := PolygonDrawController.edges_from_points(polygon)
	var key := _edit_key
	if key == &"":
		key = _next_zone_key()
	var reason := _zone_problem(edges, key)
	if not reason.is_empty():
		_last_reason = reason
		controller.restore(polygon, reason)
		return true
	var record := {
		"kind": &"set_zone",
		"key": key,
		"category": _category,
		"edges": PolygonDrawController.rows(edges),
		"params": _params_for(_category),
	}
	if not _commit(record, LABEL_DRAW):
		controller.restore(polygon, _last_reason)
		return true
	controller.reset()
	_edit_key = key
	return true


func _commit(record: Dictionary, label: String) -> bool:
	if ctx == null or not ctx.has_method("apply_edit"):
		_last_reason = "The planner is not open."
		return false
	var ok := bool(ctx.apply_edit(record, label))
	if not ok and ctx.has_method("get_last_refusal"):
		_last_reason = str(ctx.get_last_refusal())
		return false
	_last_reason = ""
	return true


func _abort() -> void:
	_drag = {}
	if ctx != null and ctx.has_method("cancel_gesture"):
		ctx.cancel_gesture()


## "" when the zone may be authored, else the player-facing reason.
func _zone_problem(edges: Array, ignore_key: StringName) -> String:
	return zone_problem(edges, _boundary(), _zones(), ignore_key)


## The zone policy, pure and shared with `CommunityPlannerSession` (review fix): the module and
## the session's direct `set_zone` handler accept exactly the same rings, so a direct record can
## no longer place a structurally valid zone outside the plan or on top of another one.
## `ignore_key` is the zone being replaced, which is never compared with itself.
## No recursion and no side effects: arguments in, reason out.
static func zone_problem(
	edges: Array,
	boundary: PackedVector2Array,
	zones: Array,
	ignore_key: StringName
) -> String:
	if edges.size() < 3:
		return "A zone needs at least three points."
	if boundary.size() < 3:
		return "Close the community area first."
	var polygon := ArcEdgeMath.boundary_polygon(edges)
	if polygon.size() < 3 or not Geom2D.is_simple(Geom2D.resample_polyline(polygon, 2.0, true)):
		return "The zone crosses itself."
	for point in polygon:
		if not Geom2D.point_in_polygon(point, boundary):
			return "The zone must stay inside the community area."
	for raw in zones:
		if not (raw is Dictionary):
			continue
		var zone: Dictionary = raw
		if StringName(str(zone.get("key", &""))) == ignore_key:
			continue
		var other := ArcEdgeMath.boundary_polygon(zone_edge_rows(zone))
		if other.size() < 3:
			continue
		if _overlap_area(polygon, other) > MIN_OVERLAP_M2:
			return "The zone overlaps another zone."
	return ""


## The edge rows of a zone row or zone resource dictionary; empty when it carries none.
static func zone_edge_rows(zone: Dictionary) -> Array:
	var rows: Variant = zone.get("edges", [])
	return rows if rows is Array else []


static func _overlap_area(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var pieces := Geometry2D.intersect_polygons(a, b)
	var total := 0.0
	for piece in pieces:
		total += absf(Geom2D.signed_area(piece))
	return total


# --- hover ------------------------------------------------------------------


func _update_hover(point: Vector2) -> void:
	var hover := _idle_hover()
	var vertex := _nearest_zone_vertex(point)
	var under := _zone_under(point)
	if not vertex.is_empty():
		hover = _hover_row(
			"zone_vertex_%d" % int(vertex.get("index", 0)), &"zone_vertex", &"drag_vertex",
			"Drag to reshape the zone"
		)
	elif not under.is_empty():
		hover = _hover_row(
			"zone_%s" % str(under.get("key", &"")), &"zone", &"select_zone",
			"%s zone · drag a vertex to reshape it" % CustomZonePlan.category_name(int(under.get("category", 0)))
		)
	elif Geom2D.point_in_polygon(point, _boundary()):
		hover = _hover_row("zone_new", &"zone", &"draw", "Click to start a new zone")
	else:
		hover = _hover_row("", &"", &"draw", "Click inside the community area to draw a zone")
	hover["pointer"] = point
	if not _last_reason.is_empty():
		hover["cursor_hint"] = _last_reason
	_hover = hover


func get_hover() -> Dictionary:
	if controller.is_drawing():
		return controller.hover
	return _hover


func _hover_row(key: String, kind: StringName, handle: StringName, hint: String) -> Dictionary:
	return {
		"key": StringName(key),
		"kind": kind,
		"handle": handle,
		"cursor_hint": hint,
		"guides": [],
	}


func _idle_hover() -> Dictionary:
	return {
		"key": &"",
		"kind": &"",
		"handle": &"draw",
		"cursor_hint": "Click inside the area to start a zone",
		"guides": [],
	}


# --- options ----------------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	var option := ToolOption.new()
	option.id = &"zone_category"
	option.label = "Zone"
	option.kind = ToolOption.Kind.SELECT
	option.value = CATEGORY_NAMES[clampi(_category, 0, CATEGORY_NAMES.size() - 1)]
	option.options = PackedStringArray(
		["Residential", "Commercial", "Park", "Civic"]
	)
	return [option]


func get_option_value(id: StringName) -> Variant:
	if id == &"zone_category":
		return CATEGORY_NAMES[clampi(_category, 0, CATEGORY_NAMES.size() - 1)]
	return null


## The zone the user last clicked or drew, as a plain row (empty when none).
func get_selected_zone() -> Dictionary:
	return _zone_by_key(_edit_key)


## The HUD's `zone_<category>_<param>` id: with a zone of that category selected it
## commits the new value as one `set_zone` record (one undo); otherwise the value
## becomes the default for the next zone of that category.
func set_zone_param(category: int, param: StringName, value: Variant) -> bool:
	var index := clampi(category, 0, CustomZonePlan.Category.size() - 1)
	var zone := _zone_by_key(_edit_key) if _edit_key != &"" else {}
	if zone.is_empty() or int(zone.get("category", -1)) != index:
		if not _param_defaults.has(index):
			_param_defaults[index] = {}
		(_param_defaults[index] as Dictionary)[param] = value
		return true
	var params: Dictionary = {} if not (zone.get("params", {}) is Dictionary) else (zone["params"] as Dictionary).duplicate(true)
	params[String(param)] = value
	var record := {
		"kind": &"set_zone",
		"key": _edit_key,
		"category": index,
		"edges": PolygonDrawController.rows(_zone_edges(zone)),
		"params": params,
	}
	return _commit(record, "Set zone parameter")


func get_context_actions(key: StringName) -> Array[Dictionary]:
	var target := key if key != &"" else _edit_key
	if _zone_by_key(target).is_empty():
		return []
	return [{"id": &"delete", "label": "Remove zone"}]


func handle_context_action(action: StringName, key: StringName) -> bool:
	if action != &"delete":
		return false
	var target := key if key != &"" else _edit_key
	if target == &"":
		_last_reason = "Select a zone to delete."
		return false
	var ok := _commit({"kind": &"remove_zone", "key": target}, "Remove zone")
	if ok and _edit_key == target:
		_edit_key = &""
	return ok


func set_option(id: StringName, value: Variant) -> void:
	if id != &"zone_category":
		return
	if value is int:
		_category = clampi(int(value), 0, CustomZonePlan.Category.size() - 1)
		return
	var name := String(value).to_lower()
	var index := CATEGORY_NAMES.find(name)
	if index >= 0:
		_category = index


# --- helpers ----------------------------------------------------------------


func _next_zone_key() -> StringName:
	var used: Dictionary = {}
	for raw in _zones():
		if raw is Dictionary:
			used[StringName(str((raw as Dictionary).get("key", &"")))] = true
	var index := 1
	while used.has(StringName("zone_%d" % index)):
		index += 1
	return StringName("zone_%d" % index)


static func _default_params(category: int) -> Dictionary:
	return CustomZonePlan.default_params(category)


## The category's defaults with any values the HUD set before the first zone existed.
func _params_for(category: int) -> Dictionary:
	var out := _default_params(category)
	var overrides: Variant = _param_defaults.get(category, {})
	if overrides is Dictionary:
		for key in (overrides as Dictionary).keys():
			out[key] = (overrides as Dictionary)[key]
	return out


func _snap_point(point: Vector2) -> Vector2:
	var snapped := BoundarySnap.snap_point(point, _snap_context())
	return snapped.get("point", point)


func _draw_context() -> Dictionary:
	var context := _snap_context()
	context["bounds_polygon"] = _boundary()
	return context


func _snap_context() -> Dictionary:
	return {
		"vertices": [],
		"edges": [],
		"road_edges": [],
		"grid_step": GridManager.snap_increment if GridManager.grid_enabled else 0.0,
		"disabled": false,
	}


func _boundary() -> PackedVector2Array:
	var edges := _edges()
	if edges.size() < 3:
		return PackedVector2Array()
	return ArcEdgeMath.boundary_polygon(edges)


func _zone_edges(zone: Dictionary) -> Array:
	var rows: Variant = zone.get("edges", [])
	return rows if rows is Array else []


func _zone_by_key(key: StringName) -> Dictionary:
	for raw in _zones():
		if raw is Dictionary and StringName(str((raw as Dictionary).get("key", &""))) == key:
			return raw as Dictionary
	return {}


func _zone_under(point: Vector2) -> Dictionary:
	for raw in _zones():
		if not (raw is Dictionary):
			continue
		var zone: Dictionary = raw
		var polygon := ArcEdgeMath.boundary_polygon(_zone_edges(zone))
		if polygon.size() >= 3 and Geom2D.point_in_polygon(point, polygon):
			return zone
	return {}


func _nearest_zone_vertex(point: Vector2) -> Dictionary:
	var best := _vertex_pick(point)
	var out: Dictionary = {}
	var zones := _zones()
	var keys: Array = []
	if _edit_key != &"":
		keys.append(_edit_key)
	else:
		for raw in zones:
			if raw is Dictionary:
				keys.append(StringName(str((raw as Dictionary).get("key", &""))))
	for raw in zones:
		if not (raw is Dictionary):
			continue
		var zone: Dictionary = raw
		var key := StringName(str(zone.get("key", &"")))
		if not keys.has(key):
			continue
		var edges := _zone_edges(zone)
		for index in edges.size():
			var edge: Dictionary = edges[index]
			var candidate: Vector2 = edge.get("start", Vector2.ZERO)
			var distance := candidate.distance_to(point)
			if distance <= best:
				best = distance
				out = {"key": key, "index": index, "point": candidate}
	return out


func _plan_snapshot() -> Dictionary:
	if ctx == null or not ctx.has_method("get_plan_snapshot"):
		return {}
	var value: Variant = ctx.get_plan_snapshot()
	return value if value is Dictionary else {}


func _edges() -> Array:
	var rows: Variant = _plan_snapshot().get("edges", [])
	return rows if rows is Array else []


func _zones() -> Array:
	var rows: Variant = _plan_snapshot().get("zones", [])
	return rows if rows is Array else []
