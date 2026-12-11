extends "res://tests/TestCase.gd"
## BC7.1 release seams: the production growth provider/facade and the mounted
## district runtime bake. These are headless integration tests; the four visual
## release scenarios are exercised by the windowed probe named in the report.

const TOWER_TEMPLATE := &"tmpl_highstreet_tower"
const LOT_RECT := Rect2(0.0, 0.0, 50.0, 50.0)
const STREET_Z := 60.0

var _nodes: Array[Node] = []
var _toasts: ToastSpy = null


class ToastSpy extends RefCounted:
	var messages: Array[String] = []

	func on_toast(_severity: int, message: String) -> void:
		messages.append(message)


## A plan-only facade: it captures the runner's exact request but never mutates the
## lot, so the refusal tests can drive the real production facade afterwards.
class CapturingFacade extends RefCounted:
	var captured: Dictionary = {}

	func place_growth(request: Dictionary) -> Dictionary:
		captured = request.duplicate(true)
		return {"ok": false, "reason_code": &"capture_only", "reason": "Captured for the test."}


## A real ParcelManager whose reciprocal write always refuses. It proves the
## facade removes the registry insert when the lot side of the association fails.
class RefusingManager extends ParcelManager:
	func assign_building(_parcel_id: StringName, _building_id: StringName, _protect: bool = false) -> bool:
		return false


func _begin() -> void:
	_ids_before = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	GameClock.reset()
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
	_toasts = ToastSpy.new()
	EventBus.toast.connect(_toasts.on_toast)


var _ids_before: Dictionary = {}


func _finish() -> void:
	if _toasts != null:
		if EventBus.toast.is_connected(_toasts.on_toast):
			EventBus.toast.disconnect(_toasts.on_toast)
		_toasts = null
	for node in _nodes:
		if node != null and is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.free()
	_nodes.clear()
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
	Ids.restore(_ids_before)
	GameClock.reset()


func _make_root() -> BuildingRoot:
	var root := BuildingRoot.new()
	root.name = "BC71BuildingRoot"
	get_tree_root().add_child(root)
	_nodes.append(root)
	return root


func _make_manager(manager_script: Script = null) -> ParcelManager:
	var manager: ParcelManager = null
	if manager_script != null:
		manager = manager_script.new() as ParcelManager
	else:
		manager = ParcelManager.new()
	manager.name = "BC71Parcels"
	get_tree_root().add_child(manager)
	_nodes.append(manager)
	return manager


func _make_lot(manager: ParcelManager, zone_value: int = ZoneParcel.Zone.COMMERCIAL) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = &"bc71_lot"
	parcel.zone = zone_value as ZoneParcel.Zone
	if not parcel.assign_polygon(
		PackedVector2Array([
			LOT_RECT.position,
			Vector2(LOT_RECT.end.x, LOT_RECT.position.y),
			LOT_RECT.end,
			Vector2(LOT_RECT.position.x, LOT_RECT.end.y),
		]),
		0.0
	):
		return null
	if not manager.add_parcel(parcel):
		return null
	return parcel


func _make_street() -> RoadNetwork:
	var net := RoadNetwork.new()
	net.name = "BC71Street"
	get_tree_root().add_child(net)
	_nodes.append(net)
	var a := net.add_node(Vector3(-200.0, 0.0, STREET_Z))
	var b := net.add_node(Vector3(160.0, 0.0, STREET_Z))
	var profiles := RoadProfileLibrary.new(false)
	var profile := profiles.get_profile(&"street")
	if profile != null:
		net.add_segment(a.id, b.id, profile)
	RoadService.set_network(net)
	return net


func _make_pool(manager: ParcelManager, seed: int = 4242) -> void:
	var pool := DistrictBuildingPool.new()
	pool.set_seed(seed)
	var added := pool.add_entry(TOWER_TEMPLATE)
	check_true(bool(added.get("ok", false)), "the stock tower enters the growth pool")
	manager.set_building_pool(pool)


func _request_from_summary(summary: Dictionary) -> Dictionary:
	var requests: Variant = summary.get("requests", [])
	if requests is Array and not (requests as Array).is_empty():
		var first: Variant = (requests as Array)[0]
		if first is Dictionary:
			return (first as Dictionary).duplicate(true)
	return {}


func _stock_tower() -> BuildingBlueprint:
	var resolved := BlueprintLibrary.resolve_template(TOWER_TEMPLATE, &"", &"")
	return resolved.get("blueprint", null) as BuildingBlueprint


func _instance(id: StringName, blueprint: BuildingBlueprint, at: Vector3 = Vector3.ZERO) -> BuildingInstance:
	var placed := BuildingInstance.new()
	placed.id = id
	placed.blueprint = blueprint
	placed.blueprint_id = blueprint.id
	placed.transform = Transform3D(Basis.IDENTITY, at)
	return placed


# --- runtime bake mount -----------------------------------------------------


func test_the_district_registry_mounts_the_bake_and_shares_one_asset_per_design() -> void:
	_begin()
	var root := _make_root()
	var registry := root.registry
	check_true(registry != null, "the production registry exists")
	var bake := registry.get_bake_district()
	check_true(bake != null, "normal district views mount the Wave 5 bake district")
	if bake == null:
		_finish()
		return
	check_false(registry.get_node_or_null("BakedBuildingDistrict") == null, "the bake node is owned by the registry")
	var blueprint := _stock_tower()
	check_true(blueprint != null, "the stock tower resolves")
	if blueprint == null:
		_finish()
		return
	check_true(registry.add(_instance(&"bc71_bake_a", blueprint, Vector3(10.0, 0.0, 10.0))), "first copy inserts")
	check_true(registry.add(_instance(&"bc71_bake_b", blueprint, Vector3(30.0, 0.0, 10.0))), "second copy inserts")
	var stats := bake.stats()
	check_eq(int(stats.get("buildings", 0)), 2, "the bake sees both placed copies")
	check_eq(int(stats.get("designs", 0)), 1, "two copies share one compiled design")
	check_true(bake.get_multimesh_nodes().size() > 0, "the bake mounts MultiMesh group or batch nodes")
	check_eq(bake.get_body_nodes().size(), 0, "the registry mount keeps collision off")
	check_true(registry.has(&"bc71_bake_a") and registry.has(&"bc71_bake_b"), "data still owns both instances")
	check_true(registry.remove(&"bc71_bake_a") != null, "remove returns the instance")
	check_eq(int(bake.stats().get("buildings", -1)), 1, "the bake follows the remove")
	registry.shutdown()
	check_true(registry.get_bake_district() == null, "shutdown drops the bake reference")
	_finish()


func test_the_fresh_process_reload_restores_the_bake_entries() -> void:
	_begin()
	var root := _make_root()
	var blueprint := _stock_tower()
	check_true(blueprint != null, "the tower resolves for save")
	if blueprint == null:
		_finish()
		return
	check_true(root.registry.add(_instance(&"bc71_reload_a", blueprint)), "the building inserts")
	var state := root.registry.save_state()
	var restored := BuildingRegistry.new()
	restored.name = "BC71RestoredRegistry"
	restored.setup(null)
	_nodes.append(restored)
	check_eq(restored.load_state(state), OK, "the registry state loads")
	check_eq(restored.get_count(), 1, "one building survives the load")
	var loaded := restored.get_instance(&"bc71_reload_a")
	check_true(loaded != null and loaded.blueprint != null, "the blueprint survives")
	if loaded != null and loaded.blueprint != null:
		var identity := RuntimeBake.variant_identity(loaded.blueprint)
		check_eq(StringName(str(identity.get("template_id", ""))), TOWER_TEMPLATE,
			"the reloaded design keeps its template identity")
	restored.shutdown()
	_finish()


# --- growth provider and facade --------------------------------------------


func test_the_growth_provider_and_facade_place_the_real_tower() -> void:
	_begin()
	var root := _make_root()
	var manager := _make_manager()
	var lot := _make_lot(manager)
	check_true(lot != null, "the commercial lot is created")
	if lot == null:
		_finish()
		return
	_make_street()
	_make_pool(manager)
	var runner := DistrictBuildingGrowth.new()
	runner.name = "BC71Growth"
	get_tree_root().add_child(runner)
	_nodes.append(runner)
	runner.setup(manager)
	check_true(ServiceLocator.get_service(DistrictBuildingGrowth.LIBRARY_KEY) != null,
		"BuildingRoot registers the real library provider")
	check_true(ServiceLocator.get_service(DistrictBuildingGrowth.PLACEMENT_KEY) == root,
		"BuildingRoot is the placement facade")
	var balance_before := EconomyManager.get_balance_cents()
	var summary := runner.run_cycle(true)
	check_eq(int(summary.get("placed", 0)), 1, "one real tower placement")
	check_eq(int(summary.get("failed", 0)), 0, "the facade accepts the planned request")
	var request := _request_from_summary(summary)
	check_false(request.is_empty(), "the summary carries the exact request")
	check_eq(lot.get_building_ids().size(), 1, "the lot records the reciprocal association")
	var building_id := StringName(str(request.get("building_id", "")))
	if building_id == &"" and lot.get_building_ids().size() > 0:
		building_id = lot.get_building_ids()[0]
	var instance := root.registry.get_instance(building_id)
	check_true(instance != null, "the building is in the production registry")
	if instance != null:
		check_eq(instance.parcel_id, lot.id, "the instance names its lot")
		check_true(lot.has_building(instance.id), "the lot names the instance")
		var request_transform: Variant = request.get("placement_transform", null)
		check_true(request_transform is Transform3D and instance.transform == request_transform,
			"the facade uses request.placement_transform exactly")
		check_false(instance.blueprint == null, "the placed design is present")
		if instance.blueprint != null:
			var identity := RuntimeBake.variant_identity(instance.blueprint)
			check_eq(StringName(str(identity.get("template_id", ""))), TOWER_TEMPLATE,
				"the placed design keeps the template identity")
			check_eq(StringName(str(identity.get("variant_id", ""))),
				StringName(str(request.get("variant_id", ""))),
				"the placed design keeps the exact variant")
			check_eq(StringName(str(identity.get("colorway_id", ""))),
				StringName(str(request.get("colorway_id", ""))),
				"the placed design keeps the exact colorway")
		check_false(lot.is_locked(), "automatic growth does not protect the lot")
		check_true(lot.get_protected_building_ids().is_empty(), "automatic growth adds no protected id")
		check_eq(root.registry.get_bake_district().stats().get("buildings", 0), 1,
			"the new building is in the baked district")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "growth spends zero treasury cents")
	check_eq(CommandStack.get_undo_count(), 0, "growth adds no undo entry")
	check_eq(_toasts.messages.size(), 0, "growth emits no toast")
	_finish()


func test_the_facade_rechecks_roads_and_strict_fit() -> void:
	_begin()
	var root := _make_root()
	var manager := _make_manager()
	var lot := _make_lot(manager)
	if lot == null:
		check_true(false, "the strict-fit lot is created")
		_finish()
		return
	_make_street()
	_make_pool(manager)
	var runner := DistrictBuildingGrowth.new()
	runner.name = "BC71GrowthRefusals"
	get_tree_root().add_child(runner)
	_nodes.append(runner)
	runner.setup(manager)
	# Capture the runner's real plan without placing it. The production facade is
	# restored before every refusal call, so the test exercises the shipping path.
	var capture := CapturingFacade.new()
	ServiceLocator.register(DistrictBuildingGrowth.PLACEMENT_KEY, capture)
	var summary := runner.run_cycle(true)
	var request := _request_from_summary(summary)
	ServiceLocator.register(DistrictBuildingGrowth.PLACEMENT_KEY, root)
	check_false(request.is_empty(), "a valid request is available for the refusal checks")
	if request.is_empty():
		_finish()
		return
	# A planned road snapshot that no longer matches is refused before insertion.
	var stale := request.duplicate(true)
	stale["road_revision"] = int(stale.get("road_revision", 0)) - 1
	var stale_result := root.place_growth(stale)
	check_eq(StringName(str(stale_result.get("reason_code", ""))), &"road_stale",
		"a stale road revision is refused")
	check_true(lot.get_building_ids().is_empty(), "the stale road refusal leaves the lot vacant")
	# A site outline outside the lot is an advisory for a player but strict growth
	# treats it as ineligible; the facade must not place it.
	var bad_site := request.duplicate(true)
	bad_site["site_polygon"] = PackedVector2Array([
		Vector2(120.0, 120.0), Vector2(140.0, 120.0),
		Vector2(140.0, 140.0), Vector2(120.0, 140.0),
	])
	var site_result := root.place_growth(bad_site)
	check_true(not bool(site_result.get("ok", true)), "strict growth refuses site work outside the lot")
	check_true(lot.get_building_ids().is_empty(), "the site refusal leaves the lot vacant")
	# A request whose selected variant no longer matches the resolved blueprint is
	# refused: growth must never place the wrong elevation.
	var mismatch := request.duplicate(true)
	mismatch["variant_id"] = &"var_not_the_resolved_one"
	var mismatch_result := root.place_growth(mismatch)
	check_eq(StringName(str(mismatch_result.get("reason_code", ""))), &"variant_mismatch",
		"a variant mismatch is refused")
	check_true(lot.get_building_ids().is_empty(), "the mismatch leaves the lot vacant")
	check_eq(root.registry.get_count(), 0, "no refusal inserted a building")
	_finish()


func test_a_failed_reciprocal_association_removes_the_registry_insert() -> void:
	_begin()
	var root := _make_root()
	var manager := _make_manager(RefusingManager)
	var lot := _make_lot(manager)
	if lot == null:
		check_true(false, "the refusing-manager lot is created")
		_finish()
		return
	_make_street()
	_make_pool(manager)
	var runner := DistrictBuildingGrowth.new()
	runner.name = "BC71GrowthFailedInsert"
	get_tree_root().add_child(runner)
	_nodes.append(runner)
	runner.setup(manager)
	var summary := runner.run_cycle(true)
	var request := _request_from_summary(summary)
	check_false(request.is_empty(), "the refusing manager still produces a plan")
	if request.is_empty():
		_finish()
		return
	var announced: Array[StringName] = []
	var spy := func(placed_id: StringName) -> void: announced.append(placed_id)
	EventBus.building_placed.connect(spy)
	var result := root.place_growth(request)
	EventBus.building_placed.disconnect(spy)
	check_true(announced.is_empty(), "a failed reciprocal association announces no placement")
	check_eq(StringName(str(result.get("reason_code", ""))), &"assign_failed",
		"the facade reports the refused association")
	check_eq(root.registry.get_count(), 0, "the failed insert is removed from the registry")
	check_true(lot.get_building_ids().is_empty(), "the failed insert left no lot association")
	_finish()


func test_a_manual_building_keeps_protection_and_variant_through_save_and_load() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _make_lot(manager)
	if lot == null:
		check_true(false, "the manual lot is created")
		_finish()
		return
	var resolved := BlueprintLibrary.resolve_template(TOWER_TEMPLATE, &"", &"")
	var blueprint: BuildingBlueprint = resolved.get("blueprint", null)
	check_true(blueprint != null, "the manual tower resolves")
	if blueprint == null:
		_finish()
		return
	var registry := BuildingRegistry.new()
	registry.name = "BC71ManualRegistry"
	registry.setup(null)
	_nodes.append(registry)
	var instance := _instance(&"bc71_manual", blueprint, Vector3(20.0, 0.0, 20.0))
	instance.parcel_id = lot.id
	check_true(registry.add(instance), "the manual building inserts")
	check_true(manager.assign_building(lot.id, instance.id, true), "the manual association protects the lot")
	check_true(lot.is_locked(), "the manual lot is locked")
	var registry_state := registry.save_state()
	var parcel_state := manager.save_state()
	var restored_registry := BuildingRegistry.new()
	restored_registry.setup(null)
	_nodes.append(restored_registry)
	restored_registry.load_state(registry_state)
	var restored_manager := _make_manager()
	restored_manager.load_state(parcel_state)
	var restored_lot := restored_manager.get_parcel(lot.id)
	var restored_instance := restored_registry.get_instance(instance.id)
	check_true(restored_lot != null and restored_lot.is_locked(), "the lot protection survives")
	check_true(restored_lot != null and restored_lot.has_building(instance.id),
		"the lot association survives")
	check_true(restored_instance != null and restored_instance.parcel_id == lot.id,
		"the building's parcel id survives")
	if restored_instance != null and restored_instance.blueprint != null:
		var identity := RuntimeBake.variant_identity(restored_instance.blueprint)
		check_eq(StringName(str(identity.get("template_id", ""))), TOWER_TEMPLATE,
			"the manual design identity survives")
	restored_registry.shutdown()
	_finish()


# --- community rule on lot-line edits ---------------------------------------


## Sandbox districts enforce "lots only inside a zoned community". Drawing a lot
## already clips to the communities; moving or reshaping an existing lot line
## must not carry it outside them either, and must still work inside them.
func test_a_lot_line_edit_cannot_leave_the_zoned_community() -> void:
	_begin()
	var manager := _make_manager()
	var community := manager.add_community(PackedVector2Array([
		Vector2(-10.0, -10.0), Vector2(70.0, -10.0), Vector2(70.0, 70.0), Vector2(-10.0, 70.0),
	]), "BC71 community")
	check_false(String(community).is_empty(), "the community exists")
	var lot := _make_lot(manager)
	check_true(lot != null, "the lot exists inside the community")
	if lot == null:
		_finish()
		return
	manager.enforce_communities = true
	var before := lot.get_polygon()

	var inside := ParcelBoundaryEdit.prepare(manager, lot.id, PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(60.0, 0.0), Vector2(60.0, 50.0), Vector2(0.0, 50.0),
	]), {"kind": ParcelBoundaryEdit.KIND_SET, "allow_advisories": true})
	check_false(inside.has_code(ParcelBoundaryEdit.CODE_OUTSIDE_COMMUNITY),
		"a line kept inside the community is not refused for it")

	var outside := ParcelBoundaryEdit.prepare(manager, lot.id, PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(90.0, 0.0), Vector2(90.0, 50.0), Vector2(0.0, 50.0),
	]), {"kind": ParcelBoundaryEdit.KIND_SET, "allow_advisories": true})
	check_true(outside.has_code(ParcelBoundaryEdit.CODE_OUTSIDE_COMMUNITY),
		"a line pushed past the community edge names the rule")
	check_false(outside.is_valid(), "and it is blocking")
	check_false(outside.apply(), "so it cannot apply")
	check_eq(manager.get_parcel(lot.id).get_polygon(), before, "the refused edit changes no lot")

	manager.enforce_communities = false
	var unenforced := ParcelBoundaryEdit.prepare(manager, lot.id, PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(90.0, 0.0), Vector2(90.0, 50.0), Vector2(0.0, 50.0),
	]), {"kind": ParcelBoundaryEdit.KIND_SET, "allow_advisories": true})
	check_false(unenforced.has_code(ParcelBoundaryEdit.CODE_OUTSIDE_COMMUNITY),
		"a district without the rule keeps the old behaviour")
	_finish()


# --- Studio authoring found by the windowed release run ----------------------


func _studio_draw(session: BuildingStudio.StudioSession, tool_id: StringName, a: Vector2, b: Vector2) -> bool:
	if not session.select_tool(tool_id) or not session.begin_gesture(a, {}):
		return false
	session.update_gesture(b)
	return session.end_gesture()


func _story_details(session: BuildingStudio.StudioSession) -> Array:
	var features: Variant = session.draft.get_story(session.active_story_id()).get("features", {})
	return (features as Dictionary).get("details", []) if features is Dictionary else []


## Two towers on an upper storey: a balcony anchors exactly on its block wall and
## faces out, and a skybridge spans the gap between the towers.
func test_studio_balcony_and_skybridge_anchor_on_block_walls() -> void:
	_begin()
	var session := BuildingStudio.StudioSession.new(null)
	check_true(_studio_draw(session, &"block", Vector2(0, 0), Vector2(10, 12)), "the west tower is drawn")
	check_true(session.request_editor_action(&"add_block", {
		"story_id": session.active_story_id(), "rect": Rect2(14, 0, 10, 12)}), "the east tower is added")
	for _i in 3:
		session.duplicate_story()
	check_true(session.select_story_by_index(3), "an upper storey is active")
	check_true(_studio_draw(session, &"balcony", Vector2(5, 12), Vector2(5, 12)), "a balcony places on the wall")
	check_true(_studio_draw(session, &"bridge", Vector2(10, 6), Vector2(14, 6)),
		"a skybridge places between the towers: %s" % session.features.get_refusal())
	var context := ExteriorDetails.context_from_stories(session.draft.get_stories(), 0.0)
	var seen := {}
	for row in _story_details(session):
		var placement := DetailPlacement.from_dict(row)
		var result := ExteriorDetails.evaluate(placement, context)
		seen[placement.descriptor_id] = true
		check_eq(StringName(str(result["anchor"].get("status", ""))), &"exact",
			"the %s anchors exactly on its block wall" % placement.descriptor_id)
		check_true(bool(result.get("usable", false)), "the %s is usable" % placement.descriptor_id)
		check_false(_has_fallback(result), "the %s raises no missing-wall warning" % placement.descriptor_id)
		if placement.descriptor_id == &"balcony":
			var normal: Vector2 = result["anchor"]["normal"]
			check_true(normal.dot(Vector2(0, 1)) > 0.99, "the balcony faces out of the tower")
		if placement.descriptor_id == &"bridge":
			check_almost(float((result.get("quantities", {}) as Dictionary).get("span_m", 0.0)), 4.0, 0.01,
				"the skybridge spans the 4 m gap")
	check_true(seen.has(&"balcony") and seen.has(&"bridge"), "both details are stored")
	_finish()


func _has_fallback(result: Dictionary) -> bool:
	for issue in result.get("issues", []) as Array:
		if StringName(str((issue as Dictionary).get("code", ""))) == DetailsSolver.ISSUE_ATTACHMENT_FALLBACK:
			return true
	return false


## A curved storefront on a 4.5 m lobby is 4.5 m tall and takes glazing; Duplicate
## Story copies the curve with the glazing, so the design stays saveable, and one
## undo removes the whole copy.
func test_studio_curve_follows_the_story_and_survives_duplicate_story() -> void:
	_begin()
	var session := BuildingStudio.StudioSession.new(null)
	check_true(_studio_draw(session, &"block", Vector2(0, 0), Vector2(24, 12)), "the podium is drawn")
	check_true(session.request_editor_action(&"feature_action", {"op": &"set_story_height",
		"story_id": session.active_story_id(), "height": 4.5, "propagate": false}), "the lobby is 4.5 m")
	check_true(_studio_draw(session, MassingCatalog.TOOL_ARC, Vector2(4, 12), Vector2(20, 12)), "the arc is drawn")
	var curves: Array = session.features.plan()[MassingPlan.BUCKET_CURVES]
	check_eq(curves.size(), 1, "one curve")
	if curves.size() != 1:
		_finish()
		return
	check_almost(float((curves[0] as Dictionary)["height"]), 4.5, 0.001, "the curve is as tall as the lobby")
	var apex := MassingCurve.handle_point(curves[0], MassingCurve.HANDLE_BULGE)
	check_true(_studio_draw(session, &"storefront", apex, apex),
		"storefront glazing fits the curve: %s" % session.features.get_refusal())
	var undo_before := session.history.get_undo_count()
	check_true(session.duplicate_story(), "the lobby duplicates")
	check_eq(session.history.get_undo_count(), undo_before + 1, "the duplicate is one undo entry")
	curves = session.features.plan()[MassingPlan.BUCKET_CURVES]
	check_eq(curves.size(), 2, "the copy has its own curve")
	check_true(session.can_save(), "the duplicated design is saveable: %s" % session.blocking_reason())
	check_true(session.history.undo(), "one undo")
	check_eq(session.draft.get_story_count(), 1, "the copied storey is gone")
	check_eq((session.features.plan()[MassingPlan.BUCKET_CURVES] as Array).size(), 1, "and so is its curve")
	_finish()


## Stairs anchor on a split-level pad edge, even away from every wall.
func test_studio_stairs_anchor_on_a_pad_edge_away_from_walls() -> void:
	_begin()
	var session := BuildingStudio.StudioSession.new(null)
	check_true(_studio_draw(session, &"block", Vector2(0, 0), Vector2(24, 12)), "the podium is drawn")
	check_true(_studio_draw(session, MassingCatalog.TOOL_PLATFORM, Vector2(24, 0), Vector2(32, 8)), "a pad is drawn")
	check_true(session.select_tool(MassingCatalog.TOOL_ACCESS), "the access tool selects")
	check_false(session.hover_preview(Vector2(28, 8)).is_empty(), "hovering a pad edge previews the stair")
	check_true(session.begin_gesture(Vector2(28, 8), {}) and session.end_gesture(),
		"stairs place on the pad edge 4 m from the wall: %s" % session.features.get_refusal())
	check_eq((session.features.plan()[MassingPlan.BUCKET_ACCESS] as Array).size(), 1, "the stair is stored")
	check_true(session.select_tool(MassingCatalog.TOOL_ACCESS), "the access tool is still armed")
	check_false(session.begin_gesture(Vector2(60, 60), {}), "open ground with no pad is refused")
	check_true(session.features.get_refusal().contains("pad"), "and the refusal names the pad edge")
	_finish()


## Frame view on a tall design frames the active storey, not the ground.
func test_studio_frame_view_follows_the_active_storey() -> void:
	_begin()
	var packed := load("res://systems/building_editor/BuildingStudio.tscn") as PackedScene
	var studio := packed.instantiate() as BuildingStudio
	get_tree_root().add_child(studio)
	_nodes.append(studio)
	studio.open(null)
	var session := studio.get_session()
	check_true(_studio_draw(session, &"block", Vector2(0, 0), Vector2(12, 8)), "a block is drawn")
	while session.draft.get_story_count() < 12:
		session.duplicate_story()
	check_true(session.select_story_by_index(0), "the ground storey is active")
	check_true(session.request_editor_action(&"frame_view"), "Frame view runs")
	check_almost(studio.studio_camera.target.y, BuildingStudio.FRAME_TARGET_LIFT, 0.001,
		"the ground storey frames at the old height")
	check_true(session.select_story_by_index(11), "the top storey is active")
	check_true(session.request_editor_action(&"frame_view"), "Frame view runs again")
	check_almost(studio.studio_camera.target.y, session.story_base_y() + BuildingStudio.FRAME_TARGET_LIFT, 0.001,
		"the top storey is framed at its own height")
	var plane := studio.studio_camera.unproject_position(Vector3(6, session.story_base_y(), 4))
	var size := Vector2(studio.studio_viewport.size)
	check_true(Rect2(Vector2.ZERO, size).has_point(plane), "the top storey's plan is on screen")
	studio.close()
	_finish()
