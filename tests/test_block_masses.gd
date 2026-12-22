extends "res://tests/TestCase.gd"
## The Block Builder's draggable parts: adding, resizing and dressing them, and that
## any design can be turned into parts without changing its shape.


func _session() -> BlockSession:
	var session := BlockSession.new()
	session.new_building()
	return session


func _height(plan: BlockPlan) -> float:
	return BlockMeshBuilder.build(plan, Vector2.ZERO).get_aabb().end.y


## Built volume, independent of where the grid lines happen to fall.
func _volume(plan: BlockPlan) -> float:
	var total := 0.0
	for cell: Vector3i in plan.cells:
		total += plan.rect_of(cell.x, cell.z).get_area() * plan.level_height(cell.y)
	return total


func test_a_new_building_is_one_selected_part() -> void:
	var session := _session()
	check_true(session.plan.massed, "built from parts")
	check_eq(session.plan.masses.size(), 1, "one part")
	check_eq(session.selected_mass().get("id"), 1, "and it is selected")
	check_true(session.blueprint().validate(), "it compiles")


func test_adding_a_part_previews_first_and_slides_up_to_the_building() -> void:
	var session := _session()
	var before := session.plan.to_dict()
	var trial := session.trial_add(&"box", Rect2(14, 0, 6, 5))
	check_true(trial != null, "a trial is offered")
	check_eq(session.plan.to_dict(), before, "previewing changes nothing")
	check_true(session.add_mass(&"box", Rect2(14, 0, 6, 5)), "the part is added")
	check_eq(session.plan.masses.size(), 2, "two parts")
	check_almost(BlockMass.area(session.plan.masses[1]).position.x, 6.0, 0.001, "it slid against the house")
	check_true(session.plan.is_connected_plan(), "one building")
	check_true(session.undo(), "undo")
	check_eq(session.plan.masses.size(), 1, "the part is gone again")


func test_l_and_u_shapes_drop_as_adjustable_boxes() -> void:
	var session := _session()
	check_true(session.add_mass(&"l", Rect2(6, 0, 10, 9)), "an L")
	check_eq(session.plan.masses.size(), 3, "two arms")
	check_true(session.add_mass(&"u", Rect2(-14, 0, 12, 9)), "a U")
	check_eq(session.plan.masses.size(), 6, "three arms")
	check_true(session.blueprint().validate(), "it compiles")


func test_resizing_and_raising_keeps_the_building_sound() -> void:
	var session := _session()
	var volume := _volume(session.plan)
	check_true(session.set_mass(1, {"w": 10.0, "floors": 3}), "wider and taller")
	check_almost(_volume(session.plan), volume * 5.0 / 3.0 * 3.0, 0.01, "the blocks follow the part")
	check_eq(session.plan.level_count(), 3, "three storeys")
	check_true(session.blueprint().validate(), "it compiles")
	check_true(session.add_mass(&"box", Rect2(10, 0, 5, 5)), "a wing")
	var why: Array = []
	check_true(session.trial_mass(2, {"x": 40.0}, why) == null, "a part cannot float away")
	check_false(why.is_empty(), "and the reason is given")
	check_true(session.remove_mass(2), "the wing can go")
	check_false(session.remove_mass(1), "the last part stays")


func test_each_part_has_its_own_look() -> void:
	var session := _session()
	session.add_mass(&"box", Rect2(6, 0, 6, 5))
	check_true(session.set_mass(2, {"material": "brick", "paint": "paint_blue", "windows": "arch"}), "dressed")
	var mesh := BlockMeshBuilder.build(session.plan, Vector2.ZERO)
	var found := false
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		found = found or (material != null and material.albedo_texture != null)
	check_true(found, "the brick wall is textured")
	var wing_front := Vector3i(session.plan.mass_cells(session.plan.masses[1])[0], 0,
		session.plan.mass_cells(session.plan.masses[1])[2])
	check_eq(session.plan.detail_at(wing_front, 0, Vector4i.ZERO), &"arch", "arched windows on the wing")
	check_eq(session.plan.style_of(wing_front), session.plan.style, "the style matches the house")
	session.select_mass(2)
	check_true(session.apply_look_to_all(), "match all")
	check_eq(session.plan.masses[0]["material"], "brick", "the house matches the wing")


func test_a_single_window_change_survives_a_resize() -> void:
	var session := _session()
	var span := session.plan.mass_cells(session.plan.masses[0])
	var cell := Vector3i(span[1], 0, span[2])
	check_true(session.cycle_face(cell, 1), "one window changed")
	var chosen: StringName = session.plan.faces.values()[0]
	check_true(session.set_mass(1, {"d": 8.0}), "deeper")
	check_true(chosen in session.plan.faces.values(), "the change is still there")


func test_pitch_and_gables_shape_the_roof() -> void:
	var session := _session()
	session.set_mass(1, {"pitch": 20.0})
	var shallow := _height(session.plan)
	session.set_mass(1, {"pitch": 55.0})
	check_true(_height(session.plan) > shallow + 1.0, "a steeper roof stands taller")
	var along := BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_faces()
	check_true(session.set_mass(1, {"gables": 1}), "a gable on the front only")
	check_ne(BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_faces(), along, "the roof turns to face it")
	check_true(session.blueprint().validate(), "it compiles")


func test_two_towers_above_one_house_compile() -> void:
	var session := _session()
	check_true(session.add_mass(&"tower", Rect2(-5, 0, 5, 5)), "left tower")
	check_true(session.add_mass(&"tower", Rect2(6, 0, 5, 5)), "right tower")
	check_true(session.set_mass(2, {"floors": 4}), "taller")
	check_true(session.set_mass(3, {"floors": 4}), "taller")
	var blueprint := session.blueprint()
	check_true(blueprint != null and blueprint.validate(), "upper storeys in two pieces are still a building")


func test_parts_survive_saving_and_reopening() -> void:
	var session := _session()
	session.add_mass(&"tower", Rect2(6, 0, 5, 5))
	session.set_mass(1, {"pitch": 50.0, "gables": 5, "trim": "paint_white"})
	var reopened := BlockPlan.from_dict(session.blueprint().blocks)
	check_true(reopened != null and reopened.massed, "read back as parts")
	if reopened == null:
		return
	check_eq(reopened.masses, session.plan.masses, "the same parts")
	check_eq(reopened.cells.size(), session.plan.cells.size(), "the same blocks")


func test_every_catalog_design_turns_into_parts_without_changing_shape() -> void:
	for blueprint in BlueprintLibrary.list_all():
		var plan := BlockPlan.from_blueprint(blueprint)
		if plan == null or plan.is_empty():
			continue
		var volume := _volume(plan)
		var bounds := plan.bounds()
		var levels := plan.level_count()
		plan.to_masses()
		check_almost(_volume(plan), volume, 0.05, "%s keeps its volume" % blueprint.id)
		check_true(plan.bounds().is_equal_approx(bounds), "%s keeps its outline" % blueprint.id)
		check_eq(plan.level_count(), levels, "%s keeps its storeys" % blueprint.id)


## The real pointer path: aim at the ground, see a preview, click, then drag a handle.
func test_dragging_in_the_view_previews_adds_and_resizes() -> void:
	var tree := get_tree_root()
	if tree == null:
		return
	var builder := BlockBuilder.new()
	tree.add_child(builder)
	builder.size = Vector2(1600, 900)
	var session := _session()
	builder.open(session)
	var parts := session.plan.masses.size()

	session.request_action(&"set_tool", {"value": &"box"})
	var spot := builder.camera.unproject_position(Vector3(11, 0, 3)) / builder._stretch()
	_move(builder, spot)
	check_true(builder._preview != null, "hovering shows the building as it would be")
	check_eq(session.plan.masses.size(), parts, "and changes nothing yet")
	_button(builder, spot, true)
	_button(builder, spot, false)
	check_eq(session.plan.masses.size(), parts + 1, "a click drops the block")
	check_eq(session.tool, &"select", "ready to adjust it")

	var width := float(session.selected_mass()["w"])
	var depth := float(session.selected_mass()["d"])
	var floors := int(session.selected_mass()["floors"])
	var top: Dictionary = builder._handles.filter(func(h: Dictionary) -> bool: return h["kind"] == &"top")[0]
	var from := builder.camera.unproject_position(top["at"]) / builder._stretch()
	var to := builder.camera.unproject_position((top["at"] as Vector3) + Vector3.UP * 3.0) / builder._stretch()
	_button(builder, from, true)
	_move(builder, to)
	_button(builder, to, false)
	check_eq(int(session.selected_mass()["floors"]), floors + 1, "dragging the top dot adds a storey")
	check_almost(float(session.selected_mass()["w"]), width, 0.001, "width untouched")
	check_almost(float(session.selected_mass()["d"]), depth, 0.001, "depth untouched")
	builder.close()
	builder.free()


static func _move(builder: BlockBuilder, at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	builder._mouse = at
	builder._on_motion(event)


static func _button(builder: BlockBuilder, at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	builder._on_button(event)
