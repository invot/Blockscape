extends "../../../wave-2/BM2.2.evidence/probe/fuzz.gd"
## Wave 2's fuzz with BM3.1's edits mixed in: cut-outs, copies, mirrors, groups, moves and
## eaves. Edits that only move or copy must keep every hand-made choice.
## bash <evidence>/probe/fuzz.sh <scratch dir> <runs>
var done: Dictionary = {}


func edit(s: RefCounted, rng: RandomNumberGenerator, ids: Array) -> String:
	if s.plan.masses.is_empty() or rng.randi() % 5 < 2:
		return super(s, rng, ids)
	var mass: Dictionary = s.plan.masses[rng.randi() % s.plan.masses.size()]
	s.select_mass(int(mass["id"]))
	if rng.randi() % 3 == 0:
		s.select_mass(int(s.plan.masses[rng.randi() % s.plan.masses.size()]["id"]), true)
	var before: Dictionary = s.plan.to_dict()
	var rows: int = s.plan.overrides.size()
	var all: Array = []
	for each: Dictionary in s.plan.masses:
		all.append_array(s.Cuts.ids(each))
	var what := ""
	match rng.randi() % 12:
		0, 1, 2, 3:
			var area := BlockMass.area(mass)
			var size := Vector2(rng.randi_range(4, 32), rng.randi_range(4, 32)) * 0.25
			var at := area.position + Vector2(rng.randf_range(-1, area.size.x - 0.5), rng.randf_range(-1, area.size.y - 0.5))
			var base := int(mass["base"]) + rng.randi() % int(mass["floors"])
			s.carve(Rect2(at.snapped(Vector2.ONE * 0.25), size), base, rng.randi_range(1, 4))
			what = "carve"
		4, 5:
			if all.is_empty():
				return "nothing"
			s.select_cut(all[rng.randi() % all.size()])
			var box: Dictionary = s.cut_box()
			s.request_action(&"set_cut", {"x": float(box["x"]) + rng.randi_range(-4, 4) * 0.25, "w": float(box["w"]) + rng.randi_range(-4, 8) * 0.25,
				"d": float(box["d"]) + rng.randi_range(-4, 8) * 0.25, "floors": rng.randi_range(1, 4), "roof": ["terrace", "flat", "parapet"][rng.randi() % 3]})
			what = "change cut"
		6:
			if all.is_empty():
				return "nothing"
			s.select_cut(all[rng.randi() % all.size()])
			s.request_action(&"remove_mass")
			return "fill cut"
		7:
			s.request_action(&"duplicate_mass", {"count": rng.randi_range(1, 3), "dir": rng.randi() % 4})
			what = "copies"
		8, 9:
			s.request_action(&"mirror", {"axis": ["x", "z"][rng.randi() % 2], "copy": rng.randi() % 2 == 0})
			what = "mirror"
		10:
			s.request_action(&"group" if rng.randi() % 2 == 0 else &"ungroup")
			s.request_action(&"move_by", {"x": rng.randi_range(-8, 8) * 0.25, "z": rng.randi_range(-8, 8) * 0.25})
			# Two steps at most; the undo check wants one.
			return "all shop"
		11:
			s.request_action(&"set_mass", {"key": "overhang", "value": rng.randf_range(0.0, 1.4)})
			return "overhang"
	if s.plan.to_dict() != before:
		done[what] = int(done.get(what, 0)) + 1
		if s.plan.overrides.size() < rows:
			fail("%s lost a choice" % what, rng.seed)
	return what


func check_plan(s: RefCounted, what: String, seed_value: int) -> void:
	super(s, what, seed_value)
	var numbers: Dictionary = {}
	for mass: Dictionary in s.plan.masses:
		for id: int in [int(mass["id"])] + s.Cuts.ids(mass):
			if numbers.has(id):
				fail("%s: number %d twice" % [what, id], seed_value)
			numbers[id] = true
	var shell: BuildingBlueprint = s.plan.compile(&"t")
	if shell != null and BuildingBlueprint.from_dict(shell.to_dict()).calculate_base_cost() != shell.calculate_base_cost():
		fail("%s: another price after a reload" % what, seed_value)
	if s.plan.cells.size() < 900 and seed_value % 5 == 0 and BlockMeshBuilder.build(s.plan, Vector2.ZERO).get_surface_count() == 0:
		fail("%s: nothing drawn" % what, seed_value)


func _exit_tree() -> void:
	print("INFO accepted %s" % str(done))
