extends RefCounted
## Build mode BM3.1: cut-outs. A recess, a courtyard or a setback is data on the part it
## is taken from, `mass["cuts"]`, so the part keeps its id, roof and choices and the cut
## can be moved, resized or filled in again. BlockPlan leaves the cells of a cut out;
## walls, windows and roofs then follow by themselves.
##
## A stored cut is {id, x, z, w, d, base, floors, roof}, metres and storeys from the
## part's own corner and lowest floor. A "box" is the same thing in plan metres and
## storeys from the ground. Pure functions over plain data.

## Smallest cut, and the least building left beside one, in metres.
const MIN_CUT := 1.0
const MIN_REST := 1.0
const MAX_CUTS := 24
## What lies on the floor a setback opens to the sky.
const ROOFS: Array[StringName] = [&"terrace", &"flat", &"parapet"]
const EDGE := 0.05


static func is_usable(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	for key: String in ["id", "x", "z", "w", "d", "base", "floors"]:
		if not (row as Dictionary).get(key) is int and not (row as Dictionary).get(key) is float:
			return false
	return int(row["id"]) > 0 and float(row["w"]) > 0.0 and float(row["d"]) > 0.0 and int(row["floors"]) > 0


## The cuts of a part this build can use.
static func of(mass: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if mass.get("cuts") is Array:
		for row: Variant in mass["cuts"]:
			if is_usable(row):
				out.append(row)
	return out


## A cut where it is in the plan, held to its part: {id, part, x, z, w, d, base, floors, roof}.
static func box_of(mass: Dictionary, cut: Dictionary) -> Dictionary:
	var area := Rect2(float(mass["x"]) + float(cut["x"]), float(mass["z"]) + float(cut["z"]), float(cut["w"]), float(cut["d"]))
	area = area.intersection(BlockMass.area(mass))
	var low := clampi(int(cut["base"]), 0, int(mass["floors"]))
	var high := clampi(int(cut["base"]) + int(cut["floors"]), low, int(mass["floors"]))
	var roof := StringName(str(cut.get("roof", "terrace")))
	return {"id": int(cut["id"]), "part": int(mass["id"]), "x": area.position.x, "z": area.position.y, "w": area.size.x, "d": area.size.y,
		"base": int(mass["base"]) + low, "floors": high - low, "roof": roof if roof in ROOFS else &"terrace"}


static func area_of(box: Dictionary) -> Rect2:
	return Rect2(float(box["x"]), float(box["z"]), float(box["w"]), float(box["d"]))


static func boxes(mass: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cut in of(mass):
		var box := box_of(mass, cut)
		if box["floors"] > 0 and float(box["w"]) > EDGE and float(box["d"]) > EDGE:
			out.append(box)
	return out


static func holds(box: Dictionary, point: Vector2, level: int) -> bool:
	return level >= int(box["base"]) and level < int(box["base"]) + int(box["floors"]) and area_of(box).has_point(point)


## [mass, cut] of a cut id, or [].
static func find(plan: BlockPlan, id: int) -> Array:
	for mass in plan.masses:
		for cut in of(mass):
			if int(cut["id"]) == id:
				return [mass, cut]
	return []


static func ids(mass: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for cut in of(mass):
		out.append(int(cut["id"]))
	return out


static func count(plan: BlockPlan) -> int:
	var total := 0
	for mass in plan.masses:
		total += of(mass).size()
	return total


# --- edits --------------------------------------------------------------------


## Put `box` into `mass` as cut `id`.
static func write(mass: Dictionary, id: int, box: Dictionary) -> void:
	var row := {"id": id, "x": float(box["x"]) - float(mass["x"]), "z": float(box["z"]) - float(mass["z"]),
		"w": float(box["w"]), "d": float(box["d"]), "base": int(box["base"]) - int(mass["base"]), "floors": int(box["floors"]),
		"roof": String(box.get("roof", "terrace"))}
	if not mass.get("cuts") is Array:
		mass["cuts"] = []
	for old: Variant in mass["cuts"]:
		if is_usable(old) and int(old["id"]) == id:
			(old as Dictionary).merge(row, true)
			return
	(mass["cuts"] as Array).append(row)


static func erase(mass: Dictionary, id: int) -> void:
	mass["cuts"] = (mass["cuts"] as Array).filter(func(row: Variant) -> bool: return not is_usable(row) or int(row["id"]) != id)
	if (mass["cuts"] as Array).is_empty():
		mass.erase("cuts")


## `area` over storeys base..base+floors, taken from every box part it meets. Returns the
## parts it cuts: {part id: box}. An edge that would leave a sliver is not moved; see problem().
static func pieces(plan: BlockPlan, area: Rect2, base: int, floors: int) -> Dictionary:
	var out: Dictionary = {}
	for mass in plan.masses:
		var part := area.intersection(BlockMass.area(mass))
		var low := maxi(base, int(mass["base"]))
		var high := mini(base + floors, int(mass["base"]) + int(mass["floors"]))
		if mass["shape"] == "tower" or part.size.x <= EDGE or part.size.y <= EDGE or high <= low:
			continue
		out[int(mass["id"])] = {"x": part.position.x, "z": part.position.y, "w": part.size.x, "d": part.size.y, "base": low, "floors": high - low}
	return out


## Why the cuts of a part cannot be as they are, or "".
static func problem(mass: Dictionary) -> String:
	var cuts := of(mass)
	if cuts.is_empty():
		return ""
	if mass["shape"] == "tower":
		return "A round tower can only change as a whole."
	if cuts.size() > MAX_CUTS:
		return "That part has as many cut-outs as it can take."
	var room := BlockMass.area(mass)
	for cut in cuts:
		var box := box_of(mass, cut)
		if int(box["floors"]) < 1 or float(box["w"]) < MIN_CUT - 0.01 or float(box["d"]) < MIN_CUT - 0.01:
			return "A cut-out has to be at least %.0f m each way. Make the part bigger or fill the cut-out in first." % MIN_CUT
		var area := area_of(box)
		for rest: float in [area.position.x - room.position.x, room.end.x - area.end.x, area.position.y - room.position.y, room.end.y - area.end.y]:
			if rest > 0.01 and rest < MIN_REST - 0.01:
				return "That leaves a wall only %.2f m deep beside the cut-out. Leave %.0f m, or cut to the edge." % [rest, MIN_REST]
		if area.size.x > room.size.x - 0.01 and area.size.y > room.size.y - 0.01:
			return "That would take a whole floor away. Change the storeys of the part instead."
	var all := boxes(mass)
	for i in all.size():
		for j in i:
			if int(all[i]["base"]) >= int(all[j]["base"]) + int(all[j]["floors"]) or int(all[j]["base"]) >= int(all[i]["base"]) + int(all[i]["floors"]):
				continue
			var a := area_of(all[i])
			var b := area_of(all[j])
			var apart := Vector2(maxf(a.position.x, b.position.x) - minf(a.end.x, b.end.x), maxf(a.position.y, b.position.y) - minf(a.end.y, b.end.y))
			if (apart.x > 0.01 and apart.x < MIN_REST - 0.01 and apart.y < 0.0) or (apart.y > 0.01 and apart.y < MIN_REST - 0.01 and apart.x < 0.0):
				return "Two cut-outs would leave a wall thinner than %.0f m between them." % MIN_REST
	return ""


## The part changed size from `before` to `after`: an edge of a cut that lies on a wall
## follows that wall. One such edge carries the cut along, two stretch it, and a cut in the
## middle stays where it is. The same goes for the top and bottom.
static func follow(before: Dictionary, after: Dictionary) -> void:
	if not after.get("cuts") is Array:
		return
	for cut in of(after):
		var x := _slide(float(before["x"]), float(before["w"]), float(after["x"]), float(after["w"]), float(cut["x"]), float(cut["w"]))
		var z := _slide(float(before["z"]), float(before["d"]), float(after["z"]), float(after["d"]), float(cut["z"]), float(cut["d"]))
		var y := _slide(0.0, float(before["floors"]), 0.0, float(after["floors"]), float(cut["base"]), float(cut["floors"]))
		cut["x"] = x.x
		cut["w"] = x.y
		cut["z"] = z.x
		cut["d"] = z.y
		cut["base"] = maxi(0, roundi(y.x))
		cut["floors"] = roundi(y.y)


## One axis of follow(): the cut's new [start, length], measured from the part's new start.
static func _slide(from: float, length: float, to: float, now: float, at: float, wide: float) -> Vector2:
	if is_equal_approx(length, now):
		return Vector2(at, wide) # It only moved.
	var on_start := at <= EDGE
	var on_end := at + wide >= length - EDGE
	if on_start and on_end:
		return Vector2(0.0, now)
	if on_start:
		return Vector2(0.0, wide)
	if on_end:
		return Vector2(now - wide, wide)
	return Vector2(from + at - to, wide)


## Fresh ids for the cuts of a copied part: {old id: new id}. `next` gives the first one.
static func renumber(mass: Dictionary, next: int) -> Dictionary:
	var out: Dictionary = {}
	for cut in of(mass):
		out[int(cut["id"])] = next
		cut["id"] = next
		next += 1
	return out
