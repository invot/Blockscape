extends RefCounted
## Build mode BM7.1: decks, porches and balconies in the district: the ground they stand
## on and whether they stay inside the lot. Reads the city, changes only what it is given.

const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Grade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
const Own := preload("res://systems/building_editor/build_mode/bm9_1_b/OwnDetails.gd")
const Trellises := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")
## Metres of ground kept round everything, for steps and the next small move.
const MARGIN := 4.0
const NEAR := 1.0
const PROBES := 6
const SAME := 0.03
const LEVEL := 0.015
const RING_M := 0.25
const RINGS_M := 20.0
const TURNS := 32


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
	for row: Variant in plan.attachments:
		# The others hang close to what is in here already.
		if Trellises.is_mine(row) and row["host"]["kind"] == AttachmentRules.GROUND:
			out = out.merge(Rect2(float(row["host"]["x_m"]), float(row["host"]["z_m"]), 0.0, 0.0).grow(Trellises.width_of(row) * 0.5))
	return out


## Whether the ground a building stands on says enough for this plan: a trellis may have
## been put further out than its platforms ever reached.
static func knows(ground: Variant, plan: BlockPlan, standing: BuildingBlueprint) -> bool:
	if not Trellises.any_on_ground(plan):
		return true
	return ground is Dictionary and covers(ground, area_of(plan)) if ground is Dictionary and not (ground as Dictionary).is_empty() \
		else plan.attachments == standing.blocks.get(AttachmentRules.KEY, [])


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
	if not bool(around.get("moved", standing == null)) and Grade.shape_key(plan) == Grade.shape_key(BlockPlan.from_dict(standing.blocks)) \
			and knows(standing.blocks.get(AttachmentRules.KEY_GROUND, {}), plan, standing):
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
	for shape in plan.attached():
		var polygons: Array = shape.get("outlines", [])
		for i in polygons.size():
			var world := PackedVector2Array()
			for point: Vector2 in polygons[i]:
				var there := at * Vector3(point.x, 0.0, point.y)
				world.append(Vector2(there.x, there.z))
			out["%d:%d" % [shape["id"], i]] = world
	return out


## What keeps this building's attachments, and the details the player put there, from being built
## here: past the lot line, or not buildable at all. One issue an attachment or detail and code.
static func lot_issues(blueprint: BuildingBlueprint, transform: Transform3D, lot: PackedVector2Array) -> Array[Dictionary]:
	var out := Own.lot_issues(blueprint, transform, lot)
	if not has_any(blueprint):
		return out
	var plan := BlockPlan.from_dict(blueprint.blocks)
	if plan == null:
		return out
	var theirs := out
	out = [] as Array[Dictionary]
	var worst: Dictionary = {}
	var names: Dictionary = {}
	var all := _outlines(plan, place(transform, blueprint.footprint_centroid()))
	for shape in plan.attached():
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
	out.append_array(theirs)
	return out


## `at`, or the nearest spot to it from which nothing on the building passes the lot line. The
## same when there is none. For a design that is put on a lot, not for one a player placed.
static func inside_lot(blueprint: BuildingBlueprint, at: Transform3D, lot: PackedVector2Array) -> Transform3D:
	if not (has_any(blueprint) or Own.has_any(blueprint)) or lot.size() < 3:
		return at
	var plan := BlockPlan.from_dict(blueprint.blocks)
	if plan == null:
		return at
	var stood := place(at, blueprint.footprint_centroid())
	var outlines: Array = _outlines(plan, stood).values() + Own.outlines(plan, stood)
	if outlines.all(func(outline: PackedVector2Array) -> bool: return AttachmentRules.past_lot(outline, lot) <= AttachmentRules.LOT_TOLERANCE_M):
		return at
	var bounds := plan.bounds()
	var walls := PackedVector2Array()
	for corner in Grade.Layout.corners_of(bounds):
		var there := stood * Vector3(corner.x, 0.0, corner.y)
		walls.append(Vector2(there.x, there.z))
	outlines.append(walls)
	var line := Geom2D.to_ccw(lot)
	var by := Vector2.ZERO
	for turn in 24:
		var most := 0.0
		var back := Vector2.ZERO
		for i in line.size():
			var way := (line[(i + 1) % line.size()] - line[i]).normalized()
			var inward := way.orthogonal()
			if not Geometry2D.is_point_in_polygon((line[i] + line[(i + 1) % line.size()]) * 0.5 + inward * 0.05, line):
				inward = -inward
			for outline: PackedVector2Array in outlines:
				for point in outline:
					var past := -(point + by - line[i]).dot(inward)
					if past > most:
						most = past
						back = inward * (past + 0.02)
		if most <= 0.0:
			break
		by += back
	var fits := _fits_at(outlines, by, line)
	if not fits or Geometry2D.convex_hull(line).size() - 1 < line.size():
		# Its edges are no straight limits where a lot bends inwards, as beside a turning circle.
		var other := _nearest_fit(outlines, line)
		if not fits or (other != Vector2.ZERO and other.length() < by.length()):
			by = other
	return Transform3D(at.basis, at.origin + Vector3(by.x, 0.0, by.y))


static func _fits_at(outlines: Array, by: Vector2, lot: PackedVector2Array) -> bool:
	for outline: PackedVector2Array in outlines:
		if AttachmentRules.past_lot(Transform2D(0.0, by) * outline, lot) > AttachmentRules.LOT_TOLERANCE_M:
			return false
	return true


## The shortest way to a spot where everything is inside, looked for in rings; zero without one.
static func _nearest_fit(outlines: Array, lot: PackedVector2Array) -> Vector2:
	var bounds := Rect2(lot[0], Vector2.ZERO)
	var middle := Vector2.ZERO
	for point in lot:
		bounds = bounds.expand(point)
		middle += point / lot.size()
	var walls: PackedVector2Array = outlines[-1]
	var first := (middle - (walls[0] + walls[2]) * 0.5).angle()
	# What sticks out most rules a spot out soonest.
	var sorted := outlines.duplicate()
	sorted.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return AttachmentRules.past_lot(a, lot) > AttachmentRules.past_lot(b, lot))
	for ring in range(1, ceili(minf(bounds.size.length(), RINGS_M) / RING_M)):
		for turn in TURNS:
			var by := Vector2.from_angle(first + TAU * turn / TURNS) * ring * RING_M
			if _fits_at(sorted, by, lot):
				return by
	return Vector2.ZERO


## Lot issues name their target; the number stays beside it.
static func lot_issue(issue: Dictionary) -> Dictionary:
	issue["attachment"] = int(issue["target"])
	issue["target"] = StringName(str(issue["target"]))
	return issue


## Floors, rails, steps and doors of every platform in the world, see PlatformWays.rows().
static func ways(blueprint: BuildingBlueprint, transform: Transform3D) -> Array[Dictionary]:
	return PlatformWays.rows(blueprint, transform)
