extends RefCounted
## Build mode BM2.2: cell edits on a building made of parts (audit finding R7). The
## building stays made of parts: whatever is not under the edit keeps its id, look and
## choices, and what a cut leaves of a part is described by new boxes that wear the same.

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")


## Change `plan` in place. False when a round tower is in the way.
static func apply(plan: BlockPlan, cells: Array[Vector3i], adding: bool, like: int) -> bool:
	if adding:
		var source := plan.mass_index(like)
		_boxes(plan, cells, plan.masses[maxi(source, 0)], 0)
		plan.rebuild_cells()
		return true
	var gone: Dictionary = {}
	for cell in cells:
		gone[cell] = true
	for mass: Dictionary in plan.masses.duplicate():
		var kept: Array[Vector3i] = []
		var span := plan.mass_cells(mass)
		var hit := false
		for level in range(int(mass["base"]), int(mass["base"]) + int(mass["floors"])):
			for x in range(span[0], span[1] + 1):
				for z in range(span[2], span[3] + 1):
					var cell := Vector3i(x, level, z)
					if mass.has("cuts") and not plan.has(cell):
						continue # Taken out by a cut-out.
					if gone.has(cell):
						hit = true
					else:
						kept.append(cell)
		if not hit:
			continue
		if mass["shape"] == "tower":
			return false
		Choices.convert_faces(plan, mass)
		if kept.is_empty():
			plan.remove_part(int(mass["id"]))
		else:
			_boxes(plan, kept, mass, int(mass["id"]))
	plan.rebuild_cells()
	return true


## Lay boxes over `cells` in the look of `source`. With `id` the first box takes the place
## of that part and the choices made on its walls go to the box that has the wall now.
static func _boxes(plan: BlockPlan, cells: Array[Vector3i], source: Dictionary, id: int) -> void:
	var piece := BlockPlan.new()
	piece.xs = plan.xs
	piece.zs = plan.zs
	for cell in cells:
		piece.set_cell(cell)
	piece.to_masses()
	var places: Array[Dictionary] = []
	var wide: Array[Dictionary] = []
	# The new boxes are the shape the cut-outs left; their wall choices move to the boxes too.
	var inner := BlockPlan.Cuts.ids(source)
	var frames: Dictionary = {}
	for sid: int in inner + [int(source["id"])]:
		frames[sid] = plan.frame_of(sid)
	plan.next_id = plan.next_mass_id() if id > 0 and not inner.is_empty() else plan.next_id
	for row: Variant in plan.overrides:
		if BuildDetail.is_usable(row) and frames.has(int(row["sid"])):
			(places if int(row["face"]) >= 0 and int(row["face"]) < 4 else wide).append(row)
	var made: Array[Dictionary] = []
	for box in piece.masses:
		var mass := source.duplicate(true)
		for key in ["x", "z", "w", "d", "base", "floors"]:
			mass[key] = box[key]
		mass["shape"] = "box"
		mass["faces"] = {}
		mass.erase("cuts")
		if id > 0 and made.is_empty():
			mass["id"] = id
			plan.masses[plan.mass_index(id)] = mass
		else:
			mass["id"] = plan.next_mass_id()
			plan.masses.append(mass)
			for row in wide:
				var copy := row.duplicate(true)
				copy["sid"] = mass["id"]
				plan.overrides.append(copy)
		made.append(mass)
	if id == 0:
		return
	for row in places:
		_move(row, frames[int(row["sid"])], made)
	BlockPlan.DetailEdits.split(plan, frames, func(row: Dictionary, frame: Dictionary) -> void: _move(row, frame, made))
	# A wall that is gone takes its choices along.
	plan.overrides = plan.overrides.filter(func(row: Variant) -> bool:
		return not BuildDetail.is_usable(row) or not int(row["sid"]) in inner)


## Give a wall row to the box that holds its wall, at the same spot in the plan.
static func _move(row: Dictionary, source: Dictionary, made: Array[Dictionary]) -> void:
	var dir := int(row["face"])
	var level := int(source["base"]) + int(row["storey"])
	var from := float(source["x"] if dir % 2 == 0 else source["z"])
	var at := from + BuildDetail.resolve(row, BlockPlan.side_length(source, dir))
	var edge := _edge(source, dir)
	for mass in made:
		var start := float(mass["x"] if dir % 2 == 0 else mass["z"])
		var length := BlockPlan.side_length(mass, dir)
		if level < int(mass["base"]) or level >= int(mass["base"]) + int(mass["floors"]) \
				or at < start or at > start + length or not is_equal_approx(_edge(mass, dir), edge):
			continue
		var place := BuildDetail.anchor(length, at - start)
		row["sid"] = int(mass["id"])
		row["storey"] = level - int(mass["base"])
		row["from"] = place["from"]
		row["at_m"] = place["at_m"]
		return


static func _edge(mass: Dictionary, dir: int) -> float:
	var area := BlockMass.area(mass)
	if mass.get("cut", false):
		dir = (dir + 2) % 4 # The wall facing into a cut-out is on its far side.
	match dir:
		0:
			return area.position.y
		1:
			return area.end.x
		2:
			return area.end.y
	return area.position.x
