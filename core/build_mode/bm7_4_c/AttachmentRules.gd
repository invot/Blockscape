class_name AttachmentRules
extends RefCounted
## Attachments (CR-102): decks, porches, balconies and the like that the player put on a
## building or beside it. A row holds the player's wish; what fits is worked out from it
## and never written back, so a row outlives a wall that is too short or gone.
##
## Pure functions over plain data, shared by every lane. Places on a wall are measured as
## in BuildDetail (CR-093), and row ids come from the same counter as part ids.
##
## Row: {id, type, host, width_m, depth_m, lift_m, params, finishes}. Unknown keys and rows
## this build can't read are kept as they are.

## Keys in BuildingBlueprint.blocks. Each one is written only when there is something in it.
const KEY := "attachments"
const KEY_CENTS := "attachment_cents"
const KEY_GROUND := "attachment_ground"

const WALL := "wall"
const ROOF := "roof"
const GROUND := "ground"
const ATTACHMENT := "attachment"
const HOSTS: Array[String] = [WALL, ROOF, GROUND, ATTACHMENT]

const OK := &"ok"
const MOVED := &"moved" ## drawn narrower or further along than asked for
const LOST := &"lost"   ## not drawn, not paid for, reported

const ADVISORY := &"advisory"
const BLOCKING := &"blocking"
const CODE_LOST := &"attachment_lost"
const CODE_FIT := &"attachment_fit"

const SNAP_M := 0.01
## Numeric slack at a lot line, as BuildingLotPolicy.BOUNDARY_TOLERANCE_M.
const LOT_TOLERANCE_M := 0.02
## How far from a wall an old record may lie and still belong to it.
const RECORD_REACH_M := 1.5
const MAX_GROUND_CELLS := 20_000
## Material slots of the Studio's records in the words of the exterior finishes.
const SLOT_NAMES := {"deck": "floor", "columns": "post", "brackets": "bracket"}


# --- rows ---------------------------------------------------------------------


static func make(
	id: int, type: String, host: Dictionary, width_m: float, depth_m: float, lift_m: float = 0.0,
	params: Dictionary = {}, finishes: Dictionary = {}
) -> Dictionary:
	return {
		"id": id, "type": type, "host": host.duplicate(true),
		"width_m": snappedf(width_m, SNAP_M), "depth_m": snappedf(depth_m, SNAP_M), "lift_m": snappedf(lift_m, SNAP_M),
		"params": params.duplicate(true), "finishes": finishes.duplicate(true),
	}


## A row the game can work with. A damaged one is left alone and shown nowhere.
static func is_usable(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	var data: Dictionary = row
	for key: String in ["id", "width_m", "depth_m"]:
		if not _is_number(data.get(key)):
			return false
	if int(data["id"]) <= 0 or float(data["width_m"]) < 0.0 or float(data["depth_m"]) < 0.0 \
			or not _is_number(data.get("lift_m", 0.0)) or str(data.get("type", "")).is_empty():
		return false
	return data.get("params", {}) is Dictionary and data.get("finishes", {}) is Dictionary \
		and is_host(data.get("host"))


static func is_host(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var host: Dictionary = value
	for key: Variant in host:
		if str(key).ends_with("_m") and not _is_number(host[key]):
			return false
	var needs: Array[String] = ["sid", "face", "at_m"]
	match str(host.get("kind", "")):
		WALL:
			needs.append("storey")
		ROOF:
			needs.append_array(["storey", "across_m"])
		GROUND:
			needs = ["x_m", "z_m"]
		ATTACHMENT:
			pass
		_:
			return false
	for key in needs:
		if not _is_number(host.get(key)):
			return false
	if host["kind"] == GROUND:
		return _is_number(host.get("turn", 0))
	var most := BuildDetail.FACE_ROOF if host["kind"] == ROOF else 3
	return int(host["face"]) >= 0 and int(host["face"]) <= most \
		and str(host.get("from", BuildDetail.FROM_START)) in [BuildDetail.FROM_START, BuildDetail.FROM_END, BuildDetail.FROM_CENTER]


static func _is_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


static func find(rows: Array, id: int) -> Dictionary:
	for row: Variant in rows:
		if is_usable(row) and int(row["id"]) == id:
			return row
	return {}


## Every number in use, those of damaged rows too, so none is given out twice.
static func ids(rows: Array) -> Array[int]:
	var out: Array[int] = []
	for row: Variant in rows:
		if row is Dictionary and _is_number((row as Dictionary).get("id")):
			out.append(int(row["id"]))
	return out


## A copy of the rows in which this one replaces the row with its id, or comes last.
static func with_row(rows: Array, row: Dictionary) -> Array:
	var out := rows.duplicate(true)
	for i in out.size():
		if out[i] is Dictionary and _is_number(out[i].get("id")) and int(out[i]["id"]) == int(row["id"]):
			out[i] = row.duplicate(true)
			return out
	out.append(row.duplicate(true))
	return out


## The player's own Remove. What stood on it stays, as lost.
static func without(rows: Array, id: int) -> Array:
	return rows.duplicate(true).filter(func(row: Variant) -> bool:
		return not (row is Dictionary and _is_number(row.get("id")) and int(row["id"]) == id))


# --- hosts --------------------------------------------------------------------


## The middle of an attachment `along_m` from the start of a wall `length_m` long.
static func wall_host(sid: int, face: int, storey: int, length_m: float, along_m: float) -> Dictionary:
	var out := {"kind": WALL, "sid": sid, "face": face, "storey": storey}
	out.merge(_anchor(length_m, along_m))
	return out


static func roof_host(sid: int, storey: int, length_m: float, along_m: float, across_m: float) -> Dictionary:
	var out := {"kind": ROOF, "sid": sid, "face": BuildDetail.FACE_ROOF, "storey": storey, "across_m": snappedf(across_m, SNAP_M)}
	out.merge(_anchor(length_m, along_m))
	return out


static func ground_host(middle: Vector2, turn: int = 0) -> Dictionary:
	return {"kind": GROUND, "x_m": snappedf(middle.x, SNAP_M), "z_m": snappedf(middle.y, SNAP_M), "turn": posmod(turn, 4)}


static func attachment_host(id: int, face: int, length_m: float, along_m: float) -> Dictionary:
	var out := {"kind": ATTACHMENT, "sid": id, "face": face}
	out.merge(_anchor(length_m, along_m))
	return out


## The end to follow, as BuildDetail chooses it, but to the centimetre: a dragged porch
## stays where it was let go.
static func _anchor(length_m: float, along_m: float) -> Dictionary:
	var from: String = BuildDetail.anchor(length_m, along_m)["from"]
	var at := along_m
	if from == BuildDetail.FROM_END:
		at = length_m - along_m
	elif from == BuildDetail.FROM_CENTER:
		at = along_m - length_m * 0.5
	return {"from": from, "at_m": snappedf(at, SNAP_M)}


## Where a row sits on a host edge `length_m` long now: {status, at_m, width_m}. A row
## without a width gets `usual_m`. A side that runs on round a corner reaches that corner.
static func fit_on(row: Dictionary, length_m: float, least_m: float, usual_m: float = 0.0) -> Dictionary:
	var host: Dictionary = row["host"]
	var wish := maxf(float(row["width_m"]) if float(row["width_m"]) > 0.0 else usual_m, least_m)
	var at := BuildDetail.resolve(host, length_m)
	if length_m + 0.001 < least_m or length_m <= 0.0:
		return {"status": LOST, "at_m": at, "width_m": 0.0}
	var from := at - wish * 0.5
	var to := at + wish * 0.5
	if float(host.get("wrap_start_m", 0.0)) > 0.0:
		from = 0.0
	if float(host.get("wrap_end_m", 0.0)) > 0.0:
		to = length_m
	var width := clampf(to - from, least_m, length_m)
	var middle := clampf((from + to) * 0.5, width * 0.5, length_m - width * 0.5)
	var same := absf(width - (to - from)) < 0.005 and absf(middle - (from + to) * 0.5) < 0.005
	return {"status": OK if same else MOVED, "at_m": snappedf(middle, SNAP_M), "width_m": snappedf(width, SNAP_M)}


## What stands on a part, a cut-out or an attachment, also by way of another attachment.
static func hosted_by(rows: Array, sid: int) -> Array[int]:
	var out: Array[int] = []
	for row: Variant in rows:
		if is_usable(row) and row["host"]["kind"] in [WALL, ROOF] and int(row["host"]["sid"]) == sid:
			out.append(int(row["id"]))
	# `sid` itself may be an attachment: the numbers are shared, so only one of the two is.
	var next: Array[int] = [sid]
	next.append_array(out)
	while not next.is_empty():
		var on: int = next.pop_back()
		for row: Variant in rows:
			if is_usable(row) and row["host"]["kind"] == ATTACHMENT and int(row["host"]["sid"]) == on \
					and not int(row["id"]) in out and int(row["id"]) != sid:
				out.append(int(row["id"]))
				next.append(int(row["id"]))
	return out


## The rows after the whole plan was shifted. Everything but the ground moves by itself.
static func shifted(rows: Array, by: Vector2) -> Array:
	var out := rows.duplicate(true)
	for row: Variant in out:
		if is_usable(row) and row["host"]["kind"] == GROUND:
			row["host"]["x_m"] = snappedf(float(row["host"]["x_m"]) + by.x, SNAP_M)
			row["host"]["z_m"] = snappedf(float(row["host"]["z_m"]) + by.y, SNAP_M)
	return out


## The numbers copied() gives to the attachments of copied parts, {old id: new id}. What
## grows on them is copied with the same names (CR-103).
static func renamed(rows: Array, sids: Dictionary, first_id: int) -> Dictionary:
	var wanted: Array[int] = []
	for sid: int in sids:
		for id in hosted_by(rows, sid):
			if not id in wanted:
				wanted.append(id)
	wanted.sort()
	var out := {}
	for i in wanted.size():
		out[wanted[i]] = first_id + i
	return out


## New rows for the copies of parts, {old sid: new sid}, numbered from `first_id`.
static func copied(rows: Array, sids: Dictionary, first_id: int) -> Array:
	var made := renamed(rows, sids, first_id)
	var names := sids.duplicate()
	names.merge(made, true)
	var out: Array = []
	for id: int in made:
		var row := find(rows, id).duplicate(true)
		row["id"] = names[id]
		row["host"]["sid"] = names[int(row["host"]["sid"])]
		out.append(row)
	return out


# --- what the player is told --------------------------------------------------


static func lost_issue(row: Dictionary, label: String) -> Dictionary:
	var why := "is gone"
	if (row["host"] as Dictionary)["kind"] == WALL:
		why = "is gone or too short"
	var on: String = {WALL: "wall", ROOF: "roof", ATTACHMENT: "platform"}.get(row["host"]["kind"], "place")
	return {"code": CODE_LOST, "severity": ADVISORY, "target": int(row["id"]),
		"reason": "The %s has nothing to stand on: its %s %s." % [label.to_lower(), on, why],
		"remedy": "Move it to another place or remove it."}


## One issue for each outline {id: world outline} that leaves the lot, in order of id.
static func fit_issues(outlines: Dictionary, lot: PackedVector2Array, labels: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if lot.size() < 3:
		return out
	var keys := outlines.keys()
	keys.sort()
	for id: Variant in keys:
		var past := past_lot(outlines[id], lot)
		if past <= LOT_TOLERANCE_M:
			continue
		out.append({"code": CODE_FIT, "severity": BLOCKING, "target": id, "past_m": past,
			"reason": "The %s reaches %.1f m past the lot line." % [str(labels.get(id, "platform")).to_lower(), maxf(past, 0.1)],
			"remedy": "Make it smaller or move it."})
	return out


## How far an outline reaches out of the lot, 0 when it lies inside.
static func past_lot(outline: PackedVector2Array, lot: PackedVector2Array) -> float:
	var out := 0.0
	if outline.size() < 3 or lot.size() < 3:
		return out
	for piece in Geometry2D.clip_polygons(Geom2D.to_ccw(outline), Geom2D.to_ccw(lot)):
		# The corners of what sticks out may all lie on the line, as over a notch.
		var probes := piece.duplicate()
		var middle := Vector2.ZERO
		for i in piece.size():
			probes.append((piece[i] + piece[(i + 1) % piece.size()]) * 0.5)
			middle += piece[i] / piece.size()
		probes.append(middle)
		for point in probes:
			var nearest := INF
			for i in lot.size():
				nearest = minf(nearest, point.distance_to(Geometry2D.get_closest_point_to_segment(point, lot[i], lot[(i + 1) % lot.size()])))
			out = maxf(out, nearest)
	return out


# --- ground and price ---------------------------------------------------------


## Ground heights around the attachments, relative to the ground floor, in plan metres.
## `sample` answers a height for a Vector2.
static func make_ground(area: Rect2, sample: Callable, step: float = 0.5) -> Dictionary:
	if area.size.x <= 0.0 or area.size.y <= 0.0 or step <= 0.0 or not sample.is_valid():
		return {}
	var from := (area.position / step).floor() * step
	var across := ceili((area.end.x - from.x) / step - 0.0001) + 1
	var along := ceili((area.end.y - from.y) / step - 0.0001) + 1
	if across * along > MAX_GROUND_CELLS:
		return make_ground(area, sample, step * 2.0)
	var heights: Array[float] = []
	for z in along:
		for x in across:
			heights.append(snappedf(float(sample.call(from + Vector2(x, z) * step)), SNAP_M))
	return {"x_m": from.x, "z_m": from.y, "step_m": step, "columns": across, "heights": heights}


## The height at a point; past the edge that of the edge. Flat without a usable grid.
static func ground_at(ground: Variant, point: Vector2) -> float:
	if not is_ground(ground):
		return 0.0
	var grid: Dictionary = ground
	var heights: Array = grid["heights"]
	var columns := int(grid["columns"])
	var rows := heights.size() / columns
	var at := (point - Vector2(float(grid["x_m"]), float(grid["z_m"]))) / float(grid["step_m"])
	at = at.clamp(Vector2.ZERO, Vector2(columns - 1, rows - 1))
	var x := mini(int(at.x), maxi(columns - 2, 0))
	var z := mini(int(at.y), maxi(rows - 2, 0))
	var x1 := mini(x + 1, columns - 1)
	var z1 := mini(z + 1, rows - 1)
	return lerpf(lerpf(float(heights[z * columns + x]), float(heights[z * columns + x1]), at.x - x),
		lerpf(float(heights[z1 * columns + x]), float(heights[z1 * columns + x1]), at.x - x), at.y - z)


static func is_ground(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var grid: Dictionary = value
	for key: String in ["x_m", "z_m", "step_m", "columns"]:
		if not _is_number(grid.get(key)):
			return false
	if float(grid["step_m"]) <= 0.0 or int(grid["columns"]) < 1 or not grid.get("heights") is Array:
		return false
	var heights: Array = grid["heights"]
	return not heights.is_empty() and heights.size() <= MAX_GROUND_CELLS * 2 and heights.size() % int(grid["columns"]) == 0 \
		and heights.all(_is_number)


## What the attachments of a building add to its price, in cents.
static func price_of(blocks: Dictionary) -> int:
	var cents: Variant = blocks.get(KEY_CENTS, 0)
	return maxi(0, int(cents)) if _is_number(cents) and blocks.get(KEY) is Array else 0


# --- the Studio's records -----------------------------------------------------


## Rows for the block copy of a Studio design. `records`: [{storey, record}] with records as
## in DetailPlacement.to_dict(); `walls`: [{sid, face, storey, level, a, b}] in the same plan
## metres, `level` counted from the ground and `storey` within the part. A record without a
## wall comes along on part 0, which never exists: {rows, lost: ids of those}.
static func from_details(records: Array, walls: Array, first_id: int) -> Dictionary:
	var rows: Array = []
	var lost: Array[int] = []
	var id := first_id
	for item: Variant in records:
		if not (item is Dictionary and item.get("record") is Dictionary):
			continue
		var record: Dictionary = item["record"]
		var anchor: Dictionary = record["anchor"] if record.get("anchor") is Dictionary else {}
		var spot: Variant = anchor.get("point")
		if str(record.get("descriptor_id", "")).is_empty() or not (spot is Array and spot.size() == 2 and spot.all(_is_number)):
			continue
		var size: Dictionary = record["size"] if record.get("size") is Dictionary else {}
		var point := Vector2(float(spot[0]), float(spot[1]))
		var width := _positive(size.get("width"))
		var depth := _positive(size.get("depth"))
		var level := int(item.get("storey", 0))
		var host := {}
		if str(anchor.get("kind", "")) == "terrain":
			# The Studio lays these out from the middle of their back edge towards +Z.
			host = ground_host(point + Vector2(0.0, depth * 0.5), 2)
		else:
			host = _nearest_wall(point, level, walls)
			if host.is_empty():
				host = wall_host(0, 0, level, 0.0, 0.0)
				lost.append(id)
		var finishes := {}
		var slots: Dictionary = record["slots"] if record.get("slots") is Dictionary else {}
		for slot: Variant in slots:
			finishes[SLOT_NAMES.get(str(slot), str(slot))] = str(slots[slot])
		var params: Dictionary = record["params"] if record.get("params") is Dictionary else {}
		var lift: Variant = record.get("elevation_offset", 0.0)
		var row := make(id, str(record["descriptor_id"]), host, width, depth, float(lift) if _is_number(lift) else 0.0, params, finishes)
		if record.get("span") is Dictionary and not (record["span"] as Dictionary).is_empty():
			row["span"] = (record["span"] as Dictionary).duplicate(true)
		rows.append(row)
		id += 1
	return {"rows": rows, "lost": lost}


## A size, or 0 for "as the catalog has it".
static func _positive(value: Variant) -> float:
	return maxf(0.0, float(value)) if _is_number(value) else 0.0


static func _nearest_wall(point: Vector2, level: int, walls: Array) -> Dictionary:
	var best := {}
	var reach := RECORD_REACH_M
	for wall: Dictionary in walls:
		if int(wall["level"]) != level:
			continue
		var a: Vector2 = wall["a"]
		var b: Vector2 = wall["b"]
		var on := Geometry2D.get_closest_point_to_segment(point, a, b)
		if on.distance_to(point) < reach:
			reach = on.distance_to(point)
			best = wall_host(int(wall["sid"]), int(wall["face"]), int(wall["storey"]), a.distance_to(b), a.distance_to(on))
	return best
