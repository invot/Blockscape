extends "gate.gd"
## saves.gd read5 | user | damage <seed> | fences <seed> | relocate

func run() -> void:
	match arg(1):
		"read5": await read5()
		"user": await user()
		"damage": await damage()
		"relocate": await relocate()
		"fences": await spoiled_fences()
	print("RESULT saves %s, faults %d" % [arg(1), faults])


func again() -> void:
	await frames(60)
	parts()
	network = RoadService.get_network()
	bind()
	await calm()


func link_count() -> int:
	var n := 0
	for home in lane.registry.get_all():
		n += homes_links.get_links(home.id).filter(func(r: Dictionary) -> bool: return str(r["state"]) != "offer").size()
	return n


func read5() -> void:
	await setup(Rect2())
	var old: Dictionary = str_to_var(FileAccess.get_file_as_string("user://wave5.txt"))
	for round in 2:
		check(SaveService.load_slot(&"wave5") == OK, "a Wave 5 save loads, round %d" % round)
		await again()
		var now := world()
		check(now["funds"] == old["funds"], "funds %d %d" % [old["funds"], now["funds"]])
		check(_canon(now["graph"]) == old["graph"], "graph as it was")
		check(now["curbs"] == old["curbs"], "curbs as they were")
		var worst := 0.0
		for i in old["walk"].size():
			worst = maxf(worst, absf(old["walk"][i] - now["walk"][i]))
		check(worst < 0.002, "ground as it was, worst %.4f" % worst)
		check(fences.get_fences().is_empty() and link_count() == 0, "no fences, no links that nobody asked for")
	var offers := 0
	for home in lane.registry.get_all():
		offers += homes_links.get_links(home.id).size()
	print("INFO suggestions for old paths ", offers, " houses ", lane.registry.get_all().size())
	# Accept one, undo, redo, and save on.
	CommandStack.clear()
	var before := world()
	for home in lane.registry.get_all():
		var rows: Array = homes_links.get_links(home.id)
		if rows.is_empty():
			continue
		check(homes_links.link_action(home.id, int(rows[0]["id"]), &"accept"), "accept the suggestion")
		var after := world()
		CommandStack.undo()
		await calm()
		compare(before, world(), "undo accept")
		CommandStack.redo()
		await calm()
		compare(after, world(), "redo accept")
		break
	var now := world()
	check(SaveService.save_slot(&"on") == OK and SaveService.load_slot(&"on") == OK, "saved in the new form")
	await again()
	compare(now, world(), "Wave 5 district after a save of today")


func user() -> void:
	await setup(Rect2())
	for slot: Dictionary in SaveService.list_slots():
		var id := StringName(str(slot.get("slot", slot.get("id", slot.get("name", "")))))
		var from := Time.get_ticks_msec()
		var code := SaveService.load_slot(id)
		if code != OK:
			print("INFO copy %s does not load: %s %s" % [id, error_string(code), _last_notice])
			continue
		await again()
		var a := world()
		var links := link_count()
		check(links == 0 and fences.get_fences().is_empty(), "copy %s: nothing new in it" % id)
		check(SaveService.save_slot(&"zz-copy") == OK and SaveService.load_slot(&"zz-copy") == OK, "copy %s saves and loads" % id)
		await again()
		compare(a, world(), "copy %s after a save of today" % id)
		print("INFO copy %s: %d houses, %d roads, %d ms" % [id, lane.registry.get_all().size(), network.get_segments().size(), Time.get_ticks_msec() - from])


## A small linked district, made with commands.
func district() -> Array[BuildingInstance]:
	var homes: Array[BuildingInstance] = []
	var free := lots()
	for i in 4:
		var home := build_on(free[i * 2 + 1], design("House", [[Rect2(0, 0, 12, 8), 0, 2, {"roof": "gable"}]]))
		if home == null:
			continue
		homes.append(home)
		var c := Vector2(home.transform.origin.x, home.transform.origin.z)
		var ring := home.get_footprint_world()
		var foot := ring[0].lerp(ring[1], 0.3)
		var n := (ring[1] - ring[0]).normalized().orthogonal()
		n = n if n.dot(foot - c) > 0 else -n
		var t := n.orthogonal()
		var line := PackedVector2Array([foot + n * 3.5 - t * 4, foot + n * 3.5 + t * 4])
		if fencer.refusal(line).is_empty():
			CommandStack.commit(fences.build_fence(&"picket", 1.0, line))
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * 7, foot + n * 0.05]), "width": 1.4, "curved": false, "surface": &"brick", "edge": &""})
		if plan["ok"]:
			CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan)))
	await calm()
	print("INFO doors %d fences %d" % [link_count(), fences.get_fences().size()])
	return homes


const RUBBISH := [null, 7, -1, 0, 1e9, NAN, INF, "x", "", {}, [], [1, "a", null], {"id": 1}, true, Vector2.INF]


func spoil(value: Variant, dice2: RandomNumberGenerator) -> Variant:
	if value is Dictionary and not value.is_empty() and dice2.randf() < 0.85:
		var out: Dictionary = value.duplicate(true)
		var k: Variant = out.keys()[dice2.randi() % out.size()]
		if dice2.randf() < 0.25:
			out.erase(k)
		else:
			out[k] = spoil(out[k], dice2)
		return out
	if value is Array and not value.is_empty() and dice2.randf() < 0.85:
		var out: Array = value.duplicate(true)
		var i := dice2.randi() % out.size()
		if dice2.randf() < 0.2:
			out.append(out[i])
		else:
			out[i] = spoil(out[i], dice2)
		return out
	return RUBBISH[dice2.randi() % RUBBISH.size()]


## Every link row in a real save file damaged; the rest of the save must come through.
func damage() -> void:
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	var homes := await district()
	var random := RandomNumberGenerator.new()
	random.seed = int(arg(2, "1"))
	SaveService.save_slot(&"good")
	var good := world()
	var hit := 0
	for round in 25:
		SaveService.load_slot(&"good")
		await again()
		for home in lane.registry.get_all():
			var blocks: Dictionary = home.blueprint.blocks.duplicate(true)
			if blocks.get("links") is Array and random.randf() < 0.7:
				blocks["links"] = spoil(blocks["links"], random)
				home.blueprint.blocks = blocks
				hit += 1
		for id: StringName in fences._records:
			if fences._records[id].has("links") and random.randf() < 0.7:
				var bad: Variant = spoil(fences._records[id]["links"], random)
				fences._records[id]["links"] = bad if bad is Array else [bad]
				hit += 1
		if SaveService.save_slot(&"bad") != OK:
			print("INFO round %d: the damaged state does not save" % round)
			continue
		var code := SaveService.load_slot(&"bad")
		check(code == OK, "round %d loads, %s" % [round, error_string(code)])
		await again()
		var now := world()
		check(lane.registry.get_all().size() == homes.size() and _canon(now["graph"]) == _canon(good["graph"]) and now["funds"] == good["funds"] and fences.get_fences().size() == str_to_var(good["fences"])["fences"].size(), "round %d: houses, paths, money and fences are there" % round)
		# and one can go on working
		for home in lane.registry.get_all():
			for row: Dictionary in homes_links.get_links(home.id):
				var verbs := LinkRules.verbs_for(row)
				if not verbs.is_empty():
					var had := CommandStack.get_undo_count()
					var was := world()
					if homes_links.link_action(home.id, int(row["id"]), verbs[0]) and CommandStack.get_undo_count() > had:
						CommandStack.undo()
						await calm()
						compare(was, world(), "round %d: undo in a repaired house" % round)
		var some: Array = network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path() and s.profile.is_surfaced())
		if not some.is_empty():
			var was := world()
			var one: RoadSegment = some[random.randi() % some.size()]
			check(CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(network, one.id))), "round %d: a path can be erased, %s" % [round, _last_notice])
			CommandStack.undo()
			await calm()
			compare(was, world(), "round %d: undo of it" % round)
	print("INFO damaged ", hit)


## A linked house moved away and back; then its old path erased.
func relocate() -> void:
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	var homes := await district()
	CommandStack.clear()
	await open_book()
	var home: BuildingInstance = homes.filter(func(h: BuildingInstance) -> bool: return not homes_links.get_links(h.id).is_empty())[0]
	print("INFO before ", brief(homes_links.get_links(home.id)))
	var free := lots()
	var goal: ZoneParcel = null
	for lot in free:
		if lot.get_building_ids().is_empty():
			goal = lot
	print("INFO free lots ", free.size(), " goal ", goal)
	EventBus.action_requested.emit(&"relocate", home)
	await frames(20)
	print("INFO tool ", ToolService.get_active_tool())
	if goal == null or ToolService.get_active_tool() == null:
		check(false, "relocate did not start")
		return
	var c := goal.get_centroid()
	await aim(c, 0.0, 60.0, 45.0)
	move_to(px(c))
	await frames(10)
	await click(px(c))
	await frames(20)
	await shot("relocated")
	print("INFO last notice ", _last_notice, " steps ", CommandStack.get_undo_count())
	if CommandStack.get_undo_count() == 0:
		check(false, "not relocated")
		return
	ToolService.deactivate()
	await book("relocated")
	var after: Array = homes_links.get_links(home.id)
	print("INFO after ", brief(after))
	print("INFO at ", lane.registry.get_instance(home.id).transform.origin)
	# The old path goes: does the house, far off, change?
	var mark := world()
	var path: RoadSegment = network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path() and s.profile.is_surfaced())[0]
	CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(network, path.id)))
	await book("old path erased")
	print("INFO house changed with it: ", mark["buildings"] != world()["buildings"], " ", brief(homes_links.get_links(home.id)))
	# A new path beside it, not at the door
	var there := lane.registry.get_instance(home.id)
	var q := Vector2(there.transform.origin.x, there.transform.origin.z)
	var far := 0.0
	for p in there.get_footprint_world():
		far = maxf(far, p.distance_to(q))
	var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([q + Vector2(far + 1.2, -5), q + Vector2(far + 1.2, 5)]), "width": 1.0, "curved": false, "surface": &"brick", "edge": &""})
	if plan["ok"]:
		var command := LinkedEdit.wrap(RoadCommand.new(network, plan))
		var bare := RoadCommand.new(network, plan)
		print("INFO a path past the house: linked price ", -command.cost_cents, " path alone ", -bare.cost_cents)
		CommandStack.commit(command)
		await book("path past it")
		print("INFO then ", brief(homes_links.get_links(home.id)))
	else:
		print("INFO no path past it: ", plan["reason"])
	await travel()


## Whole fence rows damaged, 200 times: what can be read stays, the rest goes, and all of it
## can be saved, drawn, changed and taken back.
func spoiled_fences() -> void:
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	await district()
	CommandStack.commit(fences.build_fence(&"iron", 1.2, PackedVector2Array([Vector2(-20, -30), Vector2(0, -34), Vector2(20, -30)])))
	CommandStack.commit(fences.place_gate(fences.get_fences()[-1]["id"], 8.0, &"gate", 1.4))
	await calm()
	var good := fences.save_state()
	var random := RandomNumberGenerator.new()
	random.seed = int(arg(2, "1"))
	var kept := 0
	var gone := 0
	for round in 200:
		var bad: Variant = good
		for i in random.randi_range(1, 4):
			bad = spoil(bad, random)
		if not bad is Dictionary:
			continue
		fences.load_state(bad)
		await frames(1)
		var state := fences.save_state()
		kept += state["fences"].size()
		gone += good["fences"].size() - state["fences"].size()
		var written := var_to_str(state)
		if written.contains("nan") or written.contains("inf"):
			fault("round %d: not a number was kept: %s" % [round, " ".join(Array(written.split("\n")).filter(func(l: String) -> bool: return l.contains("inf") or l.contains("nan")))])
		fences.load_state(state)
		await frames(1)
		if var_to_str(fences.save_state()) != written:
			fault("round %d: another state after a second load" % round)
		for record in fences.get_fences():
			CommandStack.clear()
			var mesh := fences.get_mesh(record["id"])
			if mesh != null and mesh.get_surface_count() > 0 and not mesh.get_aabb().size.is_finite():
				fault("round %d: a mesh without a size" % round)
			var before := var_to_str(fences.save_state())
			var command: EditorCommand = [fences.erase_span(FenceHandle.make(fences, record["id"], 2.0)), fences.change_fence(record["id"], &"iron", 1.0), fences.place_gate(record["id"], 3.0, &"gate", 1.2), fences.remove_fence(record["id"])][random.randi() % 4]
			for row: Dictionary in fences.get_links(record["id"]):
				LinkRules.verbs_for(row)
			if command != null and CommandStack.commit(command):
				CommandStack.undo()
				if var_to_str(fences.save_state()) != before:
					fault("round %d: undo leaves another state" % round)
	print("INFO fence rows kept %d, dropped %d" % [kept, gone])
