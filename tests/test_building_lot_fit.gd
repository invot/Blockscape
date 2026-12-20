extends "res://tests/TestCase.gd"

const FIT := preload("res://systems/building_editor/SandboxLotFit.gd")

class StreetEdges extends Node:
	var edges: Array[Dictionary] = []

	func query_edges_in_rect(_rect: Rect2) -> Array[Dictionary]:
		return edges


func _hover(tool: PlaceBuildingTool, cursor: Vector2) -> void:
	tool.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(cursor.x, 0, cursor.y)})


func _lot(id: StringName, frame: Transform2D, width: float, depth: float) -> ZoneParcel:
	var lot := ZoneParcel.new()
	lot.id = id
	var corners := ZoneGeom.rect_polygon(Rect2(-width / 2, 0, width, depth))
	check_true(lot.assign_polygon(frame * corners), "valid off-grid parcel")
	return lot


func _curb(frame: Transform2D) -> Dictionary:
	return {
		"a": frame * Vector2(-40, 0), "b": frame * Vector2(40, 0),
		"side": 1, "half_width": 6.0, "segment_id": &"test_curb",
	}


func test_fit_tracks_lot_instead_of_cursor_and_click_uses_exact_quote() -> void:
	var previous := GridManager.district_settings()
	var increment := GridManager.snap_increment
	var angle := GridManager.angle_snap_deg
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.configure_district({"scale": 4, "lot": Vector2(18, 28)})
	GridManager.set_snap_increment(5.0)
	GridManager.set_angle_snap(90.0)
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var buildings := BuildingRegistry.new()
	buildings.setup()
	var roads := StreetEdges.new()
	var frame := Transform2D(deg_to_rad(23.0), Vector2(654.39, 540.81))
	var lot := _lot(&"lot_angled", frame, 18, 28)
	check_true(manager.insert_parcel_at(0, lot), "exact lot registered")
	roads.edges.append(_curb(frame))
	var tool := PlaceBuildingTool.new(StockBlueprints.find(&"stock_cottage"), buildings)
	tool.road_service = roads
	check_eq(tool.get_option_specs()[0].value, "Fit to lot", "sandbox stock defaults to assisted placement")
	_hover(tool, frame * Vector2(-8.0, 0.4))
	check_true(tool.placement["valid"], "near the street previews a clear house")
	check_true(tool.placement["lot_fitted"], "automatic placement is active")
	var first: Transform3D = tool.placement["transform"]
	var yard: Vector2 = frame.affine_inverse() * tool.placement["anchor"]
	check_almost(yard.x, 0.0, 0.005, "centered across the lot")
	check_almost(yard.y, 8.0, 0.005, "4 m yard and half the cottage depth")
	check_almost(first.basis.z.x, frame.y.x, 0.001, "door faces the road, not the 90 degree grid")
	check_almost(first.basis.z.z, frame.y.y, 0.001, "correct side of street")
	_hover(tool, frame * Vector2(7.8, 27.9))
	check_eq(tool.placement["transform"], first, "a click at the back has the same destination")
	var before := EconomyManager.get_balance_cents()
	var total := int(tool.get_cost_preview()["total_cents"])
	check_true(tool.commit(), "one click applies the quote")
	check_eq(buildings.get_count(), 1, "one home")
	if buildings.get_count() == 1:
		var placed := buildings.get_all()[0]
		check_true(placed.transform.is_equal_approx(first), "applied placement matches the ghost")
		check_eq(placed.parcel_id, lot.id, "ordinary parcel association")
		check_eq(EconomyManager.get_balance_cents(), before - total, "quote and charge agree")
		_hover(tool, frame * Vector2(2.0, 22.0))
		check_false(tool.placement["lot_fitted"], "occupied lots don't pull the cursor back to the house")
		check_true(CommandStack.undo(), "one undo")
		check_eq(EconomyManager.get_balance_cents(), before, "full refund")
		check_true(lot.building_ids.is_empty(), "undo releases the lot")
	CommandStack.clear()
	tool.free()
	roads.free()
	buildings.shutdown()
	buildings.free()
	manager.free()
	GridManager.configure_district(previous)
	GridManager.set_snap_increment(increment)
	GridManager.set_angle_snap(angle)


func test_corner_frontage_and_tapered_lot() -> void:
	var roads := StreetEdges.new()
	var frame := Transform2D(0.61, Vector2(33.65, -7.52))
	var parcel := _lot(&"lot_corner", frame, 12, 20)
	roads.edges.append(_curb(Transform2D(frame.get_rotation() + PI / 2, frame * Vector2(6, 0))))
	roads.edges.append(_curb(frame))
	var body := Rect2(-5, -4, 10, 8)
	var distant := StreetEdges.new()
	distant.edges.append(_curb(Transform2D(frame.get_rotation(), frame * Vector2(0, -31))))
	var centered := FIT.propose(parcel, body, true, distant)
	check_true((centered["anchor"] as Vector2).is_equal_approx(frame * Vector2(0, 10)), "distant road leaves house centered")
	distant.free()
	var proposal := FIT.propose(parcel, body, true, roads)
	check_true(not proposal.is_empty(), "facing the first edge fits")
	if not proposal.is_empty():
		check_almost(proposal["rotation"], -frame.get_rotation(), 0.001, "ties prefer the stamp's original frontage")
	parcel.assign_polygon(frame * PackedVector2Array([Vector2(-6, 0), Vector2(6, 0), Vector2(7, 18), Vector2(-3, 18)]))
	proposal = FIT.propose(parcel, body, true, roads)
	check_true(not proposal.is_empty(), "sloping side allows a shifted fit")
	if not proposal.is_empty():
		var local: Vector2 = frame.affine_inverse() * proposal["anchor"]
		check_true(local.x > 0.9, "a tapered side shifts the house laterally")
		check_almost(local.y, 8, 0.001, "the front yard still lines up")
	parcel.assign_polygon(frame * ZoneGeom.rect_polygon(Rect2(-6, 0, 12, 10)))
	proposal = FIT.propose(parcel, body, true, roads)
	check_true(not proposal.is_empty(), "shallow lot can split the remaining space")
	if not proposal.is_empty():
		var local: Vector2 = frame.affine_inverse() * proposal["anchor"]
		check_almost(local.y, 5, 0.001, "one meter each at front and back")
	check_true(FIT.propose(parcel, Rect2(-10, -7, 20, 14), true, roads).is_empty(), "never shrink a building to force a fit")
	roads.free()


func test_manual_controls_relocation_and_planned_lots() -> void:
	var previous := GridManager.district_settings()
	GridManager.configure_district({"lot": Vector2(18, 28)})
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var lot := _lot(&"lot_manual", Transform2D.IDENTITY, 18, 28)
	check_true(manager.insert_parcel_at(0, lot), "parcel registered")
	var tool := PlaceBuildingTool.new(StockBlueprints.default_blueprint())
	var point := Vector2(3.24, 8.37)
	_hover(tool, point)
	check_true(tool.placement["lot_fitted"], "can fit without streets")
	var free := InputEventMouseMotion.new()
	free.alt_pressed = true
	tool.handle_pointer(free, {"hit": true, "position": Vector3(point.x, 0, point.y)})
	check_eq(tool.placement["anchor"], point, "Alt temporarily bypasses lot and grid")
	_hover(tool, point)
	check_true(tool.placement["lot_fitted"], "moving without Alt resumes assist")
	tool.set_option(&"snap_mode", "Freeform")
	check_eq(tool.placement["anchor"], point, "freeform follows cursor")
	tool.set_option(&"snap_mode", "Snap to grid")
	check_eq(tool.placement["anchor"], GridManager.snap_position(point), "grid is independent of fit")
	tool.set_option(&"snap_mode", "Fit to lot")
	check_true(tool.placement["lot_fitted"], "re-enabled")
	tool.set_option(&"rotation", 15.0)
	_hover(tool, point)
	check_false(tool.placement["lot_fitted"], "manual turn keeps control")
	check_eq(tool.placement["anchor"], point, "manual turn uses the cursor")
	check_almost((tool.placement["transform"] as Transform3D).basis.get_euler().y, deg_to_rad(15), 0.0001, "fine angle survives quote")
	tool.set_option(&"snap_mode", "Fit to lot")
	lot.community_id = &"example_plan"
	lot.frontage_dir = Vector2.RIGHT
	_hover(tool, point)
	check_true(tool.placement["lot_fitted"], "a planned lot is fitted too")
	check_almost(tool.rotation_rad, -PI / 2, 0.001, "with the front door to its own street")
	lot.community_id = &""
	var instance := BuildingInstance.new()
	instance.id = &"test_moving"
	instance.blueprint = tool.blueprint
	instance.transform = Transform3D(Basis(Vector3.UP, 0.42), Vector3.ZERO)
	check_true(tool.begin_relocate(instance), "relocation starts")
	_hover(tool, point)
	check_false(tool.placement["lot_fitted"], "relocation cannot auto-fit")
	check_almost(tool.rotation_rad, 0.42, 0.0001, "relocation preserves existing yaw")
	tool.free()
	manager.free()
	GridManager.configure_district(previous)
