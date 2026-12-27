extends RefCounted
## Windows and doors a player puts anywhere on a wall, at any size. Each is one `overrides`
## row of field "opening" on its part's side and storey, anchored in metres like every
## hand-made choice, so it follows resizes, copies and splits of the part.
##
## Wall coordinates: `u` metres along the side from its start (lower X or Z), `y` metres
## above the floor of the storey. Rects are Rect2(u, y, width, height).

const FIELD := "opening"
const MIN_W := 0.4
const MAX_W := 6.0
const MIN_H := 0.4
## Wall kept at either end of a side, and under the top of a storey.
const END := 0.2
const TOP := 0.2
## Under a pitched roof the eaves hang lower than that.
const EAVES := 0.45
## A round tower has eight fixed places a storey, one to each flat of its wall.
const FACET := "f"
## Room for frames and sills between two openings.
const GAP := 0.16
## A bottom edge this low is on the floor: the window has become a door.
const DOOR_SILL := 0.15
## How near a line pulls an opening into it; pull further and it goes where the hand is.
const SNAP := 0.3
const DEFAULT := Vector2(1.0, 1.3)
const DEFAULT_SILL := 0.9


static func rows(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Variant in plan.overrides:
		if BuildDetail.is_usable(row) and str(row["field"]) == FIELD and row["value"] is Dictionary and row.get("state") != BuildDetail.OFF \
				and not (row["value"] as Dictionary).has(FACET):
			out.append(row)
	return out


## The window or door in one flat of a tower's wall, or {}.
static func tower_row(plan: BlockPlan, sid: int, storey: int, facet: int) -> Dictionary:
	for row: Variant in plan.overrides:
		if BuildDetail.is_usable(row) and str(row["field"]) == FIELD and row["value"] is Dictionary and int(row["sid"]) == sid \
				and int(row["storey"]) == storey and int((row["value"] as Dictionary).get(FACET, -1)) == facet:
			return row
	return {}


## Put, resize or (size zero) take away the opening in one place of a tower.
static func set_tower(plan: BlockPlan, sid: int, storey: int, facet: int, size: Vector2, sill: float) -> void:
	var gone := tower_row(plan, sid, storey, facet)
	plan.overrides = plan.overrides.filter(func(row: Variant) -> bool: return not (row is Dictionary and is_same(row, gone)))
	if size.x > 0.0:
		plan.overrides.append(BuildDetail.make(sid, facet >> 1, storey, {"from": BuildDetail.FROM_CENTER}, FIELD,
			{FACET: facet, "w": size.x, "h": size.y, "y": sill}))


static func id_of(row: Dictionary) -> int:
	return int((row["value"] as Dictionary).get("n", 0))


static func find(plan: BlockPlan, id: int) -> Dictionary:
	for row in rows(plan):
		if id_of(row) == id:
			return row
	return {}


## The side a row is on: {sid, dir, storey, frame, length, height, level}, or {}.
static func wall(plan: BlockPlan, sid: int, dir: int, storey: int) -> Dictionary:
	var frame := plan.frame_of(sid)
	if frame.is_empty() or dir < 0 or dir > 3 or storey < 0 or storey >= int(frame["floors"]):
		return {}
	var level := int(frame["base"]) + storey
	var height := plan.level_height(level)
	var under := TOP
	var mass := plan.mass_of(plan.wall_cells(frame, dir, level)[0])
	if not mass.is_empty() and storey == int(frame["floors"]) - 1:
		var kind := StringName(str(plan.look_of(mass).get("roof", mass["roof"]))) if plan.is_styled(mass) else StringName(str(mass["roof"]))
		if kind in BlockPlan.PITCHED:
			under = EAVES
	return {"sid": sid, "dir": dir, "storey": storey, "frame": frame, "level": level,
		"length": BlockPlan.side_length(frame, dir), "height": height, "top": height - under}


## The wall under a picked face, with `u` and `y` of the point; {} on roofs and towers.
static func wall_at(plan: BlockPlan, cell: Vector3i, dir: int, point: Vector3) -> Dictionary:
	if dir < 0 or dir > 3 or plan.in_tower(cell):
		return {}
	var frame := plan.frame_at(cell, dir)
	if frame.is_empty():
		return {}
	var out := wall(plan, int(frame["id"]), dir, cell.y - int(frame["base"]))
	if out.is_empty():
		return {}
	out["u"] = clampf((point.x - float(frame["x"])) if dir % 2 == 0 else (point.z - float(frame["z"])), 0.0, out["length"])
	out["y"] = clampf(point.y - plan.level_base(cell.y), 0.0, out["height"])
	return out


static func rect_of(row: Dictionary, length: float) -> Rect2:
	var value: Dictionary = row["value"]
	var w := float(value.get("w", DEFAULT.x))
	return Rect2(BuildDetail.resolve(row, length) - w * 0.5, float(value.get("y", DEFAULT_SILL)), w, float(value.get("h", DEFAULT.y)))


static func is_door(rect: Rect2) -> bool:
	return rect.position.y < 0.001


## A rect held to sizes an opening can have on this wall; a low sill goes to the floor.
static func tidy(on: Dictionary, rect: Rect2) -> Rect2:
	var room := maxf(float(on["length"]) - END * 2.0, MIN_W)
	var tall := maxf(float(on["top"]), MIN_H)
	var w := clampf(snappedf(rect.size.x, 0.05), MIN_W, minf(MAX_W, room))
	var bottom := maxf(rect.position.y, 0.0)
	var top := clampf(rect.position.y + rect.size.y, bottom + MIN_H, tall)
	bottom = 0.0 if bottom < DOOR_SILL else minf(snappedf(bottom, 0.05), top - MIN_H)
	var u := clampf(rect.get_center().x - w * 0.5, END, maxf(END, float(on["length"]) - END - w))
	return Rect2(u, bottom, w, snappedf(top - bottom, 0.05))


## What an opening must keep clear of on this wall: other openings, the front door, other
## parts, porches and floors that meet the wall.
static func obstacles(plan: BlockPlan, on: Dictionary, skip: int = 0) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var base := plan.level_base(int(on["level"]))
	for row in rows(plan):
		if int(row["sid"]) == int(on["sid"]) and int(row["face"]) == int(on["dir"]) and int(row["storey"]) == int(on["storey"]) and id_of(row) != skip:
			out.append(rect_of(row, on["length"]).grow(GAP * 0.5))
	for mark: Dictionary in BlockPlan.WallMarks().of_wall(plan, on["frame"], on["dir"]):
		var rect: Rect2 = mark["rect"]
		rect.position.y -= base
		# Plain windows the generator made give way to the player's; doors and covers don't.
		if mark["kind"] in [&"door", &"covered"] and rect.end.y > 0.05 and rect.position.y < float(on["height"]) - 0.05:
			out.append(rect)
	return out


static func fits(on: Dictionary, rect: Rect2, blocked: Array[Rect2]) -> bool:
	if rect.position.x < END - 0.001 or rect.end.x > float(on["length"]) - END + 0.001 \
			or rect.position.y < 0.0 or rect.end.y > float(on["top"]) + 0.001:
		return false
	var mine := rect.grow(GAP * 0.5 - 0.001)
	return not blocked.any(func(other: Rect2) -> bool: return other.intersects(mine))


## The free spot nearest to where the hand is, sliding along the wall; size 0 if none.
static func nearest(on: Dictionary, rect: Rect2, blocked: Array[Rect2], reach: float = 2.0) -> Rect2:
	for i in int(reach / 0.05) + 1:
		for side: float in [1.0, -1.0]:
			var moved := Rect2(rect.position + Vector2(side * i * 0.05, 0.0), rect.size)
			if fits(on, moved, blocked):
				return moved
	return Rect2()


## Even by default: pull centre and sill into line with the other openings of this side,
## on any storey, and with the middle of the wall.
static func snapped_rect(plan: BlockPlan, on: Dictionary, rect: Rect2, skip: int = 0) -> Rect2:
	var centres: Array[float] = [float(on["length"]) * 0.5]
	var sills: Array[float] = []
	for row in rows(plan):
		if int(row["sid"]) != int(on["sid"]) or int(row["face"]) != int(on["dir"]) or id_of(row) == skip:
			continue
		var other := rect_of(row, on["length"])
		centres.append(other.get_center().x)
		if int(row["storey"]) == int(on["storey"]):
			sills.append(other.position.y)
	var out := rect
	var best := SNAP
	for at in centres:
		if absf(at - rect.get_center().x) < best:
			best = absf(at - rect.get_center().x)
			out.position.x = at - rect.size.x * 0.5
	best = SNAP * 0.6
	for sill in sills:
		if absf(sill - rect.position.y) < best:
			best = absf(sill - rect.position.y)
			out.position.y = sill
	return out


## The repeats of `proto` towards a wall point: evenly spaced copies from the opening to
## `to` along the wall, `count` set by how far the hand went. Places that are taken are
## left out, so a row never runs over a door, a porch or another window.
static func array_to(on: Dictionary, proto: Rect2, to: float, blocked: Array[Rect2]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var span := to - proto.get_center().x
	var pitch := proto.size.x + clampf(proto.size.x * 0.6, 0.4, 1.2)
	var count := int(floor(absf(span) / pitch + 0.35))
	if count < 1:
		return out
	# Stretched over the distance dragged, never closer than frames allow.
	var step := signf(span) * maxf(proto.size.x + GAP * 2.0, absf(span) / count)
	var taken := blocked.duplicate()
	for i in range(1, count + 1):
		var rect := Rect2(proto.position + Vector2(step * i, 0.0), proto.size)
		if fits(on, rect, taken):
			out.append(rect)
			taken.append(rect.grow(GAP * 0.5))
	return out


static func next_id(plan: BlockPlan) -> int:
	var top := 0
	for row in rows(plan):
		top = maxi(top, id_of(row))
	return top + 1


static func add(plan: BlockPlan, on: Dictionary, rect: Rect2) -> int:
	var id := next_id(plan)
	var row := BuildDetail.make(on["sid"], on["dir"], on["storey"], {}, FIELD, {})
	plan.overrides.append(row)
	_write(row, id, on, rect)
	return id


static func _write(row: Dictionary, id: int, on: Dictionary, rect: Rect2) -> void:
	# Anchored to the end of the wall it is nearest, so the other end can grow freely.
	var length := float(on["length"])
	var centre := rect.get_center().x
	var from := BuildDetail.FROM_CENTER
	var at := centre - length * 0.5
	if absf(at) > BuildDetail.CENTER_REACH:
		from = BuildDetail.FROM_START if at < 0.0 else BuildDetail.FROM_END
		at = centre if at < 0.0 else length - centre
	row["from"] = from
	row["at_m"] = snappedf(at, 0.025)
	row["value"] = {"n": id, "w": snappedf(rect.size.x, 0.05), "h": snappedf(rect.size.y, 0.05), "y": snappedf(rect.position.y, 0.05)}


## Move or resize one opening, also onto another wall of the building.
static func set_rect(plan: BlockPlan, id: int, on: Dictionary, rect: Rect2) -> void:
	var row := find(plan, id)
	if row.is_empty():
		return
	row["sid"] = on["sid"]
	row["face"] = on["dir"]
	row["storey"] = on["storey"]
	_write(row, id, on, rect)


static func remove(plan: BlockPlan, id: int) -> void:
	var gone := find(plan, id)
	plan.overrides = plan.overrides.filter(func(row: Variant) -> bool: return not (row is Dictionary and is_same(row, gone)))


## Every opening by the wall bays it lies on: {face Vector4i: [{id, rect, mine}]}, the rect
## in that bay's wall frame (left to right seen from outside). `mine` marks the bay that
## holds the middle, which draws the joinery.
static func by_bay(plan: BlockPlan) -> Dictionary:
	var out: Dictionary = {}
	if not plan.massed:
		return out
	for row in rows(plan):
		var on := wall(plan, int(row["sid"]), int(row["face"]), int(row["storey"]))
		if on.is_empty():
			continue
		var rect := rect_of(row, on["length"])
		if rect.position.x < -0.001 or rect.end.x > float(on["length"]) + 0.001 or rect.end.y > float(on["height"]) + 0.001:
			continue # The wall got too small; the opening waits.
		var dir := int(on["dir"])
		for cell in plan.wall_cells(on["frame"], dir, on["level"]):
			var bay := plan.bay_on(on["frame"], cell, dir)
			if not plan.has(cell) or not plan.shows_wall(cell, dir) or rect.end.x <= bay.x + 0.001 or rect.position.x >= bay.y - 0.001:
				continue
			var x := rect.position.x - bay.x if dir < 2 else bay.y - rect.end.x
			var key := Vector4i(cell.x, cell.y, cell.z, dir)
			if not out.has(key):
				out[key] = []
			(out[key] as Array).append({"id": id_of(row), "rect": Rect2(x, rect.position.y, rect.size.x, rect.size.y),
				"mine": rect.get_center().x >= bay.x and rect.get_center().x < bay.y})
	return out
