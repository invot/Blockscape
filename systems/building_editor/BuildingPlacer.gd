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

const ROAD_CLEARANCE := 3.0 ## half a 6 m cross-section, metres
const GRADING_CLEARANCE_PIXELS := 1.5 ## the halo's farthest pixel cell
const REASON_OK := &"ok"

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
func compute(
	blueprint: BuildingBlueprint,
	anchor_xz: Vector2,
	rotation: float = 0.0,
	snap: bool = true,
	replace_existing: bool = false,
	ignore_id: StringName = &""
) -> Dictionary:
	if blueprint == null or blueprint.floors.is_empty():
		return _refuse(_blank_result(anchor_xz, rotation), &"no_blueprint", "No blueprint selected.")

	var local := _local_footprint(blueprint)
	var result := _blank_result(anchor_xz, rotation)
	if local.size() < 3:
		result["cost"] = _cost(blueprint, 0, 0)
		return _refuse(result, &"no_slab", "Close the outer walls.")

	var snapped_anchor := GridManager.snap_position(anchor_xz) if snap else anchor_xz
	var snapped_rotation := GridManager.snap_angle(rotation) if snap else rotation
	var polygon := _world_polygon(local, snapped_anchor, snapped_rotation)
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
	var zone_reason := _zone_refusal(snapped_anchor, blueprint)
	if not zone_reason.is_empty():
		return _refuse(result, &"zone", zone_reason)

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


func _local_footprint(blueprint: BuildingBlueprint) -> PackedVector2Array:
	var polygon := blueprint.compute_footprint_polygon()
	var centroid := blueprint.footprint_centroid()
	var out := PackedVector2Array()
	for point in polygon:
		out.append(point - centroid)
	return out


func _world_polygon(local: PackedVector2Array, anchor: Vector2, rotation: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in local:
		var rotated := Basis(Vector3.UP, rotation) * Vector3(point.x, 0.0, point.y)
		out.append(anchor + Vector2(rotated.x, rotated.z))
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
