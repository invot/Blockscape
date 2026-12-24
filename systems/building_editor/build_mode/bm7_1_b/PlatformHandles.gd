extends RefCounted
## Build mode BM7.1: the grab points of a selected deck, porch or balcony, what a drag of
## one does to it, and which one a ray meets. BlockBuilder draws, picks and runs the trial.
##
## A handle is as in PartHandles, {key, kind, dir, out, at}, with `edit`: depth, back,
## start, end, lift, access or move.

const Rules := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Edits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")
const Trellises := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")
const GAP := 0.35
const LIFT_STEP := 0.05
const LIFT_FINE := 0.02
## The gesture the HUD hears of for each kind of drag.
const GESTURES := {"lift": &"attach_lift", "access": &"attach_access", "move": &"attach_move"}


static func of_shape(plan: BlockPlan, shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return out
	if shape["type"] == Trellises.TYPE:
		return Trellises.handles(shape)
	var dir: int = shape["dir"]
	var way := Vector2(BlockPlan.DIRS[dir])
	var aside := Vector2(absf(way.y), absf(way.x))
	var y := float(shape["y"]) + 0.35
	var middle := (float(shape["from"]) + float(shape["to"])) * 0.5
	var depth := float(shape["depth"])
	var loggia: bool = shape["type"] == "loggia"
	var wraps: Array = shape["wraps"]
	var free: bool = shape["kind"] in [AttachmentRules.GROUND, AttachmentRules.ROOF]
	_add(out, "depth", &"side", dir, way, _point(shape, middle, depth + (GAP if not loggia else 0.0)), y)
	if free:
		_add(out, "back", &"side", (dir + 2) % 4, -way, _point(shape, middle, -GAP), y)
	for i in 2:
		var edit: String = ["start", "end"][i]
		var side := -aside if i == 0 else aside
		if wraps[i] > 0.0:
			var across := -depth * 0.5 if i == 0 else float(shape["length"]) + depth * 0.5
			_add(out, edit, &"side", (dir + 2) % 4, -way, _point(shape, across, -float(wraps[i]) - GAP), y)
		else:
			var at: float = float(shape["from"]) - GAP if i == 0 else float(shape["to"]) + GAP
			_add(out, edit, &"side", [3, 0][dir % 2] if i == 0 else [1, 2][dir % 2], side, _point(shape, at, depth * 0.5), y)
	var top := float(shape.get("eaves", float(shape["y"]) + 1.1)) + 0.9
	var centre := _point(shape, middle, depth * 0.5)
	_add(out, "move", &"move", -1, Vector2.ZERO, centre, top)
	if not loggia:
		_add(out, "lift", &"lift", BlockPlan.DIR_UP, Vector2.ZERO, centre, top + 0.9)
	var access: Dictionary = shape["access"]
	if access.has("edge") and access.get("kind") != &"level":
		var edge: Dictionary = access["edge"]
		var at := Layout.edge_point(edge, access["at"], -minf(float(access.get("run_m", 0.6)) * 0.5, 1.2))
		var along := Vector2(1, 0) if int(edge["dir"]) % 2 == 0 else Vector2(0, 1)
		_add(out, "access", &"access", int(edge["dir"]), along, at, Layout.tier_y(shape, edge["tier"]) + 0.5)
	return out


static func _point(shape: Dictionary, along: float, off: float) -> Vector2:
	return Layout.area_of(shape, along, along, off, off).position


static func _add(out: Array[Dictionary], edit: String, kind: StringName, dir: int, way: Vector2, at: Vector2, y: float) -> void:
	out.append({"key": StringName("platform_" + edit), "kind": kind, "edit": edit, "dir": dir, "out": way, "at": Vector3(at.x, y, at.y), "hidden": false})


## The same drag in whole steps, so the pointer can move without a new trial for every pixel.
static func settled(shape: Dictionary, op: Dictionary) -> Dictionary:
	if shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return op
	if shape["type"] == Trellises.TYPE:
		return Trellises.settled(shape, op)
	var out := op.duplicate()
	var step := float(op["step"])
	var edit := str(op["edit"])
	var stands := 0.0
	match edit:
		"depth", "back":
			stands = shape["depth"]
		"start":
			stands = shape["wraps"][0] if float(shape["wraps"][0]) > 0.0 else -float(shape["from"])
		"end":
			stands = shape["wraps"][1] if float(shape["wraps"][1]) > 0.0 else float(shape["to"])
		"lift":
			stands = shape["row"]["lift_m"]
			step = LIFT_FINE if step < BlockMass.STEP else LIFT_STEP
		"move":
			var wall: Dictionary = op.get("wall", {})
			if not wall.is_empty() and [wall["dir"], (wall["cell"] as Vector3i).y] == [shape["dir"], shape["level"]]:
				out.erase("wall")
			if not out.has("wall"):
				var by: Vector2 = op["by"]
				var axis := int(shape["dir"]) % 2
				var from := float(shape["from"]) if shape["kind"] in [AttachmentRules.WALL, AttachmentRules.ATTACHMENT] else 0.0
				var steps := Vector2.ZERO
				steps[axis] = snappedf(from + by[axis], step) - from
				steps[1 - axis] = snappedf(by[1 - axis], step)
				out["by"] = steps
			return out
		_:
			return out
	out["metres"] = snappedf(stands + float(op["metres"]), step) - stands
	return out


## Do one drag on a trial: `op` is {id, edit, metres, step} with `by` (plan metres) and
## maybe `wall` ({cell, dir} under the pointer) for a move, and `shape` when it is known.
static func apply(plan: BlockPlan, op: Dictionary, why: Array) -> bool:
	var row := AttachmentRules.find(plan.attachments, int(op["id"]))
	var shape: Dictionary = op["shape"] if op.has("shape") else plan.platform(int(op["id"]))
	if row.is_empty() or shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return false
	if shape["type"] == Trellises.TYPE:
		return Trellises.drag(plan, op, why)
	var step := float(op["step"])
	var metres := float(op.get("metres", 0.0))
	var edit := str(op["edit"])
	var depth := float(shape["depth"])
	match edit:
		"depth", "back":
			var next := clampf(snappedf(depth + metres, step), Rules.RANGES["depth_m"][0], Rules.RANGES["depth_m"][1])
			if not Edits.set_values(plan, int(op["id"]), {"depth_m": next}):
				return false
			if shape["kind"] in [AttachmentRules.GROUND, AttachmentRules.ROOF]:
				# The opposite edge stays where it is.
				return Edits.move(plan, int(op["id"]), 0.0, (next - depth) * (0.5 if edit == "depth" else -0.5))
			return true
		"start", "end":
			return _side(plan, row, shape, edit == "start", metres, step)
		"lift":
			var fine := LIFT_FINE if step < BlockMass.STEP else LIFT_STEP
			return Edits.set_values(plan, int(op["id"]), {"lift_m": snappedf(float(row["lift_m"]) + metres, fine)})
		"access":
			return _access(plan, row, shape, metres)
		"move":
			return _move(plan, row, shape, op, step, why)
	return false


static func _side(plan: BlockPlan, row: Dictionary, shape: Dictionary, first: bool, metres: float, step: float) -> bool:
	var id := int(row["id"])
	var host: Dictionary = row["host"]
	var from := float(shape["from"])
	var to := float(shape["to"])
	var length := float(shape["length"])
	var key: String = Rules.WRAP_KEYS[0 if first else 1]
	if float(shape["wraps"][0 if first else 1]) > 0.0:
		var wrap := snappedf(float(shape["wraps"][0 if first else 1]) + metres, step)
		return Edits.set_values(plan, id, {key: wrap})
	if first:
		from = snappedf(from - metres, step)
	else:
		to = snappedf(to + metres, step)
	if shape["type"] == "loggia":
		return Edits.set_values(plan, id, {"width_m": to - from})
	if shape["kind"] in [AttachmentRules.GROUND, AttachmentRules.ROOF]:
		var width := clampf(to - from, 1.0, Rules.RANGES["width_m"][1])
		var grown := width - (float(shape["to"]) - float(shape["from"]))
		return Edits.set_values(plan, id, {"width_m": width}) and Edits.move(plan, id, grown * (-0.5 if first else 0.5), 0.0)
	var past := -from if first else to - length
	if past >= 0.5 and shape["kind"] == AttachmentRules.WALL and not plan.frame_of(int(host["sid"])).get("cut", false):
		host[key] = past # Pulled past the corner, it goes round it.
	from = clampf(from, 0.0, to - 1.0) if first else from
	to = clampf(to, from + 1.0, length) if not first else to
	(row["params"] as Dictionary)["full_width"] = false
	Rules.put(row, length, from, to)
	plan.rebuild_cells()
	return true


static func _access(plan: BlockPlan, row: Dictionary, shape: Dictionary, metres: float) -> bool:
	var access: Dictionary = shape["access"]
	if not access.has("edge"):
		return false
	var edge: Dictionary = access["edge"]
	var dir: int = shape["dir"]
	var side := "front"
	if int(edge["dir"]) != dir:
		side = "start" if int(edge["dir"]) == (3 if dir % 2 == 0 else 0) else "end"
	return Edits.set_values(plan, int(row["id"]), {"connection_side": side,
		"connection_at": clampf((float(access["at"]) + metres - float(edge["from"])) / (float(edge["to"]) - float(edge["from"])), 0.0, 1.0)})


static func _move(plan: BlockPlan, row: Dictionary, shape: Dictionary, op: Dictionary, step: float, why: Array) -> bool:
	var by: Vector2 = op["by"]
	var axis := int(shape["dir"]) % 2
	var along := by[axis]
	if shape["kind"] in [AttachmentRules.WALL, AttachmentRules.ATTACHMENT]:
		along = snappedf(float(shape["from"]) + along, step) - float(shape["from"])
	else:
		along = snappedf(along, step)
	var wall: Dictionary = op.get("wall", {})
	if shape["kind"] == AttachmentRules.WALL and shape["type"] != "loggia" and not wall.is_empty() \
			and [wall["dir"], (wall["cell"] as Vector3i).y] != [shape["dir"], shape["level"]]:
		return _to_wall(plan, row, shape, wall, step, why)
	return Edits.move(plan, int(row["id"]), along, snappedf(by[1 - axis] * Layout.way_of(shape["dir"]), step))


## Carried over to another wall, in the middle under the pointer.
static func _to_wall(plan: BlockPlan, row: Dictionary, shape: Dictionary, wall: Dictionary, step: float, why: Array) -> bool:
	var cell: Vector3i = wall["cell"]
	var frame := plan.frame_at(cell, wall["dir"])
	if frame.is_empty() or plan.in_tower(cell):
		return false
	if row["type"] == "balcony" and cell.y == 0:
		why.append("A balcony goes on an upper floor.")
		return false
	var dir: int = wall["dir"]
	var length := BlockPlan.side_length(frame, dir)
	var half := minf(Rules.width_of(row) if bool(Rules.param(row, "full_width")) else float(shape["to"]) - float(shape["from"]), length) * 0.5
	var at := float((wall["point"] as Vector3).x - float(frame["x"]) if dir % 2 == 0 else (wall["point"] as Vector3).z - float(frame["z"]))
	at = clampf(snappedf(at - half, step) + half, half, length - half)
	var host := AttachmentRules.wall_host(int(frame["id"]), dir, cell.y - int(frame["base"]), length, at)
	for key in Rules.WRAP_KEYS:
		if row["host"].has(key):
			host[key] = row["host"][key]
	row["host"] = host
	plan.rebuild_cells()
	return true


# --- picking ------------------------------------------------------------------


## The attachment a ray in plan space meets first: {id, point, distance} or {}.
static func hit(plan: BlockPlan, origin: Vector3, direction: Vector3) -> Dictionary:
	var best: Dictionary = {}
	for shape in plan.platforms():
		for box in _boxes(shape):
			var at: Variant = box.intersects_ray(origin, direction)
			if at == null:
				continue
			var away := origin.distance_to(at)
			if best.is_empty() or away < float(best["distance"]):
				best = {"id": shape["id"], "point": at, "distance": away}
	for shape in plan.trellises():
		if shape["status"] == AttachmentRules.LOST:
			continue
		var back := (shape["frame"] as Transform3D).affine_inverse()
		var at: Variant = AABB(Vector3(0, 0, -0.1), Vector3(shape["size"].x, shape["size"].y, 0.14)).intersects_ray(back * origin, back.basis * direction)
		if at == null:
			continue
		var point: Vector3 = (shape["frame"] as Transform3D) * (at as Vector3)
		var away := origin.distance_to(point)
		if best.is_empty() or away < float(best["distance"]):
			best = {"id": shape["id"], "point": point, "distance": away}
	return best


static func _boxes(shape: Dictionary) -> Array[AABB]:
	var out: Array[AABB] = []
	if shape["status"] == AttachmentRules.LOST:
		return out
	for piece in Layout.pieces(shape):
		var y := Layout.tier_y(shape, piece["tier"])
		if shape["type"] != "awning":
			out.append(_box(piece["rect"], y - 0.3, y + 0.03))
		if str(Rules.param(shape["row"], "cover")) != "none" and shape.has("eaves"):
			out.append(_box(piece["rect"], shape["eaves"], float(shape["eaves"]) + 0.45))
	for rail: Dictionary in shape["rails"]:
		var a := Layout.edge_point(rail["edge"], rail["from"], 0.1)
		var b := Layout.edge_point(rail["edge"], rail["to"], 0.0)
		out.append(_box(Rect2(a, b - a).abs(), rail["y"], float(rail["y"]) + float(rail["height"])))
	for post: Dictionary in shape["posts"]:
		out.append(_box(Rect2(post["at"], Vector2.ZERO).grow(0.1), post["foot"], post["top"]))
	var access: Dictionary = shape["access"]
	if access.has("area"):
		# Rather flat, so the lawn in front of the steps can still be clicked.
		out.append(_box(access["area"], access["foot"], float(access["foot"]) + minf(float(access["rise_m"]) * 0.5, 1.2)))
	return out


static func _box(rect: Rect2, low: float, high: float) -> AABB:
	return AABB(Vector3(rect.position.x, low, rect.position.y), Vector3(rect.size.x, maxf(high - low, 0.01), rect.size.y))
