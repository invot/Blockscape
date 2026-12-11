class_name ParcelBoundaryEdit
extends RefCounted
## One validated, reversible parcel-boundary change (BC4.4).
##
## A plan is staged: prepare() snapshots the live lot, asks BuildingLotPolicy for
## blocking and advisory issues over the proposed outline, and changes nothing. The
## Lots tool uses it for the drag preview and commits it as one command; BC5.1's
## composite live-lot transaction can call apply()/revert() directly, in its own
## command, because this class never commits to CommandStack (no nested commits).
##
## Validation is the shared policy, reached through ServiceLocator key &"lot_policy"
## (CR-052) and downgraded to the pure statics when the key is absent:
##   blocking   invalid_geometry, lot_too_small, outside_district,
##              overlaps_neighbor_parcel, overlaps_neighbor_building, overlaps_road,
##              stale_target, outside_community (when the district enforces
##              communities)
##   advisory   outside_parcel (an associated building now outside the lot),
##              no_site_access (no road frontage in the supplied snapshot)
## Advisories are overridable: the tool's direct drag passes allow_advisories, while a
## composite caller leaves it off and must acknowledge each target first. An
## acknowledgement covers one (code, target) advisory, so a second building leaving
## the outline after the first was acknowledged still asks.
##
## A building is never moved here. Its transform, id and association stay exactly as
## they were; only the lot outline changes (DESIGN.md "After drawing or placing").
##
## Two transaction rules the BC5.1 composite relies on. The staged outline is the
## canonical array the manager stores (same snap/dedupe/CCW rule as ZoneParcel), so
## apply() and revert() compare real vertices, and a clockwise or sliver proposal still
## undoes. And apply() re-runs the policy on live building/road/neighbour data first: a
## building move does not bump the parcel revision, so a stale footprint snapshot must
## not slip a building onto a neighbour lot (BC4 review D3 and D4).

const KIND_MOVE := &"move"
const KIND_VERTEX := &"vertex"
const KIND_EDGE := &"edge"
const KIND_SET := &"set"

## The policy's access rule is 30 m; querying a little wider keeps a lot that has
## lost its frontage inside the snapshot, so the advisory can fire.
const ROAD_QUERY_MARGIN := 40.0
## Blocking: the proposed outline leaves every zoned community.
const CODE_OUTSIDE_COMMUNITY := &"outside_community"

var manager: ParcelManager = null
var parcel_id: StringName = &""
var kind: StringName = KIND_MOVE
var before_polygon: PackedVector2Array = PackedVector2Array()
var after_polygon: PackedVector2Array = PackedVector2Array()
var issues: Array[Dictionary] = []
var blocking: Array[Dictionary] = []
var advisory: Array[Dictionary] = []
var unacknowledged: Array[Dictionary] = []
var expected_revision: int = -1
var allow_advisories: bool = false
## Injected by tests; production uses the RoadService autoload.
var road_service: Object = null

## Acknowledged advisory targets per code. The code alone is not enough: two
## buildings can raise the same warning, and acknowledging one must not cover the
## other when it leaves the outline after staging.
var _acknowledged: Dictionary = {}
## The options prepare() got. refresh_fit() reuses them, so a live re-check keeps the
## same rules and road snapshot source.
var _staged_options: Dictionary = {}
var _prepared := false
var _applied := false
## True when the issue set captured by prepare() (and acknowledge()) passes the
## gate. It is fixed at staging: a live refresh reports fresh issues, but it can
## never loosen what the caller was shown, and it must not lock a plan out forever
## when a dependency moves away again.
var _gate_clear := false
## True until this plan's first successful apply. The revision gate is a guard
## against another edit between staging and the first commit; after that the exact
## `before`/`after` polygon comparison is the stale test, so redo can re-apply.
var _first_apply := true


## Build a plan for one proposed outline. Returns null only for a null manager; an
## invalid proposal comes back as a plan whose is_valid() is false, so callers have
## one shape to inspect.
static func prepare(
	p_manager: ParcelManager,
	p_parcel_id: StringName,
	proposed_polygon: PackedVector2Array,
	options: Dictionary = {}
) -> ParcelBoundaryEdit:
	if p_manager == null or not is_instance_valid(p_manager):
		return null
	var plan := ParcelBoundaryEdit.new()
	plan.manager = p_manager
	plan.parcel_id = p_parcel_id
	plan.kind = StringName(str(options.get("kind", KIND_MOVE)))
	plan.road_service = options.get("road_service", null)
	plan.allow_advisories = bool(options.get("allow_advisories", false))
	plan._staged_options = options.duplicate(true)
	var revision := p_manager.get_revision()
	if options.has("expected_revision"):
		revision = int(options.get("expected_revision", revision))
	plan.expected_revision = revision

	var parcel := p_manager.get_parcel(p_parcel_id)
	if parcel == null:
		plan._mark_stale(p_parcel_id)
		return plan

	plan.before_polygon = parcel.get_polygon()
	# Record the array the manager will store, never the caller's raw proposal: a
	# clockwise outline or a vertex inside the 0.05 m keep-out is cleaned here, so
	# apply() writes exactly after_polygon and revert()'s exact-array test holds.
	# Invalid input keeps the raw array so the policy still names what was wrong.
	var canonical := ZoneParcel.canonical_outline(proposed_polygon)
	plan.after_polygon = canonical if not canonical.is_empty() else proposed_polygon.duplicate()
	plan._evaluate(options)
	return plan


func _evaluate(options: Dictionary) -> void:
	var parcel := manager.get_parcel(parcel_id)
	if parcel == null:
		_mark_stale(parcel_id)
		return
	_apply_result(parcel, _build_request(parcel, options, expected_revision, manager.get_revision()))
	_capture_gate()
	_prepared = true


## One policy call and the shared split. The approved seam is a stateless facade under
## &"lot_policy" (CR-052); a missing or older facade falls back to the pure statics,
## never to a crash.
func _apply_result(parcel: ZoneParcel, request: Dictionary) -> void:
	var result: Dictionary = {}
	var policy: Object = ServiceLocator.get_service(&"lot_policy")
	if policy != null and policy.has_method("evaluate_boundary"):
		var raw: Variant = policy.call("evaluate_boundary", after_polygon, parcel, request)
		if raw is Dictionary:
			result = raw
	if result.is_empty():
		result = BuildingLotPolicy.evaluate_boundary(after_polygon, parcel, request)
	issues = _issue_array(result.get("issues", []))
	# Lots exist only inside a zoned community (user decision 2026-12-10). Drawing a
	# lot already clips to the communities; a moved or reshaped line must not carry
	# the lot outside them either. Only enforced when the district enforces it.
	if manager != null and is_instance_valid(manager) and manager.enforce_communities \
			and after_polygon.size() >= 3 and not manager.is_inside_communities(after_polygon):
		issues.append(BuildingLotPolicy.make_issue(
			CODE_OUTSIDE_COMMUNITY,
			BuildingLotPolicy.SEVERITY_BLOCKING,
			"Lots go inside a zoned community.",
			parcel.id,
			&"parcel"
		))
	_split()


## `expected` is the revision the caller staged against and `live` is the current
## one: staging passes both, so the policy can report stale_target when they differ.
## A live refresh passes the current revision twice, because apply's guards already ran
## and a redo must not fail on the revision bump that undo itself caused.
func _build_request(
	parcel: ZoneParcel,
	options: Dictionary,
	expected: int,
	live: int
) -> Dictionary:
	var request: Dictionary = {}
	request[BuildingLotPolicy.KEY_EXPECTED_REVISION] = expected
	request[BuildingLotPolicy.KEY_PARCEL_REVISION] = live
	var supplied_rules: Variant = options.get("rules", null)
	if supplied_rules is Dictionary:
		request[BuildingLotPolicy.KEY_RULES] = supplied_rules
	var supplied_ack: Variant = options.get("acknowledged", null)
	if supplied_ack is Array:
		request[BuildingLotPolicy.KEY_ACKNOWLEDGED] = supplied_ack

	var roads: Variant = _collect_roads(parcel)
	if roads != null:
		request[BuildingLotPolicy.KEY_ROADS] = roads
	var neighbors := _collect_neighbors(parcel)
	if not neighbors.is_empty():
		request[BuildingLotPolicy.KEY_NEIGHBORS] = neighbors
	var buildings := _collect_buildings(parcel)
	if not buildings.is_empty():
		request[BuildingLotPolicy.KEY_BUILDINGS] = buildings
	return request


## Road edges near the proposed and current outline. Returns null when no road
## service can answer, so the policy skips access instead of warning about a lane
## that does not exist yet (the Wave 1 zero-road case).
func _collect_roads(parcel: ZoneParcel) -> Variant:
	var service := road_service
	if service == null or not is_instance_valid(service):
		service = RoadService
	if service == null or not service.has_method("query_edges_in_rect"):
		return null
	var rect := ZoneGeom.bounds(after_polygon)
	if not before_polygon.is_empty():
		rect = rect.merge(ZoneGeom.bounds(before_polygon))
	for footprint in _building_footprints(parcel):
		rect = rect.merge(ZoneGeom.bounds(footprint))
	rect = rect.grow(ROAD_QUERY_MARGIN)
	var edges: Variant = service.call("query_edges_in_rect", rect)
	if not (edges is Array):
		return null
	# An empty window means "no frontage nearby" only when the district has roads at
	# all. With zero roads this is the Wave 1 case, and a warning would be noise; the
	# second query runs only on that empty path, so a drag with a road nearby pays
	# nothing.
	if (edges as Array).is_empty() and service.has_method("get_segments"):
		var all_roads: Variant = service.call("get_segments")
		if all_roads is Array and (all_roads as Array).is_empty():
			return null
	return edges


## Every other lot that shares area with the new outline or with an associated
## building. Touching neighbours are excluded by parcels_in_rect (positive area).
func _collect_neighbors(parcel: ZoneParcel) -> Array:
	var out: Array = []
	var rect := ZoneGeom.bounds(after_polygon)
	for footprint in _building_footprints(parcel):
		rect = rect.merge(ZoneGeom.bounds(footprint))
	for other in manager.parcels_in_rect(rect):
		if other.id == parcel_id:
			continue
		out.append({"id": other.id, "kind": &"parcel", "polygon": other.get_polygon()})
	# A neighbouring building is physical too: a lot outline that expands under one
	# must not commit. The registry is duck-typed and absent in a zoning-only build.
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry != null and registry.has_method("overlaps_polygon"):
		var owned: Array[StringName] = parcel.get_building_ids()
		var raw: Variant = registry.call("overlaps_polygon", after_polygon)
		if raw is Array:
			for entry in raw as Array:
				var instance: Object = entry as Object
				if instance == null or not instance.has_method("get_footprint_world"):
					continue
				var instance_id := StringName(str(instance.get("id")))
				if owned.has(instance_id):
					continue
				var footprint: Variant = instance.call("get_footprint_world")
				if footprint is PackedVector2Array:
					out.append({"id": instance_id, "kind": &"building", "polygon": footprint})
	return out


## Associated buildings as {id, polygon}. The registry is a late-bound service; a
## missing one means "no geometry to re-check", never an error.
func _collect_buildings(parcel: ZoneParcel) -> Array:
	var out: Array = []
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method("get_instance"):
		return out
	for building_id in parcel.get_building_ids():
		var instance: Variant = registry.call("get_instance", building_id)
		if instance == null or not (instance is Object):
			continue
		var object: Object = instance
		if not object.has_method("get_footprint_world"):
			continue
		var footprint: Variant = object.call("get_footprint_world")
		if not (footprint is PackedVector2Array):
			continue
		var polygon: PackedVector2Array = footprint
		if polygon.size() < 3 or not Geom2D.is_simple(polygon):
			continue
		out.append({"id": building_id, "polygon": polygon})
	return out


func _building_footprints(parcel: ZoneParcel) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for row in _collect_buildings(parcel):
		var polygon: Variant = row.get("polygon")
		if polygon is PackedVector2Array:
			out.append(polygon)
	return out


# --- queries ----------------------------------------------------------------

func is_prepared() -> bool:
	return _prepared


## No blocking issue. Advisories may still be unacknowledged.
func is_valid() -> bool:
	return _prepared and blocking.is_empty()


## The composite-caller gate: blocking is empty AND every advisory is either
## acknowledged or explicitly allowed by this plan. It reports the latest evaluation,
## which is the staged one until refresh_fit() runs. apply() always re-checks live
## data, so a true here can still be refused, and a plan refused by a refresh works
## again once the world is legal.
func can_apply() -> bool:
	if not is_valid():
		return false
	return allow_advisories or unacknowledged.is_empty()


func get_reason() -> String:
	for issue in blocking:
		var reason := String(issue.get("reason", ""))
		if not reason.is_empty():
			return reason
	for issue in unacknowledged:
		var reason := String(issue.get("reason", ""))
		if not reason.is_empty():
			return reason
	for issue in advisory:
		var reason := String(issue.get("reason", ""))
		if not reason.is_empty():
			return reason
	return ""


func get_codes() -> Array[StringName]:
	var out: Array[StringName] = []
	for issue in issues:
		out.append(StringName(issue.get("code", &"")))
	return out


func has_code(code: StringName) -> bool:
	return get_codes().has(code)


## Defensive copies: the tool and the future composite command read the staged
## outlines without owning the plan's arrays.
func get_before_polygon() -> PackedVector2Array:
	return before_polygon.duplicate()


func get_after_polygon() -> PackedVector2Array:
	return after_polygon.duplicate()


func get_after_area() -> float:
	return ZoneGeom.area(after_polygon)


func get_area_delta() -> float:
	return ZoneGeom.area(after_polygon) - ZoneGeom.area(before_polygon)


## Acknowledge every advisory target currently raised for these codes. It records
## targets, not codes alone, so an advisory that appears later for a different target
## still needs its own call. A code that is not raised records nothing.
func acknowledge(codes: Array[StringName]) -> void:
	for code in codes:
		if code == &"":
			continue
		var targets := _targets_for(code)
		if targets.is_empty():
			continue
		var known: Array = _acknowledged.get(code, [])
		for target in targets:
			if not known.has(target):
				known.append(target)
		_acknowledged[code] = known
	_split()
	_capture_gate()


func get_acknowledged() -> Array[StringName]:
	var out: Array[StringName] = []
	for code in _acknowledged.keys():
		out.append(StringName(code))
	return out


func is_applied() -> bool:
	return _applied


## Re-run the policy on live data. apply() calls this immediately before the write,
## because a building move does not bump the parcel revision: a plan staged before a
## composite moved its buildings would otherwise write a boundary that puts a building
## on a neighbour lot (BC4 review D4). apply()'s staged after/before and revision guards
## still run first. A dependency that now blocks refuses the write. An advisory raised
## for a target that was not acknowledged is unacknowledged, so a strict plan waits
## for its own acknowledge()
## while a tool plan (allow_advisories) still passes. BC5.1 may call this before a
## quote to show the fresh reason.
func refresh_fit() -> bool:
	if not _prepared or manager == null or not is_instance_valid(manager):
		return false
	var parcel := manager.get_parcel(parcel_id)
	if parcel == null:
		return false
	var revision := manager.get_revision()
	_apply_result(parcel, _build_request(parcel, _staged_options, revision, revision))
	return can_apply()


# --- apply / revert ---------------------------------------------------------

## Change the live lot. No cost, no CommandStack: a caller that wants undo wraps
## this plan in a command, and a composite transaction calls it directly. The gate
## captured at staging must pass, and the live building/road/neighbour fit is
## re-checked immediately before the write.
func apply() -> bool:
	if not is_prepared or not _gate_clear or _applied:
		return false
	if manager == null or not is_instance_valid(manager):
		return false
	var parcel := manager.get_parcel(parcel_id)
	if parcel == null:
		return false
	if parcel.get_polygon() != before_polygon:
		return false
	if _first_apply and expected_revision >= 0 and manager.get_revision() != expected_revision:
		return false
	# The revision guard cannot see a building moved after staging, so the fit is
	# re-evaluated on live data here. A refusal writes nothing, which is what lets a
	# composite group roll its earlier members back cleanly.
	if not refresh_fit():
		return false
	if not manager.apply_boundary_polygon(parcel_id, after_polygon):
		return false
	_applied = true
	_first_apply = false
	expected_revision = manager.get_revision()
	return true


## Put the recorded outline back. Refuses if the lot moved again, so a stale plan
## never overwrites somebody else's edit.
func revert() -> bool:
	if not _applied:
		return false
	if manager == null or not is_instance_valid(manager):
		return false
	var parcel := manager.get_parcel(parcel_id)
	if parcel == null:
		return false
	if parcel.get_polygon() != after_polygon:
		return false
	if not manager.apply_boundary_polygon(parcel_id, before_polygon):
		return false
	_applied = false
	expected_revision = manager.get_revision()
	return true


# --- command facade ---------------------------------------------------------

## One undo entry for the tool. The command holds this plan, so redo re-applies the
## exact recorded outline rather than rebuilding it from the pointer.
func to_command() -> EditorCommand:
	return Command.new(self)


func get_description() -> String:
	var verb := "Redraw lot"
	match kind:
		KIND_MOVE:
			verb = "Move lot"
		KIND_VERTEX:
			verb = "Reshape lot corner"
		KIND_EDGE:
			verb = "Reshape lot edge"
		KIND_SET:
			verb = "Redraw lot"
	return "%s (%.0f m²)" % [verb, get_after_area()]


func to_dict() -> Dictionary:
	return {
		"kind": "parcel_boundary",
		"id": String(parcel_id),
		"edit": String(kind),
		"before": _flatten(before_polygon),
		"after": _flatten(after_polygon),
		"revision": expected_revision,
		"cost_cents": 0,
	}


## The undo/redo wrapper. It never opens a group and never commits: the stack owns
## that, so a composite lot command can hold a plan without nesting a commit.
class Command extends EditorCommand:
	var plan: ParcelBoundaryEdit = null

	func _init(p_plan: ParcelBoundaryEdit = null) -> void:
		super(&"parcel_boundary", 0)
		plan = p_plan

	func execute() -> bool:
		if plan == null:
			return false
		if plan.apply():
			return true
		var reason := plan.get_reason()
		EventBus.toast.emit(1, reason if not reason.is_empty() else "Cannot redraw this lot.")
		return false

	func undo() -> bool:
		return plan != null and plan.revert()

	func get_description() -> String:
		return plan.get_description() if plan != null else "Redraw lot"

	func to_dict() -> Dictionary:
		return plan.to_dict() if plan != null else {"kind": "parcel_boundary"}


# --- helpers ----------------------------------------------------------------

## One stale-target plan shape for both prepare() and _evaluate(): the lot
## disappeared between the caller's lookup and staging.
func _mark_stale(target: StringName) -> void:
	issues.clear()
	issues.append(BuildingLotPolicy.make_issue(
		BuildingLotPolicy.CODE_STALE_TARGET,
		BuildingLotPolicy.SEVERITY_BLOCKING,
		"The target lot is no longer available.",
		target,
		&"parcel"
	))
	_split()
	_capture_gate()


func _split() -> void:
	blocking.clear()
	advisory.clear()
	unacknowledged.clear()
	var codes := get_codes()
	for index in issues.size():
		var issue: Dictionary = issues[index]
		if StringName(issue.get("severity", BuildingLotPolicy.SEVERITY_ADVISORY)) == BuildingLotPolicy.SEVERITY_BLOCKING:
			blocking.append(issue)
		else:
			advisory.append(issue)
			if not _is_acknowledged(codes[index], StringName(issue.get("target", &""))):
				unacknowledged.append(issue)


## An acknowledgement covers one advisory target, not a whole code. A code that was
## not raised records nothing, so its later appearance still asks.
func _is_acknowledged(code: StringName, target: StringName) -> bool:
	var targets: Variant = _acknowledged.get(code, null)
	return targets is Array and (targets as Array).has(target)


func _targets_for(code: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for issue in issues:
		if StringName(issue.get("code", &"")) == code:
			out.append(StringName(issue.get("target", &"")))
	return out


## Freeze the staged gate. Called only where the staged issue set changes:
## prepare() and acknowledge(). refresh_fit() deliberately leaves it alone.
func _capture_gate() -> void:
	_gate_clear = blocking.is_empty() and (allow_advisories or unacknowledged.is_empty())


func _issue_array(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (value is Array):
		return out
	for raw in value as Array:
		if raw is Dictionary:
			var issue: Dictionary = raw
			out.append(issue.duplicate(true))
	return out


static func _flatten(points: PackedVector2Array) -> Array:
	var out: Array = []
	for point in points:
		out.append([point.x, point.y])
	return out
