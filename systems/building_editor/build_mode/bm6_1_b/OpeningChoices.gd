extends RefCounted
## Build mode BM6.1: what a player does with one selected opening beyond choosing its kind:
## join it with its neighbours, let it down to the floor, put a dormer over it. Every
## function changes the plan it is given (a trial) and says in `why` when it can't.

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const Sets := preload("res://systems/building_editor/build_mode/bm6_1_b/WindowSets.gd")
const Dormers := preload("res://systems/building_editor/build_mode/bm6_1_b/RoofDormers.gd")
const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")

const ACTIONS: Array[StringName] = [
	&"join_windows", &"split_windows", &"lower_opening", &"raise_opening", &"add_dormer", &"remove_dormer",
]
const LOCKED := "This opening is locked. Unlock it to change it."
const LOCKED_SET := "One of these openings is locked. Unlock it to change them."


## Do one action on a trial. False, with the reason, when nothing can be done.
static func apply(plan: BlockPlan, action: StringName, payload: Dictionary, place: Dictionary, why: Array) -> bool:
	plan.to_masses()
	Choices.convert_all(plan)
	var key := plan.face_of(place) if not place.is_empty() and int(place.get("face", 9)) < 4 else BlockPlan.NO_FACE
	if key.y < 0:
		why.append("Select a wall opening first.")
		return false
	var done := false
	match action:
		&"join_windows":
			done = join(plan, key, clampi(int(payload.get("count", payload.get("value", 2))), 2, Sets.MOST), why)
		&"split_windows":
			done = split(plan, key, why)
		&"lower_opening":
			done = lower(plan, key, why)
		&"raise_opening":
			done = raise_up(plan, key, why)
		&"add_dormer":
			done = dormer(plan, key, why)
		&"remove_dormer":
			done = no_dormer(plan, key, why)
	if done:
		plan.rebuild_cells()
	return done


static func _row(plan: BlockPlan, key: Vector4i, field: String) -> Dictionary:
	return plan.placed_at(Sets.cell_of(key), key.w).get(field, {})


static func _any_locked(plan: BlockPlan, keys: Array[Vector4i]) -> bool:
	return keys.any(func(key: Vector4i) -> bool: return _row(plan, key, "detail").get("state") == BuildDetail.LOCKED)


static func _drop(plan: BlockPlan, rows: Array[Dictionary]) -> void:
	Choices.drop_rows(plan, rows)


static func _start_of(keys: Array[Vector4i]) -> Vector4i:
	var first := keys[0]
	for key in keys:
		if key.x + key.z < first.x + first.z:
			first = key
	return first


static func join(plan: BlockPlan, key: Vector4i, count: int, why: Array) -> bool:
	var problem := why_not_join(plan, key, count)
	if not problem.is_empty():
		why.append(problem)
		return false
	var keys := Sets.partners(plan, key, count)
	var door := plan.auto_door()
	var shown: Array[String] = []
	for member in keys:
		shown.append(String(plan.detail_at(Sets.cell_of(member), member.w, door)))
	_take_apart(plan, key)
	for i in keys.size():
		# A window nobody chose keeps the shape it was joined with, whatever is shuffled.
		if _row(plan, keys[i], "detail").is_empty():
			Choices.set_place(plan, keys[i], "detail", shown[i], BuildDetail.CUSTOM)
			plan.overrides[-1]["by"] = "join"
	Choices.set_place(plan, _start_of(keys), "join", count, BuildDetail.CUSTOM)
	return true


static func why_not_join(plan: BlockPlan, key: Vector4i, count: int) -> String:
	var now := plan.set_at(Sets.cell_of(key), key.w)
	if not now.is_empty() and (now["keys"] as Array).size() == count:
		return "These windows are joined already."
	var why: Array = []
	var keys := Sets.partners(plan, key, count, why)
	if keys.is_empty():
		return str(why[0]) if not why.is_empty() else "There is no window beside this one to join."
	return LOCKED_SET if _any_locked(plan, keys) else ""


static func _take_apart(plan: BlockPlan, key: Vector4i) -> void:
	var keys := Sets.members(plan, key)
	var gone: Array[Dictionary] = []
	for member in keys:
		var own := _row(plan, member, "join")
		if not own.is_empty():
			gone.append(own)
		var detail := _row(plan, member, "detail")
		if str(detail.get("by", "")) == "join":
			gone.append(detail)
	_drop(plan, gone)
	plan.rebuild_cells()


static func split(plan: BlockPlan, key: Vector4i, why: Array) -> bool:
	var problem := why_not_split(plan, key)
	if not problem.is_empty():
		why.append(problem)
		return false
	_take_apart(plan, key)
	return true


static func why_not_split(plan: BlockPlan, key: Vector4i) -> String:
	if plan.set_at(Sets.cell_of(key), key.w).is_empty():
		return "This window stands alone."
	return LOCKED_SET if _any_locked(plan, Sets.members(plan, key)) else ""


static func why_not_lower(plan: BlockPlan, key: Vector4i) -> String:
	var keys := Sets.members(plan, key)
	if _any_locked(plan, keys):
		return LOCKED if keys.size() == 1 else LOCKED_SET
	return Sets.why_not_lower(plan, key)


static func lower(plan: BlockPlan, key: Vector4i, why: Array) -> bool:
	var problem := why_not_lower(plan, key)
	if not problem.is_empty():
		why.append(problem)
		return false
	var keys := Sets.members(plan, key).duplicate()
	for member: Vector4i in keys:
		var held := _row(plan, member, "detail")
		var prior := "" if held.is_empty() else str(held["value"])
		var by := str(held.get("by", ""))
		Choices.set_place(plan, member, "detail", "garden_door", BuildDetail.CUSTOM)
		var row: Dictionary = held if not held.is_empty() else plan.overrides[-1]
		row["prior"] = prior
		if not by.is_empty():
			row["by"] = by
	return true


static func why_not_raise(plan: BlockPlan, key: Vector4i) -> String:
	var keys := Sets.members(plan, key)
	if plan.detail_at(Sets.cell_of(key), key.w, plan.auto_door()) != &"garden_door":
		return "This is not a garden door."
	if _any_locked(plan, keys):
		return LOCKED if keys.size() == 1 else LOCKED_SET
	return ""


static func raise_up(plan: BlockPlan, key: Vector4i, why: Array) -> bool:
	var problem := why_not_raise(plan, key)
	if not problem.is_empty():
		why.append(problem)
		return false
	var gone: Array[Dictionary] = []
	for member: Vector4i in Sets.members(plan, key).duplicate():
		var row := _row(plan, member, "detail")
		if row.is_empty():
			continue
		var prior := str(row.get("prior", ""))
		row.erase("prior")
		if prior.is_empty() or prior == "garden_door":
			gone.append(row)
		else:
			row["value"] = prior
	_drop(plan, gone)
	return true


static func _under_roof(plan: BlockPlan, key: Vector4i) -> Vector4i:
	# The dormer belongs to the top storey over the selected wall.
	var mass := plan.mass_of(Sets.cell_of(key))
	return key if mass.is_empty() else Vector4i(key.x, int(mass["base"]) + int(mass["floors"]) - 1, key.z, key.w)


static func why_not_dormer(plan: BlockPlan, key: Vector4i) -> String:
	var top := _under_roof(plan, key)
	if not _row(plan, top, "dormer").is_empty():
		return "There is a dormer here already."
	return Dormers.why_not(plan, top)


static func dormer(plan: BlockPlan, key: Vector4i, why: Array) -> bool:
	var problem := why_not_dormer(plan, key)
	if not problem.is_empty():
		why.append(problem)
		return false
	Choices.set_place(plan, _under_roof(plan, key), "dormer", true, BuildDetail.CUSTOM)
	return true


static func no_dormer(plan: BlockPlan, key: Vector4i, why: Array) -> bool:
	var row := _row(plan, _under_roof(plan, key), "dormer")
	if row.is_empty():
		why.append("There is no dormer of yours here.")
		return false
	_drop(plan, [row] as Array[Dictionary])
	return true


## What the HUD shows for the selected bay; {} without one. An empty reason in `can` means
## the button works.
static func info(plan: BlockPlan, place: Dictionary) -> Dictionary:
	if not plan.massed or place.is_empty() or int(place.get("face", 9)) > 3:
		return {}
	var key := plan.face_of(place)
	if key.y < 0:
		return {}
	var link := plan.link_at(Sets.cell_of(key), key.w)
	var none := no_dormer_here(plan, key)
	return {
		"link_id": int(link.get("id", 0)), "state": str(link.get("state", "")),
		"set": Sets.members(plan, key).size(),
		"can": {
			"join_2": why_not_join(plan, key, 2), "join_3": why_not_join(plan, key, 3), "split": why_not_split(plan, key),
			"lower": why_not_lower(plan, key), "raise": why_not_raise(plan, key),
			"dormer": why_not_dormer(plan, key), "undormer": none,
		},
	}


static func no_dormer_here(plan: BlockPlan, key: Vector4i) -> String:
	return "There is no dormer of yours here." if _row(plan, _under_roof(plan, key), "dormer").is_empty() else ""
