class_name CurbSitePlanAdapter
extends RefCounted
## BC5.1 site-plan seam over the BC5.2 (CR-057) curb API.
##
## The composite lot transaction needs one object with four methods:
##   is_stale() -> bool, get_quote() -> Dictionary, apply() -> bool, revert() -> bool
## RoadService offers a different surface (prepare_driveway_connection,
## apply_curb_plan, remove_curb_plan, get_curb_plan). This adapter is the single
## bridge, so a driveway is priced, cut, saved and undone inside the same atomic
## lot edit and the road lane stays independent.
##
## Revert is a delta, never a snapshot: it removes only the plan this adapter
## owns, so another lot's driveway on the same street survives an undo (BC5
## coordinator curb-delta regression). If the plan under our id is not the one we
## cut, revert refuses instead of deleting somebody else's work.
##
## Money is integer cents from SiteCost: one curb transition (CURB_CUT_EACH) plus
## the driveway paving area at PAVING_PER_M2. A curb that already exists (the same
## plan id, or an equal driveway on the same target) is pre-existing work: the
## quote is zero, apply writes nothing and revert leaves it in place.
##
## Request keys: point, approach, width_m, segment_id, side, s_m, driveway,
## curb_plan_id, expected_revision, ground — the DrivewayCurbPlan.prepare() keys.
## Result keys: items [{id, label, cents}], total_cents, revision.

const CODE_NO_SERVICE := &"road_unavailable"
const CODE_NOT_READY := &"curb_unavailable"
const CODE_ID_TAKEN := &"curb_plan_exists"
const CODE_CHANGED := &"curb_plan_changed"

var service: Node = null
var request: Dictionary = {}
var plan: Dictionary = {}
var geometry_key := ""
var paved_m2 := 0.0
var ready := false
var applied := false
## True when the curb we describe was already in the city before this adapter.
## Apply writes nothing and revert leaves it alone.
var was_present := false
var code: StringName = &""
var reason := ""


## Stage one connection. Pure: prepare_driveway_connection() writes nothing.
static func prepare(road_service: Node, p_request: Dictionary) -> CurbSitePlanAdapter:
	var adapter := CurbSitePlanAdapter.new()
	adapter.setup(road_service, p_request)
	return adapter


func setup(road_service: Node, p_request: Dictionary) -> void:
	service = road_service
	request = p_request.duplicate(true)
	plan = {}
	geometry_key = ""
	paved_m2 = 0.0
	ready = false
	applied = false
	was_present = false
	code = &""
	reason = ""
	if service == null or not is_instance_valid(service):
		_fail(CODE_NO_SERVICE, "No road service is available.")
		return
	for method in ["prepare_driveway_connection", "apply_curb_plan", "remove_curb_plan"]:
		if not service.has_method(method):
			_fail(CODE_NO_SERVICE, "The road service cannot change a curb.")
			return
	if not service.has_method("get_curb_plan") and not service.has_method("get_curb_plans"):
		_fail(CODE_NO_SERVICE, "The road service cannot report its curb plans.")
		return

	var requested_id := StringName(str(request.get("curb_plan_id", "")))
	var prepared: Variant = service.call("prepare_driveway_connection", request)
	if prepared is Dictionary and bool((prepared as Dictionary).get("ok", false)):
		var result: Dictionary = prepared
		var plan_value: Variant = result.get("plan", {})
		if plan_value is Dictionary:
			plan = (plan_value as Dictionary).duplicate(true)
		if plan.is_empty():
			_fail(CODE_NOT_READY, "The driveway plan is empty.")
			return
		geometry_key = str(result.get("geometry_key", ""))
		if geometry_key.is_empty():
			geometry_key = DrivewayCurbPlan.geometry_key(plan)
		paved_m2 = paved_area(request.get("driveway", null))
		ready = true
		return

	code = StringName(str((prepared as Dictionary).get("code", &""))) if prepared is Dictionary else CODE_NOT_READY
	reason = str((prepared as Dictionary).get("reason", "")) if prepared is Dictionary else ""
	# A plan under our id, or an equal driveway under another id, is already in
	# the city. It is pre-existing work: adopt it, quote zero, never delete it.
	var by_id := _by_id(requested_id)
	if not by_id.is_empty():
		if _matches(by_id):
			var checked := _validity(by_id)
			if bool(checked.get("ok", true)):
				_adopt(by_id)
				return
			# The plan is ours but no longer fits the road: keep the road's own
			# words (stale_target) instead of calling it an id conflict.
			code = StringName(str(checked.get("code", code)))
			reason = str(checked.get("reason", reason))
		else:
			_fail(CODE_ID_TAKEN, "A different curb plan already uses this id.")
			return
	else:
		for raw in _all_plans():
			if _matches(raw) and bool(_validity(raw).get("ok", true)):
				_adopt(raw)
				return
	if code == &"":
		_fail(CODE_NOT_READY, "The driveway could not be planned.")


# --- the four-method seam ---------------------------------------------------


func is_ready() -> bool:
	return ready


func get_reason() -> String:
	return reason


func get_code() -> StringName:
	return code


func get_plan() -> Dictionary:
	return plan.duplicate(true)


func get_plan_id() -> StringName:
	return StringName(str(plan.get("id", "")))


func get_segment_id() -> StringName:
	return StringName(str(plan.get("segment_id", "")))


## True when the curb this adapter describes was already in the city.
func is_pre_existing() -> bool:
	return was_present


## The road under the cut moved, or a plan under our id is not ours. Pure: it only
## reads the graph and the plan set.
func is_stale() -> bool:
	if not ready:
		return false
	if service == null or not is_instance_valid(service):
		return true
	if not service.has_method("get_segment"):
		return false
	var segment: Variant = service.call("get_segment", get_segment_id())
	if segment == null or not (segment is RoadSegment):
		return true
	if DrivewayCurbPlan.road_key(segment as RoadSegment) != str(plan.get("road_key", "")):
		return true
	if geometry_key != DrivewayCurbPlan.geometry_key(plan):
		return true
	var current := _by_id(get_plan_id())
	if was_present:
		return current.is_empty() or DrivewayCurbPlan.geometry_key(current) != geometry_key
	return not current.is_empty() and DrivewayCurbPlan.geometry_key(current) != geometry_key


## Integer-cent SiteCost lines: the curb transition and the driveway paving.
## Pre-existing work costs nothing. Called on every preview, so it must not write.
func get_quote() -> Dictionary:
	if not ready:
		return {"items": [], "total_cents": 0, "revision": 0}
	if was_present:
		return {"items": [], "total_cents": 0, "revision": _revision()}
	var priced := SiteCost.quote([
		{
			"kind": &"curb_transition",
			"local": {"quantities": {"paving_m2": paved_m2}},
		},
	])
	var rows: Array[Dictionary] = []
	for raw in priced.get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var cents := int(row.get("cents", 0))
		if cents == 0:
			continue
		rows.append({
			"id": StringName(str(row.get("id", &""))),
			"label": str(row.get("label", "Site work")),
			"cents": cents,
		})
	return {
		"items": rows,
		"total_cents": int(priced.get("total_cents", 0)),
		"revision": _revision(),
	}


## Cut the curb. A pre-existing curb is already there, so this writes nothing.
func apply() -> bool:
	if not ready:
		return false
	if applied:
		return true
	if was_present:
		applied = true
		return true
	if service == null or not is_instance_valid(service):
		return false
	# The target may have been taken by another plan under our id since staging.
	var current := _by_id(get_plan_id())
	if not current.is_empty() and DrivewayCurbPlan.geometry_key(current) != geometry_key:
		_fail(CODE_CHANGED, "A different curb plan already uses this id.")
		return false
	var result: Variant = service.call("apply_curb_plan", plan)
	if not (result is Dictionary):
		_fail(CODE_NOT_READY, "The curb could not be cut.")
		return false
	var row: Dictionary = result
	if not bool(row.get("ok", false)):
		_fail(
			StringName(str(row.get("code", &""))),
			str(row.get("reason", "The curb could not be cut."))
		)
		return false
	applied = true
	code = &""
	reason = ""
	return true


## Remove only this adapter's own curb. Unrelated plans are never touched, and a
## plan under our id that is not ours is refused, not deleted.
func revert() -> bool:
	if not applied:
		return true
	if was_present:
		applied = false
		return true
	if service == null or not is_instance_valid(service):
		return false
	var current := _by_id(get_plan_id())
	if current.is_empty():
		applied = false
		return true
	if DrivewayCurbPlan.geometry_key(current) != geometry_key:
		_fail(CODE_CHANGED, "The curb plan changed since this driveway was built.")
		return false
	if not bool(service.call("remove_curb_plan", get_plan_id())):
		_fail(CODE_CHANGED, "The curb plan could not be removed.")
		return false
	applied = false
	code = &""
	reason = ""
	return true


# --- helpers ----------------------------------------------------------------


## Paved area of the staged driveway polygon, in square metres.
static func paved_area(value: Variant) -> float:
	var points := PackedVector2Array()
	if value is PackedVector2Array:
		points = value as PackedVector2Array
	elif value is Array:
		for raw in value as Array:
			if raw is Vector2:
				points.append(raw as Vector2)
	if points.size() < 3:
		return 0.0
	return absf(ZoneGeom.area(points))


func _adopt(plan_value: Dictionary) -> void:
	plan = plan_value.duplicate(true)
	geometry_key = DrivewayCurbPlan.geometry_key(plan)
	if geometry_key.is_empty():
		geometry_key = str(plan.get("road_key", ""))
	paved_m2 = paved_area(request.get("driveway", null))
	was_present = true
	ready = true
	code = &""
	reason = ""


## True only when the request names this exact connection: a locator (point or
## arc distance) and a width must both match, and every other key the request
## carries must agree. Two weak keys are not enough to adopt somebody's curb.
func _matches(candidate: Dictionary) -> bool:
	var has_locator := false
	var has_dimension := false
	if request.has("segment_id"):
		if StringName(str(candidate.get("segment_id", ""))) != StringName(str(request.get("segment_id", ""))):
			return false
	if request.has("side"):
		if int(candidate.get("side", 0)) != int(request.get("side", 0)):
			return false
	if request.has("width_m"):
		if absf(float(candidate.get("width_m", 0.0)) - float(request.get("width_m", 0.0))) > 0.001:
			return false
		has_dimension = true
	if request.has("s_m"):
		if absf(float(candidate.get("s", 0.0)) - float(request.get("s_m", 0.0))) > 0.01:
			return false
		has_locator = true
	if request.has("point"):
		var value: Variant = request.get("point")
		if not (value is Vector2):
			return false
		var stored: Variant = candidate.get("point", [])
		if not (stored is Array) or (stored as Array).size() < 2:
			return false
		var point_value := Vector2(float((stored as Array)[0]), float((stored as Array)[1]))
		if point_value.distance_to(value as Vector2) > 0.01:
			return false
		has_locator = true
	if request.has("approach"):
		var value: Variant = request.get("approach")
		if not (value is Vector2):
			return false
		var stored: Variant = candidate.get("approach", [])
		if not (stored is Array) or (stored as Array).size() < 2:
			return false
		var stored_dir := Vector2(float((stored as Array)[0]), float((stored as Array)[1]))
		if (value as Vector2).normalized().dot(stored_dir.normalized()) < 0.9999:
			return false
	return has_locator and has_dimension


## The road's own verdict on a stored plan. `{}` (ok) when the service has no live
## network, which is the case for a test double.
func _validity(plan_value: Dictionary) -> Dictionary:
	if service == null or not service.has_method("get_network"):
		return {"ok": true}
	var network: Variant = service.call("get_network")
	if not (network is RoadNetwork):
		return {"ok": true}
	var checked: Variant = DrivewayCurbPlan.validate(network as RoadNetwork, plan_value, _all_plans())
	return (checked as Dictionary) if checked is Dictionary else {"ok": true}


func _by_id(plan_id: StringName) -> Dictionary:
	if plan_id == &"" or service == null or not is_instance_valid(service):
		return {}
	if service.has_method("get_curb_plan"):
		var value: Variant = service.call("get_curb_plan", plan_id)
		if value is Dictionary and not (value as Dictionary).is_empty():
			return (value as Dictionary).duplicate(true)
		return {}
	for raw in _all_plans():
		if StringName(str(raw.get("id", ""))) == plan_id:
			return raw
	return {}


func _all_plans() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if service == null or not is_instance_valid(service) or not service.has_method("get_curb_plans"):
		return out
	var value: Variant = service.call("get_curb_plans")
	if not (value is Array):
		return out
	for raw in value as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out


func _revision() -> int:
	var parts := PackedStringArray()
	parts.append(geometry_key)
	parts.append(str(roundi(paved_m2 * 10000.0)))
	parts.append(str(int(plan.get("side", 0))))
	return "\n".join(parts).hash()


func _fail(p_code: StringName, p_reason: String) -> void:
	code = p_code
	reason = p_reason
