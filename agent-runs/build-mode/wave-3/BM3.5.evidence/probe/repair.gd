extends "builder.gd"
## Gate rerun after repair round 1. repair.gd drags | twins | resize | resize_reload | speed
## drags  = every kind of drag on every kind of part: what moves is worked out beforehand
## twins  = twins, copies and group moves on every side and at every corner
## resize = walls, corners and storeys with neighbours in the way, built, saved, reloaded

const SAVED := &"bm35-repair"
var tally := {"right": 0, "wrong": 0, "refused": 0, "still": 0}
var told := {}


func run() -> void:
	if arg(1) == "resize_reload":
		await _resize_reload()
		return
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await add_community(Rect2(-150, 20, 300, 160), Vector2(40, 46))
	match arg(1):
		"drags": await _drags()
		"twins": await _twins()
		"resize": await _resize()
		"speed": await _drag_speed()


func begin(family: StringName, lot: StringName = &"") -> void:
	await _open(lot if lot != &"" else _good_lot(), family)
	hud = BlockBuilderHud.find_registered()
	if not session.message_posted.is_connected(_hear):
		session.message_posted.connect(_hear)
		session.gesture_changed.connect(_follow)


func _hear(text: String) -> void:
	said = text


func _follow(gesture: Dictionary) -> void:
	if bool(gesture.get("held", false)):
		told = gesture


func areas() -> Dictionary:
	var out := {}
	for mass in session.plan.masses:
		out[int(mass["id"])] = BlockMass.area(mass)
	return out


func miss(what: String, why: String) -> void:
	tally["wrong"] += 1
	print("INFO WRONG %s: %s" % [what, why])


# --- drags ------------------------------------------------------------------------


## A pixel where a press takes the body of part `id` (and cut `cut`), not a dot.
func grip_on(id: int, cut: int = 0) -> Vector2:
	var mass := session.plan.masses[session.plan.mass_index(id)]
	var box := BlockMass.area(mass)
	var low := session.plan.level_base(int(mass["base"]))
	var high := session.plan.level_base(int(mass["base"]) + int(mass["floors"]))
	for y: float in [0.5, 0.3, 0.7, 0.9]:
		for t: float in [0.5, 0.25, 0.75, 0.1, 0.9]:
			for at: Vector3 in [Vector3(lerpf(box.position.x, box.end.x, t), lerpf(low, high, y), box.position.y),
					Vector3(lerpf(box.position.x, box.end.x, t), lerpf(low, high, y), box.end.y),
					Vector3(box.position.x, lerpf(low, high, y), lerpf(box.position.y, box.end.y, t)),
					Vector3(box.end.x, lerpf(low, high, y), lerpf(box.position.y, box.end.y, t))]:
				var pixel := _px(at) - builder.global_position
				var hit := builder._pick_at(pixel)
				if builder._mass_id(hit) == id and builder._handle_at(pixel, hit).is_empty() and builder._cut_under(hit) == cut \
						and get_tree().root.gui_get_hovered_control() == builder.get_viewport().gui_get_hovered_control():
					return pixel + builder.global_position
	return Vector2.INF


## `far` metres over the ground, seen from the same pixel.
func over_ground(from: Vector2, far: Vector2) -> Vector2:
	var a: Variant = builder._pick_ground(from - builder.global_position, 0.0)
	var b := builder.camera.unproject_position(Vector3(a.x + far.x, 0, a.z + far.y)) / builder._stretch() + builder.global_position
	return b


func one_drag(what: String, target: int, before_ids: Array[int], shift: bool, ctrl: bool, far: Vector2) -> void:
	session.select_mass(0)
	for i in before_ids.size():
		session.select_mass(before_ids[i], i > 0)
	await frames(2)
	var from := grip_on(target)
	if from == Vector2.INF:
		tally["still"] += 1
		return
	var chosen := session.selection()
	var group: Array[int] = BlockSession.Edits.with_groups(session.plan, [target] as Array[int])
	var moving: Array[int] = chosen if target in chosen else group
	var was := areas()
	var text := plan_text()
	session._undo.clear() # it keeps 120 steps
	var n := _steps()
	told = {}
	said = ""
	var to := from + (over_ground(from, far) - over_ground(from, Vector2.ZERO))
	await held(from, to, shift, ctrl)
	var now := areas()
	if builder._preview != null or not builder._drag.is_empty():
		miss(what, "a preview or a drag is left over")
	if plan_text() == text:
		if _steps() != n:
			miss(what, "nothing changed but %d steps were added" % (_steps() - n))
		elif told.is_empty():
			tally["still"] += 1 # Shorter than a drag: it was a click.
		elif bool(told.get("ok", true)) and (told["offset"] as Vector2).length() > 0.01:
			miss(what, "nothing changed though the readout said %s" % told["offset"])
		else:
			tally["refused"] += 1
		if from.distance_to(to) <= 7.0 and shift:
			return
		return
	if told.is_empty() or (not shift and from.distance_to(to) <= 7.0):
		# A click changes what was clicked, or nothing; no part may have moved.
		for id: int in was:
			if now.get(id) != was[id]:
				miss(what, "a click moved part %d" % id)
		tally["still"] += 1
		await key(KEY_Z, true)
		return
	var gone := []
	var problem := ""
	for id: int in was:
		if not now.has(id):
			problem = "part %d is gone" % id
		elif now[id] != was[id]:
			gone.append(id)
	var by := Vector2.ZERO
	if ctrl:
		var fresh := now.keys().filter(func(id: int) -> bool: return not was.has(id))
		if not gone.is_empty():
			problem = "a copy moved the originals %s" % [gone]
		elif fresh.size() != moving.size():
			problem = "%d copies of %d parts" % [fresh.size(), moving.size()]
		else:
			by = (now[fresh[0]] as Rect2).position - (was[moving[0]] as Rect2).position
	else:
		gone.sort()
		var want := moving.duplicate()
		want.sort()
		if gone != want or now.size() != was.size():
			problem = "parts %s moved, %s expected" % [gone, want]
		else:
			by = (now[gone[0]] as Rect2).position - (was[gone[0]] as Rect2).position
			for id: int in gone:
				if not ((now[id] as Rect2).position - (was[id] as Rect2).position).is_equal_approx(by):
					problem = "the parts moved by different distances"
	if problem.is_empty() and not (told["offset"] as Vector2).is_equal_approx(by):
		problem = "moved %s, the readout said %s" % [by, told["offset"]]
	if problem.is_empty() and _steps() != n + 1:
		problem = "%d steps" % (_steps() - n)
	if problem.is_empty() and not (session.plan.is_connected_plan() and session.blueprint().validate()):
		problem = "the building is not whole"
	var after := plan_text()
	await key(KEY_Z, true)
	if problem.is_empty() and plan_text() != text:
		problem = "undo is not exact"
	await key(KEY_Y, true)
	if problem.is_empty() and plan_text() != after:
		problem = "redo is not exact"
	await key(KEY_Z, true)
	if problem.is_empty():
		tally["right"] += 1
	else:
		miss(what, problem)


## House 1 with a wing on every side, a tower on top, and two of the wings in a group.
func _estate() -> Dictionary:
	session.set_mass(1, {"w": 10.0, "d": 8.0, "floors": 2, "roof": "flat"})
	var box := BlockMass.area(session.plan.masses[0])
	var ids := {"house": 1}
	for row: Array in [["right", Rect2(box.end.x, box.position.y + 2, 4, 4)], ["left", Rect2(box.position.x - 4, box.position.y + 2, 4, 4)],
			["back", Rect2(box.position.x + 3, box.end.y, 4, 4)], ["front", Rect2(box.position.x + 1, box.position.y - 3, 4, 3)]]:
		session.add_mass(&"box", row[1], 0, 0.5)
		ids[row[0]] = int(session.plan.masses[-1]["id"])
	session.add_mass(&"box", Rect2(box.position.x + 5, box.position.y + 3, 4, 4), 2, 0.5)
	ids["tower"] = int(session.plan.masses[-1]["id"])
	session.select_mass(ids["back"])
	session.select_mass(ids["left"], true)
	session.request_action(&"group")
	await _tool(&"select")
	return ids


func _drags() -> void:
	await begin(&"brick")
	var ids := await _estate()
	var names: Array = ids.keys()
	var ways := {"plain": [false, false], "Shift": [true, false], "Ctrl": [false, true], "Shift+Ctrl": [true, true]}
	var count := 0
	for view: float in [0.6, 0.6 + PI]:
		await _look(view, 0.55, 46.0)
		if view < 1.0:
			await shot("r1_estate")
		for target: String in names:
			for how: String in ways:
				for prior: Array in [[], [target], ["house" if target != "house" else "front"], ["right", "front"], ["tower"]]:
					for far: Vector2 in [Vector2(0.35, 0), Vector2(0.0, 0.6), Vector2(-3.0, 0.0), Vector2(1.5, 5.0)]:
						var first: Array[int] = []
						for each: String in prior:
							first.append(ids[each])
						count += 1
						await one_drag("%s drag of %s by %s with %s selected" % [how, target, far, prior], ids[target], first, ways[how][0], ways[how][1], far)
	print("INFO %d drags: %s" % [count, tally])
	check(tally["wrong"] == 0 and tally["right"] > 200, "every drag moves or copies exactly what it names: %s" % tally)
	await _cut_drags(ids)
	await _garage_drags()
	builder.close()


## Cut-outs: a drag on one moves it inside its part and nothing else.
func _cut_drags(ids: Dictionary) -> void:
	var wrong: int = tally["wrong"]
	await _look(0.6, 0.55, 40.0)
	var box: Rect2 = areas()[ids["right"]]
	session.select_mass(ids["right"])
	check(session.carve(Rect2(box.position.x + 1.0, box.position.y - 0.0, 1.5, 1.0), 0, 1), "a recess in the right wing: %s" % said)
	var cut := session.selected_cut
	var good := 0
	for shift: bool in [false, true]:
		for ctrl: bool in [false, true]:
			for prior: String in ["cut", "wing", "house"]:
				for far: float in [0.35, 1.2]:
					match prior:
						"cut": session.select_cut(cut)
						"wing": session.select_mass(ids["right"])
						"house": session.select_mass(ids["house"])
					await frames(3)
					var from := grip_on(ids["right"], cut)
					if from == Vector2.INF:
						continue
					var text := plan_text()
					var was := areas()
					var held_cut := session.selected_cut
					await held(from, from + (over_ground(from, Vector2(far, 0)) - over_ground(from, Vector2.ZERO)), shift, ctrl)
					var tag := "drag on the recess, %s first, Shift %s, Ctrl %s, %.2f m" % [prior, shift, ctrl, far]
					if plan_text() != text:
						var others := was.keys().filter(func(id: int) -> bool: return id != ids["right"] and areas().get(id) != was[id])
						if not others.is_empty():
							miss(tag, "moved parts %s" % [others])
						elif held_cut == cut and not shift and areas()[ids["right"]] != was[ids["right"]]:
							miss(tag, "the wing moved, not its cut-out")
						else:
							good += 1
						await key(KEY_Z, true)
						if plan_text() != text:
							miss(tag, "undo is not exact")
	check(tally["wrong"] == wrong and good > 6, "drags on a cut-out: %d changed only what they should" % good)


## A garage beside the house: pressing it selects it and never moves the house.
func _garage_drags() -> void:
	var wrong: int = tally["wrong"]
	await key(KEY_Z, true)
	check(session.request_action(&"add_accessory", {"value": &"garage"}), "a garage: %s" % said)
	await _look(0.6, 0.8, 60.0)
	var tried := 0
	for shift: bool in [false, true]:
		for ctrl: bool in [false, true]:
			for far: float in [0.4, 3.0]:
				for start: int in [1, 2]:
					session.select_structure(start)
					await frames(4)
					var other := 3 - start
					var house_text: String = var_to_str(session.lot_parts.plans() if session.lot_parts.has_method("plans") else session.structures().map(func(row: Dictionary) -> Array: return [row.get("id"), row.get("label"), row.get("cost_cents")]))
					# A pixel on the other building.
					session.select_structure(other)
					await frames(3)
					session.select_mass(0)
					await frames(2)
					var from := grip_on(int(session.plan.masses[0]["id"]))
					session.select_structure(start)
					await frames(4)
					if from == Vector2.INF:
						continue
					var text := plan_text()
					session._undo.clear() # it keeps 120 steps
					var n := _steps()
					await held(from, from + Vector2(far * 20.0, 8.0), shift, ctrl)
					tried += 1
					var tag := "drag from building %d onto %d, Shift %s, Ctrl %s, %.1f m" % [start, other, shift, ctrl, far]
					session.select_structure(start)
					await frames(3)
					if plan_text() != text:
						miss(tag, "changed the building selected before")
						while _steps() > n:
							await key(KEY_Z, true)
	check(tally["wrong"] == wrong and tried >= 8, "drags onto the other building of the lot: %d, none changed the first" % tried)
	await shot("r2_garage")


# --- twins, copies and groups ---------------------------------------------------------


func _twins() -> void:
	await begin(&"suburban")
	hud.show_tab(&"shape")
	var refused := {}
	var good := 0
	var bad := 0
	var house := Rect2(0, 0, 10, 8)
	# Wings of 3 x 2 m on every wall: flush with either corner, off centre, in the middle, and
	# hanging over the corner.
	for side in 4:
		for slot: float in [-1.0, 0.0, 0.2, 0.5, 1.0, 1.2]:
			var long := house.size.x if side % 2 == 0 else house.size.y
			var size := Vector2(3, 2) if side % 2 == 0 else Vector2(2, 3)
			var at := snappedf((long - 3.0) * clampf(slot, 0.0, 1.0) + (-1.5 if slot < 0.0 else 1.5 if slot > 1.0 else 0.0), 0.5)
			var spot: Vector2 = [Vector2(at, -2), Vector2(10, at), Vector2(at, 8), Vector2(-2, at)][side]
			for action: String in ["twin x", "twin z", "copy 0", "copy 1", "copy 2", "copy 3", "three 1", "three 2"]:
				session.new_building()
				session.request_action(&"set_family", {"value": &"suburban", "scope": &"building"})
				session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 10.0, "d": 8.0, "floors": 2})
				if not session.add_mass(&"box", Rect2(spot, size), 0, 0.5):
					print("INFO no wing on side %d slot %.1f: %s" % [side, slot, said])
					continue
				var wing := int(session.plan.masses[-1]["id"])
				var stood: Rect2 = areas()[wing]
				session.select_mass(wing)
				said = ""
				var before := plan_text()
				session._undo.clear() # it keeps 120 steps
				var n := _steps()
				var kind := action.get_slice(" ", 0)
				var way := action.get_slice(" ", 1)
				var ok: bool = session.request_action(&"mirror", {"axis": way, "copy": true}) if kind == "twin" \
					else session.request_action(&"duplicate_mass", {"count": 3 if kind == "three" else 1, "dir": int(way)})
				var tag := "%s of a wing on side %d at %.1f (%s)" % [action, side, slot, stood]
				var want := Rect2()
				if kind == "twin":
					want = Rect2(Vector2(10.0 - stood.end.x, stood.position.y) if way == "x" else Vector2(stood.position.x, 8.0 - stood.end.y), stood.size)
				if not ok:
					var why := said
					# Only a twin that would stand on itself or a copy that lands in the house may be refused.
					var step := Vector2(BlockPlan.DIRS[int(way)]) * stood.size if kind != "twin" else Vector2.ZERO
					var into := house.merge(stood).encloses(Rect2(stood.position + step, stood.size)) and house.encloses(Rect2(stood.position + step, stood.size))
					var fair := want.intersects(stood) if kind == "twin" else into
					if not fair or why.is_empty():
						# A row leading away from the house is still one building, so it should work too.
						bad += 1
						print("INFO WRONG %s refused: '%s'" % [tag, why])
					refused[why] = int(refused.get(why, 0)) + 1
					continue
				var problem := ""
				var made := areas()
				if kind == "twin" and made[int(session.plan.masses[-1]["id"])] != want:
					problem = "stands at %s, not %s" % [made[int(session.plan.masses[-1]["id"])], want]
				if made.size() != (5 if kind == "three" else 3):
					problem = "%d parts" % made.size()
				if made[1] != house or made[wing] != stood:
					problem = "an original moved"
				if not session.plan.is_connected_plan() or not session.blueprint().validate():
					problem = "not one whole building"
				if _steps() != n + 1 or not session.undo() or plan_text() != before:
					problem = "undo is not exact"
				if problem.is_empty():
					good += 1
				else:
					bad += 1
					print("INFO WRONG %s: %s" % [tag, problem])
	print("INFO refusals: ", refused)
	check(bad == 0 and good > 120, "twins and copies on every side and corner: %d right, %d wrong" % [good, bad])
	await _twin_buttons()
	await _group_moves()
	builder.close()


## The same four sides once by the panel's own buttons.
func _twin_buttons() -> void:
	for side in 4:
		session.new_building()
		session.request_action(&"set_family", {"value": &"suburban", "scope": &"building"})
		session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 10.0, "d": 8.0, "floors": 2})
		session.add_mass(&"box", [Rect2(1, -2, 3, 2), Rect2(10, 1, 2, 3), Rect2(1, 8, 3, 2), Rect2(-2, 1, 2, 3)][side], 0, 0.5)
		await _tool(&"select")
		await frames(4)
		var before := plan_text()
		session._undo.clear() # it keeps 120 steps
		var n := _steps()
		hud.show_tab(&"shape")
		await frames(3)
		hud._shape.twin.button_pressed = true
		if await press(hud._shape.mirror_x if side % 2 == 1 else hud._shape.mirror_z, "twin %d" % side):
			await one_step("twin of the wing on side %d by its button" % side, before, n)
		if side == 1:
			await _look(0.6, 0.8, 40.0)
			await shot("r3_twin")


func _group_moves() -> void:
	var good := 0
	var bad := 0
	var stuck := {}
	var spots := {"front": Rect2(1, -2, 3, 2), "front2": Rect2(6, -2, 3, 2), "right": Rect2(10, 1, 2, 3), "right2": Rect2(10, 5, 2, 3),
		"back": Rect2(1, 8, 3, 2), "left": Rect2(-2, 1, 2, 3)}
	var pairs := [["front", "front2"], ["right", "right2"], ["left", "right"], ["front", "back"], ["front", "right"], ["back", "left"], ["front", "front2", "right"]]
	for pair: Array in pairs:
		for by: Vector2 in [Vector2(0.5, 0), Vector2(-0.5, 0), Vector2(0, 0.5), Vector2(0, -0.5), Vector2(3, 0), Vector2(0, 3), Vector2(-4, 5), Vector2(12, 0), Vector2(0, 14), Vector2(12, 12)]:
			session.new_building()
			session.request_action(&"set_family", {"value": &"suburban", "scope": &"building"})
			session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 10.0, "d": 8.0, "floors": 2})
			for one: String in pair:
				session.add_mass(&"box", spots[one], 0, 0.5)
			var ids: Array[int] = []
			for mass in session.plan.masses.slice(1):
				ids.append(int(mass["id"]))
			for i in ids.size():
				session.select_mass(ids[i], i > 0)
			session.request_action(&"group")
			said = ""
			var was := areas()
			var before := plan_text()
			session._undo.clear() # it keeps 120 steps
			var n := _steps()
			var tag := "group %s by %s" % [pair, by]
			if not session.request_action(&"move_by", {"x": by.x, "z": by.y}):
				if said.is_empty():
					said = "slid back to where it was"
				if plan_text() != before or _steps() != n:
					bad += 1
					print("INFO WRONG %s: refused with '%s', steps %d" % [tag, said, _steps() - n])
				stuck["%s %s" % [pair, by]] = said
				continue
			var now := areas()
			var went: Vector2 = (now[ids[0]] as Rect2).position - (was[ids[0]] as Rect2).position
			var problem := ""
			for id in ids:
				if not ((now[id] as Rect2).position - (was[id] as Rect2).position).is_equal_approx(went):
					problem = "the parts drifted apart"
			if now[1] != was[1]:
				problem = "the house moved"
			if not session.plan.is_connected_plan() or not session.blueprint().validate():
				problem = "not one whole building"
			if session.selection().size() != ids.size():
				problem = "the group is no longer selected"
			if plan_text() != before and (_steps() != n + 1 or not session.undo() or plan_text() != before):
				problem = "undo is not exact"
			if problem.is_empty():
				good += 1
			else:
				bad += 1
				print("INFO WRONG %s: %s" % [tag, problem])
	print("INFO group moves refused: ", stuck)
	check(bad == 0 and good > 40, "group moves: %d right, %d wrong, %d refused with a reason" % [good, bad, stuck.size()])


# --- resize ---------------------------------------------------------------------------


func _resize() -> void:
	var lot := _good_lot()
	var used := {}
	for family: StringName in [&"cottage", &"victorian", &"urban", &"commercial", &"civic"]:
		for site in lots():
			if not used.has(site.id):
				var trial := BlockSession.new()
				trial.lot_id = site.id
				trial.set_mass(1, {"w": 18.0, "d": 16.0})
				trial.site = BlockLotSite.for_lot(trial.blueprint(), site.id, lane.registry)
				if not trial.site.is_empty() and BlockLotSite.status(LiveLotQuote.compute(BlockLotSite.request(trial, trial.blueprint(), lane.registry)))["status"] != &"blocked":
					lot = site.id
					break
		used[lot] = true
		await begin(family, lot)
		var room := _room_for(Vector2(15, 14))
		session.set_mass(1, {"x": room.x, "z": room.y + 3.0, "w": 9.0, "d": 8.0, "floors": 2})
		var box := BlockMass.area(session.plan.masses[0])
		session.add_mass(&"box", Rect2(box.end.x, box.position.y + 1, 4, 5), 0, 0.5)
		session.add_mass(&"box", Rect2(box.position.x + 1, box.position.y - 3, 6, 3), 0, 0.5)
		await _tool(&"select")
		var fine := 0
		var bad := 0
		for id: int in areas().keys():
			for view in 4:
				await _look(view * PI / 2.0 + 0.6, 0.6, 38.0)
				session.select_mass(id)
				await frames(4)
				for one: Dictionary in builder._handles.duplicate(true):
					if one["hidden"] or not one["kind"] in [&"side", &"corner", &"top"]:
						continue
					# Seen from this side only once: skip what the next view shows better.
					if one["kind"] != &"top" and (one["out"] as Vector2).dot(Vector2(sin(view * PI / 2.0 + 0.6), -cos(view * PI / 2.0 + 0.6))) < 0.3:
						continue
					var out: Vector2 = one["out"]
					var by := Vector3(out.x, 0, out.y) if one["kind"] != &"top" else Vector3(0, session.plan.level_height(1), 0)
					var was := areas()
					var floors := int(session.selected_mass()["floors"])
					var text := plan_text()
					session._undo.clear() # it keeps 120 steps
					var n := _steps()
					said = ""
					await _drag(_px(one["at"]), _px(Vector3(one["at"]) + by))
					var tag := "%s part %d %s view %d" % [family, id, one["key"], view]
					if plan_text() == text:
						bad += 1
						print("INFO WRONG %s: nothing changed '%s'" % [tag, said])
						continue
					var now := areas()
					var others := was.keys().filter(func(other: int) -> bool: return other != id and now.get(other) != was[other])
					var grew := (now[id] as Rect2).size - (was[id] as Rect2).size
					var right: bool = (one["kind"] == &"top" and int(session.selected_mass()["floors"]) == floors + 1) \
						or (one["kind"] != &"top" and grew.is_equal_approx(out.abs()))
					var after := plan_text()
					await key(KEY_Z, true)
					var exact := plan_text() == text and _steps() == n
					await key(KEY_Y, true)
					exact = exact and plan_text() == after
					await key(KEY_Z, true)
					if right and exact and others.is_empty():
						fine += 1
					else:
						bad += 1
						print("INFO WRONG %s: grew %s, others %s, exact %s" % [tag, grew, others, exact])
		check(bad == 0 and fine >= 20, "%s: %d resizes of the house and two wings, %d wrong" % [family, fine, bad])
		# Leave one of them changed, build it and keep it.
		session.set_mass(1, {"floors": 3})
		await frames(6)
		await key(KEY_ENTER)
		if builder.is_open():
			await key(KEY_ENTER)
		await frames(10)
		check(not builder.is_open(), "%s is built: %s" % [family, session.site_status.get("text", "")])
		if builder.is_open():
			session.discard_changes()
			builder.close()
	await key(KEY_Z, true)
	await key(KEY_Z, true, true)
	check(SaveService.save_slot(SAVED) == OK and lane.registry.get_count() >= 4, "%d buildings saved" % lane.registry.get_count())
	FileAccess.open(out_dir + "/repair_digest.txt", FileAccess.WRITE).store_string(_all())


## Text that does not depend on the order of keys, which a save may change.
func _canon(value: Variant) -> String:
	if value is Dictionary:
		var rows := PackedStringArray()
		for k: Variant in value:
			rows.append(str(k) + "=" + _canon(value[k]))
		rows.sort()
		return "{%s}" % ",".join(rows)
	if value is Array:
		var items := PackedStringArray()
		for item: Variant in value:
			items.append(_canon(item))
		return "[%s]" % ",".join(items)
	return var_to_str(value)


func _all() -> String:
	var rows := PackedStringArray()
	for one in lane.registry.get_all():
		rows.append("%s|%s|%s|%s" % [one.id, one.parcel_id, one.transform, _canon(one.blueprint.to_dict())])
	rows.append(str(EconomyManager.get_balance_cents()))
	return "\n".join(rows)


func _resize_reload() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", SAVED)
	await start_main()
	await frames(30)
	GameClock.set_speed(0)
	var wanted := FileAccess.get_file_as_string(out_dir + "/repair_digest.txt")
	check(_all() == wanted, "all of them are the same in a new process")
	if _all() != wanted:
		print("INFO wanted\n%s\nINFO got\n%s" % [wanted, _all()])
	for one in lane.registry.get_all():
		EventBus.action_requested.emit(&"edit_shell", one)
		await frames(20)
		builder = lane.get_builder()
		session = builder.session
		check(session.plan.masses.size() == 3 and session.get_snapshot()["at_baseline"], "%s opens with its three parts, unchanged" % one.id)
		builder.close()
		await frames(6)


func _drag_speed() -> void:
	quiet_window()
	for family: StringName in [&"cottage", &"victorian", &"urban"]:
		await begin(family)
		session.set_mass(1, {"w": 9.0, "d": 8.0, "floors": 6})
		await _tool(&"select")
		session.select_mass(1)
		await _look(0.6, 0.45, 34.0)
		await frames(20)
		await time_drag("%s 6 floors" % family, builder, 120)
		await key(KEY_ESCAPE)
		button(Vector2(5, 5), MOUSE_BUTTON_LEFT, false)
		session.discard_changes()
		builder.close()
		await frames(10)
