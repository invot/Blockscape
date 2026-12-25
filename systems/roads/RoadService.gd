extends Node
## Road graph facade — real delegation (P1.2). The graph itself lives in the RoadRoot
## scene; with no root in the tree every query answers the Wave 0 defaults, so
## ParcelManager, the minimap and the HUD keep working with zero roads
## (contract §5, skills/01 §1).
##
## Types are tightened from the stub's Array / Resource to Array[RoadSegment] /
## RoadSegment with no call-site change (CR-002). Save hooks delegate to the network
## so P2.2 does not have to special-case a road graph (§5b).
##
## BC5.2 adds the append-only curb planning adapter approved by CR-057. Curb plans
## are road-owned metadata: they never change a node, a segment, a profile, a lane
## count or the network revision. They are saved beside the graph and restored
## exactly, so a Building transaction can stage, apply and reverse a driveway
## alongside a lot edit.

signal curb_plans_changed()
signal curb_mesh_dirty(segment_id: StringName)

const SAVE_KEY := &"roads"
const CURB_STATE_KEY := "curbs"
const CURB_PLANS_KEY := "plans"
const CURB_SAVE_VERSION := 1

var _network: RoadNetwork = null
var _curb_plans: Dictionary = {} ## StringName -> normalized plan Dictionary
var _curb_revision: int = 0


func _ready() -> void:
	SaveService.register_provider(SAVE_KEY, self)
	if not EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.connect(_on_terrain_edited)
	if not EventBus.road_network_changed.is_connected(_on_road_network_changed):
		EventBus.road_network_changed.connect(_on_road_network_changed)


func _exit_tree() -> void:
	if EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.disconnect(_on_terrain_edited)
	if EventBus.road_network_changed.is_connected(_on_road_network_changed):
		EventBus.road_network_changed.disconnect(_on_road_network_changed)
	SaveService.unregister_provider(SAVE_KEY)


## Called by RoadRoot in _ready() and cleared in its _exit_tree(). A new network is a
## new district: curb plans belong to the old graph and cannot survive it.
func set_network(network: RoadNetwork) -> void:
	if _network == network:
		return
	_network = network
	if not _curb_plans.is_empty():
		_curb_plans.clear()
		_curb_revision += 1
		curb_plans_changed.emit()


func get_network() -> RoadNetwork:
	# Not `_network != null`: a freed object compares equal to null, yet is not null.
	if not is_instance_valid(_network):
		_network = null
	return _network


func is_ready() -> bool:
	return get_network() != null


func get_segments() -> Array[RoadSegment]:
	var network := get_network()
	if network == null:
		return []
	return network.get_segments()


func get_nodes() -> Array[RoadNode]:
	var network := get_network()
	if network == null:
		return []
	return network.get_nodes()


func get_segment(segment_id: StringName) -> RoadSegment:
	var network := get_network()
	if network == null:
		return null
	return network.get_segment(segment_id)


## [{"segment_id": StringName, "a": Vector2, "b": Vector2, "side": int,
##   "half_width": float, "sidewalk_width": float}]
func query_edges_in_rect(rect: Rect2) -> Array[Dictionary]:
	var network := get_network()
	if network == null:
		return []
	return network.query_edges_in_rect(rect)


## {"segment_id": StringName, "distance": float, "point": Vector2, "tangent": Vector2}
func nearest_segment(world_xz: Vector2, max_distance: float = 60.0) -> Dictionary:
	var network := get_network()
	if network == null:
		return {}
	return network.nearest_segment(world_xz, max_distance)


## The Landscape > Roads picker rows (RoadProfileLibrary.picker_variants()). The HUD
## reads them through WorldRead; it never imports the library.
func get_picker_variants() -> Array[Dictionary]:
	return RoadProfileLibrary.picker_variants()


func get_revision() -> int:
	var network := get_network()
	if network == null:
		return 0
	return network.get_revision()


# --- curb planning adapter (CR-057, append-only) ------------------------------

## Prepare one driveway curb connection. Pure: no graph, save or treasury write.
## This is the concrete CR-057 signature; the request and result shapes are in
## DrivewayCurbPlan.prepare() and the BC5.2 report.
##
## Request keys: point (Vector2), approach (Vector2), width_m (float), segment_id
## (StringName), side (int), s_m (float), driveway (PackedVector2Array),
## curb_plan_id (StringName), expected_revision (int), ground (Callable, mesh only).
## Result keys: ok, code, reason, plan, apron, mesh, geometry_key, revision.
func prepare_driveway_connection(request: Dictionary) -> Dictionary:
	var prepared := DrivewayCurbPlan.prepare(get_network(), request, get_curb_plans())
	if bool(prepared.get("ok", false)):
		prepared["curb_revision"] = _curb_revision
	return prepared


## Apply a prepared plan after re-checking it against the live graph. A refusal
## writes nothing and leaves every active curb untouched. Re-applying the same id
## is idempotent (the redo path); it still revalidates.
func apply_curb_plan(plan: Dictionary) -> Dictionary:
	var checked := DrivewayCurbPlan.validate(get_network(), plan, get_curb_plans())
	if not bool(checked.get("ok", false)):
		return checked
	var normalized: Dictionary = checked["plan"]
	var plan_id := StringName(str(normalized["id"]))
	_curb_plans[plan_id] = normalized.duplicate(true)
	_curb_revision += 1
	curb_plans_changed.emit()
	curb_mesh_dirty.emit(StringName(str(normalized["segment_id"])))
	return {
		"ok": true,
		"code": DrivewayCurbPlan.CODE_OK,
		"reason": "",
		"plan": _curb_plans[plan_id].duplicate(true),
		"curb_revision": _curb_revision,
	}


func remove_curb_plan(plan_id: StringName) -> bool:
	if not _curb_plans.has(plan_id):
		return false
	var segment_id := StringName(str((_curb_plans[plan_id] as Dictionary).get("segment_id", "")))
	_curb_plans.erase(plan_id)
	_curb_revision += 1
	curb_plans_changed.emit()
	curb_mesh_dirty.emit(segment_id)
	return true


func has_curb_plan(plan_id: StringName) -> bool:
	return _curb_plans.has(plan_id)


func get_curb_plan(plan_id: StringName) -> Dictionary:
	var plan: Variant = _curb_plans.get(plan_id)
	if not (plan is Dictionary):
		return {}
	return (plan as Dictionary).duplicate(true)


## Insertion order is not a contract: the rows are sorted by id so a save and a
## test compare deterministically.
func get_curb_plans() -> Array[Dictionary]:
	var ids: Array = _curb_plans.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	var out: Array[Dictionary] = []
	for raw_id in ids:
		out.append((_curb_plans[raw_id] as Dictionary).duplicate(true))
	return out


func get_curb_plan_count() -> int:
	return _curb_plans.size()


func get_curb_revision() -> int:
	return _curb_revision


func clear_curb_plans() -> void:
	if _curb_plans.is_empty():
		return
	var affected: Dictionary = {}
	for plan in _curb_plans.values():
		var segment_id := StringName(str((plan as Dictionary).get("segment_id", "")))
		if not segment_id.is_empty():
			affected[segment_id] = true
	_curb_plans.clear()
	_curb_revision += 1
	curb_plans_changed.emit()
	for raw_id in affected.keys():
		curb_mesh_dirty.emit(StringName(str(raw_id)))


## Rows for RoadMeshBuilder.build_with_curb_cuts() on one segment.
func get_curb_cuts_for_segment(segment_id: StringName) -> Array[Dictionary]:
	return DrivewayCurbPlan.cuts_for_plans(get_curb_plans(), segment_id)


## Serializable, primitive-only snapshot. The exact earlier curb is this value.
func capture_curb_state() -> Dictionary:
	return {
		"version": CURB_SAVE_VERSION,
		"plans": get_curb_plans(),
	}


## Replace every active plan with the snapshot, exactly. This is the undo/restore
## path; unknown or malformed rows are skipped rather than failing the caller.
## Both signals fire: an undo can remove a cut (dirty) as well as change plans.
func restore_curb_state(state: Dictionary) -> Error:
	var affected: Dictionary = {}
	for plan in _curb_plans.values():
		var old_segment := StringName(str((plan as Dictionary).get("segment_id", "")))
		if not old_segment.is_empty():
			affected[old_segment] = true
	_curb_plans.clear()
	var rows: Variant = state.get(CURB_PLANS_KEY, [])
	if rows is Array:
		for raw in rows:
			var plan := DrivewayCurbPlan.from_dict(raw)
			if plan.is_empty():
				continue
			var plan_id := StringName(str(plan["id"]))
			_curb_plans[plan_id] = plan
			Ids.observe(plan_id)
			var segment_id := StringName(str(plan.get("segment_id", "")))
			if not segment_id.is_empty():
				affected[segment_id] = true
	_curb_revision += 1
	curb_plans_changed.emit()
	for raw_id in affected.keys():
		curb_mesh_dirty.emit(StringName(str(raw_id)))
	return OK


## Render one segment with its active curb cuts and aprons. RoadRoot keeps its own
## material assignment; this returns the same three road surface names plus a
## "sidewalk" surface for each apron, so an existing renderer can adopt it with a
## one-line switch after the wave gate.
func build_segment_mesh(
	segment_id: StringName,
	trim_start: float = 0.0,
	trim_end: float = 0.0,
	ground: Callable = Callable(),
	start_raise: float = 0.0,
	end_raise: float = 0.0
) -> ArrayMesh:
	var segment := get_segment(segment_id)
	if segment == null:
		return ArrayMesh.new()
	var cuts := get_curb_cuts_for_segment(segment_id)
	var mesh := RoadMeshBuilder.build_street(
		get_network(), segment, cuts, trim_start, trim_end, ground, start_raise, end_raise
	)
	for plan in get_curb_plans():
		if StringName(str(plan.get("segment_id", ""))) != segment_id:
			continue
		var apron := RoadMeshBuilder.SlabJoin.on_street(DrivewayCurbPlan.build_apron_mesh(segment, plan), mesh, plan)
		_append_mesh(mesh, apron)
	return mesh


static func _append_mesh(target: ArrayMesh, extra: ArrayMesh) -> void:
	if target == null or extra == null:
		return
	for index in extra.get_surface_count():
		var arrays := extra.surface_get_arrays(index)
		target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		target.surface_set_name(target.get_surface_count() - 1, extra.surface_get_name(index))


# --- persistence (contract §5b) --------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	var network := get_network()
	if network == null:
		return {}
	var state := network.save_state()
	if not _curb_plans.is_empty():
		state[CURB_STATE_KEY] = capture_curb_state()
	return state


func load_state(state: Dictionary) -> Error:
	var network := get_network()
	if network == null:
		return ERR_UNAVAILABLE
	var error := network.load_state(state)
	var curb_value: Variant = state.get(CURB_STATE_KEY, {})
	if curb_value is Dictionary and not (curb_value as Dictionary).is_empty():
		restore_curb_state(curb_value)
		# A save can contain a plan whose road was removed by an older build.
		# Drop only those rows; every valid connection survives exactly.
		_prune_invalid_curbs()
	elif not _curb_plans.is_empty():
		clear_curb_plans()
	return error


# --- change reactions -------------------------------------------------------

## A road edit can remove or reshape a segment under an active cut. Drop only the
## plans whose own segment changed; a new road elsewhere leaves them alone.
func _on_road_network_changed() -> void:
	_prune_invalid_curbs()


func _prune_invalid_curbs() -> void:
	if _curb_plans.is_empty():
		return
	var stale: Array[StringName] = []
	for raw_id in _curb_plans.keys():
		var plan: Dictionary = _curb_plans[raw_id]
		var segment := get_segment(StringName(str(plan.get("segment_id", ""))))
		if segment == null or DrivewayCurbPlan.road_key(segment) != str(plan.get("road_key", "")):
			stale.append(raw_id)
	if stale.is_empty():
		return
	for raw_id in stale:
		var segment_id := StringName(str((_curb_plans[raw_id] as Dictionary).get("segment_id", "")))
		_curb_plans.erase(raw_id)
		curb_mesh_dirty.emit(segment_id)
	_curb_revision += 1
	curb_plans_changed.emit()


## Re-grading moves the road surface the apron joins, so every plan whose bounds
## the edit touches gets a new mesh revision. RoadRoot already rebuilds the road
## itself on terrain_edited; this signal is for the curb overlay and its owner.
func _on_terrain_edited(rect: Rect2) -> void:
	if _curb_plans.is_empty() or not rect.has_area():
		return
	var touched: Array[StringName] = []
	for raw_id in _curb_plans.keys():
		var plan: Dictionary = _curb_plans[raw_id]
		var bounds := DrivewayCurbPlan.plan_bounds(plan)
		if bounds.has_area() and rect.intersects(bounds.grow(2.0)):
			touched.append(StringName(str(plan.get("segment_id", ""))))
	if touched.is_empty():
		return
	_curb_revision += 1
	curb_plans_changed.emit()
	for segment_id in touched:
		curb_mesh_dirty.emit(segment_id)
