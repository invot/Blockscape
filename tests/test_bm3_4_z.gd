extends "res://tests/TestCase.gd"
## BM3.4: one lot, one main building and the garages and sheds that depend on it.

const Rules := preload("res://systems/zoning/build_mode/bm3_4_z/PropertyLotRules.gd")


## A placed building with a drawn footprint instead of a design.
class Standing extends BuildingInstance:
	var footprint := PackedVector2Array()

	func get_footprint_world() -> PackedVector2Array:
		return footprint

	func get_aabb() -> Rect2:
		return ZoneGeom.bounds(footprint)


class FakeBuildings extends RefCounted:
	var rows: Dictionary = {}

	func put(id: StringName, footprint: PackedVector2Array, primary: StringName = &"") -> Standing:
		var out := Standing.new()
		out.id = id
		out.primary_id = primary
		out.footprint = footprint
		rows[id] = out
		return out

	func get_all() -> Array:
		return rows.values()

	func get_instance(id: StringName) -> Object:
		return rows.get(id)

	func query_aabb(rect: Rect2) -> Array:
		return rows.values().filter(func(row: Standing) -> bool: return rect.intersects(ZoneGeom.bounds(row.footprint)))


func _rect(x: float, z: float, w: float, d: float) -> PackedVector2Array:
	return ZoneGeom.rect_polygon(Rect2(x, z, w, d))


func _lot(points: PackedVector2Array = _rect(0, 0, 30, 30), id: StringName = &"lot_a") -> ZoneParcel:
	var lot := ZoneParcel.new()
	lot.id = id
	check_true(lot.assign_polygon(points), "fixture lot")
	return lot


func _pieces(polygons: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	out.assign(polygons)
	return out


func _house(polygons: Array = [_rect(8, 4, 12, 10)], id: StringName = &"house") -> Dictionary:
	return {"id": id, "primary_id": &"", "polygons": _pieces(polygons), "use_tag": &"residential", "height_m": 6.0}


func _extra(polygon: PackedVector2Array, id: StringName = &"garage", label: String = "garage") -> Dictionary:
	return {"id": id, "primary_id": &"house", "polygons": _pieces([polygon]), "use_tag": &"residential",
		"height_m": 3.0, "label": label}


func _judge(rows: Array, request: Dictionary = {}, lot: ZoneParcel = null, site := PackedVector2Array()) -> Dictionary:
	return BuildingLotPolicy.evaluate_property(_rows(rows), site, lot if lot != null else _lot(), request)


func _rows(rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(rows)
	return out


func _find(result: Dictionary, code: StringName, structure: StringName = &"house") -> Dictionary:
	for issue: Dictionary in result["issues"]:
		if issue["code"] == code and issue["structure"] == structure:
			return issue
	return {}


func _blocks(result: Dictionary, code: StringName, structure: StringName) -> bool:
	return not bool(result["ok"]) and _find(result, code, structure).get("severity") == &"blocking"


# --- one building behaves as before -------------------------------------------


func test_a_single_building_gets_the_same_answers_as_before() -> void:
	var road := {"segment_id": &"seg", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1, "half_width": 4.0}
	var shells: Array = [
		_rect(8, 4, 12, 10), _rect(-3, 4, 12, 10), _rect(8, -3, 12, 10), _rect(0.5, 4, 12, 10),
		_rect(25, 4, 12, 10), PackedVector2Array([Vector2.ZERO, Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)]),
		_rect(-9000, 0, 5, 5),
	]
	var requests: Array[Dictionary] = [
		{}, {"roads": []}, {"roads": [road]},
		{"rules": {"setback_m": 2.0, "max_height_m": 5.0}, "roads": [road], "acknowledged": [&"height_limit"]},
		{"neighbors": [{"id": &"lot_b", "kind": &"parcel", "polygon": _rect(30, 0, 30, 30)}]},
		{"expected_parcel_revision": 1, "parcel_revision": 2},
		{"driveway": _rect(10, 0, 3, 4), "roads": [road]},
	]
	for shell: PackedVector2Array in shells:
		for request in requests:
			for site: PackedVector2Array in [PackedVector2Array(), _rect(6, 2, 16, 14), _rect(20, 20, 16, 5)]:
				var plain := request.duplicate()
				plain["use_tag"] = &"residential"
				plain["height_m"] = 6.0
				var old := BuildingLotPolicy.evaluate(_pieces([shell]), site, _lot(), plain)
				var new := _judge([_house([shell])], request, null, site)
				var old_codes: Array = _unique(old["codes"])
				check_eq(_unique(new["codes"]), old_codes, "same codes")
				check_eq([new["ok"], new["can_apply"], new["strict_eligible"]],
					[old["ok"], old["can_apply"], old["strict_eligible"]], "same verdict for %s" % [old_codes])


func _unique(codes: Array) -> Array:
	var out: Array = []
	for code: StringName in codes:
		if not out.has(String(code)):
			out.append(String(code))
	out.sort()
	return out


# --- acceptance cases ---------------------------------------------------------


func test_a_detached_garage_fits_beside_its_house() -> void:
	var result := _judge([_house(), _extra(_rect(22, 4, 6, 7))])
	check_true(result["strict_eligible"], "nothing to report: %s" % [result["codes"]])
	check_eq(result["primary_id"], &"house", "the house is the main building")
	check_eq(result["accessory_ids"], [&"garage"] as Array[StringName], "the garage depends on it")
	check_eq(result["occupied_ids"], [&"house"] as Array[StringName], "one household address")
	check_true(_judge([_house(), _extra(_rect(20, 4, 6, 7))])["ok"], "touching walls are fine")
	check_true(_judge([_extra(_rect(22, 4, 6, 7)), _house()])["ok"], "row order does not matter")


func test_an_overlapping_shed_is_refused() -> void:
	var result := _judge([_house(), _extra(_rect(18, 12, 4, 4), &"shed", "shed")])
	check_true(_blocks(result, Rules.CODE_OVERLAPS_OWN_BUILDING, &"shed"), "blocked at the shed")
	var issue := _find(result, Rules.CODE_OVERLAPS_OWN_BUILDING, &"shed")
	check_eq(issue.get("target"), &"house", "names what is in the way")
	check_eq(issue.get("reason"), "The shed overlaps the main building. Move it apart, or join it as a wing.", "reason")
	result = _judge([_house(), _extra(_rect(22, 4, 6, 7)), _extra(_rect(22, 10, 4, 4), &"shed", "shed")])
	check_eq(_find(result, Rules.CODE_OVERLAPS_OWN_BUILDING, &"shed").get("reason"),
		"The shed overlaps the garage. Move it apart.", "two outbuildings")


func test_a_courtyard_is_free_ground() -> void:
	var ring := _house([_rect(4, 4, 20, 20)])
	var shed := _extra(_rect(12, 12, 4, 4), &"shed", "shed")
	check_true(_blocks(_judge([ring, shed]), Rules.CODE_OVERLAPS_OWN_BUILDING, &"shed"), "a solid block has no room")
	ring["holes"] = _pieces([_rect(10, 10, 8, 8)])
	check_true(_judge([ring, shed])["strict_eligible"], "a shed stands in the courtyard")
	shed["polygons"] = _pieces([_rect(16, 12, 4, 4)])
	check_true(_blocks(_judge([ring, shed]), Rules.CODE_OVERLAPS_OWN_BUILDING, &"shed"), "but not in its wall")
	var wings := _house([_rect(4, 4, 20, 6), _rect(4, 18, 20, 6), _rect(4, 10, 6, 8), _rect(18, 10, 6, 8)])
	shed["polygons"] = _pieces([_rect(12, 12, 4, 4)])
	check_true(_judge([wings, shed])["strict_eligible"], "four wings leave the same room")
	# Two rings round one open centre: their holes overlap, and count once.
	var inner := _extra(_rect(11, 11, 6, 6), &"shed", "shed")
	inner["holes"] = _pieces([_rect(12, 12, 4, 4)])
	check_true(_judge([ring, inner])["ok"], "a ring inside the courtyard")
	inner["polygons"] = _pieces([_rect(9, 11, 8, 6)])
	check_true(_blocks(_judge([ring, inner]), Rules.CODE_OVERLAPS_OWN_BUILDING, &"shed"), "1 m into the wall")


func test_leaving_the_lot_is_refused_and_takes_no_second_lot() -> void:
	var garage := _extra(_rect(27, 4, 6, 7))
	var request := {"neighbors": [{"id": &"lot_b", "kind": &"parcel", "polygon": _rect(30, 0, 30, 30)}]}
	var result := _judge([_house(), garage], request)
	check_true(_blocks(result, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL, &"garage"), "crosses the next lot")
	check_eq(_find(result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL, &"garage").get("reason"),
		"The garage is outside the lot.", "says which one")
	check_true(_find(result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL, &"house").is_empty(), "the house is fine")
	check_true(_blocks(_judge([_house(), garage], {"acknowledged": [&"outside_parcel"]}),
		BuildingLotPolicy.CODE_OUTSIDE_PARCEL, &"garage"), "no override on empty land either")
	garage = _extra(_rect(40, 4, 6, 7))
	garage["parcel_id"] = &"lot_b"
	check_true(_blocks(_judge([_house(), garage]), Rules.CODE_OTHER_LOT, &"garage"), "a garage on another lot")
	var out := _house([_rect(20, 4, 12, 10)])
	check_true(_judge([out])["ok"], "an overhanging house stays a warning outside a community")
	check_true(_blocks(_judge([out], {"strict_containment": true}), BuildingLotPolicy.CODE_OUTSIDE_PARCEL, &"house"),
		"and blocks inside one")


func test_a_separately_occupied_building_needs_its_own_lot() -> void:
	var second := _house([_rect(22, 4, 6, 7)], &"cottage")
	var result := _judge([_house(), second])
	check_true(_blocks(result, Rules.CODE_NEEDS_OWN_LOT, &"cottage"), "a second main building")
	check_true(_find(result, Rules.CODE_NEEDS_OWN_LOT, &"house").is_empty(), "the first keeps its lot")
	var flat := _extra(_rect(22, 4, 6, 7), &"flat", "studio")
	check_true(_judge([_house(), flat])["ok"], "a studio of the house")
	flat["occupied"] = true
	result = _judge([_house(), flat], {"acknowledged": [Rules.CODE_NEEDS_OWN_LOT]})
	check_true(_blocks(result, Rules.CODE_NEEDS_OWN_LOT, &"flat"), "let on its own it is a second household")
	check_eq(result["occupied_ids"], [&"house", &"flat"] as Array[StringName], "and is never counted silently")


func test_removing_the_primary() -> void:
	var garage := _extra(_rect(22, 4, 6, 7))
	var shed := _extra(_rect(2, 20, 4, 4), &"shed", "shed")
	var rows := _rows([_house(), garage, shed])
	var result := _judge([garage, shed])
	check_true(_blocks(result, Rules.CODE_MISSING_PRIMARY, &"garage"), "the garage cannot stay alone")
	check_true(_blocks(result, Rules.CODE_MISSING_PRIMARY, &"shed"), "nor the shed")
	check_eq(result["primary_id"], &"", "and does not become the house")
	check_eq(result["occupied_ids"], [] as Array[StringName], "nobody lives there")
	check_eq(BuildingLotPolicy.removal_group(rows, &"house"), [&"garage", &"shed", &"house"] as Array[StringName], "all go, house last")
	check_eq(BuildingLotPolicy.removal_group(rows, &"shed"), [&"shed"] as Array[StringName], "a shed goes alone")
	check_eq(BuildingLotPolicy.removal_group(rows, &"gone"), [] as Array[StringName], "an unknown id takes nothing")
	check_true(_judge([])["ok"], "an empty lot is valid")


func test_ownership_alone() -> void:
	var ok := _rows([{"id": &"a", "primary_id": &"b"}, {"id": &"b"}])
	check_true(BuildingLotPolicy.check_ownership(ok).is_empty(), "any order, no geometry")
	for bad: Array in [
		[{"id": &"a"}, {"id": &"b"}],
		[{"id": &"a"}, {"id": &"b", "primary_id": &"a"}, {"id": &"c", "primary_id": &"b"}],
		[{"id": &"a", "primary_id": &"a"}],
		[{"id": &"a"}, {"id": &"a", "primary_id": &"a"}],
		[{"id": &""}],
		[{"id": &"a"}, {"id": &"b", "primary_id": &"elsewhere"}],
	]:
		check_eq(BuildingLotPolicy.check_ownership(_rows(bad)).size(), 1, "one refusal: %s" % [bad])


# --- rules per structure ------------------------------------------------------


func test_setback_height_and_use_name_the_structure() -> void:
	var garage := _extra(_rect(23.5, 4, 6, 7))
	garage["height_m"] = 5.0
	var rules := {"setback_m": 2.0, "max_height_m": 8.0}
	var result := _judge([_house(), garage], {"rules": rules})
	check_true(result["ok"] and not result["can_apply"], "a setback is a warning")
	check_eq(result["codes"], [BuildingLotPolicy.CODE_SETBACK_OVERHANG] as Array[StringName], "only that")
	check_false(_find(result, BuildingLotPolicy.CODE_SETBACK_OVERHANG, &"garage").is_empty(), "about the garage")
	rules["accessory_setback_m"] = 0.5
	check_true(_judge([_house(), garage], {"rules": rules})["strict_eligible"], "outbuildings may stand closer")
	rules["accessory_max_height_m"] = 4.0
	result = _judge([_house(), garage], {"rules": rules})
	check_false(_find(result, BuildingLotPolicy.CODE_HEIGHT_LIMIT, &"garage").is_empty(), "too tall for an outbuilding")
	check_true(_find(result, BuildingLotPolicy.CODE_HEIGHT_LIMIT, &"house").is_empty(), "the house is not one")
	garage = _extra(_rect(2, 15, 14, 14))
	garage["use_tag"] = &"industrial"
	result = _judge([_house(), garage])
	check_true(result["ok"], "warnings only")
	check_eq(_unique(result["codes"]), ["accessory_too_large", "accessory_use", "zone_mismatch"], "size, use and zone")
	check_true(_judge([_house(), garage], {"acknowledged": result["codes"]})["can_apply"], "which the player may accept")


func test_access_is_judged_for_the_whole_lot() -> void:
	var road := {"segment_id": &"seg", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1, "half_width": 4.0}
	var deep := _lot(_rect(0, 0, 30, 60))
	var shed := _extra(_rect(10, 50, 4, 4), &"shed", "shed")
	check_true(_judge([_house(), shed], {"roads": [road]}, deep)["strict_eligible"], "a shed 50 m back needs no street")
	var result := _judge([_house([_rect(8, 40, 12, 10)]), shed], {"roads": [road]}, deep)
	check_eq(result["codes"], [&"no_site_access"] as Array[StringName], "one access warning for the lot")
	check_true(_find(result, BuildingLotPolicy.CODE_NO_SITE_ACCESS, &"").size() > 0, "about the lot")
	var alley := _lot()
	alley.garage = &"rear_alley"
	alley.frontage_dir = Vector2(0, -1)
	alley.access_dir = Vector2(0, 1)
	var garage := _extra(_rect(22, 20, 6, 7))
	garage["garage_dir"] = Vector2(0, -1)
	result = _judge([_house(), garage], {}, alley)
	check_eq(_find(result, BuildingLotPolicy.CODE_GARAGE_ACCESS, &"garage").get("severity"), &"advisory", "door on the wrong side")
	garage["garage_dir"] = Vector2(0, 1)
	check_true(_judge([_house(), garage], {}, alley)["strict_eligible"], "facing the alley")
	# The driveway is checked too, and only a road under it is the lot's own issue.
	result = _judge([_house(), garage], {"roads": [road], "driveway": _rect(10, -3, 3, 7)})
	check_true(_blocks(result, BuildingLotPolicy.CODE_OVERLAPS_ROAD, &""), "driveway on the asphalt")


func test_stale_proposals_are_refused() -> void:
	var house := _house()
	house["expected_revision"] = 3
	house["revision"] = 3
	check_true(_judge([house], {"expected_parcel_revision": 7, "parcel_revision": 7})["ok"], "current")
	check_true(_blocks(_judge([house], {"expected_parcel_revision": 6, "parcel_revision": 7}), &"stale_target", &""), "the lot changed")
	check_true(_blocks(_judge([], {"expected_parcel_revision": 6, "parcel_revision": 7}), &"stale_target", &""), "also when clearing it")
	house["revision"] = 4
	check_true(_blocks(_judge([house]), &"stale_target", &"house"), "the house changed")
	house["revision"] = -1
	check_eq(_find(_judge([house]), &"stale_target").get("reason"), "The main building is no longer there.", "the house is gone")
	check_true(_blocks(_judge([_house()], {"live_ids": [&"house", &"shed"]}), &"stale_target", &"shed"), "somebody added a shed")
	check_true(_judge([_house()], {"live_ids": [&"house", &"shed"], "removing": [&"shed"]})["ok"], "or it is being removed")
	check_true(_blocks(BuildingLotPolicy.evaluate_property(_rows([_house()]), PackedVector2Array(), null), &"stale_target", &""), "no lot")


# --- live facade --------------------------------------------------------------


func test_the_manager_supplies_the_live_district() -> void:
	var before: Object = ServiceLocator.get_service(&"buildings")
	var before_lots: Object = ServiceLocator.get_service(&"parcels")
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var buildings := FakeBuildings.new()
	ServiceLocator.register(&"buildings", buildings)
	check_true(manager.add_parcel(_lot()) and manager.add_parcel(_lot(_rect(30, 0, 30, 30), &"lot_b")), "two lots")
	buildings.put(&"garage", _rect(22, 4, 6, 7), &"house")
	buildings.put(&"house", _rect(8, 4, 12, 10))
	buildings.put(&"next", _rect(32, 4, 8, 8))
	manager.assign_building(&"lot_a", &"garage", true)
	manager.assign_building(&"lot_a", &"house", true)
	manager.assign_building(&"lot_b", &"next", true)

	var property := manager.get_property(&"lot_a")
	check_eq(property["primary_id"], &"house", "found by its role, not by its place in the list")
	check_eq(property["accessory_ids"], [&"garage"] as Array[StringName], "one accessory")
	check_eq(property["orphan_ids"], [] as Array[StringName], "no orphan")
	var revision := manager.get_parcel_revision(&"lot_a")
	var rows: Array[Dictionary] = property["structures"]
	var request := {"expected_parcel_revision": revision}
	var result := manager.evaluate_property(&"lot_a", rows, request)
	check_true(result["ok"], "the lot as it stands: %s" % [result["codes"]])
	check_eq(result["occupied_ids"], [&"house"] as Array[StringName], "one household address")
	check_eq(manager.get_parcel_revision(&"lot_a"), revision, "judging changes nothing")
	check_eq(manager.get_parcels_for_building(&"garage").size(), 1, "the garage is on one lot")
	check_true(manager.get_buildings_for(&"lot_b").size() == 1 and manager.get_count() == 2, "the next lot is untouched")

	var pushed := _rows(rows.duplicate(true))
	pushed[0]["polygons"] = _pieces([_rect(27, 4, 6, 7)])
	result = manager.evaluate_property(&"lot_a", pushed, request)
	check_true(_blocks(result, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL, &"garage"), "the next lot is seen")
	check_true(_blocks(result, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING, &"garage"), "and its house")
	check_true(_blocks(manager.evaluate_property(&"lot_a", _rows([rows[1]]), request), &"stale_target", &"garage"), "a forgotten garage")
	check_true(manager.evaluate_property(&"lot_a", _rows([rows[1]]), {"removing": [&"garage"]})["ok"], "a demolished one")
	buildings.rows[&"house"].revision = 1
	check_true(_blocks(manager.evaluate_property(&"lot_a", rows, request), &"stale_target", &"house"), "a changed house")
	manager.touch(&"lot_a")
	check_true(_blocks(manager.evaluate_property(&"lot_a", rows, request), &"stale_target", &""), "a changed lot")
	buildings.rows.erase(&"house")
	property = manager.get_property(&"lot_a")
	check_eq([property["primary_id"], property["orphan_ids"]], [&"", [&"garage"] as Array[StringName]], "left without its house")
	check_true(_blocks(manager.evaluate_property(&"nowhere", rows), &"stale_target", &""), "an unknown lot")

	# Growth reads only these two: any building, garage included, keeps the lot.
	check_true(manager.is_parcel_locked(&"lot_a") and not manager.get_buildings_for(&"lot_a").is_empty(), "never vacant for growth")

	manager.free()
	ServiceLocator.unregister(&"buildings", buildings)
	if before != null:
		ServiceLocator.register(&"buildings", before)
	if before_lots != null:
		ServiceLocator.register(&"parcels", before_lots)


func test_the_lot_policy_service_offers_the_same_rules() -> void:
	var service := BuildingLotPolicy.LotPolicyService.new()
	var rows := _rows([_house(), _extra(_rect(18, 12, 4, 4))])
	check_eq(service.evaluate_property(rows, PackedVector2Array(), _lot())["codes"], _judge(rows)["codes"], "evaluate_property")
	check_eq(service.removal_group(rows, &"house").size(), 2, "removal_group")
	check_true(service.check_ownership(rows).is_empty(), "check_ownership")


func test_accessories_are_not_counted_as_buildings_by_use() -> void:
	check_false(BuildingLotPolicy.is_accessory(RefCounted.new()), "an instance from before CR-094")
	var before: Object = ServiceLocator.get_service(&"buildings")
	var buildings := FakeBuildings.new()
	ServiceLocator.register(&"buildings", buildings)
	buildings.put(&"shop", _rect(8, 4, 12, 10)).blueprint = _design(&"commercial")
	buildings.put(&"store", _rect(22, 4, 6, 7), &"shop").blueprint = _design(&"commercial")
	var metrics := MetricsService.new()
	var sources: MetricSources = metrics.call("_build_sources")
	check_eq(sources.commercial_points.size(), 1, "one shop, not two")
	check_eq(sources.building_points.size(), 2, "both still light the street")
	metrics.free()
	var goal := ScenarioObjective.new()
	goal.use_tag = &"commercial"
	goal.zone = -1
	var scenarios := ScenarioService.new()
	check_eq(scenarios.call("_count_buildings", goal), 1, "a goal counts the shop only")
	scenarios.free()
	ServiceLocator.unregister(&"buildings", buildings)
	if before != null:
		ServiceLocator.register(&"buildings", before)


func _design(use_tag: StringName) -> BuildingBlueprint:
	var design := BuildingBlueprint.new()
	design.use_tag = use_tag
	return design


# --- the real registry --------------------------------------------------------


func _box(id: StringName, at: Vector2, size: Vector2, primary: StringName = &"") -> BuildingInstance:
	var design := _design(&"residential")
	design.id = StringName("design_%s" % id)
	var floor := FloorData.new()
	floor.ceiling_height = 3.0
	floor.rect_walls(Rect2(Vector2.ZERO, size), &"brick", 0.2)
	floor.rebuild_slab()
	design.floors.append(floor)
	design.rebuild_slabs()
	var out := BuildingInstance.new()
	out.id = id
	out.primary_id = primary
	out.parcel_id = &"lot_a"
	out.blueprint = design
	out.blueprint_id = design.id
	out.transform.origin = Vector3(at.x, 0.0, at.y)
	return out


func test_house_and_garage_in_a_real_district() -> void:
	var before: Object = ServiceLocator.get_service(&"buildings")
	var before_lots: Object = ServiceLocator.get_service(&"parcels")
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)
	ServiceLocator.register(&"buildings", registry)
	manager.add_community(_rect(-10, -10, 100, 60), "Test")
	manager.enforce_communities = true
	check_true(manager.add_parcel(_lot()) and manager.add_parcel(_lot(_rect(30, 0, 30, 30), &"lot_b")), "two lots")
	check_false(registry.add(_box(&"bld_2", Vector2(25, 8), Vector2(5, 6), &"bld_1")), "no garage before its house")
	for home: BuildingInstance in [_box(&"bld_1", Vector2(12, 10), Vector2(12, 10)), _box(&"bld_2", Vector2(25, 8), Vector2(5, 6), &"bld_1")]:
		check_true(registry.add(home) and manager.assign_building(&"lot_a", home.id, true), "placed %s" % home.id)
	check_false(registry.add(_box(&"bld_3", Vector2(25, 22), Vector2(5, 6))), "a second house needs its own lot")
	var property := manager.get_property(&"lot_a")
	check_eq([property["primary_id"], property["accessory_ids"]], [&"bld_1", [&"bld_2"] as Array[StringName]], "roles")
	var rows: Array[Dictionary] = property["structures"]
	var result := manager.evaluate_property(&"lot_a", rows, {"expected_parcel_revision": manager.get_parcel_revision(&"lot_a")})
	check_true(result["ok"], "it fits: %s" % [result["codes"]])
	check_eq(result["occupied_ids"], [&"bld_1"] as Array[StringName], "one household address")
	var moved := _rows(rows.duplicate(true))
	moved[1]["polygons"] = _pieces([_rect(27, 5, 5, 6)])
	check_true(_blocks(manager.evaluate_property(&"lot_a", moved), BuildingLotPolicy.CODE_OUTSIDE_PARCEL, &"bld_2"), "not over the line")

	var lots := manager.save_state().duplicate(true)
	var buildings := registry.save_state().duplicate(true)
	check_eq(registry.district_load_problem({&"parcels": lots, &"buildings": buildings}), "", "the save is accepted")
	manager.load_state(lots)
	registry.load_state(buildings)
	property = manager.get_property(&"lot_a")
	check_eq([property["primary_id"], property["accessory_ids"]], [&"bld_1", [&"bld_2"] as Array[StringName]], "roles after reload")
	check_true(manager.get_buildings_for(&"lot_b").is_empty(), "the next lot is still vacant")

	registry.free()
	manager.free()
	if before != null and is_instance_valid(before):
		ServiceLocator.register(&"buildings", before)
	if before_lots != null and is_instance_valid(before_lots):
		ServiceLocator.register(&"parcels", before_lots)


# --- money and badges ---------------------------------------------------------


func _cents(budget: Dictionary, id: StringName) -> int:
	for line: Dictionary in budget["revenue_lines"]:
		if line["id"] == id:
			return line["cents"]
	return 0


## The hour of a commercial lot: a 120 m2 shop, plus 42 m2 that is nothing, a store
## of its own, or part of the shop.
func _shop_hour(store: String) -> Dictionary:
	var before: Object = ServiceLocator.get_service(&"buildings")
	var before_lots: Object = ServiceLocator.get_service(&"parcels")
	var before_metrics: Object = ServiceLocator.get_service(&"metrics")
	ServiceLocator.unregister(&"metrics")
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var lot := _lot()
	lot.zone = ZoneParcel.Zone.COMMERCIAL
	manager.add_parcel(lot)
	var buildings := FakeBuildings.new()
	ServiceLocator.register(&"buildings", buildings)
	var shop := buildings.put(&"shop", _rect(8, 4, 12, 10 + (3.5 if store == "attached" else 0.0)))
	shop.transform.origin = Vector3(14, 0, 9)
	if store == "detached":
		buildings.put(&"store", _rect(22, 4, 6, 7), &"shop").transform.origin = Vector3(25, 0, 7)
	var economy := EconomyService.new()
	var out: Dictionary = economy.call("_compute_hour_budget")
	out["snapshot"] = economy.build_snapshot()
	economy.free()
	manager.free()
	ServiceLocator.unregister(&"buildings", buildings)
	for row: Array in [[&"buildings", before], [&"parcels", before_lots], [&"metrics", before_metrics]]:
		if row[1] != null and is_instance_valid(row[1]):
			ServiceLocator.register(row[0], row[1])
	return out


func test_a_detached_store_pays_property_tax_but_employs_nobody() -> void:
	var alone := _shop_hour("")
	var detached := _shop_hour("detached")
	var attached := _shop_hour("attached")
	var tax := &"property_tax_commercial"
	check_true(_cents(alone, tax) > 0 and _cents(detached, tax) > _cents(alone, tax), "the store is taxed")
	check_eq(_cents(detached, tax), _cents(attached, tax), "as the same floor on the shop would be")
	var sales := MunicipalBudget.SALES_TAX
	check_true(_cents(alone, sales) > 0, "the shop has workers")
	check_eq(_cents(detached, sales), _cents(alone, sales), "the store adds none")
	check_true(_cents(attached, sales) > _cents(alone, sales), "shop floor does")
	check_eq(detached["counts"]["commercial_workers"], alone["counts"]["commercial_workers"], "workers in the report")
	for budget: Dictionary in [alone, detached, attached]:
		var sum := 0
		for line: Dictionary in budget["revenue_lines"]:
			sum += int(line["cents"])
		check_eq(budget["revenue_cents"], sum, "revenue is the sum of its lines")
		check_eq(budget["net_cents"], sum - int(budget["expense_cents"]), "and so is the net")
		check_eq(budget["posted_cents"], budget["net_cents"], "which is what the treasury gets")
	check_false((alone["snapshot"]["buildings"][0] as Dictionary).has("accessory"), "a lone building's row is as before")


func test_sheds_do_not_reach_a_building_grant() -> void:
	var rows: Array[Dictionary] = []
	for i in 25:
		rows.append({"zone": 0, "area_m2": 20.0, "storeys": 1, "land_value": 50.0, "accessory": i >= 20})
	var economy := EconomyService.new()
	economy.call("_take_milestones", {"buildings": rows})
	check_false(economy.has_milestone(&"buildings_25"), "20 homes and 5 sheds are 20 buildings")
	for row in rows:
		row.erase("accessory")
	economy.call("_take_milestones", {"buildings": rows})
	check_true(economy.has_milestone(&"buildings_25"), "25 homes are 25")
	economy.free()


func test_one_badge_per_property() -> void:
	var before: Object = ServiceLocator.get_service(&"buildings")
	var buildings := FakeBuildings.new()
	ServiceLocator.register(&"buildings", buildings)
	buildings.put(&"garage", _rect(22, 4, 6, 7), &"house").blueprint = _design(&"residential")
	buildings.put(&"house", _rect(8, 4, 12, 10)).blueprint = _design(&"residential")
	buildings.put(&"next", _rect(40, 4, 12, 10)).blueprint = _design(&"residential")
	var service := UtilityService.new()
	get_tree_root().add_child(service)
	var markers := UtilityStatusMarkers.new()
	get_tree_root().add_child(markers)
	markers.set_service(service)
	check_eq(markers.get_marked_ids(), [&"house", &"next"] as Array[StringName], "the houses, not the garage")
	markers.free()
	service.free()
	ServiceLocator.unregister(&"buildings", buildings)
	if before != null and is_instance_valid(before):
		ServiceLocator.register(&"buildings", before)
