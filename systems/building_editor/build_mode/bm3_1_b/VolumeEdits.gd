extends RefCounted
## Build mode BM3.1: edits on whole parts and their cut-outs. Every function changes the
## plan it is given (a trial); BlockSession checks the result and makes it one undo step.
## Hand-made choices go along: a copied or mirrored part gets copies of its rows, with the
## cut-outs' fresh numbers and the sides swapped where a mirror swaps them.

const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")
## Slides tried for parts that were let go away from the building.
const MAX_WAYS := 24
const NOTHING_TO_CUT := "There is nothing to cut there."
const TAKEN := "That space is already built."


# --- groups -------------------------------------------------------------------


static func group_of(mass: Dictionary) -> int:
	var group: Variant = mass.get("group", 0)
	return int(group) if group is int or group is float else 0


## The given parts and everything grouped with them, in the order given.
static func with_groups(plan: BlockPlan, ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		var index := plan.mass_index(id)
		if index < 0:
			continue
		if not id in out:
			out.append(id)
		var group := group_of(plan.masses[index])
		if group == 0:
			continue
		for mass in plan.masses:
			if group_of(mass) == group and not int(mass["id"]) in out:
				out.append(int(mass["id"]))
	return out


static func group(plan: BlockPlan, ids: Array[int]) -> void:
	var next := 1
	for mass in plan.masses:
		next = maxi(next, group_of(mass) + 1)
	for id in ids:
		plan.masses[plan.mass_index(id)]["group"] = next


static func ungroup(plan: BlockPlan, ids: Array[int]) -> void:
	for id in ids:
		plan.masses[plan.mass_index(id)].erase("group")


# --- moving and copying -------------------------------------------------------


static func bounds_of(plan: BlockPlan, ids: Array[int]) -> Rect2:
	var out := Rect2()
	for i in ids.size():
		var area := BlockMass.area(plan.masses[plan.mass_index(ids[i])])
		out = area if i == 0 else out.merge(area)
	return out


static func shift(plan: BlockPlan, ids: Array[int], by: Vector2) -> void:
	for id in ids:
		var mass := plan.masses[plan.mass_index(id)]
		mass["x"] = float(mass["x"]) + by.x
		mass["z"] = float(mass["z"]) + by.y


## How far a group that stands on the ground has to slide to touch the rest again.
static func slide_home(plan: BlockPlan, ids: Array[int]) -> Vector2:
	var others: Array[Rect2] = []
	var moving: Array[Rect2] = []
	for mass in plan.masses:
		if not int(mass["id"]) in ids:
			others.append(BlockMass.area(mass))
		elif int(mass["base"]) == 0:
			moving.append(BlockMass.area(mass))
	if others.is_empty() or moving.is_empty():
		return Vector2.ZERO
	var ways: Array[Vector2] = []
	for rect in moving:
		for other in others:
			ways.append(BlockMass.gap_to(rect, [other] as Array[Rect2]))
	ways.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length_squared() < b.length_squared())
	# The shortest way that leaves nobody standing alone; else the shortest there is.
	for way in ways.slice(0, MAX_WAYS):
		if _all_joined(moving, way, others):
			return way
	return ways[0]


## True when every moved rectangle hangs on to the others, directly or through its own kind.
static func _all_joined(moving: Array[Rect2], way: Vector2, others: Array[Rect2]) -> bool:
	var held := others.duplicate()
	var loose: Array[Rect2] = []
	for rect in moving:
		loose.append(Rect2(rect.position + way, rect.size))
	while not loose.is_empty():
		var found := -1
		for index in loose.size():
			if held.any(func(rect: Rect2) -> bool: return _shares_edge(rect, loose[index])):
				found = index
				break
		if found < 0:
			return false
		held.append(loose.pop_at(found))
	return true


static func _shares_edge(a: Rect2, b: Rect2) -> bool:
	var wide := minf(a.end.x, b.end.x) - maxf(a.position.x, b.position.x)
	var deep := minf(a.end.y, b.end.y) - maxf(a.position.y, b.position.y)
	return wide > -0.01 and deep > -0.01 and maxf(wide, deep) > 0.01


## Copies in place, with ids of their own all the way down. The copies of a group are a
## new group. Returns the new part ids in the order of `ids`.
static func copy(plan: BlockPlan, ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	var groups: Dictionary = {}
	var renamed: Dictionary = {}
	for id in ids:
		var made: Dictionary = plan.masses[plan.mass_index(id)].duplicate(true)
		var next := plan.next_mass_id()
		var numbers := {id: next}
		made["id"] = next
		numbers.merge(Cuts.renumber(made, next + 1))
		var was := group_of(made)
		if was > 0:
			if not groups.has(was):
				var top := 0
				for mass in plan.masses:
					top = maxi(top, group_of(mass))
				groups[was] = top + 1
			made["group"] = groups[was]
		plan.masses.append(made)
		for row: Variant in plan.overrides.duplicate():
			if BuildDetail.is_usable(row) and numbers.has(int(row["sid"])):
				var twin: Dictionary = (row as Dictionary).duplicate(true)
				twin["sid"] = numbers[int(row["sid"])]
				plan.overrides.append(twin)
		renamed.merge(numbers)
		out.append(next)
	var all := BlockPlan.Plants.copies(plan, renamed)
	plan.attachments.append_array(AttachmentRules.copied(plan.attachments, renamed, plan.next_mass_id()))
	BlockPlan.Plants.add_copies(plan, all)
	BlockPlan.DetailEdits.add_copies(plan, all)
	return out


## A row of `count` copies, each touching the one before it, towards `dir`. Returns the
## parts of every copy, the last copy first.
static func row_of(plan: BlockPlan, ids: Array[int], count: int, dir: int) -> Array[int]:
	var step := Vector2(BlockPlan.DIRS[dir]) * bounds_of(plan, ids).size
	var out: Array[int] = []
	for i in count:
		var made := copy(plan, ids)
		shift(plan, made, step * (i + 1))
		made.append_array(out)
		out = made
	return out


## Flip parts left to right (`sideways`) or front to back, across the line at `about`.
static func mirror(plan: BlockPlan, ids: Array[int], sideways: bool, about: float) -> void:
	for id in ids:
		var mass := plan.masses[plan.mass_index(id)]
		var at := "x" if sideways else "z"
		var wide := "w" if sideways else "d"
		var frames: Dictionary = {id: Vector2(float(mass["w"]), float(mass["d"]))}
		for cut in Cuts.of(mass):
			frames[int(cut["id"])] = Vector2(float(cut["w"]), float(cut["d"]))
			cut[at] = float(mass[wide]) - float(cut[at]) - float(cut[wide])
		mass[at] = about * 2.0 - float(mass[at]) - float(mass[wide])
		mass["gables"] = _flip_gables(int(mass["gables"]), sideways)
		for row: Variant in plan.overrides:
			if BuildDetail.is_usable(row) and frames.has(int(row["sid"])):
				_flip_row(row, sideways, frames[int(row["sid"])])
		# What hangs on a mirrored porch turns with it.
		for sid: int in frames.keys():
			for hung in AttachmentRules.hosted_by(plan.attachments, sid):
				frames[hung] = Vector2.ZERO
		BlockPlan.Platforms.mirror(plan.attachments, frames, sideways)
		BlockPlan.Plants.mirror(plan, frames, sideways)
		BlockPlan.DetailEdits.mirror(plan, frames, sideways)
	if ids.size() == plan.masses.size():
		BlockPlan.DetailEdits.mirror_ground(plan, sideways, about)


static func _flip_row(row: Dictionary, sideways: bool, size: Vector2) -> void:
	var face := int(row["face"])
	if face == BuildDetail.FACE_PART:
		if str(row["field"]) == "gables" and (row["value"] is int or row["value"] is float):
			row["value"] = _flip_gables(int(row["value"]), sideways)
	elif face == BuildDetail.FACE_ROOF:
		if sideways:
			_flip_end(row)
		elif row.has("across_m"):
			row["across_m"] = size.y - float(row["across_m"])
	elif (face % 2 == 1) == sideways:
		row["face"] = (face + 2) % 4
	else:
		_flip_end(row)


static func _flip_end(row: Dictionary) -> void:
	match str(row.get("from", BuildDetail.FROM_START)):
		BuildDetail.FROM_START:
			row["from"] = BuildDetail.FROM_END
		BuildDetail.FROM_END:
			row["from"] = BuildDetail.FROM_START
		_:
			row["at_m"] = -float(row.get("at_m", 0.0))


static func _flip_gables(bits: int, sideways: bool) -> int:
	if bits < 0:
		return bits
	var one := 1 if sideways else 0
	var other := one + 2
	var kept := bits & ~((1 << one) | (1 << other))
	return kept | (((bits >> one) & 1) << other) | (((bits >> other) & 1) << one)


# --- cut-outs -----------------------------------------------------------------


## An edge dragged close to a wall lands on it, or leaves the least a wall needs.
static func tidy(mass: Dictionary, box: Dictionary) -> void:
	for axis: Array in [["x", "w"], ["z", "d"]]:
		var from := float(mass[axis[0]])
		var to := from + float(mass[axis[1]])
		var low := maxf(from, float(box[axis[0]]))
		var high := minf(to, float(box[axis[0]]) + float(box[axis[1]]))
		if low - from < Cuts.MIN_REST:
			low = from if low - from < Cuts.MIN_REST * 0.5 + 0.01 else from + Cuts.MIN_REST
		if to - high < Cuts.MIN_REST:
			high = to if to - high < Cuts.MIN_REST * 0.5 + 0.01 else to - Cuts.MIN_REST
		box[axis[0]] = low
		box[axis[1]] = high - low


## Take `area` over storeys base..base+floors out of the building: one cut-out in every
## part it meets. Returns the id of the biggest, or 0 when it meets none.
static func carve(plan: BlockPlan, area: Rect2, base: int, floors: int, roof: StringName, neat: bool) -> int:
	var found := 0
	var biggest := 0.0
	var pieces := Cuts.pieces(plan, area, base, floors)
	for id: int in pieces:
		var mass := plan.masses[plan.mass_index(id)]
		var box: Dictionary = pieces[id]
		if neat:
			tidy(mass, box)
		if pieces.size() > 1 and (float(box["w"]) < Cuts.MIN_CUT or float(box["d"]) < Cuts.MIN_CUT):
			continue # It only grazes this part.
		box["roof"] = roof
		var next := plan.next_mass_id()
		Cuts.write(mass, next, box)
		var volume := float(box["w"]) * float(box["d"]) * int(box["floors"])
		if volume > biggest:
			biggest = volume
			found = next
	return found


## New values for a cut-out, in plan metres and storeys from the ground.
static func set_cut(plan: BlockPlan, id: int, values: Dictionary, neat: bool) -> bool:
	var found := Cuts.find(plan, id)
	if found.is_empty():
		return false
	var box := Cuts.box_of(found[0], found[1])
	for key: String in ["x", "z", "w", "d", "base", "floors", "roof"]:
		if values.has(key):
			box[key] = values[key]
	if neat:
		tidy(found[0], box)
	Cuts.write(found[0], id, box)
	return true
