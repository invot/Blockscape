class_name DetailRules
extends RefCounted
## Small details on and beside a building (CR-104): pots, lamps, window boxes, chairs, signs.
## Which are generated, and what the player kept, changed, took away or added.
##
## A generated detail is never saved. It fills a slot, a place the shape of the building
## offers whatever the seed is. The player's rows name such a slot, so nothing they removed
## or kept is undone by shuffling, resizing or reloading. Detached and added items have a
## place of their own instead. Pure functions over plain data; nothing given is changed.
##
## Row: {id, state, item, slot, host, turn_deg, finishes, cents, text?}. Unknown keys and rows this
## build can't read are kept. Interface: agent-runs/build-mode/wave-9/BM9.4.interface.md.

## Keys in BuildingBlueprint.blocks, each written only when there is something in it.
const KEY := "details"
const KEY_RULES := "detail_rules"
const KEY_CENTS := "detail_cents"

## The generation rules this build knows. Catalogue items of a later version carry a higher
## `gen` and are offered only to buildings with those rules.
const GEN := 1
const DENSITY := 0.5

const CUSTOM := BuildDetail.CUSTOM ## in its slot, with the player's item, finish or turn
const LOCKED := BuildDetail.LOCKED ## the same, and left alone by Match and Apply to all
const OFF := BuildDetail.OFF       ## the slot stays empty
const DETACHED := "detached"       ## taken out of its slot, which stays empty
const PLACED := "placed"           ## added or copied by the player, the only state that costs
const IN_SLOT: Array[String] = [CUSTOM, LOCKED, OFF]
const STATES: Array[String] = [CUSTOM, LOCKED, OFF, DETACHED, PLACED]

const ON_DOOR := "door" ## the entrance of the building, wherever it goes
const ON_BAY := "bay"   ## a window or shopfront of one wall
const ON_PART := "part" ## a part as a whole
## How far a bay may shift, by another width of the wall, and still be the same one.
const BAY_REACH_M := BuildDetail.SLOT * 0.5

const MISSING := &"missing" ## status of a row whose item this build doesn't have
const CODE_LOST := &"detail_lost"
const MAX_AUTO := 60
const MAX_ROWS := 200
const SNAP_M := 0.01


# --- rules --------------------------------------------------------------------


static func rules(density: float = DENSITY, item_set: String = "") -> Dictionary:
	return {"gen": GEN, "density": clampf(snappedf(density, 0.01), 0.0, 1.0), "set": item_set, "roll": 0}


## The rules of a building, or {} for one without generated details.
static func rules_of(blocks: Dictionary) -> Dictionary:
	var value: Variant = blocks.get(KEY_RULES)
	if not value is Dictionary or not _is_number((value as Dictionary).get("density")) \
			or not _is_number((value as Dictionary).get("gen", GEN)) or not _is_number((value as Dictionary).get("roll", 0)):
		return {}
	return (value as Dictionary).duplicate(true)


static func with_rules(on: Dictionary, values: Dictionary) -> Dictionary:
	var out := on.duplicate(true) if not on.is_empty() else rules()
	if _is_number(values.get("density")):
		out["density"] = clampf(snappedf(float(values["density"]), 0.01), 0.0, 1.0)
	if values.has("set"):
		out["set"] = str(values["set"])
	if _is_number(values.get("roll")):
		out["roll"] = maxi(0, int(values["roll"]))
	return out


# --- slots --------------------------------------------------------------------


## The slot of `role` on a wall `length_m` long, `along_m` from its start. `n` tells several of
## one role apart: -1 left, 0 middle, 1 right as seen from in front, then 2, 3...
static func slot(role: String, on: String, sid: int, face: int, storey: int, length_m: float, along_m: float, n: int = 0) -> Dictionary:
	var at := BuildDetail.anchor(length_m, along_m)
	return {"role": role, "on": on, "sid": sid, "face": face, "storey": storey, "from": at["from"], "at_m": at["at_m"], "n": n}


## The name of an automatic detail, the same after a reload.
static func slot_key(of: Dictionary) -> String:
	match str(of["on"]):
		ON_DOOR:
			return "door/%s/%d" % [of["role"], int(of.get("n", 0))]
		ON_PART:
			return "s%d/%s/%d" % [int(of["sid"]), of["role"], int(of.get("n", 0))]
	return "s%d/f%d/l%d/%s%+.3f/%s/%d" % [int(of["sid"]), int(of["face"]), int(of["storey"]), of["from"], float(of["at_m"]),
		of["role"], int(of.get("n", 0))]


static func is_slot(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var of: Dictionary = value
	for key: String in ["sid", "face", "storey", "at_m"]:
		if not _is_number(of.get(key)):
			return false
	return not str(of.get("role", "")).is_empty() and str(of.get("on", "")) in [ON_DOOR, ON_BAY, ON_PART] and _is_number(of.get("n", 0)) \
		and str(of.get("from", "")) in [BuildDetail.FROM_START, BuildDetail.FROM_END, BuildDetail.FROM_CENTER]


## Which row holds which slot. `slots`: [{slot, length_m}], everything the shape offers now.
## {taken: {index into slots: row id}, dormant: ids of rows whose slot is not there now}.
static func match_slots(rows: Array, slots: Array) -> Dictionary:
	var pairs: Array = []
	var waiting := {}
	for row: Variant in rows:
		if not is_usable(row) or not has_slot(row):
			continue
		waiting[int(row["id"])] = true
		for i in slots.size():
			var away := _apart(row["slot"], slots[i]["slot"], float(slots[i]["length_m"]))
			if away >= 0.0:
				pairs.append([snappedf(away, 0.001), -int(row["id"]), slot_key(slots[i]["slot"]), i])
	# Nearest first, then the later row. The slot's own name settles the rest, not its place in the list.
	pairs.sort()
	var taken := {}
	for pair: Array in pairs:
		var id := -int(pair[1])
		if waiting.has(id) and not taken.has(pair[3]):
			taken[pair[3]] = id
			waiting.erase(id)
	var dormant: Array[int] = []
	dormant.assign(waiting.keys())
	dormant.sort()
	return {"taken": taken, "dormant": dormant}


## Metres between a saved slot and one that is there now, or -1 when they can't be the same.
static func _apart(saved: Dictionary, here: Dictionary, length: float) -> float:
	if str(saved["role"]) != str(here["role"]) or str(saved["on"]) != str(here["on"]) or int(saved.get("n", 0)) != int(here.get("n", 0)):
		return -1.0
	if here["on"] == ON_DOOR:
		return 0.0
	if int(saved["sid"]) != int(here["sid"]):
		return -1.0
	if here["on"] == ON_PART:
		return 0.0
	if int(saved["face"]) != int(here["face"]) or int(saved["storey"]) != int(here["storey"]):
		return -1.0
	var at := BuildDetail.resolve(saved, length)
	var away := absf(at - BuildDetail.resolve(here, length))
	return away if at >= 0.0 and at <= length and away <= BAY_REACH_M else -1.0


# --- what is generated --------------------------------------------------------


## Whether a slot is filled. `share` of them are at density 1. More density only adds.
static func fills(on: Dictionary, look_seed: int, of: Dictionary, share: float = 1.0) -> bool:
	return not on.is_empty() and _roll(on, look_seed, of, "fill", false) % 1000 < roundi(float(on["density"]) * share * 1000.0)


## The items for a role: those of the building's rules, of the chosen set if there is one, and
## for its family. An item without family tags suits all.
static func offered(items: Array, on: Dictionary, role: String, family: String = "") -> Array:
	var chosen := str(on.get("set", ""))
	return items.filter(func(item: Dictionary) -> bool:
		var sets: Array = item.get("sets", [])
		return int(item.get("gen", 1)) <= int(on.get("gen", GEN)) and _holds(item.get("roles", []), role) \
			and (_holds(sets, chosen) if not chosen.is_empty() else (sets.is_empty() or family.is_empty() or _holds(sets, family))))


static func _holds(tags: Array, tag: String) -> bool:
	return tags.any(func(one: Variant) -> bool: return str(one) == tag)


## The item for a slot, {} when there are none. Every item draws its own number and the highest
## wins: the order of the list is nothing, and an item more or less changes only its own slots.
## `alike` gives every such slot of a part the same one.
static func pick(items: Array, on: Dictionary, look_seed: int, of: Dictionary, alike: bool = false) -> Dictionary:
	var best := {}
	var top := -1
	for item: Dictionary in items:
		var drawn := _roll(on, look_seed, of, "item:%s" % item["id"], alike)
		if drawn > top or (drawn == top and str(item["id"]) < str(best["id"])):
			top = drawn
			best = item
	return best


static func _roll(on: Dictionary, look_seed: int, of: Dictionary, purpose: String, alike: bool) -> int:
	var salt := "%s:%s:%s" % [purpose, of["role"], of["on"]]
	var from := look_seed + int(on.get("roll", 0)) * 7919
	if alike:
		return BuildDetail.roll(from, 0 if of["on"] == ON_DOOR else int(of["sid"]), 0, 0, 0, StringName(salt))
	salt += ":%d" % int(of.get("n", 0))
	if of["on"] == ON_DOOR:
		return BuildDetail.roll(from, 0, 0, 0, 0, StringName(salt))
	if of["on"] == ON_PART:
		return BuildDetail.roll(from, int(of["sid"]), 0, 0, 0, StringName(salt))
	return BuildDetail.roll(from, int(of["sid"]), int(of["face"]), int(of["storey"]), BuildDetail.slot_at(float(of["at_m"])),
		StringName("%s:%s" % [salt, of["from"]]))


# --- rows ---------------------------------------------------------------------


## A row for a slot: what stands there by the player's choice.
static func make(id: int, item: String, of: Dictionary, state: String = CUSTOM, finishes: Dictionary = {}, turn_deg: float = 0.0) -> Dictionary:
	return {"id": id, "state": state, "item": item, "slot": of.duplicate(true), "turn_deg": _turn(turn_deg), "finishes": finishes.duplicate(true)}


## An item the player added.
static func place(id: int, item: String, host: Dictionary, cents_each: int, finishes: Dictionary = {}, turn_deg: float = 0.0) -> Dictionary:
	return {"id": id, "state": PLACED, "item": item, "host": host.duplicate(true), "turn_deg": _turn(turn_deg),
		"finishes": finishes.duplicate(true), "cents": maxi(0, cents_each)}


## A host of AttachmentRules with the distance from the wall or edge and the height above its floor.
static func on_wall(host: Dictionary, off_m: float, up_m: float = 0.0) -> Dictionary:
	var out := host.duplicate(true)
	out["off_m"] = snappedf(off_m, SNAP_M)
	out["up_m"] = snappedf(up_m, SNAP_M)
	return out


static func _turn(degrees: float) -> float:
	return fposmod(snappedf(degrees, 0.1), 360.0)


## A row the game can work with. A damaged one is left alone and shown nowhere.
static func is_usable(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var row: Dictionary = value
	if not _is_number(row.get("id")) or int(row["id"]) <= 0 or not str(row.get("state", "")) in STATES \
			or not _is_number(row.get("turn_deg", 0.0)) or not _is_number(row.get("cents", 0)) or not row.get("finishes", {}) is Dictionary:
		return false
	if str(row.get("item", "")).is_empty() and row["state"] != OFF:
		return false
	if row["state"] in IN_SLOT:
		return is_slot(row.get("slot"))
	return AttachmentRules.is_host(row.get("host")) and (row["state"] == PLACED or is_slot(row.get("slot")))


static func has_slot(row: Dictionary) -> bool:
	return row["state"] != PLACED


static func _is_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


static func find(rows: Array, id: int) -> Dictionary:
	for row: Variant in rows:
		if is_usable(row) and int(row["id"]) == id:
			return row
	return {}


## Every number in use, those of damaged rows too, so none is given out twice.
static func ids(rows: Array) -> Array[int]:
	return AttachmentRules.ids(rows)


static func with_row(rows: Array, row: Dictionary) -> Array:
	return AttachmentRules.with_row(rows, row)


## The rows without this one. For the player's Delete use removed().
static func without(rows: Array, id: int) -> Array:
	return AttachmentRules.without(rows, id)


# --- what the player does -----------------------------------------------------


## Another item, finish or turn. A locked one stays locked: the player chose this very detail.
## Finishes are merged, "" takes one back. `cents` counts for an added item only.
static func customized(row: Dictionary, values: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	out.erase("was")
	if not str(values.get("item", "")).is_empty():
		if str(values["item"]) != str(out.get("item", "")):
			out["finishes"] = {} # Those were places on the other item.
		out["item"] = str(values["item"])
	if values.get("finishes") is Dictionary:
		var finishes: Dictionary = out.get("finishes", {})
		for part: Variant in values["finishes"]:
			if str(values["finishes"][part]).is_empty():
				finishes.erase(str(part))
			else:
				finishes[str(part)] = str(values["finishes"][part])
		out["finishes"] = finishes
	if _is_number(values.get("turn_deg")):
		out["turn_deg"] = _turn(float(values["turn_deg"]))
	if values.has("text"):
		if str(values["text"]).is_empty():
			out.erase("text")
		else:
			out["text"] = str(values["text"])
	if out["state"] == PLACED and _is_number(values.get("cents")):
		out["cents"] = maxi(0, int(values["cents"]))
	if out["state"] == OFF:
		out["state"] = CUSTOM
	return out


## `was_auto`: nothing was chosen here before, so Unlock gives the detail back to the generator.
## Detached and added items need no lock.
static func locked(row: Dictionary, was_auto: bool = false) -> Dictionary:
	var out := row.duplicate(true)
	if out["state"] == CUSTOM:
		out["state"] = LOCKED
		if was_auto:
			out["was"] = "auto"
	return out


## The row as it was before the lock, or {} when it was automatic.
static func unlocked(row: Dictionary) -> Dictionary:
	if row["state"] != LOCKED:
		return row.duplicate(true)
	if row.get("was") == "auto":
		return {}
	var out := row.duplicate(true)
	out["state"] = CUSTOM
	return out


## The same item in a place of its own. Its slot stays empty.
static func detached(row: Dictionary, host: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	out.erase("was")
	out["host"] = host.duplicate(true)
	if out["state"] != PLACED:
		out["state"] = DETACHED
	return out


static func suppressed(row: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	for key: String in ["was", "host"]:
		out.erase(key)
	out["state"] = OFF
	return out


## An item of its own like this one, whatever the state of the original.
static func copy_of(row: Dictionary, id: int, host: Dictionary, cents_each: int) -> Dictionary:
	var out := place(id, str(row["item"]), host, cents_each, row.get("finishes", {}), float(row.get("turn_deg", 0.0)))
	if row.has("text"):
		out["text"] = row["text"]
	return out


## The player's Delete. A generated detail leaves its slot empty; a locked one stays.
static func removed(rows: Array, id: int) -> Array:
	var row := find(rows, id)
	if row.is_empty() or row["state"] == LOCKED:
		return rows.duplicate(true)
	return without(rows, id) if row["state"] == PLACED else with_row(rows, suppressed(row))


## Back to automatic. An added item has nothing to go back to and stays.
static func restored(rows: Array, id: int) -> Array:
	var row := find(rows, id)
	return rows.duplicate(true) if row.is_empty() or row["state"] == PLACED else without(rows, id)


## Whether Match and Apply to all may change it.
static func may_match(row: Dictionary) -> bool:
	return row.is_empty() or row["state"] == CUSTOM


# --- when the building changes ------------------------------------------------


## New rows for copied parts and attachments, `names` {old number: new number}, numbered from
## `first_id`. Another entrance or a second part doesn't follow, so what was detached from the
## entrance is an added item in the copy. `cents_of`: item id -> its price now.
static func copied(rows: Array, names: Dictionary, first_id: int, cents_of: Callable) -> Array:
	var out: Array = []
	for source: Variant in rows:
		if not is_usable(source):
			continue
		var row: Dictionary = (source as Dictionary).duplicate(true)
		var follows: bool = has_slot(row) and row["slot"]["on"] != ON_DOOR and names.has(int(row["slot"]["sid"]))
		var stands: bool = row.get("host") is Dictionary and _on_part(row["host"]) and names.has(int(row["host"]["sid"]))
		if row["state"] in IN_SLOT:
			if not follows:
				continue
		elif not stands:
			continue
		elif row["state"] == DETACHED and not follows:
			row = copy_of(row, 1, row["host"], int(cents_of.call(str(row["item"]))))
		row["id"] = first_id + out.size()
		if has_slot(row):
			row["slot"]["sid"] = names[int(row["slot"]["sid"])]
		if stands:
			row["host"]["sid"] = names[int(row["host"]["sid"])]
		out.append(row)
	return out


static func _on_part(host: Dictionary) -> bool:
	return host["kind"] != AttachmentRules.GROUND


## The row after its part was mirrored, across (`sideways`, x) or front to back. Items on open
## ground only turn; where they go depends on the line, which the plan knows.
static func mirrored(row: Dictionary, sideways: bool) -> Dictionary:
	var out := row.duplicate(true)
	for name: String in ["slot", "host"]:
		if not out.get(name) is Dictionary or (out[name] as Dictionary).get("kind", "") == AttachmentRules.GROUND:
			continue
		var on: Dictionary = out[name]
		var face := int(on["face"])
		if face >= 0 and face <= 3 and (face % 2 == 1) == sideways:
			on["face"] = (face + 2) % 4
		elif face != BuildDetail.FACE_ROOF or sideways:
			_flip(on)
		if absi(int(on.get("n", 0))) == 1:
			on["n"] = -int(on["n"])
	out["turn_deg"] = _turn(-float(out.get("turn_deg", 0.0)))
	return out


static func _flip(on: Dictionary) -> void:
	match str(on.get("from", BuildDetail.FROM_START)):
		BuildDetail.FROM_START:
			on["from"] = BuildDetail.FROM_END
		BuildDetail.FROM_END:
			on["from"] = BuildDetail.FROM_START
		_:
			on["at_m"] = -float(on["at_m"])


## The rows after the player removed parts or cut-outs. Items with a place of their own stay, as lost.
static func part_removed(rows: Array, sids: Array) -> Array:
	return rows.duplicate(true).filter(func(row: Variant) -> bool:
		return not is_usable(row) or not row["state"] in IN_SLOT or row["slot"]["on"] == ON_DOOR or not int(row["slot"]["sid"]) in sids)


## The rows after the whole plan was shifted.
static func shifted(rows: Array, by: Vector2) -> Array:
	var out := rows.duplicate(true)
	for row: Variant in out:
		if is_usable(row) and row.get("host") is Dictionary and row["host"]["kind"] == AttachmentRules.GROUND:
			row["host"]["x_m"] = snappedf(float(row["host"]["x_m"]) + by.x, SNAP_M)
			row["host"]["z_m"] = snappedf(float(row["host"]["z_m"]) + by.y, SNAP_M)
	return out


# --- price, and what the player is told ---------------------------------------


## Added items only, at the price they had. `lost`: ids of those that stand nowhere now.
static func cents(rows: Array, lost: Array = []) -> int:
	var out := 0
	for row: Variant in rows:
		if is_usable(row) and row["state"] == PLACED and not int(row["id"]) in lost:
			out += maxi(0, int(row.get("cents", 0)))
	return out


## What the details of a building add to its price; the plan stores the sum.
static func price_of(blocks: Dictionary) -> int:
	var sum: Variant = blocks.get(KEY_CENTS, 0)
	return maxi(0, int(sum)) if _is_number(sum) and blocks.get(KEY) is Array else 0


static func lost_issue(row: Dictionary, label: String, reason: String) -> Dictionary:
	return {"code": CODE_LOST, "severity": AttachmentRules.ADVISORY, "target": int(row["id"]),
		"reason": "The %s has no place now. %s" % [label.to_lower(), reason], "remedy": "Move it to another place or remove it."}
