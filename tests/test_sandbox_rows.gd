extends "res://tests/TestCase.gd"


func test_drag_preview_price_and_undo_cover_the_same_row() -> void:
	var previous := GridManager.district_settings()
	var funds := EconomyManager.save_state()
	GridManager.configure_district({"lot": Vector2(18, 28)})
	EconomyManager.reset()
	CommandStack.clear()
	var manager := ParcelManager.new()
	var tool := ParcelTool.new()
	tool.manager = manager
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	tool.handle_pointer(down, {"hit": true, "position": Vector3.ZERO})
	var end := {"hit": true, "position": Vector3(72, 0, 1)}
	tool.handle_pointer(InputEventMouseMotion.new(), end)
	var preview := tool.get_stamp_row()
	var quote := tool.get_cost_preview()
	check_eq(preview.size(), 5, "a slight sideways wobble still traces five sites")
	check_eq(quote.lot_count, 5, "price preview counts all lots")
	check_eq(manager.get_count(), 0, "nothing is built during the drag")
	for i in range(1, preview.size()):
		check_eq(preview[i - 1][1], preview[i][0], "fronts meet")
		check_eq(preview[i - 1][2], preview[i][3], "backs meet")
	var balance := EconomyManager.get_balance_cents()
	down.pressed = false
	tool.handle_pointer(down, end)
	check_eq(manager.get_count(), 5, "release commits one complete row")
	check_eq(EconomyManager.get_balance_cents() - balance, quote.total_cents, "charge matches preview")
	check_true(CommandStack.undo(), "undo the row")
	check_eq(manager.get_count(), 0, "no lots left")
	check_eq(EconomyManager.get_balance_cents(), balance, "row refunded")
	check_true(CommandStack.redo(), "redo the row")
	check_eq(manager.get_count(), 5, "all lots restored")
	CommandStack.clear()
	tool.free()
	manager.free()
	EconomyManager.load_state(funds)
	GridManager.configure_district(previous)


func test_infill_fits_both_sides_and_exact_mode_preserves_size() -> void:
	var manager := ParcelManager.new()
	_site(manager, &"west", Rect2(0, 10, 18, 28))
	_site(manager, &"east", Rect2(38.5, 10, 18, 28))
	var size := Vector2(18, 28)
	var anchor := Vector2(28, 26)
	var fit := LotStampLayout.new().layout(anchor, Vector2.ZERO, size, false, manager, null)
	check_eq(ZoneGeom.bounds(fit[0]), Rect2(18, 10, 20.5, 28), "absorb the sliver and match the frontage")
	var exact := LotStampLayout.new().layout(anchor, Vector2.ZERO, size, true, manager, null)
	check_eq(ZoneGeom.bounds(exact[0]), Rect2(anchor - size / 2, size), "exact placement opts out")
	manager.free()


func test_three_yards_get_one_shared_fence_and_junction_post() -> void:
	var manager := ParcelManager.new()
	_site(manager, &"west", Rect2(0, 10, 18, 28))
	_site(manager, &"north", Rect2(18, 10, 18, 14))
	_site(manager, &"south", Rect2(18, 24, 18, 14))
	var gardens := preload("res://systems/zoning/LotGardens.gd").new()
	gardens.manager = manager
	for parcel in manager.get_parcels():
		gardens._layout(parcel)
	var posts := 0
	var spans: Array[Vector2] = []
	for batch in gardens._batches.values():
		for pose: Transform3D in batch.transforms:
			if not is_equal_approx(pose.origin.x, 18.0):
				continue
			if batch.kind == "post" and is_equal_approx(pose.origin.z, 24.0):
				posts += 1
			if batch.kind in ["cedar", "picket"]:
				var half := absf(pose.basis.x.z) * 0.5
				spans.append(Vector2(pose.origin.z - half, pose.origin.z + half))
	spans.sort()
	var end := 10.0
	for span in spans:
		check_true(is_equal_approx(end, span.x), "each panel starts flush against the previous one")
		end = span.y
	check_true(is_equal_approx(end, 38.0), "panels extend the full shared property line")
	check_eq(posts, 1, "one post where three yards meet")
	gardens.free()
	manager.free()


func _site(manager: ParcelManager, id: StringName, bounds: Rect2) -> void:
	var site := ZoneParcel.new()
	site.id = id
	check_true(site.assign_polygon(ZoneGeom.rect_polygon(bounds), 0.0), "site shape")
	# Restore a fitted lot. add_parcel deliberately snaps a new hand-drawn outline.
	check_true(manager.insert_parcel_at(manager.get_count(), site), "register site")
