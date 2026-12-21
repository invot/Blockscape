extends "res://tests/TestCase.gd"


func _box(x: float, z: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, z), Vector2(x + w, z),
		Vector2(x + w, z + h), Vector2(x, z + h)])


func _lot(id: StringName, polygon: PackedVector2Array) -> ZoneParcel:
	var site := ZoneParcel.new()
	site.id = id
	site.assign_polygon(polygon)
	return site


func test_site_requires_one_whole_community_even_in_free_play() -> void:
	var manager := ParcelManager.new()
	manager.enforce_communities = true
	var home := _lot(&"lot", _box(-30, -10, 20, 20))
	check_false(manager.add_parcel(home), "no lots on open land")
	check_false(ZoneCommand.create(manager, home).execute(), "commands cannot bypass ownership")
	check_eq(manager.get_count(), 0, "no rows after refused commands")
	var left := manager.add_community(_box(-40, -20, 40, 40), "West", &"west")
	manager.add_community(_box(0, -20, 40, 40), "East", &"east")
	var straddle := _lot(&"cross", _box(-5, -10, 10, 20))
	check_false(manager.add_parcel(straddle), "a union of two communities is insufficient")
	var batch: Array[ZoneParcel] = [home, straddle]
	check_false(manager.register_batch(batch), "one invalid lot blocks the whole batch")
	check_eq(manager.get_count(), 0, "no partially registered batch")
	check_true(manager.add_parcel(home), "a contained lot is accepted")
	check_eq(home.community_id, left, "manual lot records its owner")
	check_false(manager.apply_boundary_polygon(home.id, _box(10, -10, 20, 20)), "cannot drag a lot to another owner")
	check_true(manager.is_inside_communities(_box(-40, -20, 40, 40)), "flush edges allowed")
	var u := PackedVector2Array([Vector2(0,0), Vector2(30,0), Vector2(30,30),
		Vector2(20,30), Vector2(20,10), Vector2(10,10), Vector2(10,30), Vector2(0,30)])
	check_false(ParcelManager.contains_outline(u, _box(5, 12, 20, 8)), "an edge cannot cross a concave gap")
	manager.free()


func test_no_outside_or_unowned_building_and_no_destructive_restore() -> void:
	var previous := ServiceLocator.get_service(&"parcels")
	var manager := ParcelManager.new()
	manager.enforce_communities = true
	ServiceLocator.register(&"parcels", manager)
	var registry := BuildingRegistry.new()
	var instance := BuildingInstance.new()
	instance.id = &"house"
	instance.blueprint = StockBlueprints.find(&"stock_cottage")
	instance.blueprint_id = instance.blueprint.id
	check_false(registry.add(instance), "empty ground has no building")
	manager.add_community(_box(-60, -60, 120, 120), "Test", &"owner")
	check_false(registry.restore(instance), "a community alone cannot hold a building")
	var site := _lot(&"parcel", _box(-20, -20, 40, 40))
	manager.add_parcel(site)
	instance.parcel_id = site.id
	instance.transform.origin = Vector3(19, 0, 19)
	check_false(registry.add(instance), "body leaves lot even though its anchor is inside")
	instance.transform.origin = Vector3.ZERO
	check_true(registry.add(instance), "whole design fits")
	manager.assign_building(site.id, instance.id)
	check_false(registry.move(instance.id, Transform3D(Basis.IDENTITY, Vector3(35, 0, 35))), "no moving off the lot")
	check_false(manager.remove_parcel(site.id), "occupied lot is retained")
	var sections := {"parcels": manager.save_state(), "buildings": registry.save_state()}
	check_eq(registry.district_load_problem(sections), "", "valid district survives preflight")
	sections.parcels.communities.clear()
	check_ne(registry.district_load_problem(sections), "", "legacy orphans are detected before any world change")
	check_eq(registry.get_count(), 1, "preflight leaves the map in place")
	ServiceLocator.unregister(&"parcels", manager)
	if previous != null:
		ServiceLocator.register(&"parcels", previous)
	registry.free()
	manager.free()


func test_external_frontage_is_only_a_fallback() -> void:
	var block := {"polygon": _box(0, 0, 40, 30)}
	var external := {"key": &"outside", "source": &"existing", "class": &"collector",
		"points": PackedVector2Array([Vector2(0, -4), Vector2(40, -4)]), "half_width": 4.0}
	var internal := {"key": &"inside", "source": &"generated", "class": &"local",
		"points": PackedVector2Array([Vector2(0, 34), Vector2(40, 34)]), "half_width": 4.0}
	var path := internal.duplicate()
	path["class"] = &"walk"
	var loop := FrontageLoop.build(block, {"edges": [external, internal]})
	check_true(FrontageLoop.stretch_of(loop, &"outside").is_empty(), "the avenue stays behind the lots")
	check_false(FrontageLoop.stretch_of(loop, &"inside").is_empty(), "local street serves the lots")
	loop = FrontageLoop.build(block, {"edges": [external, path]})
	check_false(FrontageLoop.stretch_of(loop, &"outside").is_empty(), "a path alone permits existing street frontage")
	check_true(FrontageLoop.stretch_of(loop, &"inside").is_empty(), "a path never supplies frontage")


func test_all_community_types_generate_their_requested_uses() -> void:
	var ring := _box(-80, -75, 160, 150)
	var edges: Array = []
	for i in ring.size():
		edges.append({"start": ring[i], "end": ring[(i + 1) % ring.size()]})
	var plan := CommunityPlan.from_snapshot({"edges": edges, "entries": [
		{"id": "entry", "mode": 0, "edge_index": 0, "t_along_edge": 0.5}]})
	var allowed := {"housing": [0], "commercial": [1], "office": [1], "mixed": [0, 1], "industrial": [3], "public": [2, 4]}
	var previous := {}
	for use in PlanParams.LAND_USES:
		plan.params.land_use = use
		plan.params.auto_grow = false
		var restored := CommunityPlan.from_save_dict(plan.to_save_dict())
		check_eq(restored.params.land_use, use, "category persisted")
		check_false(restored.params.auto_grow, "player-only choice persisted")
		var evaluation := PlanEvaluator.evaluate(restored.to_snapshot(), previous)
		previous = evaluation
		for item in evaluation.get("quote", {}).get("items", []):
			check_ne(item.label, "Trenching", "no utility charges in the quote")
		var found := {}
		for row in CommunityTransaction.parcel_rows(evaluation):
			found[row.zone] = true
			check_true(row.zone in allowed[use], "every generated lot matches %s" % use)
			check_true(ParcelManager.contains_outline(ring, row.polygon), "auto-fill stays inside the plan")
		check_eq(found.size(), allowed[use].size(), "the plan has every requested land use for %s" % use)
