extends RefCounted
## Build mode BM9.1: one finish for everything that wears another one now, and what a style
## choice would touch before it is made. Works on a trial plan, like BlockChoices.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")


## Every section and hand-set bay whose `field` shows `like` gets `value`. Locked ones stay.
static func choose(plan: BlockPlan, field: StringName, value: Variant, like: Variant) -> bool:
	var next := str(value)
	var done := false
	for mass in plan.masses:
		if not plan.is_styled(mass) or not field in Styles.PART_FIELDS:
			continue
		var look := plan.look_of(mass)
		if str(look[field]) == str(like) and look["states"][field] != BuildDetail.LOCKED and next != str(like):
			_choices().set_part(plan, int(mass["id"]), String(field), next if value is StringName else value, BuildDetail.CUSTOM)
			done = true
	for row: Variant in plan.overrides:
		if BuildDetail.is_usable(row) and int(row["face"]) >= 0 and str(row["field"]) == String(field) and str(row["value"]) == str(like) \
				and row["state"] == BuildDetail.CUSTOM and next != str(like):
			row["value"] = next if value is StringName else value
			done = true
	if done:
		plan.rebuild_cells()
	return done


## Loaded late: BlockChoices uses this file.
static func _choices() -> GDScript:
	return load("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")


## Which sections and wall bays look different in `after`: {count, labels}.
static func difference(before: BlockPlan, after: BlockPlan, fields: Array) -> Dictionary:
	var labels: Array[String] = []
	for i in before.masses.size():
		var mass := before.masses[i]
		var now := after.mass_index(int(mass["id"]))
		if now < 0 or not after.is_styled(after.masses[now]):
			continue
		var was := before.look_of(mass)
		var look := after.look_of(after.masses[now])
		if fields.any(func(field: Variant) -> bool: return look.has(StringName(str(field))) and str(was.get(StringName(str(field)))) != str(look[StringName(str(field))])):
			labels.append("Section %d" % (i + 1))
	var hand := {}
	for row: Variant in before.overrides:
		if _is_bay(row, fields):
			hand[_key(row)] = str(row["value"])
	for row: Variant in after.overrides:
		if _is_bay(row, fields) and hand.get(_key(row)) != str(row["value"]):
			labels.append(_name(after, row))
		if _is_bay(row, fields):
			hand.erase(_key(row))
	for key: Array in hand:
		labels.append(_name(before, {"sid": key[0], "face": key[1], "storey": key[2]}))
	return {"count": labels.size(), "labels": labels}


static func _is_bay(row: Variant, fields: Array) -> bool:
	return BuildDetail.is_usable(row) and int(row["face"]) in range(4) \
		and fields.any(func(field: Variant) -> bool: return str(field) == str(row["field"]))


static func _key(row: Dictionary) -> Array:
	return [int(row["sid"]), int(row["face"]), int(row["storey"]), str(row["from"]), float(row["at_m"]), str(row["field"])]


static func _name(plan: BlockPlan, row: Dictionary) -> String:
	var wall: String = _choices().FACES[int(row["face"])]
	return "%s, floor %d" % [wall, int(plan.frame_of(int(row["sid"])).get("base", 0)) + int(row["storey"]) + 1]
