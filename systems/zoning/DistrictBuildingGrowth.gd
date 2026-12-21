class_name DistrictBuildingGrowth
extends Node

## Original district retained for legacy fixtures. Live queries use GridManager.
const DISTRICT_BOUNDS := Rect2(-200.0, -200.0, 400.0, 400.0)
## District-owned automatic growth runner (BC6.2, lane Z).
##
## One cycle:
##   1. reads the district's persisted pool and lots from ParcelManager,
##   2. asks DistrictBuildingGrowthPolicy for a strict, deterministic plan,
##   3. turns each chosen step into one stable placement request,
##   4. re-checks the lot (exists, unlocked, vacant, same revision) and calls
##      the registered Building placement facade,
##   5. returns a readable summary. It never charges the treasury, never pushes
##      an undo entry and never emits a toast.
##
## Late-bound seams (both additive ServiceLocator keys, registered by BC7.1):
##   &"building_library"   Object with
##                         list_templates() -> Array[Dictionary]
##                         resolve_template(template_id, variant_id, colorway_id) -> Dictionary
##   &"building_placement" Object with
##                         place_growth(request: Dictionary) -> Dictionary
##                         -> {ok: bool, building_id: StringName, reason_code: StringName, reason: String}
##
## The runner is mounted by ParcelRoot. It connects to EventBus.hour_changed and
## runs at most once per game day at GROWTH_HOUR, with at most
## MAX_PLACEMENTS_PER_CYCLE placements. It creates no Timer and never advances or
## changes GameClock. teardown() disconnects the clock and clears the runtime
## memory, so no lifecycle work remains after the district leaves the tree.
##
## Failure memory: a refused request is remembered by its stable signature
## (lot + design + revision + anchor + rotation + seed). The same request is not
## retried until the lot revision, the design or the placement changes. A
## successful placement forgets the lot's failure.

const LIBRARY_KEY := &"building_library"
const PLACEMENT_KEY := &"building_placement"

## One run per game day, at 06:00. The clock owns time; this runner only listens.
const GROWTH_HOUR := 6
const MAX_PLACEMENTS_PER_CYCLE := 4
const MAX_FAILURES := 128

const STATUS_PLANNED := &"planned"
const STATUS_PARTIAL := &"partial"
const STATUS_IDLE := &"idle"
const STATUS_REFUSED := &"refused"

const REASON_NOT_DUE := &"not_due"
const REASON_NO_DISTRICT := &"no_district"
const REASON_PROVIDER_MISSING := &"provider_missing"
const REASON_PLACEMENT_MISSING := &"placement_missing"
const REASON_BUSY := &"busy"
const REASON_REPEAT_FAILURE := &"repeat_failure"
const REASON_STALE_TARGET := &"stale_target"
const REASON_PROTECTED := &"protected"
const REASON_OCCUPIED := &"occupied"
const REASON_BAD_RESULT := &"bad_result"
const REASON_UNCONFIRMED := &"unconfirmed"
const REASON_PLACEMENT_REFUSED := &"placement_refused"
const REASON_ROAD_STALE := &"road_stale"
## CP4.3: the plan's candidate rotation does not put the garage on the lot's access.
const REASON_GARAGE_ACCESS := &"garage_access"

var _manager: ParcelManager = null
var _connected := false
var _running := false
var _last_run_day := -1
var _last_summary: Dictionary = {}
var _failures: Dictionary = {} ## StringName -> {signature: String, reason_code: StringName}
var _used_designs: Dictionary = {} ## StringName -> {key: String, family: String}


# --- lifecycle --------------------------------------------------------------

## Bind the district and start listening to the game clock. Idempotent: a second
## call replaces the manager and clears the runtime memory.
func setup(parcel_manager: ParcelManager) -> void:
	_disconnect_clock()
	_manager = parcel_manager
	_running = false
	_last_run_day = -1
	_last_summary = {}
	_failures.clear()
	_used_designs.clear()
	_connect_clock()


## Stop listening and forget the district. The last summary stays readable for a
## HUD or a test; no clock callback can run after this.
func teardown() -> void:
	_disconnect_clock()
	_manager = null
	_running = false
	_last_run_day = -1
	_failures.clear()
	_used_designs.clear()


func _exit_tree() -> void:
	teardown()


func get_manager() -> ParcelManager:
	return _manager


## True when the district and both late-bound seams are present.
func is_ready() -> bool:
	return _manager != null and _library_provider() != null and _placement_facade() != null


func get_last_summary() -> Dictionary:
	return _last_summary.duplicate(false)


## The explicit Godot placement transform for one plan step. It maps the
## blueprint's authored plan space (floor centroid at the origin) to world XZ so
## the drawn body envelope lands exactly on the policy's shell:
##   yaw    = -rotation_deg (Godot's positive +Y turn is the opposite plan sign)
##   origin = anchor + yaw_basis * (floor_centroid - body_envelope_centroid)
## A facade must use this transform, not compose anchor + rotation itself. The
## request also carries placement_origin and placement_yaw_deg for readers.
static func placement_transform_for(
	blueprint: BuildingBlueprint,
	anchor: Vector2,
	rotation_deg: float
) -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(-rotation_deg))
	var origin := Vector3(anchor.x, 0.0, anchor.y)
	if blueprint != null:
		var envelope := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
		if envelope.size() >= 3:
			var envelope_centroid := ZoneGeom.centroid(envelope)
			var floor_centroid := blueprint.footprint_centroid()
			var offset := basis * Vector3(
				floor_centroid.x - envelope_centroid.x,
				0.0,
				floor_centroid.y - envelope_centroid.y
			)
			origin += offset
	return Transform3D(basis, origin)


# --- public cycle API -------------------------------------------------------

## Run one growth cycle. `force` bypasses the once-per-day guard (tests, a manual
## preview); the daily clock callback never forces. Returns the summary and stores
## it for get_last_summary(). A missing district, provider, facade or pool returns
## a readable idle summary and changes no city state.
func run_cycle(force: bool = false) -> Dictionary:
	if _running:
		return _store_summary(_idle_summary(REASON_BUSY))
	if _manager == null:
		return _store_summary(_idle_summary(REASON_NO_DISTRICT))
	if not force and not _daily_due():
		return _store_summary(_idle_summary(REASON_NOT_DUE))
	var provider := _library_provider()
	if provider == null:
		return _store_summary(_idle_summary(REASON_PROVIDER_MISSING))
	var facade := _placement_facade()
	if facade == null:
		return _store_summary(_idle_summary(REASON_PLACEMENT_MISSING))
	var pool := _manager.get_building_pool()
	if pool == null or pool.is_empty():
		return _store_summary(_idle_summary(DistrictBuildingGrowthPolicy.IDLE_EMPTY_POOL))

	_running = true
	var summary := _run_cycle(provider, facade, pool)
	_running = false
	_last_run_day = GameClock.get_day_index()
	return _store_summary(summary)


# --- the cycle --------------------------------------------------------------

func _run_cycle(provider: Object, facade: Object, pool: DistrictBuildingPool) -> Dictionary:
	var seed := _manager.get_growth_seed()
	var context := {
		"seed": seed,
		"library": provider,
		"resolver": provider,
		"parcel_revisions": _parcel_revisions(),
		"used_designs": _used_designs.duplicate(true),
		"limit": MAX_PLACEMENTS_PER_CYCLE,
	}
	var book := ServiceLocator.get_service(&"communities")
	if book is CommunityRegistry:
		var policies := {}
		for community in book.get_communities():
			if community.params.land_use != &"":
				policies[community.id] = {"auto": community.params.auto_grow, "use": community.params.land_use}
		context["community_policies"] = policies
	var roads := _roads_snapshot()
	if not roads.is_empty():
		context["roads"] = roads
	var road_state := _road_state(roads)
	var plan := DistrictBuildingGrowthPolicy.plan_for_district(_manager, context)
	plan = _seed_plan_rotations(plan, pool, context)
	var summary := {
		"ok": false,
		"status": STATUS_IDLE,
		"reason": StringName(str(plan.get("idle_reason", &""))),
		"reason_text": "",
		"day": GameClock.get_day_index(),
		"seed": seed,
		"road_revision": int(road_state.get("revision", 0)),
		"pool_size": int(plan.get("pool_size", 0)),
		"resolved": int(plan.get("resolved", 0)),
		"vacant": int(plan.get("vacant", 0)),
		"planned": 0,
		"placed": 0,
		"failed": 0,
		"skipped": 0,
		"fallback": StringName(str(plan.get("fallback", &""))),
		"stale_entries": plan.get("stale_entries", []),
		"requests": [],
		"results": [],
		"steps": plan.get("steps", []),
		"mutated": false,
	}
	var plan_status := StringName(str(plan.get("status", DistrictBuildingGrowthPolicy.STATUS_IDLE)))
	if plan_status != DistrictBuildingGrowthPolicy.STATUS_PLANNED:
		summary["status"] = plan_status
		if plan_status == DistrictBuildingGrowthPolicy.STATUS_REFUSED:
			summary["reason"] = _first_refusal_reason(plan)
		summary["reason_text"] = _reason_text(StringName(str(summary["reason"])))
		return summary

	var requests: Array[Dictionary] = []
	var steps_value: Variant = plan.get("steps", [])
	if steps_value is Array:
		for raw in steps_value as Array:
			if not (raw is Dictionary):
				continue
			var step: Dictionary = raw
			if StringName(str(step.get("reason", &""))) != DistrictBuildingGrowthPolicy.REASON_CHOSEN:
				continue
			requests.append(_request_from_step(step, requests.size(), seed, road_state))
	summary["requests"] = requests
	summary["planned"] = requests.size()
	if requests.is_empty():
		summary["status"] = STATUS_REFUSED
		summary["reason"] = DistrictBuildingGrowthPolicy.REASON_NO_CANDIDATE
		summary["reason_text"] = _reason_text(StringName(str(summary["reason"])))
		return summary

	var results: Array[Dictionary] = []
	var placed := 0
	var failed := 0
	var skipped := 0
	for request in requests:
		var result := _execute_request(request, facade)
		results.append(result)
		var parcel_id := StringName(str(request.get("parcel_id", "")))
		if bool(result.get("ok", false)):
			placed += 1
			_used_designs[parcel_id] = {
				"key": str(request.get("design_key", "")),
				"family": str(request.get("family", "")),
			}
			_forget_failure(parcel_id)
		elif bool(result.get("skipped", false)):
			skipped += 1
		else:
			failed += 1
			_remember_failure(
				parcel_id,
				str(request.get("signature", "")),
				StringName(str(result.get("reason_code", REASON_PLACEMENT_REFUSED)))
			)
	summary["results"] = results
	summary["placed"] = placed
	summary["failed"] = failed
	summary["skipped"] = skipped
	summary["mutated"] = placed > 0
	summary["ok"] = placed > 0
	if placed == requests.size():
		summary["status"] = STATUS_PLANNED
		summary["reason"] = &""
		summary["reason_text"] = "Growth placed %d building(s)." % placed
	elif placed > 0:
		summary["status"] = STATUS_PARTIAL
		var problem := _first_problem(results)
		summary["reason"] = StringName(str(problem.get("reason_code", &"")))
		summary["reason_text"] = "Growth placed %d of %d building(s): %s" % [
			placed,
			requests.size(),
			str(problem.get("reason", _reason_text(StringName(str(summary["reason"]))))),
		]
	else:
		summary["status"] = STATUS_REFUSED
		var problem := _first_problem(results)
		summary["reason"] = StringName(str(problem.get("reason_code", REASON_PLACEMENT_REFUSED)))
		summary["reason_text"] = str(problem.get("reason", _reason_text(StringName(str(summary["reason"])))))
	return summary


## CP4.3 — seed each refused lot's orientation candidates with the rotation the lot
## itself requires, so growth places a garage-on-the-alley house instead of refusing
## the lot. A step the policy refused because of `garage_access` is re-planned alone
## with `rotations_deg` seeded by the lot-facing angle(s); every other step (no garage
## intent, a non-planner lot, another refusal, or the per-cycle cap) is returned
## untouched. The policy stays the one filter — this only offers it the right angle.
##
## A design's own authored garage rotation is preserved: the seed is derived from the
## lot's frontage/access and both BC3.4 mounts (front-load and side-load), never by
## rewriting the blueprint.
func _seed_plan_rotations(
	plan: Dictionary,
	pool: DistrictBuildingPool,
	context: Dictionary
) -> Dictionary:
	if pool == null:
		return plan
	var steps_value: Variant = plan.get("steps", [])
	if not (steps_value is Array):
		return plan
	var limit := maxi(int(context.get("limit", MAX_PLACEMENTS_PER_CYCLE)), 0)
	var steps: Array = []
	var chosen := 0
	var seeded := 0
	for raw in steps_value as Array:
		if not (raw is Dictionary):
			steps.append(raw)
			continue
		var step: Dictionary = raw
		if StringName(str(step.get("reason", &""))) == DistrictBuildingGrowthPolicy.REASON_CHOSEN:
			chosen += 1
			steps.append(step)
			continue
		if limit > 0 and chosen >= limit:
			steps.append(step)
			continue
		var replacement := _oriented_step(step, pool, context)
		if replacement.is_empty():
			steps.append(step)
			continue
		chosen += 1
		seeded += 1
		steps.append(replacement)
	if seeded == 0:
		return plan
	var out := plan.duplicate(false)
	out["steps"] = steps
	out["chosen"] = chosen
	out["ok"] = chosen > 0
	if chosen > 0:
		out["status"] = DistrictBuildingGrowthPolicy.STATUS_PLANNED
	return out


## One lot re-planned at the angles it requires. Empty when the lot is not a
## garage-access refusal or the required rotations place nothing.
func _oriented_step(
	step: Dictionary,
	pool: DistrictBuildingPool,
	context: Dictionary
) -> Dictionary:
	if _manager == null or not _refused_by_orientation(step):
		return {}
	var parcel := _manager.get_parcel(StringName(str(step.get("parcel_id", ""))))
	if parcel == null:
		return {}
	var rotations := _required_rotations(parcel)
	if rotations.is_empty():
		return {}
	var lot_context := context.duplicate(true)
	lot_context[DistrictBuildingGrowthPolicy.CONTEXT_ROTATIONS] = rotations
	var lot_plan := DistrictBuildingGrowthPolicy.plan(pool, [parcel], lot_context)
	var rows: Variant = lot_plan.get("steps", [])
	if not (rows is Array):
		return {}
	for raw in rows as Array:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("reason", &""))) == DistrictBuildingGrowthPolicy.REASON_CHOSEN:
			return raw
	return {}


## True only for a step the policy refused because of the garage-access rule. Any
## other refusal is left for the policy to explain, unchanged.
func _refused_by_orientation(step: Dictionary) -> bool:
	if StringName(str(step.get("reason", &""))) != DistrictBuildingGrowthPolicy.REASON_NO_FIT:
		return false
	var strict: Variant = step.get("strict", {})
	if not (strict is Dictionary):
		return false
	var codes: Variant = (strict as Dictionary).get("codes", [])
	if not (codes is Array):
		return false
	for code in codes as Array:
		if StringName(str(code)) == LotAccessOrientation.CODE_GARAGE_ACCESS:
			return true
	return false


## Plan-space rotation degrees that turn a design's garage door to the lot's access.
## `rear_alley` and `side_turn` try both BC3.4 mounts (front-load opens on +Z,
## side-load on +X); a `front` lot only turns the building's front to the street, so
## a side-loaded garage stays a mismatch and is never smuggled onto a front lot.
## Empty for a lot with no garage intent, which is what keeps drawn lots untouched.
func _required_rotations(parcel: ZoneParcel) -> Array[float]:
	var out: Array[float] = []
	if parcel == null or StringName(parcel.garage) == &"":
		return out
	var want := LotAccessOrientation.required_direction(parcel)
	if want == Vector2.ZERO:
		return out
	var locals: Array[Vector2] = []
	match StringName(parcel.garage):
		LotAccessOrientation.GARAGE_REAR_ALLEY, LotAccessOrientation.GARAGE_SIDE_TURN:
			locals = [LotAccessOrientation.DOOR_FRONT_LOCAL, LotAccessOrientation.DOOR_SIDE_LOCAL]
		_:
			locals = [LotAccessOrientation.FRONT_LOCAL]
	for local in locals:
		var angle := wrapf(rad_to_deg(atan2(want.y, want.x) - atan2(local.y, local.x)), -180.0, 180.0)
		var duplicate := false
		for existing in out:
			if absf(existing - angle) < 0.001:
				duplicate = true
				break
		if not duplicate:
			out.append(angle)
	return out


## The garage/access re-check (CP4.3). The planned rotation is a plan-space angle;
## the orientation helper takes Godot's yaw, which is its negative for growth
## (DistrictBuildingGrowthPolicy.placement_transform_for states the same sign).
func _orientation_problem(parcel: ZoneParcel, request: Dictionary) -> String:
	if parcel == null or StringName(parcel.garage) == &"":
		return ""
	var blueprint_value: Variant = request.get("blueprint", null)
	if not (blueprint_value is BuildingBlueprint):
		return ""
	var blueprint: BuildingBlueprint = blueprint_value
	var rotation_deg := float(request.get("rotation_deg", 0.0))
	var orientation := LotAccessOrientation.evaluate(parcel, blueprint, deg_to_rad(-rotation_deg))
	if bool(orientation.get("matches", true)):
		return ""
	for raw in orientation.get("issues", []) as Array:
		if raw is Dictionary and StringName((raw as Dictionary).get("code", &"")) == LotAccessOrientation.CODE_GARAGE_ACCESS:
			return str((raw as Dictionary).get("reason", "The garage does not face the lot's access."))
	return "The garage does not face the lot's access."


## Re-check the lot immediately before the facade runs. A lot that changed since
## the plan is skipped, never placed on a stale revision.
func _execute_request(request: Dictionary, facade: Object) -> Dictionary:
	var parcel_id := StringName(str(request.get("parcel_id", "")))
	var signature := str(request.get("signature", ""))
	var parcel := _manager.get_parcel(parcel_id)
	if parcel == null:
		return _skip_result(request, REASON_STALE_TARGET, "The lot is gone.")
	if parcel.is_locked() or not parcel.get_protected_building_ids().is_empty():
		return _skip_result(request, REASON_PROTECTED, "The lot is locked against automatic growth.")
	if not parcel.get_building_ids().is_empty():
		return _skip_result(request, REASON_OCCUPIED, "The lot already has a building.")
	if _manager.get_parcel_revision(parcel_id) != int(request.get("parcel_revision", -1)):
		return _skip_result(request, REASON_STALE_TARGET, "The lot changed after the plan.")
	if _failure_blocks(parcel_id, signature):
		return _skip_result(request, REASON_REPEAT_FAILURE, "This candidate failed before; waiting for a change.")
	if not _roads_match(request):
		return _skip_result(request, REASON_ROAD_STALE, "The road network changed after the plan.")
	# CP4.3: route the staged candidate's orientation through the one owner before the
	# facade sees it. A lot with no garage intent, or a design without a garage, has
	# nothing to check and keeps its planned rotation.
	var orientation_problem := _orientation_problem(parcel, request)
	if not orientation_problem.is_empty():
		return _skip_result(request, REASON_GARAGE_ACCESS, orientation_problem)
	var result_value: Variant = facade.call("place_growth", request)
	if not (result_value is Dictionary):
		return _failure_result(request, REASON_BAD_RESULT, "The placement endpoint returned no result.")
	var result: Dictionary = result_value
	if not bool(result.get("ok", false)):
		var code := StringName(str(result.get("reason_code", REASON_PLACEMENT_REFUSED)))
		var text := str(result.get("reason", ""))
		if text.is_empty():
			text = _reason_text(code)
		return _failure_result(request, code, text)
	var building_id := StringName(str(result.get("building_id", "")))
	if String(building_id).is_empty():
		return _failure_result(request, REASON_BAD_RESULT, "The placement endpoint returned no building id.")
	# Trust but verify: a facade that says ok without linking the building to the
	# lot must not make the summary claim a placement.
	var confirmed := _manager.get_parcel(parcel_id)
	if confirmed == null or not confirmed.has_building(building_id):
		return _failure_result(request, REASON_UNCONFIRMED,
			"The placement endpoint did not link the building to the lot.")
	return {
		"parcel_id": parcel_id,
		"design_key": str(request.get("design_key", "")),
		"signature": signature,
		"ok": true,
		"skipped": false,
		"reason_code": &"",
		"reason": "",
		"building_id": building_id,
	}


func _request_from_step(
	step: Dictionary,
	index: int,
	seed: int,
	road_state: Dictionary
) -> Dictionary:
	var blueprint_value: Variant = step.get("blueprint", null)
	var blueprint: BuildingBlueprint = null
	if blueprint_value is BuildingBlueprint:
		blueprint = blueprint_value as BuildingBlueprint
	var anchor: Vector2 = step.get("anchor", Vector2.ZERO)
	var rotation_deg := float(step.get("rotation_deg", 0.0))
	var placement := placement_transform_for(blueprint, anchor, rotation_deg)
	var request := {
		"index": index,
		"parcel_id": StringName(str(step.get("parcel_id", ""))),
		"parcel_revision": int(step.get("parcel_revision", -1)),
		"design_key": str(step.get("design_key", "")),
		"template_id": StringName(str(step.get("template_id", ""))),
		"variant_id": StringName(str(step.get("variant_id", ""))),
		"colorway_id": StringName(str(step.get("colorway_id", ""))),
		"family": str(step.get("family", "")),
		"rotation_deg": rotation_deg,
		"anchor": anchor,
		"placement_transform": placement,
		"placement_origin": placement.origin,
		"placement_yaw_deg": -rotation_deg,
		"placement_anchor_kind": &"body_envelope_centroid",
		"height_m": float(step.get("height_m", 0.0)),
		"use_tag": StringName(str(step.get("use_tag", ""))),
		"footprint_area_m2": float(step.get("footprint_area_m2", 0.0)),
		"shell_polygons": step.get("shell_polygons", []),
		"site_polygon": step.get("site_polygon", PackedVector2Array()),
		"site_polygons": step.get("site_polygons", []),
		"apron_polygon": step.get("apron_polygon", PackedVector2Array()),
		"apron_depth_m": float(step.get("apron_depth_m", 0.0)),
		"shell_cents": int(step.get("shell_cents", 0)),
		"blueprint": blueprint,
		"strict": step.get("strict", {}),
		"seed": seed,
		"road_revision": int(road_state.get("revision", 0)),
		"road_signature": str(road_state.get("signature", "")),
	}
	if blueprint != null:
		request["floor_centroid"] = blueprint.footprint_centroid()
		request["body_envelope_centroid"] = ZoneGeom.centroid(
			DistrictBuildingGrowthPolicy.body_envelope(blueprint)
		)
	request["signature"] = _request_signature(request)
	return request


## Stable across processes: lot, design, revision, anchor, rotation and seed.
## The failure memory and the determinism test both use this string.
func _request_signature(request: Dictionary) -> String:
	var anchor: Vector2 = request.get("anchor", Vector2.ZERO)
	return "%s|%s|%d|%.3f,%.3f|%.1f|%d" % [
		str(request.get("parcel_id", "")),
		str(request.get("design_key", "")),
		int(request.get("parcel_revision", -1)),
		anchor.x,
		anchor.y,
		float(request.get("rotation_deg", 0.0)),
		int(request.get("seed", 0)),
	]


# --- late-bound seams -------------------------------------------------------

func _library_provider() -> Object:
	var provider: Object = ServiceLocator.get_service(LIBRARY_KEY)
	if provider == null:
		return null
	if not provider.has_method("list_templates") or not provider.has_method("resolve_template"):
		return null
	return provider


func _placement_facade() -> Object:
	var facade: Object = ServiceLocator.get_service(PLACEMENT_KEY)
	if facade == null or not facade.has_method("place_growth"):
		return null
	return facade


# --- clock ------------------------------------------------------------------

func _connect_clock() -> void:
	if _connected:
		return
	if not EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.connect(_on_hour_changed)
	_connected = true


func _disconnect_clock() -> void:
	if EventBus != null and EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.disconnect(_on_hour_changed)
	_connected = false


func _on_hour_changed(hour: int, _day: int, _month: int, _year: int) -> void:
	if hour != GROWTH_HOUR:
		return
	if not _daily_due():
		return
	run_cycle(false)


func _daily_due() -> bool:
	return _last_run_day != GameClock.get_day_index()


# --- district snapshots -----------------------------------------------------

func _parcel_revisions() -> Dictionary:
	var out: Dictionary = {}
	if _manager == null:
		return out
	for parcel in _manager.get_parcels():
		if parcel != null:
			out[parcel.id] = _manager.get_parcel_revision(parcel.id)
	return out


## CR-010 edge rows for the strict access checks. No road network means no road
## snapshot, so the policy skips access rather than refusing every lot.
func _roads_snapshot() -> Array:
	var out: Array = []
	if RoadService == null or not RoadService.has_method("query_edges_in_rect"):
		return out
	if RoadService.has_method("is_ready") and not bool(RoadService.call("is_ready")):
		return out
	var edges: Variant = RoadService.call("query_edges_in_rect", GridManager.get_bounds())
	if edges is Array:
		out = edges as Array
	return out


## A stable description of the road snapshot the plan used. The revision catches
## an edited or replaced network; the sorted edge signature catches a replacement
## that happens to reuse a revision. Both are compared before every placement.
func _road_state(roads: Array) -> Dictionary:
	var rows: Array[String] = []
	for raw in roads:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var a: Vector2 = edge.get("a", Vector2.ZERO)
		var b: Vector2 = edge.get("b", Vector2.ZERO)
		rows.append("%s|%.3f,%.3f|%.3f,%.3f|%d|%.3f|%.3f" % [
			str(edge.get("segment_id", "")),
			a.x, a.y, b.x, b.y,
			int(edge.get("side", 0)),
			float(edge.get("half_width", 0.0)),
			float(edge.get("sidewalk_width", 0.0)),
		])
	rows.sort()
	var signature := ""
	for row in rows:
		if not signature.is_empty():
			signature += "\n"
		signature += row
	return {
		"revision": _road_revision(),
		"signature": signature,
	}


func _road_revision() -> int:
	if RoadService == null or not RoadService.has_method("get_revision"):
		return 0
	return int(RoadService.call("get_revision"))


func _roads_match(request: Dictionary) -> bool:
	var current := _road_state(_roads_snapshot())
	return int(current.get("revision", -1)) == int(request.get("road_revision", -1)) \
		and str(current.get("signature", "")) == str(request.get("road_signature", ""))


# --- summary helpers --------------------------------------------------------

func _idle_summary(reason: StringName) -> Dictionary:
	var pool_size := 0
	var seed := 0
	if _manager != null:
		seed = _manager.get_growth_seed()
		var pool := _manager.get_building_pool()
		if pool != null:
			pool_size = pool.get_count()
	return {
		"ok": false,
		"status": STATUS_IDLE,
		"reason": reason,
		"reason_text": _reason_text(reason),
		"day": GameClock.get_day_index(),
		"seed": seed,
		"road_revision": _road_revision(),
		"pool_size": pool_size,
		"resolved": 0,
		"vacant": 0,
		"planned": 0,
		"placed": 0,
		"failed": 0,
		"skipped": 0,
		"fallback": &"",
		"stale_entries": [],
		"requests": [],
		"results": [],
		"steps": [],
		"mutated": false,
	}


func _store_summary(summary: Dictionary) -> Dictionary:
	_last_summary = summary
	return summary


func _skip_result(request: Dictionary, reason: StringName, text: String) -> Dictionary:
	return {
		"parcel_id": StringName(str(request.get("parcel_id", ""))),
		"design_key": str(request.get("design_key", "")),
		"signature": str(request.get("signature", "")),
		"ok": false,
		"skipped": true,
		"reason_code": reason,
		"reason": text,
		"building_id": &"",
	}


func _failure_result(request: Dictionary, reason: StringName, text: String) -> Dictionary:
	return {
		"parcel_id": StringName(str(request.get("parcel_id", ""))),
		"design_key": str(request.get("design_key", "")),
		"signature": str(request.get("signature", "")),
		"ok": false,
		"skipped": false,
		"reason_code": reason,
		"reason": text,
		"building_id": &"",
	}


func _first_problem(results: Array[Dictionary]) -> Dictionary:
	for result in results:
		if not bool(result.get("ok", false)):
			return result
	return {}


func _first_refusal_reason(plan: Dictionary) -> StringName:
	var steps_value: Variant = plan.get("steps", [])
	if not (steps_value is Array):
		return DistrictBuildingGrowthPolicy.REASON_NO_CANDIDATE
	for raw in steps_value as Array:
		if not (raw is Dictionary):
			continue
		var reason := StringName(str((raw as Dictionary).get("reason", &"")))
		if reason == &"":
			continue
		if reason == DistrictBuildingGrowthPolicy.REASON_PROTECTED:
			continue
		if reason == DistrictBuildingGrowthPolicy.REASON_OCCUPIED:
			continue
		if reason == DistrictBuildingGrowthPolicy.REASON_STALE_TARGET:
			continue
		return reason
	return DistrictBuildingGrowthPolicy.REASON_NO_CANDIDATE


func _reason_text(reason: StringName) -> String:
	match reason:
		REASON_NOT_DUE:
			return "Growth already ran today."
		REASON_NO_DISTRICT:
			return "No district parcel manager is bound."
		REASON_PROVIDER_MISSING:
			return "No template provider is registered."
		REASON_PLACEMENT_MISSING:
			return "No building placement endpoint is registered."
		REASON_BUSY:
			return "A growth cycle is already running."
		REASON_REPEAT_FAILURE:
			return "This candidate failed before; waiting for the lot or design to change."
		REASON_STALE_TARGET:
			return "The lot changed after the plan."
		REASON_ROAD_STALE:
			return "The road network changed after the plan."
		REASON_PROTECTED:
			return "The lot is locked against automatic growth."
		REASON_OCCUPIED:
			return "The lot already has a building."
		REASON_BAD_RESULT:
			return "The placement endpoint returned no result."
		REASON_UNCONFIRMED:
			return "The placement endpoint did not link the building to the lot."
		REASON_PLACEMENT_REFUSED:
			return "The placement endpoint refused the candidate."
		DistrictBuildingGrowthPolicy.IDLE_EMPTY_POOL:
			return "The district building pool is empty."
		DistrictBuildingGrowthPolicy.IDLE_NO_LOTS:
			return "The district has no lots."
		DistrictBuildingGrowthPolicy.IDLE_NO_VACANT_LOTS:
			return "No vacant lot is available for growth."
		DistrictBuildingGrowthPolicy.IDLE_NO_CANDIDATES:
			return "The pool has no resolvable design."
		DistrictBuildingGrowthPolicy.IDLE_ALL_IDS_STALE:
			return "Every pool entry names a design the library no longer has."
		DistrictBuildingGrowthPolicy.IDLE_PROVIDER_MISSING:
			return "No template provider is registered."
		DistrictBuildingGrowthPolicy.REASON_NO_FIT:
			return "No candidate fits the vacant lots."
		DistrictBuildingGrowthPolicy.REASON_SETBACK:
			return "The setback leaves no room for the candidate."
		DistrictBuildingGrowthPolicy.REASON_TURNING_CLEARANCE:
			return "The side-access turning apron does not fit."
		DistrictBuildingGrowthPolicy.REASON_HARDSCAPE_FIT:
			return "The site work does not fit the lot."
		DistrictBuildingGrowthPolicy.REASON_NO_CANDIDATE:
			return "No candidate is available for the vacant lots."
		DistrictBuildingGrowthPolicy.REASON_PROTECTED:
			return "The lot is locked against automatic growth."
		DistrictBuildingGrowthPolicy.REASON_OCCUPIED:
			return "The lot already has a building."
		DistrictBuildingGrowthPolicy.REASON_STALE_TARGET:
			return "The lot changed after the plan."
		DistrictBuildingGrowthPolicy.REASON_CHOSEN:
			return "Growth chose a candidate."
		_:
			return "Growth is idle."


# --- failure memory ---------------------------------------------------------

func _remember_failure(parcel_id: StringName, signature: String, reason: StringName) -> void:
	if _failures.size() >= MAX_FAILURES and not _failures.has(parcel_id):
		_failures.clear()
	_failures[parcel_id] = {"signature": signature, "reason_code": reason}


func _failure_blocks(parcel_id: StringName, signature: String) -> bool:
	if not _failures.has(parcel_id):
		return false
	var row: Variant = _failures[parcel_id]
	if not (row is Dictionary):
		return false
	return str((row as Dictionary).get("signature", "")) == signature


func _forget_failure(parcel_id: StringName) -> void:
	_failures.erase(parcel_id)
