extends RefCounted
## Build mode BM7.1: decks, porches and balconies in the district: the ground they stand
## on and whether they stay inside the lot. Reads the city, changes only what it is given.

const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Grade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
## Metres of ground kept round everything, for steps and the next small move.
const MARGIN := 4.0
const NEAR := 1.0
const PROBES := 6
const SAME := 0.03
const LEVEL := 0.015


## Plan metres to the world, as LinkWorld.place().
static func place(transform: Transform3D, pivot: Vector2) -> Transform3D:
	return transform * Transform3D(Basis.IDENTITY, Vector3(-pivot.x, 0.0, -pivot.y))


static func has_any(blueprint: BuildingBlueprint) -> bool:
	return blueprint != null and blueprint.blocks.get(AttachmentRules.KEY) is Array \
		and not (blueprint.blocks[AttachmentRules.KEY] as Array).is_empty()


## The plan metres the attachments need to know the ground of.
static func area_of(plan: BlockPlan) -> Rect2:
	var out := plan.bounds()
	for shape in plan.platforms_placed():
		for rect: Rect2 in shape["rects"]:
			out = out.merge(rect)
	return out


static func covers(ground: Dictionary, area: Rect2) -> bool:
	return Grade.Shared.covers(ground, area)


## Take the ground of `at` (plan metres to the world) into the plan.
static func sample(plan: BlockPlan, at: Transform3D) -> void:
	plan.attachment_ground = ground_of(area_of(plan).grow(MARGIN), at)
	plan.place_platforms()


## The heights in a piece of plan metres; {} is level ground.
static func ground_of(area: Rect2, at: Transform3D) -> Dictionary:
	if TerrainService.get_canvas() == null:
		return {}
	var out := AttachmentRules.make_ground(area, func(point: Vector2) -> float:
		var there := at * Vector3(point.x, 0.0, point.y)
		return TerrainService.get_height_at(there.x, there.z) - at.origin.y)
	return {} if (out.get("heights", []) as Array).all(func(height: float) -> bool: return absf(height) < LEVEL) else out


## Whether the ground a plan carries is the ground of this place.
static func matches(plan: BlockPlan, at: Transform3D) -> bool:
	if TerrainService.get_canvas() == null:
		return plan.attachment_ground.is_empty()
	var area := area_of(plan).grow(NEAR)
	if not plan.attachment_ground.is_empty() and not covers(plan.attachment_ground, area):
		return false
	for i in PROBES * PROBES:
		var point := area.position + area.size * Vector2(i % PROBES, i / PROBES) / float(PROBES - 1)
		# The building levels its own ground.
		var cell := plan.cell_at(point)
		if plan.has(Vector3i(cell.x, 0, cell.y)):
			continue
		var there := at * Vector3(point.x, 0.0, point.y)
		if absf(TerrainService.get_height_at(there.x, there.z) - at.origin.y - Layout.ground_at(plan, point)) > SAME:
			return false
	return true


## The building as it stands at `transform`: posts, steps and price follow the ground there.
## The same blueprint when they already do.
static func settled(blueprint: BuildingBlueprint, transform: Transform3D, around: Dictionary = {}) -> BuildingBlueprint:
	return graded(blueprint, transform, around)["blueprint"]


## The building at `transform` with the ground under its platforms levelled:
## {blueprint, cents: what the levelling costs, issues: what forbids it}. Changes nothing;
## PlatformGrade.write() does. `around`, all optional:
## terrain (TerrainService), footprint and pad_y (the house's own pad), lot (outline),
## standing (the blueprint that stands now), moved (it leaves its place), ignore (ids of
## buildings that don't count as neighbours).
static func graded(blueprint: BuildingBlueprint, transform: Transform3D, around: Dictionary = {}) -> Dictionary:
	var out := {"blueprint": blueprint, "cents": 0, "issues": [] as Array[Dictionary]}
	if blueprint == null:
		return out
	var standing := around.get("standing") as BuildingBlueprint
	var old := Grade.record_of(standing)
	if not has_any(blueprint):
		if blueprint.blocks.has(Grade.KEY):
			out["blueprint"] = _with_record(blueprint, {})
		return out
	var plan := BlockPlan.from_dict(blueprint.blocks)
	if plan == null:
		return out
	var at := place(transform, blueprint.footprint_centroid())
	var terrain: Object = around.get("terrain", TerrainService)
	if not Grade.can_cut(terrain):
		if not matches(plan, at):
			sample(plan, at)
			out["blueprint"] = _compiled(plan, blueprint)
		return out
	if not bool(around.get("moved", standing == null)) and Grade.shape_key(plan) == Grade.shape_key(BlockPlan.from_dict(standing.blocks)):
		# It keeps the ground it stands on, whatever was built beside it since.
		var ground: Variant = standing.blocks.get(AttachmentRules.KEY_GROUND, {})
		if ground is Dictionary and ground != plan.attachment_ground and (ground.is_empty() or AttachmentRules.is_ground(ground)):
			plan.attachment_ground = ground
			plan.place_platforms()
			blueprint = _compiled(plan, blueprint)
			out["blueprint"] = blueprint
		if Grade.record_of(blueprint) != old:
			out["blueprint"] = _with_record(blueprint, old)
		return out
	var known := around.duplicate()
	known["record"] = old
	if not known.has("footprint"):
		known["footprint"] = LiveLotQuote.world_footprint(blueprint, transform)
	var before := plan.attachment_ground
	var area := area_of(plan).grow(NEAR)
	var done := Grade.lay(plan, Grade.Place.new(terrain, at, Grade.room_for(plan, area), known), area)
	out["cents"] = done.cents + maxi(0, Grade.bank_cents(plan) - _bank_cents(standing))
	out["issues"] = Grade.issues_of(plan, done)
	var same := before == plan.attachment_ground
	if same and Grade.record_of(blueprint) == done.record:
		return out
	out["blueprint"] = _with_record(blueprint if same else _compiled(plan, blueprint), done.record)
	return out


static func _bank_cents(standing: BuildingBlueprint) -> int:
	if not has_any(standing) or not (standing.blocks.get(AttachmentRules.KEY_GROUND, {}) as Dictionary).has(Grade.BANK):
		return 0
	return Grade.bank_cents(BlockPlan.from_dict(standing.blocks))


static func _compiled(plan: BlockPlan, blueprint: BuildingBlueprint) -> BuildingBlueprint:
	plan.name = blueprint.name
	var made := plan.compile(blueprint.id)
	return made if made != null and made.validate() else blueprint


static func _with_record(blueprint: BuildingBlueprint, record: Dictionary) -> BuildingBlueprint:
	var out := blueprint.duplicate_blueprint()
	if record.is_empty():
		out.blocks.erase(Grade.KEY)
	else:
		out.blocks[Grade.KEY] = record.duplicate(true)
	return out


## {"id:n": world outline} of every floor and way down that has to stay inside the lot.
static func outlines(blueprint: BuildingBlueprint, transform: Transform3D) -> Dictionary:
	return _outlines(BlockPlan.from_dict(blueprint.blocks), place(transform, blueprint.footprint_centroid())) if has_any(blueprint) else {}


static func _outlines(plan: BlockPlan, at: Transform3D) -> Dictionary:
	var out: Dictionary = {}
	if plan == null:
		return out
	for shape in plan.platforms():
		var polygons: Array = shape.get("outlines", [])
		for i in polygons.size():
			var world := PackedVector2Array()
			for point: Vector2 in polygons[i]:
				var there := at * Vector3(point.x, 0.0, point.y)
				world.append(Vector2(there.x, there.z))
			out["%d:%d" % [shape["id"], i]] = world
	return out


## What keeps this building's attachments from being built here: past the lot line, or not
## buildable at all. One issue an attachment and code.
static func lot_issues(blueprint: BuildingBlueprint, transform: Transform3D, lot: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not has_any(blueprint):
		return out
	var plan := BlockPlan.from_dict(blueprint.blocks)
	if plan == null:
		return out
	var worst: Dictionary = {}
	var names: Dictionary = {}
	var all := _outlines(plan, place(transform, blueprint.footprint_centroid()))
	for shape in plan.platforms():
		for i in (shape.get("outlines", []) as Array).size():
			names["%d:%d" % [shape["id"], i]] = shape["label"]
		for issue: Dictionary in shape["issues"]:
			if issue["severity"] == AttachmentRules.BLOCKING:
				out.append(issue.duplicate())
	for issue in AttachmentRules.fit_issues(all, lot, names):
		var id := int(str(issue["target"]).get_slice(":", 0))
		if not worst.has(id) or float(worst[id]["past_m"]) < float(issue["past_m"]):
			issue["target"] = id
			worst[id] = issue
	for id: int in worst:
		out.append(worst[id])
	for issue in out:
		lot_issue(issue)
	return out


## Lot issues name their target; the number stays beside it.
static func lot_issue(issue: Dictionary) -> Dictionary:
	issue["attachment"] = int(issue["target"])
	issue["target"] = StringName(str(issue["target"]))
	return issue


## Floors, rails, steps and doors of every platform in the world, see PlatformWays.rows().
static func ways(blueprint: BuildingBlueprint, transform: Transform3D) -> Array[Dictionary]:
	return PlatformWays.rows(blueprint, transform)
