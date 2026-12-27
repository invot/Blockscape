extends RefCounted
## Build mode BM9.1: where the small details of a building go (CR-104). Lists every slot the
## shape offers, decides with DetailRules what fills them, and gives each detail a place where
## it keeps doors, steps, ramps, windows and everything else free. Pure: the same plan gives
## the same details in a preview, in the finished building and after a reload.
##
## Only BlockPlan makes one and keeps it. It reads walls and platforms, never plants() or
## surfaces(): those are cut out round what is found here.
##
## A `wall` is whatever a place is measured from: {kind, sid, face, storey, level, start, line,
## length, base}. Metres run along it from its start, up from its floor and out from it.

const Catalog := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailCatalog.gd")
const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const Platform := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Entrances := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledEntrances.gd")
const Surroundings := preload("res://systems/building_editor/build_mode/bm9_1_b/Surroundings.gd")

const OFF_SLOT := &"off"        ## a slot the player emptied
const DORMANT := &"dormant"     ## its slot is not there now, or has no room
const STEP := 0.1
const ASIDE := 10               ## steps an item of the player's may move: 1 m
const WALK := 12.0              ## kept free in front of a way in
const NEAR_WALL := 3.0
const LOW := 2.1
const WINDOW := 0.3             ## what is closer to the wall than this covers a window
const TOP_LEVEL := 3            ## storeys that get window boxes and shutters by themselves
const PORCH_FLOOR := 0.205
const PORTICO_FLOOR := 0.32
const WALLS: Array[String] = ["Front wall", "Right wall", "Back wall", "Left wall"]

## How many of its slots a role fills at density 1. At the usual density of a half, 2 is all.
const LIGHTS_APART := 2.0
const SHARES := {"door_light": 2.0, "door_side": 1.4, "number": 1.6, "mailbox": 1.4, "menu_board": 1.6, "sign": 1.3, "canopy": 1.5,
	"window_box": 0.8, "shutter": 1.5, "wall_light": 0.6, "planter": 0.7, "seat": 0.5, "table": 1.1, "chair": 2.0, "display": 1.0, "pot": 0.8,
	"vent": 0.9, "service": 1.2, "yard": 0.9, "roof_vent": 1.4}
const REASONS := {&"way": "It would stand in the way to a door.", &"hole": "It would cover a window or a door.",
	&"thing": "Something else stands there.", &"detail": "Another detail is there.", &"root": "A plant grows there."}
const LEAF_CELL := 0.5
const LEAF_OUT := 0.2           ## metres leaves stand out from their wall

var plan: BlockPlan
var rules := {}
var set_id := ""
var door := BlockPlan.NO_FACE
var bays: Array[Dictionary] = []
var slots: Array[Dictionary] = []
## Every detail, the player's first. The generated ones are worked out when somebody asks.
var entries: Array[Dictionary]:
	get:
		_generate()
		return _all
## Those of the player's alone. Plants and price ask for these: what is generated gives way to plants.
var own: Array[Dictionary] = []
var around: Surroundings = null       ## where it stands, null while nobody knows
var kept_off := false                 ## the surroundings kept something generated out of a place
var _all: Array[Dictionary] = []
var _generated := false
var _taken := {}                      ## index into slots -> the row that has it
var _leaves := {}                     ## Vector3i -> [boxes of leaf clusters]
var _by_wall := {}   ## "sid:face:level" -> [bays]
var _boxes: Array[AABB] = []          ## what is in the way, with its kind and whose it is
var _kinds: Array[StringName] = []
var _owners: Array = []
var _floors: Array[Dictionary] = []   ## of entrances and small balconies: {rect, y}
var _fronts := {}    ## "sid:face" of the walls with a front door
var _levels := 0
var _base := PackedFloat64Array()     ## floor of every storey and the top of the last
var _set_colours := {}
var _known := {}     ## what was drawn already: decisions and items for a whole part


func _init(of: BlockPlan, near: Surroundings = null) -> void:
	plan = of
	around = near
	rules = plan.detail_rules
	set_id = str(rules.get("set", ""))
	if set_id.is_empty() or not StringName(set_id) in Decor.collections():
		set_id = Catalog.set_for(plan)
	door = plan.auto_door()
	_levels = plan.level_count()
	for level in _levels + 1:
		_base.append(plan.level_base(level))
	_set_colours = Decor.collection(StringName(set_id)).get("colours", {}).duplicate()
	_set_colours[&"bloom"] = Catalog.bloom_of(plan.seed_value)
	_read_walls()
	_read_things()
	_list_slots()
	_place_own()


# --- walls and places ---------------------------------------------------------


func wall_of(sid: int, face: int, storey: int) -> Dictionary:
	var frame := plan.frame_of(sid)
	if frame.is_empty() or face < 0 or face > 3 or storey < 0 or storey >= int(frame["floors"]) or plan.masses[int(frame["index"])]["shape"] == "tower":
		return {}
	return _wall(frame, face, int(frame["base"]) + storey)


func _wall(frame: Dictionary, dir: int, level: int) -> Dictionary:
	return {"kind": AttachmentRules.WALL, "sid": int(frame["id"]), "face": dir, "storey": level - int(frame["base"]), "level": level,
		"start": float(frame["x"] if dir % 2 == 0 else frame["z"]), "line": Platform.Rules.wall_line(frame, dir),
		"length": BlockPlan.side_length(frame, dir), "base": plan.level_base(level)}


static func point_on(wall: Dictionary, along: float, off: float) -> Vector2:
	var out := Vector2.ZERO
	var axis := int(wall["face"]) % 2
	out[axis] = float(wall["start"]) + along
	out[1 - axis] = float(wall["line"]) + Platform.way_of(wall["face"]) * off
	return out


## (along, off) of a plan point.
static func along_of(wall: Dictionary, point: Vector2) -> Vector2:
	var axis := int(wall["face"]) % 2
	return Vector2(point[axis] - float(wall["start"]), (point[1 - axis] - float(wall["line"])) * Platform.way_of(wall["face"]))


## +x to the right as seen from in front, +z out, as the library draws.
static func pose(wall: Dictionary, along: float, y: float, off: float, turn: float, scale: Vector2) -> Transform3D:
	var way := BlockPlan.DIRS[int(wall["face"])]
	var out := Vector3(way.x, 0.0, way.y)
	var at := point_on(wall, along, off)
	var basis := Basis(Vector3.UP.cross(out), Vector3.UP, out) * Basis(Vector3.UP, deg_to_rad(turn))
	return Transform3D(basis.scaled_local(Vector3(scale.x, scale.y, 1.0)), Vector3(at.x, y, at.y))


## Which way along a wall is right as seen from in front.
static func right_of(face: int) -> float:
	return -1.0 if face < 2 else 1.0


static func box_on(wall: Dictionary, from: float, to: float, low: float, high: float, near: float, far: float) -> AABB:
	var a := point_on(wall, from, near)
	var b := point_on(wall, to, far)
	return AABB(Vector3(a.x, low, a.y), Vector3.ZERO).expand(Vector3(b.x, high, b.y))


func _solid(box: AABB, kind: StringName, key: Variant = null) -> void:
	_boxes.append(box)
	_kinds.append(kind)
	_owners.append(key)


func _read_walls() -> void:
	for mass in plan.masses:
		if mass["shape"] == "tower":
			continue
		var frames: Array[Dictionary] = [plan.frame_of(int(mass["id"]))]
		if mass.has("cuts"):
			for id in BlockPlan.Cuts.ids(mass):
				frames.append(plan.frame_of(id))
		for frame in frames:
			for level in range(int(frame["base"]), int(frame["base"]) + int(frame["floors"])):
				for dir in 4:
					_read_wall(frame, mass, dir, level)
	if door.y == 0 and plan.in_tower(Vector3i(door.x, 0, door.z)):
		var frame := BlockMeshBuilder.wall_frame(plan, Vector2.ZERO, Vector3i(door.x, 0, door.z), door.w)
		var u := BlockMeshBuilder.face_width(plan, Vector3i(door.x, 0, door.z), door.w) * 0.5
		_solid(AABB(frame * Vector3(u - 0.9, -3.0, -0.5), Vector3.ZERO).expand(frame * Vector3(u + 0.9, LOW, WALK)), &"way")


func _read_wall(frame: Dictionary, mass: Dictionary, dir: int, level: int) -> void:
	var wall := _wall(frame, dir, level)
	var there: Array[Dictionary] = []
	for cell in plan.wall_cells(frame, dir, level):
		if not plan.has(cell) or not plan.exposed(cell, dir) or int(plan.frame_at(cell, dir).get("id", 0)) != int(frame["id"]):
			continue
		var span := plan.bay_on(frame, cell, dir)
		var bay := {"wall": wall, "cell": cell, "from": span.x, "to": span.y, "key": Vector4i(cell.x, cell.y, cell.z, dir), "mass": mass,
			"detail": plan.detail_at(cell, dir, door), "kind": &"", "hole": Rect2(), "stood": not plan.stood_on(cell, dir).is_empty()}
		_read_opening(bay)
		there.append(bay)
		bays.append(bay)
	if not there.is_empty():
		_by_wall["%d:%d:%d" % [int(frame["id"]), dir, level]] = there


## `hole` is in metres along the wall and up from the floor of the storey.
func _read_opening(bay: Dictionary) -> void:
	var wall: Dictionary = bay["wall"]
	var dir := int(wall["face"])
	var width := float(bay["to"]) - float(bay["from"])
	var free := plan.free_at(bay["cell"], dir)
	if not free.is_empty():
		for row: Dictionary in free:
			var rect: Rect2 = row["rect"]
			rect.position.x = float(bay["from"]) + rect.position.x if dir < 2 else float(bay["to"]) - rect.end.x
			var floor_y := float(wall["base"])
			var is_way: bool = BlockPlan.Free.is_door(rect)
			_solid(box_on(wall, rect.position.x - 0.12, rect.end.x + 0.12, floor_y + rect.position.y - 0.12,
				floor_y + rect.end.y + 0.15, 0.0, 1.2 if is_way else WINDOW), &"way" if is_way else &"hole", bay["key"])
		return
	var joined := plan.set_at(bay["cell"], dir)
	var hole := Rect2()
	if not joined.is_empty():
		bay["kind"] = &"joined"
		if int(joined["index"]) != 0:
			return
		hole = Rect2(joined["from"], joined["sill"], joined["all"], joined["height"])
		if str(joined["kind"]) == "door":
			bay["kind"] = &"door"
	else:
		var opening := plan.opening_at(bay["cell"], dir, bay["detail"])
		if opening.is_empty():
			return
		hole = Rect2(float(opening.get("at", width * 0.5)) - float(opening["width"]) * 0.5, opening["sill"], opening["width"], opening["height"])
		bay["kind"] = &"door" if str(opening["kind"]) == "door" else &"window"
	var u := hole.get_center().x
	hole.position.x = float(bay["from"]) + hole.position.x if dir < 2 else float(bay["to"]) - hole.end.x
	bay["hole"] = hole
	var look := plan.look_of(bay["mass"])
	var base := float(wall["base"])
	if bay["detail"] == &"shop" and (str(look.get("family", "")) == "industrial" or door.y < 0):
		bay["kind"] = &"door" # A roller door, or the only way in there is.
	if bay["kind"] != &"door":
		_solid(box_on(wall, hole.position.x, hole.end.x, base + hole.position.y, base + hole.end.y, 0.0, WINDOW), &"hole", bay["key"])
		if bay["detail"] == &"shop":
			# Its sign and awning.
			_solid(box_on(wall, bay["from"], bay["to"], base + hole.end.y, base + hole.end.y + 1.0, 0.0, 1.1), &"thing")
		elif bay["detail"] == &"balcony" and not bay["stood"]:
			_read_balcony(bay, look)
		return
	var main: bool = bay["key"] == door or not plan.link_at(bay["cell"], dir).is_empty()
	var far := WALK if main and int(wall["level"]) == 0 and not bay["stood"] else 1.2
	_solid(box_on(wall, hole.position.x - 0.1, hole.end.x + 0.1, base - 3.0 if far == WALK else base, base + maxf(hole.end.y, LOW), 0.0, far), &"way")
	if bay["detail"] == &"door" and not bay["stood"]:
		if int(wall["level"]) == 0:
			_read_entrance(bay, look, u, width)
		else:
			_solid(box_on(wall, hole.position.x - 0.4, hole.end.x + 0.4, base - 0.15, base + 0.9, 0.0, 0.95), &"thing")


func _read_balcony(bay: Dictionary, look: Dictionary) -> void:
	var wall: Dictionary = bay["wall"]
	var modern: bool = str(look.get("family", "")) in ["urban", "contemporary", "industrial"]
	var reach := 1.1 if modern else 0.85
	var from := float(bay["from"]) + 0.2
	var to := float(bay["to"]) - 0.2
	var base := float(wall["base"])
	_solid(box_on(wall, from, to, base - 0.4, base + 0.03, 0.0, reach + 0.05), &"thing")
	_solid(box_on(wall, from, to, base, base + 1.0, reach - 0.06, reach + 0.06), &"thing")
	bay["reach"] = reach
	_floor_piece(wall, from, to, reach, base + 0.04)


func _floor_piece(wall: Dictionary, from: float, to: float, reach: float, y: float) -> void:
	var a := point_on(wall, from, 0.0)
	_floors.append({"rect": Rect2(a, Vector2.ZERO).expand(point_on(wall, to, reach)), "y": y})


## Steps, hood, porch or portico, as StyledEntrances and BlockMeshBuilder draw them.
func _read_entrance(bay: Dictionary, look: Dictionary, u: float, width: float) -> void:
	var wall: Dictionary = bay["wall"]
	var hole: Rect2 = bay["hole"]
	var at := hole.get_center().x
	var w := hole.size.x
	var h := hole.end.y
	var base := float(wall["base"])
	var way := plan.access_at(bay["cell"], wall["face"])
	var kind := &"old"
	var span := Vector2.ZERO
	if not look.is_empty():
		var made := Entrances.shape_at(plan, bay["cell"], {"dir": wall["face"], "width": width}, look, u, w, bay["key"] == door or door.y < 0)
		kind = made["kind"]
		span = made["span"]
		if int(wall["face"]) < 2:
			span += Vector2.ONE * float(bay["from"])
		else:
			span = Vector2(float(bay["to"]) - span.y, float(bay["to"]) - span.x)
	bay["entrance"] = kind
	var storey := plan.level_height(0)
	var steps := w * 0.5 + 0.45
	var out := 0.96
	match kind:
		&"porch":
			var wide: bool = str(look["family"]) != "suburban"
			var reach := Entrances.PORCH_DEPTH if wide else 1.35
			if span.y - span.x > 3.4 and not wide:
				span = Vector2(maxf(span.x, at - 1.9), minf(span.y, at + 1.9))
			var eave := storey - 0.45
			for piece: Vector2 in [Vector2(span.x, at - 0.72), Vector2(at + 0.72, span.y)]:
				_solid(box_on(wall, piece.x, piece.y, base, base + eave, reach - 0.42, reach + 0.12), &"thing")
			if wide:
				for side: float in [span.x + 0.17, span.y - 0.17]:
					_solid(box_on(wall, side - 0.1, side + 0.1, base, base + 1.1, 0.0, reach), &"thing")
			_solid(box_on(wall, span.x - 0.22, span.y + 0.22, base + eave - 0.28, base + storey + 0.42, 0.0, reach + 0.3), &"thing")
			_solid(box_on(wall, span.x, span.y, base - 1.0, base + PORCH_FLOOR - 0.03, 0.0, reach + 0.04), &"thing")
			_floor_piece(wall, span.x, span.y, reach, base + PORCH_FLOOR)
			steps = 0.97
			out = reach + 0.62
		&"portico":
			var half := maxf(1.3, minf(minf(at - span.x, span.y - at), 3.4))
			for side: float in [-1.0, 1.0]:
				_solid(box_on(wall, at + side * 0.8, at + side * half, base, base + storey, 1.05, 1.75), &"thing")
			_solid(box_on(wall, at - half - 0.2, at + half + 0.2, base + storey - 0.56, base + storey + half * 0.36 + 0.2, 0.0, 1.9), &"thing")
			_solid(box_on(wall, at - half, at + half, base - 1.0, base + PORTICO_FLOOR - 0.03, 0.0, 1.8), &"thing")
			_floor_piece(wall, at - half, at + half, 1.7, base + PORTICO_FLOOR)
			steps = half + 0.35
			out = 2.45
			_solid(box_on(wall, at - steps, at + steps, base - 1.0, base + 0.25, 1.8, out), &"way")
			steps = w * 0.5 + 0.7
		&"hood":
			var half := minf(w * 0.5 + 0.38, width * 0.5)
			_solid(box_on(wall, at - half - 0.15, at + half + 0.15, base + h + 0.02, base + h + 1.3, 0.0, 1.25), &"thing")
			if not str(look["family"]) in ["contemporary", "urban"]:
				for side: float in [-1.0, 1.0]:
					_solid(box_on(wall, at + side * (half - 0.1) - 0.06, at + side * (half - 0.1) + 0.06, base + h - 0.33, base + h + 0.1, 0.0, 0.7), &"thing")
		&"old":
			_solid(box_on(wall, at - w * 0.5 - 0.35, at + w * 0.5 + 0.35, base + h + 0.05, base + h + 1.1, 0.0, 1.0), &"thing")
		_:
			if str(look["family"]) == "commercial":
				_solid(box_on(wall, at - w * 0.5 - 0.2, at + w * 0.5 + 0.2, base + h + 0.2, base + h + 0.8, 0.0, 1.0), &"thing")
				bay["awning"] = true
	if way["access"] != &"level":
		out += 1.0 + float(way["rise_m"]) * (BlockPlan.Links.RAMP_SLOPE if way["access"] == &"ramp" else 2.0)
	var from := 0.0 if not kind in [&"porch", &"portico"] else (1.4 if kind == &"porch" else 1.75)
	_solid(box_on(wall, at - steps, at + steps, base - 3.0, base + 0.16, from, out), &"way")


func _read_things() -> void:
	for shape in plan.platforms():
		if shape["status"] == AttachmentRules.LOST:
			continue
		var awning: bool = shape["type"] == "awning"
		for piece in Platform.pieces(shape):
			var y := Platform.tier_y(shape, piece["tier"])
			if not awning:
				_solid(_upright(piece["rect"], y - 0.3, y - 0.02), &"thing")
			if shape.has("eaves") and (awning or str(Platform.Rules.param(shape["row"], "cover")) != "none"):
				_solid(_upright(piece["rect"], float(shape["eaves"]) - 0.05, float(shape["eaves"]) + 0.45), &"thing")
		for rail: Dictionary in shape["rails"]:
			var a := Platform.edge_point(rail["edge"], rail["from"], 0.1)
			_solid(_upright(Rect2(a, Vector2.ZERO).expand(Platform.edge_point(rail["edge"], rail["to"], 0.0)), rail["y"], float(rail["y"]) + float(rail["height"])), &"thing")
		for post: Dictionary in shape["posts"]:
			_solid(_upright(Rect2(post["at"], Vector2.ZERO).grow(0.1), post["foot"], post["top"]), &"thing")
		var access: Dictionary = shape["access"]
		if access.has("area"):
			_solid(_upright(access["area"], float(shape["y"]) - 4.0, float(shape["y"]) + LOW), &"way")
			# And the step onto it, on the floor above.
			_solid(_upright((access["area"] as Rect2).grow(0.5), float(shape["y"]) - 0.35, float(shape["y"]) + 1.0), &"way")
		if access.has("house"):
			_solid(_upright((access["house"] as Rect2).grow(0.1), float(shape["y"]) - 1.0, float(shape["y"]) + 2.3), &"thing")
	for shape in plan.trellises():
		if shape["status"] != AttachmentRules.LOST:
			var size: Vector2 = shape["size"]
			_solid((shape["frame"] as Transform3D) * AABB(Vector3(0.0, 0.0, -0.13), Vector3(size.x, size.y, 0.2)), &"thing")
	for item in plan.decor:
		if not plan.is_decor_hidden(item):
			_solid(_upright(Rect2(float(item["x"]), float(item["z"]), 0.0, 0.0).grow(0.45), 0.0, 1.2), &"thing")
	for row: Variant in plan.climbers:
		if ClimberRules.is_usable(row) and row["host"]["kind"] == ClimberRules.WALL:
			var wall := wall_of(int(row["host"]["sid"]), int(row["host"]["face"]), 0)
			if not wall.is_empty():
				# Plants are measured from the left as seen from in front.
				var along := BuildDetail.resolve(row["host"], wall["length"])
				if int(wall["face"]) < 2:
					along = float(wall["length"]) - along
				_solid(box_on(wall, along - 0.2, along + 0.2, float(wall["base"]) - 1.0, float(wall["base"]) + 0.8, 0.0, 0.35), &"root")


static func _upright(rect: Rect2, low: float, high: float) -> AABB:
	return AABB(Vector3(rect.position.x, low, rect.position.y), Vector3(rect.size.x, high - low, rect.size.y))


## The floor or ground a thing stands on at a point, or NAN. `level` tells which storey is meant.
func floor_at(point: Vector2, level: int) -> float:
	var best := _made_floor(point, level)
	if best > -INF:
		return best
	return Platform.ground_at(plan, point) if level == 0 else NAN


## The deck, step or balcony under a point, -INF over open ground.
func _made_floor(point: Vector2, level: int) -> float:
	var base := plan.level_base(level)
	var best := -INF
	for shape in plan.platforms_placed():
		if shape["status"] != AttachmentRules.LOST and shape["type"] != "awning":
			var tier := Platform.tier_at(shape, point)
			if tier >= 0:
				var y := Platform.tier_y(shape, tier)
				if y > base - 1.6 and y < base + 1.2:
					best = maxf(best, y)
	for piece in _floors:
		if absf(float(piece["y"]) - base) < 0.5 and (piece["rect"] as Rect2).has_point(point):
			best = maxf(best, piece["y"])
	return best


## Why a box can't be where it is, or "". `skip` are keys of windows and details that don't count.
## `flowers` metres at its top may grow in front of a window.
func refusal(box: AABB, automatic: bool, skip: Array = [], flowers: float = 0.0) -> String:
	var less := (box.size * 0.4).min(Vector3.ONE * 0.012) # House numbers are thin.
	var tight := AABB(box.position + less, box.size - less * 2.0)
	var solid := AABB(tight.position, Vector3(tight.size.x, maxf(tight.size.y - flowers, 0.01), tight.size.z))
	for i in _boxes.size():
		if (tight if _kinds[i] != &"hole" else solid).intersects(_boxes[i]) and (automatic or _kinds[i] != &"root") and not (_owners[i] != null and _owners[i] in skip):
			return REASONS[_kinds[i]]
	if automatic and not _leaves.is_empty() and _in_leaves(tight):
		return REASONS[&"root"]
	if tight.position.y < _base[_levels]:
		var a := plan.cell_at(Vector2(tight.position.x, tight.position.z))
		var b := plan.cell_at(Vector2(tight.end.x, tight.end.z))
		for level in _levels:
			if tight.position.y < _base[level + 1] and tight.end.y > _base[level]:
				for x in range(a.x, b.x + 1):
					for z in range(a.y, b.y + 1):
						if plan.has(Vector3i(x, level, z)):
							return "A wall stands there."
	return ""


## Whether there is wall of the same part behind all of it.
func _backed(wall: Dictionary, from: float, to: float, low: float, high: float) -> bool:
	var storey := int(wall["storey"])
	var level := int(wall["level"])
	var middle := (low + high) * 0.5
	while level + 1 < _levels and middle > _base[level + 1]:
		level += 1
		storey += 1
	while level > 0 and middle < _base[level]:
		level -= 1
		storey -= 1
	var there: Array = _by_wall.get("%d:%d:%d" % [wall["sid"], wall["face"], level], [])
	if there.is_empty() or high > _base[level + 1] + 0.3:
		return false
	for along: float in [from + 0.02, (from + to) * 0.5, to - 0.02]:
		if not there.any(func(bay: Dictionary) -> bool: return along >= float(bay["from"]) - 0.001 and along <= float(bay["to"]) + 0.001):
			return false
	return true


# --- slots --------------------------------------------------------------------


func _slot(role: String, on: String, wall: Dictionary, along: float, n: int, more: Dictionary = {}) -> void:
	var out := {"slot": DetailRules.slot(role, on, wall["sid"], wall["face"], wall["storey"], wall["length"], along, n), "length_m": wall["length"],
		"role": role, "n": n, "wall": wall, "along": along}
	out.merge(more)
	slots.append(out)


func _list_slots() -> void:
	var way_in := {}
	for bay in bays:
		if bay["kind"] == &"door" and int(bay["wall"]["level"]) == 0 and bay["detail"] != &"garden_door":
			_fronts["%d:%d" % [bay["wall"]["sid"], bay["wall"]["face"]]] = true
			if bay["key"] == door or (way_in.is_empty() and door.y < 0):
				way_in = bay
	if not way_in.is_empty():
		var wall: Dictionary = way_in["wall"]
		var at: float = (way_in["hole"] as Rect2).get_center().x
		for role: String in ["door_light", "door_side"]:
			for n: int in [-1, 1]:
				_slot(role, DetailRules.ON_DOOR, wall, at, n, {"bay": way_in})
		for role: String in ["number", "mailbox", "sign", "menu_board", "canopy"]:
			_slot(role, DetailRules.ON_DOOR, wall, at, 0, {"bay": way_in})
	for mass in plan.masses:
		var wall := wall_of(int(mass["id"]), 2, 0)
		if not wall.is_empty():
			for role: Array in [["roof_vent", 0], ["vent", 0], ["vent", 1], ["service", 0], ["yard", 0]]:
				_slot(role[0], DetailRules.ON_PART, wall, 0.0, role[1], {"mass": mass})
	for bay in bays:
		var wall: Dictionary = bay["wall"]
		var middle := (float(bay["from"]) + float(bay["to"])) * 0.5
		var more := {"bay": bay, "mass": bay["mass"]}
		for role: String in ["shutter", "window_box"]:
			_slot(role, DetailRules.ON_BAY, wall, middle, 0, more)
		if int(wall["level"]) == 0:
			_slot("wall_light", DetailRules.ON_BAY, wall, middle, 0, more)
		if int(wall["level"]) == 0 and _fronts.has("%d:%d" % [wall["sid"], wall["face"]]):
			_slot("table", DetailRules.ON_BAY, wall, middle, 0, more)
			for n: int in [-1, 1]:
				_slot("chair", DetailRules.ON_BAY, wall, middle, n, more)
			for role: String in ["display", "seat", "planter"]:
				_slot(role, DetailRules.ON_BAY, wall, middle, 0, more)
		elif int(wall["level"]) > 0:
			_slot("pot", DetailRules.ON_BAY, wall, middle, 0, more)


## Places an item could take in a slot, the best first: [{parts: [[along, up or NAN, off, turn, scale]], skip}].
func _spots(at: Dictionary, about: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var wall: Dictionary = at["wall"]
	var box: AABB = about["box"]
	var half := box.size.x * 0.5
	var stands := Catalog.stands(about)
	# With its back a hand from the wall.
	var back := -box.position.z + 0.1
	var bay: Dictionary = at.get("bay", {})
	var hole: Rect2 = bay.get("hole", Rect2())
	if at["slot"]["on"] == DetailRules.ON_DOOR:
		var side: float = right_of(wall["face"]) * (1.0 if at["role"] in ["number", "sign"] else (-1.0 if int(at["n"]) == 0 else float(at["n"])))
		var beside := hole.size.x * 0.5
		match at["role"]:
			"canopy":
				var wide := clampf((hole.size.x + 0.7) / box.size.x, about["scale_x"].x, about["scale_x"].y)
				_spot(out, wall, at["along"], hole.end.y - box.position.y + 0.08, 0.0, 0.0, Vector2(wide, 1.0))
			"door_light":
				# Above everybody's head where the wall stands on the lot line.
				for up: float in [1.95, 1.6, Surroundings.HEAD + 0.02 - box.position.y]:
					for more: float in [0.33, 0.45, 0.6, 0.8]:
						_spot(out, wall, float(at["along"]) + side * (beside + more), up, 0.0)
			"door_side":
				for more: float in [0.12, 0.3, 0.5, 0.75, 1.0]:
					_spot(out, wall, float(at["along"]) + side * (beside + more + half), NAN, back + 0.06)
				for more: float in [0.35, 0.6, 1.0]:
					# In front of a low window.
					_spot(out, wall, float(at["along"]) + side * (beside + more + half), NAN, WINDOW - box.position.z + 0.02)
			"mailbox":
				if stands:
					for more: float in [0.8, 1.2, 1.6]:
						_spot(out, wall, float(at["along"]) + side * (beside + more), NAN, 1.3)
			"menu_board":
				if stands:
					for more: float in [0.9, 1.2, 1.6]:
						_spot(out, wall, float(at["along"]) + side * (beside + more), NAN, 0.8)
		if out.is_empty():
			# Hung on the wall beside the door, at the height of the eyes.
			var up: float = {"number": 1.5, "mailbox": 1.15, "sign": 1.1, "menu_board": 1.4}.get(at["role"], 1.5)
			if about["id"] == "sign_blade":
				up = 2.55
			for more: float in [0.25, 0.45, 0.7, 1.0]:
				_spot(out, wall, float(at["along"]) + side * (beside + more + half), up, 0.0)
		return out
	if at["slot"]["on"] == DetailRules.ON_PART:
		return _part_spots(at, about, back)
	var middle: float = at["along"]
	var kind: StringName = bay["kind"]
	match at["role"]:
		"window_box":
			if kind == &"window" and bay["detail"] in [&"window", &"tall", &"arch"] and hole.position.y >= 0.55 and hole.size.x >= 0.5:
				var wide := clampf((hole.size.x + 0.1) / box.size.x, about["scale_x"].x, about["scale_x"].y)
				_spot(out, wall, hole.get_center().x, hole.position.y - 0.1, 0.0, 0.0, Vector2(wide, 1.0), [bay["key"]])
		"shutter":
			if kind == &"window" and bay["detail"] in [&"window", &"tall"] and hole.size.x <= 1.6:
				var wide := clampf(hole.size.x * 0.5 / box.size.x, about["scale_x"].x, about["scale_x"].y)
				var room := minf(hole.position.x - float(bay["from"]), float(bay["to"]) - hole.end.x) - 0.12
				wide = minf(wide, room / box.size.x)
				if wide >= about["scale_x"].x - 0.12:
					var tall := clampf(hole.size.y / box.size.y, about["scale_y"].x, about["scale_y"].y)
					var leaf := box.size.x * wide
					# The leaf runs to the right of its corner.
					var way := right_of(wall["face"])
					var left := hole.position.x if way > 0.0 else hole.end.x
					var right := hole.end.x if way > 0.0 else hole.position.x
					var scale := Vector2(wide, tall)
					out.append({"wall": wall, "skip": [bay["key"]], "parts": [[left - way * (leaf + 0.1), hole.position.y, 0.0, 0.0, scale],
						[right + way * 0.1, hole.position.y, 0.0, 0.0, scale]]})
		"wall_light":
			# Between two bays, or in the middle of a plain one.
			for up: float in [2.2, Surroundings.HEAD + 0.02 - box.position.y]:
				if kind == &"" and bay["detail"] == &"blank":
					_spot(out, wall, middle, up, 0.0)
				for along: float in [float(bay["from"]), float(bay["to"])]:
					if along > 0.4 and along < float(wall["length"]) - 0.4:
						_spot(out, wall, along, up, 0.0)
		"pot":
			if bay.has("reach"):
				_spot(out, wall, float(bay["to"]) - 0.55, NAN, float(bay["reach"]) - half - 0.1)
		"chair":
			for off: float in [WINDOW + 0.35, WINDOW + 0.6]:
				_spot(out, wall, middle + right_of(wall["face"]) * float(at["n"]) * 0.68, NAN, off, 90.0 * float(at["n"]))
		_:
			if kind != &"door":
				var low: bool = at["role"] in ["table", "display"] or (kind != &"" and hole.position.y < box.end.y)
				var off := WINDOW - box.position.z + 0.02 if low else back
				for aside: float in [0.0, 0.3, -0.3]:
					_spot(out, wall, middle + aside, NAN, off)
	return out


## Farther along the same wall, only for what a garden plant keeps from every place of _spots().
## Their numbers follow on from those, so what a locked item remembers stays true.
func _asides(at: Dictionary, about: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Catalog.stands(about) or at["slot"]["on"] == DetailRules.ON_PART:
		return out
	var wall: Dictionary = at["wall"]
	var box: AABB = about["box"]
	var bay: Dictionary = at.get("bay", {})
	var hole: Rect2 = bay.get("hole", Rect2())
	var close := -box.position.z + 0.16
	var clear := WINDOW - box.position.z + 0.02 # In front of a low window.
	if at["role"] == "door_side":
		var side: float = right_of(wall["face"]) * (-1.0 if int(at["n"]) == 0 else float(at["n"]))
		for off: float in [close, clear]:
			for more: float in [1.4, 1.8, 2.2, 2.6, 3.0]:
				_spot(out, wall, float(at["along"]) + side * (hole.size.x * 0.5 + more + box.size.x * 0.5), NAN, off)
	elif at["slot"]["on"] == DetailRules.ON_BAY and bay["kind"] != &"door" and not at["role"] in ["pot", "chair", "window_box", "shutter", "wall_light"]:
		for aside: float in [0.6, -0.6, 0.9, -0.9, 1.2, -1.2]:
			_spot(out, wall, float(at["along"]) + aside, NAN, clear)
	return out


## On a part as a whole: the back and the sides, never the front.
func _part_spots(at: Dictionary, about: Dictionary, back: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sid := int(at["mass"]["id"])
	var frame := plan.frame_of(sid)
	if at["role"] == "roof_vent":
		var on := roof_of(sid)
		if not on.is_empty():
			var size := Vector2(float(frame["w"]), float(frame["d"]))
			for share: Vector2 in [Vector2(0.7, 0.7), Vector2(0.3, 0.7), Vector2(0.5, 0.5)]:
				_spot(out, on, size.x * share.x, NAN, -size.y * share.y)
		return out
	var up_there: bool = at["role"] == "vent"
	var level := int(frame["base"]) + (int(frame["floors"]) - 1 if up_there and int(at["n"]) == 0 else 0)
	if up_there and int(at["n"]) == 1:
		level += int(frame["floors"]) / 2
	if not up_there and level != 0:
		return out
	for dir: int in ([2, 1, 3] if up_there else [1, 3, 2]):
		if _fronts.has("%d:%d" % [sid, dir]):
			continue
		for bay: Dictionary in _by_wall.get("%d:%d:%d" % [sid, dir, level], []):
			var wall: Dictionary = bay["wall"]
			if at["role"] == "yard":
				if bay["kind"] == &"":
					_spot(out, wall, (float(bay["from"]) + float(bay["to"])) * 0.5, NAN, back)
				_spot(out, wall, float(bay["to"]), NAN, back)
				continue
			var up := plan.level_height(level) - 0.55 if up_there else 1.1
			for along: float in ([(float(bay["from"]) + float(bay["to"])) * 0.5] if bay["kind"] == &"" else []) + [bay["from"], bay["to"]]:
				if along > 0.7 and along < float(wall["length"]) - 0.7:
					_spot(out, wall, along, up, 0.0)
	return out


static func _spot(out: Array[Dictionary], wall: Dictionary, along: float, up: float, off: float, turn: float = 0.0, scale: Vector2 = Vector2.ONE, skip: Array = []) -> void:
	out.append({"wall": wall, "parts": [[along, up, off, turn, scale]], "skip": skip})


## A flat roof one can stand on, as a wall whose `off` runs in from its front edge. {} without one.
func roof_of(sid: int) -> Dictionary:
	var frame := plan.frame_of(sid)
	if frame.is_empty() or frame["cut"]:
		return {}
	var mass := plan.masses[int(frame["index"])]
	var look := plan.look_of(mass)
	var roof := StringName(str(look.get("roof", mass.get("roof", plan.roof))))
	if mass["shape"] == "tower" or roof in BlockPlan.PITCHED:
		return {}
	var level := int(frame["base"]) + int(frame["floors"])
	return {"kind": AttachmentRules.ROOF, "sid": sid, "face": 0, "storey": int(frame["floors"]) - 1, "level": level, "start": float(frame["x"]),
		"line": float(frame["z"]), "length": float(frame["w"]), "depth": float(frame["d"]), "base": plan.level_base(level) + Platform.roof_top(plan, mass)}


# --- putting things there -----------------------------------------------------


## Fill in {xforms, boxes, box, spot} when an item fits a spot, else return why not.
func _fits(spot: Dictionary, about: Dictionary, text: String, automatic: bool, skip: Array, into: Dictionary) -> String:
	var wall: Dictionary = spot["wall"]
	var floors := 0.0
	var stands := Catalog.stands(about)
	var local := Decor.box(StringName(about["id"]), Vector3.ONE, text)
	var xforms: Array[Transform3D] = []
	var boxes: Array[AABB] = []
	for part: Array in spot["parts"]:
		var y := float(wall["base"]) + (0.0 if is_nan(part[1]) else float(part[1]))
		var at := pose(wall, part[0], y, part[2], part[3], part[4])
		var box := at * local
		if stands:
			var rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			var low := _stand(wall, rect)
			if is_nan(low):
				return "There is no level floor to stand on."
			floors = low
			var lift := 0.0 if is_nan(part[1]) else float(part[1])
			at.origin.y = low + lift
			box = at * local
		else:
			var a := along_of(wall, Vector2(box.position.x, box.position.z)).x
			var b := along_of(wall, Vector2(box.end.x, box.end.z)).x
			if not _backed(wall, a, b, box.position.y, box.end.y):
				return "There is no wall to hold it."
		var why := refusal(box, automatic, skip + (spot.get("skip", []) as Array), 0.25 if about["mount"] == &"sill" else 0.0)
		if not why.is_empty():
			return why
		xforms.append(at)
		boxes.append(box)
	var middle: Vector3 = boxes[0].get_center()
	var lawn: bool = stands and wall["kind"] != AttachmentRules.ROOF and int(wall["level"]) == 0 and _made_floor(Vector2(middle.x, middle.z), 0) == -INF
	if around != null and automatic:
		for box in boxes:
			var why := around.refusal(box, stands, lawn)
			if not why.is_empty():
				kept_off = true
				return why
	into["parts"] = xforms
	into["boxes"] = boxes
	into["box"] = boxes[0] if boxes.size() == 1 else boxes[0].merge(boxes[1])
	into["spot"] = spot
	into["lawn"] = lawn
	into["floor"] = floors
	return ""


## The height of the floor under a footprint, NAN where it is missing or uneven.
func _stand(wall: Dictionary, rect: Rect2) -> float:
	if wall["kind"] == AttachmentRules.ROOF:
		var inside := Rect2(wall["start"], wall["line"], wall["length"], wall["depth"]).grow(-0.3)
		return float(wall["base"]) if inside.encloses(rect) else NAN
	var low := INF
	var high := -INF
	for i in 5:
		var y := floor_at(rect.get_center() if i == 4 else rect.position + rect.size * Vector2(0.05 + 0.9 * (i % 2), 0.05 + 0.9 * (i / 2)), wall["level"])
		if is_nan(y):
			return NAN
		low = minf(low, y)
		high = maxf(high, y)
	return low if high - low < 0.1 else NAN


func _seed_of(at: Dictionary) -> int:
	var look := _look_of(at)
	return int(look.get("seed", plan.seed_value))


func _look_of(at: Dictionary) -> Dictionary:
	var mass: Dictionary = at.get("mass", at["bay"]["mass"] if at.has("bay") else {})
	return plan.look_of(mass) if not mass.is_empty() else {}


## The item the generator puts into a slot, {} for none.
func automatic_item(at: Dictionary) -> Dictionary:
	var role: String = at["role"]
	var look := _look_of(at)
	var from := _seed_of(at)
	if rules.is_empty() or (role in ["door_light", "wall_light"] and not bool(look.get("lights", true))):
		return {}
	var share: float = SHARES[role]
	var decided: Dictionary = at["slot"]
	if role in ["door_light", "door_side"]:
		decided = decided.duplicate()
		decided["n"] = 0 # Both sides or none.
	elif role == "shutter":
		decided = DetailRules.slot(role, DetailRules.ON_PART, int(at["mass"]["id"]), 0, 0, 1.0, 0.0) # A whole part or none.
	elif role == "chair":
		decided = decided.duplicate()
		decided["role"] = "table" # With the table.
		decided["n"] = 0
		share = SHARES["table"]
	var bay: Dictionary = at.get("bay", {})
	if at["slot"]["on"] == DetailRules.ON_BAY:
		# First what costs nothing to ask.
		match role:
			"shutter", "window_box":
				if bay["kind"] != &"window" or int(at["wall"]["level"]) >= TOP_LEVEL:
					return {}
			"pot":
				if not bay.has("reach"):
					return {}
			"wall_light":
				if not _fronts.has("%d:%d" % [at["wall"]["sid"], at["wall"]["face"]]):
					share *= 0.3
			_:
				if bay["kind"] == &"door":
					return {}
	if _offered(role).is_empty() or not _fills(from, decided, share):
		return {}
	# What comes in rows is the same all along.
	var alike: bool = role in ["shutter", "window_box", "wall_light", "table", "chair", "planter", "vent"] or at["slot"]["on"] == DetailRules.ON_DOOR
	var key := [role, from, at["slot"]["on"], at["slot"]["sid"]]
	if alike and _known.has(key):
		return _known[key]
	var item := DetailRules.pick(_offered(role), rules, from, at["slot"], alike)
	if alike:
		_known[key] = item
	return item


func _offered(role: String) -> Array:
	if not _known.has(role):
		_known[role] = DetailRules.offered(Catalog.items(), rules, role, set_id)
	return _known[role]


func _fills(from: int, of: Dictionary, share: float) -> bool:
	if of["on"] == DetailRules.ON_BAY:
		return DetailRules.fills(rules, from, of, share)
	var key := [from, share, DetailRules.slot_key(of)]
	if not _known.has(key):
		_known[key] = DetailRules.fills(rules, from, of, share)
	return _known[key]


func _place_own() -> void:
	var rows: Array = plan.detail_rows
	var by_id := {}
	if not rows.is_empty():
		var found := DetailRules.match_slots(rows, slots)
		_taken = found["taken"]
		for index: int in _taken:
			by_id[_taken[index]] = index
		var usable: Array[Dictionary] = []
		for row: Variant in rows:
			if DetailRules.is_usable(row) and usable.size() < DetailRules.MAX_ROWS:
				usable.append(row)
		usable.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
		# What has a place of its own goes first, then what the player chose for a slot.
		for hosted: bool in [true, false]:
			for row in usable:
				if (row["state"] in DetailRules.IN_SLOT) != hosted:
					own.append(_hosted(row) if hosted else _kept(row, slots[by_id[int(row["id"])]] if by_id.has(int(row["id"])) else {}))
					own[-1]["problem"] = problem_of(own[-1])
					_note(own[-1])


## Fill the slots nobody chose anything for. What is generated gives way to plants, paths and the lot line.
func _generate() -> void:
	if _generated:
		return
	_generated = true
	_all = own.duplicate()
	if rules.is_empty() or float(rules["density"]) <= 0.0:
		return
	_read_leaves()
	var count := 0
	for i in slots.size():
		if count >= DetailRules.MAX_AUTO:
			break
		if _taken.has(i):
			continue
		var about := automatic_item(slots[i])
		if about.is_empty():
			continue
		var entry := _entry(DetailRules.slot_key(slots[i]["slot"]), about, slots[i], {})
		if _place_in_slot(entry, about, true).is_empty() and not (slots[i]["role"] == "wall_light" and _has_light_near(entry)):
			_all.append(entry)
			_note(entry)
			count += 1


## Lamps of a row stand apart from those beside the door.
func _has_light_near(entry: Dictionary) -> bool:
	if entry["family"] != &"light":
		return false
	var at: Vector3 = (entry["box"] as AABB).get_center()
	return _all.any(func(other: Dictionary) -> bool:
		return other["family"] == &"light" and not (other["boxes"] as Array).is_empty() and (other["box"] as AABB).get_center().distance_to(at) < LIGHTS_APART)


func _note(entry: Dictionary) -> void:
	for box: AABB in entry["boxes"]:
		_solid(box, &"detail", entry["id"])


func _entry(id: Variant, about: Dictionary, at: Dictionary, row: Dictionary) -> Dictionary:
	var look := _look_of(at) if not at.is_empty() else {}
	var text := ""
	if about.get("id", "") == "house_number":
		text = str(row.get("text", BuildDetail.roll(plan.seed_value, 0, 0, 0, 0, &"number") % 98 + 1))
	return {"id": id, "item": str(about.get("id", row.get("item", ""))), "state": str(row.get("state", "auto")), "status": AttachmentRules.OK, "reason": "",
		"slot": at.get("slot", row.get("slot", {})), "at": at, "row": row, "label": str(about.get("label", Catalog.GONE)), "family": about.get("family", &""),
		"text": text, "parts": [] as Array[Transform3D], "boxes": [] as Array[AABB], "box": AABB(), "spot": {}, "lawn": false, "floor": 0.0, "nth": 0, "problem": {},
		"finishes": row.get("finishes", {}), "colours": Catalog.colours(about, row.get("finishes", {}), _set_colours, look) if not about.is_empty() else {},
		"host_label": _label_of(at.get("wall", {}), at.get("slot", {}))}


func _place_in_slot(entry: Dictionary, about: Dictionary, automatic: bool) -> String:
	var why := "Its place has no room for it now."
	var spots := _spots(entry["at"], about)
	var near := spots.size()
	spots.append_array(_asides(entry["at"], about))
	var order := range(spots.size())
	# What was locked beside a path or a lot line stays where it was, not where it would go without them.
	var first := int((entry["row"] as Dictionary).get("spot", 0))
	if first > 0 and first < spots.size():
		order.erase(first)
		order.push_front(first)
	var grows := false
	for nth: int in order:
		if nth >= near and nth != first and not grows:
			continue
		var spot := spots[nth]
		spot["parts"][0][3] = float(spot["parts"][0][3]) + float((entry["row"] as Dictionary).get("turn_deg", 0.0))
		why = _fits(spot, about, entry["text"], automatic, [], entry)
		if why.is_empty():
			entry["nth"] = nth
			return ""
		grows = grows or why == Surroundings.GROWS
	return why


## What is wrong with where one of the player's own stands: {code, reason, remedy} or {}. Nothing
## moves it: it is the player's.
func problem_of(entry: Dictionary) -> Dictionary:
	if around == null or (entry["boxes"] as Array).is_empty():
		return {}
	var stands := Catalog.stands(Catalog.item(entry["item"]))
	var label := str(entry["label"]).to_lower()
	for box: AABB in entry["boxes"]:
		var past := Surroundings.past(box, stands, around.lot)
		if past > 0.0:
			return {"code": Surroundings.PAST_LOT, "reason": Surroundings.past_text(label, past), "remedy": Surroundings.REMEDY}
		var on := around.covered_by(Surroundings.foot(box)) if entry["lawn"] else &""
		if on != &"":
			return {"code": Surroundings.ON_PATH, "reason": "The %s stands on a %s." % [label, "path" if on == Surroundings.PATH else "sidewalk"], "remedy": "Move it, or lay the path round it." if on == Surroundings.PATH else "Move it."}
	return {}


## The leaves of every climbing plant, as they are drawn.
func _read_leaves() -> void:
	for plant in plan.plants():
		if not plant["grows"]:
			continue
		var sheet := ClimberSurface.lay_out(plant["spot"]["surface"], plan.surfaces())
		var bones := ClimberGrowth.skeleton(ClimberRules.plant_of(plant["row"], plant["spot"]), sheet)
		var grown := ClimberGrowth.dress(bones, ClimberRules.plant_of(plant["row"], plant["spot"]))
		var reach := float(bones["kind"]["reach"])
		for part: String in ["leaves", "blooms", "tips"]:
			var rows: PackedFloat32Array = grown[part]
			for i in range(0, rows.size(), ClimberGrowth.STRIDE):
				var at := Vector2(rows[i], rows[i + 1])
				var panel := ClimberSurface.panel_at(sheet, at)
				if panel.is_empty():
					continue
				var on: Vector2 = (panel["back"] as Transform2D) * at
				var half := rows[i + 4] * reach if part != "tips" else reach
				var down := half if part != "tips" else rows[i + 4]
				var box: AABB = (panel["frame"] as Transform3D) * AABB(Vector3(on.x - half, on.y - down, 0.0), Vector3(half * 2.0, half + down, LEAF_OUT))
				for cell in _leaf_cells(box):
					if not _leaves.has(cell):
						_leaves[cell] = [] as Array[AABB]
					(_leaves[cell] as Array[AABB]).append(box)


static func _leaf_cells(box: AABB) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var a := Vector3i((box.position / LEAF_CELL).floor())
	var b := Vector3i((box.end / LEAF_CELL).floor())
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			for z in range(a.z, b.z + 1):
				out.append(Vector3i(x, y, z))
	return out


func _in_leaves(box: AABB) -> bool:
	for cell in _leaf_cells(box):
		for leaf: AABB in _leaves.get(cell, []):
			if leaf.intersects(box):
				return true
	return false


## A row in a slot: off, custom or locked.
func _kept(row: Dictionary, at: Dictionary) -> Dictionary:
	var about := Catalog.item(str(row.get("item", "")))
	var entry := _entry(int(row["id"]), about, at, row)
	if at.is_empty():
		entry["status"] = DORMANT
		entry["reason"] = "Its place is not there now. It comes back with it."
	elif row["state"] == DetailRules.OFF:
		pass
	elif about.is_empty():
		entry["status"] = DetailRules.MISSING
		entry["reason"] = Catalog.GONE + "."
	else:
		entry["reason"] = _place_in_slot(entry, about, false)
		if not entry["reason"].is_empty():
			entry["status"] = DORMANT
	return entry


## A row with a place of its own: detached or placed. Steps aside when it has to.
## `choosing`: the player is just putting it there, so it also has to stay inside the lot and off paths.
func _hosted(row: Dictionary, skip: Array = [], choosing: bool = false) -> Dictionary:
	var about := Catalog.item(str(row["item"]))
	var host: Dictionary = row["host"]
	var wall := host_wall(host)
	var entry := _entry(int(row["id"]), about, {}, row)
	entry["host_label"] = _label_of(wall, {})
	if about.is_empty():
		entry["status"] = DetailRules.MISSING
		entry["reason"] = Catalog.GONE + "."
		return entry
	entry["status"] = AttachmentRules.LOST
	if wall.is_empty():
		entry["reason"] = "What it was on is gone."
		return entry
	var along := 0.0
	var off := float(host.get("off_m", 0.0))
	if wall["kind"] != AttachmentRules.GROUND:
		along = BuildDetail.resolve(host, wall["length"])
	if wall["kind"] == AttachmentRules.ROOF:
		off = -float(host["across_m"])
	var stands := Catalog.stands(about)
	var up := float(host.get("up_m", 0.0))
	var size: Variant = row.get("size")
	var scale := Vector2(float(size[0]), float(size[1])) if size is Array and size.size() == 2 else Vector2.ONE
	# Away from a wall, but in from the edge of a deck or a roof.
	var away := 1.0 if wall["kind"] in [AttachmentRules.WALL, AttachmentRules.GROUND] else -1.0
	for i in ASIDE + 1:
		for way: Vector2 in ([Vector2.ZERO] if i == 0 else [Vector2(i, 0), Vector2(-i, 0), Vector2(0, i * away)]):
			var spot := {"wall": wall, "parts": [[along + way.x * STEP, (up if stands else up + way.y * STEP), off + (way.y * STEP if stands else 0.0),
				float(row.get("turn_deg", 0.0)), scale]], "skip": []}
			var why := _fits(spot, about, entry["text"], false, skip, entry)
			if why.is_empty() and wall["kind"] == AttachmentRules.ATTACHMENT and not _is_on(int(wall["sid"]), point_on(wall, spot["parts"][0][0], spot["parts"][0][2])):
				why = "There is no room for it on the %s." % str(wall["label"]).to_lower()
			if why.is_empty() and choosing:
				why = str(problem_of(entry).get("reason", ""))
			if why.is_empty():
				entry["status"] = AttachmentRules.OK if i == 0 else AttachmentRules.MOVED
				entry["reason"] = "" if i == 0 else "It stepped aside, because something stands where it was."
				return entry
			if i == 0:
				entry["reason"] = why
	entry.merge({"parts": [] as Array[Transform3D], "boxes": [] as Array[AABB], "box": AABB(), "spot": {}}, true)
	return entry


func _is_on(sid: int, point: Vector2) -> bool:
	for shape in plan.platforms():
		if int(shape["id"]) == sid:
			return Platform.tier_at(shape, point) >= 0
	return false


## What a host is measured from now, {} when it is gone.
func host_wall(host: Dictionary) -> Dictionary:
	match str(host["kind"]):
		AttachmentRules.WALL:
			return wall_of(int(host["sid"]), int(host["face"]), int(host["storey"]))
		AttachmentRules.ROOF:
			return roof_of(int(host["sid"]))
		AttachmentRules.ATTACHMENT:
			for shape in plan.platforms():
				if int(shape["id"]) == int(host["sid"]) and shape["status"] != AttachmentRules.LOST and shape["type"] != "awning" and not (shape["rects"] as Array).is_empty():
					return _edge(shape, int(host["face"]))
			return {}
	return {"kind": AttachmentRules.GROUND, "sid": 0, "face": posmod(int(host.get("turn", 0)), 4), "storey": 0, "level": 0,
		"start": float(host["x_m"] if int(host.get("turn", 0)) % 2 == 0 else host["z_m"]), "line": float(host["z_m"] if int(host.get("turn", 0)) % 2 == 0 else host["x_m"]),
		"length": INF, "base": 0.0}


## The edge of a platform as a wall that faces out.
func _edge(shape: Dictionary, dir: int) -> Dictionary:
	var rect: Rect2 = shape["rects"][0]
	var axis := dir % 2
	return {"kind": AttachmentRules.ATTACHMENT, "sid": int(shape["id"]), "face": dir, "storey": 0, "level": int(shape["level"]), "start": rect.position[axis],
		"line": rect.end[1 - axis] if Platform.way_of(dir) > 0.0 else rect.position[1 - axis], "length": rect.size[axis], "base": float(shape["y"]), "label": shape["label"]}


## The host for where a detail is now, so that taking it out of its slot moves nothing.
func host_here(entry: Dictionary) -> Dictionary:
	if (entry["spot"] as Dictionary).is_empty():
		return {}
	var wall: Dictionary = entry["spot"]["wall"]
	var part: Array = entry["spot"]["parts"][0]
	if Catalog.stands(Catalog.item(entry["item"])):
		return host_at(point_on(wall, part[0], part[2]), wall["level"], wall)
	return DetailRules.on_wall(AttachmentRules.wall_host(wall["sid"], wall["face"], wall["storey"], wall["length"], part[0]), part[2], part[1])


## The host for something that stands at a point: a platform's edge, a roof, a wall nearby or the ground.
func host_at(point: Vector2, level: int, near: Dictionary = {}) -> Dictionary:
	if near.get("kind", "") == AttachmentRules.ROOF:
		var on := along_of(near, point)
		return AttachmentRules.roof_host(near["sid"], near["storey"], near["length"], on.x, -on.y)
	for shape in plan.platforms():
		if shape["status"] == AttachmentRules.LOST or shape["type"] == "awning" or int(shape["level"]) != level or Platform.tier_at(shape, point) < 0:
			continue
		var best := {}
		var least := INF
		for dir in 4:
			var edge := _edge(shape, dir)
			var away := absf(along_of(edge, point).y)
			if away < least:
				least = away
				best = edge
		var at := along_of(best, point)
		return DetailRules.on_wall(AttachmentRules.attachment_host(best["sid"], best["face"], best["length"], at.x), at.y)
	var wall := near if near.get("kind", "") == AttachmentRules.WALL and _before(near, point) else {}
	if wall.is_empty():
		var least := NEAR_WALL
		for bay in bays:
			if int(bay["wall"]["level"]) == level and _before(bay["wall"], point) and along_of(bay["wall"], point).y < least:
				least = along_of(bay["wall"], point).y
				wall = bay["wall"]
	if not wall.is_empty():
		var at := along_of(wall, point)
		return DetailRules.on_wall(AttachmentRules.wall_host(wall["sid"], wall["face"], wall["storey"], wall["length"], at.x), at.y)
	return AttachmentRules.ground_host(point)


static func _before(wall: Dictionary, point: Vector2) -> bool:
	var at := along_of(wall, point)
	return at.x >= 0.0 and at.x <= float(wall["length"]) and at.y >= 0.0 and at.y <= NEAR_WALL


## A row solved among what is there now, without the detail `except`: for placing and dragging.
func tried(row: Dictionary, except: Variant = null) -> Dictionary:
	_generate()
	return _hosted(row, [except] if except != null else [], true)


## Where a pointer means an item to go: {host, turn} or {why}. `hit` is {point, cell?, dir?}, dir only for a block's side or top.
func host_under(about: Dictionary, hit: Dictionary) -> Dictionary:
	var point: Vector3 = hit["point"]
	var flat := Vector2(point.x, point.z)
	var dir := int(hit.get("dir", -1))
	if not Catalog.stands(about):
		if dir < 0 or dir > 3:
			return {"why": "Point at a wall."}
		var frame := plan.frame_at(hit["cell"], dir)
		var wall := wall_of(int(frame.get("id", 0)), dir, (hit["cell"] as Vector3i).y - int(frame.get("base", 0)))
		if wall.is_empty():
			return {"why": "A round tower has no straight wall to hold it."}
		var box: AABB = about["box"]
		var up := point.y - float(wall["base"]) - box.get_center().y
		var at := along_of(wall, flat)
		return {"host": DetailRules.on_wall(AttachmentRules.wall_host(wall["sid"], dir, wall["storey"], wall["length"], at.x), 0.0, up)}
	if dir == BlockPlan.DIR_UP:
		var on := roof_of(int(plan.mass_of(hit["cell"]).get("id", 0)))
		if on.is_empty():
			return {"why": "That roof is too steep to stand on."}
		return {"host": host_at(flat, on["level"], on if int(hit["cell"].y) + 1 == int(on["level"]) else {})}
	if dir >= 0:
		# Pointed at a wall: at its foot.
		flat += Vector2(BlockPlan.DIRS[dir]) * (-(about["box"] as AABB).position.z + 0.1)
	var level := 0
	for i in _levels:
		if point.y > _base[i] - 1.0:
			level = i
	if level > 0 and is_nan(floor_at(flat, level)):
		return {"why": "There is no floor to stand on."}
	return {"host": host_at(flat, level)}


# --- for people ---------------------------------------------------------------


func _label_of(wall: Dictionary, slot: Dictionary) -> String:
	if str(slot.get("on", "")) == DetailRules.ON_DOOR:
		return "Entrance"
	match str(wall.get("kind", "")):
		AttachmentRules.WALL:
			return WALLS[int(wall["face"])] + (", floor %d" % (int(wall["level"]) + 1) if _levels > 1 else "")
		AttachmentRules.ROOF:
			return "Roof"
		AttachmentRules.GROUND:
			return "Ground"
		AttachmentRules.ATTACHMENT:
			return str(wall.get("label", "Deck"))
	return ""


func find(id: Variant) -> Dictionary:
	for entry in entries:
		if typeof(entry["id"]) == typeof(id) and entry["id"] == id:
			return entry
	return {}
