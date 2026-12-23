extends "../../../wave-0/BM0.1.evidence/probe/common.gd"
## Random edits; after each one the building must have a drawn, usable door, be valid,
## reload unchanged and undo exactly. Imported, multi-part, narrow and all-shopfront.
## bash <evidence>/probe/fuzz.sh <scratch dir> <runs>
var Session: GDScript
var Plan: GDScript
var Elements: GDScript
var bad: Dictionary = {}


func run() -> void:
	Session = load("res://systems/building_editor/blocks/BlockSession.gd")
	Plan = load("res://systems/building_editor/blocks/BlockPlan.gd")
	Elements = load("res://systems/building_editor/build_mode/bm2_2_b/BlockElements.gd")
	var ids: Array = Session.Styles.ids()
	var shells: Array = Array(DirAccess.get_files_at("res://assets/blueprints")).map(func(f: String) -> String: return "res://assets/blueprints/" + f) \
		+ Array(DirAccess.get_files_at("res://assets/blueprints/creator")).map(func(f: String) -> String: return "res://assets/blueprints/creator/" + f)
	shells = shells.filter(func(f: String) -> bool: return f.ends_with(".tres"))
	var steps := 0
	for seed_value in int(arg(1)):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value + 1
		var s: RefCounted = Session.new()
		var start := "family"
		match seed_value % 4:
			0, 1:
				s.request_action(&"set_family", {"value": ids[rng.randi() % 10], "scope": &"building"})
				s.set_mass(1, {"w": rng.randi_range(4, 24) * 0.5, "d": rng.randi_range(4, 20) * 0.5, "floors": rng.randi_range(1, 4)})
			2:
				var old: RefCounted = Plan.new()
				old.fill(0, 0, rng.randi_range(0, 5), rng.randi_range(0, 4), 0, rng.randi_range(0, 2))
				old.faces[Vector4i(0, 0, 0, 0)] = [&"round", &"shop", &"arch"][rng.randi() % 3]
				s.load_blueprint(old.compile(&"bp_old"))
				start = "old"
			3:
				start = shells[rng.randi() % shells.size()] if not shells.is_empty() else "family"
				var shell: Resource = load(start) if start.ends_with(".tres") else null
				if shell is BuildingBlueprint:
					s.load_blueprint((shell as BuildingBlueprint).duplicate_blueprint())
		check_plan(s, "%s start" % start, seed_value)
		for step in 14:
			var before: Dictionary = s.plan.to_dict()
			var what := edit(s, rng, ids)
			steps += 1
			if s.plan.is_empty():
				break # The last block was taken away; Build says "Add a block first."
			if s.plan.to_dict() == before:
				continue
			check_plan(s, "%s %s" % [start.get_file().get_basename(), what], seed_value)
			if what == "all shop":
				continue # Many undo steps.
			var after: Dictionary = s.plan.to_dict()
			s.undo()
			if s.plan.to_dict() != before:
				fail("undo %s" % what, seed_value)
			s.redo()
			if s.plan.to_dict() != after:
				fail("redo %s" % what, seed_value)
	print("INFO %d runs, %d edits, %d shells" % [int(arg(1)), steps, shells.size()])
	for why: String in bad:
		print("CHECK FAIL  %s: %d times, seeds %s" % [why, bad[why].size(), str(bad[why].slice(0, 5))])
	if bad.is_empty():
		print("CHECK pass  every building had a drawn, usable door, was valid, reloaded and undid exactly")


func edit(s: RefCounted, rng: RandomNumberGenerator, ids: Array) -> String:
	var box: Rect2 = s.plan.bounds()
	if s.plan.masses.is_empty():
		s.request_action(&"set_tool", {"value": &"select"})
	var mass: Dictionary = s.plan.masses[rng.randi() % s.plan.masses.size()]
	s.select_mass(int(mass["id"]))
	var cells: Array = s.plan.cells.keys()
	cells.sort()
	var walls: Array = []
	for cell: Vector3i in cells:
		for dir in 4:
			if s.plan.shows_wall(cell, dir) and (cell.y == 0 or rng.randi() % 4 == 0):
				walls.append([cell, dir])
	var wall: Array = walls[rng.randi() % walls.size()]
	s.select_surface(wall[0], wall[1])
	var scope: StringName = [&"building", &"part", &"surface"][rng.randi() % 3]
	match rng.randi() % 15:
		0, 1:
			s.set_mass(s.selected, {"w": maxf(2.0, float(mass["w"]) + rng.randi_range(-12, 8) * 0.25)})
			return "width"
		2:
			s.set_mass(s.selected, {"d": maxf(2.0, float(mass["d"]) + rng.randi_range(-12, 8) * 0.25)})
			return "depth"
		3:
			s.set_mass(s.selected, {"floors": rng.randi_range(1, 26)})
			return "floors"
		4, 5:
			var kind: StringName = [&"box", &"l", &"u", &"tower"][rng.randi() % 4]
			var at := Vector2(rng.randf_range(box.position.x - 4, box.end.x), rng.randf_range(box.position.y - 4, box.end.y)).snapped(Vector2.ONE * 0.25)
			s.add_mass(kind, Rect2(at, Vector2(rng.randi_range(2, 8), rng.randi_range(2, 8))), 0, 0.25)
			return "add %s" % kind
		6:
			s.request_action(&"remove_mass")
			return "remove"
		7:
			s.request_action(&"set_family", {"value": ids[rng.randi() % 10], "scope": scope})
			return "family %s" % scope
		8:
			s.request_action(&"shuffle", {"scope": scope})
			return "shuffle %s" % scope
		9:
			s.request_action(&"lock", {"scope": scope})
			return "lock %s" % scope
		10:
			s.request_action(&"restore_automatic", {"scope": scope})
			return "restore %s" % scope
		11:
			s.request_action(&"match_selection", {"scope": scope})
			return "match %s" % scope
		12:
			for each: Array in walls:
				if each[0].y == 0:
					s.select_surface(each[0], each[1])
					s.request_action(&"choose", {"field": "detail", "value": &"shop", "scope": &"surface", "state": "locked" if rng.randi() % 2 == 0 else "custom"})
			return "all shop"
		13:
			s.request_action(&"choose", {"field": "detail", "value": [&"door", &"window", &"round", &"blank"][rng.randi() % 4], "scope": &"surface"})
			return "choose"
	s.remove_cells([wall[0]])
	return "cut"


func check_plan(s: RefCounted, what: String, seed_value: int) -> void:
	var plan: RefCounted = s.plan
	var shell: BuildingBlueprint = plan.compile(&"t")
	if shell == null:
		fail("%s: nothing compiled" % what, seed_value)
		return
	if not shell.validate():
		fail("%s: %s" % [what, Session._why_invalid(shell)], seed_value)
	if plan.gen > 0:
		var best := 0.0
		for wall: WallSegment in shell.floors[0].walls:
			for opening: Dictionary in wall.openings:
				if opening["kind"] == "door" and float(opening["height"]) >= 1.7 and is_zero_approx(opening["sill"]):
					best = maxf(best, opening["width"])
		if best < 0.6 and arg(2) == "tell":
			var door: Vector4i = plan.auto_door()
			print("INFO seed %d %s door %s at %s xs %s zs %s hand %s" % [seed_value, what, door, plan.rect_of(door.x, door.z), plan.xs, plan.zs,
				plan.faces.keys().filter(func(k: Vector4i) -> bool: return plan.faces[k] == &"door").map(func(k: Vector4i) -> String: return "%s %s" % [k, plan.opening_at(Vector3i(k.x, k.y, k.z), k.w, &"door")])])
			for m: Dictionary in plan.masses:
				print("INFO   %s %s base %d floors %d" % [m["shape"], BlockMass.area(m), m["base"], m["floors"]])
		if best < 0.6:
			fail("%s: no door (%.2f)" % [what, best], seed_value)
		var drawn: Array = Elements.list(plan).filter(func(row: Dictionary) -> bool: return row["kind"] == &"entrance" and row["storey"] == 0)
		if plan.massed and drawn.is_empty():
			fail("%s: no drawn door" % what, seed_value)
	if Plan.from_dict(bytes_to_var(var_to_bytes(plan.to_dict()))).to_dict() != plan.to_dict():
		fail("%s: reload differs" % what, seed_value)


func fail(why: String, seed_value: int) -> void:
	if not bad.has(why):
		bad[why] = []
	bad[why].append(seed_value)
