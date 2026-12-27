extends TestCase
## Hand-placed windows and doors: anywhere on a wall, any size, rows that never overlap,
## and nothing lost when the design is saved or the house is made longer.

const Free := preload("res://systems/building_editor/blocks/FreeOpenings.gd")


func _plan() -> BlockPlan:
	var plan := BlockPlan.new()
	var house := BlockMass.make(Rect2(0, 0, 12, 6))
	house["id"] = 1
	house["windows"] = "blank"
	plan.masses.append(house)
	plan.massed = true
	plan.rebuild_cells()
	return plan


func _front(plan: BlockPlan) -> Dictionary:
	return Free.wall(plan, 1, 0, 0)


func test_opening_sits_anywhere_and_round_trips() -> void:
	var plan := _plan()
	var id := Free.add(plan, _front(plan), Rect2(1.35, 0.6, 2.45, 1.7))
	plan.rebuild_cells()
	var loaded := BlockPlan.from_dict(plan.to_dict())
	var rect := Free.rect_of(Free.find(loaded, id), 12.0)
	check_true(rect.is_equal_approx(Rect2(1.35, 0.6, 2.45, 1.7)), "size and place survive a save: %s" % rect)
	var openings: Array = []
	for wall in loaded.compile_preview().floors[0].walls:
		openings.append_array(wall.openings)
	check_eq(openings.filter(func(o: Dictionary) -> bool: return is_equal_approx(float(o["width"]), 2.45)).size(), 1,
		"a window wider than a bay is one opening in the blueprint")
	check_true(BlockMeshBuilder.build(loaded, Vector2.ZERO).get_surface_count() > 0, "it draws")


func test_anchored_to_its_end_when_the_wall_grows() -> void:
	var plan := _plan()
	var id := Free.add(plan, _front(plan), Rect2(1.0, 0.9, 1.0, 1.3))
	plan.masses[0]["w"] = 16.0
	plan.rebuild_cells()
	check_almost(Free.rect_of(Free.find(plan, id), 16.0).position.x, 1.0, 0.03, "stays put")


func test_array_skips_what_is_taken() -> void:
	var plan := _plan()
	var on := _front(plan)
	var first := Rect2(0.5, 0.9, 1.0, 1.3)
	Free.add(plan, on, first)
	var door := Rect2(5.0, 0.0, 1.2, 2.15)
	Free.add(plan, on, door)
	plan.rebuild_cells()
	on = _front(plan)
	var made: Array[Rect2] = Free.array_to(on, first, 11.0, Free.obstacles(plan, on, 1))
	check_true(made.size() >= 3, "a row was made: %d" % made.size())
	var all: Array[Rect2] = [first, door]
	for rect in made:
		for other in all:
			check_false(rect.intersects(other), "%s overlaps %s" % [rect, other])
		check_true(rect.end.x <= 12.0 - Free.END + 0.001, "inside the wall")
		all.append(rect)


func test_placing_on_another_is_refused_and_slides_clear() -> void:
	var plan := _plan()
	Free.add(plan, _front(plan), Rect2(4.0, 0.9, 1.0, 1.3))
	plan.rebuild_cells()
	var on := _front(plan)
	var blocked := Free.obstacles(plan, on)
	var same := Rect2(4.3, 0.9, 1.0, 1.3)
	check_false(Free.fits(on, same, blocked), "overlap refused")
	var slid := Free.nearest(on, same, blocked)
	check_true(slid.has_area() and Free.fits(on, slid, blocked), "slid to the next free spot")


func test_pulled_to_the_floor_is_a_door() -> void:
	var plan := _plan()
	var on := _front(plan)
	var rect := Free.tidy(on, Rect2(2.0, 0.08, 1.0, 2.1))
	check_true(Free.is_door(rect), "a low sill goes to the floor")
	Free.add(plan, on, rect)
	plan.rebuild_cells()
	check_eq(plan.auto_door(), BlockPlan.NO_FACE, "the player's door replaces the generated one")


func test_lines_pull_even_and_let_go() -> void:
	var plan := _plan()
	Free.add(plan, _front(plan), Rect2(2.0, 0.9, 1.0, 1.3))
	plan.rebuild_cells()
	var on := _front(plan)
	var near := Free.snapped_rect(plan, on, Rect2(8.0, 1.02, 1.0, 1.3))
	check_almost(near.position.y, 0.9, 0.001, "sill lines up")
	var far := Free.snapped_rect(plan, on, Rect2(8.0, 1.5, 1.0, 1.3))
	check_almost(far.position.y, 1.5, 0.001, "pulled hard, it goes where the hand is")


func test_by_hand_house_starts_bare_and_exports_closed() -> void:
	var session := BlockSession.new()
	session.build_by_hand()
	var plan := session.plan
	check_eq(plan.auto_door(), BlockPlan.NO_FACE, "no door by itself")
	var openings: Array = []
	for wall in plan.compile_preview().floors[0].walls:
		openings.append_array(wall.openings)
	check_eq(openings.size(), 0, "no windows by themselves")
	check_true(session.next_roof_shape(session.selected), "the roof comes by hand")
	var lifted := session.trial_lift(1.0)
	check_almost(lifted.level_base(0), 1.0, 0.001, "raised onto posts")
	var export := load("res://systems/building_editor/blocks/ModelExport.gd")
	var shell: PackedVector3Array = export.shell(export.voxels(BlockMeshBuilder.build(lifted, Vector2.ZERO), lifted))
	var edges: Dictionary = {}
	for i in range(0, shell.size(), 3):
		for k in 3:
			var a := Vector3i((shell[i + k] * 100.0).round())
			var b := Vector3i((shell[i + (k + 1) % 3] * 100.0).round())
			edges[[a, b]] = int(edges.get([a, b], 0)) + 1
	check_true(edges.keys().all(func(e: Array) -> bool: return edges.get([e[1], e[0]], 0) == edges[e]),
		"the model is closed")


func test_eaves_and_towers() -> void:
	var plan := _plan()
	check_almost(_front(plan)["top"], 3.0 - Free.EAVES, 0.001, "nothing goes under the eaves")
	var session := BlockSession.new()
	session.build_by_hand()
	check_true(session.add_mass(&"tower", Rect2(8, 0, 5, 5)), "a tower is added")
	var id: int = session.plan.masses[-1]["id"]
	var before := BlockMeshBuilder.build(session.plan, Vector2.ZERO).surface_get_arrays(0)
	check_true(session.set_tower_opening(id, 0, 3, Vector2(1.0, 1.3), 0.9), "a window in a fixed place")
	check_false(Free.tower_row(session.plan, id, 0, 3).is_empty(), "it stays there")
	check_true(session.set_tower_opening(id, 0, 3, Vector2.ZERO, 0.0), "and comes out again")
