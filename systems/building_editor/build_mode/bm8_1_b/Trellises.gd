extends RefCounted
## Build mode BM8.1: trellises as attachment rows of a block plan (CR-102): the presets,
## what can be set on one, where a click or a drag puts it and what the HUD shows about it.
## TrellisLayout works out the shape, TrellisMesher draws it.
##
## `params` hold height_m, angle_deg (on the ground, on top of the host's quarter turns),
## pattern, spacing_m and top; only what was set is stored.

const Lattice := preload("res://assets/build-mode/climbers/lattice_finishes.gd")
const Platforms := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const WallMarks := preload("res://systems/building_editor/build_mode/bm8_1_b/WallMarks.gd")

const TYPE := "trellis"
const DEPTH := 0.05
const LEAST := 0.4
## Metres from a wall, porch or fence within which a click on the ground means that.
const REACH := 0.6
const FENCE_REACH := 1.0
const GAP := 0.3

const PRESETS: Array[Dictionary] = [
	{"id": &"trellis_wall", "type": TYPE, "label": "Wall trellis", "hint": "Lattice on a wall, or on the open side of a porch or deck.",
		"on": "wall", "width": 1.8, "height": 2.2, "lift": 0.15, "params": {}},
	{"id": &"trellis_fan", "type": TYPE, "label": "Fan trellis", "hint": "Laths that spread out from the foot.",
		"on": "wall", "width": 1.4, "height": 2.0, "lift": 0.15, "params": {"pattern": "fan"}},
	{"id": &"trellis_free", "type": TYPE, "label": "Garden trellis", "hint": "Lattice on posts, anywhere on the lot.",
		"on": "ground", "width": 2.4, "height": 1.9, "lift": 0.0, "params": {}},
	{"id": &"trellis_arch", "type": TYPE, "label": "Arched trellis", "hint": "A garden trellis with a round top.",
		"on": "ground", "width": 1.8, "height": 2.2, "lift": 0.0, "params": {"pattern": "diagonal", "top": "arch"}},
]
const DEFAULTS := {"pattern": "grid", "spacing_m": 0.2, "top": "straight", "height_m": 2.0, "angle_deg": 0.0}
const RANGES := {"width_m": [LEAST, 8.0, 0.1], "height_m": [0.6, 6.0, 0.1], "lift_m": [0.0, 3.0, 0.05],
	"turn_deg": [0.0, 345.0, 15.0], "spacing_m": [0.1, 0.5, 0.01]}
const OPTIONS := {
	"pattern": [["grid", "Square"], ["diagonal", "Diamond"], ["fan", "Fan"], ["ladder", "Ladder"]],
	"top": [["straight", "Straight"], ["arch", "Arched"]],
}
const PROPERTIES: Array = [
	["width_m", "Width", "size", "m"], ["height_m", "Height", "size", "m"], ["lift_m", "Gap below", "size", "m"], ["turn_deg", "Turn", "size", "deg"],
	["pattern", "Pattern", "rails", ""], ["spacing_m", "Lath spacing", "rails", "m"], ["top", "Top", "rails", ""],
]
const SLOTS := {&"infill": "Laths", &"post": "Frame and posts"}


# --- reading a row ------------------------------------------------------------


static func is_mine(row: Variant) -> bool:
	return AttachmentRules.is_usable(row) and str(row["type"]) == TYPE


## One in the garden, whose posts have to know the ground under them.
static func any_on_ground(plan: BlockPlan) -> bool:
	return plan.attachments.any(func(row: Variant) -> bool: return is_mine(row) and row["host"]["kind"] == AttachmentRules.GROUND)


static func preset(id: StringName) -> Dictionary:
	for row in PRESETS:
		if row["id"] == id:
			return row
	return {}


static func preset_of(row: Dictionary) -> Dictionary:
	var found := preset(StringName(str(row.get("preset", ""))))
	return found if not found.is_empty() else PRESETS[0]


static func label_of(row: Dictionary) -> String:
	return str(preset_of(row)["label"])


## A choice as the row has it, else as its preset does. What this build doesn't know reads
## as the usual one and stays stored.
static func param(row: Dictionary, key: String) -> Variant:
	var wanted := preset_of(row)
	var usual: Variant = wanted["height"] if key == "height_m" else (wanted["params"] as Dictionary).get(key, DEFAULTS[key])
	var value: Variant = (row.get("params", {}) as Dictionary).get(key, usual)
	if OPTIONS.has(key):
		return str(value) if _has_option(key, str(value)) else usual
	if not _is_number(value):
		return usual
	if key == "angle_deg":
		return fposmod(float(value), 90.0)
	return clampf(float(value), RANGES[key][0], RANGES[key][1])


static func _has_option(key: String, value: String) -> bool:
	return (OPTIONS[key] as Array).any(func(option: Array) -> bool: return option[0] == value)


static func _is_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


static func width_of(row: Dictionary) -> float:
	var width := float(row["width_m"])
	return clampf(width if width > 0.0 else float(preset_of(row)["width"]), LEAST, RANGES["width_m"][1])


static func lift_of(row: Dictionary) -> float:
	return clampf(float(row.get("lift_m", 0.0)), RANGES["lift_m"][0], RANGES["lift_m"][1])


## Which way a garden trellis faces, clockwise from the front as seen from above.
static func turn_of(row: Dictionary) -> float:
	return posmod(int(row["host"].get("turn", 0)), 4) * 90.0 + float(param(row, "angle_deg"))


static func finish(row: Dictionary, slot: StringName) -> StringName:
	var chosen := StringName(str((row.get("finishes", {}) as Dictionary).get(String(slot), "")))
	return chosen if Lattice.is_key(chosen) else usual_finish(row, slot)


## Without a choice of its own the frame matches the laths.
static func usual_finish(row: Dictionary, slot: StringName) -> StringName:
	return finish(row, &"infill") if slot == &"post" else &"cl_timber_cedar"


# --- changing a row -----------------------------------------------------------


static func set_value(row: Dictionary, key: String, value: Variant) -> bool:
	var params: Dictionary = row["params"]
	if OPTIONS.has(key):
		if not _has_option(key, str(value)):
			return false
		params[key] = str(value)
		return true
	if not RANGES.has(key) or not _is_number(value):
		return false
	var span: Array = RANGES[key]
	match key:
		"turn_deg":
			if str(row["host"]["kind"]) != AttachmentRules.GROUND:
				return false
			var degrees := fposmod(snappedf(float(value), 1.0), 360.0)
			row["host"]["turn"] = int(degrees / 90.0) % 4
			params["angle_deg"] = fposmod(degrees, 90.0)
		"width_m", "lift_m":
			row[key] = snappedf(clampf(float(value), span[0], span[1]), AttachmentRules.SNAP_M)
		_:
			params[key] = snappedf(clampf(float(value), span[0], span[1]), AttachmentRules.SNAP_M)
	return true


static func set_finish(row: Dictionary, slot: String, key: String) -> bool:
	if not SLOTS.has(StringName(slot)):
		return false
	var finishes: Dictionary = row["finishes"]
	if key.is_empty():
		finishes.erase(slot)
	elif Lattice.is_key(StringName(key)):
		finishes[slot] = key
	else:
		return false
	return true


## Another preset: its pattern and top. Size, place, turn and finishes are the player's.
static func wear(row: Dictionary, id: StringName) -> bool:
	if preset(id).is_empty():
		return false
	var kept := {"height_m": param(row, "height_m")}
	var params: Dictionary = row["params"]
	if params.has("angle_deg"):
		kept["angle_deg"] = params["angle_deg"]
	row["preset"] = String(id)
	row["params"] = kept
	return true


static func reset(row: Dictionary, all: bool) -> void:
	row["finishes"] = {}
	if all:
		var params: Dictionary = row["params"]
		row["params"] = {"angle_deg": params["angle_deg"]} if params.has("angle_deg") else {}


## `along` its support as seen from in front, left to right; `out` only on the ground.
static func move(plan: BlockPlan, id: int, along: float, out: float = 0.0) -> bool:
	var row := AttachmentRules.find(plan.attachments, id)
	var shape := plan.platform(id)
	if row.is_empty() or shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return false
	var host: Dictionary = row["host"]
	var way: Vector3 = shape["along"]
	if host["kind"] == AttachmentRules.GROUND:
		var by: Vector3 = way * along + (shape["out"] as Vector3) * out
		host["x_m"] = snappedf(float(host["x_m"]) + by.x, AttachmentRules.SNAP_M)
		host["z_m"] = snappedf(float(host["z_m"]) + by.z, AttachmentRules.SNAP_M)
	else:
		var forth := along if way.x + way.z > 0.0 else -along
		_put(row, shape, float(shape["from"]) + forth, float(shape["to"]) + forth)
	plan.rebuild_cells()
	return true


## Between two metres along the host, held inside it.
static func _put(row: Dictionary, shape: Dictionary, from: float, to: float) -> void:
	var length := float(shape["length"])
	var wide := minf(to - from, length)
	from = clampf(from, 0.0, length - wide)
	Platforms.put(row, length, from, from + wide)


# --- grab points --------------------------------------------------------------


static func handles(shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return out
	var way := Vector2(shape["along"].x, shape["along"].z)
	var face := Vector2(shape["out"].x, shape["out"].z)
	var size: Vector2 = shape["size"]
	var middle := size * 0.5
	_handle(out, shape, "start", &"side", -way, Vector2(-GAP, middle.y))
	_handle(out, shape, "end", &"side", way, Vector2(size.x + GAP, middle.y))
	_handle(out, shape, "height", &"lift", Vector2.ZERO, Vector2(middle.x, size.y + GAP))
	_handle(out, shape, "move", &"move", face, middle)
	if shape["kind"] == AttachmentRules.GROUND:
		_handle(out, shape, "turn", &"access", face, Vector2(size.x + GAP, 0.3))
	else:
		_handle(out, shape, "lift", &"access", Vector2.ZERO, Vector2(middle.x, 0.1))
	return out


static func _handle(out: Array[Dictionary], shape: Dictionary, edit: String, kind: StringName, way: Vector2, uv: Vector2) -> void:
	var at: Vector3 = (shape["frame"] as Transform3D) * Vector3(uv.x, uv.y, 0.1)
	out.append({"key": StringName("platform_" + edit), "kind": kind, "edit": edit, "dir": -1, "out": way, "at": at, "hidden": false})


## A drag in whole steps, so not every pixel makes a new trial.
static func settled(shape: Dictionary, op: Dictionary) -> Dictionary:
	var out := op.duplicate()
	var step := 0.05 if float(op["step"]) < BlockMass.STEP else 0.1
	match str(op["edit"]):
		"move":
			out["by"] = (op["by"] as Vector2).snapped(Vector2.ONE * step)
			var wall: Dictionary = op.get("wall", {})
			if not wall.is_empty() and (shape["kind"] != AttachmentRules.WALL
					or [wall["dir"], (wall["cell"] as Vector3i).y] == [shape["dir"], shape["level"]]):
				out.erase("wall")
		"turn":
			# Round the middle: half the width is one radian.
			var degrees := rad_to_deg(float(op["metres"]) / maxf((shape["size"] as Vector2).x * 0.5 + GAP, 0.5))
			out["metres"] = snappedf(degrees, 5.0 if step < 0.1 else 15.0)
		_:
			out["metres"] = snappedf(float(op["metres"]), step)
	return out


## Do one drag; `op` as settled() leaves it, with `shape` as it was.
static func drag(plan: BlockPlan, op: Dictionary, why: Array) -> bool:
	var id := int(op["id"])
	var row := AttachmentRules.find(plan.attachments, id)
	var shape: Dictionary = op["shape"] if op.has("shape") else plan.platform(id)
	if row.is_empty() or shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return false
	var metres := float(op.get("metres", 0.0))
	match str(op["edit"]):
		"start", "end":
			var first := str(op["edit"]) == "start"
			var was := (shape["size"] as Vector2).x
			var wide := clampf(was + metres, LEAST, RANGES["width_m"][1])
			if shape["kind"] != AttachmentRules.GROUND:
				# The other end stays; in metres along the host that may be either one.
				var low: bool = first == (shape["along"].x + shape["along"].z > 0.0)
				var from := maxf(float(shape["to"]) - wide, 0.0) if low else float(shape["from"])
				var to := float(shape["to"]) if low else minf(float(shape["from"]) + wide, float(shape["length"]))
				_put(row, shape, from, to)
				plan.rebuild_cells()
				return true
			row["width_m"] = snappedf(wide, AttachmentRules.SNAP_M)
			return move(plan, id, (wide - was) * (-0.5 if first else 0.5))
		"height":
			set_value(row, "height_m", float(shape["tall"]) + metres)
		"lift":
			set_value(row, "lift_m", lift_of(row) + metres)
		"turn":
			set_value(row, "turn_deg", turn_of(row) + metres)
		"move":
			var wall: Dictionary = op.get("wall", {})
			if wall.is_empty():
				var by: Vector2 = op["by"]
				var there := Vector3(by.x, 0.0, by.y)
				return move(plan, id, there.dot(shape["along"]), there.dot(shape["out"]))
			var fresh := _on_wall(plan, id, preset_of(row), wall["cell"], wall["dir"], wall["point"], width_of(row), why)
			if fresh.is_empty():
				return false
			row["host"] = fresh["host"]
		_:
			return false
	plan.rebuild_cells()
	return true


# --- where a new one goes -----------------------------------------------------


static func _make(id: int, wanted: Dictionary, host: Dictionary, width: float) -> Dictionary:
	var row := AttachmentRules.make(id, TYPE, host, width, DEPTH, wanted["lift"] if host["kind"] == AttachmentRules.WALL else 0.0)
	row["preset"] = String(wanted["id"])
	return row


## A new row for a click, or a drag over `rect` in plan metres. `hit` is what was pressed, as
## BlockBuilder.pick() has it; with `platform` the id of the deck or porch under the pointer
## and `fences` [[a, b], ..] in plan metres.
static func placed(plan: BlockPlan, id: int, wanted: Dictionary, hit: Dictionary, rect: Rect2, why: Array = []) -> Dictionary:
	var spot: Vector3 = hit["point"]
	var point := Vector2(spot.x, spot.z)
	var drawn := maxf(rect.size.x, rect.size.y)
	var clicked := drawn < 0.35
	var width := clampf(float(wanted["width"]) if clicked else drawn, LEAST, RANGES["width_m"][1])
	if not clicked:
		point = rect.get_center()
	if int(hit.get("platform", 0)) != 0:
		return _on_platform(id, wanted, plan.platform(int(hit["platform"])), point, width, why)
	if hit["kind"] == &"block":
		if int(hit["dir"]) >= 4:
			why.append("A trellis goes on a wall, on a porch or in the garden.")
			return {}
		return _on_wall(plan, id, wanted, hit["cell"], hit["dir"], Vector3(point.x, spot.y, point.y), width, why, clicked)
	if str(wanted["on"]) == "wall":
		var edge := _platform_near(plan, point)
		if not edge.is_empty():
			return _on_platform(id, wanted, edge, point, width, why)
		var wall := Platforms.wall_for(plan, {"kind": &"ground"}, Rect2(point, Vector2.ZERO), 0, REACH)
		if not wall.is_empty():
			return _on_wall_of(plan, id, wanted, wall["frame"], wall["dir"], 0, point, width, why, clicked)
	var turn := 1 if rect.size.y > rect.size.x and not clicked else 0
	var row := _make(id, wanted, AttachmentRules.ground_host(point, turn), width)
	if clicked:
		_beside_fence(row, point, hit.get("fences", []))
	return row


static func _platform_near(plan: BlockPlan, point: Vector2) -> Dictionary:
	for shape in plan.platforms():
		if shape["status"] == AttachmentRules.LOST or shape["type"] == "awning" or int(shape["level"]) != 0:
			continue
		for piece in Layout.pieces(shape):
			if (piece["rect"] as Rect2).grow(REACH).has_point(point):
				return shape
	return {}


## On the open side of a deck, porch or balcony that is nearest to the point.
static func _on_platform(id: int, wanted: Dictionary, on: Dictionary, point: Vector2, width: float, why: Array) -> Dictionary:
	var best := {}
	var nearest := INF
	if not on.is_empty() and on["status"] != AttachmentRules.LOST and on["type"] != TYPE:
		for edge in Layout.open_edges(on):
			for run in Layout.closed_runs(on, edge):
				if run.y - run.x < LEAST:
					continue
				var on_edge := clampf(point[int(edge["dir"]) % 2], run.x, run.y)
				# A stretch too short for it only when there is nothing better.
				var away := point.distance_to(Layout.edge_point(edge, on_edge)) + maxf(0.0, minf(width, 1.2) - (run.y - run.x))
				if away < nearest - 0.001:
					nearest = away
					best = {"edge": edge, "run": run}
	if best.is_empty():
		why.append("There is no open side left on it for a trellis.")
		return {}
	var dir := int(best["edge"]["dir"])
	var rect: Rect2 = on["rects"][0]
	var run: Vector2 = best["run"]
	width = minf(width, run.y - run.x)
	var at := clampf(point[dir % 2], run.x + width * 0.5, run.y - width * 0.5) - rect.position[dir % 2]
	var row := _make(id, wanted, AttachmentRules.attachment_host(int(on["id"]), dir, rect.size[dir % 2], at), width)
	if str(Platforms.param(on["row"], "cover")) != "none" and on.has("eaves"):
		# From the floor to the cover.
		row["params"]["height_m"] = snappedf(clampf(float(on["eaves"]) - float(on["y"]), RANGES["height_m"][0], RANGES["height_m"][1]), 0.01)
	return row


static func _on_wall(plan: BlockPlan, id: int, wanted: Dictionary, cell: Vector3i, dir: int, point: Vector3, width: float, why: Array, narrow: bool = false) -> Dictionary:
	if plan.in_tower(cell):
		why.append("A round tower has no straight wall to hold it.")
		return {}
	var frame := plan.frame_at(cell, dir)
	if frame.is_empty():
		why.append("There is no wall for it.")
		return {}
	return _on_wall_of(plan, id, wanted, frame, dir, cell.y, Vector2(point.x, point.z), width, why, narrow)


## With `narrow` it takes the free stretch between two openings when it is too wide for that.
static func _on_wall_of(plan: BlockPlan, id: int, wanted: Dictionary, frame: Dictionary, dir: int, level: int, point: Vector2, width: float, why: Array, narrow: bool = false) -> Dictionary:
	var length := BlockPlan.side_length(frame, dir)
	if length < LEAST:
		why.append("This wall is too short.")
		return {}
	width = minf(width, length)
	var spot := point[dir % 2] - float(frame["x"] if dir % 2 == 0 else frame["z"])
	var free := Vector2(0.0, length)
	if narrow:
		var low := plan.level_base(level) + float(wanted["lift"])
		var high := low + float(wanted["height"])
		for mark in WallMarks.of_wall(plan, frame, dir):
			var rect: Rect2 = mark["rect"]
			if rect.end.y < low + 0.1 or rect.position.y > high - 0.1:
				continue
			if rect.end.x <= spot:
				free.x = maxf(free.x, rect.end.x)
			elif rect.position.x >= spot:
				free.y = minf(free.y, rect.position.x)
			else:
				free = Vector2(0.0, length) # Pointed at an opening: that is left out of it.
				break
		if free.y - free.x < LEAST:
			free = Vector2(0.0, length)
	width = minf(width, floorf((free.y - free.x) * 100.0) / 100.0)
	var at := clampf(spot, free.x + width * 0.5, free.y - width * 0.5)
	return _make(id, wanted, AttachmentRules.wall_host(int(frame["id"]), dir, level - int(frame["base"]), length, at), width)


## A trellis put down next to a fence stands along it.
static func _beside_fence(row: Dictionary, point: Vector2, fences: Array) -> void:
	var nearest := FENCE_REACH
	var width := width_of(row)
	for fence: Array in fences:
		var a: Vector2 = fence[0]
		var b: Vector2 = fence[1]
		var on := Geometry2D.get_closest_point_to_segment(point, a, b)
		var length := a.distance_to(b)
		if length < 0.5 or on.distance_to(point) >= nearest:
			continue
		nearest = on.distance_to(point)
		var way := (b - a) / length
		var side := way.orthogonal()
		if side.dot(point - on) < 0.0:
			side = -side
		if width <= length:
			on = a + way * clampf((on - a).dot(way), width * 0.5, length - width * 0.5)
		var middle := on + side * 0.15
		row["host"]["x_m"] = snappedf(middle.x, AttachmentRules.SNAP_M)
		row["host"]["z_m"] = snappedf(middle.y, AttachmentRules.SNAP_M)
		# Clockwise from the front, (0, -1).
		var degrees := fposmod(snappedf(rad_to_deg(atan2(side.x, -side.y)), 0.1), 360.0)
		row["host"]["turn"] = int(degrees / 90.0) % 4
		row["params"]["angle_deg"] = snappedf(fposmod(degrees, 90.0), 0.1)


## A place for the button without a pointer, and for one that lost its host: the picked
## deck or wall, else a piece of wall without openings, or the lawn before the house.
static func spot_for(plan: BlockPlan, id: int, wanted: Dictionary, near: Dictionary, part: int, on: int, width: float, why: Array) -> Dictionary:
	var platform := plan.platform(on)
	if not platform.is_empty() and platform["type"] != TYPE and platform["status"] != AttachmentRules.LOST:
		var middle := (float(platform["from"]) + float(platform["to"])) * 0.5
		var front := Layout.area_of(platform, middle, middle, platform["depth"], platform["depth"])
		return _on_platform(id, wanted, platform, front.position, width, why)
	if str(wanted["on"]) == "ground" and near.is_empty():
		var bounds := plan.bounds()
		return _make(id, wanted, AttachmentRules.ground_host(Vector2(bounds.end.x + 1.5, bounds.get_center().y), 1), width)
	if not near.is_empty() and int(near.get("face", -1)) in range(4):
		var key := plan.face_of(near)
		var cell := Vector3i(key.x, key.y, key.z)
		if key.y >= 0 and not plan.in_tower(cell):
			return _quiet_spot(plan, id, wanted, [[plan.frame_at(cell, key.w), key.w, key.y]], width, why)
	var walls: Array = []
	for mass in plan.masses:
		if mass["shape"] == "tower" or int(mass["base"]) > 0:
			continue
		var frame := plan.frame_of(int(mass["id"]))
		for dir: int in [0, 1, 3, 2]:
			if int(mass["id"]) == part:
				walls.insert(mini(walls.size(), [0, 1, 3, 2].find(dir)), [frame, dir, 0])
			else:
				walls.append([frame, dir, 0])
	return _quiet_spot(plan, id, wanted, walls, width, why)


## The place along these walls [frame, dir, level] where openings take least of the lattice.
static func _quiet_spot(plan: BlockPlan, id: int, wanted: Dictionary, walls: Array, width: float, why: Array) -> Dictionary:
	var best := {}
	var least := INF
	for wall: Array in walls:
		var frame: Dictionary = wall[0]
		var dir: int = wall[1]
		if frame.is_empty() or BlockPlan.side_length(frame, dir) < LEAST:
			continue
		var length := BlockPlan.side_length(frame, dir)
		var wide := minf(width, length)
		var base := plan.level_base(int(wall[2])) + float(wanted["lift"])
		var holes := WallMarks.of_wall(plan, frame, dir)
		var steps := maxi(1, roundi((length - wide) / 0.25))
		for i in steps + 1:
			var from := (length - wide) * i / steps
			var room := Rect2(from, base, wide, float(wanted["height"]))
			# The middle of a free stretch rather than its end.
			var taken := absf(from + wide * 0.5 - length * 0.5) * 0.001
			for hole in holes:
				taken += (hole["rect"] as Rect2).intersection(room).get_area()
			if taken < least - 0.0001:
				least = taken
				best = _make(id, wanted, AttachmentRules.wall_host(int(frame["id"]), dir, int(wall[2]) - int(frame["base"]), length, from + wide * 0.5), wide)
	if best.is_empty():
		why.append("There is no wall for it. Put it in the garden instead.")
	return best


static func rehost(plan: BlockPlan, row: Dictionary, near: Dictionary, part: int, why: Array) -> bool:
	var fresh := spot_for(plan, int(row["id"]), preset_of(row), near, part, 0, width_of(row), why)
	if fresh.is_empty():
		return false
	row["host"] = fresh["host"]
	return true


# --- for the HUD --------------------------------------------------------------


static func info(shape: Dictionary) -> Dictionary:
	var row: Dictionary = shape["row"]
	return {"area_m2": float(shape.get("area", 0.0)), "lift_m": lift_of(row), "rise_m": 0.0,
		"properties": _properties(row, shape), "slots": _slots(row)}


static func _properties(row: Dictionary, shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var wanted := preset_of(row)
	var lost: bool = shape["status"] == AttachmentRules.LOST
	var fan: bool = param(row, "pattern") == "fan"
	var usual := {"width_m": wanted["width"], "height_m": wanted["height"], "lift_m": wanted["lift"], "turn_deg": 0.0}
	for item: Array in PROPERTIES:
		var id: String = item[0]
		if id == "turn_deg" and shape["kind"] != AttachmentRules.GROUND:
			continue
		var value: Variant
		match id:
			"width_m":
				value = width_of(row) if lost else (shape["size"] as Vector2).x
			"height_m":
				value = float(param(row, id)) if lost else float(shape["tall"])
			"lift_m":
				value = lift_of(row)
			"turn_deg":
				value = turn_of(row)
			_:
				value = param(row, id)
		var why := "Move it to another place first." if lost else ""
		if why.is_empty() and fan and id == "top":
			why = "A fan has its own outline."
		var one := {"id": id, "label": item[1], "group": item[2], "unit": item[3], "kind": &"select", "min": 0.0, "max": 0.0, "step": 0.0,
			"value": value, "enabled": why.is_empty(), "why": why, "options": [],
			"default": usual[id] if usual.has(id) else (wanted["params"] as Dictionary).get(id, DEFAULTS[id])}
		if OPTIONS.has(id):
			for option: Array in OPTIONS[id]:
				(one["options"] as Array).append({"id": option[0], "label": option[1]})
		else:
			var span: Array = RANGES[id]
			one.merge({"kind": &"slider", "min": span[0], "max": span[1], "step": span[2]}, true)
			if id == "width_m" and float(shape["length"]) > LEAST and shape["kind"] != AttachmentRules.GROUND:
				one["max"] = minf(span[1], float(shape["length"]))
			elif id == "height_m" and float(shape.get("room", 0.0)) > float(span[0]):
				one["max"] = minf(span[1], float(shape["room"]))
		out.append(one)
	return out


static func _slots(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot: StringName in SLOTS:
		out.append({"id": slot, "label": SLOTS[slot], "value": finish(row, slot), "chosen": (row["finishes"] as Dictionary).has(String(slot)),
			"default": usual_finish(row, slot), "used": true, "choices": Lattice.ids()})
	return out
