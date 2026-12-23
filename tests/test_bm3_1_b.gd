extends TestCase
## BM3.1: cut-outs, whole-part edits, groups and copies on the block builder's parts.

const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")

var said := ""


func _session(w: float = 12.0, d: float = 10.0, floors: int = 2, family: StringName = &"cottage") -> BlockSession:
	var session := BlockSession.new()
	session.new_building()
	session.plan.seed_value = 7
	session.request_action(&"set_family", {"value": family, "scope": &"building"})
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": w, "d": d, "floors": floors})
	session.message_posted.connect(func(text: String) -> void: said = text)
	said = ""
	return session


func _shell(session: BlockSession) -> BuildingBlueprint:
	return session.plan.compile(&"bp_test")


func _part(session: BlockSession, id: int) -> Dictionary:
	return session.plan.masses[session.plan.mass_index(id)]


## Exactly one undo step, exact both ways.
func _check_one_step(session: BlockSession, before: Dictionary, label: String) -> void:
	var after := session.plan.to_dict()
	check_true(session.undo(), "%s: undo" % label)
	check_eq(session.plan.to_dict(), before, "%s: one undo brings everything back" % label)
	check_true(session.redo(), "%s: redo" % label)
	check_eq(session.plan.to_dict(), after, "%s: redo is exact" % label)


func _check_sound(session: BlockSession, label: String) -> void:
	var shell := _shell(session)
	check_true(shell != null and shell.validate(), "%s: valid" % label)
	var doors := 0
	for wall in shell.floors[0].walls:
		for opening in wall.openings:
			doors += 1 if opening["kind"] == "door" and float(opening["width"]) >= 0.6 else 0
	check_true(doors > 0, "%s: a door" % label)
	for floor_data in shell.floors:
		check_true(floor_data.slab_polygon.size() >= 4, "%s: a slab on floor %d" % [label, floor_data.floor_index])
		# No wall twice, and none inside the building.
		var seen: Dictionary = {}
		for wall in floor_data.walls:
			var ends := [wall.start_pt.snapped(Vector2.ONE * 0.01), wall.end_pt.snapped(Vector2.ONE * 0.01)]
			ends.sort()
			check_false(seen.has(ends), "%s: no wall twice" % label)
			seen[ends] = true
	var again := BlockPlan.from_dict(bytes_to_var(var_to_bytes(session.plan.to_dict())))
	check_eq(again.to_dict(), session.plan.to_dict(), "%s: reloads the same" % label)
	check_eq(again.compile(&"bp_test").get_signature(), shell.get_signature(), "%s: builds the same after a reload" % label)


# --- cut-outs -----------------------------------------------------------------


func test_recess_takes_the_entry_back() -> void:
	var session := _session()
	var before := session.plan.to_dict()
	var price := _shell(session).calculate_base_cost()
	check_true(session.carve(Rect2(4, 0, 4, 1.5), 0, 2), "cut a recess")
	var cut := session.cut_box()
	check_eq([cut["x"], cut["z"], cut["w"], cut["d"], cut["base"], cut["floors"]], [4.0, 0.0, 4.0, 1.5, 0, 2], "where it was drawn")
	check_eq(session.selected, 1, "its part stays selected")
	check_true(session.plan.masses.size() == 1, "still one part")
	check_false(session.plan.has(session.plan.cell_at(Vector2(6, 0.5)).x * Vector3i.RIGHT + Vector3i(0, 0, session.plan.cell_at(Vector2(6, 0.5)).y)), "open to the front")
	check_true(_shell(session).calculate_base_cost() != price, "another price")
	_check_sound(session, "recess")
	_check_one_step(session, before, "recess")


func test_recess_under_an_upper_floor() -> void:
	var session := _session()
	check_true(session.carve(Rect2(4, 0, 4, 1.5), 0, 1), "one storey only")
	_check_sound(session, "sheltered entry")
	check_eq(session.plan.level_count(), 2, "the floor above stays")
	var bay := session.plan.cell_at(Vector2(6, 0.5))
	check_true(session.plan.has(Vector3i(bay.x, 1, bay.y)), "and reaches over it")


func test_courtyard_is_closed_all_round() -> void:
	var session := _session(14.0, 14.0, 2)
	var before := session.plan.to_dict()
	check_true(session.carve(Rect2(5, 5, 4, 4), 0, 2), "cut a courtyard")
	_check_sound(session, "courtyard")
	var plan := session.plan
	var id := session.selected_cut
	var inner := 0
	for cell: Vector3i in plan.cells:
		for dir in 4:
			if cell.y == 0 and plan.shows_wall(cell, dir) and int(plan.place_of(cell, dir)["sid"]) == id:
				inner += 1
	check_true(inner >= 4, "walls face the yard, %d bays" % inner)
	var door := plan.auto_door()
	check_true(int(plan.place_of(Vector3i(door.x, door.y, door.z), door.w)["sid"]) == 1, "the way in is from outside")
	_check_one_step(session, before, "courtyard")


func test_choices_on_a_yard_wall_stay_with_it() -> void:
	var session := _session(14.0, 14.0, 2)
	session.carve(Rect2(5, 5, 4, 4), 0, 2)
	var id := session.selected_cut
	var plan := session.plan
	var wall: Array = []
	for cell: Vector3i in plan.cells:
		if cell.y == 1 and plan.shows_wall(cell, 0) and int(plan.place_of(cell, 0)["sid"]) == id:
			wall = [cell, 0]
	check_false(wall.is_empty(), "a wall that faces the yard")
	session.select_surface(wall[0], wall[1])
	check_true(session.request_action(&"choose", {"field": "detail", "value": &"round", "state": "locked", "scope": &"surface"}), "round window")
	session.select_cut(id)
	check_true(session.request_action(&"move_by", {"x": 1.0, "z": -1.0}), "move the yard")
	var kept: Array = session.plan.overrides.filter(func(row: Dictionary) -> bool: return int(row["sid"]) == id)
	check_eq(kept.size(), 1, "the choice is still there")
	var at := session.plan.face_of(kept[0])
	check_true(at.y == 1 and session.plan.detail_at(Vector3i(at.x, at.y, at.z), at.w, session.plan.auto_door()) == &"round", "and shows")
	check_true(session.request_action(&"remove_mass"), "fill it in")
	check_eq(session.plan.masses.size(), 1, "the part stays")
	check_true(session.plan.overrides.filter(func(row: Dictionary) -> bool: return int(row["sid"]) == id).is_empty(), "the choice went with the wall")
	check_true(session.plan.next_mass_id() > id, "its number is not used again")


func test_setback_opens_a_terrace_and_keeps_the_roof() -> void:
	var session := _session(12.0, 10.0, 3, &"urban")
	session.request_action(&"choose", {"field": "roof", "value": &"parapet", "state": "locked", "scope": &"part"})
	var rows := session.plan.overrides.duplicate(true)
	check_true(session.carve(Rect2(0, 0, 12, 3), 2, 1), "set the top storey back")
	_check_sound(session, "setback")
	check_eq(session.plan.overrides, rows, "the roof choice is untouched")
	check_eq(session.cut_box()["roof"], &"terrace", "a terrace")
	var mesh := BlockMeshBuilder.build(session.plan, Vector2.ZERO)
	check_true(mesh.get_surface_count() > 0, "drawn")
	check_true(session.request_action(&"set_cut", {"roof": "flat"}), "another floor on it")
	check_eq(session.cut_box()["roof"], &"flat", "flat")
	check_true(session.request_action(&"set_cut", {"base": 1, "floors": 2}), "a storey deeper")
	_check_sound(session, "deeper setback")


func test_cuts_follow_their_part() -> void:
	var session := _session(12.0, 10.0, 3)
	session.carve(Rect2(9, 0, 3, 4), 2, 1)
	var id := session.selected_cut
	session.set_mass(1, {"w": 16.0, "floors": 4})
	var box := Cuts.box_of(session.plan.masses[0], Cuts.find(session.plan, id)[1])
	check_eq([box["x"], box["w"], box["base"], box["floors"]], [13.0, 3.0, 3, 1], "it stays in its corner, at the top")
	session.set_mass(1, {"x": 5.0})
	box = Cuts.box_of(session.plan.masses[0], Cuts.find(session.plan, id)[1])
	check_eq(box["x"], 18.0, "and moves along")
	_check_sound(session, "followed")


func test_bad_cuts_change_nothing() -> void:
	var session := _session()
	session.carve(Rect2(4, 0, 4, 1.5), 0, 2)
	var id := session.selected_cut
	var before := session.plan.to_dict()
	for values: Dictionary in [{"w": 0.5}, {"x": 0.5}, {"x": 0.0, "w": 12.0, "d": 10.0}, {"x": 0.0, "z": 4.0, "w": 12.0, "d": 2.0}, {"d": 9.5}]:
		said = ""
		check_false(session.set_cut(id, values), "refused: %s" % values)
		check_false(said.is_empty(), "with a reason: %s" % values)
		check_eq(session.plan.to_dict(), before, "nothing changed: %s" % values)
	check_false(session.carve(Rect2(40, 40, 3, 3), 0, 1), "nothing there")
	check_false(session.carve(Rect2(4.5, 0, 3, 1), 0, 2), "cut already")
	check_eq(session.plan.to_dict(), before, "still unchanged")
	session.undo()
	check_false(session.plan.masses[0].has("cuts"), "one step made the cut, refusals made none")
	session = _session(6.0, 6.0, 2)
	session.add_mass(&"tower", Rect2(6, 0, 5, 5))
	var tower := session.selected
	before = session.plan.to_dict()
	check_false(session.carve(Rect2(8, 0, 3, 2), 0, 1), "a round tower cannot be cut")
	check_eq(session.plan.to_dict(), before, "and stays round")
	check_true(session.plan.mass_index(tower) >= 0, "the tower is there")


func test_block_edits_over_a_cut_keep_the_hole() -> void:
	var session := _session(14.0, 14.0, 2)
	session.carve(Rect2(5, 5, 4, 4), 0, 2)
	var hole := session.plan.cell_at(Vector2(7, 7))
	var corner := session.plan.cell_at(Vector2(0.5, 0.5))
	check_true(session.remove_cells([Vector3i(corner.x, 1, corner.y)]) > 0, "take a block off a corner")
	hole = session.plan.cell_at(Vector2(7, 7))
	check_false(session.plan.has(Vector3i(hole.x, 0, hole.y)), "the yard is still open")
	_check_sound(session, "split")


# --- parts --------------------------------------------------------------------


func test_stack_a_tower_and_join_a_wing() -> void:
	var session := _session(10.0, 8.0, 2, &"victorian" if &"victorian" in Styles.ids() else &"cottage")
	check_true(session.add_mass(&"box", Rect2(10, 2, 5, 5)), "a wing")
	var wing := session.selected
	check_true(session.add_mass(&"tower", Rect2(1, 1, 4, 4), 2), "a tower on the roof")
	_check_sound(session, "tower and wing")
	var shell := _shell(session)
	check_eq(shell.floors[0].slab_polygon.size() >= 6, true, "one outline round house and wing")
	check_eq(int(_part(session, wing)["base"]), 0, "the wing stands on the ground")


func test_overhang_is_a_choice_and_the_default_draws_the_same() -> void:
	var session := _session()
	var auto := session.overhang_of(session.selected_mass())
	check_true(auto > 0.0, "a cottage has eaves")
	var plain := BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_aabb()
	check_true(session.request_action(&"set_mass", {"key": "overhang", "value": 1.0}), "pull them out")
	check_eq(session.get_snapshot()["overhang"], 1.0, "as far as asked")
	var wide := BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_aabb()
	check_true(wide.size.x > plain.size.x + 0.3 or wide.size.z > plain.size.z + 0.3, "the roof reaches out further")
	check_true(session.request_action(&"set_mass", {"key": "overhang", "value": 9.0}), "too far")
	check_eq(session.get_snapshot()["overhang"], Styles.OVERHANG_MAX, "is held back")
	_check_sound(session, "wide eaves")
	session.request_action(&"set_mass", {"key": "roof", "value": "parapet"})
	check_eq(session.get_snapshot()["overhang"], -1.0, "a parapet has none")


func test_groups_move_and_go_together() -> void:
	var session := _session(8.0, 8.0, 2)
	session.add_mass(&"box", Rect2(8, 0, 4, 4))
	var a := session.selected
	session.add_mass(&"box", Rect2(8, 4, 4, 4))
	var b := session.selected
	session.request_action(&"select_mass", {"value": a, "add": true})
	check_eq(session.get_snapshot()["selection"], [b, a] as Array[int], "both selected")
	check_true(session.request_action(&"group"), "grouped")
	session.select_mass(0)
	session.select_mass(a)
	check_true(session.get_snapshot()["grouped"], "one click takes the group")
	var before := session.plan.to_dict()
	check_true(session.request_action(&"move_by", {"x": 0.0, "z": -2.0}), "move it")
	check_eq([_part(session, a)["z"], _part(session, b)["z"]], [-2.0, 2.0], "both moved")
	_check_one_step(session, before, "group move")
	check_true(session.request_action(&"remove_mass"), "remove it")
	check_eq(session.plan.masses.size(), 1, "both gone")
	check_false(session.request_action(&"remove_mass"), "nothing selected, nothing removed")
	session.select_mass(1)
	check_false(session.request_action(&"remove_mass"), "the last part stays")


func test_copies_get_their_own_ids_and_choices() -> void:
	var session := _session(6.0, 8.0, 2)
	session.carve(Rect2(2, 0, 2, 1.5), 0, 1)
	var cut := session.selected_cut
	var cell := session.plan.cell_at(Vector2(0.6, 0.2))
	session.select_surface(Vector3i(cell.x, 1, cell.y), 0)
	session.request_action(&"choose", {"field": "detail", "value": &"arch", "state": "locked", "scope": &"surface"})
	session.select_mass(1)
	var before := session.plan.to_dict()
	check_true(session.request_action(&"duplicate_mass", {"count": 3, "dir": 1}), "a row of three more")
	check_eq(session.plan.masses.size(), 4, "four in a row")
	var ids: Dictionary = {}
	for mass in session.plan.masses:
		check_false(ids.has(int(mass["id"])), "part ids differ")
		ids[int(mass["id"])] = true
		for id in Cuts.ids(mass):
			check_false(ids.has(id), "cut-out ids differ")
			ids[id] = true
	check_eq(ids.size(), 8, "four parts, four cut-outs")
	check_true(ids.has(cut), "the original keeps its number")
	var xs := session.plan.masses.map(func(mass: Dictionary) -> float: return mass["x"])
	check_eq(xs, [0.0, 6.0, 12.0, 18.0], "touching and in line")
	var arches := session.plan.overrides.filter(func(row: Dictionary) -> bool: return str(row["value"]) == "arch" and row["state"] == "locked")
	check_eq(arches.size(), 4, "every copy has the locked window")
	_check_sound(session, "row")
	_check_one_step(session, before, "row of copies")


func test_mirror_flips_choices_and_twice_is_nothing() -> void:
	var session := _session(9.0, 8.0, 2)
	session.carve(Rect2(0, 0, 2, 2), 0, 2)
	var cell := session.plan.cell_at(Vector2(8.5, 1.0))
	session.select_surface(Vector3i(cell.x, 1, cell.y), 1)
	session.request_action(&"choose", {"field": "detail", "value": &"round", "state": "locked", "scope": &"surface"})
	session.select_mass(1)
	var before := session.plan.to_dict()
	check_true(session.request_action(&"mirror", {"axis": "x"}), "mirror")
	check_eq(Cuts.boxes(session.plan.masses[0])[0]["x"], 7.0, "the cut-out changed sides")
	var row: Dictionary = session.plan.overrides.filter(func(each: Dictionary) -> bool: return str(each["value"]) == "round")[0]
	check_eq(int(row["face"]), 3, "the round window is on the left now")
	_check_sound(session, "mirrored")
	_check_one_step(session, before, "mirror")
	session.request_action(&"mirror", {"axis": "x"})
	check_eq(session.plan.to_dict(), before, "twice is as before")
	session.add_mass(&"box", Rect2(9, 0, 4, 4))
	check_true(session.request_action(&"mirror", {"axis": "z", "copy": true}), "a twin wing")
	check_eq(session.plan.masses.size(), 3, "three parts")
	check_eq(float(_part(session, session.selected)["z"]), 4.0, "on the other side of the middle")


func test_exact_sizes() -> void:
	var session := _session()
	check_true(session.request_action(&"set_area", {"w": 9.25, "d": 7.5, "floors": 3}), "type a size")
	var area: Dictionary = session.get_snapshot()["area"]
	check_eq([area["x"], area["z"], area["w"], area["d"]], [0.0, 0.0, 9.25, 7.5], "exactly that")
	check_false(session.request_action(&"set_area", {"w": 99.0}), "too wide")
	check_false(said.is_empty(), "says why")


# --- the pointer --------------------------------------------------------------


func _view(session: BlockSession) -> BlockBuilder:
	var builder := BlockBuilder.new()
	get_tree_root().add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(session)
	return builder


func _screen(builder: BlockBuilder, point: Vector3) -> Vector2:
	return builder.camera.unproject_position(point) / builder._stretch()


func _handle(builder: BlockBuilder, kind: StringName, out := Vector2.ZERO) -> Dictionary:
	for handle in builder._handles:
		if handle["kind"] == kind and (out == Vector2.ZERO or handle["out"] == out):
			return handle
	return {}


static func _button(builder: BlockBuilder, at: Vector2, down: bool, shift := false, ctrl := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	builder._on_button(event)


static func _move(builder: BlockBuilder, at: Vector2, held := true, shift := false, ctrl := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.relative = at - builder._mouse
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	builder._on_motion(event)


func _drag(builder: BlockBuilder, from: Vector3, by: Vector3, shift := false, ctrl := false) -> void:
	_button(builder, _screen(builder, from), true, shift, ctrl)
	_move(builder, _screen(builder, from + by * 0.5), true, shift, ctrl)
	_move(builder, _screen(builder, from + by), true, shift, ctrl)
	_button(builder, _screen(builder, from + by), false, shift, ctrl)


func test_every_handle_does_its_own_thing_in_one_step() -> void:
	var session := _session(8.0, 8.0, 2)
	var builder := _view(session)
	var cases := [
		[&"corner", Vector2(-1, -1), Vector3(-2, 0, -1), ["x", "z", "w", "d"]],
		[&"side", Vector2(0, -1), Vector3(0, 0, -2), ["z", "d"]],
		[&"top", Vector2.ZERO, Vector3(0, 3, 0), ["floors"]],
	]
	for case: Array in cases:
		var before := session.plan.to_dict()
		var was := session.selected_mass().duplicate(true)
		var handle := _handle(builder, case[0], case[1])
		check_false(handle.is_empty(), "%s is there" % case[0])
		_drag(builder, handle["at"], case[2])
		var now := session.selected_mass()
		for key: String in ["x", "z", "w", "d", "floors"]:
			check_eq(now[key] != was[key], key in case[3], "%s and %s" % [case[0], key])
		check_eq(session.gesture, {}, "%s: the gesture is over" % case[0])
		builder._rebuild()
		_check_one_step(session, before, String(case[0]))
		builder._rebuild()
	var pitch := float(session.get_snapshot()["selected"]["pitch"])
	_drag(builder, _handle(builder, &"pitch")["at"], Vector3(0, 1.5, 0))
	check_true(float(session.get_snapshot()["selected"]["pitch"]) > pitch, "the ridge handle makes the roof steeper")
	builder._rebuild()
	var reach := session.overhang_of(session.selected_mass())
	var eave := _handle(builder, &"eave")
	_drag(builder, eave["at"], Vector3(eave["out"].x, 0, eave["out"].y) * 0.4)
	check_true(session.overhang_of(session.selected_mass()) > reach + 0.2, "the eave handle pulls the roof out")
	_check_sound(session, "after all handles")
	builder.close()
	builder.free()


## A press on a part that is not selected takes that part, whatever is held and whatever
## was selected before: a short drag must never move or measure the old selection.
func test_a_drag_from_an_unselected_part_takes_that_part() -> void:
	for held: String in ["plain", "shift", "ctrl", "shift group", "group", "cut-out", "shift cut-out"]:
		var session := _session(8.0, 8.0, 2)
		session.add_mass(&"box", Rect2(8, 2, 4, 3))
		session.add_mass(&"box", Rect2(-4, 2, 4, 3))
		var wing: int = session.plan.masses[1]["id"]
		var pair: Array = [wing]
		if held.ends_with("group"):
			pair = [wing, int(session.plan.masses[2]["id"])]
			session.select_mass(pair[0])
			session.select_mass(pair[1], true)
			check_true(session.request_action(&"group", {}), "a group")
		if held.ends_with("cut-out"):
			check_true(session.carve(Rect2(0, 0, 3, 2), 0, 1), "a cut-out, selected")
		else:
			session.select_mass(1)
		var builder := _view(session)
		var before := session.plan.to_dict()
		var rects := session.plan.masses.map(func(m: Dictionary) -> Rect2: return BlockMass.area(m))
		var from := Vector3(10, 1.4, 2)
		var to := _screen(builder, from + Vector3(0, 0, -0.5))
		var shift := held.begins_with("shift")
		var ctrl := held == "ctrl"
		# One motion for the whole drag: the first preview is the one that is built.
		_button(builder, _screen(builder, from), true, shift, ctrl)
		_move(builder, to, true, shift, ctrl)
		var live := session.gesture
		check_eq(live.get("kind"), &"move", "%s: a move" % held)
		var whole := rects[1] as Rect2 if pair.size() == 1 else (rects[1] as Rect2).merge(rects[2])
		check_eq(live.get("size"), whole.size, "%s: the readout is about the pressed part" % held)
		check_true(live.get("offset", Vector2.ZERO).is_equal_approx(Vector2(0, -0.5)), "%s: and how far it went: %s" % [held, live.get("offset")])
		_button(builder, to, false, shift, ctrl)
		check_eq(session.selected in pair or ctrl, true, "%s: the pressed part is selected" % held)
		for index in rects.size():
			var id: int = before["masses"][index]["id"]
			var by := Vector2(0, -0.5) if id in pair and not ctrl else Vector2.ZERO
			check_eq(BlockMass.area(session.plan.masses[index]).position, (rects[index] as Rect2).position + by, "%s: part %d" % [held, id])
		check_eq(session.plan.masses.size(), rects.size() + (1 if ctrl else 0), "%s: only Ctrl copies" % held)
		_check_one_step(session, before, held)
		builder.close()
		builder.free()


## Switching to the house by a press must not drag anything along with the same press.
func test_a_press_on_another_building_only_selects_it() -> void:
	_open_lane()
	var session := _new_on_lot()
	session.request_action(&"add_accessory", {})
	var before := [session.main_plan(), session.plan.to_dict()]
	var steps := session._undo.size()
	for shift: bool in [false, true]:
		session.select_structure(2)
		var builder := _lane.get_builder()
		builder._rebuild()
		var house := BlockPlan.from_dict(session.main_plan()).bounds()
		var spot := Vector3(house.get_center().x, 9.0, house.get_center().y)
		builder.camera.look_at_from_position(builder._world(spot + Vector3(0, 40, 0.1)), builder._world(spot), Vector3.UP)
		_button(builder, _screen(builder, builder._world(spot)), true, shift)
		_move(builder, _screen(builder, builder._world(spot + Vector3(2, 0, 0))), true, shift)
		_button(builder, _screen(builder, builder._world(spot + Vector3(2, 0, 0))), false, shift)
		check_eq(session.lot_parts.active, 1, "the house is on screen")
		check_eq([session.main_plan(), session.lot_parts.record(2)["plan"]], before, "nothing moved")
		check_eq(session._undo.size(), steps, "and no step was made")
	_close_lane()


## A copy let go behind the building slides up to a wall it can really join, not to a corner,
## and a group slides so that no member is left standing alone.
func test_copies_slide_to_a_wall_and_not_to_a_corner() -> void:
	for both: bool in [false, true]:
		var session := _session(6.0, 6.0, 2)
		session.add_mass(&"box", Rect2(6, 1, 4, 3))
		session.request_action(&"mirror", {"axis": "x", "copy": true})
		var ids: Array[int] = [int(session.plan.masses[1]["id"])]
		if both:
			ids.append(int(session.plan.masses[2]["id"]))
		var why: Array = []
		var made: Array[int] = []
		var trial := session.trial_move(ids, Vector2(0, 9), true, why, made)
		check_true(trial != null, "copied, both %s: %s" % [both, why])
		if trial != null:
			check_eq(trial.masses.size(), 3 + ids.size(), "with every copy")
			check_true(trial.is_connected_plan(), "and one building")
		if both and trial != null:
			check_eq(BlockMass.area(trial.masses[3]).position, Vector2(6, 4), "right behind the originals")
	# A box drawn diagonally behind the house, its side in line with the wall.
	var drawn := _session(6.0, 6.0, 1)
	check_true(drawn.add_mass(&"box", Rect2(6, 9, 4, 3)), "joined, not left at the corner")


## A wing in front of a wall must not swallow the dot that resizes the wall.
func test_a_side_dot_stands_clear_of_a_wing() -> void:
	var session := _session(6.0, 6.0, 2)
	var free := _handle_of(session, Vector2(1, 0))
	session.add_mass(&"box", Rect2(6, 1, 4, 3))
	session.select_mass(1)
	var above := _handle_of(session, Vector2(1, 0))
	check_true(above > session.plan.level_base(1) and above < session.plan.level_base(2), "beside the storey that is still free: %.2f" % above)
	check_eq(_handle_of(session, Vector2(-1, 0)), free, "an open wall keeps its dot where it was")


static func _handle_of(session: BlockSession, out: Vector2) -> float:
	for handle in BlockBuilder.Handles.of_part(session, session.selected_mass(), 0):
		if handle["kind"] == &"side" and handle["out"] == out:
			return (handle["at"] as Vector3).y
	return -1.0


## The middle of a twin is the middle of what it mirrors about, not of house and wing.
func test_a_side_wing_gets_a_twin_on_the_other_side() -> void:
	for sideways: bool in [true, false]:
		var session := _session(6.0, 6.0, 2)
		check_true(session.add_mass(&"box", Rect2(6, 1, 4, 3) if sideways else Rect2(1, 6, 3, 4)), "a wing")
		var before := session.plan.to_dict()
		check_true(session.request_action(&"mirror", {"axis": "x" if sideways else "z", "copy": true}), "a twin")
		check_eq(session.plan.masses.size(), 3, "three parts")
		check_eq(BlockMass.area(session.selected_mass()), Rect2(-4, 1, 4, 3) if sideways else Rect2(1, -4, 3, 4), "against the opposite wall")
		_check_sound(session, "twin")
		_check_one_step(session, before, "twin")
	# With everything selected there is no rest to mirror about: the building's own middle.
	var whole := _session(6.0, 6.0, 1)
	var alone := whole.plan.to_dict()
	check_false(whole.request_action(&"mirror", {"axis": "x", "copy": true}), "a twin of the only part lands on itself")
	check_eq(whole.plan.to_dict(), alone, "and changes nothing")


func test_live_gesture_tells_size_price_and_refusal() -> void:
	var session := _session(8.0, 8.0, 2)
	var builder := _view(session)
	var side := _handle(builder, &"side", Vector2(0, -1))
	_button(builder, _screen(builder, side["at"]), true)
	_move(builder, _screen(builder, side["at"] + Vector3(0, 0, -2)))
	var live := session.gesture
	check_eq(live["kind"], &"resize", "resizing")
	check_eq([live["size"], live["delta"]], [Vector2(8, 10), Vector2(0, 2)], "result and difference")
	check_true(int(live["cost_delta_cents"]) > 0, "costs more")
	check_eq(int(live["cost_cents"]) - int(live["cost_delta_cents"]), _shell(session).calculate_base_cost(), "against the price now")
	var before := session.plan.to_dict()
	builder.cancel_gesture(&"escape")
	check_eq(session.plan.to_dict(), before, "Esc leaves the plan")
	check_eq(session.gesture, {}, "and ends the gesture")
	builder.close()
	builder.free()


func test_cut_tool_on_wall_and_roof() -> void:
	var session := _session(14.0, 14.0, 2, &"urban")
	session.request_action(&"choose", {"field": "roof", "value": &"flat", "scope": &"part"})
	var builder := _view(session)
	session.request_action(&"set_tool", {"value": &"cut"})
	var before := session.plan.to_dict()
	_move(builder, _screen(builder, Vector3(4, 1.4, 0)), false)
	check_true(builder._preview != null, "hovering a wall shows the cut")
	_drag(builder, Vector3(4, 1.4, 0), Vector3(4, 0, 0))
	var cut := session.cut_box()
	check_eq([cut["x"], cut["w"], cut["z"], cut["d"], cut["floors"]], [4.0, 4.0, 0.0, 1.5, 1], "a recess where it was drawn")
	check_eq(session.tool, &"select", "ready to adjust it")
	builder._rebuild()
	var depth := _handle(builder, &"side", Vector2(0, 1))
	check_false(depth.is_empty(), "with handles of its own")
	_drag(builder, depth["at"], Vector3(0, 0, 1))
	check_eq(session.cut_box()["d"], 2.5, "a metre deeper")
	session.undo()
	session.undo()
	check_eq(session.plan.to_dict(), before, "two steps in all")
	builder._rebuild()
	session.request_action(&"set_tool", {"value": &"cut"})
	session.request_action(&"set_repeat", {"value": true})
	var y := session.plan.level_base(2) + 0.1
	_drag(builder, Vector3(5, y, 5), Vector3(4, 0, 4))
	check_eq([session.cut_box()["base"], session.cut_box()["floors"]], [0, 2], "inside the roof: a courtyard to the ground")
	check_eq(session.tool, &"cut", "the tool stays armed")
	_check_sound(session, "courtyard by hand")
	builder.close()
	builder.free()


func test_shift_click_and_ctrl_drag() -> void:
	var session := _session(8.0, 8.0, 2)
	session.add_mass(&"box", Rect2(8, 0, 5, 5))
	var wing := session.selected
	var builder := _view(session)
	var house := Vector3(1, 1.2, 0)
	_button(builder, _screen(builder, house), true, true)
	_button(builder, _screen(builder, house), false, true)
	check_eq(session.selection(), [wing, 1] as Array[int], "Shift-click adds")
	_button(builder, _screen(builder, house), true, true)
	_button(builder, _screen(builder, house), false, true)
	check_eq(session.selection(), [wing] as Array[int], "and takes away")
	var before := session.plan.to_dict()
	_drag(builder, Vector3(12.4, 2.4, 0), Vector3(0, 0, -5), false, true)
	check_eq(session.plan.masses.size(), 3, "Ctrl-drag leaves a copy")
	check_eq(float(_part(session, wing)["z"]), 0.0, "the original stays")
	check_true(session.selected != wing, "the copy is selected")
	_check_one_step(session, before, "copy drag")
	builder.close()
	builder.free()


# --- detached buildings ---------------------------------------------------------

const Property := preload("res://systems/building_editor/build_mode/bm3_1_b/BuildingProperty.gd")
const LOT := &"lot_bm31"
const OTHER_LOT := &"lot_bm31_b"

var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _ground: SlopedGround = null
var _ids: Dictionary = {}
var _heard: Array[String] = []


## Ground that remembers its pads in order, so an undo out of order shows.
class SlopedGround extends Node:
	var pads: Array[Dictionary] = []

	func get_height_at(x: float, z: float) -> float:
		for index in range(pads.size() - 1, -1, -1):
			if (pads[index]["rect"] as Rect2).grow(3.0).has_point(Vector2(x, z)):
				return pads[index]["y"]
		return x * 0.05 + z * 0.02

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		pads.append({"rect": ZoneGeom.bounds(footprint), "y": target_y})
		return pads.size()

	func undo_grading(token: Variant) -> void:
		if int(token) == pads.size():
			pads.pop_back()


func _town() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_ground = SlopedGround.new()
	get_tree_root().add_child(_ground)
	_parcels.add_community(ZoneGeom.rect_polygon(Rect2(-60, -60, 160, 120)))
	for row: Array in [[LOT, -20.0], [OTHER_LOT, 40.0]]:
		var parcel := ZoneParcel.new()
		parcel.id = row[0]
		parcel.assign_polygon(ZoneGeom.rect_polygon(Rect2(row[1], -20.0, 40.0, 40.0)), 0.0)
		parcel.community_id = _parcels.get_communities()[0]["id"]
		_parcels.add_parcel(parcel)
	_parcels.enforce_communities = true
	_heard.clear()
	EventBus.building_placed.connect(_on_placed)
	EventBus.building_removed.connect(_on_removed)


func _leave_town() -> void:
	EventBus.building_placed.disconnect(_on_placed)
	EventBus.building_removed.disconnect(_on_removed)
	CommandStack.clear()
	EconomyManager.reset()
	for node: Node in [_ground, _parcels]:
		get_tree_root().remove_child(node)
		node.free()
	_registry.shutdown()
	_registry.free()
	Ids.restore(_ids)


func _on_placed(id: StringName) -> void:
	_heard.append("placed %s" % id)


func _on_removed(id: StringName) -> void:
	_heard.append("removed %s" % id)


func _design(name: String, w: float, d: float, floors: int = 1) -> BuildingBlueprint:
	var session := _session(w, d, floors)
	var shell := session.plan.compile(StringName("bp_" + name.to_lower()))
	shell.name = name
	return shell


func _new_part(blueprint: BuildingBlueprint, at: Vector2, lot: StringName = LOT) -> Dictionary:
	return {"kind": &"new", "blueprint": blueprint, "anchor": at, "rotation": 0.0, "snap": false,
		"parcel_id": lot, "registry": _registry, "terrain": _ground}


## Accept whatever warnings a request has, as a second press on Apply does.
func _accept(request: Dictionary) -> Dictionary:
	var quote := Property.quote(request)
	if (quote["unacknowledged"] as Array).is_empty():
		return request
	var out := request.duplicate()
	out["acknowledged"] = quote["codes"]
	out["acknowledged_revision"] = quote["issue_revision"]
	return out


func _build_property() -> Array[BuildingInstance]:
	var request := _accept({"parts": [
		_new_part(_design("House", 10, 8, 2), Vector2(-8, 0)), _new_part(_design("Garage", 6, 6), Vector2(10, 5)),
	]})
	check_true(CommandStack.commit(Property.command(request)), "house and garage: %s" % Property.quote(request)["reason"])
	return _registry.get_property(_registry.get_all()[0].id)


## Everything an Apply may touch, without the edit counters an undo keeps.
func _town_content() -> Dictionary:
	var rows: Array = []
	for instance in _registry.get_all():
		var row := instance.to_dict()
		row.erase("revision")
		row["blueprint"] = var_to_str(row["blueprint"]).hash()
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	var lots: Array = []
	for id: StringName in [LOT, OTHER_LOT]:
		var lot := _parcels.get_parcel(id)
		lots.append([lot.get_building_ids(), lot.get_protected_building_ids(), lot.is_locked()])
	return {"funds": EconomyManager.get_balance_cents(), "rows": rows, "lots": lots,
		"pads": _ground.pads.duplicate(true)}


func test_house_and_garage_are_one_apply() -> void:
	_town()
	var empty := _town_content()
	var request := {"parts": [
		_new_part(_design("House", 10, 8, 2), Vector2(-8, 0)), _new_part(_design("Garage", 6, 6), Vector2(10, 5)),
	]}
	request = _accept(request)
	var quote := Property.quote(request)
	check_true(bool(quote["can_apply"]), "fits: %s" % quote["reason"])
	var each := 0
	for part: Dictionary in quote["parts"]:
		each += int(part["charge_cents"])
	check_eq(int(quote["charge_cents"]), each, "one price for both")
	check_true(int(quote["grading_cents"]) > 0, "the slope costs something")
	check_true(CommandStack.commit(Property.command(request)), "built")
	check_eq(empty["funds"] - EconomyManager.get_balance_cents(), each, "charged once")
	check_eq(CommandStack.get_undo_count(), 1, "one undo entry")
	check_eq(_registry.get_count(), 2, "two buildings")
	var house := _registry.get_all()[0]
	var garage := _registry.get_all()[1]
	check_eq([house.primary_id, garage.primary_id], [&"", house.id], "the garage belongs to the house")
	check_eq(_parcels.get_parcel(LOT).get_building_ids(), [house.id, garage.id] as Array[StringName], "house first on the lot")
	check_eq(_registry.get_property(garage.id), [house, garage] as Array[BuildingInstance], "found from either side")
	check_eq(_registry.get_primary(garage.id), house, "its main building")
	for index in 2:
		var staged: Transform3D = quote["parts"][index]["transform"]
		check_true(_registry.get_all()[index].transform.is_equal_approx(staged), "stands where the preview showed it")
	check_eq(_heard, ["placed %s" % house.id, "placed %s" % garage.id] as Array[String], "announced once each")
	var full := _town_content()
	check_true(CommandStack.undo(), "undo")
	check_eq(_town_content(), empty, "nothing left behind")
	check_true(CommandStack.redo(), "redo")
	check_eq(_town_content(), full, "redo is exact")
	_leave_town()


func test_property_saves_and_loads_in_any_order() -> void:
	_town()
	var members := _build_property()
	var state := _registry.save_state()
	check_false((state["instances"][0] as Dictionary).has("primary_id"), "a house saves as it always did")
	check_eq(state["instances"][1]["primary_id"], String(members[0].id), "a garage names its house")
	var swapped := state.duplicate(true)
	(swapped["instances"] as Array).reverse()
	var sections := {&"parcels": _parcels.save_state(), &"buildings": swapped}
	check_eq(_registry.district_load_problem(sections), "", "a garage ahead of its house is fine")
	_registry.load_state(swapped)
	check_eq(_registry.get_count(), 2, "both came back")
	check_eq(_registry.save_state(), swapped, "in the saved order")
	var orphan := swapped.duplicate(true)
	(orphan["instances"] as Array).remove_at(1)
	sections[&"buildings"] = orphan
	check_true(_registry.district_load_problem(sections) != "", "a garage without its house is damage")
	var twins := swapped.duplicate(true)
	(twins["instances"][0] as Dictionary).erase("primary_id")
	sections[&"buildings"] = twins
	check_true(_registry.district_load_problem(sections) != "", "two houses on one lot too")
	_leave_town()


func test_property_edits_touch_only_what_changed() -> void:
	_town()
	var members := _build_property()
	var before := _town_content()
	var house := members[0]
	var garage := members[1]
	var steps := [house.revision, garage.revision]
	var request := _accept({"parts": [
		{"kind": &"revision", "building_id": house.id, "parcel_id": LOT, "blueprint": house.blueprint, "registry": _registry, "terrain": _ground},
		{"kind": &"revision", "building_id": garage.id, "parcel_id": LOT, "blueprint": _design("Garage", 7, 6), "registry": _registry, "terrain": _ground},
		_new_part(_design("Shed", 3, 3), Vector2(10, -10)),
	]})
	check_true(CommandStack.commit(Property.command(request)), "bigger garage and a shed: %s" % Property.quote(request)["reason"])
	check_eq(_registry.get_property(house.id).size(), 3, "three buildings")
	check_eq(house.revision, steps[0], "the house was not touched")
	check_true(garage.revision > steps[1], "the garage was")
	var after := _town_content()
	CommandStack.undo()
	check_eq(_town_content(), before, "undo is exact")
	CommandStack.redo()
	check_eq(_town_content(), after, "and redo")
	var shed := _registry.get_property(house.id)[2]
	var away := _accept({"parts": [{"remove": true, "building_id": shed.id, "registry": _registry, "terrain": _ground, "parcel_id": LOT}]})
	check_true(CommandStack.commit(Property.command(away)), "the shed goes: %s" % Property.quote(away)["reason"])
	check_eq(_registry.get_property(house.id).size(), 2, "two left")
	CommandStack.undo()
	check_eq(_town_content(), after, "the shed is back")
	var alone := _accept({"parts": [{"remove": true, "building_id": house.id, "registry": _registry, "terrain": _ground, "parcel_id": LOT}]})
	check_false(CommandStack.commit(Property.command(alone)), "a house can't leave its garage behind")
	check_eq(_town_content(), after, "and nothing changed")
	_leave_town()


func test_bad_properties_are_refused_whole() -> void:
	_town()
	var empty := _town_content()
	var ids := Ids.snapshot()
	for row: Array in [
		[Vector2(-5, 0), "overlaps the main building"], [Vector2(19, 5), "outside the lot"],
	]:
		var request := _accept({"parts": [
			_new_part(_design("House", 10, 8, 2), Vector2(-8, 0)), _new_part(_design("Garage", 6, 6), row[0]),
		]})
		var quote := Property.quote(request)
		check_false(bool(quote["ok"]), "refused at %s" % row[0])
		check_true(str(quote["reason"]).contains(row[1]) and str(quote["reason"]).contains("garage"), "says why: %s" % quote["reason"])
		check_false(CommandStack.commit(Property.command(request)), "and Apply agrees")
		check_eq(_town_content(), empty, "nothing changed")
		check_eq(Ids.snapshot(), ids, "no id used up")
	var members := _build_property()
	var full := _town_content()
	var second := _accept(_new_part(_design("House", 6, 6), Vector2(-5, 14)))
	check_false(bool(Property.quote(second)["ok"]), "a second house needs its own lot")
	var stray := {"kind": &"relocate", "building_id": members[1].id, "registry": _registry, "terrain": _ground,
		"parcel_id": OTHER_LOT, "transform": Transform3D(Basis.IDENTITY, Vector3(60, 0, 0))}
	var quote := Property.quote(stray)
	check_true(str(quote["reason"]).contains("stays on its own lot"), "a garage can't move out: %s" % quote["reason"])
	check_false(CommandStack.commit(Property.command(stray)), "refused")
	var onto := stray.duplicate()
	onto["parcel_id"] = LOT
	onto["transform"] = members[0].transform
	check_false(CommandStack.commit(Property.command(onto)), "nor onto its house")
	check_eq(_town_content(), full, "nothing changed")
	_leave_town()


func test_moving_a_house_takes_its_garage_along() -> void:
	_town()
	var members := _build_property()
	var before := _town_content()
	var gap := members[0].transform.affine_inverse() * members[1].transform
	var ids := [members[0].id, members[1].id]
	for lot: StringName in [OTHER_LOT, LOT]:
		var to := Transform3D(Basis(Vector3.UP, PI), Vector3(68, 0, 0) if lot == OTHER_LOT else Vector3(8, 0, 0))
		var request := _accept({"kind": &"relocate", "building_id": ids[0], "registry": _registry,
			"terrain": _ground, "parcel_id": lot, "transform": to})
		var quote := Property.quote(request)
		check_eq((quote["parts"] as Array).size(), 2, "the preview shows both")
		var named := request.duplicate()
		named["blueprint"] = members[0].blueprint
		var drawn: Array = Property.quote(named)["parts"]
		check_eq([drawn[0]["footprint"], drawn[1]["footprint"]], [quote["parts"][0]["footprint"], quote["parts"][1]["footprint"]],
			"naming the house's design leaves the garage its own")
		check_true(CommandStack.commit(Property.command(request)), "moved: %s" % quote["reason"])
		check_eq(_registry.get_count(), 2, "nothing replaced")
		check_eq(_parcels.get_parcel(lot).get_building_ids(), ids as Array[StringName], "same ids, house first")
		check_eq([members[0].parcel_id, members[1].parcel_id], [lot, lot], "both know their lot")
		var now := members[0].transform.affine_inverse() * members[1].transform
		check_true(Vector2(now.origin.x, now.origin.z).distance_to(Vector2(gap.origin.x, gap.origin.z)) < 0.001, "same distance")
		var after := _town_content()
		check_true(CommandStack.undo(), "one undo")
		check_eq(_town_content(), before, "both are back where they were")
		check_true(CommandStack.redo(), "redo")
		check_eq(_town_content(), after, "redo is exact")
		CommandStack.undo()
	_leave_town()


func test_copying_a_property_makes_a_new_one() -> void:
	_town()
	var members := _build_property()
	var asked := _new_part(members[0].blueprint, Vector2(52, 0), OTHER_LOT)
	var request := _accept(Property.copy_request(asked, members[0]))
	check_true(CommandStack.commit(Property.command(request)), "copied: %s" % Property.quote(request)["reason"])
	check_eq(_registry.get_count(), 4, "two more buildings")
	var ids := _parcels.get_parcel(OTHER_LOT).get_building_ids()
	var copy := _registry.get_property(ids[0])
	check_eq(copy.size(), 2, "a house and a garage")
	check_eq(copy[1].primary_id, copy[0].id, "the copy belongs to the copy")
	check_false(ids.has(members[0].id) or ids.has(members[1].id), "new ids")
	_leave_town()


func test_demolition_takes_the_whole_property() -> void:
	_town()
	var members := _build_property()
	var before := _town_content()
	_heard.clear()
	check_true(CommandStack.commit(Property.demolish(_registry, members[0])), "the house goes")
	check_eq(_registry.get_count(), 0, "with its garage")
	check_eq(_heard, ["removed %s" % members[1].id, "removed %s" % members[0].id] as Array[String], "both announced")
	check_eq(_parcels.get_parcel(LOT).get_building_ids().size(), 0, "the lot is free")
	check_true(CommandStack.undo(), "one undo")
	check_eq(_town_content(), before, "everything is back, house first")
	check_true(CommandStack.redo(), "redo")
	check_eq(_registry.get_count(), 0, "gone again")
	CommandStack.undo()
	check_true(CommandStack.commit(Property.demolish(_registry, members[1])), "the garage goes")
	check_eq(_registry.get_count(), 1, "alone")
	check_true(CommandStack.undo(), "undo")
	check_eq(_town_content(), before, "the house was never touched")
	_leave_town()


## Reported by BM3.5: the second redo was refused.
func test_two_edits_undo_and_redo_twice() -> void:
	_town()
	check_true(CommandStack.commit(Property.command(_accept(_new_part(_design("House", 10, 8, 2), Vector2(-8, 0))))), "built")
	var first := _town_content()
	var id := _registry.get_all()[0].id
	check_true(CommandStack.commit(Property.command(_accept({"kind": &"revision", "building_id": id, "parcel_id": LOT,
		"blueprint": _design("House", 12, 8, 2), "registry": _registry, "terrain": _ground}))), "changed")
	var second := _town_content()
	for turn in 2:
		check_true(CommandStack.undo() and CommandStack.undo(), "two undos")
		check_true(CommandStack.redo(), "first redo")
		check_eq(_town_content(), first, "exact")
		check_true(CommandStack.redo(), "second redo")
		check_eq(_town_content(), second, "exact")
	_leave_town()


## A setback along the back wall gets shallower from its free edge (BM3.3).
func test_a_cut_on_a_far_wall_stays_on_it() -> void:
	var session := _session(8.0, 6.0, 2)
	check_true(session.carve(Rect2(0, 4, 8, 2), 1, 1), "a setback along the back")
	check_true(session.request_action(&"set_cut", {"d": 1.5}), "shallower")
	check_eq([session.cut_box()["z"], session.cut_box()["d"]], [4.5, 1.5], "still on the back wall")
	check_true(session.request_action(&"set_area", {"d": 3.0}), "deeper")
	check_eq([session.cut_box()["z"], session.cut_box()["d"]], [3.0, 3.0], "still on the back wall")
	check_true(session.request_action(&"set_cut", {"z": 2.0, "d": 4.0}), "a named place wins")
	check_eq(session.cut_box()["z"], 2.0, "as asked")
	var middle := _session(12.0, 12.0, 1)
	check_true(middle.carve(Rect2(4, 4, 4, 4), 0, 1), "a courtyard")
	middle.request_action(&"set_cut", {"w": 3.0})
	check_eq([middle.cut_box()["x"], middle.cut_box()["w"]], [4.0, 3.0], "a free cut keeps its front left corner")


## Half a metre from the edge is the edge: no thin strip of storey stays in front.
func test_a_setback_started_near_the_edge_runs_to_it() -> void:
	var session := _session(10.0, 8.0, 3)
	var hit := {"cell": Vector3i(0, 2, 0), "dir": BlockPlan.DIR_UP, "kind": &"block"}
	var target := BlockBuilder.Handles.cut_area(session, hit, Vector3(0.3, 9, 0.3), Vector3(9.7, 9, 2.5), 0.5)
	check_eq(target["floors"], 1, "over an edge it is a setback")
	check_true(session.carve(target["rect"], target["base"], target["floors"]), "cut")
	var box := session.cut_box()
	check_eq([box["x"], box["z"], box["w"]], [0.0, 0.0, 10.0], "flush with the front and both sides")


## What a district draws, without its node names.
static func _drawn(district: RuntimeBakeDistrict) -> Array:
	var out: Array = []
	for node in district.get_multimesh_nodes():
		var at: Array = []
		for index in node.multimesh.instance_count:
			at.append(node.multimesh.get_instance_transform(index))
		out.append([node.multimesh.mesh.get_aabb(), node.multimesh.mesh.get_surface_count(), at, node.custom_aabb])
	for root in district.get_occluder_roots():
		out.append([root.transform, root.get_child_count()])
	return out


## One edited building costs one design, and the result is what a fresh bake draws.
func test_the_district_bakes_only_what_changed() -> void:
	var cache := RuntimeBakeCache.new()
	var district := RuntimeBakeDistrict.new()
	get_tree_root().add_child(district)
	district.setup(cache, {"collision_enabled": false})
	var rows: Array = []
	for index in 40:
		rows.append({"id": StringName("bld_%d" % index), "blueprint": _design("House", 4.0 + index * 0.25, 5.0),
			"transform": Transform3D(Basis.IDENTITY, Vector3(index * 20.0, 0, 0)), "revision": 0})
	district.set_entries(rows)
	check_eq(cache.stats()["builds"], 40, "forty designs, each baked once")
	var kept := district.get_multimesh_nodes()

	district.set_entries(rows)
	check_eq([cache.stats()["builds"], district.stats()["designs_mounted"]], [40, 0], "nothing changed, nothing done")
	rows[7]["blueprint"] = _design("House", 30.0, 5.0)
	rows[7]["revision"] = 1
	district.set_entries(rows)
	check_eq([cache.stats()["builds"], district.stats()["designs_mounted"]], [41, 1], "one edit, one bake")
	var still := district.get_multimesh_nodes().filter(func(node: MultiMeshInstance3D) -> bool: return node in kept).size()
	check_true(still > 0 and still < kept.size(), "the other nodes stayed")
	district.set_entries(rows.slice(1))
	check_eq([cache.stats()["builds"], district.stats()["designs_mounted"]], [41, 0], "hiding one bakes nothing")
	district.set_entries(rows)
	check_eq([cache.stats()["builds"], district.stats()["designs_mounted"]], [41, 1], "and it comes back from the cache")

	# Random edits, moves, copies and removals against a bake from nothing.
	var random := RandomNumberGenerator.new()
	random.seed = 31
	for step in 40:
		var index := random.randi_range(0, rows.size() - 1)
		match random.randi_range(0, 3):
			0:
				rows[index]["blueprint"] = _design("House", 4.0 + random.randi_range(0, 60) * 0.25, 6.0)
				rows[index]["revision"] = int(rows[index]["revision"]) + 1
			1:
				rows[index]["transform"] = Transform3D(Basis(Vector3.UP, random.randf()), Vector3(step, 0, 40))
			2:
				if rows.size() > 3:
					rows.remove_at(index)
			3:
				var copy: Dictionary = (rows[index] as Dictionary).duplicate()
				copy["transform"] = Transform3D(Basis.IDENTITY, Vector3(step * 10.0, 0, 80))
				rows.append(copy)
		district.set_entries(rows)
	var fresh := RuntimeBakeDistrict.new()
	get_tree_root().add_child(fresh)
	fresh.setup(RuntimeBakeCache.new(), {"collision_enabled": false})
	fresh.set_entries(rows)
	check_eq(_drawn(district), _drawn(fresh), "the same as a bake from nothing")
	for key in ["buildings", "designs", "group_nodes", "batch_nodes", "instances", "triangles", "draw_calls_estimate", "occluder_roots"]:
		check_eq(district.stats()[key], fresh.stats()[key], key)
	check_eq(district.get_child_count(), fresh.get_child_count(), "no nodes left behind")
	district.set_entries(rows.slice(0, 1))
	check_true(cache.size() <= RuntimeBakeCache.DEFAULT_MAX_ENTRIES, "a small district gives the room back")
	district.free()
	fresh.free()


## A shed inside a closed courtyard stands on open ground (BM3.4).
func test_a_shed_fits_inside_a_courtyard() -> void:
	_town()
	for open: bool in [true, false]:
		var session := _session(16.0, 16.0, 1)
		if open:
			check_true(session.carve(Rect2(4, 4, 8, 8), 0, 1), "a courtyard")
		else:
			# The yard is roofed over: a storey below, a whole one above.
			session.set_mass(1, {"floors": 2})
			check_true(session.carve(Rect2(4, 4, 8, 8), 0, 1), "a covered yard")
		var house := session.plan.compile(&"bp_yard")
		var request := {"parts": [_new_part(house, Vector2.ZERO), _new_part(_design("Shed", 3, 3), Vector2.ZERO)]}
		request["parts"][0]["rotation"] = PI * 0.5
		var quote := Property.quote(request)
		var overlaps := (quote["codes"] as Array).has(&"overlaps_own_building")
		check_eq(overlaps, not open, "open yard %s: %s" % [open, quote["reason"]])
		if open:
			check_true(CommandStack.commit(Property.command(_accept(request))), "built: %s" % Property.quote(_accept(request))["reason"])
			CommandStack.undo()
	_leave_town()


# --- detached buildings in the builder --------------------------------------------

var _lane: BuildingRoot = null
var _host: Node3D = null
var _uid := ""


func _open_lane() -> void:
	_ids = Ids.snapshot()
	# Drafts belong to a district: a fresh one starts without any.
	_uid = GameState.district_uid
	GameState.district_uid = "%032x" % Time.get_ticks_usec()
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.reset()
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	var lot := ZoneParcel.new()
	lot.id = LOT
	lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(-20, -20, 40, 40)))
	_parcels.insert_parcel_at(0, lot)
	_host = Node3D.new()
	get_tree_root().add_child(_host)
	_lane = BuildingRoot.new()
	_host.add_child(_lane)


func _close_lane() -> void:
	if _lane.get_builder() != null:
		_lane.get_builder().get_parent().free()
	_lane.free()
	_host.free()
	_parcels.free()
	CommandStack.clear()
	EconomyManager.reset()
	Ids.restore(_ids)
	GameState.district_uid = _uid


## A new house on the lot, in a builder that is open on it.
func _new_on_lot() -> BlockSession:
	var session: BlockSession = _lane.open_builder(null, LOT).session
	session.site_provider = BlockLotSite.for_lot.bind(LOT, _lane.registry)
	session.site = session.site_provider.call(session.blueprint())
	session.set_mass(1, {"w": 9.0, "d": 8.0, "floors": 2})
	return session


func _press(session: BlockSession, verb: String) -> bool:
	return _lane._commit_on_site(session, session.blueprint(), verb) or _lane._commit_on_site(session, session.blueprint(), verb)


func _rows(session: BlockSession) -> Array[Dictionary]:
	return session.get_snapshot()["structures"]


func test_a_garage_is_added_built_changed_and_undone() -> void:
	_open_lane()
	var session := _new_on_lot()
	check_eq(_rows(session).size(), 1, "one building")
	var house := session.plan.to_dict()
	check_true(session.request_action(&"add_accessory", {}), "add a garage")
	var rows := _rows(session)
	check_eq(rows.map(func(r: Dictionary) -> Array: return [r["name"], r["role"], r["active"], r["ok"]]),
		[["New building", &"primary", false, true], ["Garage", &"accessory", true, true]], "listed, and the garage is on screen")
	check_eq(session.main_plan(), house, "the house did not change")
	check_true(session.undo(), "undo")
	check_eq([_rows(session).size(), session.plan.to_dict()], [1, house], "one undo step takes it away")
	session.redo()
	check_eq(_rows(session).size(), 2, "and redo brings it back")
	_check_sound(session, "garage")

	var asked := BlockLotSite.request(session, session.blueprint(), _lane.registry)
	var quote := Property.quote(asked)
	check_true(bool(quote["ok"]), "it found free ground: %s" % quote["reason"])
	var spots := session.structures()
	var funds := EconomyManager.get_balance_cents()
	check_true(_press(session, "Build"), "built")
	check_eq(funds - EconomyManager.get_balance_cents(), int(quote["charge_cents"]), "at the shown price")
	var members := _lane.registry.get_property(_parcels.get_parcel(LOT).get_building_ids()[0])
	check_eq(members.size(), 2, "a house and a garage")
	for index in 2:
		var at: Transform3D = spots[index]["transform"]
		check_true(Vector2(at.origin.x, at.origin.z).distance_to(Vector2(members[index].transform.origin.x, members[index].transform.origin.z)) < 0.01, "stands where it was drawn")

	# Edit from the garage: the house opens, the garage is on screen.
	session = _lane.open_builder(members[1]).session
	check_eq(session.instance_id, members[0].id, "the session is the house's")
	check_eq(session.active_instance(), members[1].id, "the garage is on screen")
	check_false(session.dirty, "nothing changed yet")
	var revision := members[0].revision
	check_true(session.set_mass(session.selected if session.selected != 0 else 1, {"w": 7.0}), "a wider garage")
	check_true(session.dirty and session.build_status(session.blueprint())["ok"], "Apply is on offer")
	check_true(_press(session, "Apply"), "applied")
	check_eq(members[0].revision, revision, "the house was left alone")
	check_almost(members[1].get_aabb().size.x, 7.0, 0.01, "the garage is wider")
	CommandStack.undo()
	check_almost(members[1].get_aabb().size.x, 6.0, 0.01, "undo")

	# Take it away again.
	session = _lane.open_builder(members[0]).session
	var key: int = _rows(session)[1]["key"]
	check_false(session.request_action(&"remove_structure", {"value": 1}), "the main building stays")
	check_true(session.request_action(&"remove_structure", {"value": key}), "the garage goes")
	check_true(session.dirty, "that is a change")
	check_true(_press(session, "Apply"), "applied")
	check_eq(_lane.registry.get_count(), 1, "one building left")
	CommandStack.undo()
	check_eq(_lane.registry.get_property(members[0].id).size(), 2, "and back")
	_close_lane()


func test_switching_buildings_keeps_history_exact() -> void:
	_open_lane()
	var session := _new_on_lot()
	var steps: Array = []
	var note := func() -> void: steps.append([session.lot_parts.active, session.plan.to_dict(), session.lot_parts.keys(), session.site])
	note.call()
	session.request_action(&"add_accessory", {"value": &"shed"})
	note.call()
	session.set_mass(1, {"w": 4.0})
	note.call()
	session.request_action(&"select_structure", {"value": 1})
	session.set_mass(1, {"floors": 3})
	note.call()
	session.request_action(&"add_accessory", {})
	note.call()
	for index in range(steps.size() - 2, -1, -1):
		check_true(session.undo(), "undo")
		if index != 2: # the edit after a switch goes back to the building it was made on
			check_eq([session.lot_parts.active, session.plan.to_dict(), session.lot_parts.keys()], steps[index].slice(0, 3), "step %d" % index)
	check_false(session.undo() and _rows(session).size() > 1, "nothing left over")
	while session.redo():
		pass
	check_eq([session.lot_parts.active, session.plan.to_dict(), session.lot_parts.keys()], steps[-1].slice(0, 3), "all of it again")
	var boxes := session.neighbour_boxes()
	for mass in session.plan.masses:
		for box in boxes:
			check_false(box.intersects(BlockMass.area(mass)), "the new one keeps clear of the others")
	_close_lane()


func test_a_draft_holds_every_building() -> void:
	_open_lane()
	var session := _new_on_lot()
	session.request_action(&"add_accessory", {})
	session.set_mass(1, {"w": 7.0})
	var payload: Dictionary = bytes_to_var(var_to_bytes(session.to_payload()))
	check_eq(payload["plan"], session.main_plan(), "an older build still finds the house")
	var next := BlockSession.new()
	check_true(next.resume(payload), "taken up")
	check_eq(next.lot_parts.keys(), session.lot_parts.keys(), "both buildings")
	check_eq(next.plan.to_dict(), session.plan.to_dict(), "the garage is on screen again")
	check_eq(next.main_plan(), session.main_plan(), "and the house behind it")
	for part in ["plan", "accessories", "active"]:
		check_eq(next.to_payload()[part], session.to_payload()[part], "%s is stored the same again" % part)
	payload.erase("accessories")
	payload.erase("active")
	var old := BlockSession.new()
	check_true(old.resume(payload) and old.lot_parts.is_alone(), "a draft without them opens as before")

	check_true(_press(session, "Build"), "built")
	var members := _lane.registry.get_property(_parcels.get_parcel(LOT).get_building_ids()[0])
	session = _lane.open_builder(members[0]).session
	session.request_action(&"add_accessory", {"value": &"shed"})
	session.request_action(&"remove_structure", {"value": 2})
	payload = bytes_to_var(var_to_bytes(session.to_payload()))
	session.mark_clean()
	_lane.get_builder().close()
	var again := BlockSession.new()
	again.load_blueprint(members[0].blueprint, true)
	again.mode = &"edit"
	again.instance_id = members[0].id
	again.site = BlockLotSite.for_instance(members[0])
	again.open_accessory(members[1].blueprint, members[1].id, BlockLotSite.for_instance(members[1]))
	again.mark_opened(members[0].blueprint)
	check_true(again.resume(payload), "taken up on the standing house")
	check_eq(again.lot_parts.removed(), [members[1].id] as Array[StringName], "the garage is still marked to go")
	check_eq(_rows(again).map(func(r: Dictionary) -> String: return r["name"]), ["New building", "Shed"], "the shed is there")
	check_true(again.undo(), "one undo")
	check_false(again.dirty, "shows the lot as it stands")
	_close_lane()


func test_a_shape_tool_can_start_a_detached_building() -> void:
	_open_lane()
	var session := _new_on_lot()
	var builder := BlockBuilder.new()
	get_tree_root().add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(session)
	session.request_action(&"set_place_as", {"value": &"accessory"})
	var house := session.main_plan()
	check_false(builder._drop({"rect": Rect2(8, 0, 6, 6), "base": 0}, 0.5), "not through the house")
	check_eq(session.lot_parts.keys(), [1] as Array[int], "nothing was added")
	check_true(builder._drop({"rect": Rect2(12, 0, 6, 6), "base": 0}, 0.5), "beside it")
	builder._rebuild()
	check_eq(session.lot_parts.keys(), [1, 2] as Array[int], "a building of its own")
	check_eq(session.main_plan(), house, "the house has no new wing")
	check_eq(builder._beside.keys(), [1], "the house is still drawn")
	builder.camera.look_at_from_position(Vector3(4.5, 30, 4.01), Vector3(4.5, 0, 4), Vector3.UP)
	check_eq(builder._beside_at(builder.camera.unproject_position(Vector3(4.5, 5, 4)) / builder._stretch(), {}), 1, "a click on the house finds it")
	session.request_action(&"select_structure", {"value": 1})
	builder._rebuild()
	check_eq(builder._beside.keys(), [2], "now the garage waits beside")
	builder.close()
	builder.free()
	_close_lane()


func test_a_detached_building_needs_a_lot() -> void:
	var session := _session()
	check_false(session.request_action(&"add_accessory", {}), "no lot, no garage")
	check_true(str(session.get_snapshot()["can"][&"add_accessory"]) != "", "the button knows why")
