class_name BuildDetail
extends RefCounted
## Rules shared by everything that generates or edits building details (CR-093):
## which number an automatic detail rolls, and how a player's own choice is anchored.
## Pure functions over plain data. The plan itself stays with the building provider.
##
## A face is 0 front (-Z), 1 right (+X), 2 back, 3 left, 4 roof. "Start" is the lower
## X end of faces 0, 2 and 4 and the lower Z end of faces 1 and 3.

## The generation rules this build knows. A plan without the `gen` key has rules 0:
## what Wave 1 drew, for good. A higher number than this is kept and drawn as LATEST.
const RULES_LEGACY := 0
const RULES_LATEST := 1

const FACE_ROOF := 4
## A choice for the whole part instead of one place on it.
const FACE_PART := -1
## `sid` of a choice for the whole building.
const SID_BUILDING := 0

const CUSTOM := "custom"   ## set by hand; Restore automatic removes it
const LOCKED := "locked"   ## set by hand and not touched by Match or Apply to all
const OFF := "off"         ## the player removed the automatic detail
const STATES: Array[String] = [CUSTOM, LOCKED, OFF]

const FROM_START := "start"
const FROM_END := "end"
const FROM_CENTER := "center"

## Nominal width of one bay, as BlockPlan.make_lines() splits walls.
const SLOT := 2.4
const SNAP := 0.125
## A bay this close to the middle of its wall stays in the middle.
const CENTER_REACH := 0.3


# --- automatic details --------------------------------------------------------


## Which rules to draw a stored `gen` value with.
static func rules_for(stored: int) -> int:
	return clampi(stored, RULES_LEGACY, RULES_LATEST)


## The place along a wall an automatic detail belongs to. It follows metres and not the
## shared grid, so a neighbour's new grid line does not move the details past it.
static func slot_at(from_start_m: float) -> int:
	return roundi(from_start_m / SLOT - 0.5)


## A repeatable number for one automatic decision, 0 to 2^31-1. `salt` names the
## decision (&"shutter", &"lamp"), so adding a new one never changes the others.
## Written out instead of hash(), so another engine version draws the same house.
static func roll(plan_seed: int, sid: int, face: int, storey: int, slot: int, salt: StringName) -> int:
	var h := 0x811c9dc5
	for byte in String(salt).to_utf8_buffer():
		h = ((h ^ byte) * 0x01000193) & 0xffffffff
	for part: int in [plan_seed, sid, face, storey, slot]:
		h = ((h ^ (part & 0xffffffff)) * 0x01000193) & 0xffffffff
		h = ((h ^ (h >> 15)) * 0x2c1b3c6d) & 0xffffffff
		h ^= h >> 13
	return h & 0x7fffffff


# --- the player's own choices -------------------------------------------------


## One `overrides` row. `at_m` comes from anchor(); a roof place also has `across_m`,
## its distance from the front edge.
static func make(sid: int, face: int, storey: int, place: Dictionary, field: String, value: Variant, state: String = CUSTOM) -> Dictionary:
	var out := {
		"sid": sid, "face": face, "storey": storey, "from": str(place.get("from", FROM_START)),
		"at_m": float(place.get("at_m", 0.0)), "field": field, "value": value, "state": state,
	}
	if place.has("across_m"):
		out["across_m"] = float(place["across_m"])
	return out


## Where a bay centre sits, measured from the end it should follow: {"from", "at_m"}.
## From the center, `at_m` is signed.
static func anchor(length: float, from_start_m: float) -> Dictionary:
	var off := from_start_m - length * 0.5
	if absf(off) <= CENTER_REACH:
		return {"from": FROM_CENTER, "at_m": snappedf(off, SNAP)}
	if off < 0.0:
		return {"from": FROM_START, "at_m": snappedf(from_start_m, SNAP)}
	return {"from": FROM_END, "at_m": snappedf(length - from_start_m, SNAP)}


## Metres from the start of a wall `length` long. Outside 0..length means dormant.
static func resolve(row: Dictionary, length: float) -> float:
	var at := float(row.get("at_m", 0.0))
	match str(row.get("from", FROM_START)):
		FROM_END:
			return length - at
		FROM_CENTER:
			return length * 0.5 + at
	return at


## The bay a row applies to, given [from, to] metres of every bay of its wall, or -1
## while the wall is too short for it.
static func bay_of(row: Dictionary, length: float, bays: Array[Vector2]) -> int:
	var at := resolve(row, length)
	if at < 0.0 or at > length:
		return -1
	for i in bays.size():
		if at >= bays[i].x and at < bays[i].y:
			return i
	# On the far end, or in a stretch another part covers: no visible bay.
	return bays.size() - 1 if not bays.is_empty() and is_equal_approx(at, bays[-1].y) else -1


## True for a row this build can apply. Anything else stays in the plan, unused.
static func is_usable(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	var data: Dictionary = row
	for key: String in ["sid", "face", "storey"]:
		if not data.get(key) is int and not data.get(key) is float:
			return false
	if int(data["face"]) < FACE_PART or int(data["face"]) > FACE_ROOF:
		return false
	if not (data.get("at_m", 0.0) is int or data.get("at_m", 0.0) is float):
		return false
	return not str(data.get("field", "")).is_empty() and str(data.get("state", CUSTOM)) in STATES \
		and str(data.get("from", FROM_START)) in [FROM_START, FROM_END, FROM_CENTER]


## The number for the next part. `stored` is the plan's `next_id`, 0 when it has none.
static func next_part_id(stored: int, used: Array[int]) -> int:
	var top := 0
	for id in used:
		top = maxi(top, id)
	return maxi(stored, top + 1)


## What a reader did not understand, to be written back unchanged.
static func unknown_keys(data: Dictionary, known: Array[String]) -> Dictionary:
	var out := {}
	for key: Variant in data:
		if not str(key) in known:
			out[key] = data[key].duplicate(true) if data[key] is Array or data[key] is Dictionary else data[key]
	return out
