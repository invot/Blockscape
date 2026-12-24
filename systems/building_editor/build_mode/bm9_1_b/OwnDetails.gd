extends RefCounted
## Build mode BM9.1: whether what the player put round a building stays inside a lot, for quotes,
## moves and new lots. Generated details never count: they give way by themselves.

const Layout := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailLayout.gd")
const Surroundings := Layout.Surroundings


static func has_any(blueprint: BuildingBlueprint) -> bool:
	if blueprint == null:
		return false
	var rows: Variant = blueprint.blocks.get(DetailRules.KEY)
	return rows is Array and (rows as Array).any(func(row: Variant) -> bool: return DetailRules.is_usable(row) and row["state"] != DetailRules.OFF)


## One blocking issue for each that reaches past the line; `target` is its number.
static func lot_issues(blueprint: BuildingBlueprint, transform: Transform3D, line: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if line.size() < 3 or not has_any(blueprint):
		return out
	var plan := BlockPlan.from_dict(blueprint.blocks)
	if plan == null:
		return out
	var lot := Surroundings.flat_of(Surroundings.place(transform, blueprint.footprint_centroid()).affine_inverse()) * line
	for entry in plan.own_details():
		var past := 0.0
		for box: AABB in entry["boxes"]:
			past = maxf(past, Surroundings.past(box, Layout.Catalog.stands(Layout.Catalog.item(entry["item"])), lot))
		if past > 0.0:
			out.append({"code": Surroundings.PAST_LOT, "severity": AttachmentRules.BLOCKING, "target": StringName(str(entry["id"])), "detail": entry["id"], "past_m": past,
				"reason": Surroundings.past_text(str(entry["label"]).to_lower(), past), "remedy": Surroundings.REMEDY})
	return out


## The outlines in the world of what stands on a floor or the ground.
static func outlines(plan: BlockPlan, at: Transform3D) -> Array:
	var out: Array = []
	for entry in plan.own_details():
		if Layout.Catalog.stands(Layout.Catalog.item(entry["item"])):
			for box: AABB in entry["boxes"]:
				out.append(Surroundings.flat_of(at) * Surroundings.corners(Surroundings.foot(box)))
	return out
