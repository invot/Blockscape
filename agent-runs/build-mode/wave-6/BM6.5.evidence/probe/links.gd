extends "gate.gd"
## Random edits with fences, gates and doors: links.gd <seed> <steps>. After every step one undo
## entry and the shown price; every fourth step what was rebuilt in part against a full build;
## at the end the whole history back and forward, a save, and a second one.

var forced := {}


func run() -> void:
	dice.seed = int(arg(1, "1"))
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34), 900_000_000)
	if dice.randf() < 0.6:
		_slope(0.04)
	await frames(60)
	for i in 4:
		var free := lots()
		build_on(free[dice.randi() % free.size()], house_plan())
	CommandStack.clear()
	await calm()
	history = [world()]
	await audit("start")
	var done := {}
	for i in int(arg(2, "50")):
		var kind := await step()
		done[kind.left(28)] = int(done.get(kind.left(28), 0)) + 1
		sound("step %d %s" % [i, kind.left(60)])
		if i % 8 == 7:
			await audit("step %d %s" % [i, trail.slice(-4)])
	print("INFO did ", done)
	print("INFO forced ", forced)
	print("INFO doors %d gates %d fences %d" % [lane.registry.get_all().reduce(func(n: int, b: BuildingInstance) -> int: return n + homes_links.get_links(b.id).size(), 0), fences.get_fences().reduce(func(n: int, f: Dictionary) -> int: return n + (f.get("links", []) as Array).size(), 0), fences.get_fences().size()])
	while CommandStack.get_undo_count() > 0:
		if not CommandStack.undo():
			fault("undo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
			break
		await match_history("back")
	while CommandStack.get_redo_count() > 0:
		if not CommandStack.redo():
			fault("redo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
			break
		await match_history("forward")
	await audit("all redone")
	var before := world()
	for round in 2:
		check(SaveService.save_slot(&"gate-links") == OK and SaveService.load_slot(&"gate-links") == OK, "saved and loaded %d" % round)
		await frames(60)
		parts()
		network = RoadService.get_network()
		bind()
		await calm()
		compare(before, world(), "after reload %d" % round)
		sound("reload %d" % round)
	await audit("reloaded")
	print("RESULT links seed %s: %d faults" % [arg(1, "1"), faults])


func house_plan() -> BlockPlan:
	var w := dice.randi_range(3, 7) * 2.0
	var plan := design("House", [[Rect2(0, 0, w, dice.randi_range(3, 5) * 2.0), 0, dice.randi_range(1, 3), {"roof": "gable"}]])
	return plan


## Fences agree with the paths there are, and no automatic door belongs to a path that is gone.
func sound(when: String) -> void:
	for record in fences.get_fences():
		var again := LinkRules.resolve(record.get("links", []), fences._wanted(record, {"area": FenceShape.bounds(record["points"]).grow(1.0)}))
		if again["changed"]:
			fault("%s: %s is not in line with its paths: %s" % [when, record["id"], str(again["changes"]).left(500)])
			return
	var alive := {}
	for segment in network.get_segments():
		if segment.profile != null and segment.profile.is_path():
			alive["path:" + String(segment.path_id)] = true
	for home in lane.registry.get_all():
		for row in homes_links.get_links(home.id):
			for source: String in row["sources"]:
				if source.begins_with("path:") and not alive.has(source):
					fault("%s: %s has a %s %s for %s, which is gone" % [when, home.id, row["state"], row["kind"], source])
					return


func step() -> String:
	var roll := dice.randf()
	if roll < 0.4:
		return await super()
	if lane.registry.get_all().size() < 4 and not lots().is_empty():
		var before := CommandStack.get_undo_count()
		if build_on(lots()[dice.randi() % lots().size()], house_plan()) != null:
			await note("house", before)
			return "house again"
	var kind: String = ["fence", "fence", "span", "gate", "change", "verb", "verb", "verb", "way", "way", "way", "way", "unfence", "fail", "fail", "short", "remodel"][dice.randi() % 17]
	var all := fences.get_fences()
	var homes := lane.registry.get_all()
	var command: EditorCommand = null
	match kind:
		"fence":
			var a := spot()
			var line := PackedVector2Array([a])
			var way := Vector2.from_angle(dice.randf() * TAU)
			for i in dice.randi_range(1, 5):
				way = way.rotated(dice.randf_range(-1.0, 1.0))
				line.append(line[-1] + way * dice.randf_range(2, 9))
			if not homes.is_empty() and dice.randf() < 0.5:
				var home: BuildingInstance = homes[dice.randi() % homes.size()]
				var c := Vector2(home.transform.origin.x, home.transform.origin.z)
				line = Transform2D(dice.randf() * TAU, c) * PackedVector2Array([Vector2(-9, 9), Vector2(0, 10.5), Vector2(9, 9)])
			var id: StringName = FenceCatalog.IDS[dice.randi() % 5]
			if not fencer.refusal(line).is_empty():
				return "fence refused"
			command = fences.build_fence(id, float(FenceCatalog.row(id)["height_m"]), line)
		"way": # from outside to a wall of a house
			if homes.is_empty():
				return "none"
			var plan := way_plan(homes[dice.randi() % homes.size()])
			if not plan["ok"]:
				return "way refused: " + str(plan["reason"]).left(24)
			command = LinkedEdit.wrap(RoadCommand.new(network, plan))
		"span", "gate", "change", "unfence":
			if all.is_empty():
				return "none"
			var record: Dictionary = all[dice.randi() % all.size()]
			var at := dice.randf() * FenceShape.length(record["points"])
			match kind:
				"span": command = fences.erase_span(FenceHandle.make(fences, record["id"], at))
				"gate": command = fences.place_gate(record["id"], at, [&"gate", &"arch", &"gap", &""][dice.randi() % 4], dice.randf_range(0.8, 3.0))
				"change": command = fences.change_fence(record["id"], FenceCatalog.IDS[dice.randi() % 5], dice.randf_range(0.5, 2.0))
				"unfence": command = fences.remove_fence(record["id"])
			if command == null:
				return kind + " refused"
		"verb":
			var rows: Array = []
			for record in all:
				rows.append_array(fences.get_links(record["id"]))
			for home in homes:
				rows.append_array(homes_links.get_links(home.id))
			if rows.is_empty():
				return "none"
			var row: Dictionary = rows[dice.randi() % rows.size()]
			var verbs := LinkRules.verbs_for(row)
			var verb: StringName = verbs[dice.randi() % verbs.size()]
			var value: Variant = row if verb == &"accept" else null
			if verb == &"variant":
				if (row["variants"] as Array).is_empty():
					return "none"
				value = row["variants"][dice.randi() % row["variants"].size()]["id"]
			elif verb == &"customize":
				value = {"width_m": float(row["width_m"]) + 0.3}
			var count := CommandStack.get_undo_count()
			var was := world()
			heard.clear()
			var owner: Object = fences if row["target_kind"] == &"fence" else homes_links
			if owner.link_action(row["target"], int(row["id"]), verb, value):
				await note("%s %s of %s" % [verb, row["kind"], row["target"]], count)
				return "verb " + String(verb)
			if CommandStack.get_undo_count() != count:
				fault("a refused button left a step")
			compare(was, world(), "refused %s on %s" % [verb, brief([row])])
			return "verb %s refused (%s)" % [verb, "" if heard.is_empty() else _last_notice]
		"remodel": # same house, new windows, through the builder's own quote
			return "none"
		"fail", "short":
			return await force(kind)
	var price := -command.cost_cents
	var funds := EconomyManager.get_balance_cents()
	var count := CommandStack.get_undo_count()
	heard.clear()
	if not CommandStack.commit(command):
		fault("%s refused late: %s" % [kind, _last_notice])
		return kind + " late"
	if funds - EconomyManager.get_balance_cents() != price:
		fault("%s paid %d, shown %d" % [kind, funds - EconomyManager.get_balance_cents(), price])
	if heard.count("roads") > 1 or heard.count("fences") > 1 or heard.count("committed") != 1:
		fault("%s told more than once: %s" % [kind, heard])
	await note(kind + (" linked" if command is LinkedEdit else ""), count)
	return kind + (" linked" if command is LinkedEdit else "")


func way_plan(home: BuildingInstance) -> Dictionary:
	var c := Vector2(home.transform.origin.x, home.transform.origin.z)
	var ring := home.get_footprint_world()
	var i := dice.randi() % ring.size()
	var a := ring[i]
	var b := ring[(i + 1) % ring.size()]
	var foot := a.lerp(b, dice.randf_range(0.15, 0.85))
	var normal := (b - a).normalized().orthogonal()
	if normal.dot(foot - c) < 0:
		normal = -normal
	var width := dice.randf_range(0.8, 3.6)
	return PathPlan.stroke(network, {"grips": PackedVector2Array([foot + normal * dice.randf_range(4, 9) + normal.orthogonal() * dice.randf_range(-3, 3), foot + normal * 0.04]),
		"width": width, "curved": false, "surface": PathSurfaces.IDS[dice.randi() % 7], "edge": &""})


## A path with links that must fail at a part, or for one cent. Nothing may be left.
func force(kind: String) -> String:
	var homes := lane.registry.get_all()
	if homes.is_empty():
		return "none"
	var plan := way_plan(homes[dice.randi() % homes.size()])
	if not plan["ok"]:
		return "none"
	var command := LinkedEdit.wrap(RoadCommand.new(network, plan))
	if not command is LinkedEdit:
		return "none"
	var was := world()
	var ids := Ids.snapshot()
	var undo := CommandStack.get_undo_count()
	var redo := CommandStack.get_redo_count()
	var real_homes: Object = ServiceLocator.get_service(&"building_links")
	var real_fences: Object = ServiceLocator.get_service(&"fence_links")
	var how := "one cent short"
	if kind == "short":
		EconomyManager.balance_cents = command.charge_cents - 1
	else:
		how = ["first door", "first gate", "after all", "price"][dice.randi() % 4]
		var spoiler := Spoiler.new()
		spoiler.how = how
		spoiler.real = real_fences if how != "first door" else real_homes
		ServiceLocator.register(&"building_links" if how == "first door" else &"fence_links", spoiler)
	forced[how] = int(forced.get(how, 0)) + 1
	heard.clear()
	if CommandStack.commit(command):
		if how == "first door" or how == "first gate":
			pass # that path had no part of this kind
		else:
			fault("%s was built all the same" % how)
		CommandStack.undo()
	ServiceLocator.register(&"building_links", real_homes)
	ServiceLocator.register(&"fence_links", real_fences)
	var told := heard.filter(func(h: String) -> bool: return h != "notice" and h != "toast")
	EconomyManager.balance_cents = was["funds"]
	if CommandStack.get_undo_count() == undo and CommandStack.get_redo_count() == redo:
		if ids != Ids.snapshot():
			fault("%s used ids up" % how)
		if not told.is_empty():
			fault("%s was heard outside: %s" % [how, told])
	else: # it was built and undone: the redo step is no part of the history
		CommandStack._redo.clear()
		Ids.restore(ids)
	await calm()
	compare(was, world(), "failed at %s" % how)
	if redo > 0 and CommandStack.get_redo_count() == 0:
		return "failed, redo gone"
	return kind + " " + how


class Spoiler extends RefCounted:
	var real: Object
	var how := ""
	func preview_links(change: Dictionary) -> Dictionary:
		return real.preview_links(change)
	func get_links(id: StringName) -> Array[Dictionary]:
		return real.get_links(id)
	func stage_links(change: Dictionary) -> Array[EditorCommand]:
		var out: Array[EditorCommand] = real.stage_links(change)
		if how == "first door":
			for part in out:
				part.fault_injection = [&"registry", &"parcel"][randi() % 2]
		elif how == "first gate":
			for part in out:
				part.before = [{"id": &"fence_zz"}] as Array[Dictionary]
		elif how == "after all":
			var last := Refuses.new()
			out.append(last)
		elif how == "price":
			var last := Refuses.new()
			last.ok = true
			last.cost_cents = -1
			out.append(last)
		return out


class Refuses extends EditorCommand:
	var property_part := false
	var ok := false
	func execute() -> bool:
		if not ok:
			EventBus.notice_posted.emit({"text": "forced", "severity": 1})
		return ok
	func undo() -> bool:
		return true
