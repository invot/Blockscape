extends "res://tests/TestCase.gd"
## BM10.1: the finishing motion after a step moves only what the step changed, and nothing waits for it.

const Motion := preload("res://systems/building_editor/build_mode/bm10_1_b/BuildMotion.gd")
const Diff := Motion.Diff
const Catalog := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailCatalog.gd")
const OwnDetails := preload("res://systems/building_editor/build_mode/bm9_1_b/OwnDetails.gd")
const Gardens := preload("res://systems/zoning/LotGardens.gd")
const ALL := {"scope": &"building", "part": 1, "surface": {}}

var _heard: Array[Dictionary] = []


func _plan(floors: int = 2, family: StringName = &"suburban") -> BlockPlan:
	var plan := BlockPlan.new()
	var house := BlockMass.make(Rect2(0, 0, 8, 6), 0, floors)
	house["id"] = 1
	plan.masses.append(house)
	plan.massed = true
	plan.seed_value = 7
	plan.rebuild_cells()
	BlockSession.Choices.set_family(plan, family, ALL)
	return plan


func _open(floors: int = 2) -> BlockBuilder:
	var session := BlockSession.new()
	session.plan = _plan(floors)
	session.selected = 1
	session._emit_plan()
	var builder := BlockBuilder.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(session)
	_heard.clear()
	_stage().feedback_posted.connect(_hear)
	return builder


func _shut(builder: BlockBuilder) -> void:
	builder.close()
	_stage().feedback_posted.disconnect(_hear)
	builder.free()


func _stage() -> PresentationService:
	return ServiceLocator.get_service(&"presentation") as PresentationService


func _hear(event: Dictionary) -> void:
	if event["source"] == &"builder":
		_heard.append(event)


func _said() -> Array:
	return _heard.map(func(event: Dictionary) -> String: return "%s %s" % [event["verb"], event["phase"]])


## A step and the frame after it: tests run inside one frame, so what is deferred is called here.
func _do(builder: BlockBuilder, action: StringName, payload: Dictionary = {}) -> bool:
	var done := builder.session.request_action(action, payload)
	builder._rebuild()
	return done


func _raise(builder: BlockBuilder, floors: int) -> void:
	builder.session.set_mass(1, {"floors": floors})
	builder._rebuild()


func _moves(builder: BlockBuilder) -> Array:
	var out := builder._motion._groups.map(func(group: Dictionary) -> StringName: return group["motion"])
	out.sort()
	return out


func _group(builder: BlockBuilder, motion: StringName) -> Dictionary:
	for group: Dictionary in builder._motion._groups:
		if group["motion"] == motion:
			return group
	return {}


func _is_final(builder: BlockBuilder, when: String) -> void:
	var want := BlockMeshBuilder.build(builder.session.plan, Vector2.ZERO)
	check_eq(builder._model.mesh.get_faces(), want.get_faces(), "%s: the model is the plan" % when)


func _is_quiet(builder: BlockBuilder, when: String) -> void:
	check_eq([builder._motion.is_moving(), builder._motion.shown(), builder._model.layers], [false, 0, 1], "%s: only the model is drawn" % when)


func _between(a: BlockPlan, b: BlockPlan, held: bool = false) -> Dictionary:
	var records := []
	for plan: BlockPlan in [a, b]:
		var keep: Array = [null]
		BlockMeshBuilder.build_on_ground(plan, [] as Array[PackedVector2Array], keep)
		records.append(Diff.record(plan, keep[0], 0, 0))
	return Diff.between(records[0], records[1], held)


func test_marked_pieces_are_the_whole_mesh() -> void:
	for family: StringName in BlockSession.Styles.ids():
		var plan := _plan(2, family)
		var keep: Array = [null]
		var drawn := BlockMeshBuilder.build_on_ground(plan, [] as Array[PackedVector2Array], keep)
		check_eq(drawn.get_faces(), BlockMeshBuilder.build(plan, Vector2.ZERO).get_faces(), "%s: marking changes nothing" % family)
		var corners := 0
		for piece in Diff.pieces(keep[0]):
			for material: StringName in piece["slices"]:
				corners += int(piece["slices"][material][1]) - int(piece["slices"][material][0])
		check_eq(corners, drawn.get_faces().size(), "%s: every corner belongs to one piece" % family)
	check_eq(_between(_plan(), _plan())["moving"], [], "the same twice: nothing moves")


func test_a_storey_grows_and_the_roof_rides_on_it() -> void:
	var builder := _open()
	_raise(builder, 3)
	check_true(builder._motion.is_moving(), "it moves")
	_is_final(builder, "from the first frame")
	var walls := _group(builder, Diff.RISE)
	var roof := _group(builder, Diff.ROOF)
	check_almost(walls["pivot"], builder.session.plan.level_base(2), 0.01, "only the new storey")
	for i in 3:
		builder._motion.advance(0.03)
		var grown: Transform3D = (walls["node"] as Node3D).transform
		var top := grown * Vector3(0, builder.session.plan.level_base(3), 0)
		check_almost(builder.session.plan.level_base(3) + (roof["node"] as Node3D).position.y, top.y, 0.02, "the roof sits on it")
	builder._motion.advance(0.03)
	builder._motion.advance(0.03)
	builder._motion.advance(0.03)
	_is_quiet(builder, "after 180 ms")
	check_true(Motion.SECONDS >= 0.1 and Motion.SECONDS <= 0.2, "100 to 200 ms")
	_do(builder, &"undo")
	check_true(Diff.SINK in _moves(builder), "undone, it goes the way it came: %s" % [_moves(builder)])
	_is_final(builder, "undone")
	check_eq(_said(), ["raise accepted", "lower undone"], "one word for each step")
	check_true(_heard[0]["material"] != &"" and (_heard[0]["at"] as Vector3).y > 3.0, "%s up there" % _heard[0]["material"])
	_shut(builder)


func test_paint_and_windows_touch_only_their_bay() -> void:
	var before := _plan()
	var after := before.duplicate_plan()
	var session := BlockSession.new()
	session.plan = after
	session.selected = 1
	session.paint_at(Vector3i(0, 0, 0), 0)
	var painted := _between(before, session.plan)
	check_eq([painted["verb"], painted["moving"].size()], [&"paint", 0], "paint moves nothing")
	check_true(painted["leaving"].size() == 1 and painted["leaving"][0]["motion"] == Diff.FADE, "the old colour fades")
	check_eq(painted["material"], session.plan.wall_material_of(Vector3i(0, 0, 0), 0), "it names the new one")
	var bay := {}
	for dir in 4:
		if session.plan.shows_wall(Vector3i(0, 1, 0), dir):
			bay = {"dir": dir}
			break
	before = session.plan.duplicate_plan()
	session.selected = 1
	check_true(session.cycle_face(Vector3i(0, 1, 0), bay["dir"]), "another window")
	var fitted := _between(before, session.plan)
	check_eq(fitted["verb"], &"window", "a window")
	check_eq(fitted["moving"].size(), 1, "one wall")
	check_eq(fitted["moving"][0]["motion"], Diff.FIT, "it goes into its opening")
	check_false(session.plan.wall_material_of(Vector3i(0, 1, 0), bay["dir"]) in fitted["moving"][0]["take"], "the wall stays put")


func test_moving_and_removing_a_part() -> void:
	var before := _plan()
	var session := BlockSession.new()
	session.plan = before.duplicate_plan()
	var went := _between(before, session.trial_move([1] as Array[int], Vector2(2, 0)))
	check_eq(went["verb"], &"move", "moved")
	for group: Dictionary in went["moving"]:
		check_eq([group["motion"], group["by"]], [Diff.SLIDE, Vector3(-2, 0, 0)], "slides from where it was")
	check_eq(went["leaving"], [], "and leaves nothing behind")
	var two := session.trial_add(&"box", Rect2(8, 0, 4, 6), 0, [])
	var added := _between(before, two)
	check_eq(added["verb"], &"add", "a wing")
	check_true(added["moving"].all(func(group: Dictionary) -> bool: return group["owner"] != "m1" or group["motion"] == Diff.FIT), "the house stands still: %s" % [added["moving"].map(func(g: Dictionary) -> Array: return [g["motion"], g["owner"]])])
	var gone := _between(two, before)
	check_eq(gone["verb"], &"remove", "gone")
	check_true(gone["leaving"].any(func(group: Dictionary) -> bool: return group["motion"] == Diff.SINK), "it sinks")
	check_eq(_between(before, two, true)["leaving"], [], "after a drag nothing is shown leaving")


## The acceptance of the task: raise, paint, undo, redo and close as fast as it goes.
func test_rapid_steps_end_in_the_final_state() -> void:
	var builder := _open()
	var session := builder.session
	var cost := -1
	for round_ in 12:
		_raise(builder, 3)
		_is_final(builder, "raised")
		builder._motion.advance(0.01)
		builder._drag = {"mode": &"paint"}
		session.begin_stroke()
		session.pick_paint(Vector3i(0, 0, 0))
		session.request_action(&"set_paint", {"value": BlockPlan.PAINTS[round_ % BlockPlan.PAINTS.size()]})
		session.paint_at(Vector3i(0, 0, 0), 0)
		builder._rebuild()
		builder._drag = {}
		session.end_stroke()
		_is_final(builder, "painted")
		_do(builder, &"undo")
		_do(builder, &"undo")
		_is_final(builder, "undone")
		check_eq(session.plan.level_count(), 2, "two storeys again")
		builder._motion.advance(0.02)
		_do(builder, &"redo")
		_is_final(builder, "redone")
		var hit := builder.pick(Vector3(4, 7.5, -30), Vector3(0, 0, 1))
		check_eq([hit["kind"], hit.get("cell", Vector3i.ZERO).y], [&"block", 2], "the third storey can be hit while it grows")
		cost = builder._cost_now()
		check_eq(cost, session.plan.compile(&"t").calculate_base_cost(), "priced as it is")
		check_true(builder._content.get_child_count() < 16, "nodes are used again: %d" % builder._content.get_child_count())
		_do(builder, &"undo")
	_raise(builder, 3)
	check_true(builder._motion.is_moving(), "still moving")
	var before := _heard.size()
	session.request_action(&"undo") # its rebuild is still to come
	builder.close()
	_is_quiet(builder, "closed")
	builder._rebuild()
	builder._process(0.02)
	_is_quiet(builder, "a late rebuild")
	check_eq(_heard.size(), before, "nothing is heard after closing")
	builder.open(session)
	_is_quiet(builder, "opened again")
	check_eq(_heard.size(), before, "opening is no step")
	_shut(builder)


func test_a_held_stroke_counts_once_and_cancel_is_silent() -> void:
	var builder := _open()
	var session := builder.session
	session.begin_stroke()
	for pitch in [30.0, 35.0, 40.0]:
		session.set_mass(1, {"pitch": pitch})
		builder._rebuild()
		_is_quiet(builder, "while the slider is held")
	check_eq(_said(), ["move snap", "move snap", "move snap"], "only ticks")
	session.end_stroke()
	builder._rebuild()
	check_eq(_moves(builder), [Diff.ROOF], "the roof comes to rest")
	check_almost((_group(builder, Diff.ROOF)["by"] as Vector3).y, 0.28, 0.001, "from just above")
	check_eq(_said().slice(3), ["roof accepted"], "one step")
	_heard.clear()
	session.begin_stroke()
	session.set_mass(1, {"pitch": 25.0})
	builder._rebuild()
	builder.cancel_gesture(&"escape")
	builder._rebuild()
	_is_quiet(builder, "cancelled")
	_is_final(builder, "cancelled")
	check_eq(_said(), ["move snap", "move cancelled"], "and nothing after it")
	_shut(builder)


func test_a_brush_is_heard_as_it_goes() -> void:
	var builder := _open()
	builder._drag = {"mode": &"paint", "button": MOUSE_BUTTON_LEFT}
	builder.session.begin_stroke()
	for x in 2:
		builder.session.paint_at(Vector3i(x, 0, 0), 0)
		builder._rebuild()
	builder._release()
	check_eq([_said(), builder.session.step], [["paint stroke", "paint stroke"], &""], "each dab once, nothing more at the end")
	_do(builder, &"undo")
	check_eq(_said().slice(2), ["paint undone"], "one step back")
	_is_final(builder, "undone")
	_shut(builder)


func test_reduced_motion_is_immediate() -> void:
	var environment := ServiceLocator.get_service(EnvironmentService.SERVICE_KEY) as EnvironmentService
	var was := environment.is_reduced_motion()
	var path := environment.settings_path
	environment.settings_path = "user://test_bm10_1_b.cfg"
	environment.set_reduced_motion(true)
	var builder := _open()
	_raise(builder, 3)
	_is_quiet(builder, "reduced")
	_is_final(builder, "reduced")
	check_eq(_said(), ["raise accepted"], "but it is told")
	_shut(builder)
	environment.set_reduced_motion(was)
	DirAccess.remove_absolute(environment.settings_path)
	environment.settings_path = path


func test_view_host() -> void:
	var builder := _open()
	check_eq(_stage().get_host(), builder, "the builder drives the camera")
	var state := builder.view_state()
	builder.show_view_state({"target": Vector3(3, 1, 2), "yaw": 1.0, "pitch": 99.0, "distance": NAN})
	check_eq([builder.target, builder.yaw, builder.pitch, builder.distance], [Vector3(3, 1, 2), 1.0, BlockBuilder.PITCH_MAX, state["distance"]], "odd values are left out")
	builder.show_view_state(state)
	check_eq(builder.view_state(), state, "back")
	builder.set_view_clean(true)
	check_false(builder._grid.visible or builder._ghosts.visible, "only the world")
	check_eq([builder.session.selected, builder.session.tool], [1, &"select"], "the selection stays")
	builder.set_view_clean(false)
	check_true(builder._grid.visible and builder._ghosts.visible, "marks again")
	builder.close()
	check_true(_stage().get_host() != builder, "it left")
	_stage().feedback_posted.disconnect(_hear)
	builder.free()


## D6 and D5 of Wave 9.
func test_wave_9_leftovers() -> void:
	check_false(Catalog.stands(Catalog.item("no_such_item")), "an unknown item stands nowhere")
	var gardens: Node3D = Gardens.new()
	var small := Transform3D(Basis.from_scale(Vector3.ONE * 0.8), Vector3(1, 0, 2))
	gardens._placed = {"t/rose": {"kind": "rose", "transforms": [small, Transform3D(Basis.IDENTITY, Vector3(5, 0, 2))]}, "t/oak": {"kind": "oak", "transforms": [Transform3D.IDENTITY]}}
	var by_x := {}
	for plant: Vector3 in gardens.get_plants(Rect2(-9, -9, 20, 20)):
		by_x[roundi(plant.x)] = plant.z
	var leaves: float = Gardens.crown_radius("rose")
	check_true(leaves > 0.6, "a rose is %.2f m to its outermost leaf" % leaves)
	check_almost(by_x[1], leaves * 0.8, 0.001, "a small one takes less room")
	check_almost(by_x[5], leaves, 0.001, "a full one as much as it is drawn")
	check_almost(by_x[0], 0.4, 0.001, "of a tree only the trunk")
	gardens.free()
