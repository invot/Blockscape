extends "res://tests/TestCase.gd"
## The Block Builder: plans compile into ordinary buildings, every catalog design
## opens as blocks, the session's gestures undo cleanly, and reshaping a standing
## building keeps the untouched walls where they were.


func _session() -> BlockSession:
	var session := BlockSession.new()
	session.plan = BlockPlan.new()
	session.plan.fill(0, 0, 2, 2, 0, 0)
	return session


func test_a_block_plan_compiles_into_a_valid_building() -> void:
	var plan := BlockPlan.new()
	plan.fill(0, 0, 3, 1, 0, 1)
	plan.fill(0, 2, 1, 3, 0, 0)  # an L-shaped ground floor with a setback above
	var blueprint := plan.compile(&"bp_block_l")
	check_true(blueprint != null and blueprint.validate(), "the L compiles and validates")
	check_eq(blueprint.storeys(), 2, "two storeys")
	check_true(blueprint.calculate_base_cost() > 0, "it has a price")
	var openings := 0
	var doors := 0
	for floor_data in blueprint.floors:
		for wall in floor_data.walls:
			openings += wall.openings.size()
			for opening in wall.openings:
				if str(opening.get("kind", "")) == "door":
					doors += 1
	check_true(openings > 8, "windows appear on their own")
	check_eq(doors, 1, "and exactly one front door")
	var mesh := BlockMeshBuilder.build(plan, Vector2.ZERO)
	check_true(mesh != null and mesh.get_surface_count() > 4, "walls, trim, glass and roof are drawn")
	check_eq(BlockPlan.from_dict(blueprint.blocks).to_dict(), plan.to_dict(), "the plan round-trips")
	check_eq(BuildingBlueprint.from_dict(blueprint.to_dict()).blocks, blueprint.blocks, "and travels with the blueprint")
	check_true(BlockPlan.new().compile() == null, "an empty plan is no building")


func test_every_shape_keeps_a_floor_slab() -> void:
	var diagonal := BlockPlan.new()
	diagonal.fill(0, 0, 0, 0, 0, 0)
	diagonal.fill(1, 0, 1, 1, 0, 0)
	diagonal.fill(2, 1, 2, 2, 0, 0)
	diagonal.fill(3, 2, 3, 2, 0, 0)
	var ring := BlockPlan.new()
	ring.fill(0, 0, 4, 4, 0, 0)
	for x in range(1, 4):
		for z in range(1, 4):
			ring.erase_cell(Vector3i(x, 0, z))
	for plan: BlockPlan in [diagonal, ring]:
		var blueprint := plan.compile(&"bp_block_shape")
		check_true(blueprint != null and blueprint.validate(), "stair and courtyard shapes stay valid")


func test_every_catalog_design_is_built_from_blocks() -> void:
	var designs := BlueprintLibrary.list_stock()
	check_true(designs.size() >= 24, "the catalog is present")
	for design in designs:
		check_false(design.blocks.is_empty(), "%s is authored as blocks" % design.id)
		var plan := BlockPlan.from_blueprint(design)
		check_true(plan != null and not plan.is_empty(), "%s opens in the builder" % design.id)
		if plan == null:
			continue
		var compiled := plan.compile(design.id)
		check_true(compiled != null and compiled.validate(), "%s recompiles" % design.id)
		check_eq(compiled.storeys(), design.storeys(), "%s keeps its height" % design.id)
		check_true(BlockMeshBuilder.build(plan, Vector2.ZERO).get_surface_count() > 0, "%s draws" % design.id)


func test_an_older_shell_imports_as_blocks() -> void:
	var source := BuildingBlueprint.new()
	source.id = &"bp_block_legacy"
	var floor_data := FloorData.new()
	floor_data.ceiling_height = 3.0
	var corners := [Vector2(0, 0), Vector2(8, 0), Vector2(8, 6), Vector2(0, 6)]
	for i in 4:
		floor_data.add_wall(corners[i], corners[(i + 1) % 4], &"brick", 0.2)
	floor_data.walls[0].openings.append({"t": 0.5, "kind": "door", "width": 1.0, "height": 2.2, "sill": 0.0})
	floor_data.rebuild_slab()
	source.floors.append(floor_data)
	var plan := BlockPlan.from_blueprint(source)
	check_true(plan != null, "the shell imports")
	if plan == null:
		return
	check_almost(plan.bounds().size.x, 8.0, 0.01, "at its own width")
	check_true(plan.faces.values().has(&"door"), "keeping its door")


func test_gestures_change_blocks_and_undo() -> void:
	var session := _session()
	check_eq(session.add_cells([Vector3i(3, 0, 1)]), 1, "a block beside the house is added")
	check_eq(session.add_cells([Vector3i(9, 0, 9)]), 0, "a block out on its own is not")
	check_eq(session.remove_cells([Vector3i(3, 0, 1)]), 1, "and removed again")

	var raised := session.apply_change(session.raise_change(Vector3i(1, 0, 1), 2))
	check_eq(raised, 18, "dragging the roof up two storeys lifts the whole section")
	check_eq(session.plan.level_count(), 3, "three storeys")
	check_true(session.undo(), "one undo")
	check_eq(session.plan.level_count(), 1, "takes back the whole drag")
	check_true(session.redo(), "redo")
	check_eq(session.plan.level_count(), 3, "puts it back")

	var pushed := session.apply_change(session.push_change(Vector3i(2, 0, 1), 1, 1))
	check_eq(pushed, 9, "dragging a wall out moves it on every storey")
	check_eq(session.apply_change(session.push_change(Vector3i(3, 0, 1), 1, -1)), 9, "and back in")

	var split := [Vector3i(1, 0, 0), Vector3i(1, 0, 1), Vector3i(1, 0, 2)]
	var narrow := _session()
	check_eq(narrow.remove_cells(split), 0, "a removal that would split the building is refused")
	check_eq(narrow.plan.cells.size(), 9, "and changes nothing")


func test_paint_details_roofs_and_garden() -> void:
	var session := _session()
	session.request_action(&"set_paint", {"value": &"paint_blue"})
	check_true(session.paint_at(Vector3i(0, 0, 0), 0), "a wall takes the colour")
	check_eq(session.plan.paint_of(Vector3i(0, 0, 0)), &"paint_blue", "painted")
	var before := session.plan.detail_at(Vector3i(0, 0, 0), 0, session.plan.auto_door())
	check_true(session.cycle_detail(Vector3i(0, 0, 0), 0), "a face changes on click")
	check_ne(session.plan.faces[Vector4i(0, 0, 0, 0)], before, "to the next detail")
	session.cycle_detail(Vector3i(0, 0, 0), 0, -1)
	check_eq(session.plan.faces[Vector4i(0, 0, 0, 0)], before, "right-click steps back")
	session.request_action(&"set_roof", {"value": &"hip"})
	check_eq(session.blueprint().roof_type, BuildingBlueprint.RoofType.HIP, "the roof button sets the roof")
	check_true(session.add_decor(Vector2(-3.0, -1.0)), "a tree in the yard")
	check_false(session.add_decor(Vector2(1.0, 1.0)), "but not inside the house")
	check_true(session.remove_decor(session.decor_near(Vector2(-3.0, -1.0))), "and it can go")
	check_false(session.request_action(&"set_paint", {"value": &"plaid"}), "an unknown colour is refused")
	var snapshot := session.get_snapshot()
	check_true(int(snapshot["cost_cents"]) > 0 and bool(snapshot["can_build"]), "the HUD gets a price")


func test_reshaping_a_placed_building_keeps_its_walls_put() -> void:
	var tree := get_tree_root()
	if tree == null:
		return
	var ids := Ids.snapshot()
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(50_000_000)
	var host := Node3D.new()
	tree.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)

	var instance := BuildingInstance.new()
	instance.id = &"bld_block_edit"
	instance.blueprint = _session().plan.compile(&"bp_block_edit")
	instance.blueprint_id = instance.blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(12.0, 0.0, 8.0))
	check_true(lane.registry.add(instance), "the building stands")
	var corner := _min_x(instance.get_footprint_world())

	var session := BlockSession.new()
	check_true(session.load_blueprint(instance.blueprint, true), "it opens as blocks")
	session.mode = &"edit"
	session.instance_id = instance.id
	session.apply_change(session.push_change(Vector3i(2, 0, 1), 1, 2))
	var funds := EconomyManager.get_balance_cents()
	var changed := session.blueprint()
	check_true(lane.call("_commit_on_site", session, changed, "Apply"), "the wing is applied")
	var after := lane.registry.get_instance(instance.id)
	check_almost(_min_x(after.get_footprint_world()), corner, 0.01, "the far wall did not move")
	check_true(EconomyManager.get_balance_cents() < funds, "the extra floor area is charged")
	check_true(CommandStack.undo(), "undo")
	check_eq(EconomyManager.get_balance_cents(), funds, "refunds it")
	check_almost(_min_x(lane.registry.get_instance(instance.id).get_footprint_world()), corner, 0.01, "and restores the shell")

	lane.free()
	host.free()
	CommandStack.clear()
	EconomyManager.reset()
	Ids.restore(ids)


func test_building_on_a_lot_matches_the_preview() -> void:
	var tree := get_tree_root()
	if tree == null:
		return
	var ids := Ids.snapshot()
	var settings := GridManager.district_settings()
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(50_000_000)
	var parcels := ParcelManager.new()
	tree.add_child(parcels)
	var lot := ZoneParcel.new()
	lot.id = &"lot_blocks"
	check_true(lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(10, 10, 18, 28))), "a lot")
	check_true(parcels.insert_parcel_at(0, lot), "registered")
	var host := Node3D.new()
	tree.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)

	var session := BlockSession.new()
	session.lot_id = lot.id
	session.site_provider = BlockLotSite.for_lot.bind(lot.id, lane.registry)
	session.site = session.site_provider.call(session.blueprint())
	check_false(session.site.is_empty(), "the lot gives a site")
	var shown := session.blueprint()
	var at := session.site_transform(shown)
	check_true(lot.get_polygon().size() == 4 and Geometry2D.is_point_in_polygon(
		Vector2(at.origin.x, at.origin.z), lot.get_polygon()), "on the lot")

	# Adding a wing must not slide the blocks that were already there.
	var fixed: Vector2 = (session.site["pivot"] as Vector2)
	var before := _plan_to_world(session, fixed)
	session.apply_change(session.push_change(Vector3i(1, 0, 0), 1, 1))
	check_almost(_plan_to_world(session, fixed).distance_to(before), 0.0, 0.001, "the plan stays put")

	var changed := session.blueprint()
	var quote := LiveLotQuote.compute(BlockLotSite.request(session, changed, lane.registry))
	var status := BlockLotSite.status(quote)
	check_true(status["status"] != &"blocked", "it fits: %s" % status["text"])
	var funds := EconomyManager.get_balance_cents()
	var built: bool = lane.call("_commit_on_site", session, changed, "Build")
	if not built:
		built = lane.call("_commit_on_site", session, changed, "Build")
	check_true(built, "built (a warning takes a second press)")
	check_eq(lane.registry.get_all().size(), 1, "one building")
	check_eq(funds - EconomyManager.get_balance_cents(), int(status["charge_cents"]), "charges what it showed")
	if lane.registry.get_all().size() == 1:
		var placed: BuildingInstance = lane.registry.get_all()[0]
		var expected := session.site_transform(changed)
		check_almost(Vector2(placed.transform.origin.x, placed.transform.origin.z).distance_to(
			Vector2(expected.origin.x, expected.origin.z)), 0.0, 0.001, "stands where it was drawn")

	# A wall pushed far past the lot line is refused, and nothing is charged.
	var greedy := BlockSession.new()
	greedy.lot_id = lot.id
	greedy.site = BlockLotSite.for_lot(greedy.blueprint(), lot.id, lane.registry)
	greedy.apply_change(greedy.push_change(Vector3i(1, 0, 0), 1, 12))
	var refused := BlockLotSite.status(LiveLotQuote.compute(
		BlockLotSite.request(greedy, greedy.blueprint(), lane.registry)))
	check_eq(refused["status"], &"blocked", "too big for the lot")
	check_false(str(refused["text"]).is_empty(), "and says why")

	lane.free()
	host.free()
	parcels.free()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.configure_district(settings)
	Ids.restore(ids)


static func _plan_to_world(session: BlockSession, point: Vector2) -> Vector2:
	var at := session.site_transform(session.blueprint())
	var local := point - session.blueprint().footprint_centroid()
	var world := at * Vector3(local.x, 0.0, local.y)
	return Vector2(world.x, world.z)


static func _min_x(polygon: PackedVector2Array) -> float:
	var out := INF
	for point in polygon:
		out = minf(out, point.x)
	return out
