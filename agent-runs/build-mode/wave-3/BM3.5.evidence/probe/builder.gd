extends "../../BM3.1.evidence/probe/scenario.gd"
## Final gate of Wave 3 in the builder window: builder.gd shapes [UI scale %] | families; SIZE=1920x1080 for another window
## shapes   = copies in a row, mirror, twins, groups, Shift and Ctrl, handles behind the building
## families = wall, corner, roof, overhang and cut-out edits on all ten looks

var hud: BlockBuilderHud
var said := ""


func run() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await add_community(Rect2(-150, 20, 300, 160), Vector2(40, 46))
	if arg(1) == "shapes" and arg(2) != "":
		for settings in get_tree().root.find_children("*", "GameSettings", true, false):
			settings.set_ui_scale(int(arg(2)))
		await frames(10)
		print("INFO window %s, screen area %s, UI scale %s %%" % [get_window().size, get_tree().root.get_visible_rect().size, arg(2)])
	match arg(1):
		"shapes": await _shapes()
		"families": await _families()


# --- helpers ----------------------------------------------------------------------


func plan_text() -> String:
	return var_to_str(session.plan.to_dict())


## The edit made one step, and undo and redo are exact.
func one_step(what: String, before: String, steps: int) -> bool:
	var after := plan_text()
	var ok := after != before and _steps() == steps + 1
	check(ok, "%s: one step (%d to %d)%s" % [what, steps, _steps(), "" if after != before else ", NOTHING CHANGED: %s" % said])
	if not ok:
		return false
	await key(KEY_Z, true)
	var back := plan_text() == before
	await key(KEY_Y, true)
	check(back and plan_text() == after, "%s: undo and redo are exact" % what)
	return true


## A press on a real button of the panel.
func press(b: Button, what: String) -> bool:
	said = ""
	hud.show_tab(&"shape")
	await frames(3)
	var box: ScrollContainer = null
	var up: Node = b.get_parent()
	while up != null and box == null:
		box = up as ScrollContainer
		up = up.get_parent()
	if box != null:
		box.ensure_control_visible(b)
		await frames(3)
	if not b.is_visible_in_tree() or b.disabled:
		check(false, "button %s can be pressed (visible %s, disabled %s: %s)" % [what, b.is_visible_in_tree(), b.disabled, b.tooltip_text])
		return false
	var at := b.get_global_rect().get_center()
	if box != null and not box.get_global_rect().has_point(at):
		check(false, "button %s is inside its panel" % what)
		return false
	await click(at)
	await frames(4)
	return true


func parts() -> int:
	return session.plan.masses.size()


func held(from: Vector2, to: Vector2, shift: bool, ctrl: bool, name: String = "") -> void:
	var send := func(event: InputEventMouse) -> void:
		event.shift_pressed = shift
		event.ctrl_pressed = ctrl
		get_tree().root.push_input(event, true)
	var go := func(at: Vector2, mask: int) -> void:
		var move := InputEventMouseMotion.new()
		move.position = at; move.global_position = at; move.relative = Vector2(3, 0); move.button_mask = mask
		send.call(move)
	var hit := func(at: Vector2, down: bool) -> void:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT; b.pressed = down; b.position = at; b.global_position = at
		b.button_mask = 1 if down else 0
		send.call(b)
	var hold := func(code: Key, down: bool) -> void:
		var k := InputEventKey.new()
		k.keycode = code; k.physical_keycode = code; k.pressed = down
		k.shift_pressed = shift and down; k.ctrl_pressed = ctrl and down
		get_tree().root.push_input(k, true)
	go.call(from, 0)
	await frames(2)
	if shift: hold.call(KEY_SHIFT, true)
	if ctrl: hold.call(KEY_CTRL, true)
	hit.call(from, true)
	await frames(1)
	for i in range(1, 11):
		if from != to:
			go.call(from.lerp(to, i / 10.0), 1)
		await frames(1)
	if name != "":
		await shot(name)
	hit.call(to, false)
	await frames(2)
	if shift: hold.call(KEY_SHIFT, false)
	if ctrl: hold.call(KEY_CTRL, false)
	await frames(4)


func handle(kind: StringName, dir: int = -1) -> Dictionary:
	for one: Dictionary in builder._handles:
		if one["kind"] == kind and (dir < 0 or int(one["dir"]) == dir):
			return one
	return {}


## Real openings, not only the plan's wish.
func has_door() -> bool:
	for wall: WallSegment in session.plan.compile(&"t").floors[0].walls:
		for opening: Dictionary in wall.openings:
			if opening["kind"] == "door" and float(opening["width"]) >= 0.6 and float(opening["height"]) >= 1.7 and is_zero_approx(opening["sill"]):
				return true
	return false


## From the door one can walk straight out to beyond the building, or round a corner of a
## recess, without leaving the storey: a flood over the free ground cells of the plan.
func door_reachable() -> bool:
	var plan := session.plan
	var door := plan.auto_door()
	if door.x == BlockPlan.NO_FACE.x and door == BlockPlan.NO_FACE:
		return false
	var box := plan.bounds().grow(2.0)
	var way := Vector2(BlockPlan.DIRS[door.w])
	var rect := plan.rect_of(door.x, door.z)
	var start := rect.get_center() + way * (rect.size * 0.5 + Vector2.ONE * 0.3)
	var step := 0.25
	var todo: Array[Vector2i] = [Vector2i(((start - box.position) / step).floor())]
	var seen := {todo[0]: true}
	while not todo.is_empty():
		var at: Vector2i = todo.pop_back()
		var spot := box.position + (Vector2(at) + Vector2.ONE * 0.5) * step
		if not box.has_point(spot):
			return true
		var cell := plan.cell_at(spot)
		if plan.has(Vector3i(cell.x, 0, cell.y)):
			continue
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if not seen.has(at + d):
				seen[at + d] = true
				todo.append(at + d)
	return false


# --- shapes -----------------------------------------------------------------------


func _shapes() -> void:
	await _open(_good_lot(), &"brick")
	hud = BlockBuilderHud.find_registered()
	var panel: Object = hud._shape
	session.message_posted.connect(func(text: String) -> void: said = text)
	session.set_mass(1, {"w": 6.0, "d": 6.0, "floors": 2})
	await _tool(&"select")
	session.select_mass(1)
	await _look(0.6, 0.7, 40.0)
	await shot("b0_open")

	# Copies in a row, by the panel's own buttons.
	var before := plan_text()
	var n := _steps()
	panel.copies.committed.emit(2.0, null)
	await frames(2)
	if await press(panel.copy_buttons[0], "Copy " + panel.copy_buttons[0].text):
		await one_step("two copies in a row", before, n)
		check(parts() == 3, "three parts stand in a row: %s" % [session.plan.masses.map(func(m: Dictionary) -> Rect2: return BlockMass.area(m))])
	await _look(0.6, 0.7, 48.0)
	await shot("b1_row")

	# A wing on one side, then mirrored in place and as a twin.
	while _steps() > n:
		await key(KEY_Z, true)
	var house := BlockMass.area(session.plan.masses[0])
	check(session.add_mass(&"box", Rect2(house.end.x, house.position.y + 1.0, 4.0, 3.0), 0, 0.5), "a wing")
	await _tool(&"select")
	await frames(4)
	before = plan_text()
	n = _steps()
	print("INFO house %s, side wing %s" % [house, BlockMass.area(session.plan.masses[-1])])
	panel.twin.button_pressed = true
	if await press(panel.mirror_x, "Mirror left to right"):
		if await one_step("mirrored twin", before, n):
			var areas := session.plan.masses.map(func(m: Dictionary) -> Rect2: return BlockMass.area(m))
			check(parts() == 3 and is_equal_approx(areas[1].size.x, areas[2].size.x) and is_equal_approx(areas[2].end.x, house.position.x), "the twin stands on the other side: %s" % [areas])
	await _look(0.6, 0.7, 48.0)
	await shot("b2_twin")
	if parts() == 2:
		# A side wing found no room for its twin (see the report); go on with a front wing.
		print("INFO the twin of a side wing: ", said)
		session.request_action(&"set_area", {"x": house.position.x, "z": house.position.y - 3.0, "w": 2.0, "d": 3.0})
		before = plan_text()
		n = _steps()
		if await press(panel.mirror_x, "Mirror left to right"):
			await one_step("mirrored twin of a front wing", before, n)
		await _look(0.6, 0.7, 48.0)
		await shot("b2_twin_front")
	before = plan_text()
	n = _steps()
	panel.twin.button_pressed = false
	if await press(panel.mirror_z, "Mirror front to back"):
		if plan_text() == before:
			print("INFO flip front to back changed nothing: ", said)
		else:
			await one_step("flipped in place", before, n)

	# Shift-click a second part, group, drag the group by one of them, copy it with Ctrl.
	var kept := session.selected
	await _look(0.0, 0.9, 48.0)
	var first := BlockMass.area(session.plan.masses[1])
	var second := BlockMass.area(session.plan.masses[2])
	var top := session.plan.level_base(int(session.plan.masses[1]["floors"]))
	session.select_mass(0)
	await click(_px(Vector3(first.get_center().x, 1.4, first.position.y)))
	var a := session.selection().duplicate()
	await held(_px(Vector3(second.get_center().x, 1.4, second.position.y)), _px(Vector3(second.get_center().x, 1.4, second.position.y)), true, false)
	check(a.size() == 1 and session.selection().size() == 2, "Shift-click adds the second part: %s then %s" % [a, session.selection()])
	before = plan_text()
	n = _steps()
	if session.selection().size() == 2 and await press(panel.group, "Group"):
		await one_step("group", before, n)
	session.select_mass(int(session.plan.masses[1]["id"]))
	check(session.selection().size() == 2, "one click takes the whole group")
	await frames(4)
	await shot("b3_group")
	before = plan_text()
	n = _steps()
	var move := handle(&"move")
	await held(_px(move["at"]), _px(Vector3(move["at"]) + Vector3(1, 0, 0)), false, false, "b4_group_drag")
	if await one_step("group drag", before, n):
		var shift := BlockMass.area(session.plan.masses[1]).position - first.position
		check(shift.is_equal_approx(BlockMass.area(session.plan.masses[2]).position - second.position), "both parts moved by %s" % shift)
	before = plan_text()
	n = _steps()
	move = handle(&"move")
	await held(_px(move["at"]), _px(Vector3(move["at"]) + Vector3(0, 0, 9)), false, true, "b5_ctrl_copy")
	if await one_step("Ctrl drag copies the group", before, n):
		check(parts() == 5, "two parts more, %d in all" % parts())
	before = plan_text()
	n = _steps()
	if panel.group.is_visible_in_tree() and await press(panel.group, "Ungroup"):
		await one_step("ungroup", before, n)
	# Shift frees the grid.
	session.select_mass(1)
	await _look(0.6, 0.7, 44.0)
	# First a Shift drag that starts on another part: it moves that part, and says how far.
	await _look(0.0, 0.5, 40.0)
	var places := func() -> Array: return session.plan.masses.map(func(m: Dictionary) -> Vector2: return BlockMass.area(m).position)
	print("INFO parts ", session.plan.masses.map(func(m: Dictionary) -> String: return "%s %s" % [m["id"], BlockMass.area(m)]))
	var were: Array = places.call()
	var wing := session.plan.masses[1]
	var grip := Vector3(BlockMass.area(wing).get_center().x, 1.4, BlockMass.area(wing).position.y)
	var told := {}
	var listen := func(gesture: Dictionary) -> void:
		if gesture.get("kind", &"") == &"move":
			told.merge(gesture, true)
			print("INFO gesture %s offset %s size %s ids %s from %s selected %s %s" % [gesture["ok"], gesture["offset"], gesture["size"], builder._drag.get("ids"), builder._drag.get("from_box", {}).get("rect"), session.selection(), gesture["reason"]])
	session.gesture_changed.connect(listen)
	print("INFO selected before: %s; under the pointer part %d" % [session.selection(), builder._mass_id(builder._pick_at(_px(grip) - builder.global_position))])
	before = plan_text()
	await held(_px(grip), _px(grip + Vector3(1.0, 0, 0)), true, false)
	session.gesture_changed.disconnect(listen)
	var went := Vector2.ZERO
	for i in were.size():
		if places.call()[i] != were[i]:
			went = places.call()[i] - were[i]
			print("INFO part %d moved %s, selected %d" % [i, went, session.selected])
	check(told.get("offset", Vector2.INF) == went, "Shift drag of an unselected part: moved %s, the readout says %s" % [went, told.get("offset")])
	if plan_text() != before:
		await key(KEY_Z, true)
	# A short one: the part under the pointer moves, not the one selected before.
	session.select_mass(1)
	await frames(4)
	were = places.call()
	var far := 0.3
	while far < 0.8:
		await held(_px(grip), _px(grip + Vector3(far, 0, 0)), true, false)
		if places.call() != were:
			break
		session.select_mass(1)
		await frames(4)
		far += 0.05
	print("INFO short Shift drag of %.2f m on part 2 with part 1 selected: parts from %s to %s" % [far, were, places.call()])
	check(places.call()[0] == were[0], "a short Shift drag leaves the part selected before where it was")
	if places.call() != were:
		await key(KEY_Z, true)
	session.select_mass(1)
	await _look(0.6, 0.7, 44.0)
	var side := handle(&"side", 1)
	if side["hidden"]:
		side = handle(&"side", 3)
	before = plan_text()
	n = _steps()
	await held(_px(side["at"]), _px(Vector3(side["at"]) + Vector3(side["out"].x * 1.13, 0, 0)), true, false, "b6_shift")
	if await one_step("Shift resize", before, n):
		var d: float = session.selected_area()["w"]
		check(not is_equal_approx(fposmod(d, BlockMass.STEP), 0.0) or BlockMass.STEP <= BlockSession.FINE_STEP, "Shift goes finer than the %.2f m grid: %.3f m wide" % [BlockMass.STEP, d])
	# Esc and a lost focus during a held drag give everything back.
	for how: String in ["Esc", "focus loss"]:
		before = plan_text()
		n = _steps()
		side = handle(&"side", int(side["dir"]))
		var from := _px(side["at"])
		move_to(from)
		await frames(2)
		button(from, MOUSE_BUTTON_LEFT, true)
		for i in 6:
			move_to(from + Vector2(-6, 6) * i, 1, Vector2(-6, 6))
			await frames(1)
		var trial := builder._preview != null
		if how == "Esc":
			await key(KEY_ESCAPE)
		else:
			get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
			await frames(2)
			get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
		move_to(from + Vector2(-60, 60), 0, Vector2(4, 4))
		button(from + Vector2(-60, 60), MOUSE_BUTTON_LEFT, false)
		await frames(4)
		check(trial and builder.is_open() and builder._preview == null, "%s ends the held drag" % how)
		check(plan_text() == before and _steps() == n, "%s gives everything back" % how)
	await _hidden()
	builder.close()


## Handles behind the building, from four sides and three heights: a click on a wall in
## front must never take the handle behind it, and a visible handle must be takeable.
func _hidden() -> void:
	while parts() > 1:
		session.select_mass(int(session.plan.masses[-1]["id"]))
		if not session.request_action(&"remove_mass"):
			break
	session.set_mass(1, {"w": 10.0, "d": 8.0, "floors": 3})
	session.select_mass(1)
	var stolen := PackedStringArray()
	var lost := PackedStringArray()
	var hidden := 0
	var seen := 0
	for turn in 8:
		for pitch: float in [0.15, 0.5, 1.1]:
			for far: float in [26.0, 60.0]:
				await _look(turn * TAU / 8.0 + 0.2, pitch, far)
				for one: Dictionary in builder._handles:
					var at := _px(one["at"]) - builder.global_position
					var hit := builder._pick_at(at)
					var got := builder._handle_at(at, hit)
					var tag := "%s turn %d pitch %.2f far %.0f" % [one["key"], turn, pitch, far]
					if one["hidden"]:
						hidden += 1
						if hit.get("kind", &"none") == &"block" and got.get("hidden", false):
							stolen.append(tag)
					else:
						seen += 1
						if got.is_empty() or got["hidden"]:
							lost.append(tag)
	check(hidden > 50 and stolen.is_empty(), "%d hidden handles, none taken through a wall %s" % [hidden, stolen.slice(0, 4)])
	check(seen > 50 and lost.is_empty(), "%d handles in view, all can be taken %s" % [seen, lost.slice(0, 4)])
	# And by hand: drag on the wall right over a hidden handle.
	await _look(0.2, 0.3, 30.0)
	var back := handle(&"side", 2)
	if back.is_empty():
		back = handle(&"side", 0)
	for one: Dictionary in builder._handles:
		if one["hidden"] and one["kind"] == &"side":
			back = one
	await shot("b7_hidden")
	var was := BlockMass.area(session.plan.masses[0])
	await _drag(_px(back["at"]), _px(back["at"]) + Vector2(70, 0))
	var now := BlockMass.area(session.plan.masses[0])
	check(back["hidden"] and now.size.is_equal_approx(was.size), "a drag on the wall over the hidden %s does not resize: %s to %s" % [back["key"], was, now])


# --- all ten looks ------------------------------------------------------------------


func _families() -> void:
	var lot := _good_lot()
	var ids: Array[StringName] = BlockSession.Styles.ids()
	if arg(2) != "":
		ids = [StringName(arg(2))]
	var bad := 0
	for family in ids:
		await _open(lot, family)
		session.set_mass(1, {"w": 10.0, "d": 8.0, "floors": 2})
		session.select_mass(1)
		await _look(0.6, 0.6, 34.0)
		# One bay set by hand and one locked, both upstairs in front.
		var bays: Array[Vector3i] = []
		for cell: Vector3i in session.plan.cells:
			if cell.y == 1 and session.plan.shows_wall(cell, 1):
				bays.append(cell)
		bays.sort()
		session.select_surface(bays[0], 1)
		session.request_action(&"choose", {"field": "detail", "value": &"round", "scope": &"surface"})
		session.select_surface(bays[-1], 1)
		session.request_action(&"choose", {"field": "detail", "value": &"arch", "scope": &"surface", "state": "locked"})
		session.request_action(&"choose", {"field": "wall", "value": &"brick", "scope": &"part", "state": "locked"})
		var rows := session.plan.overrides.duplicate(true)
		check(rows.size() >= 3, "%s: hand-set and locked choices are there (%d)" % [family, rows.size()])
		var fine := PackedStringArray()
		var steps := [
			["wall", func() -> void: await _pull(&"side", 1, Vector3(1.5, 0, 0))],
			["corner", func() -> void: await _pull(&"corner", -1, Vector3(-1, 0, -1))],
			["storey", func() -> void: await _pull(&"top", -1, Vector3(0, session.plan.level_height(1), 0))],
			["roof", func() -> void:
				if not handle(&"pitch").is_empty():
					await _pull(&"pitch", -1, Vector3(0, 1.0, 0))
				else:
					session.request_action(&"set_mass", {"key": "roof", "value": "gable"})],
			["overhang", func() -> void:
				print("INFO %s eave %s, overhang %.2f, roof %s, handles %s" % [family, handle(&"eave").get("at"), session.overhang_of(session.selected_mass()),
					session.plan.look_of(session.selected_mass())["roof"], builder._handles.size()])
				if not handle(&"eave").is_empty():
					await _pull(&"eave", -1, _out_of(&"eave") * 0.7)],
			["cut over the door", func() -> void: await _cut_door()],
			["setback", func() -> void:
				var r := BlockMass.area(session.plan.masses[0])
				session.carve(Rect2(r.position, Vector2(r.size.x, 2.0)), int(session.plan.masses[0]["floors"]) - 1, 1)],
		]
		for one: Array in steps:
			session.select_mass(1)
			await frames(3)
			var before := plan_text()
			# The builder keeps 120 steps, over all designs of this session.
			var n := mini(_steps(), 119)
			await (one[1] as Callable).call()
			await frames(2)
			if plan_text() == before:
				print("INFO %s %s changed nothing: %s" % [family, one[0], hud_text()])
				if one[0] != "overhang":
					bad += 1
				continue
			var after := plan_text()
			await key(KEY_Z, true)
			var exact := plan_text() == before and _steps() == n
			if not exact:
				print("INFO   after undo: plan back %s, steps %d want %d; typing %s, play state %s, gesture %s, focus %s" % [plan_text() == before, _steps(), n,
					builder._typing(), GameState.play_state, builder.has_held_gesture(), get_viewport().gui_get_focus_owner()])
			await key(KEY_Y, true)
			exact = exact and plan_text() == after and _steps() == n + 1
			var kept := rows.all(func(row: Dictionary) -> bool: return row in session.plan.overrides)
			var door := has_door() and door_reachable()
			var valid := session.blueprint().validate()
			if exact and kept and door and valid:
				fine.append(one[0])
			else:
				bad += 1
				print("INFO %s %s: exact %s kept %s door %s reachable %s valid %s" % [family, one[0], exact, kept, has_door(), door_reachable(), valid])
				if not kept:
					print("INFO   rows before %s\nINFO   rows after %s" % [rows, session.plan.overrides])
		check(fine.size() >= 6, "%s: %s fine" % [family, ", ".join(fine)])
		session.select_mass(0)
		await _look(0.5, 0.45, 34.0)
		await shot("f_%s" % family)
		session.discard_changes()
		builder.close()
		await frames(8)
	check(bad == 0, "all ten looks: %d bad edits" % bad)


func hud_text() -> String:
	hud = BlockBuilderHud.find_registered()
	return said


## Take away the wall with the door; another one must appear.
func _cut_door() -> void:
	var door := session.plan.auto_door()
	var rect := session.plan.rect_of(door.x, door.z)
	var way := Vector2(BlockPlan.DIRS[door.w])
	var c := rect.get_center() + way * rect.size * 0.5
	session.carve(Rect2(c - Vector2(1.5, 1.5), Vector2(3, 3)), 0, 1)
