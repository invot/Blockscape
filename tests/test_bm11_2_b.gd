extends "res://tests/TestCase.gd"
## BM11.2: a preview draws only what changed, and what it lends from earlier previews is bit for
## bit what a building drawn from nothing has.

const PieceBook := preload("res://systems/building_editor/build_mode/bm11_2_b/PieceBook.gd")
const Marks := preload("res://systems/building_editor/build_mode/bm8_1_b/WallMarks.gd")
const Handles := preload("res://systems/building_editor/build_mode/bm3_1_b/PartHandles.gd")
const ShadowMesh := preload("res://systems/building_editor/build_mode/bm11_2_b/ShadowMesh.gd")
const LotTest := preload("res://tests/test_bm4_3_b.gd") ## its small lot, not its tests
const ALL := {"scope": &"building", "part": 1, "surface": {}}


func _plan(floors: int = 2, family: StringName = &"suburban", parts: Array = [Rect2(0, 0, 10, 8)]) -> BlockPlan:
	var plan := BlockPlan.new()
	for area: Rect2 in parts:
		var mass := BlockMass.make(area, 0, floors)
		mass["id"] = plan.masses.size() + 1
		plan.masses.append(mass)
	plan.massed = true
	plan.seed_value = 7
	plan.rebuild_cells()
	if family != &"":
		BlockSession.Choices.set_family(plan, family, ALL)
	return plan


func _session(plan: BlockPlan) -> BlockSession:
	var session := BlockSession.new()
	session.plan = plan
	session.selected = 1
	session._emit_plan()
	return session


func _hung(plan: BlockPlan, presets: Array) -> BlockPlan:
	for preset: StringName in presets:
		var made := _session(plan).trial_attachment(&"add_attachment", {"preset": preset})
		check_true(made != null, "%s finds a wall" % preset)
		plan = made if made != null else plan
	return plan


func _garden(plan: BlockPlan) -> BlockPlan:
	for i in BlockPlan.DECOR.size():
		var kind: Variant = BlockPlan.DECOR[i]
		plan.decor.append({"id": StringName(str(kind["id"] if kind is Dictionary else kind)), "x": 14.0 + i * 2.0, "z": 3.0, "turn": i % 4})
	return plan


func _drawn(plan: BlockPlan, book: RefCounted = null) -> Array:
	var sink := BlockMeshBuilder.GroundSink.new()
	sink.book = book
	sink.recording = true
	BlockMeshBuilder.append(plan, sink, Vector2.ZERO)
	var out: Array = [sink.ground, sink.marks]
	for material: StringName in sink.materials_used():
		out.append([material, sink.corners_of(material), sink.normals_of(material)])
	return out


## The same corners in the same order, and the same marks for the motion after a step.
func _same(plan: BlockPlan, book: RefCounted, what: String) -> void:
	check_true(_drawn(plan, book) == _drawn(plan), "%s: lent and drawn pieces are the same building" % what)


func test_a_drag_back_and_forth_is_drawn_exactly() -> void:
	var two: Array = [Rect2(0, 0, 10, 8), Rect2(10, 2, 6, 5)]
	var plans := {
		"cottage": _plan(1, &"cottage"),
		"two parts": _garden(_plan(3, &"victorian", two)),
		"no family": _garden(_plan(2, &"", two)),
		"porch and balconies": _hung(_plan(3), [&"porch_wrap", &"balcony_plain", &"balcony_plain"]),
	}
	for what: String in plans:
		var session := _session(plans[what])
		var book := PieceBook.new()
		_same(session.plan, book, what)
		for values: Dictionary in [{"w": 11.0}, {"w": 11.5}, {"w": 11.0}, {"floors": 4}, {"floors": 2}, {"d": 9.0}, {"x": -1.0, "w": 11.0}, {"roof": "hip"}]:
			var trial := session.trial_mass(1, values)
			if trial != null:
				_same(trial, book, "%s %s" % [what, values])
		_same(session.plan, book, "%s, back again" % what)
		var drawn: int = book.misses
		for i in 2:
			_same(session.trial_mass(1, {"w": 11.0}), book, "%s, the same again" % what)
		check_true(book.misses == drawn and book.hits > 0, "%s: what was there before is only lent" % what)


func test_nothing_stale_after_any_choice() -> void:
	for family: StringName in BlockSession.Styles.ids():
		var session := _session(_plan(2, family))
		var book := PieceBook.new()
		_same(session.plan, book, String(family))
		for step: Array in [
				[&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"}],
				[&"choose", {"field": &"trim", "value": "bm_trim_black", "scope": &"building"}],
				[&"choose", {"field": &"windows", "value": "tall", "scope": &"building"}],
				[&"choose", {"field": &"extras", "value": "none", "scope": &"building"}],
				[&"shuffle", {"scope": &"building"}],
				[&"set_detail_rules", {"on": true}],
				[&"undo", {}], [&"undo", {}], [&"redo", {}]]:
			session.request_action(step[0], step[1])
			_same(session.plan, book, "%s after %s %s" % [family, step[0], step[1].get("field", "")])
		# One bay of its own, its neighbours as they were.
		var cell := Vector3i(session.plan.mass_cells(session.plan.masses[0])[0], 1, session.plan.mass_cells(session.plan.masses[0])[2])
		session.cycle_detail(cell, 0)
		_same(session.plan, book, "%s, one window changed" % family)
		# One bay with a finish of its own: only the bay knows, its part looks as before.
		session.select_surface(cell, 0)
		for finish: String in ["bm_brick_red", "bm_lap_sky"]:
			check_true(session.request_action(&"choose", {"field": &"wall", "value": finish, "scope": &"surface"}), "%s: %s on one bay" % [family, finish])
			_same(session.plan, book, "%s, one bay in %s" % [family, finish])
			check_eq(session.plan.wall_material_of(cell, 0), StringName(finish), "%s: that bay wears it" % family)


func test_one_plan_does_not_lend_to_another_wrongly() -> void:
	var book := PieceBook.new()
	for round in 2:
		for floors in [1, 2, 5]:
			for family: StringName in [&"", &"cottage", &"suburban", &"contemporary", &"industrial"]:
				_same(_plan(floors, family), book, "%s %d, round %d" % [family, floors, round])


func test_the_book_stays_small() -> void:
	var book := PieceBook.new()
	for i in 400:
		var sink := BlockMeshBuilder.GroundSink.new()
		var key := [i]
		if not book.take(sink, key):
			sink.box(Transform3D.IDENTITY, Vector3(i, 0, 0), Vector3.ONE, &"trim", true)
			for k in 100:
				sink.box(Transform3D.IDENTITY, Vector3(i, k, 0), Vector3.ONE, &"trim", true)
			book.done(sink, key)
	check_true(book.corners() <= PieceBook.MOST + 4000, "one half: %d corners" % book.corners())
	var again := BlockMeshBuilder.GroundSink.new()
	check_true(book.take(again, [399]), "the last piece is known")
	check_eq(again.corners_of(&"trim").size(), 101 * 36, "and whole")
	check_eq(again.corners_of(&"trim")[0].x, 398.5, "and its own")


func test_the_price_of_a_preview_is_the_price() -> void:
	for plan: BlockPlan in [_plan(1, &"cottage"), _plan(6), _garden(_plan(2, &"")), _hung(_plan(2), [&"porch_covered", &"balcony_plain"]), BlockTemplates.corner_shop(), BlockTemplates.terrace()]:
		var whole := plan.compile(&"draft")
		var quick := plan.compile_preview()
		check_eq(quick.calculate_base_cost(), whole.calculate_base_cost(), "%d cells: the same cents" % plan.cells.size())
		check_eq(quick.compute_footprint_polygon(), whole.compute_footprint_polygon(), "and outline")
	check_eq(BlockPlan.new().compile_preview(), null, "nothing costs nothing")


func test_surfaces_ask_the_wall_once() -> void:
	var plan := _hung(_plan(2), [&"porch_wrap", &"balcony_plain"])
	var frame := plan.frame_of(1)
	for dir in 4:
		var floors := Marks.floors(plan, frame, dir)
		check_eq(Marks.floors(plan, frame, dir, Marks.parts_of(plan)), floors, "floors along wall %d" % dir)
		check_eq(Marks.of_wall(plan, frame, dir, floors, plan.auto_door()), Marks.of_wall(plan, frame, dir), "marks of wall %d" % dir)


# --- the builder ----------------------------------------------------------------


func _open(plan: BlockPlan) -> BlockBuilder:
	var builder := BlockBuilder.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(_session(plan))
	return builder


func _is_plan(builder: BlockBuilder, when: String) -> void:
	check_eq(builder._model.mesh.get_faces(), BlockMeshBuilder.build(builder.session.plan, Vector2.ZERO).get_faces(), "%s: the picture is the plan" % when)


func test_a_drag_let_go_draws_the_plan_once() -> void:
	var builder := _open(_plan())
	var session := builder.session
	builder._drag = {"mode": &"resize", "moved": true}
	builder._preview_key = "held"
	var trial := session.trial_mass(1, {"w": 12.0})
	builder._show_trial(trial)
	check_true(builder._preview == trial and builder._trial_cost > builder._cost_now(), "a wider house, for more")
	var shown := builder._model.mesh
	builder._drag["trial"] = trial
	builder._drag["why"] = []
	var drag := builder._drag
	builder._drag = {}
	builder._release_edit(drag)
	check_true(builder._rebuild_queued and builder._model.mesh == shown, "let go: the last preview stays until the plan is drawn")
	check_eq([builder._preview, builder._preview_key], [null, ""], "but it is no preview any more")
	builder._rebuild()
	_is_plan(builder, "let go")
	session.request_action(&"undo")
	builder._rebuild()
	_is_plan(builder, "undone")
	# Taken back while held: nothing is queued, so the plan comes back at once.
	builder._preview_key = "held"
	builder._show_trial(session.trial_mass(1, {"w": 13.0}))
	builder._clear_preview()
	_is_plan(builder, "cancelled")
	var book := builder._book
	builder.close()
	check_true(builder._book != book and builder._book.corners() == 0, "a closed builder keeps no pieces")
	builder.free()


func test_the_readout_says_why_while_it_is_held() -> void:
	var builder := _open(_plan())
	builder._drag = {"mode": &"resize", "moved": true}
	builder._show_trial(builder.session.trial_mass(1, {"w": 12.0}))
	builder._aim_box = {"rect": Rect2(0, 0, 12, 8), "base": 0, "floors": 2, "ok": true, "why": []}
	builder._publish_gesture()
	check_eq([builder.session.gesture["ok"], builder.session.gesture["reason"]], [true, ""], "on the lot")
	builder._trial_past = 1.25
	builder._publish_gesture()
	check_eq([builder.session.gesture["ok"], builder.session.gesture["reason"]], [false, "The building reaches 1.3 m past the lot line."], "past it")
	builder._drag = {}
	builder.close()
	builder.free()


func test_the_stage_shows_dust_and_the_raise_handle() -> void:
	for floors in [1, 2, 6]:
		var builder := _open(_plan(floors))
		builder.frame_building()
		var top: Vector3 = Handles.of_part(builder.session, builder.session.plan.masses[0], 0).filter(func(handle: Dictionary) -> bool: return handle["kind"] == &"top")[0]["at"]
		check_true(builder.camera.unproject_position(top).y >= BlockBuilder.TOP_BAR * builder._stretch().y - 1.0, "%d floors: the handle is clear of the top bar" % floors)
		var puffs := builder._viewport.find_child("GroundPuffs", true, false) as GroundPuffs
		check_true(puffs != null and puffs.sources_only == ([&"builder"] as Array[StringName]) and puffs.sources_never.is_empty(), "dust of the builder only")
		builder.close()
		builder.free()


# --- the shadow of a standing house ---------------------------------------------


func _blueprint(plan: BlockPlan, id: StringName) -> BuildingBlueprint:
	return plan.compile(id)


func test_a_house_casts_its_shadow_as_one() -> void:
	for plan: BlockPlan in [_plan(1, &"cottage"), _hung(_plan(2), [&"porch_screened", &"balcony_plain"]), _plan(3, &"contemporary"), _garden(_plan(2, &""))]:
		var sink := BlockMeshBuilder.Sink.new()
		BlockMeshBuilder.append(plan, sink, Vector2.ZERO)
		var mesh := BlockMeshBuilder.build(plan, Vector2.ZERO)
		var caster: ArrayMesh = mesh.get_meta(ShadowMesh.META)
		check_eq(caster.get_faces().size(), mesh.get_faces().size(), "every corner is in the shadow once")
		check_eq(caster.surface_get_material(0), null, "the solid ones without a material")
		var own := 0
		for i in mesh.get_surface_count():
			own += int(not ShadowMesh.is_plain(mesh.surface_get_material(i)))
		check_eq(caster.get_surface_count(), 1 + own, "%d surfaces cast in %d" % [mesh.get_surface_count(), 1 + own])
		for i in range(1, caster.get_surface_count()):
			check_false(ShadowMesh.is_plain(caster.surface_get_material(i)), "the others with their own")


func test_what_light_gets_through_is_no_solid_shadow() -> void:
	for id: StringName in [&"glass", &"bx_glass", &"bx_lattice"]:
		check_false(ShadowMesh.is_plain(BuildingMaterials.surface(id)), "%s keeps its own" % id)
	check_true(ShadowMesh.is_plain(BuildingMaterials.surface(&"bm_lap_mist")), "siding does not need it")
	for code: Array in [["void fragment() { ALBEDO = vec3(1.0); }", true], ["void fragment() { if (UV.x > 0.5) { discard; } }", false],
			["void fragment() { ALPHA = 0.5; }", false], ["void vertex() { VERTEX.y += 0.1; }", false], ["render_mode cull_disabled;", false],
			["// discard\nvarying vec3 at;\nvoid vertex() { at = VERTEX; }", true], ["void vertex() { if (VERTEX.y == 0.0) { UV.x = 1.0; } }", true]]:
		var shader := Shader.new()
		shader.code = "shader_type spatial;\n" + code[0]
		var material := ShaderMaterial.new()
		material.shader = shader
		check_eq(ShadowMesh.is_plain(material), code[1], code[0])


func test_no_shadow_stays_behind() -> void:
	var district := RuntimeBakeDistrict.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(district)
	district.setup(null, {"collision_enabled": false})
	var casting := func() -> Array:
		return district.find_children("Shadow_*", "MultiMeshInstance3D", true, false)
	var home := _blueprint(_plan(2), &"a")
	var other := _blueprint(_plan(1, &"cottage"), &"b")
	var rows := [{"id": &"a", "blueprint": home, "transform": Transform3D.IDENTITY},
		{"id": &"a2", "blueprint": home, "transform": Transform3D(Basis.IDENTITY, Vector3(30, 0, 0))},
		{"id": &"b", "blueprint": other, "transform": Transform3D(Basis.IDENTITY, Vector3(0, 0, 30))}]
	district.set_entries(rows)
	check_eq(casting.call().size(), 2, "one for each design")
	for node in district.get_multimesh_nodes():
		check_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "the house itself casts none")
	for node: MultiMeshInstance3D in casting.call():
		check_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "its shadow is not seen itself")
	rows[2]["transform"] = Transform3D(Basis.IDENTITY, Vector3(9, 0, 30))
	district.set_entries(rows)
	var moved: Array = casting.call().filter(func(node: MultiMeshInstance3D) -> bool: return node.multimesh.instance_count == 1)
	check_eq([casting.call().size(), moved.size(), moved[0].custom_aabb.get_center().x > 8.0], [2, 1, true], "a moved house takes it along")
	district.set_entries(rows.slice(1, 2))
	check_eq([casting.call().size(), casting.call()[0].multimesh.instance_count], [1, 1], "gone with the houses that go")
	district.set_entries([])
	check_eq(casting.call().size(), 0, "none left")
	district.free()


# --- the lot's answer -----------------------------------------------------------


func test_the_lot_answers_once_a_step() -> void:
	var lot := LotTest.new()
	lot._open_lane()
	var root: BuildingRoot = lot._lane
	var session := root.open_builder(null, LotTest.LOT).session
	session.site_provider = BlockLotSite.for_lot.bind(LotTest.LOT, root.registry)
	session.site = session.site_provider.call(session.blueprint())
	var told := [0]
	session.changed.connect(func() -> void: told[0] += 1)
	var fresh := func() -> Dictionary:
		var held := session.site_status
		root._refresh_site_status(session)
		var out := session.site_status
		session.site_status = held
		return out
	var steps := {
		"wider": func() -> void: session.set_mass(1, {"w": 11.0}),
		"painted": func() -> void: session.request_action(&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"}),
		"undone": func() -> void: session.request_action(&"undo"),
	}
	for what: String in steps:
		told[0] = 0
		steps[what].call()
		check_eq(told[0], 1, "%s: the HUD hears of it once" % what)
		check_eq(session.site_status, fresh.call(), "%s: with the lot's answer" % what)
		told[0] = 0
		var mark := {"text": "not asked again"}
		session.site_status = mark
		root._look_again(session)
		check_eq([session.site_status, told[0]], [mark, 0], "%s: nothing went on, so nobody asks twice" % what)
	# What goes on after its step is looked at again.
	session.set_mass(1, {"floors": 3})
	session.discard_changes()
	session.site_status = {"text": "old"}
	root._look_again(session)
	check_eq(session.site_status, fresh.call(), "started over: asked again")
	session.set_mass(1, {"floors": 3})
	session.site_status = {"text": "old"}
	session.dirty = not session.dirty
	root._look_again(session)
	check_eq(session.site_status, fresh.call(), "saved: asked again")
	lot._close_lane()
