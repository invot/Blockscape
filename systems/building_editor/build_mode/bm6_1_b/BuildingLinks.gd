extends RefCounted
## Build mode BM6.1: what a building does about the paths that end at it, and about parts
## and neighbours that stand in front of its windows. Works out the openings that are
## wanted; LinkRules (CR-100) brings the stored rows in line, BlockPlan shows them.
##
## Pure rules: nothing here reads the city, takes an id or charges anything.
##
## A path end is {source, point: Vector3, tangent: Vector2 (out of the path), width_m}.
## `at` is where the plan stands: plan metres (x, height above the floor, z) to the world.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const PlatformLayout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")

const DOORS: Array[String] = ["door", "double", "arch"]
const CLOSED := "closed"
const CLEAR := "clear"
const PAVING := "paving"
const YARD := "yard"
const BLOCKED_TEXT := "Your own part is where the path arrives."

## Path width from which the door grows. The width now decides, not the way there.
const DOUBLE_FROM := 2.0
const ARCH_FROM := 3.0
const DOUBLE_WIDTH := 1.7
const ARCH_WIDTH := 2.0
## Narrower than this is no double door.
const DOUBLE_LEAST := 1.4
## Paths that arrive closer together than this share one door.
const GAP := 0.6
## How far from the wall, and how much askew, a path may end and still mean the wall.
const REACH := 1.2
const FACING := 0.5
## Floor above path, metres: the ordinary doorstep, the highest flight, the highest ramp.
const LEVEL := 0.2
const STEPS_MOST := 1.5
const RAMP_MOST := 0.6
## A path may lie this much above the floor and still lead in.
const ABOVE := 0.25
const RISER := 0.17
const TREAD := 0.3
const RAMP_SLOPE := 12.0
## Air a window needs in front of it.
const AIR := 0.6


static func is_door(row: Variant) -> bool:
	return LinkRules.is_usable(row) and str(row.get("kind", "")) in DOORS


# --- places -------------------------------------------------------------------


static func track(sid: int, face: int, storey: int) -> String:
	return "%d:%d:%d" % [sid, face, storey]


## The place of a row in the terms of an `overrides` row, or {}.
static func place(row: Dictionary) -> Dictionary:
	var bits := str(row.get("track", "")).split(":")
	if bits.size() != 3 or not (bits[0].is_valid_int() and bits[1].is_valid_int() and bits[2].is_valid_int()):
		return {}
	var value: Dictionary = row.get("value", {})
	var out := {"sid": int(bits[0]), "face": int(bits[1]), "storey": int(bits[2]),
		"from": BuildDetail.FROM_START, "at_m": float(row["at_m"])}
	if str(value.get("from", "")) in [BuildDetail.FROM_START, BuildDetail.FROM_END, BuildDetail.FROM_CENTER]:
		out["from"] = str(value["from"])
		out["at_m"] = float(value.get("off_m", 0.0))
	return out


## Metres from the start of its wall, now.
static func along(plan: BlockPlan, row: Dictionary) -> float:
	var there := place(row)
	var frame := plan.frame_of(int(there["sid"])) if not there.is_empty() else {}
	return float(row["at_m"]) if frame.is_empty() else BuildDetail.resolve(there, BlockPlan.side_length(frame, int(there["face"])))


## After a wall changed its length, every row counts from the end it follows again.
static func settle(plan: BlockPlan, rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		if is_door(row):
			row = (row as Dictionary).duplicate(true)
			row["at_m"] = snappedf(along(plan, row), LinkRules.SNAP_M)
		out.append(row)
	return out


static func _anchor(value: Dictionary, length: float, at_m: float) -> void:
	var where := BuildDetail.anchor(length, at_m)
	value["from"] = where["from"]
	# Exact, not on the eighth of a metre: the door has to meet the path.
	match str(where["from"]):
		BuildDetail.FROM_END:
			value["off_m"] = snappedf(length - at_m, LinkRules.SNAP_M)
		BuildDetail.FROM_CENTER:
			value["off_m"] = snappedf(at_m - length * 0.5, LinkRules.SNAP_M)
		_:
			value["off_m"] = snappedf(at_m, LinkRules.SNAP_M)


# --- a path end on a wall -----------------------------------------------------


## The ground wall a path end means: {key, along, gap}, or {} when it means none.
static func wall_at(plan: BlockPlan, at: Transform3D, end: Dictionary) -> Dictionary:
	var local := at.affine_inverse() * (end["point"] as Vector3)
	var point := Vector2(local.x, local.z)
	var way: Vector2 = end["tangent"]
	var turned := at.basis.inverse() * Vector3(way.x, 0.0, way.y)
	way = Vector2(turned.x, turned.z).normalized()
	# At the edge or the steps of a porch it means the door behind that.
	var over := _over_platform(plan, point)
	if not over.is_empty():
		if over.has("key"):
			over["rise"] = minf(-local.y, STEPS_MOST)
			return over
		point = over["point"]
	var best: Dictionary = {}
	var score := INF
	var shadow := plan.outer_columns()
	for cell: Vector3i in plan.cells:
		if cell.y != 0:
			continue
		for dir in 4:
			if not plan.shows_wall(cell, dir):
				continue
			var facing := -Vector2(BlockPlan.DIRS[dir]).dot(way)
			if facing < FACING:
				continue
			var outer := plan.outer_face(cell, dir, shadow)
			if outer.y < 0:
				continue
			# Under an overhang the path ends at the edge of what stands above.
			var rect := plan.rect_of(cell.x, cell.z)
			var rim := plan.rect_of(outer.x, outer.z)
			var from := rect.position.x if dir % 2 == 0 else rect.position.y
			var to := rect.end.x if dir % 2 == 0 else rect.end.y
			var here := point.x if dir % 2 == 0 else point.y
			var line: float = [rim.position.y, rim.end.x, rim.end.y, rim.position.x][dir]
			var wall: float = [rect.position.y, rect.end.x, rect.end.y, rect.position.x][dir]
			var side := 1.0 if dir == 1 or dir == 2 else -1.0
			var across := ((point.y if dir % 2 == 0 else point.x) - line) * side
			var inner := ((point.y if dir % 2 == 0 else point.x) - wall) * side
			if inner < -REACH or across > REACH:
				continue
			var beside := maxf(0.0, maxf(from - here, here - to))
			if beside > 0.3:
				continue
			var far := beside + absf(across if across > 0.0 else minf(inner, 0.0)) + (1.0 - facing) * 0.5
			if far < score - 0.001:
				score = far
				best = {"key": Vector4i(cell.x, 0, cell.z, dir), "along": here, "rise": -local.y, "gap": across}
	return best


## A point on, or just in front of, a deck or porch on the ground: {key, along, gap} of the
## door it has, else {point: where its wall is}. {} when there is none.
static func _over_platform(plan: BlockPlan, point: Vector2) -> Dictionary:
	if plan.attachments.is_empty():
		return {}
	var best: Dictionary = {}
	var near := REACH
	for shape in plan.platforms():
		if shape["kind"] != AttachmentRules.WALL or int(shape["level"]) > 0:
			continue
		for outline: PackedVector2Array in shape.get("outlines", []):
			var off := 0.0
			if not Geometry2D.is_point_in_polygon(point, outline):
				off = INF
				for i in outline.size():
					off = minf(off, point.distance_to(Geometry2D.get_closest_point_to_segment(point, outline[i], outline[(i + 1) % outline.size()])))
			if off <= near:
				near = off
				best = shape
	if best.is_empty():
		return {}
	var gap := 1000.0
	var out: Dictionary = {}
	for door: Dictionary in best["doors"]:
		var key: Vector4i = door["key"]
		var at: Vector2 = door["at"]
		if at.distance_to(point) < gap and plan.shows_wall(Vector3i(key.x, key.y, key.z), key.w):
			gap = at.distance_to(point)
			out = {"key": key, "along": at[key.w % 2], "gap": 0.0}
	if not out.is_empty():
		return out
	var there := PlatformLayout.local(best, point)
	return {"point": PlatformLayout.area_of(best, clampf(there.x, best["from"], best["to"]), 0.0, 0.0, 0.0).position}


# --- what is wanted -----------------------------------------------------------


## Which door a path of `path_m` gets on a wall bay with `room` metres for one.
static func kind_for(path_m: float, room: float) -> String:
	if path_m < DOUBLE_FROM - 0.001 or room < DOUBLE_LEAST:
		return "door"
	return "double" if path_m < ARCH_FROM - 0.001 else "arch"


static func width_of(kind: String, single: float, room: float) -> float:
	match kind:
		"double":
			return minf(maxf(DOUBLE_WIDTH, single), room)
		"arch":
			return minf(maxf(ARCH_WIDTH, single), room)
	return minf(single, room)


## The doors these path ends ask for on a plan without links:
## {wanted: for LinkRules.resolve(), issues, served: sources a hand-made door serves}.
static func wanted_doors(plan: BlockPlan, at: Transform3D, ends: Array) -> Dictionary:
	var asked: Array = []
	var issues: Array[Dictionary] = []
	var served: Array[String] = []
	var rises: Dictionary = {}
	var door := plan.auto_door()
	for end: Dictionary in ends:
		var found := wall_at(plan, at, end)
		if found.is_empty():
			continue
		var key: Vector4i = found["key"]
		var cell := Vector3i(key.x, 0, key.z)
		var source := str(end["source"])
		if plan.in_tower(cell):
			if key != door:
				issues.append(_issue("The path ends at the round tower, which has no door on this side.", "Lead it to a straight wall.", end))
			continue
		if not plan.leads_outside(cell, key.w):
			continue
		var frame := plan.frame_at(cell, key.w)
		var origin := float(frame["x"] if key.w % 2 == 0 else frame["z"])
		var name := track(int(frame["id"]), key.w, 0)
		var at_m := snappedf(float(found["along"]) - origin, LinkRules.SNAP_M)
		if float(found["rise"]) > STEPS_MOST:
			issues.append(_issue("The path ends %.1f m below the floor, too deep for steps." % float(found["rise"]), "Raise the ground there or lead the path to another wall.", end))
			continue
		if float(found["rise"]) < -ABOVE:
			issues.append(_issue("The path ends %.1f m above the floor of the building." % -float(found["rise"]), "Lower the ground there or lead the path to another wall.", end))
			continue
		asked.append({"kind": "door", "sources": [source], "track": name, "at_m": at_m, "width_m": float(end["width_m"]), "value": {}})
		rises[source + name] = maxf(float(rises.get(source + name, 0.0)), float(found["rise"]))
	var wanted: Array[Dictionary] = []
	for want in _by_bay(plan, LinkRules.merge_wanted(asked, GAP)):
		var key := bay_of(plan, want)
		if key.y < 0:
			continue
		var cell := Vector3i(key.x, 0, key.z)
		var shown := plan.detail_at(cell, key.w, door)
		var own := plan.faces.has(key)
		if own and shown in [&"door", &"garden_door"]:
			for source: String in want["sources"]:
				served.append(source)
			continue
		var frame := plan.frame_at(cell, key.w)
		var length := BlockPlan.side_length(frame, key.w)
		var bay := plan.bay_on(frame, cell, key.w)
		var single := plan.opening_at(cell, key.w, &"door")
		var room := bay.y - bay.x - 0.35
		if single.is_empty() or room < BlockPlan.DOOR_LEAST - 0.05:
			issues.append(_issue("There is no room for a door where the path ends.", "Lead it to a wider piece of wall.", _of(ends, want)))
			continue
		var path_m := float(want["width_m"])
		var kind := kind_for(path_m, room)
		var width := width_of(kind, float(single["width"]), room)
		if path_m >= DOUBLE_FROM and kind == "door":
			issues.append(_issue("The wall is too narrow for double doors here.", "Lead the path to a wider piece of wall.", _of(ends, want)))
		var rise := 0.0
		for source: String in want["sources"]:
			rise = maxf(rise, float(rises.get(source + str(want["track"]), 0.0)))
		rise = snappedf(rise, LinkRules.SNAP_M)
		var half := width * 0.5 + 0.05
		var at_m := clampf(float(want["at_m"]), minf(bay.x + half, (bay.x + bay.y) * 0.5), maxf(bay.y - half, (bay.x + bay.y) * 0.5))
		var value := {"rise_m": rise, "access": "steps" if rise > LEVEL else "level"}
		_anchor(value, length, at_m)
		want.merge({"kind": kind, "at_m": snappedf(at_m, LinkRules.SNAP_M), "width_m": snappedf(width, LinkRules.SNAP_M),
			"value": value, "prior": String(shown)}, true)
		if own:
			want["blocked"] = true
		wanted.append(want)
	return {"wanted": wanted, "issues": issues, "served": served}


## Two doors never share one bay: contacts that land on the same one become one.
static func _by_bay(plan: BlockPlan, asked: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var at: Dictionary = {}
	for want in asked:
		var key := bay_of(plan, want)
		if at.has(key) and key.y == 0:
			var first: Dictionary = at[key]
			for source: String in want["sources"]:
				if not source in first["sources"]:
					first["sources"].append(source)
			(first["sources"] as Array).sort()
			first["at_m"] = snappedf((float(first["at_m"]) + float(want["at_m"])) * 0.5, LinkRules.SNAP_M)
			first["width_m"] = maxf(float(first["width_m"]), float(want["width_m"]))
			continue
		at[key] = want
		out.append(want)
	return out


## The bay a row or a wanted opening sits on now, y -1 when there is none.
static func bay_of(plan: BlockPlan, row: Dictionary) -> Vector4i:
	var there := place(row)
	if there.is_empty():
		return BlockPlan.NO_FACE
	var frame := plan.frame_of(int(there["sid"]))
	if frame.is_empty():
		return BlockPlan.NO_FACE
	var length := BlockPlan.side_length(frame, int(there["face"]))
	# A path that arrives right at a corner still means this wall.
	var at_m := BuildDetail.resolve(there, length)
	if at_m > -0.31 and at_m < length + 0.31:
		there["from"] = BuildDetail.FROM_START
		there["at_m"] = clampf(at_m, 0.01, length - 0.01)
	return plan.face_of(there)


static func _of(ends: Array, want: Dictionary) -> Dictionary:
	for end: Dictionary in ends:
		if str(end["source"]) in want["sources"]:
			return end
	return {}


static func _issue(text: String, remedy: String, end: Dictionary) -> Dictionary:
	var out := {"severity": LinkRules.ADVISORY, "text": text, "remedy": remedy, "link_id": 0}
	if end.has("point"):
		out["focus"] = end["point"]
	return out


# --- bringing the rows in line ------------------------------------------------


## What the plan's rows become with these path ends: LinkRules.resolve()'s answer. Rows
## of another kind are kept as they are. `leave`: sources that may keep what they have but
## get nothing new; the caller lists them as suggestions.
static func resolve(plan: BlockPlan, at: Transform3D, ends: Array, leave: Array = []) -> Dictionary:
	var rows := settle(plan, plan.links)
	var mine := rows.filter(func(row: Variant) -> bool: return is_door(row))
	var others := rows.filter(func(row: Variant) -> bool: return not is_door(row))
	var bare := plan.without_links()
	var asked := wanted_doors(bare, at, ends)
	for want: Dictionary in asked["wanted"]:
		if (want["sources"] as Array).all(func(name: String) -> bool: return name in leave) \
				and not mine.any(func(row: Dictionary) -> bool:
					return (row["sources"] as Array).any(func(name: String) -> bool: return name in want["sources"])):
			want["blocked"] = true
			want["later"] = true
	# Numbers are shared with the rows of the other kinds.
	var held := mine.duplicate(true)
	var top := LinkRules.next_id(rows) - 1
	if top > 0 and LinkRules.next_id(mine) - 1 < top:
		held.append({"id": top, "kind": "-"}) # not usable: only keeps its number taken
	var out := LinkRules.resolve(held, asked["wanted"])
	out["rows"] = (out["rows"] as Array).filter(func(row: Variant) -> bool: return str(row.get("kind", "")) != "-") + others
	out["rows"].sort_custom(func(a: Variant, b: Variant) -> bool: return number(a) < number(b))
	var issues: Array = asked["issues"]
	for issue: Dictionary in out["issues"]:
		# A suggestion is not a fault: the offer says it.
		if str(issue["text"]) != BLOCKED_TEXT:
			issues.append(issue)
	out["issues"] = issues
	out["served"] = asked["served"]
	return out


## One window that something stands in front of, comparable with a stored row.
static func print_of(row: Dictionary) -> String:
	return "%s|%s|%.1f" % [str(row["sources"]), str(row.get("track", "")), float(row["at_m"])]


static func number(row: Variant) -> int:
	return int(row.get("id", 0)) if row is Dictionary else 0


## The answer to a button: LinkRules.act(), with the variant turned into what is built.
static func act(plan: BlockPlan, rows: Array, link_id: int, verb: StringName, value: Variant = null) -> Dictionary:
	if verb == LinkRules.VARIANT or verb == LinkRules.CUSTOMIZE:
		var held := LinkRules.find(rows, link_id)
		var why := _why_not(plan, held, value) if verb == LinkRules.VARIANT and is_door(held) else ""
		if not why.is_empty():
			return {"ok": false, "rows": rows, "reason": why}
	var done := LinkRules.act(rows, link_id, verb, value)
	if not done["ok"]:
		return done
	var row := LinkRules.find(done["rows"], link_id)
	if verb == LinkRules.ACCEPT:
		row = LinkRules.find(done["rows"], LinkRules.next_id(rows))
		row.erase("later")
	if row.is_empty() or not is_door(row):
		return done
	var content: Dictionary = row["value"]
	var key := bay_of(plan, row)
	if verb == LinkRules.VARIANT:
		var pick := str(content.get("variant", ""))
		content.erase("variant")
		if pick in ["steps", "ramp"]:
			content["access"] = pick
		elif pick in DOORS:
			row["kind"] = pick
			if key.y >= 0:
				var room := room_at(plan, key)
				var single := plan.without_links().opening_at(Vector3i(key.x, key.y, key.z), key.w, &"door")
				row["width_m"] = snappedf(width_of(pick, float(single.get("width", 1.0)), room), LinkRules.SNAP_M)
	elif verb == LinkRules.CUSTOMIZE and value is Dictionary and (value as Dictionary).has("at_m"):
		var there := place({"track": str(row.get("track", "")), "at_m": row["at_m"]})
		var frame := plan.frame_of(int(there.get("sid", 0)))
		if not frame.is_empty():
			_anchor(content, BlockPlan.side_length(frame, int(there["face"])), float(row["at_m"]))
	elif verb == LinkRules.ACCEPT and str(row["state"]) == LinkRules.CUSTOM:
		if key.y >= 0 and plan.faces.has(key):
			# Accepted over the player's own window: that choice makes way for this one.
			content["over"] = true
		else:
			row["state"] = LinkRules.AUTO
	return done


static func room_at(plan: BlockPlan, key: Vector4i) -> float:
	var rect := plan.rect_of(key.x, key.z)
	return (rect.size.x if key.w % 2 == 0 else rect.size.y) - 0.35


static func _why_not(plan: BlockPlan, row: Dictionary, value: Variant) -> String:
	var pick := str(value)
	var rise := float((row.get("value", {}) as Dictionary).get("rise_m", 0.0))
	if pick in ["double", "arch"]:
		var key := bay_of(plan, row)
		if key.y >= 0 and room_at(plan, key) < DOUBLE_LEAST:
			return "The wall is too narrow for double doors here."
	elif pick == "ramp":
		if rise <= LEVEL:
			return "The path is level with the door, so there is nothing to bridge."
		if rise > RAMP_MOST:
			return "A ramp up %.1f m would be %.0f m long. Steps fit here." % [rise, rise * RAMP_SLOPE]
	elif pick != "steps" and pick != "door":
		return "Nothing was changed."
	return ""


## What Change variant offers for a door.
static func variants(plan: BlockPlan, row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_door(row) and str(row.get("state", "")) != LinkRules.OFFER:
		return out
	var content: Dictionary = row.get("value", {})
	for pick: Array in [["door", "Single door"], ["double", "Double doors"], ["arch", "Arched doors"], ["steps", "Steps"], ["ramp", "Ramp"]]:
		var id: String = pick[0]
		if id == str(row.get("kind", "")) or id == str(content.get("access", "")):
			continue
		if id == "steps" and str(content.get("access", "")) != "ramp":
			continue
		if _why_not(plan, row, id).is_empty():
			out.append({"id": StringName(id), "label": pick[1]})
	return out


# --- windows with something in front of them ----------------------------------


## Automatic windows that look straight at a wall or into a roof are closed. One wanted
## row a bay. `beside`: [{source, outline: world polygon, height_m above the floor}].
static func wanted_closed(plan: BlockPlan, at: Transform3D, beside: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not plan.massed or (beside.is_empty() and plan.masses.size() < 2):
		return out
	var door := plan.auto_door()
	for cell: Vector3i in plan.cells:
		if plan.in_tower(cell):
			continue
		for dir in 4:
			var key := Vector4i(cell.x, cell.y, cell.z, dir)
			if key == door or not plan.shows_wall(cell, dir) or plan.faces.has(key):
				continue
			var shown := plan.detail_at(cell, dir, door)
			if shown == &"blank" or shown == &"door":
				continue
			var hole := plan.opening_at(cell, dir, shown)
			if hole.is_empty():
				continue
			var source := ""
			if cell.y > 0:
				source = _roof_in_front(plan, cell, dir, hole)
			if source.is_empty() and not beside.is_empty():
				source = _wall_in_front(plan, at, cell, dir, hole, beside)
			if source.is_empty():
				continue
			var frame := plan.frame_at(cell, dir)
			var bay := plan.bay_on(frame, cell, dir)
			var value: Dictionary = {}
			var at_m := (bay.x + bay.y) * 0.5
			_anchor(value, BlockPlan.side_length(frame, dir), at_m)
			out.append({"kind": CLOSED, "sources": [source], "track": track(int(frame["id"]), dir, cell.y - int(frame["base"])),
				"at_m": at_m, "width_m": bay.y - bay.x, "value": value, "prior": String(shown)})
	return out


static func _wall_in_front(plan: BlockPlan, at: Transform3D, cell: Vector3i, dir: int, hole: Dictionary, beside: Array) -> String:
	var rect := plan.rect_of(cell.x, cell.z)
	var out := Vector2(BlockPlan.DIRS[dir])
	var spot := rect.get_center() + out * (rect.size * 0.5 + Vector2.ONE * AIR)
	var there := at * Vector3(spot.x, 0.0, spot.y)
	var foot := plan.level_base(cell.y) + float(hole["sill"])
	for other: Dictionary in beside:
		if float(other.get("height_m", 0.0)) > foot + float(hole["height"]) * 0.4 \
				and Geometry2D.is_point_in_polygon(Vector2(there.x, there.z), other["outline"]):
			return str(other["source"])
	return ""


## The lower part whose roof covers this window, as "part:<id>", or "".
static func _roof_in_front(plan: BlockPlan, cell: Vector3i, dir: int, hole: Dictionary) -> String:
	var step := BlockPlan.DIRS[dir]
	var below := Vector3i(cell.x + step.x, cell.y - 1, cell.z + step.y)
	if not plan.has(below) or plan.has(below + Vector3i.UP):
		return ""
	var mass := plan.mass_of(below)
	if mass.is_empty() or plan.in_tower(below) or is_same(mass, plan.mass_of(cell)):
		return ""
	var rect := plan.rect_of(cell.x, cell.z)
	var middle := rect.get_center().x if dir % 2 == 0 else rect.get_center().y
	var high := roof_at_wall(plan, mass, dir, middle)
	return "part:%d" % int(mass["id"]) if high > float(hole["sill"]) + float(hole["height"]) * 0.25 else ""


## How high the roof of a lower part reaches up a taller wall beside it, measured from
## that roof's own eaves. The same shapes as StyledRoofs and BlockMeshBuilder draw.
static func roof_at_wall(plan: BlockPlan, mass: Dictionary, wall_dir: int, middle: float) -> float:
	var look := plan.look_of(mass)
	var roof := StringName(str(look.get("roof", mass["roof"])))
	if not roof in [&"gable", &"hip"]:
		return 0.0
	var slope := tan(deg_to_rad(float(look.get("pitch", mass["pitch"]))))
	var gables := int(look.get("gables", mass["gables"]))
	var area := BlockMass.area(mass)
	var along_x := area.size.x >= area.size.y
	if gables >= 0 and (gables & 5 != 0) != (gables & 10 != 0):
		along_x = gables & 10 != 0
	var depth := area.size.y if along_x else area.size.x
	# The wall runs along X when it faces front or back.
	if along_x == (wall_dir % 2 == 0):
		return minf(depth * slope * 0.6, 1.9) if gables < 0 else 0.0
	if roof == &"hip":
		return 0.0
	var start := area.position.y if along_x else area.position.x
	return minf(minf(middle - start, start + depth - middle) * slope, 3.6)
