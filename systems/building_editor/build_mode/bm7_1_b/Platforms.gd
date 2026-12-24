extends RefCounted
## Build mode BM7.1: decks, porches and balconies as rows of a block plan (CR-102): the
## presets, what can be set on one, what it is made of, and where a drag puts it.
## Pure rules over plain data; PlatformLayout works out the shape, PlatformMesher draws it.

const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const Kit := preload("res://assets/build-mode/exteriors/exterior_kit.gd")
const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")

## Types this lane draws. Rows of any other type stay in the plan, untouched.
const TYPES: Array[String] = ["deck", "porch", "balcony", "loggia", "awning"]
const MOST := 24
## Metres from a wall within which a drag means that wall.
const REACH := 1.0
const CLICK_REACH := 2.5
const STEP := 0.25
## Shallower than this is a rail in front of a door, not a floor.
const JULIET := 0.5
const LIFT := 0.14

## {id, type, label, hint, width, depth, lift, params, finishes (automatic ones), wrap}
const PRESETS: Array[Dictionary] = [
	{"id": &"deck_patio", "type": "deck", "label": "Patio", "hint": "A paved floor on the ground, with or without a house.",
		"width": 5.0, "depth": 3.5, "lift": 0.06, "params": {"rail_sides": "none", "skirt": "brick", "columns": "none"},
		"finishes": {"floor": &"bx_deck_stone", "skirt": &"bx_deck_stone", "stair": &"bx_deck_stone", "trim": &"bx_deck_stone"}},
	{"id": &"deck_raised", "type": "deck", "label": "Raised deck", "hint": "A timber deck on posts, with a rail and steps.",
		"width": 5.0, "depth": 3.0, "lift": LIFT, "params": {}},
	{"id": &"deck_stepped", "type": "deck", "label": "Stepped deck", "hint": "Two or three levels that step down to the garden.",
		"width": 5.0, "depth": 4.5, "lift": 0.24, "params": {"levels": 2, "rail_sides": "none"}},
	{"id": &"deck_upper", "type": "deck", "label": "Upper deck", "hint": "A deck on tall posts at an upper floor.",
		"width": 5.0, "depth": 3.0, "lift": 0.0, "storey": 1, "params": {"columns": "evenly", "connection": "auto"}},
	{"id": &"deck_roof", "type": "deck", "label": "Rooftop deck", "hint": "A floor and rails on a flat roof or terrace.",
		"width": 5.0, "depth": 4.0, "lift": 0.12, "roof": true, "params": {"skirt": "boards"}},
	{"id": &"porch_open", "type": "porch", "label": "Open porch", "hint": "A floor, rails and steps in front of the door.",
		"width": 4.0, "depth": 1.8, "lift": LIFT, "params": {}},
	{"id": &"porch_covered", "type": "porch", "label": "Covered porch", "hint": "A porch with posts and a roof.",
		"width": 4.0, "depth": 2.0, "lift": LIFT, "params": {"cover": "roof"}},
	{"id": &"porch_screened", "type": "porch", "label": "Screened porch", "hint": "A covered porch closed with insect screens.",
		"width": 4.5, "depth": 2.75, "lift": LIFT, "params": {"cover": "roof", "screen": "insect", "rail_infill": "boards"}},
	{"id": &"porch_wrap", "type": "porch", "label": "Wraparound porch", "hint": "A covered porch along the whole wall and round its corners.",
		"width": 4.0, "depth": 2.0, "lift": LIFT, "wrap": [3.0, 3.0], "params": {"cover": "roof", "full_width": true}},
	{"id": &"balcony_plain", "type": "balcony", "label": "Projecting", "hint": "A floor on brackets that stands out from an upper wall.",
		"width": 2.5, "depth": 1.25, "lift": 0.0, "storey": 1, "params": {}},
	{"id": &"balcony_recessed", "type": "loggia", "label": "Recessed", "hint": "A balcony cut into the house.",
		"width": 3.0, "depth": 1.5, "lift": 0.05, "storey": 1, "params": {"columns": "none"}},
	{"id": &"balcony_corner", "type": "balcony", "label": "Corner", "hint": "A balcony that turns a corner of the house.",
		"width": 2.5, "depth": 1.25, "lift": 0.0, "storey": 1, "wrap": [0.0, 2.0], "params": {}},
	{"id": &"balcony_wide", "type": "balcony", "label": "Continuous", "hint": "One balcony along the whole wall.",
		"width": 4.0, "depth": 1.25, "lift": 0.0, "storey": 1, "params": {"full_width": true}},
	{"id": &"balcony_posts", "type": "balcony", "label": "Supported", "hint": "A deep balcony that stands on posts.",
		"width": 3.5, "depth": 2.25, "lift": 0.0, "storey": 1, "params": {"columns": "evenly"}},
	{"id": &"balcony_juliet", "type": "balcony", "label": "Juliet", "hint": "Only a rail in front of an upper door.",
		"width": 1.75, "depth": 0.25, "lift": 0.0, "storey": 1, "params": {"rail_infill": "iron", "brackets": false}},
]

const DEFAULTS := {
	"full_width": false, "levels": 1, "cover": "none", "column_height": 2.4, "screen": "none", "columns": "auto",
	"column_spacing": 2.4, "post_style": "square", "brackets": true, "bracket_style": "knee", "skirt": "lattice",
	"rail_sides": "outer_and_sides", "rail_infill": "balusters", "rail_height": 1.0, "connection": "auto",
	"connection_side": "auto", "connection_at": 0.5, "connection_width": 1.2, "door": "auto",
}
const SIZE_KEYS: Array[String] = ["width_m", "depth_m", "lift_m"]
const WRAP_KEYS: Array[String] = ["wrap_start_m", "wrap_end_m"]
const RANGES := {
	"width_m": [1.0, 32.0, 0.25], "depth_m": [0.25, 8.0, 0.25], "lift_m": [-1.5, 1.5, 0.02],
	"wrap_start_m": [0.0, 32.0, 0.25], "wrap_end_m": [0.0, 32.0, 0.25], "levels": [1, 3, 1],
	"column_height": [2.1, 4.0, 0.1], "column_spacing": [1.2, 4.0, 0.1], "rail_height": [0.9, 1.2, 0.05],
	"connection_at": [0.0, 1.0, 0.01], "connection_width": [0.9, 3.0, 0.1],
}
const OPTIONS := {
	"cover": [["none", "None"], ["roof", "Roof"], ["flat", "Flat roof"], ["pergola", "Pergola"], ["awning", "Awning"]],
	"screen": [["none", "None"], ["insect", "Insect screens"], ["privacy", "Privacy screens"]],
	"columns": [["auto", "Automatic"], ["corners", "Corners"], ["evenly", "Evenly"], ["none", "None"]],
	"post_style": [["square", "Square"], ["chamfer", "Chamfered"], ["round", "Round"], ["iron", "Iron"]],
	"bracket_style": [["knee", "Knee brace"], ["curve", "Curved"], ["scroll", "Scroll"]],
	"skirt": [["none", "Open"], ["lattice", "Lattice"], ["boards", "Boards"], ["brick", "Masonry"]],
	"rail_sides": [["outer_and_sides", "All sides"], ["outer", "Front only"], ["none", "None"]],
	"rail_infill": [["balusters", "Balusters"], ["cable", "Cables"], ["glass", "Glass"], ["iron", "Wrought iron"],
		["lattice", "Lattice"], ["boards", "Boards"], ["brick", "Brick"]],
	"connection": [["auto", "Automatic"], ["stair", "Steps"], ["ramp", "Ramp"], ["none", "None"]],
	"connection_side": [["auto", "Automatic"], ["front", "Front"], ["start", "One side"], ["end", "Other side"]],
	"door": [["auto", "Automatic"], ["none", "None"]],
}
## [id, label, group, unit]; the ranges and options are above.
const PROPERTIES: Array = [
	["width_m", "Width", "size", "m"], ["depth_m", "Depth", "size", "m"], ["lift_m", "Floor height", "size", "m"],
	["full_width", "Whole wall", "size", ""], ["wrap_start_m", "Round one corner", "size", "m"],
	["wrap_end_m", "Round the other corner", "size", "m"], ["levels", "Levels", "size", ""],
	["cover", "Cover", "cover", ""], ["column_height", "Cover height", "cover", "m"], ["screen", "Screens", "cover", ""],
	["columns", "Posts", "posts", ""], ["column_spacing", "Post spacing", "posts", "m"], ["post_style", "Post style", "posts", ""],
	["brackets", "Brackets", "posts", ""], ["bracket_style", "Bracket style", "posts", ""], ["skirt", "Skirt", "posts", ""],
	["rail_sides", "Rails", "rails", ""], ["rail_infill", "Infill", "rails", ""], ["rail_height", "Rail height", "rails", "m"],
	["connection", "Way down", "access", ""], ["connection_side", "Side", "access", ""], ["connection_at", "Place", "access", ""],
	["connection_width", "Width", "access", "m"], ["door", "Door", "access", ""],
]


# --- presets and values -------------------------------------------------------


static func preset(id: StringName) -> Dictionary:
	for row in PRESETS:
		if row["id"] == id:
			return row
	return {}


## The preset a row wears; rows from elsewhere get the plain one of their type.
static func preset_of(row: Dictionary) -> Dictionary:
	var found := preset(StringName(str(row.get("preset", ""))))
	if not found.is_empty() and found["type"] == str(row.get("type", "")):
		return found
	match str(row.get("type", "")):
		"porch":
			return preset(&"porch_open")
		"balcony":
			return preset(&"balcony_plain")
		"loggia":
			return preset(&"balcony_recessed")
	return preset(&"deck_raised")


static func label_of(row: Dictionary) -> String:
	return "Awning" if str(row.get("type", "")) == "awning" else str(preset_of(row)["label"])


## The label as a name in a sentence.
static func name_of(row: Dictionary) -> String:
	return label_of(row) + (" balcony" if str(row.get("type", "")) in ["balcony", "loggia"] else "")


static func is_mine(row: Variant) -> bool:
	return AttachmentRules.is_usable(row) and str(row["type"]) in TYPES


## A choice, as the row has it, as its preset has it, or the usual one. Values this build
## doesn't know read as the usual one and stay stored.
static func param(row: Dictionary, key: String) -> Variant:
	if key == "cover" and str(row.get("type", "")) == "awning":
		return "awning"
	var usual: Variant = (preset_of(row)["params"] as Dictionary).get(key, DEFAULTS[key])
	var params: Dictionary = row.get("params", {})
	if not params.has(key):
		return _studio(params, key, usual)
	var value: Variant = params[key]
	if OPTIONS.has(key):
		if key == "skirt" and value is bool:
			return usual if value else "none"
		if key == "rail_infill" and str(value) == "panel":
			return "boards"
		return str(value) if has_option(key, str(value)) else usual
	if usual is bool:
		return bool(value) if value is bool or value is int or value is float else usual
	if not (value is int or value is float) or not is_finite(float(value)):
		return usual
	var span: Array = RANGES[key]
	return clampi(int(value), span[0], span[1]) if usual is int else clampf(float(value), span[0], span[1])


## Names the Studio's records use for the same things.
static func _studio(params: Dictionary, key: String, usual: Variant) -> Variant:
	if key == "columns" and params.has("support_columns"):
		return {"always": "evenly", "none": "none"}.get(str(params["support_columns"]), "auto")
	if key == "columns" and params.get("support_posts") is bool and not params["support_posts"]:
		return "none"
	if key == "rail_infill" and params.get("parapet") is bool and params["parapet"]:
		return "boards"
	return usual


static func has_option(key: String, value: String) -> bool:
	return (OPTIONS[key] as Array).any(func(option: Array) -> bool: return option[0] == value)


static func depth_of(row: Dictionary) -> float:
	var depth := float(row["depth_m"])
	return depth if depth > 0.0 else float(preset_of(row)["depth"])


static func width_of(row: Dictionary) -> float:
	var width := float(row["width_m"])
	return width if width > 0.0 else float(preset_of(row)["width"])


static func is_juliet(row: Dictionary) -> bool:
	return str(row["type"]) == "balcony" and depth_of(row) < JULIET


# --- finishes -----------------------------------------------------------------


## What a component is made of now: the player's choice while it suits the part, else the
## preset's, else the kit's usual one.
static func finish(row: Dictionary, slot: StringName) -> StringName:
	var chosen := StringName(str((row.get("finishes", {}) as Dictionary).get(String(slot), "")))
	if chosen != &"" and _suits(row, slot, chosen):
		return chosen
	return usual_finish(row, slot)


static func usual_finish(row: Dictionary, slot: StringName) -> StringName:
	var own: Dictionary = preset_of(row).get("finishes", {})
	if own.has(String(slot)) and _suits(row, slot, own[String(slot)]):
		return own[String(slot)]
	match slot:
		&"infill":
			return Kit.default_key(StringName(str(param(row, "rail_infill"))))
		&"post":
			var style := StringName(str(param(row, "post_style")))
			return Finishes.key(&"bx_iron") if style == &"iron" else Kit.default_key(style)
		&"bracket":
			return Kit.default_key(StringName(str(param(row, "bracket_style"))))
		&"skirt":
			var style := StringName(str(param(row, "skirt")))
			return Finishes.default_key(slot) if style == &"none" else Kit.default_key(style)
		&"roof":
			match str(param(row, "cover")):
				"pergola":
					return &"bx_board_cedar"
				"awning":
					return &"bx_cover_stripe"
	return Finishes.default_key(slot)


## What the panel offers for a component as it is built now.
static func offers(row: Dictionary, slot: StringName) -> Array[StringName]:
	var style := &""
	match slot:
		&"infill":
			style = StringName(str(param(row, "rail_infill")))
		&"skirt":
			style = StringName(str(param(row, "skirt")))
	var out: Array[StringName] = Kit.materials(style) if style != &"" and style != &"none" else Finishes.choices(slot)
	if slot == &"roof" and str(param(row, "cover")) == "pergola":
		out = [&"bx_board_cedar", &"bx_board_oak", &"bx_board_weathered", &"bx_board_painted", &"bx_metal_painted"]
	elif slot == &"roof" and str(param(row, "cover")) == "awning":
		out = [&"bx_cover_stripe", &"bx_cover_fabric"]
	return out


## Lattice can't be glass: a finish of another build style waits until that style is back.
## Palette ids of the Studio are always taken.
static func _suits(row: Dictionary, slot: StringName, key: StringName) -> bool:
	if not Finishes.is_key(key):
		return BuildingMaterials.ALBEDO.has(key)
	return not slot in [&"infill", &"skirt", &"roof"] or Finishes.parse(key)["id"] in offers(row, slot)


# --- changing a row -----------------------------------------------------------


## The host's own length for a row: its wall, roof or the platform it hangs on; 0 without one.
static func host_length(plan: BlockPlan, row: Dictionary) -> float:
	var host: Dictionary = row["host"]
	match str(host["kind"]):
		AttachmentRules.WALL, AttachmentRules.ROOF:
			var frame := plan.frame_of(int(host["sid"]))
			if frame.is_empty():
				return 0.0
			return float(frame["w"]) if int(host["face"]) == BuildDetail.FACE_ROOF else BlockPlan.side_length(frame, int(host["face"]))
		AttachmentRules.ATTACHMENT:
			for shape in plan.platforms():
				if int(shape["id"]) == int(host["sid"]) and not (shape["rects"] as Array).is_empty():
					var rect: Rect2 = shape["rects"][0]
					return rect.size.x if int(host["face"]) % 2 == 0 else rect.size.y
	return 0.0


## Set one property on a row (changed in place). False for a value that makes no sense.
static func set_value(plan: BlockPlan, row: Dictionary, key: String, value: Variant) -> bool:
	var host: Dictionary = row["host"]
	if key in SIZE_KEYS or key in WRAP_KEYS:
		if not (value is int or value is float) or not is_finite(float(value)):
			return false
		var span: Array = RANGES[key]
		var metres := snappedf(clampf(float(value), span[0], span[1]), AttachmentRules.SNAP_M)
		if key in WRAP_KEYS:
			if str(host["kind"]) != AttachmentRules.WALL:
				return false
			if metres < 0.5:
				host.erase(key)
			else:
				host[key] = metres
			return true
		if key == "width_m":
			(row["params"] as Dictionary)["full_width"] = false
		row[key] = metres
		return true
	if not DEFAULTS.has(key):
		return false
	var params: Dictionary = row["params"]
	if OPTIONS.has(key):
		if not has_option(key, str(value)):
			return false
		params[key] = str(value)
	elif DEFAULTS[key] is bool:
		params[key] = bool(value)
	else:
		if not (value is int or value is float) or not is_finite(float(value)):
			return false
		var span: Array = RANGES[key]
		params[key] = clampi(roundi(float(value)), span[0], span[1]) if DEFAULTS[key] is int \
			else snappedf(clampf(float(value), span[0], span[1]), 0.01)
	return true


static func set_finish(row: Dictionary, slot: String, key: String) -> bool:
	if not StringName(slot) in Finishes.COMPONENTS:
		return false
	var finishes: Dictionary = row["finishes"]
	if key.is_empty():
		finishes.erase(slot)
	elif Finishes.is_key(StringName(key)) or BuildingMaterials.ALBEDO.has(StringName(key)):
		finishes[slot] = key
	else:
		return false
	return true


## Another preset of the same type: its choices and size, the row's place and finishes.
static func wear(row: Dictionary, id: StringName) -> bool:
	var next := preset(id)
	if next.is_empty() or next["type"] != str(row["type"]):
		return false
	row["preset"] = String(id)
	row["params"] = {}
	row["depth_m"] = float(next["depth"])
	row["lift_m"] = float(next["lift"])
	var host: Dictionary = row["host"]
	for key in WRAP_KEYS:
		host.erase(key)
	if next.has("wrap") and str(host["kind"]) == AttachmentRules.WALL:
		_set_wraps(host, next["wrap"])
	if is_juliet(row) or width_of(row) < 1.0:
		row["width_m"] = float(next["width"])
	return true


static func _set_wraps(host: Dictionary, wrap: Array) -> void:
	for i in 2:
		if float(wrap[i]) > 0.0:
			host[WRAP_KEYS[i]] = float(wrap[i])


## Put a row between `from` and `to` metres along a host edge, keeping what follows an end.
static func put(row: Dictionary, length: float, from: float, to: float) -> void:
	var host: Dictionary = row["host"]
	var there := AttachmentRules.wall_host(0, 0, 0, length, (from + to) * 0.5)
	host["from"] = there["from"]
	host["at_m"] = there["at_m"]
	row["width_m"] = snappedf(to - from, AttachmentRules.SNAP_M)


# --- where a new one goes -----------------------------------------------------


static func make(id: int, wanted: Dictionary, host: Dictionary, width: float, depth: float) -> Dictionary:
	var row := AttachmentRules.make(id, wanted["type"], host, width, depth, wanted["lift"])
	row["preset"] = String(wanted["id"])
	return row


## A new row for a drag over `rect` (plan metres) or, with an empty one, a click at `point`.
## `hit` is what was pressed, as BlockBuilder.pick() has it. {} with `why` when it can't go there.
static func placed(plan: BlockPlan, id: int, wanted: Dictionary, hit: Dictionary, rect: Rect2, why: Array = []) -> Dictionary:
	var point := Vector2(hit["point"].x, hit["point"].z)
	var clicked := maxf(rect.size.x, rect.size.y) < 0.4
	var level := 0
	if hit["kind"] == &"block":
		level = (hit["cell"] as Vector3i).y
		if int(hit["dir"]) == BlockPlan.DIR_UP:
			if wanted["type"] == "deck":
				return _on_roof(plan, id, wanted, hit["cell"], point, rect, clicked, why)
			if wanted["type"] != "balcony":
				why.append("Start on a wall or on the ground beside one.")
				return {}
	elif wanted.has("storey") and plan.level_count() > int(wanted["storey"]):
		level = int(wanted["storey"])
	if wanted.has("roof"):
		why.append("A rooftop deck goes on a flat roof.")
		return {}
	if wanted["type"] in ["balcony", "loggia"] and level == 0:
		why.append("A balcony goes on an upper floor. Point at a wall upstairs." if plan.level_count() > 1 else "A balcony needs an upper floor. Add a storey first.")
		return {}
	var area := Rect2(point, Vector2.ZERO) if clicked else rect
	var wall := wall_for(plan, hit, area, level, CLICK_REACH if clicked else REACH)
	if wall.is_empty():
		if wanted["type"] in ["balcony", "loggia"] or wanted.has("storey"):
			why.append("Start on an upper wall.")
			return {}
		var platform := _platform_edge(plan, area, level)
		if not platform.is_empty():
			return _on_platform(id, wanted, platform, area, clicked)
		var size := Vector2(wanted["width"], wanted["depth"]) if clicked else rect.size.max(Vector2.ONE)
		var middle := point if clicked else rect.get_center()
		return make(id, wanted, AttachmentRules.ground_host(middle, 0), size.x, size.y)
	var dir: int = wall["dir"]
	var frame: Dictionary = wall["frame"]
	var length := BlockPlan.side_length(frame, dir)
	var span := edge_span(plan, frame, dir, area)
	var width: float = wanted["width"]
	var depth: float = wanted["depth"]
	var from: float = span["from"]
	var to: float = span["to"]
	var wraps: Array = (wanted.get("wrap", [0.0, 0.0]) as Array).duplicate()
	if clicked:
		var middle := clampf((from + to) * 0.5, minf(width * 0.5, length * 0.5), maxf(length - width * 0.5, length * 0.5))
		if float(wraps[1]) > 0.0 and float(wraps[0]) <= 0.0 and middle < length * 0.5:
			wraps = [wraps[1], wraps[0]]
		from = maxf(0.0, middle - width * 0.5)
		to = minf(length, middle + width * 0.5)
	else:
		if not is_juliet({"type": wanted["type"], "depth_m": depth}):
			depth = clampf(maxf(float(span["out"]), 0.75), 0.75, RANGES["depth_m"][1])
		if float(span["behind"]) >= 0.5:
			# Drawn round a corner: it runs back along the side.
			if from < -0.4:
				wraps[0] = maxf(float(wraps[0]), snappedf(span["behind"], STEP))
			if to > length + 0.4:
				wraps[1] = maxf(float(wraps[1]), snappedf(span["behind"], STEP))
		from = clampf(from, 0.0, length)
		to = clampf(to, 0.0, length)
		if to - from < 1.0:
			var middle := clampf((from + to) * 0.5, minf(0.5, length * 0.5), maxf(length - 0.5, length * 0.5))
			from = maxf(0.0, middle - 0.5)
			to = minf(length, middle + 0.5)
	var host := AttachmentRules.wall_host(int(frame["id"]), dir, level - int(frame["base"]), length, (from + to) * 0.5)
	_set_wraps(host, wraps)
	return make(id, wanted, host, snappedf(to - from, STEP) if clicked else to - from, depth)


## Where a rectangle lies along a wall: {from, to, out, behind} in metres.
static func edge_span(plan: BlockPlan, frame: Dictionary, dir: int, area: Rect2) -> Dictionary:
	var line := wall_line(frame, dir)
	var axis := 0 if dir % 2 == 0 else 1
	var start := float(frame["x"] if axis == 0 else frame["z"])
	var low := area.position[1 - axis] - line
	var high := area.end[1 - axis] - line
	if dir == 0 or dir == 3:
		var turned := -high
		high = -low
		low = turned
	return {"from": area.position[axis] - start, "to": area.end[axis] - start, "out": high, "behind": -low}


## The line a wall of a part, or of a cut-out facing into it, stands on.
static func wall_line(frame: Dictionary, dir: int) -> float:
	var sides := [float(frame["z"]), float(frame["x"]) + float(frame["w"]), float(frame["z"]) + float(frame["d"]), float(frame["x"])]
	return sides[(dir + 2) % 4 if frame.get("cut", false) else dir]


static func wall_for(plan: BlockPlan, hit: Dictionary, area: Rect2, level: int, reach: float) -> Dictionary:
	if hit["kind"] == &"block" and int(hit["dir"]) < 4:
		var cell: Vector3i = hit["cell"]
		if plan.in_tower(cell):
			return {}
		var frame := plan.frame_at(cell, hit["dir"])
		return {} if frame.is_empty() else {"frame": frame, "dir": hit["dir"]}
	var best: Dictionary = {}
	var score := INF
	for cell: Vector3i in plan.cells:
		if cell.y != level or plan.in_tower(cell):
			continue
		for dir in 4:
			if not plan.exposed(cell, dir):
				continue
			var rect := plan.rect_of(cell.x, cell.z)
			var middle := rect.get_center() + Vector2(BlockPlan.DIRS[dir]) * rect.size * 0.5
			var half := Vector2(rect.size.x * 0.5, 0.0) if dir % 2 == 0 else Vector2(0.0, rect.size.y * 0.5)
			var near := middle.clamp(area.position - half, area.end + half)
			var gap := middle.distance_to(near)
			# The wall has to lie on the near side: what is drawn stands in front of it.
			var ahead := (area.get_center() - middle).dot(Vector2(BlockPlan.DIRS[dir]))
			if gap > reach or ahead < -0.05:
				continue
			var shared := minf(area.end[dir % 2], (middle + half)[dir % 2]) - maxf(area.position[dir % 2], (middle - half)[dir % 2])
			var value := gap * 4.0 - maxf(0.0, shared) - minf(area.size[dir % 2], 30.0) * 0.05 + middle.distance_to(area.get_center()) * 0.05
			if value < score:
				score = value
				best = {"frame": plan.frame_at(cell, dir), "dir": dir}
	return best


static func _on_roof(plan: BlockPlan, id: int, wanted: Dictionary, cell: Vector3i, point: Vector2, rect: Rect2, clicked: bool, why: Array) -> Dictionary:
	var mass := plan.mass_of(cell)
	if mass.is_empty() or plan.in_tower(cell):
		return {}
	if not is_level_roof(plan, cell):
		why.append("A rooftop deck needs a flat roof or a terrace. Change the roof of this part first.")
		return {}
	var room := BlockMass.area(mass)
	var size := Vector2(wanted["width"], wanted["depth"]) if clicked else rect.size.max(Vector2.ONE)
	size = size.min(room.size - Vector2.ONE * 0.8).max(Vector2.ONE)
	var middle := (point if clicked else rect.get_center()).clamp(room.position + size * 0.5, room.end - size * 0.5)
	var host := AttachmentRules.roof_host(int(mass["id"]), cell.y - int(mass["base"]), room.size.x, middle.x - room.position.x, middle.y - room.position.y)
	return make(id, wanted, host, size.x, size.y)


static func is_level_roof(plan: BlockPlan, cell: Vector3i) -> bool:
	if plan.has(cell + Vector3i.UP) or not plan.has(cell) or plan.in_tower(cell):
		return false
	var mass := plan.mass_of(cell)
	if mass.is_empty():
		return not plan.roof_of(cell) in BlockPlan.PITCHED
	if int(mass["base"]) + int(mass["floors"]) - 1 > cell.y:
		return true
	return not StringName(str(plan.look_of(mass).get("roof", mass["roof"]))) in BlockPlan.PITCHED


## A platform beside which a drag begins, so the new one hangs on its edge.
static func _platform_edge(plan: BlockPlan, area: Rect2, level: int) -> Dictionary:
	var best: Dictionary = {}
	for shape in plan.platforms():
		if int(shape["level"]) != level or (shape["rects"] as Array).is_empty() or shape["kind"] == AttachmentRules.ROOF:
			continue
		var rect: Rect2 = shape["rects"][0]
		if not rect.grow(REACH * 0.6).intersects(area.grow(0.01)):
			continue
		var off := area.get_center() - rect.get_center()
		var dir := 0
		if absf(off.x) / rect.size.x > absf(off.y) / rect.size.y:
			dir = 1 if off.x > 0.0 else 3
		elif off.y > 0.0:
			dir = 2
		best = {"shape": shape, "dir": dir, "rect": rect}
	return best


static func _on_platform(id: int, wanted: Dictionary, edge: Dictionary, area: Rect2, clicked: bool) -> Dictionary:
	var rect: Rect2 = edge["rect"]
	var dir: int = edge["dir"]
	var axis := dir % 2
	var length := rect.size[axis]
	var width := minf(float(wanted["width"]), length) if clicked else minf(area.size[axis], length)
	var middle := clampf(area.get_center()[axis] - rect.position[axis], width * 0.5, length - width * 0.5)
	var depth := float(wanted["depth"]) if clicked else clampf(area.size[1 - axis], 0.75, 8.0)
	var row := make(id, wanted, AttachmentRules.attachment_host(int(edge["shape"]["id"]), dir, length, middle), width, depth)
	row["lift_m"] = 0.0
	return row


## The best free wall for a preset, for the button without a drag, and to move a lost one.
static func best_wall(plan: BlockPlan, wanted: Dictionary, near: Dictionary, part: int, why: Array = []) -> Dictionary:
	var levels := plan.level_count()
	var level := mini(int(wanted.get("storey", 0)), levels - 1)
	if wanted["type"] in ["balcony", "loggia"] and levels < 2:
		why.append("A balcony needs an upper floor. Add a storey first.")
		return {}
	if not near.is_empty() and int(near.get("face", -1)) in range(4):
		var key := plan.face_of(near)
		if key.y >= 0 and (key.y > 0 or not wanted["type"] in ["balcony", "loggia"]):
			return _hit(plan, Vector3i(key.x, key.y, key.z), key.w)
	var door := plan.auto_door()
	var best: Dictionary = {}
	var score := INF
	for cell: Vector3i in plan.cells:
		if plan.in_tower(cell):
			continue
		if wanted.has("roof"):
			if is_level_roof(plan, cell):
				var mass := plan.mass_of(cell)
				var value := (0.0 if int(mass.get("id", 0)) == part else 50.0) - cell.y * 10.0 \
					+ plan.rect_of(cell.x, cell.z).get_center().distance_to(BlockMass.area(mass).get_center() if not mass.is_empty() else Vector2.ZERO)
				if value < score:
					score = value
					best = _hit(plan, cell, BlockPlan.DIR_UP)
			continue
		if cell.y != level:
			continue
		for dir in 4:
			if not plan.exposed(cell, dir) or not plan.stood_on(cell, dir).is_empty():
				continue
			var hit := _hit(plan, cell, dir)
			var at := Vector2(hit["point"].x, hit["point"].z)
			var frame := plan.frame_at(cell, dir)
			var middle := BlockMass.area(frame).get_center()
			var value: float = [0.0, 6.0, 3.0, 6.0][dir] + absf((at - middle)[dir % 2]) + (0.0 if int(plan.mass_of(cell).get("id", 0)) == part else 20.0)
			if wanted["type"] == "porch" and door == Vector4i(cell.x, 0, cell.z, dir):
				value -= 30.0
			elif wanted["type"] == "deck" and level == 0:
				# The front is for the porch; a deck looks at the garden.
				value += [12.0, 0.0, 0.0, 0.0][dir]
			if value < score:
				score = value
				best = hit
	if best.is_empty():
		why.append("A rooftop deck needs a flat roof or a terrace." if wanted.has("roof") else "There is no free wall for it.")
	return best


static func _hit(plan: BlockPlan, cell: Vector3i, dir: int) -> Dictionary:
	var rect := plan.rect_of(cell.x, cell.z)
	var at := rect.get_center()
	if dir < 4:
		at += Vector2(BlockPlan.DIRS[dir]) * rect.size * 0.5
	return {"kind": &"block", "cell": cell, "dir": dir, "point": Vector3(at.x, plan.level_base(cell.y + 1) if dir > 3 else plan.level_base(cell.y) + 1.0, at.y)}


# --- plans that change under it -----------------------------------------------


## Rows on mirrored parts, {sid: size}: sides, ends and corners swapped as VolumeEdits does it.
static func mirror(rows: Array, sizes: Dictionary, sideways: bool) -> void:
	for row: Variant in rows:
		if not AttachmentRules.is_usable(row):
			continue
		var host: Dictionary = row["host"]
		if str(host["kind"]) == AttachmentRules.GROUND or not sizes.has(int(host["sid"])):
			continue
		var face := int(host["face"])
		var ends := (face == BuildDetail.FACE_ROOF and sideways) or (face < 4 and (face % 2 == 0) == sideways)
		if ends:
			match str(host.get("from", BuildDetail.FROM_START)):
				BuildDetail.FROM_START:
					host["from"] = BuildDetail.FROM_END
				BuildDetail.FROM_END:
					host["from"] = BuildDetail.FROM_START
				_:
					host["at_m"] = -float(host["at_m"])
			var wraps := [host.get(WRAP_KEYS[0]), host.get(WRAP_KEYS[1])]
			for i in 2:
				if wraps[1 - i] == null:
					host.erase(WRAP_KEYS[i])
				else:
					host[WRAP_KEYS[i]] = wraps[1 - i]
			var params: Dictionary = row["params"]
			if params.has("connection_at"):
				params["connection_at"] = 1.0 - float(params["connection_at"])
			if params.has("connection_side"):
				params["connection_side"] = {"start": "end", "end": "start"}.get(params["connection_side"], params["connection_side"])
		elif face < 4:
			host["face"] = (face + 2) % 4
		elif host.has("across_m"):
			host["across_m"] = (sizes[int(host["sid"])] as Vector2).y - float(host["across_m"])


## Remember where rows on walls and roofs are while the plan has no parts to name.
static func hold(plan: BlockPlan) -> void:
	for shape in plan.attached():
		if not shape["kind"] in [AttachmentRules.WALL, AttachmentRules.ROOF] or shape["status"] == AttachmentRules.LOST:
			continue
		var roof: bool = shape["kind"] == AttachmentRules.ROOF
		var at: Vector2 = (shape["rects"][0] as Rect2).get_center() if roof else shape["anchor"]
		for row: Variant in plan.attachments:
			if AttachmentRules.is_usable(row) and int(row["id"]) == int(shape["id"]):
				row["held"] = {"x_m": at.x, "z_m": at.y, "level": int(shape["level"]) - (1 if roof else 0),
					"face": BlockPlan.DIR_UP if roof else int(shape["dir"])}


## Find those places again among new parts.
static func rebind(plan: BlockPlan) -> void:
	for row: Variant in plan.attachments:
		if not AttachmentRules.is_usable(row) or not row.get("held") is Dictionary:
			continue
		var held: Dictionary = row["held"]
		row.erase("held")
		var dir := int(held["face"])
		var at := Vector2(float(held["x_m"]), float(held["z_m"]))
		var way := Vector2(BlockPlan.DIRS[dir]) if dir < 4 else Vector2.ZERO
		var inside := plan.cell_at(at - way * 0.1)
		var cell := Vector3i(inside.x, int(held["level"]), inside.y)
		var host: Dictionary = row["host"]
		var mass := plan.mass_of(cell)
		if mass.is_empty():
			host["sid"] = 0
			continue
		if dir > 3:
			var room := BlockMass.area(mass)
			host.merge(AttachmentRules.roof_host(int(mass["id"]), cell.y - int(mass["base"]), room.size.x,
				at.x - room.position.x, at.y - room.position.y), true)
			continue
		var frame := plan.frame_at(cell, dir)
		var start := float(frame["x"] if dir % 2 == 0 else frame["z"])
		host.merge(AttachmentRules.wall_host(int(frame["id"]), dir, cell.y - int(frame["base"]),
			BlockPlan.side_length(frame, dir), at[dir % 2] - start), true)
