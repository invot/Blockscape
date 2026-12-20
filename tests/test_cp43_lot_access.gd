extends "res://tests/TestCase.gd"
## CP4.3 (lanes Z + B): lot access, garage orientation and the growth rule.
##
## A lot that backs onto an alley grows a house whose garage faces the alley. The
## lot carries the intent (`garage`, `frontage_dir`, `access_dir`); the design carries
## the garage (BC3.4 `features.site`). `LotAccessOrientation` is the one owner that
## turns the two into a rotation, the lot policy raises the advisory, and automatic
## growth refuses a candidate whose garage faces the wrong way.
##
## Every assertion fails if the feature is removed. Nothing here reads a pixel or
## writes a save.


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	SelectionService.clear_selection()
	SelectionService.clear_hover()


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _parcel(
	points: PackedVector2Array,
	parcel_id: String,
	community_id: StringName = &""
) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	parcel.assign_polygon(points, 0.0)
	parcel.community_id = community_id
	return parcel


## A 20 x 30 lot: street to the south, so the frontage faces −Z.
func _alley_lot(manager: ParcelManager, community_name: String = "Riverside") -> ZoneParcel:
	var community_id := manager.add_community(_rect(-20, -20, 80, 80), community_name)
	var parcel := _parcel(_rect(0, 0, 20, 30), "lot_alley", community_id)
	parcel.frontage_dir = Vector2(0, -1)
	parcel.access_dir = Vector2(0, 1)
	parcel.garage = LotAccessOrientation.GARAGE_REAR_ALLEY
	manager.add_parcel(parcel)
	return parcel


## The design: a stock shell that carries a BC3.4 garage row, or one without.
func _design(with_garage: bool = true, side_load: bool = false) -> BuildingBlueprint:
	var blueprint := StockBlueprints.default_blueprint()
	if not with_garage:
		return blueprint
	blueprint.authoring = {
		"version": 1,
		"title": "Garage house",
		"stories": [{"story_id": "s1", "height": 3.0, "blocks": [], "components": [], "features": {}}],
		"features": {
			"site": [{
				"item_id": "garage_1",
				"kind": "garage",
				"position": Vector2.ZERO,
				"rotation": 0.0,
				"points": PackedVector2Array(),
				"controls": {"side_load": side_load, "mount": "attached", "bays": 2},
			}],
		},
		"options": {},
	}
	return blueprint


func _hit(point: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(point.x, 0.0, point.y)}


func _press(point: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	return event


func _release(point: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = point
	return event


func _motion(point: Vector2, relative: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.relative = relative
	return event


func _codes(issues: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not (issues is Array):
		return out
	for raw in issues as Array:
		if raw is Dictionary:
			out.append(StringName(((raw as Dictionary).get("code", ""))))
	return out


## The BC7.1 library seam, backed by one blueprint (the BC6.2 fake's shape).
class FakeLibrary extends RefCounted:
	var rows: Array[Dictionary] = []
	var designs: Dictionary = {}

	func list_templates() -> Array[Dictionary]:
		return rows

	func resolve_template(
		template_id: StringName,
		variant_id: StringName,
		colorway_id: StringName
	) -> Dictionary:
		var key := "%s:%s:%s" % [String(template_id), String(variant_id), String(colorway_id)]
		var blueprint: BuildingBlueprint = designs.get(key, null)
		if blueprint == null:
			return {"ok": false, "reason_code": &"template_missing", "blueprint": null}
		return {
			"ok": true,
			"blueprint": blueprint,
			"template_id": template_id,
			"variant_id": variant_id,
			"colorway_id": colorway_id,
			"shell_cents": 1_250_000,
		}


## A plain 10 × 8 shell; authoring is added by the caller when a site plan is needed.
func _box(width := 10.0, depth := 8.0) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bp_growth_garage"
	blueprint.name = "Growth Garage Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## The canonical BC3.4 site plan: `[SitePlan.to_dict(plan)]`, one garage item on
## the shell's front face (the candidate's local space centres the envelope).
func _garage_plan(plan_rotation: float = 0.0, position := Vector2(5, 4)) -> Dictionary:
	var plan := SitePlan.blank(Vector2.ZERO, plan_rotation)
	return SitePlan.with_item(plan, SiteCatalog.make_item(
		&"garage", position, 0.0, {"item_id": "garage_1"}
	))


func _growth_library(blueprint: BuildingBlueprint) -> FakeLibrary:
	var library := FakeLibrary.new()
	library.rows = [{
		"template_id": "tmpl_growth",
		"blueprint_id": String(blueprint.id),
		"name": "Growth Garage",
		"variants": [{"variant_id": "var_a"}],
		"colorways": [{"colorway_id": "cw_a"}],
		"selected": {"variant_id": "var_a", "colorway_id": "cw_a"},
	}]
	library.designs["tmpl_growth:var_a:cw_a"] = blueprint
	return library


func _growth_pool() -> DistrictBuildingPool:
	var pool := DistrictBuildingPool.new()
	pool.set_seed(4242)
	pool.add_entry(&"tmpl_growth", &"", &"")
	return pool


# --- ParcelTool: community lots belong to the planner -----------------------

func test_parcel_tool_refuses_to_reshape_a_community_lot() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var before := parcel.get_polygon()

	var actions: Array = []
	var handler := func(action: StringName, target: Object) -> void:
		actions.append({"action": action, "target": target})
	var toasts: Array[String] = []
	var toast_handler := func(_severity: int, message: String) -> void:
		toasts.append(message)
	var notice_handler := func(notice: Dictionary) -> void:
		toasts.append(str(notice.get("text", "")))
	EventBus.action_requested.connect(handler)
	EventBus.toast.connect(toast_handler)
	EventBus.notice_posted.connect(notice_handler)

	var tool := ParcelTool.new()
	tool.manager = manager
	tool.set_option(&"mode", "Reshape")
	var consumed := tool.handle_pointer(_press(Vector2(10, 10)), _hit(Vector2(10, 10)))

	EventBus.action_requested.disconnect(handler)
	EventBus.toast.disconnect(toast_handler)
	EventBus.notice_posted.disconnect(notice_handler)

	check_true(consumed, "the click is consumed so the draft never starts")
	check_false(tool.is_armed(), "no reshape stroke is armed on a community lot")
	check_eq(CommandStack.get_undo_count(), 0, "a refused reshape writes no command")
	check_eq(parcel.get_polygon(), before, "the community lot keeps its outline")
	check_eq(actions.size(), 1, "one planner request is sent")
	check_eq(StringName(str(actions[0]["action"])), &"edit_community", "the request is edit_community")
	var target: Variant = actions[0]["target"]
	check_true(target is ZoneParcel, "the request carries the lot as its Object")
	if target is ZoneParcel:
		check_eq((target as ZoneParcel).community_id, parcel.community_id, "the payload names the community")
	check_true(toasts.size() == 1 and toasts[0].contains("Riverside"), "the toast names the community")
	check_true(toasts.size() == 1 and toasts[0].contains("planner"), "the toast points at the planner")
	tool.free()
	_dispose(manager)


func test_parcel_tool_refuses_to_erase_a_community_lot_but_still_erases_a_drawn_one() -> void:
	_begin()
	var manager := _make_manager()
	var community_lot := _alley_lot(manager)
	var drawn := _parcel(_rect(100, 0, 20, 20), "lot_drawn")
	manager.add_parcel(drawn)

	var tool := ParcelTool.new()
	tool.manager = manager
	tool.set_option(&"mode", "Erase")

	tool.handle_pointer(_press(Vector2(0, 0)), _hit(Vector2(0, 0)))
	tool.handle_pointer(_motion(Vector2(20, 20)), _hit(Vector2(20, 20)))
	tool.handle_pointer(_release(Vector2(20, 20)), _hit(Vector2(20, 20)))

	check_ne(manager.get_parcel(community_lot.id), null, "the community lot survives the erase")
	check_eq(CommandStack.get_undo_count(), 0, "the refused erase writes no command")

	tool.handle_pointer(_press(Vector2(100, 0)), _hit(Vector2(100, 0)))
	tool.handle_pointer(_motion(Vector2(120, 20)), _hit(Vector2(120, 20)))
	tool.handle_pointer(_release(Vector2(120, 20)), _hit(Vector2(120, 20)))

	check_eq(manager.get_parcel(drawn.id), null, "a drawn lot still erases")
	check_eq(CommandStack.get_undo_count(), 1, "the drawn lot erase is one command")
	tool.free()
	_dispose(manager)


# --- LotAccessOrientation ---------------------------------------------------

func test_the_garage_faces_the_alley() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var orientation := LotAccessOrientation.orient(parcel, _design())

	check_true(bool(orientation["ok"]), "the lot supplies a direction")
	check_eq(StringName(orientation["garage_side"]), &"rear_alley", "the lot's garage intent is rear_alley")
	check_true(bool(orientation["has_garage"]), "the design's garage is found")
	check_almost(float(orientation["rotation_y"]), 0.0, 0.001, "the garage already faces +Z")
	var door: Vector2 = (orientation["door_dir"] as Vector2).rotated(-float(orientation["rotation_y"]))
	check_almost(door.x, 0.0, 0.001, "the door faces across the alley axis")
	check_almost(door.y, 1.0, 0.001, "the door faces the alley")
	check_eq((orientation["issues"] as Array).size(), 0, "a garage design raises no advisory")

	parcel.access_dir = Vector2(-1, 0)
	var sideways := LotAccessOrientation.orient(parcel, _design())
	check_almost(float(sideways["rotation_y"]), -PI * 0.5, 0.001, "an alley to the west turns the house")
	var turned: Vector2 = (sideways["door_dir"] as Vector2).rotated(-float(sideways["rotation_y"]))
	check_almost(turned.x, -1.0, 0.001, "the turned door faces west")
	check_almost(turned.y, 0.0, 0.001, "the turned door no longer faces south")
	_dispose(manager)


func test_front_and_corner_lots_turn_the_right_face_to_the_street() -> void:
	_begin()
	var manager := _make_manager()
	var community_id := manager.add_community(_rect(-40, -40, 120, 120), "Corner")

	var front := _parcel(_rect(0, 0, 20, 30), "lot_front", community_id)
	front.frontage_dir = Vector2(1, 0)
	front.garage = LotAccessOrientation.GARAGE_FRONT
	manager.add_parcel(front)
	var front_orientation := LotAccessOrientation.orient(front, _design())
	check_almost(float(front_orientation["rotation_y"]), PI * 0.5, 0.001, "a front lot turns its front east")
	var front_door: Vector2 = (front_orientation["door_dir"] as Vector2).rotated(-float(front_orientation["rotation_y"]))
	check_almost(front_door.x, 1.0, 0.001, "the front-load door faces the street")

	var corner := _parcel(_rect(40, 0, 30, 30), "lot_corner", community_id)
	corner.frontage_dir = Vector2(1, 0)
	corner.access_dir = Vector2(0, -1)
	corner.garage = LotAccessOrientation.GARAGE_SIDE_TURN
	manager.add_parcel(corner)
	var corner_orientation := LotAccessOrientation.orient(corner, _design(true, true))
	check_eq(StringName(corner_orientation["garage_side"]), &"side_turn", "the corner lot's intent is side_turn")
	var side_door: Vector2 = (corner_orientation["door_dir"] as Vector2).rotated(-float(corner_orientation["rotation_y"]))
	check_almost(side_door.x, 0.0, 0.001, "a side-turn door faces the side street")
	check_almost(side_door.y, -1.0, 0.001, "a side-turn door faces south, not east")
	_dispose(manager)


func test_a_design_without_a_garage_is_an_advisory() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var orientation := LotAccessOrientation.orient(parcel, _design(false))

	var codes := _codes(orientation["issues"])
	check_eq(codes.size(), 1, "a garage-less design reports exactly one advisory")
	check_true(codes.has(&"no_garage_for_alley"), "the advisory names the alley")
	var issue: Dictionary = (orientation["issues"] as Array)[0]
	check_eq(StringName(issue.get("severity", &"")), &"advisory", "it is never a block")
	check_true(bool(orientation["matches"]), "no garage is not an orientation mismatch")
	check_false(bool(orientation["has_garage"]), "the design really has no garage")

	# A manually turned design still only warns about the missing garage.
	var turned := LotAccessOrientation.evaluate(parcel, _design(false), PI * 0.5)
	check_true(bool(turned["matches"]), "a garage-less design cannot be mismatched")
	check_true(_codes(turned["issues"]).has(&"no_garage_for_alley"),
		"the advisory survives a manual turn")
	_dispose(manager)


func test_a_legacy_parcel_without_planner_fields_is_untouched() -> void:
	_begin()
	var manager := _make_manager()
	var legacy := _parcel(_rect(0, 0, 20, 30), "lot_legacy")
	manager.add_parcel(legacy)
	var orientation := LotAccessOrientation.orient(legacy, _design(false))

	check_false(bool(orientation["ok"]), "a lot with no garage intent has no default rotation")
	check_eq(float(orientation["rotation_y"]), 0.0, "the old angle is kept")
	check_eq((orientation["issues"] as Array).size(), 0, "an old lot is never warned about")
	check_eq(LotAccessOrientation.required_direction(legacy), Vector2.ZERO,
		"the policy has nothing to require on an old lot")
	_dispose(manager)


# --- BuildingLotPolicy: advisory for manual, filter for growth ---------------

func test_garage_access_is_advisory_for_manual_placement_and_filters_growth() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var shell: Array[PackedVector2Array] = [_rect(2, 2, 16, 24)]

	var correct := BuildingLotPolicy.evaluate(shell, _rect(6, 26, 8, 4), parcel)
	check_true(bool(correct["ok"]), "the right apron is allowed")
	check_true(bool(correct["can_apply"]), "the right apron applies without a question")
	check_false(_codes(correct["issues"]).has(&"garage_access"), "a garage on the alley is not flagged")

	var wrong := BuildingLotPolicy.evaluate(shell, _rect(6, 0, 8, 4), parcel)
	check_true(bool(wrong["ok"]), "a wrong orientation is not a block")
	check_false(bool(wrong["can_apply"]), "a wrong orientation needs an acknowledgement")
	check_true(_codes(wrong["issues"]).has(&"garage_access"), "the policy names garage_access")
	check_true(_codes(wrong["unacknowledged"]).has(&"garage_access"), "the advisory is offered")
	var issue: Dictionary = (wrong["unacknowledged"] as Array)[0]
	check_eq(StringName(issue.get("severity", &"")), &"advisory", "it is advisory for a player")

	var acknowledged := BuildingLotPolicy.evaluate(shell, _rect(6, 0, 8, 4), parcel,
		{BuildingLotPolicy.KEY_ACKNOWLEDGED: [&"garage_access"]})
	check_true(bool(acknowledged["can_apply"]), "the player may acknowledge and keep their angle")

	var growth := BuildingLotPolicy.evaluate_for_growth(shell, _rect(6, 0, 8, 4), parcel)
	check_false(bool(growth["eligible"]), "growth never places the wrong orientation")
	var growth_ok := BuildingLotPolicy.evaluate_for_growth(shell, _rect(6, 26, 8, 4), parcel)
	check_true(bool(growth_ok["eligible"]), "growth still places the right one")

	# A lot that names no garage and a design with no hardscape are both untouched.
	var plain := _parcel(_rect(60, 0, 20, 30), "lot_plain")
	manager.add_parcel(plain)
	var quiet := BuildingLotPolicy.evaluate([_rect(62, 2, 16, 24)], PackedVector2Array(), plain)
	check_false(_codes(quiet["issues"]).has(&"garage_access"), "a lot with no intent is never flagged")
	var empty_site := BuildingLotPolicy.evaluate(shell, PackedVector2Array(), parcel)
	check_false(_codes(empty_site["issues"]).has(&"garage_access"),
		"with no hardscape there is no evidence, so the rule stays silent")
	_dispose(manager)


func test_growth_rechecks_the_planned_rotation_before_placing() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var growth := DistrictBuildingGrowth.new()
	var request := {"blueprint": _design(), "rotation_deg": 0.0}

	check_eq(growth._orientation_problem(parcel, request), "",
		"the planned angle that faces the alley passes")
	var wrong := {"blueprint": _design(), "rotation_deg": 90.0}
	check_ne(growth._orientation_problem(parcel, wrong), "",
		"a candidate turned away from the alley is refused")
	var garage_less := {"blueprint": _design(false), "rotation_deg": 90.0}
	check_eq(growth._orientation_problem(parcel, garage_less), "",
		"a design with no garage has no orientation to check")
	growth.free()
	_dispose(manager)


# --- PlaceBuildingTool: default rotation, manual turn preserved --------------

func test_the_erase_preview_never_refunds_a_community_lot() -> void:
	_begin()
	var manager := _make_manager()
	var community_lot := _alley_lot(manager)
	var drawn := _parcel(_rect(100, 0, 20, 20), "lot_drawn")
	manager.add_parcel(drawn)

	var tool := ParcelTool.new()
	tool.manager = manager
	tool.set_option(&"mode", "Erase")

	tool.handle_pointer(_press(Vector2(0, 0)), _hit(Vector2(0, 0)))
	tool.handle_pointer(_motion(Vector2(20, 20)), _hit(Vector2(20, 20)))
	var planner_quote := tool.get_cost_preview()
	check_eq(int(planner_quote["total_cents"]), 0, "a refused community lot advertises no refund")
	var labels := _row_labels(planner_quote.get("items", []))
	check_true(_has_label(labels, "community lot"), "the preview says the lot stays with the planner")
	check_true(community_lot.get_area() > 0.0, "the lot really is worth a refund otherwise")

	tool.handle_pointer(_release(Vector2(20, 20)), _hit(Vector2(20, 20)))
	tool.handle_pointer(_press(Vector2(100, 0)), _hit(Vector2(100, 0)))
	tool.handle_pointer(_motion(Vector2(120, 20)), _hit(Vector2(120, 20)))
	var drawn_quote := tool.get_cost_preview()
	check_true(float(drawn_quote["total_cents"]) > 0.0, "a drawn lot still quotes its refund")
	tool.handle_pointer(_release(Vector2(120, 20)), _hit(Vector2(120, 20)))
	tool.free()
	_dispose(manager)


func test_the_required_rotation_seeds_growth_candidates() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var growth := DistrictBuildingGrowth.new()

	var alley := growth._required_rotations(parcel)
	check_eq(alley.size(), 2, "both BC3.4 garage mounts are seeded")
	check_almost(alley[0], 0.0, 0.001, "the front-load mount faces the +Z alley at 0 degrees")
	check_almost(alley[1], 90.0, 0.001, "the side-load mount faces the +Z alley at 90 degrees")

	parcel.access_dir = Vector2(-1, 0)
	var west := growth._required_rotations(parcel)
	check_eq(west.size(), 2, "the mounts move with the alley")
	check_almost(west[0], 90.0, 0.001, "the front-load mount opens west at +90 degrees")
	check_almost(absf(west[1]), 180.0, 0.001, "the side-load mount opens west at 180 degrees")

	parcel.garage = LotAccessOrientation.GARAGE_SIDE_TURN
	var corner := growth._required_rotations(parcel)
	check_eq(corner.size(), 2, "a side turn tries the same two mounts")
	check_almost(corner[0], 90.0, 0.001, "the front-load mount opens to the side street at +90 degrees")
	check_almost(absf(corner[1]), 180.0, 0.001, "the side-load mount opens to the side street at 180 degrees")

	var plain := _parcel(_rect(60, 0, 20, 30), "lot_plain")
	manager.add_parcel(plain)
	check_true(growth._required_rotations(plain).is_empty(), "a lot with no garage intent seeds nothing")

	var garage_refusal := {
		"reason": DistrictBuildingGrowthPolicy.REASON_NO_FIT,
		"strict": {"codes": [&"garage_access"]},
	}
	check_true(growth._refused_by_orientation(garage_refusal), "a garage-access refusal is reseeded")
	check_false(growth._refused_by_orientation({
		"reason": DistrictBuildingGrowthPolicy.REASON_NO_FIT,
		"strict": {"codes": [&"setback_overhang"]},
	}), "another refusal is left alone")
	check_false(growth._refused_by_orientation({
		"reason": DistrictBuildingGrowthPolicy.REASON_CHOSEN,
		"strict": {"codes": [&"garage_access"]},
	}), "a chosen step is never reseeded")
	growth.free()
	_dispose(manager)


func test_growth_reseeds_a_garage_refusal_at_the_required_rotation() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _alley_lot(manager)
	var blueprint := _box()
	blueprint.authoring = {
		"version": 1,
		"title": "Growth garage",
		"stories": [{"story_id": "s1", "height": 3.0, "blocks": [], "components": [], "features": {}}],
		"features": {"site": SitePlan.to_feature(_garage_plan())},
		"options": {},
	}
	# The fixture really carries a garage, and turning it away is a real mismatch: the
	# seed is what makes the lot placeable, not a silent rule.
	check_true(bool(LotAccessOrientation.orient(parcel, blueprint)["has_garage"]),
		"the fixture design carries a garage")
	check_false(bool(LotAccessOrientation.evaluate(parcel, blueprint, deg_to_rad(-90.0))["matches"]),
		"a quarter turn away from the alley is a mismatch")
	var library := _growth_library(blueprint)
	var pool := _growth_pool()
	var revision := manager.get_parcel_revision(parcel.id)
	var context := {
		"library": library,
		"resolver": library,
		"seed": 4242,
		"limit": DistrictBuildingGrowth.MAX_PLACEMENTS_PER_CYCLE,
		"parcel_revisions": {parcel.id: revision},
	}
	var refused := {
		"ok": false,
		"status": DistrictBuildingGrowthPolicy.STATUS_REFUSED,
		"chosen": 0,
		"steps": [{
			"parcel_id": parcel.id,
			"parcel_revision": revision,
			"reason": DistrictBuildingGrowthPolicy.REASON_NO_FIT,
			"strict": {"codes": [&"garage_access"]},
		}],
	}
	var growth := DistrictBuildingGrowth.new()
	growth.setup(manager)
	var seeded := growth._seed_plan_rotations(refused, pool, context)
	var steps: Array = seeded.get("steps", [])
	check_eq(steps.size(), 1, "the plan keeps one step per lot")
	var step: Dictionary = steps[0]
	check_eq(StringName(str(step.get("reason", &""))), DistrictBuildingGrowthPolicy.REASON_CHOSEN,
		"the refused lot is placed once its rotation is seeded")
	check_almost(float(step.get("rotation_deg", 99.0)), 0.0, 0.001,
		"the seeded candidate uses the lot-facing rotation")
	check_eq(StringName(str(seeded.get("status", &""))), DistrictBuildingGrowthPolicy.STATUS_PLANNED,
		"a seeded placement makes the plan planned")
	check_eq(int(seeded.get("chosen", 0)), 1, "the chosen count follows the seeded step")

	# A refusal that is not about orientation is returned untouched, as is a plan
	# whose affected lot names no garage intent.
	var other := refused.duplicate(true)
	other["steps"][0]["strict"]["codes"] = [&"setback_overhang"]
	var untouched := growth._seed_plan_rotations(other, pool, context)
	check_eq(StringName(str(untouched["steps"][0]["reason"])), DistrictBuildingGrowthPolicy.REASON_NO_FIT,
		"a setback refusal keeps its reason")
	growth.free()
	_dispose(manager)


func test_garage_info_reads_the_canonical_site_plan() -> void:
	_begin()
	var blueprint := _box()
	blueprint.authoring = {
		"version": 1,
		"title": "Canonical site",
		"stories": [{"story_id": "s1", "height": 3.0, "blocks": [], "components": [], "features": {}}],
		"features": {"site": SitePlan.to_feature(_garage_plan(PI * 0.5))},
		"options": {},
	}
	var info := LotAccessOrientation.garage_info(blueprint)
	check_true(bool(info["has_garage"]), "a canonical plan's garage is found")
	var door: Vector2 = info["dir"]
	check_almost(door.x, -1.0, 0.001, "the plan's quarter turn moves the door to −X")
	check_almost(door.y, 0.0, 0.001, "the door no longer opens on +Z")

	# The looser bare-item form is accepted with the same result shape.
	var bare := _box()
	bare.authoring = {
		"version": 1,
		"title": "Bare rows",
		"stories": [{"story_id": "s1", "height": 3.0, "blocks": [], "components": [], "features": {}}],
		"features": {"site": [{
			"item_id": "garage_1", "kind": "garage", "position": Vector2.ZERO,
			"rotation": 0.0, "controls": {"side_load": false},
		}]},
		"options": {},
	}
	check_true(bool(LotAccessOrientation.garage_info(bare)["has_garage"]), "a bare garage row is found too")


func _row_labels(rows: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (rows is Array):
		return out
	for raw in rows as Array:
		if raw is Dictionary:
			out.append(str((raw as Dictionary).get("label", "")))
	return out


func _has_label(labels: Array[String], needle: String) -> bool:
	for label in labels:
		if label.contains(needle):
			return true
	return false


func test_the_ghost_defaults_to_the_lot_rotation_and_keeps_a_manual_turn() -> void:
	_begin()
	var manager := _make_manager()
	var community_id := manager.add_community(_rect(-40, -40, 200, 200), "Orientation")
	var east_lot := _parcel(_rect(0, 0, 20, 30), "lot_east", community_id)
	east_lot.frontage_dir = Vector2(1, 0)
	manager.add_parcel(east_lot)
	var north_lot := _parcel(_rect(60, 0, 20, 30), "lot_north", community_id)
	north_lot.frontage_dir = Vector2(0, 1)
	manager.add_parcel(north_lot)

	# A shell with no authored garage keeps the quote free of site work; the default
	# angle still comes from the lot's frontage.
	var tool := PlaceBuildingTool.new(_design(false), null, null)

	tool.handle_pointer(_motion(Vector2(10, 10)), _hit(Vector2(10, 10)))
	check_almost(tool.rotation_rad, -PI * 0.5, 0.001, "the first community lot supplies the default angle")
	var hinted: Dictionary = tool.placement.get("orientation", {})
	check_true(bool(hinted.get("ok", false)), "the placement publishes its orientation")
	check_false(bool(hinted.get("has_garage", true)), "the design's missing garage is reported")

	# Untouched ghosts adopt each lot's own default.
	tool.handle_pointer(_motion(Vector2(70, 10)), _hit(Vector2(70, 10)))
	check_almost(absf(tool.rotation_rad), PI, 0.001, "another lot defaults the untouched ghost")
	tool.handle_pointer(_motion(Vector2(10, 10)), _hit(Vector2(10, 10)))
	check_almost(tool.rotation_rad, -PI * 0.5, 0.001, "and the first lot defaults it again")

	# An explicit turn owns the angle from then on, across lots and empty ground.
	var key := InputEventKey.new()
	key.physical_keycode = KEY_R
	key.pressed = true
	tool.handle_pointer(key, {})
	var manual := tool.rotation_rad
	check_ne(manual, -PI * 0.5, "R still rotates freely")

	tool.handle_pointer(_motion(Vector2(11, 10)), _hit(Vector2(11, 10)))
	check_almost(tool.rotation_rad, manual, 0.0001, "the manual angle survives the next hover")

	tool.handle_pointer(_motion(Vector2(40, 10)), _hit(Vector2(40, 10)))
	check_almost(tool.rotation_rad, manual, 0.0001, "empty ground does not reset a manual angle")
	tool.handle_pointer(_motion(Vector2(70, 10)), _hit(Vector2(70, 10)))
	check_almost(tool.rotation_rad, manual, 0.0001, "a later lot does not reset a manual angle either")
	tool.free()
	_dispose(manager)


## "Fit to lot" places the whole house inside a planned lot, wherever in it you click.
func test_a_click_at_the_edge_of_a_planned_lot_still_fits_the_house() -> void:
	_begin()
	var manager := _make_manager()
	var community_id := manager.add_community(_rect(-40, -40, 200, 200), "Fit")
	var lot := _parcel(_rect(0, 0, 20, 30), "lot_east", community_id)
	lot.frontage_dir = Vector2(1, 0)
	manager.add_parcel(lot)
	GridManager.lot_size = Vector2(18, 28)
	var tool := PlaceBuildingTool.new(StockBlueprints.find(&"stock_cottage"), null, null)
	tool.handle_pointer(_motion(Vector2(1, 1)), _hit(Vector2(1, 1)))
	var footprint: PackedVector2Array = tool.placement.get("footprint", PackedVector2Array())
	check_true(footprint.size() >= 4, "there is a house to place")
	for point in footprint:
		check_true(Rect2(0, 0, 20, 30).grow(0.01).has_point(point), "the corner %s is on the lot" % point)
	check_almost(tool.rotation_rad, -PI * 0.5, 0.001, "and its front door faces the street")
	tool.free()
	_dispose(manager)


func test_a_manual_rotation_before_entering_a_lot_is_preserved() -> void:
	_begin()
	var manager := _make_manager()
	var community_id := manager.add_community(_rect(-40, -40, 200, 200), "Orientation")
	var east_lot := _parcel(_rect(0, 0, 20, 30), "lot_east", community_id)
	east_lot.frontage_dir = Vector2(1, 0)
	manager.add_parcel(east_lot)

	# Turn the ghost on empty ground before it ever touches a planned lot.
	var tool := PlaceBuildingTool.new(_design(false), null, null)
	tool.handle_pointer(_motion(Vector2(150, 150)), _hit(Vector2(150, 150)))
	var key := InputEventKey.new()
	key.physical_keycode = KEY_COMMA
	key.pressed = true
	tool.handle_pointer(key, {})
	var manual := tool.rotation_rad
	check_ne(manual, 0.0, "the fine key turned the ghost on open ground")

	tool.handle_pointer(_motion(Vector2(10, 10)), _hit(Vector2(10, 10)))
	check_almost(tool.rotation_rad, manual, 0.0001, "entering a planned lot keeps the player's angle")
	var hinted: Dictionary = tool.placement.get("orientation", {})
	check_true(bool(hinted.get("ok", false)), "the lot still reports its own required angle")
	tool.free()
	_dispose(manager)


func test_relocation_and_activation_keep_their_legacy_angles() -> void:
	_begin()
	var manager := _make_manager()
	var community_id := manager.add_community(_rect(-40, -40, 200, 200), "Orientation")
	var east_lot := _parcel(_rect(0, 0, 20, 30), "lot_east", community_id)
	east_lot.frontage_dir = Vector2(1, 0)
	manager.add_parcel(east_lot)

	var instance := BuildingInstance.new()
	instance.id = &"bld_review"
	instance.blueprint = _design(false)
	instance.blueprint_id = instance.blueprint.id
	instance.transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(10.0, 0.0, 10.0))

	var tool := PlaceBuildingTool.new(_design(false), null, null)
	check_true(tool.begin_relocate(instance), "the relocation arms")
	check_almost(tool.rotation_rad, 0.7, 0.0001, "relocation keeps the instance's own angle")
	tool.handle_pointer(_motion(Vector2(10, 10)), _hit(Vector2(10, 10)))
	check_almost(tool.rotation_rad, 0.7, 0.0001, "a relocating ghost is never re-defaulted")

	# Legacy: deactivation/activation never reset the angle the player chose.
	tool.deactivate()
	tool.activate()
	tool.handle_pointer(_motion(Vector2(10, 10)), _hit(Vector2(10, 10)))
	check_almost(tool.rotation_rad, 0.7, 0.0001, "activation keeps the last angle")

	tool.set_option(&"rotation", 30.0)
	tool.deactivate()
	tool.activate()
	tool.handle_pointer(_motion(Vector2(10, 10)), _hit(Vector2(10, 10)))
	check_almost(tool.rotation_rad, deg_to_rad(30.0), 0.0001,
		"a slider angle also survives deactivation and activation")
	tool.free()
	_dispose(manager)
