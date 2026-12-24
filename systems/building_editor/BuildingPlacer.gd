class_name BuildingPlacer
extends RefCounted
## The placement pipeline from skills/05 §6. Step 1 (the ground raycast) belongs
## to the tool, which already has the hit; this class does snap, rotate, validity,
## cost and the transform the ghost is drawn at.
##
## Cost is base + grading + demolition from the *rotated* footprint, so a shell
## dropped on a slope can cost more than the same shell on the flat. Every service
## is optional: a missing registry, road network or parcel manager means "not built
## yet", never a crash.

const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const ROAD_CLEARANCE := 3.0 ## half a 6 m cross-section, metres
## Area slack for an authored site loop inside an outline, in square metres.
const SITE_CONTAINMENT_TOLERANCE_M2 := 0.01
const GRADING_CLEARANCE_PIXELS := 1.5 ## the halo's farthest pixel cell
const REASON_OK := &"ok"
## The policy's access rule is 30 m; querying wider keeps a lost frontage visible.
const ROAD_QUERY_MARGIN := 40.0
## Buildings just outside the footprint still belong in the neighbour snapshot.
const NEIGHBOR_QUERY_MARGIN := 30.0

var registry: BuildingRegistry = null
var terrain: Node = null
var roads: Node = null
var parcels: Object = null


func _init(
	p_registry: BuildingRegistry = null,
	p_terrain: Node = null,
	p_roads: Node = null,
	p_parcels: Object = null
) -> void:
	registry = p_registry if p_registry != null else ServiceLocator.get_service(&"buildings")
	terrain = p_terrain if p_terrain != null else TerrainService
	roads = p_roads if p_roads != null else RoadService
	parcels = p_parcels if p_parcels != null else ServiceLocator.get_service(&"parcels")


## Returns a placement result even when invalid, so the options bar can still show
## the price and the reason. `rotation` is radians; snapping comes from GridManager.
## `ignore_id` skips one instance's footprint: relocating a building must not veto
## the site its own body still occupies.
##
## `lot` is the optional live-lot option set (BC5.1): parcel_id, acknowledged,
## acknowledged_revision, rules, roads, driveway. When it is supplied the approved
## lot policy owns the lot checks and its result is published under "policy"; when
## it is empty this method behaves exactly as it did before Wave 5.
func compute(
	blueprint: BuildingBlueprint,
	anchor_xz: Vector2,
	rotation: float = 0.0,
	snap: bool = true,
	replace_existing: bool = false,
	ignore_id: StringName = &"",
	lot: Dictionary = {}
) -> Dictionary:
	if blueprint == null or blueprint.floors.is_empty():
		return _refuse(_blank_result(anchor_xz, rotation), &"no_blueprint", "No blueprint selected.")

	var local := local_footprint(blueprint)
	var result := _blank_result(anchor_xz, rotation)
	if local.size() < 3:
		result["cost"] = _cost(blueprint, 0, 0)
		return _refuse(result, &"no_slab", "Close the outer walls.")

	var snapped_anchor := GridManager.snap_position(anchor_xz) if snap else anchor_xz
	var snapped_rotation := GridManager.snap_angle(rotation) if snap else rotation
	var polygon := world_polygon(local, snapped_anchor, snapped_rotation)
	if polygon.size() != local.size() or not Geom2D.is_simple(polygon):
		return _refuse(result, &"geometry", "The footprint is not a valid outline.")

	var site := BuildingSitePrep.sample_site(terrain, polygon)
	var overlaps: Array[BuildingInstance] = []
	if registry != null:
		overlaps = registry.overlaps_polygon(polygon, ignore_id)
	var replaced: Array[BuildingInstance] = []
	if replace_existing:
		replaced = overlaps.duplicate()
	var grading := BuildingSitePrep.grading_fee_cents(site, polygon)
	var demolition := 0
	if replace_existing:
		demolition = BuildingSitePrep.demolition_surcharge_cents(polygon, replaced)

	var cost := _cost(blueprint, grading, demolition)
	var transform := Transform3D(
		Basis(Vector3.UP, snapped_rotation),
		Vector3(snapped_anchor.x, float(site.get("target_y", 0.0)), snapped_anchor.y)
	)
	var platform_issues: Array = []
	if PlatformSite.has_any(blueprint):
		var standing := registry.get_instance(ignore_id) if registry != null and ignore_id != &"" else null
		var ignored: Array[StringName] = [ignore_id]
		for blocker in replaced:
			ignored.append(blocker.id)
		var graded := PlatformSite.graded(blueprint, transform, {
			"terrain": terrain, "footprint": polygon, "pad_y": transform.origin.y, "moved": true, "ignore": ignored,
			"standing": standing.blueprint if standing != null else null, "lot": lot_outline(StringName(str(lot.get("parcel_id", "")))),
		})
		blueprint = graded["blueprint"]
		platform_issues = graded["issues"]
		cost = _cost(blueprint, grading + int(graded["cents"]), demolition)
		result["settled_blueprint"] = blueprint
	result["anchor"] = snapped_anchor
	result["rotation"] = snapped_rotation
	result["footprint"] = polygon
	result["transform"] = transform
	result["target_y"] = float(site.get("target_y", 0.0))
	result["site"] = site
	result["replaced"] = replaced
	result["cost"] = cost

	# 4. Validity, in the order the player is most likely to hit it.
	for point in polygon:
		if not GridManager.is_in_bounds(point):
			result["cost"] = cost
			return _refuse(result, &"bounds", "Outside the district.")
	if site.get("ok", false) and not BuildingSitePrep.slope_ok(site):
		return _refuse(result, &"steep", "Site too steep to build on.")
	if not overlaps.is_empty() and not replace_existing:
		return _refuse(result, &"overlap", "Overlaps an existing building.")
	var clearance := _grading_clearance()
	if clearance > 0.0 and registry != null:
		for piece in Geometry2D.offset_polygon(polygon, clearance):
			var expanded: PackedVector2Array = piece
			for near in registry.overlaps_polygon(expanded, ignore_id):
				if not replaced.has(near):
					return _refuse(result, &"overlap", "Too close to an existing building.")
	if _road_overlaps(polygon):
		return _refuse(result, &"road", "Too close to a road.")
	if not platform_issues.is_empty():
		result["issues"] = platform_issues
		return _refuse(result, &"ground_cut", str(platform_issues[0]["reason"]))
	# Every structure sits inside a zoned community (user decision 2026-12-10).
	if parcels != null and parcels.has_method("is_inside_communities") \
			and not bool(parcels.call("is_inside_communities", polygon)):
		return _refuse(result, &"community", "Buildings go inside a zoned community.")
	if lot.is_empty() and not (parcels is ParcelManager and parcels.enforce_communities):
		var zone_reason := _zone_refusal(snapped_anchor, blueprint)
		if not zone_reason.is_empty():
			return _refuse(result, &"zone", zone_reason)
	else:
		var parcel_id := StringName(str(lot.get("parcel_id", "")))
		var replace_ids: Array[StringName] = []
		for blocker in replaced:
			replace_ids.append(blocker.id)
		var gate_options := _lot_options(lot, ignore_id, replace_ids)
		gate_options["stands_at"] = transform
		var gate := gate_footprint(
			blueprint,
			polygon,
			parcel_id,
			_string_name_array(lot.get("acknowledged", [])),
			gate_options
		)
		result["policy"] = gate
		result["issues"] = gate.get("issues", [])
		result["can_apply"] = bool(gate.get("can_apply", true))
		# Echo the lot wiring so the command's live re-check uses the same target
		# and the same overrides the player saw on the ghost.
		result["parcel_id"] = gate.get("parcel_id", parcel_id)
		result["acknowledged"] = _string_name_array(lot.get("acknowledged", []))
		result["reason_code"] = gate.get("reason_code", &"")
		if not bool(gate.get("ok", true)):
			var blocked := _refuse(result, &"policy", str(gate.get("reason", "The lot does not allow this placement.")))
			blocked["policy"] = gate
			return blocked
		if not bool(gate.get("can_apply", true)):
			var warned := _refuse(result, &"advisory", str(gate.get("reason", "This placement has warnings to acknowledge.")))
			warned["policy"] = gate
			return warned

	var total := int(cost.get("total_cents", 0))
	var affordable := EconomyManager.can_afford(total)
	result["affordable"] = affordable
	if not affordable:
		return _refuse(result, &"unaffordable", "Not enough funds.")
	result["valid"] = true
	result["reason"] = ""
	result["reason_id"] = REASON_OK
	return result


func _blank_result(anchor_xz: Vector2, rotation: float) -> Dictionary:
	var none: Array[BuildingInstance] = []
	return {
		"valid": false,
		"reason": "",
		"reason_id": &"",
		"anchor": anchor_xz,
		"rotation": rotation,
		"footprint": PackedVector2Array(),
		"transform": Transform3D(Basis(Vector3.UP, rotation), Vector3(anchor_xz.x, 0.0, anchor_xz.y)),
		"target_y": 0.0,
		"site": {},
		"cost": {"base_cents": 0, "grading_cents": 0, "demolition_cents": 0, "total_cents": 0},
		"affordable": false,
		"replaced": none,
	}


func _refuse(result: Dictionary, reason_id: StringName, reason: String) -> Dictionary:
	result["valid"] = false
	result["reason_id"] = reason_id
	result["reason"] = reason
	result["affordable"] = EconomyManager.can_afford(int((result.get("cost", {}) as Dictionary).get("total_cents", 0)))
	return result


func _cost(blueprint: BuildingBlueprint, grading: int, demolition: int) -> Dictionary:
	var base := blueprint.calculate_base_cost()
	return {
		"base_cents": base,
		"grading_cents": grading,
		"demolition_cents": demolition,
		"total_cents": base + grading + demolition,
	}


## Geometry-only sample for a caller that prices or gates a proposal: snap,
## footprint polygon, site sample and the transform the ghost is drawn at. No
## validity, no overlap query, no cost. BC5.1's quote uses it; compute() keeps its
## own result shape.
func sample(
	blueprint: BuildingBlueprint,
	anchor_xz: Vector2,
	rotation: float = 0.0,
	snap: bool = true
) -> Dictionary:
	var out := {
		"ok": false,
		"polygon": PackedVector2Array(),
		"transform": Transform3D(Basis(Vector3.UP, rotation), Vector3(anchor_xz.x, 0.0, anchor_xz.y)),
		"target_y": 0.0,
		"site": {},
		"anchor": anchor_xz,
		"rotation": rotation,
	}
	if blueprint == null or blueprint.floors.is_empty():
		return out
	var local := local_footprint(blueprint)
	if local.size() < 3:
		return out
	var snapped_anchor := GridManager.snap_position(anchor_xz) if snap else anchor_xz
	var snapped_rotation := GridManager.snap_angle(rotation) if snap else rotation
	var polygon := world_polygon(local, snapped_anchor, snapped_rotation)
	if polygon.size() != local.size() or not Geom2D.is_simple(polygon):
		return out
	var site := BuildingSitePrep.sample_site(terrain, polygon)
	var target_y := float(site.get("target_y", 0.0))
	out["ok"] = true
	out["polygon"] = polygon
	out["anchor"] = snapped_anchor
	out["rotation"] = snapped_rotation
	out["target_y"] = target_y
	out["site"] = site
	out["transform"] = Transform3D(
		Basis(Vector3.UP, snapped_rotation),
		Vector3(snapped_anchor.x, target_y, snapped_anchor.y)
	)
	return out


## CP4.3: the rotation a community lot gives a fresh ghost — front to the frontage,
## garage door to the alley or the side street. One owner (LotAccessOrientation) so
## the tool, the lot policy and automatic growth cannot disagree.
static func orientation_for(blueprint: BuildingBlueprint, parcel: ZoneParcel) -> Dictionary:
	return LotAccessOrientation.orient(parcel, blueprint)


## Blueprint-space footprint moved so its centroid is the origin. Public so a
## quote, a ghost and a command all derive the same polygon.
static func local_footprint(blueprint: BuildingBlueprint) -> PackedVector2Array:
	var out := PackedVector2Array()
	if blueprint == null:
		return out
	var polygon := blueprint.compute_footprint_polygon()
	var centroid := blueprint.footprint_centroid()
	for point in polygon:
		out.append(point - centroid)
	return out


static func world_polygon(local: PackedVector2Array, anchor: Vector2, rotation: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in local:
		var rotated := Basis(Vector3.UP, rotation) * Vector3(point.x, 0.0, point.y)
		out.append(anchor + Vector2(rotated.x, rotated.z))
	return out


## The blueprint's authored site work in world space under one instance transform.
## The plan-space loops come from the growth policy's own
## site_polygons_from_blueprint(), so a quote, a growth plan and the rendered
## instance describe one set of pads. Returns an empty list for a shell with no
## site items, which leaves every site-less placement unchanged.
static func world_site_polygons(
	blueprint: BuildingBlueprint,
	xform: Transform3D
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if blueprint == null:
		return out
	var centroid := blueprint.footprint_centroid()
	for site in DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(blueprint):
		var polygon := PackedVector2Array()
		for point in site:
			var rotated := xform.basis * Vector3(point.x - centroid.x, 0.0, point.y - centroid.y)
			polygon.append(Vector2(xform.origin.x + rotated.x, xform.origin.z + rotated.z))
		if polygon.size() >= 3:
			out.append(polygon)
	return out


## One outline for a policy that reads a single site polygon: the piece itself, a
## merged loop when the pieces touch, or the largest piece when they stay apart.
## This is the same rule the growth plan applies to its site field, so a quote and
## a plan never describe two different shapes.
static func combined_site_polygon(polygons: Array[PackedVector2Array]) -> PackedVector2Array:
	if polygons.is_empty():
		return PackedVector2Array()
	if polygons.size() == 1:
		return polygons[0]
	var merged := SiteGeom.union(polygons)
	if merged.size() == 1:
		return merged[0]
	var largest := PackedVector2Array()
	var best_area := 0.0
	for piece in merged:
		var value := absf(Geom2D.signed_area(piece))
		if value > best_area:
			best_area = value
			largest = piece
	return largest


## True when every authored site loop lies inside `outline`, by the same area
## coverage test the lot policy applies: area slack only, never a hull. A staged
## boundary is not the live outline yet, so the quote checks the shape the edit
## will leave before the boundary policy writes it (BC6 F5 review pass).
static func site_inside_outline(
	site_polygons: Array[PackedVector2Array],
	outline: PackedVector2Array
) -> bool:
	if outline.size() < 3:
		return true
	for polygon in site_polygons:
		if polygon.size() < 3:
			continue
		var area := absf(Geom2D.signed_area(polygon))
		if area <= SITE_CONTAINMENT_TOLERANCE_M2:
			continue
		var covered := 0.0
		for raw in Geometry2D.intersect_polygons(Geom2D.to_ccw(polygon), Geom2D.to_ccw(outline)):
			var piece: PackedVector2Array = raw
			covered += maxf(0.0, Geom2D.signed_area(piece))
		if area - covered > SITE_CONTAINMENT_TOLERANCE_M2:
			return false
	return true


# --- live-lot gate (BC5.1) ----------------------------------------------------

## Evaluate the approved lot policy over one world-space footprint. Pure: it reads
## the lot, the road snapshot and the neighbour snapshot and writes nothing. The
## result is the policy's own shape plus `parcel_id`, `parcel_revision`, `stale`,
## `reason` and `reason_code`, so a ghost, a quote and a command read one record.
##
## Options: rules, roads (snapshot; an empty array means "no roads"), driveway,
## road_service, expected_parcel_revision, ignore_id, replace_ids (shells this
## proposal demolishes, so they are not reported as blocking neighbours), stands_at (the
## building's transform: its decks and porches have to fit the lot as well).
func gate_footprint(
	blueprint: BuildingBlueprint,
	polygon: PackedVector2Array,
	parcel_id: StringName = &"",
	acknowledged: Array[StringName] = [],
	options: Dictionary = {}
) -> Dictionary:
	var result := {
		"ok": true,
		"can_apply": true,
		"issues": [],
		"blocking": [],
		"advisory": [],
		"unacknowledged": [],
		"codes": [],
		"parcel_id": parcel_id,
		"parcel_revision": -1,
		"stale": false,
		"reason": "",
		"reason_code": &"",
	}
	if blueprint == null:
		return _gate_fail(result, &"no_blueprint", "No blueprint selected.")
	if polygon.size() < 3 or not Geom2D.is_simple(polygon):
		return _gate_fail(result, BuildingLotPolicy.CODE_INVALID_GEOMETRY, "The footprint is not a valid outline.")

	var lot := _resolve_lot(parcel_id, polygon)
	if lot == null:
		# No lot manager at all is "not built yet". A named lot that is gone is stale.
		if parcels != null and parcel_id != &"":
			result["stale"] = true
			return _gate_fail(result, BuildingLotPolicy.CODE_STALE_TARGET, "The target lot is no longer available.")
		if parcels == null and GridManager.lot_size == Vector2.ZERO:
			return result
		return _gate_fail(result, BuildingLotPolicy.CODE_STALE_TARGET, "Choose a vacant lot inside a community.")
	if parcels is ParcelManager and parcels.enforce_communities:
		if not parcels.accepts_site(lot):
			return _gate_fail(result, &"community", "The lot must be inside one community.")
		if not ParcelManager.contains_outline(lot.get_polygon(), polygon):
			return _gate_fail(result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL, "The whole design must fit on this lot.")
		var own := _property_ids(options)
		for occupant in lot.building_ids:
			if not own.has(occupant):
				return _gate_fail(result, &"occupied", "Select this lot and choose Edit, or use a vacant lot.")
	result["parcel_id"] = lot.id if lot != null else &""
	# The lot's own counter, not the manager-wide one: a quote stamps the lot it
	# targets, so another lot's edit must not make this proposal stale (BC6 F2).
	result["parcel_revision"] = _parcel_revision(lot.id) if lot != null else -1

	var request: Dictionary = {}

	request[BuildingLotPolicy.KEY_USE_TAG] = blueprint.use_tag
	request[BuildingLotPolicy.KEY_HEIGHT_M] = blueprint.total_height()
	if options.get("rules", null) is Dictionary:
		request[BuildingLotPolicy.KEY_RULES] = options.get("rules")
	var expected := int(options.get("expected_parcel_revision", -1))
	if expected >= 0:
		request[BuildingLotPolicy.KEY_EXPECTED_REVISION] = expected
		request[BuildingLotPolicy.KEY_PARCEL_REVISION] = result["parcel_revision"]
		if expected != int(result["parcel_revision"]):
			result["stale"] = true
	var roads: Variant = _policy_roads(polygon, options)
	if roads != null:
		request[BuildingLotPolicy.KEY_ROADS] = roads
	var neighbors := _policy_neighbors(polygon, result["parcel_id"], options)
	if not neighbors.is_empty():
		request[BuildingLotPolicy.KEY_NEIGHBORS] = neighbors
	if options.has("driveway"):
		request[BuildingLotPolicy.KEY_DRIVEWAY] = options.get("driveway")
	request[BuildingLotPolicy.KEY_ACKNOWLEDGED] = acknowledged
	var ignore := StringName(str(options.get("ignore_id", "")))
	if ignore != &"":
		request[BuildingLotPolicy.KEY_IGNORE_IDS] = [ignore]

	var shells: Array[PackedVector2Array] = [Geom2D.to_ccw(polygon)]
	var site := PackedVector2Array()
	var site_value: Variant = options.get("site_polygon", PackedVector2Array())
	if site_value is PackedVector2Array and (site_value as PackedVector2Array).size() >= 3:
		site = site_value as PackedVector2Array
	var evaluated := _evaluate_policy(shells, request, lot, site)
	result["ok"] = bool(evaluated.get("ok", true))
	result["can_apply"] = bool(evaluated.get("can_apply", true))
	result["issues"] = evaluated.get("issues", [])
	result["blocking"] = evaluated.get("blocking", [])
	result["advisory"] = evaluated.get("advisory", [])
	result["unacknowledged"] = evaluated.get("unacknowledged", [])
	result["codes"] = evaluated.get("codes", [])
	if options.get("stands_at") is Transform3D:
		for issue in PlatformSite.lot_issues(blueprint, options["stands_at"], lot.get_polygon() if lot != null else PackedVector2Array()):
			for key: String in ["issues", "blocking"]:
				result[key] = (result[key] as Array).duplicate()
				(result[key] as Array).append(issue)
			result["ok"] = false
			result["can_apply"] = false
	if not bool(result["ok"]):
		result["reason"] = _first_issue_reason(result["blocking"])
		result["reason_code"] = _first_issue_code(result["blocking"])
	elif not bool(result["can_apply"]):
		result["reason"] = _first_issue_reason(result["unacknowledged"])
		result["reason_code"] = _first_issue_code(result["unacknowledged"])
	return result


## The outline of a lot, or an empty one when there is none.
func lot_outline(parcel_id: StringName) -> PackedVector2Array:
	var lot: Variant = parcels.call("get_parcel", parcel_id) if parcels != null and parcel_id != &"" and parcels.has_method("get_parcel") else null
	return (lot as ZoneParcel).get_polygon() if lot is ZoneParcel else PackedVector2Array()


func _resolve_lot(parcel_id: StringName, polygon: PackedVector2Array) -> ZoneParcel:
	if parcels == null:
		return null
	if parcel_id != &"" and parcels.has_method("get_parcel"):
		var stored: Variant = parcels.call("get_parcel", parcel_id)
		return stored as ZoneParcel if stored is ZoneParcel else null
	if not parcels.has_method("parcel_at") or polygon.size() < 3:
		return null
	var centroid := Vector2.ZERO
	for point in polygon:
		centroid += point
	centroid /= float(polygon.size())
	var found: Variant = parcels.call("parcel_at", centroid)
	return found as ZoneParcel if found is ZoneParcel else null


## The revision of the named lot when the manager tracks one; otherwise the
## manager-wide counter, so a simple test double keeps its old answer.
func _parcel_revision(lot_id: StringName = &"") -> int:
	if lot_id != &"" and parcels != null and parcels.has_method("get_parcel_revision"):
		return int(parcels.call("get_parcel_revision", lot_id))
	if parcels != null and parcels.has_method("get_revision"):
		return int(parcels.call("get_revision"))
	return -1


## The road snapshot the policy reads: a supplied array wins, then the live road
## service. Null means "no snapshot", so access checks are skipped instead of
## warning about a district that has no roads yet.
func _policy_roads(polygon: PackedVector2Array, options: Dictionary) -> Variant:
	if options.has("roads"):
		var supplied: Variant = options.get("roads")
		return supplied if supplied is Array else []
	var service: Object = options.get("road_service", null)
	if service == null or not is_instance_valid(service):
		service = roads
	if service == null or not service.has_method("query_edges_in_rect"):
		return null
	var edges: Variant = service.call("query_edges_in_rect", _bounds_of(polygon).grow(ROAD_QUERY_MARGIN))
	if not (edges is Array):
		return null
	if (edges as Array).is_empty() and service.has_method("get_segments"):
		var all_roads: Variant = service.call("get_segments")
		if all_roads is Array and (all_roads as Array).is_empty():
			return null
	return edges


## The buildings that share the lot with this proposal by right: the building itself
## and the rest of its property (CR-094).
func _property_ids(options: Dictionary) -> Array[StringName]:
	var out := _string_name_array(options.get("property_ids", []))
	var ignore := StringName(str(options.get("ignore_id", "")))
	if ignore != &"":
		out.append(ignore)
		if registry != null and registry.has_method("get_property"):
			for member in registry.get_property(ignore):
				out.append(member.id)
	return out


func _policy_neighbors(polygon: PackedVector2Array, lot_id: StringName, options: Dictionary) -> Array:
	var out: Array = []
	var rect := _bounds_of(polygon).grow(NEIGHBOR_QUERY_MARGIN)
	if parcels != null and parcels.has_method("parcels_in_rect"):
		var near: Variant = parcels.call("parcels_in_rect", rect)
		if near is Array:
			for entry in near as Array:
				if not (entry is Object):
					continue
				var other: Object = entry
				if not other.has_method("get_polygon"):
					continue
				var other_id := StringName(str(other.get("id")))
				if other_id == lot_id:
					continue
				var other_polygon: Variant = other.call("get_polygon")
				if other_polygon is PackedVector2Array:
					out.append({"id": other_id, "kind": &"parcel", "polygon": other_polygon})
	if registry != null and registry.has_method("overlaps_polygon"):
		var ignore := StringName(str(options.get("ignore_id", "")))
		var replaced := _string_name_array(options.get("replace_ids", []))
		var found: Variant = registry.call("overlaps_polygon", ZoneGeom.rect_polygon(rect))
		if found is Array:
			for entry in found as Array:
				if not (entry is Object):
					continue
				var instance_object: Object = entry
				if not instance_object.has_method("get_footprint_world"):
					continue
				var instance_id := StringName(str(instance_object.get("id")))
				if instance_id == ignore or replaced.has(instance_id):
					continue
				var footprint: Variant = instance_object.call("get_footprint_world")
				if footprint is PackedVector2Array:
					out.append({"id": instance_id, "kind": &"building", "polygon": footprint})
	return out


## The approved seam is the stateless lot-policy facade (CR-052); a missing or older
## facade falls back to the pure statics, never to a crash.
func _evaluate_policy(
	shells: Array[PackedVector2Array],
	request: Dictionary,
	lot: ZoneParcel,
	site: PackedVector2Array = PackedVector2Array()
) -> Dictionary:
	var policy: Object = ServiceLocator.get_service(&"lot_policy")
	if policy != null and policy.has_method("evaluate"):
		var raw: Variant = policy.call("evaluate", shells, site, lot, request)
		if raw is Dictionary:
			return raw
	return BuildingLotPolicy.evaluate(shells, site, lot, request)


func _lot_options(
	lot: Dictionary,
	ignore_id: StringName,
	replace_ids: Array[StringName] = []
) -> Dictionary:
	var options := {}
	for key in ["rules", "roads", "driveway", "road_service", "expected_parcel_revision"]:
		if lot.has(key):
			options[key] = lot.get(key)
	if ignore_id != &"":
		options["ignore_id"] = ignore_id
	if not replace_ids.is_empty():
		options["replace_ids"] = replace_ids
	return options


static func _gate_fail(result: Dictionary, code: StringName, reason: String) -> Dictionary:
	result["ok"] = false
	result["can_apply"] = false
	result["reason_code"] = code
	result["reason"] = reason
	var issue := {"code": code, "severity": &"blocking", "reason": reason, "target": result.get("parcel_id", &"")}
	result["issues"] = [issue]
	result["blocking"] = [issue]
	result["codes"] = [code]
	return result


static func _first_issue_reason(issues: Variant) -> String:
	if issues is Array:
		for raw in issues as Array:
			if raw is Dictionary:
				var text := str((raw as Dictionary).get("reason", ""))
				if not text.is_empty():
					return text
	return ""


static func _first_issue_code(issues: Variant) -> StringName:
	if issues is Array:
		for raw in issues as Array:
			if raw is Dictionary:
				var code := StringName(str((raw as Dictionary).get("code", "")))
				if code != &"":
					return code
	return &""


static func _string_name_array(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not (value is Array):
		return out
	for raw in value as Array:
		var name := StringName(str(raw))
		if name != &"" and not out.has(name):
			out.append(name)
	return out


## The grading halo reaches one terrain pixel past a footprint (TerrainService
## levels the pixels feeding each billed sample). A neighbour inside that halo
## would have part of its pad re-levelled to this site's target, so refuse it.
func _grading_clearance() -> float:
	if terrain == null or not terrain.has_method("get_canvas"):
		return 0.0
	var canvas: Variant = terrain.call("get_canvas")
	if not (canvas is TerrainCanvas):
		return 0.0
	return (canvas as TerrainCanvas).get_pixel_spacing() * GRADING_CLEARANCE_PIXELS


func _road_overlaps(polygon: PackedVector2Array) -> bool:
	if roads == null or not roads.has_method("query_edges_in_rect"):
		return false
	var bounds := _bounds_of(polygon).grow(ROAD_CLEARANCE)
	var edges: Array = roads.call("query_edges_in_rect", bounds)
	for edge in edges:
		if not (edge is Dictionary):
			continue
		var a: Vector2 = edge.get("a", Vector2.ZERO)
		var b: Vector2 = edge.get("b", Vector2.ZERO)
		for i in 9:
			if Geom2D.point_in_polygon(a.lerp(b, float(i) / 8.0), polygon):
				return true
		for point in polygon:
			var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
			if point.distance_to(closest) < ROAD_CLEARANCE:
				return true
	return false


## Duck-typed: a ParcelManager that does not exist yet allows everything. One that
## does can veto on zone use without this lane importing it.
func _zone_refusal(anchor: Vector2, blueprint: BuildingBlueprint) -> String:
	if parcels == null:
		return ""
	if not parcels.has_method("get_zone_at") or not parcels.has_method("zone_allows_use"):
		return ""
	var zone: Variant = parcels.call("get_zone_at", anchor)
	if zone == null:
		return ""
	if bool(parcels.call("zone_allows_use", zone, blueprint.use_tag)):
		return ""
	return "This parcel does not allow a %s building." % String(blueprint.use_tag)


static func _bounds_of(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)
