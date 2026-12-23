class_name DemolishTool
extends ToolBase
## The Bulldoze tool (skills/11 §9, `&"demolish"`). It picks what is under the cursor.
## Props are lane I's own, so the tool removes them itself and groups a whole gesture
## into one command. A road, building or lot is asked for through
## EventBus.action_requested(&"demolish", target): the lane that owns it answers with
## its own undoable command (RemoveRoadCommand, DemolishBuildingCommand,
## ZoneCommand.erase), so lane I imports no other lane's script.
##
## Two gestures, one option:
##   Drag     — press removes, dragging keeps removing whatever the cursor crosses.
##   Marquee  — press, drag a rectangle, release: everything whose centre is inside
##              the marquee is asked for at once.
##
## It picks what is seen: the wall of a house or a fence as well as the ground. The option
## `what` limits it to one kind of thing, and everything else is looked through (BM6.3).
## A fence loses the one section, or the gate, under the pointer.
##
## The refund preview is exact where the owning lane publishes a price (nothing for a
## road, building or prop: demolition is free) and degraded for a lot, whose fee table
## belongs to lane Z (CR-021). The row says so instead of inventing a number.
##
## Undo granularity: one gesture is one undo entry (CR-024, option a). The tool opens
## a `CommandStack` group on press (and around a marquee) and closes it on release, so
## the prop it removes itself and every owner command committed while answering
## `action_requested(&"demolish", target)` land in the same group. One Ctrl+Z reverses
## the whole drag or marquee, roads, buildings and lots included.

enum Mode { DRAG, MARQUEE }

const TOOL_ID := &"demolish"
const DEMOLISH_ACTION := &"demolish"
const MODE_OPTIONS := ["Drag", "Marquee"]
const ROAD_PICK_RADIUS_M := 40.0
const ROAD_HIGHLIGHT_STEP_M := 2.0
const MAX_MARQUEE_TARGETS := 64
## What the tool may remove: everything, or one kind of thing and nothing beside it.
const WHATS: Array[StringName] = [&"all", &"plants", &"props", &"fences", &"paths", &"roads", &"buildings", &"lots"]
const WHAT_LABELS: Array[String] = ["Everything", "Plants", "Props", "Fences", "Paths", "Roads", "Buildings", "Lots"]
## After a removal the pointer has to travel this far before a drag takes what stood behind.
const DRAG_REST_PX := 12.0
## A quick drag is looked at every so many pixels, and closer where they span many metres.
const SWEEP_PX := 5.0
const SWEEP_M := 0.6
const MAX_SWEEP := 300
## The undo entry one Bulldoze gesture leaves on the stack.
const GROUP_LABEL := &"bulldoze"

## Optional, for tests: (xz: Vector2) -> Object. Defaults to the live services.
var picker: Callable = Callable()
## (xz: Vector2) -> PropHandle, injected by InteractionRoot.
var prop_picker: Callable = Callable()
## (polygon: PackedVector2Array) -> Array, injected by InteractionRoot.
var prop_collector: Callable = Callable()
## The one shared preview, injected by InteractionRoot. A null ghost still demolishes.
var ghost: GhostPreview = null
## The field that owns props, injected by InteractionRoot. Null means a prop is
## demolished through the bus instead (the inspector's Delete path).
var prop_field: PropField = null

var mode: int = Mode.DRAG
var what: StringName = &"all"

var _hovered: Object = null
var _dragging := false
var _marquee := PackedVector2Array()
## The gesture's composite command, created on its first prop removal when no group
## is open (a direct `demolish()` call or a test).
var _gesture: DemolishGestureCommand = null
## True while this tool owns the open CommandStack group.
var _group_open := false
var _last_clipped := 0
## One notice per gesture (F10): candidates name the single item removed, the group's
## commit count says how many. A direct demolish() with no group tracks its own commit.
var _gesture_candidates: Array[Dictionary] = []
var _expect_group_notice := false
var _refused: Object = null
var _direct_pending := false
var _direct_info: Dictionary = {}
var _last_fence: StringName = &""
var _last_removed := Vector2.INF ## screen place of the last removal of this drag
var _swept := Vector2.INF ## screen place up to which this drag has looked
var _swept_view := Transform3D() ## the camera then
var _swept_ground := Vector3.INF


func _init(p_ghost: GhostPreview = null) -> void:
	tool_id = TOOL_ID
	display_name = "Bulldoze"
	icon_name = &"ti-bulldozer"
	ghost = p_ghost


func _ready() -> void:
	if not EventBus.command_committed.is_connected(_on_command_committed):
		EventBus.command_committed.connect(_on_command_committed)


func _exit_tree() -> void:
	if EventBus.command_committed.is_connected(_on_command_committed):
		EventBus.command_committed.disconnect(_on_command_committed)


# --- ToolBase ---------------------------------------------------------------

func activate() -> void:
	_close_gesture_group()
	_dragging = false
	_marquee = PackedVector2Array()
	_gesture = null
	_set_hovered(null)


func deactivate() -> void:
	what = &"all"
	_close_gesture_group()
	_dragging = false
	_marquee = PackedVector2Array()
	_gesture = null
	_set_hovered(null)


func cancel() -> void:
	# Things a cancelled drag already removed stay removed, as one undo entry. A held
	# gesture that is cancelled goes through roll_back_gesture() first.
	_close_gesture_group()
	_dragging = false
	_marquee = PackedVector2Array()
	_gesture = null
	_set_hovered(null)


func is_armed() -> bool:
	return _dragging


## Only Marquee mode has a rectangle to draw; a Drag-mode stroke is a line.
func wants_marquee_rect() -> bool:
	return mode == Mode.MARQUEE


func get_hovered() -> Object:
	return _hovered


func get_option_specs() -> Array[ToolOption]:
	var specs: Array[ToolOption] = []
	var option := ToolOption.new()
	option.id = &"gesture"
	option.label = "Gesture"
	option.kind = ToolOption.Kind.SELECT
	option.value = mode
	option.options = PackedStringArray(MODE_OPTIONS)
	option.live_preview = true
	specs.append(option)
	var scope := ToolOption.new()
	scope.id = &"what"
	scope.label = "Remove"
	scope.kind = ToolOption.Kind.SELECT
	scope.value = WHATS.find(what)
	scope.options = PackedStringArray(WHAT_LABELS)
	specs.append(scope)
	return specs


func set_option(id: StringName, value: Variant) -> void:
	if id == &"what":
		var next: StringName = WHATS[clampi(int(value), 0, WHATS.size() - 1)] if value is int or value is float \
			else StringName(str(value))
		if WHATS.has(next) and next != what:
			what = next
			cancel()
		return
	if id != &"gesture":
		return
	if value is int or value is float:
		mode = clampi(int(value), 0, MODE_OPTIONS.size() - 1)
	else:
		var index := MODE_OPTIONS.find(String(value))
		if index >= 0:
			mode = index
	cancel()


func get_cost_preview() -> Dictionary:
	if _hovered == null:
		return {
			"items": [{"label": "Nothing to remove here" if what == &"all" else "No %s here" % WHAT_LABELS[WHATS.find(what)].to_lower(), "cents": 0}],
			"total_cents": 0,
			"affordable": true,
		}
	if _hovered is ZoneParcel:
		var parcel := _hovered as ZoneParcel
		return {
			"items": [
				{"label": "Erase %s · %.0f m²" % [parcel.get_inspect_title(), parcel.get_area()], "cents": 0},
				{"label": "Lot fee refunded by the lot tool", "cents": 0},
			],
			"total_cents": 0,
			"affordable": true,
		}
	return {
		"items": [{"label": "Bulldoze %s" % _title_of(_hovered), "cents": 0}],
		"total_cents": 0,
		"affordable": true,
	}


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventMouseMotion and _dragging and mode == Mode.DRAG:
		_sweep(ground_hit)
	else:
		break_sweep()
	var target := _pick_from(ground_hit)
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			_close_gesture_group()
			_open_gesture_group()
			_dragging = true
			_marquee = PackedVector2Array()
			_gesture = null
			_refused = null
			_last_removed = Vector2.INF
			_last_fence = &""
			_set_hovered(target)
			if mode == Mode.DRAG and target != null:
				_demolish_under_drag(target)
				_last_removed = button.position if ground_hit.has("screen") else Vector2.INF
				_set_hovered(_repick(ground_hit))
			_note_sweep(ground_hit)
			return true
		if mode == Mode.MARQUEE and _marquee.size() >= 3:
			demolish_in_polygon(_marquee)
		_close_gesture_group()
		_dragging = false
		_marquee = PackedVector2Array()
		_gesture = null
		_set_hovered(_repick(ground_hit))
		return true
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _dragging and mode == Mode.DRAG and _drag_over(target, motion.position, ground_hit):
			target = _repick(ground_hit)
		_set_hovered(target)
		return _dragging
	return false


## The drag is over `target`: remove it, unless it stood behind what was just removed.
func _drag_over(target: Object, screen: Vector2, ground_hit: Dictionary) -> bool:
	if target == null or target == _refused:
		return false
	var rested := not _last_removed.is_finite() or screen.distance_to(_last_removed) >= DRAG_REST_PX
	# The next section of the same fence stands beside the last one, not behind it.
	if target is FenceHandle and (target as FenceHandle).fence_id == _last_fence:
		rested = true
	if not rested:
		return false
	_demolish_under_drag(target)
	_last_removed = screen if ground_hit.has("screen") else Vector2.INF
	return true


## A quick pointer jumps between two events: remove what lies on the way there too, as a
## slow drag would. Nothing is swept when the camera moved meanwhile, for then the pointer
## never passed over what lies between.
func _sweep(ground_hit: Dictionary) -> void:
	var from := _swept
	var view := _swept_view
	var ground := _swept_ground
	_note_sweep(ground_hit)
	if picker.is_valid() or not from.is_finite() or not _swept.is_finite() or view != _swept_view:
		return
	var metres := ground.distance_to(_swept_ground) if ground.is_finite() and _swept_ground.is_finite() else 0.0
	var steps := mini(ceili(maxf(from.distance_to(_swept) / SWEEP_PX, metres / SWEEP_M)), MAX_SWEEP)
	var camera := get_viewport().get_camera_3d()
	for i in range(1, steps):
		var screen := from.lerp(_swept, float(i) / steps)
		var hit := TerrainService.raycast_ground(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
		hit["screen"] = screen
		_drag_over(_pick_from(hit), screen, hit)
		if not _dragging:
			return # a listener ended the gesture


func _note_sweep(ground_hit: Dictionary) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or not ground_hit.get("screen") is Vector2:
		break_sweep()
		return
	_swept = ground_hit["screen"]
	_swept_view = camera.global_transform
	_swept_ground = ground_hit["position"] if bool(ground_hit.get("hit", false)) else Vector3.INF


## The pointer went over a panel, or the drag ended: the next event starts afresh.
func break_sweep() -> void:
	_swept = Vector2.INF


## The controller draws the marquee and hands the polygon here before the release, so
## the tool can clear an area with one gesture on the owning lanes.
func set_marquee_polygon(polygon: PackedVector2Array) -> void:
	if mode != Mode.MARQUEE:
		return
	_marquee = polygon.duplicate()
	_draw_highlight()


# --- picking ----------------------------------------------------------------

## Whether the chosen kind includes `target`.
func allows(target: Object) -> bool:
	if target == null or what == &"all":
		return target != null
	if target is PropHandle:
		var plant: bool = PropCatalog.find((target as PropHandle).entry_id).get("kind", &"") == &"tree"
		return what == (&"plants" if plant else &"props")
	if target is FenceHandle:
		return what == &"fences"
	if target is RoadSegment:
		var profile := (target as RoadSegment).profile
		return what == (&"paths" if profile != null and profile.is_path() else &"roads")
	return what == &"buildings" and target is BuildingInstance or what == &"lots" and target is ZoneParcel


## What stands under the pointer: a wall, a fence or a plant hides the ground behind it.
## Kinds that are not chosen are looked through. null when only the ground is left.
func _pick_standing(ground_hit: Dictionary) -> Object:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or not ground_hit.get("screen") is Vector2:
		return null
	var screen: Vector2 = ground_hit["screen"]
	var origin := camera.project_ray_origin(screen)
	var way := camera.project_ray_normal(screen)
	var on_ground := bool(ground_hit.get("hit", false))
	var ground: Vector3 = ground_hit.get("position", Vector3.ZERO)
	var limit := origin.distance_to(ground) if on_ground else INF
	var best: Object = null
	if what in [&"all", &"buildings"]:
		var seen := DistrictPick.building(origin, way, ground.y if on_ground else 0.0, limit)
		if not seen.is_empty():
			best = seen["target"]
			limit = seen["distance"]
	var fences := _fences()
	if fences != null and what in [&"all", &"fences"]:
		var seen := fences.pick_ray(origin, way, limit + (0.5 if best == null else 0.0))
		if not seen.is_empty():
			best = seen["target"]
			limit = seen["distance"]
	if on_ground and what in [&"all", &"plants", &"props"]:
		var prop := DistrictPick.prop(camera, screen, ground, prop_field)
		if allows(prop) and (best == null or origin.distance_to(prop.position) < limit):
			best = prop
	return best


func _fences() -> FenceField:
	return ServiceLocator.get_service(&"fences") as FenceField


## The thing a click at `xz` would remove: a building, else a prop, else a fence, else a
## road, else a lot, else null.
func pick(xz: Vector2) -> Object:
	if picker.is_valid():
		var found: Object = picker.call(xz)
		return found if allows(found) else null
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if what in [&"all", &"buildings"] and buildings != null and buildings.has_method(&"query_at"):
		var building: Object = buildings.call(&"query_at", xz)
		if building != null:
			return building
	if prop_picker.is_valid():
		var prop: Variant = prop_picker.call(xz)
		if prop is PropHandle and allows(prop):
			return prop as PropHandle
	if what in [&"all", &"fences"] and _fences() != null:
		var fence := _fences().query_at(xz)
		if fence != null and FenceField.form_of(fence.get_link()) != &"gap":
			return fence
	var road := _road_at(xz) if what in [&"all", &"roads", &"paths"] else null
	if road != null:
		return road
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if what in [&"all", &"lots"] and parcels != null and parcels.has_method(&"parcel_at"):
		var parcel: Object = parcels.call(&"parcel_at", xz)
		if parcel != null:
			return parcel
	return null


## Remember a target its owner kept, so the drag does not ask again on every motion
## event and stack up the same refusal.
func _demolish_under_drag(target: Object) -> void:
	_last_fence = (target as FenceHandle).fence_id if target is FenceHandle else &""
	demolish(target)
	var owner := _owner_service_for(target)
	_refused = target if owner != null and _target_is_live(owner, target) else null


## Ask for `target` to be removed. Returns false for null. A prop is lane I's own, so
## it is removed here (and grouped per gesture); everything else goes through the bus
## to the lane that owns it.
func demolish(target: Object) -> bool:
	if target == null:
		return false
	var info := {"title": _title_of(target), "focus": _focus_of(target)}
	var in_group := CommandStack.is_group_open()
	if target is FenceHandle:
		var command := _fences().erase_span(target as FenceHandle) if _fences() != null else null
		if command == null:
			return false
		_direct_pending = not in_group
		_direct_info = info
		var removed := CommandStack.commit(command)
		_direct_pending = false
		if removed and in_group:
			_gesture_candidates.append(info)
		return removed
	if target is PropHandle and prop_field != null and is_instance_valid(prop_field):
		if in_group:
			var removed := _demolish_prop(target as PropHandle)
			if removed:
				_gesture_candidates.append(info)
			return removed
		_direct_pending = true
		_direct_info = info
		var direct_removed := _demolish_prop(target as PropHandle)
		_direct_pending = false
		return direct_removed
	if in_group:
		# A target is named and focused in the notice only when the owner really removed
		# it during the synchronous request. With no live owner service (a fixture), the
		# old unconditional record stays so bare targets still group normally.
		var owner := _owner_service_for(target)
		if owner == null:
			_gesture_candidates.append(info)
			EventBus.action_requested.emit(DEMOLISH_ACTION, target)
			return true
		var was_live := _target_is_live(owner, target)
		EventBus.action_requested.emit(DEMOLISH_ACTION, target)
		if was_live and not _target_is_live(owner, target):
			_gesture_candidates.append(info)
		return true
	_direct_pending = true
	_direct_info = info
	EventBus.action_requested.emit(DEMOLISH_ACTION, target)
	_direct_pending = false
	return true


## One demolish request per target whose centre is inside `polygon`. Returns how many
## were asked for. The whole marquee is one undo entry: it runs inside one CommandStack
## group, so props, roads, buildings and lots are reverted by one Ctrl+Z. The 64-target
## cap is announced rather than silent, so a clipped marquee cannot look like a clean one.
func demolish_in_polygon(polygon: PackedVector2Array) -> int:
	if polygon.size() < 3:
		return 0
	_open_gesture_group()
	_gesture = null
	_last_clipped = 0
	var targets := targets_in_polygon(polygon)
	if _last_clipped > 0:
		EventBus.toast.emit(1, "Bulldoze stops at %d things; %d more stayed in place." % [
			MAX_MARQUEE_TARGETS, _last_clipped,
		])
	for target in targets:
		demolish(target)
	_close_gesture_group()
	_gesture = null
	return targets.size()


func targets_in_polygon(polygon: PackedVector2Array) -> Array[Object]:
	var out: Array[Object] = []
	if polygon.size() < 3:
		return out
	var seen: Dictionary = {}
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method(&"overlaps_polygon"):
		var hits: Variant = buildings.call(&"overlaps_polygon", polygon)
		if hits is Array:
			for hit in hits as Array:
				if hit is Object and not seen.has(hit) and _centre_in_polygon(hit as Object, polygon):
					seen[hit] = true
					out.append(hit as Object)
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method(&"parcels_intersecting_polygon"):
		var parcel_hits: Variant = parcels.call(&"parcels_intersecting_polygon", polygon)
		if parcel_hits is Array:
			for hit in parcel_hits as Array:
				if hit is Object and not seen.has(hit) and _centre_in_polygon(hit as Object, polygon):
					seen[hit] = true
					out.append(hit as Object)
	if prop_collector.is_valid():
		var props: Variant = prop_collector.call(polygon)
		if props is Array:
			for hit in props as Array:
				if hit is Object and not seen.has(hit):
					seen[hit] = true
					out.append(hit as Object)
	for segment in RoadService.get_segments():
		if segment == null or segment.control_points.is_empty():
			continue
		var middle := segment.sample_point(segment.get_length() * 0.5)
		if Geom2D.point_in_polygon(Vector2(middle.x, middle.z), polygon) and not seen.has(segment):
			seen[segment] = true
			out.append(segment)
	if _fences() != null:
		out.append_array(_fences().handles_in_polygon(polygon))
	out = out.filter(allows)
	_last_clipped = maxi(out.size() - MAX_MARQUEE_TARGETS, 0)
	if _last_clipped > 0:
		out.resize(MAX_MARQUEE_TARGETS)
	return out


# --- internals --------------------------------------------------------------

## skills/11 §5: the service publishes candidates and the tool applies the exact
## test. A marquee that only clips a corner must not bulldoze the whole building, so
## the target's centre decides. An object that publishes no footprint is kept rather
## than silently lost.
func _centre_in_polygon(target: Object, polygon: PackedVector2Array) -> bool:
	var points := PackedVector2Array()
	if target is BuildingInstance:
		points = (target as BuildingInstance).get_footprint_world()
	elif target is ZoneParcel:
		points = (target as ZoneParcel).get_polygon()
	if points.size() < 3:
		return true
	var centre := Vector2.ZERO
	for point in points:
		centre += point
	centre /= float(points.size())
	return Geom2D.point_in_polygon(centre, polygon)


## Inside a gesture group each prop is its own member, so it joins the roads,
## buildings and lots the owners remove. Without a group (a direct `demolish()` call)
## the composite keeps a run of prop removals to one undo entry.
func _demolish_prop(handle: PropHandle) -> bool:
	var command := RemovePropCommand.new(prop_field, handle)
	if CommandStack.is_group_open():
		return CommandStack.commit(command)
	if _gesture != null and is_instance_valid(_gesture):
		return _gesture.append(command)
	var gesture := DemolishGestureCommand.new("Bulldoze")
	if not gesture.append(command):
		return false
	if not CommandStack.commit(gesture):
		return false
	_gesture = gesture
	return true


## Open the one group this gesture needs. A group another owner already opened is
## never nested into (the stack refuses it anyway).
func _open_gesture_group() -> void:
	if _group_open or CommandStack.is_group_open():
		return
	CommandStack.begin_group(GROUP_LABEL)
	_group_open = CommandStack.is_group_open()


## A held gesture is cancelled, never committed (CR-092): put back what the drag has
## removed, with its money, and leave no undo entry. The controller calls it on focus loss,
## a modal, a mode change and Esc, before cancel().
func roll_back_gesture() -> void:
	if _group_open:
		_group_open = false
		_expect_group_notice = false
		AbortGestureCommand.roll_back_group()
	_gesture_candidates.clear()


func _close_gesture_group() -> void:
	if not _group_open:
		_gesture_candidates.clear()
		return
	_group_open = false
	_expect_group_notice = not _gesture_candidates.is_empty()
	# clear() during a gesture drops the group; end_group() then has nothing to close.
	if CommandStack.is_group_open():
		CommandStack.end_group()
	_expect_group_notice = false
	_gesture_candidates.clear()


## Every commit lands here synchronously. A closing gesture group reports its member
## count (one undo entry for the whole drag or marquee); the gesture posts one notice.
func _on_command_committed(cmd: EditorCommand) -> void:
	if _direct_pending:
		_direct_pending = false
		var info := _direct_info
		_direct_info = {}
		_post_removed_notice(_member_count(cmd), [info] if not info.is_empty() else [])
		return
	if not _expect_group_notice:
		return
	_expect_group_notice = false
	var count := _member_count(cmd)
	if count <= 0:
		return
	var candidates: Array = _gesture_candidates.duplicate()
	_gesture_candidates.clear()
	_post_removed_notice(count, candidates)


func _member_count(cmd: EditorCommand) -> int:
	if cmd == null:
		return 0
	var members: Variant = cmd.get(&"commands")
	if members is Array:
		return (members as Array).size()
	return 1


## "Removed <title>." for one item, "Removed N items." for a drag or marquee.
func _post_removed_notice(count: int, candidates: Array) -> void:
	if count <= 0:
		return
	var text := "Removed %d items." % count
	var focus := Vector3.ZERO
	var has_focus := false
	if count == 1:
		var info: Dictionary = {}
		if not candidates.is_empty() and candidates.back() is Dictionary:
			info = candidates.back() as Dictionary
		text = "Removed %s." % str(info.get("title", "it"))
		if info.get("focus") is Vector3:
			focus = info["focus"] as Vector3
			has_focus = true
	else:
		var sum := Vector3.ZERO
		var counted := 0
		for item in candidates:
			if item is Dictionary and item.get("focus") is Vector3:
				sum += item["focus"] as Vector3
				counted += 1
		if counted > 0:
			focus = sum / float(counted)
			has_focus = true
	var notice := {"text": text, "undo": true}
	if has_focus:
		notice["focus"] = focus
	EventBus.notice_posted.emit(notice)


func _pick_from(ground_hit: Dictionary) -> Object:
	var standing := _pick_standing(ground_hit) if not picker.is_valid() else null
	if standing != null:
		return standing
	if not bool(ground_hit.get("hit", false)):
		return null
	var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
	return pick(Vector2(point.x, point.z))


func _repick(ground_hit: Dictionary) -> Object:
	return _pick_from(ground_hit)


## A road counts as hit only inside its full cross-section, sidewalks included.
func _road_at(xz: Vector2) -> RoadSegment:
	if not RoadService.is_ready():
		return null
	if what != &"all":
		return _only_road_at(xz)
	var nearest := RoadService.nearest_segment(xz, ROAD_PICK_RADIUS_M)
	if nearest.is_empty():
		return null
	var segment := RoadService.get_segment(nearest.get("segment_id", &""))
	if segment == null or segment.profile == null:
		return null
	if float(nearest.get("distance", INF)) > segment.profile.get_total_width() * 0.5:
		return null
	return segment


## The nearest segment of the chosen kind, though one of the other kind may lie nearer.
func _only_road_at(xz: Vector2) -> RoadSegment:
	var best: RoadSegment = null
	var gap := INF
	for segment in RoadService.get_segments():
		if segment.profile == null or not allows(segment):
			continue
		var half := segment.profile.get_total_width() * 0.5
		var away := ProtectionMap.edge_distance(segment.get_plan_polyline(), xz, false)
		if away <= half and away < gap:
			gap = away
			best = segment
	return best


func _set_hovered(target: Object) -> void:
	_hovered = target
	_draw_highlight()


func _draw_highlight() -> void:
	if ghost == null or not is_instance_valid(ghost):
		return
	if _marquee.size() >= 3:
		ghost.show_polygon(_marquee, false)
		return
	if _hovered == null:
		ghost.clear()
		return
	var polygon := _polygon_for(_hovered)
	if polygon.size() < 3:
		ghost.clear()
		return
	ghost.show_polygon(polygon, false)


## Plan outline of whatever is about to be removed, for the shared ghost.
func _polygon_for(target: Object) -> PackedVector2Array:
	if target is BuildingInstance:
		return (target as BuildingInstance).get_footprint_world()
	if target is ZoneParcel:
		return (target as ZoneParcel).get_polygon()
	if target is PropHandle:
		var prop := target as PropHandle
		return PropCatalog.footprint_polygon(prop.entry_id, Vector2(prop.position.x, prop.position.z))
	if target is FenceHandle:
		return _fence_polygon(target as FenceHandle)
	if target is RoadSegment:
		return _road_polygon(target as RoadSegment)
	return PackedVector2Array()


## The one section, or the gate, that a click takes.
func _fence_polygon(handle: FenceHandle) -> PackedVector2Array:
	if not handle.is_live():
		return PackedVector2Array()
	var record := handle.field.peek(handle.fence_id)
	var span := FenceField.section_at(record, handle.at_m)
	for hole in FenceField.holes_of(record):
		if hole["id"] == handle.link_id:
			span = Vector2(hole["from_m"], hole["to_m"])
	var a := FenceShape.at(record["points"], span.x)
	var b := FenceShape.at(record["points"], span.y)
	var side := a.direction_to(b).orthogonal() * 0.35
	return PackedVector2Array([a - side, b - side, b + side, a + side])


func _road_polygon(segment: RoadSegment) -> PackedVector2Array:
	if segment == null or segment.profile == null:
		return PackedVector2Array()
	var length := segment.get_length()
	if length <= 0.01:
		return PackedVector2Array()
	var half := segment.profile.get_total_width() * 0.5
	var count := maxi(2, int(ceil(length / ROAD_HIGHLIGHT_STEP_M)) + 1)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in count:
		var distance := length * float(i) / float(count - 1)
		var point := segment.sample_point(distance)
		var side := segment.sample_tangent(distance).cross(Vector3.UP)
		if side.length_squared() <= 0.000001:
			side = Vector3.RIGHT
		side = side.normalized() * half
		left.append(Vector2(point.x - side.x, point.z - side.z))
		right.append(Vector2(point.x + side.x, point.z + side.z))
	var out := PackedVector2Array()
	out.append_array(left)
	for i in range(right.size() - 1, -1, -1):
		out.append(right[i])
	return out


## The service that still holds `target` (duck-typed: lane I imports no other lane's
## script), or null when no such service or lookup is present.
func _owner_service_for(target: Object) -> Object:
	if target is BuildingInstance:
		var buildings: Object = ServiceLocator.get_service(&"buildings")
		if buildings != null and buildings.has_method(&"has"):
			return buildings
		return null
	if target is ZoneParcel:
		var parcels: Object = ServiceLocator.get_service(&"parcels")
		if parcels != null and parcels.has_method(&"get_parcel"):
			return parcels
		return null
	if target is RoadSegment:
		var network: Object = RoadService.get_network()
		if network != null and network.has_method(&"get_segment"):
			return network
		return null
	return null


## True while `service` still holds `target`, with the same membership guard the
## owning lane uses when it answers a demolish request.
func _target_is_live(service: Object, target: Object) -> bool:
	if target is BuildingInstance:
		return bool(service.call(&"has", (target as BuildingInstance).id))
	if target is ZoneParcel:
		return service.call(&"get_parcel", (target as ZoneParcel).id) == target
	if target is RoadSegment:
		return service.call(&"get_segment", (target as RoadSegment).id) == target
	return true


## World point for the notice's "Show me" button.
func _focus_of(target: Object) -> Vector3:
	if target is BuildingInstance:
		return (target as BuildingInstance).transform.origin
	if target is PropHandle:
		return (target as PropHandle).position
	if target is ZoneParcel:
		var centroid := (target as ZoneParcel).get_centroid()
		return Vector3(centroid.x, 0.0, centroid.y)
	if target is RoadSegment:
		var segment := target as RoadSegment
		if segment.get_length() > 0.0:
			return segment.sample_point(segment.get_length() * 0.5)
		return Vector3.ZERO
	if target != null and is_instance_valid(target) and target.has_method("get_world_anchor"):
		var anchor: Variant = target.call("get_world_anchor")
		if anchor is Vector3:
			return anchor as Vector3
	return Vector3.ZERO


## A road has no inspect contract of its own (CR-020), so it is named from its
## profile: "Bulldoze Cobble Lane", not "Bulldoze it".
func _title_of(target: Object) -> String:
	if target is RoadSegment:
		var profile: Variant = (target as RoadSegment).profile
		if profile != null:
			var road_name := str(profile.get("display_name"))
			if not road_name.is_empty():
				return road_name
		return "Road"
	if target is FenceHandle and (target as FenceHandle).link_id < 0:
		return "%s section" % (target as FenceHandle).get_inspect_title()
	if target != null and is_instance_valid(target) and target.has_method("get_inspect_title"):
		return str(target.call("get_inspect_title"))
	return "it"
