extends Node
## Random edits on lots with several buildings, across the ten families: every building stays
## sound and has a door, undo and redo are exact, a draft opens the same again.
## bash <evidence>/probe/fuzz_property.sh <scratch dir> <runs>
var problems := 0


func fail(what: String, run: int) -> void:
	problems += 1
	if problems < 30:
		print("CHECK FAIL run %d: %s" % [run, what])


func state(s: BlockSession) -> Array:
	var rows: Array = []
	for key in s.lot_parts.keys():
		rows.append([key, s.plan.to_dict() if key == s.lot_parts.active else s.lot_parts.record(key)["plan"]])
	return rows


func sound(s: BlockSession, run: int, what: String) -> void:
	for row in s.structures():
		var shell: BuildingBlueprint = row["blueprint"]
		if shell == null or not shell.validate():
			fail("%s: building %d is not valid" % [what, row["key"]], run)
			continue
		var plan := BlockPlan.from_dict(shell.blocks)
		var door := plan.auto_door()
		if plan.detail_at(Vector3i(door.x, door.y, door.z), door.w, door) != &"door" or not plan.shows_wall(Vector3i(door.x, door.y, door.z), door.w):
			fail("%s: building %d has no door" % [what, row["key"]], run)
		if not plan.is_connected_plan():
			fail("%s: building %d fell apart" % [what, row["key"]], run)


func _ready() -> void:
	var families: Array = BlockSession.Styles.ids()
	var counts := {}
	var steps := 0
	for run in int(OS.get_cmdline_user_args()[1]):
		var rng := RandomNumberGenerator.new()
		rng.seed = run
		var s := BlockSession.new()
		s.site = {"transform": Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(30, 0, -20)), "pivot": Vector2(3, 2)}
		s.request_action(&"set_family", {"value": families[run % families.size()], "scope": &"building"})
		var seen := [state(s)]
		for i in 25:
			var before := state(s)
			var depth := s._undo.size()
			var mass: Dictionary = s.plan.masses[rng.randi() % s.plan.masses.size()]
			var what := ["add", "select", "remove", "size", "cut", "move", "family", "wing", "template"][rng.randi() % 9] as String
			match what:
				"add":
					s.request_action(&"add_accessory", {"value": [&"garage", &"shed", &"studio"][rng.randi() % 3]})
				"select":
					var keys := s.lot_parts.keys()
					s.request_action(&"select_structure", {"value": keys[rng.randi() % keys.size()]})
					if state(s) != before or s._undo.size() != depth:
						fail("selecting changed something", run)
				"remove":
					var keys := s.lot_parts.keys()
					s.request_action(&"remove_structure", {"value": keys[rng.randi() % keys.size()]})
				"size":
					s.set_mass(int(mass["id"]), {"w": rng.randi_range(4, 24) * 0.5, "d": rng.randi_range(4, 24) * 0.5, "floors": rng.randi_range(1, 4)})
				"cut":
					var area := BlockMass.area(mass)
					s.carve(Rect2(area.position + Vector2(rng.randi_range(-2, 8), rng.randi_range(-2, 8)) * 0.5, Vector2(rng.randi_range(2, 12), rng.randi_range(2, 12)) * 0.5), rng.randi_range(0, 2), 1)
				"move":
					s.select_mass(int(mass["id"]))
					s.request_action(&"move_by", {"x": rng.randi_range(-6, 6) * 0.5, "z": rng.randi_range(-6, 6) * 0.5})
				"family":
					s.request_action(&"set_family", {"value": families[rng.randi() % families.size()], "scope": &"building"})
				"wing":
					var b := s.plan.bounds()
					s.add_mass(&"box", Rect2(b.end.x - 0.5, b.position.y, rng.randi_range(4, 10), rng.randi_range(4, 10)), 0)
				"template":
					var least := Rect2(Vector2.ZERO, Vector2(6, 6))
					s.add_accessory(s.trial_accessory([&"box", &"l", &"u", &"tower"][rng.randi() % 4], Rect2(s.plan.bounds().end + Vector2(2, 2), least.size), 0.5))
			sound(s, run, what)
			steps += 1
			var made := s._undo.size() - depth
			if state(s) != before:
				counts[what] = int(counts.get(what, 0)) + 1
				if made != 1:
					fail("%s took %d steps" % [what, made], run)
				seen.append(state(s))
			elif made != 0 and what != "family":
				fail("%s: a step that changed nothing" % what, run)
			if made == 1 and state(s) == before:
				seen.append(state(s))
			if i % 8 == 7:
				var next := BlockSession.new()
				next.site = s.site if s.lot_parts.active == 1 else s.lot_parts.main_site
				if not next.resume(bytes_to_var(var_to_bytes(s.to_payload()))) or state(next) != state(s) or next.lot_parts.active != s.lot_parts.active:
					fail("a draft came back different", run)
				else:
					for a in s.structures().size():
						if s.structures()[a]["transform"] != next.structures()[a]["transform"]:
							fail("a draft came back in another place", run)
		var last := state(s)
		for i in range(seen.size() - 2, -1, -1):
			if not s.undo() or state(s) != seen[i]:
				fail("undo %d is not exact" % i, run)
				break
		while s.redo():
			pass
		if state(s) != last:
			fail("redo is not exact", run)
	print("RESULT property fuzz: %d edits, %d problems, accepted %s" % [steps, problems, counts])
	get_tree().quit(1 if problems > 0 else 0)
