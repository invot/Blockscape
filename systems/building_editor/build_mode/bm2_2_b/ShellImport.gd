extends RefCounted
## Build mode BM2.2: a building that was not made of blocks, opened as blocks without
## moving or resizing its openings (audit finding R2). Every door and window gets a bay
## of its own and a row with its exact place and size; everything else follows a family
## the player can change. Rooms, wall thickness and inner walls have no block form.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const FAMILIES := {&"brick": &"brick", &"timber": &"suburban", &"concrete": &"contemporary"}


## `plan` is BlockPlan.outline_of(blueprint). `shipped` is for a design of our own:
## {"family", "rows": {field: value}, "doors_only": its windows are a curtain wall}, and bare walls get the family's windows.
static func dress(plan: BlockPlan, blueprint: BuildingBlueprint, shipped: Dictionary = {}) -> void:
	var holes := _holes(plan, blueprint)
	if shipped.get("doors_only", false):
		holes = holes.filter(func(hole: Dictionary) -> bool: return hole["detail"] == "door")
	plan.faces.clear()
	plan.to_masses()
	plan.cuts = [_cuts(plan, holes, 0), _cuts(plan, holes, 1)]
	plan.seed_value = absi(blueprint.name.hash()) % 997 + 1
	var family: StringName = shipped.get("family", &"")
	if family == &"":
		family = blueprint.style_id if blueprint.style_id in Styles.ids() \
			else (&"commercial" if blueprint.use_tag == &"commercial" else FAMILIES.get(blueprint.facade_material_id, &"cottage") as StringName)
	Choices.set_family(plan, family, {"scope": &"building", "part": 0, "surface": {}})
	plan.facade = blueprint.facade_material_id
	plan.carry = {}
	if blueprint.style_id != &"":
		plan.carry["style_id"] = String(blueprint.style_id)
	if not blueprint.props.is_empty():
		plan.carry["props"] = blueprint.props.duplicate(true)
	Choices.set_part(plan, BuildDetail.SID_BUILDING, "roof", String(plan.roof), BuildDetail.CUSTOM)
	for field: String in shipped.get("rows", {}):
		Choices.set_part(plan, BuildDetail.SID_BUILDING, field, shipped["rows"][field], BuildDetail.CUSTOM)
	if not holes.is_empty() and shipped.is_empty():
		# Only the openings it has: a wall that was plain stays plain.
		Choices.set_part(plan, BuildDetail.SID_BUILDING, "windows", "blank", BuildDetail.CUSTOM)
	plan.rebuild_cells()
	var taken: Dictionary = {}
	for hole in holes:
		var cell: Vector3i = _cell(plan, hole)
		var dir: int = hole["dir"]
		if not plan.has(cell) or not plan.shows_wall(cell, dir):
			continue
		var key := Vector4i(cell.x, cell.y, cell.z, dir)
		# Two openings that touch share a bay; the larger one stays.
		if taken.has(key) and float(taken[key]) >= float(hole["width"]):
			continue
		if taken.has(key):
			Choices.drop_rows(plan, Choices.rows_in(plan, {"scope": &"surface", "part": 0, "surface": plan.place_of(cell, dir)}))
		taken[key] = hole["width"]
		var mass := plan.mass_of(cell)
		var length := BlockPlan.side_length(mass, dir)
		var from_start: float = float(hole["at"]) - float(mass["x"] if dir % 2 == 0 else mass["z"])
		var place := BuildDetail.anchor(length, from_start)
		# To the millimetre: anchor() rounds to where a hand would put it.
		match str(place["from"]):
			BuildDetail.FROM_START:
				place["at_m"] = from_start
			BuildDetail.FROM_END:
				place["at_m"] = length - from_start
			_:
				place["at_m"] = from_start - length * 0.5
		var storey := cell.y - int(mass["base"])
		plan.overrides.append(BuildDetail.make(int(mass["id"]), dir, storey, place, "detail", hole["detail"]))
		plan.overrides.append(BuildDetail.make(int(mass["id"]), dir, storey, place, "size",
			[hole["width"], hole["height"], hole["sill"]]))
		plan.rebuild_cells()


## Openings in outer walls: {level, dir, at (along the axis), across, width, height, sill, detail}.
static func _holes(plan: BlockPlan, blueprint: BuildingBlueprint) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for level in mini(blueprint.floors.size(), BlockPlan.MAX_LEVELS):
		for wall in blueprint.floors[level].walls:
			var along := (wall.end_pt - wall.start_pt).normalized()
			var side := Vector2(along.y, -along.x)
			for opening in wall.openings:
				var point := wall.point_at(float(opening.get("t", 0.5)))
				var inner := plan.cell_at(point - side * 0.3)
				var outer := plan.cell_at(point + side * 0.3)
				var facing := side
				if not plan.has(Vector3i(inner.x, level, inner.y)):
					facing = -side
				elif plan.has(Vector3i(outer.x, level, outer.y)):
					continue # An inner wall.
				var dir := 0
				for i in 4:
					if Vector2(BlockPlan.DIRS[i]).dot(facing) > Vector2(BlockPlan.DIRS[dir]).dot(facing):
						dir = i
				var width := float(opening.get("width", 1.0))
				var height := float(opening.get("height", 1.0))
				var detail := "window"
				if str(opening.get("kind", "")) == "door":
					detail = "door"
				elif level == 0 and width > 1.7 and blueprint.use_tag == &"commercial":
					detail = "shop"
				elif height > 1.8:
					detail = "tall"
				out.append({"level": level, "dir": dir, "at": point.x if dir % 2 == 0 else point.y,
					"across": point.y if dir % 2 == 0 else point.x, "width": width, "height": height,
					"sill": float(opening.get("sill", 0.0)), "detail": detail})
	return out


static func _cell(plan: BlockPlan, hole: Dictionary) -> Vector3i:
	var dir: int = hole["dir"]
	var point := Vector2(hole["at"], hole["across"]) if dir % 2 == 0 else Vector2(hole["across"], hole["at"])
	var column := plan.cell_at(point - Vector2(BlockPlan.DIRS[dir]) * 0.3)
	return Vector3i(column.x, hole["level"], column.y)


## Grid lines along one axis that part neighbours and cross as few openings as possible.
static func _cuts(plan: BlockPlan, holes: Array[Dictionary], axis: int) -> Array:
	var rows: Dictionary = {}
	var all: Array[Vector2] = []
	for hole in holes:
		if int(hole["dir"]) % 2 != axis:
			continue
		var span := Vector2(-0.5, 0.5) * float(hole["width"]) + Vector2.ONE * float(hole["at"])
		all.append(span)
		var row := [hole["dir"], hole["level"], snappedf(hole["across"], 0.25)]
		if not rows.has(row):
			rows[row] = []
		(rows[row] as Array).append(span)
	var lines: Array[float] = []
	for mass in plan.masses:
		var area := BlockMass.area(mass)
		lines.append_array([area.position[axis], area.end[axis]])
	var out: Array = []
	var crossed := func(at: float) -> int:
		return all.filter(func(span: Vector2) -> bool: return at > span.x + 0.01 and at < span.y - 0.01).size()
	for row: Array in rows:
		var spans: Array = rows[row]
		spans.sort()
		for i in spans.size() - 1:
			var low: float = spans[i].y
			var high: float = spans[i + 1].x
			if lines.any(func(at: float) -> bool: return at >= low - 0.01 and at <= high + 0.01):
				continue
			var best := INF
			var least := INF
			var at := ceilf(low / BlockPlan.GRID - 0.01) * BlockPlan.GRID
			while at <= high + 0.01:
				var cost := float(crossed.call(at)) * 100.0 + absf(at - (low + high) * 0.5)
				if cost < least:
					least = cost
					best = at
				at += BlockPlan.GRID
			if best < INF:
				out.append(best)
				lines.append(best)
	# Split what is left into bays of the usual width, beside the openings.
	lines.sort()
	for i in lines.size() - 1:
		var span := lines[i + 1] - lines[i]
		var count := roundi(span / BuildDetail.SLOT)
		var last := lines[i]
		for k in range(1, count):
			var want := snappedf(lines[i] + span * k / count, BlockPlan.GRID)
			for step: float in [0.0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75]:
				var at := want + step
				if crossed.call(at) == 0 and at - last >= 1.0 and lines[i + 1] - at >= 1.0:
					out.append(at)
					last = at
					break
	out.sort()
	return out
