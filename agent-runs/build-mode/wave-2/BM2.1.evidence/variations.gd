extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## Second gate round: variations on the repaired defects. Every CHECK must say pass.
##   bash agent-runs/build-mode/wave-2/BM2.1.evidence/run.sh <scratch dir> variations
const DETAILS: Array[StringName] = [&"shop", &"blank", &"tall", &"round", &"balcony", &"window", &"arch"]


func run() -> void:
	seed(4711)
	_doors()
	_sizes()
	_windows()
	_ground()
	_old_doors()


func tally(bad: Array, count: int, what: String) -> void:
	check(bad.is_empty() and count > 0, "%s (%d cases, %d bad) %s" % [what, count, bad.size(), str(bad.slice(0, 3)).left(420)])


func house(family: StringName, w: float, d: float, floors: int) -> BlockSession:
	var s := BlockSession.new()
	s.request_action(&"set_family", {"value": family, "scope": &"building"})
	s.set_mass(1, {"w": w, "d": d, "floors": floors})
	return s


func opened(id: StringName) -> BlockSession:
	var s := BlockSession.new()
	s.load_design(id)
	return s


func ground(plan: BlockPlan) -> Array:
	var out := []
	for cell: Vector3i in plan.cells:
		for dir in 4:
			if cell.y == 0 and plan.shows_wall(cell, dir):
				out.append([cell, dir])
	return out


func doors(plan: BlockPlan) -> Array:
	var out := []
	var made := plan.compile(&"t")
	for wall: WallSegment in made.floors[0].walls:
		for hole: Dictionary in wall.openings:
			if hole["kind"] == "door":
				out.append(hole)
	return out


## Valid, can be walked in, and the same after a reload.
func fault(s: BlockSession) -> String:
	var made := s.plan.compile(&"t")
	if made == null or not made.validate():
		return "invalid"
	var found := doors(s.plan)
	if found.is_empty():
		return "no door"
	for hole: Dictionary in found:
		if float(hole["sill"]) != 0.0 or float(hole["width"]) < 0.6 or float(hole["height"]) < 1.7:
			return "door %s" % hole
	if BlockPlan.from_dict(s.plan.to_dict()).to_dict() != s.plan.to_dict():
		return "reload"
	return ""


func _doors() -> void:
	for detail in DETAILS:
		for state: StringName in [&"choose", &"lock"]:
			var bad := []
			var count := 0
			for family: StringName in BlockSession.Styles.ids():
				for size: Array in [[3.0, 3.0, 1], [8.0, 7.0, 2], [14.0, 9.0, 4]]:
					var s := house(family, size[0], size[1], size[2])
					for face: Array in ground(s.plan):
						s.select_surface(face[0], face[1])
						s.request_action(&"choose", {"field": "detail", "value": detail, "scope": &"surface"})
						if state == &"lock":
							s.request_action(&"lock", {"scope": &"surface"})
					for step: Array in [[], [&"shuffle", {"scope": &"building"}], [&"set_family", {"value": &"commercial", "scope": &"building"}], [&"restore_automatic", {"scope": &"building"}]]:
						if not step.is_empty():
							s.request_action(step[0], step[1])
						count += 1
						var what := fault(s)
						if what != "":
							bad.append([family, size, step, what])
			tally(bad, count, "doors: every ground wall set to %s, %s" % [detail, state])


func _sizes() -> void:
	var bad := []
	var count := 0
	for id: StringName in BlockTemplates.CREATOR:
		for scope: StringName in [&"building", &"part", &"surface"]:
			for grow: float in [-3.0, -1.5, 1.5, 4.0]:
				for wing: bool in [false, true]:
					var s := opened(id)
					var part := s.selected_mass()
					s.set_mass(int(part["id"]), {"w": float(part["w"]) + grow})
					if wing:
						var box := s.plan.bounds()
						s.add_mass(&"box", Rect2(box.position.x - 4.0, box.position.y, 4, 5))
					var face: Array = ground(s.plan)[0]
					s.select_surface(face[0], face[1])
					for step: Array in [[&"restore_automatic", {"scope": scope}], [&"choose", {"field": "detail", "value": &"round", "scope": &"surface"}],
							[&"choose", {"field": "detail", "value": &"door", "scope": &"surface"}], [&"shuffle", {"scope": &"building"}], [&"set_family", {"value": &"urban", "scope": &"building"}]]:
						s.request_action(step[0], step[1])
						count += 1
						var what := fault(s)
						if what != "":
							bad.append([id, scope, grow, wing, step[0], what])
	tally(bad, count, "sizes: creator designs resized, extended, restored, re-chosen")


## Random old plans: every hand-set window must still be on the bay over its old middle.
func _windows() -> void:
	var bad := []
	var undone := []
	var count := 0
	for i in 150:
		var old := BlockPlan.new()
		old.massed = true
		var first := Rect2(0, 0, 6 + randi() % 12 * 0.5, 5 + randi() % 8 * 0.5)
		for row: Array in [[1, first], [2, Rect2([0.25, 0.5, 1.25, 2.0][randi() % 4], first.size.y, 4 + randi() % 6 * 0.25, 4)]]:
			var mass := BlockMass.make(row[1], 0, 1 + randi() % 3)
			mass["id"] = row[0]
			mass["faces"] = {"0:0:1": "round", "1:0:0": "tall", "3:0:1": "arch"} if row[0] == 1 else {"1:0:0": "round", "2:0:0": "arch"}
			old.masses.append(mass)
		old.rebuild_cells()
		for step: Array in [[&"shuffle", {"scope": &"building"}], [&"shuffle", {"scope": &"part"}], [&"set_family", {"value": &"civic", "scope": &"part"}],
				[&"set_family", {"value": &"cottage", "scope": &"building"}], [&"lock", {"scope": &"building"}], [&"wing", {}]]:
			var s := BlockSession.new()
			s.load_blueprint(old.compile(&"old"))
			s.select_mass(1 + randi() % 2)
			var was := s.plan.to_dict()
			var before := spots(s.plan)
			if step[0] == &"wing":
				s.add_mass(&"box", Rect2(-3.25, 0, 3.25, 3))
			else:
				s.request_action(step[0], step[1])
			count += 1
			for spot: Array in before:
				if not holds(s.plan, spot):
					bad.append([i, step[0], step[1], spot, spots(s.plan)])
			if s.plan.to_dict() != was:
				s.undo()
				if s.plan.to_dict() != was:
					undone.append([i, step[0]])
	tally(bad, count, "windows: hand-set ones of random old designs stay")
	tally(undone, count, "windows: and undo is exact")


func spots(plan: BlockPlan) -> Array:
	var out := []
	for key: Vector4i in plan.faces:
		var cell := Vector3i(key.x, key.y, key.z)
		if plan.cells.has(cell) and plan.shows_wall(cell, key.w):
			out.append([plan.rect_of(key.x, key.z).get_center(), key.y, key.w, plan.faces[key]])
	return out


## A wall that a new part covers is excused.
func holds(plan: BlockPlan, spot: Array) -> bool:
	var there := false
	for cell: Vector3i in plan.cells:
		if cell.y != spot[1] or not plan.shows_wall(cell, spot[2]):
			continue
		var rect := plan.rect_of(cell.x, cell.z)
		var axis := 0 if int(spot[2]) % 2 == 0 else 1
		var at: float = spot[0][axis]
		if at < rect.position[axis] - 0.01 or at > rect.end[axis] + 0.01:
			continue
		there = true
		if plan.faces.get(Vector4i(cell.x, cell.y, cell.z, spot[2]), &"") == spot[3]:
			return true
	return not there


func _ground() -> void:
	var s := house(&"brick", 8.0, 7.0, 2)
	var up := s.add_mass(&"box", Rect2(1, 1, 5, 5), 2)
	var was := s.plan.to_dict()
	var steps := s._undo.size()
	var why: Array[String] = []
	var heard := func(text: String) -> void: why.append(text)
	for sig: Dictionary in s.get_signal_list():
		if sig["name"] in ["refused", "message", "notice", "hint", "said"]:
			s.connect(sig["name"], heard)
	print("INFO session signals ", s.get_signal_list().map(func(x: Dictionary) -> String: return x["name"]).slice(0, 12), " upper added ", up)
	check(not s.remove_mass(1), "ground: removing the ground part is refused")
	print("INFO refusal said ", why)
	check(s.plan.to_dict() == was and s._undo.size() == steps, "ground: nothing changed, no undo step")
	check(s.set_mass(1, {"w": 9.0}), "ground: it can still be resized")
	s.undo()
	check(s.plan.to_dict() == was, "ground: and undone")
	check(s.remove_mass(2), "ground: the upper part can be removed")
	s.undo()
	check(s.plan.to_dict() == was, "ground: and brought back")


## Old rules: which shipped designs have no drawn door, and can a player add one?
func _old_doors() -> void:
	var without := []
	var shown := 0
	for made: BuildingBlueprint in BlueprintLibrary.list_all():
		var s := BlockSession.new()
		s.load_blueprint(made)
		if s.plan == null or s.plan.cells.is_empty():
			continue
		shown += 1
		if s.plan.gen == 0 and doors(s.plan).is_empty():
			without.append(made.id)
	print("INFO shipped designs on the old rules without a door: %s of %d" % [without, shown])
	var old := BlockPlan.new()
	old.massed = true
	var mass := BlockMass.make(Rect2(0, 0, 8, 7), 0, 2)
	mass["id"] = 1
	mass["windows"] = "shop"
	mass["faces"] = {"0:0:0": "shop", "0:0:1": "shop"}
	old.masses.append(mass)
	old.rebuild_cells()
	for how: Array in [[&"none", {}], [&"choose", {"field": "detail", "value": &"door", "scope": &"surface"}], [&"shuffle", {"scope": &"building"}], [&"set_family", {"value": &"commercial", "scope": &"building"}],
			[&"lock", {"scope": &"building"}], [&"resize", {}]]:
		var s := BlockSession.new()
		s.load_blueprint(old.compile(&"old"))
		var face: Array = ground(s.plan)[0]
		s.select_surface(face[0], face[1])
		if how[0] == &"resize":
			s.set_mass(1, {"w": 10.0})
		elif how[0] != &"none":
			s.request_action(how[0], how[1])
		print("INFO old shop, %s: gen %d, doors %d, valid %s" % [how[0], s.plan.gen, doors(s.plan).size(), s.plan.compile(&"t").validate()])
