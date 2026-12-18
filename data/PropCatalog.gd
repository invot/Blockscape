class_name PropCatalog
extends RefCounted
## Street furniture the Detailing tool places (skills/11 §9, P2.1). Pure data and
## pure geometry: no service, no node, no scene, no money as a float. Money is
## integer cents, like every other price in the project (ADR-008).
##
## One entry per placeable prop. `radius_m` is the round footprint the ghost draws,
## the placement test uses and the demolish pick tests; `max_per_parcel` is the
## per-type lot cap and PER_PARCEL_CAP is the lot-wide cap. The cap counts props,
## never area: a bench and a tree both cost one slot.

const PER_PARCEL_CAP := 16
## Bare ground has no lot to count against, so it gets one district-wide cap instead
## of no cap at all. Large enough for a park or a street tree run, small enough that a
## click-hold cannot carpet the map by accident.
const DISTRICT_LOOSE_CAP := 64
const DEFAULT_ID := &"bench"
## Water sits at Y = 0 (contract §8, ADR-006); nothing is planted in the river bed.
const WATER_LEVEL := 0.0

const ENTRIES := [
	{
		"id": &"bench",
		"label": "Bench",
		"cost_cents": 45_000,
		"radius_m": 1.0,
		"height_m": 0.9,
		"max_per_parcel": 8,
		"kind": &"wood",
	},
	{
		"id": &"bin",
		"label": "Bin",
		"cost_cents": 12_000,
		"radius_m": 0.45,
		"height_m": 0.95,
		"max_per_parcel": 6,
		"kind": &"metal",
	},
	{
		"id": &"streetlamp",
		"label": "Streetlamp",
		"cost_cents": 240_000,
		"radius_m": 0.55,
		"height_m": 4.8,
		"max_per_parcel": 6,
		"kind": &"lamp",
	},
	{
		"id": &"tree",
		"label": "Maple",
		"cost_cents": 85_000,
		"radius_m": 1.6,
		"height_m": 5.4,
		"max_per_parcel": 10,
		"kind": &"tree",
	},
	{
		"id": &"oak", "label": "Oak", "cost_cents": 120000,
		"radius_m": 2.4, "height_m": 7, "max_per_parcel": 12, "kind": &"tree",
	},
	{
		"id": &"fir", "label": "Fir", "cost_cents": 91000,
		"radius_m": 1.65, "height_m": 8, "max_per_parcel": 12, "kind": &"tree",
	},
	{
		"id": &"blossom", "label": "Flowering cherry", "cost_cents": 99000,
		"radius_m": 1.6, "height_m": 4.5, "max_per_parcel": 12, "kind": &"tree",
	},
	{
		"id": &"copper", "label": "Copper beech", "cost_cents": 103000,
		"radius_m": 2, "height_m": 5.8, "max_per_parcel": 12, "kind": &"tree",
	},
	{
		"id": &"hedge", "label": "Shrub", "cost_cents": 9600,
		"radius_m": 0.55, "height_m": 0.8, "max_per_parcel": 12, "kind": &"tree",
	},
	{
		"id": &"rose", "label": "Roses", "cost_cents": 13500,
		"radius_m": 0.55, "height_m": 0.95, "max_per_parcel": 12, "kind": &"tree",
	},
	{
		"id": &"daisy", "label": "Daisies", "cost_cents": 8000,
		"radius_m": 0.55, "height_m": 0.85, "max_per_parcel": 12, "kind": &"tree",
	},
]


## Every entry, in catalogue order. Dictionaries are duplicated so a caller can
## never mutate the table.
static func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in ENTRIES:
		out.append((entry as Dictionary).duplicate(true))
	return out


static func count() -> int:
	return ENTRIES.size()


static func index_of(id: StringName) -> int:
	for index in ENTRIES.size():
		if StringName(ENTRIES[index]["id"]) == id:
			return index
	return -1


static func entry_at(index: int) -> Dictionary:
	if ENTRIES.is_empty():
		return {}
	var resolved := clampi(index, 0, ENTRIES.size() - 1)
	return (ENTRIES[resolved] as Dictionary).duplicate(true)


## Empty for an unknown id; callers must treat that as "not placeable".
static func find(id: StringName) -> Dictionary:
	var index := index_of(id)
	return {} if index < 0 else entry_at(index)


static func has(id: StringName) -> bool:
	return index_of(id) >= 0


static func display_name(id: StringName) -> String:
	var entry := find(id)
	return str(entry.get("label", "")) if not entry.is_empty() else ""


## Labels for ToolOption.options, in catalogue order.
static func labels() -> PackedStringArray:
	var out := PackedStringArray()
	for entry in ENTRIES:
		out.append(str(entry["label"]))
	return out


static func ids() -> PackedStringArray:
	var out := PackedStringArray()
	for entry in ENTRIES:
		out.append(String(entry["id"]))
	return out


static func cost_cents(id: StringName) -> int:
	return int(find(id).get("cost_cents", 0))


static func radius_m(id: StringName) -> float:
	return float(find(id).get("radius_m", 0.5))


static func height_m(id: StringName) -> float:
	return float(find(id).get("height_m", 1.0))


static func max_per_parcel(id: StringName) -> int:
	return int(find(id).get("max_per_parcel", PER_PARCEL_CAP))


## The round footprint the ghost draws, in plan coordinates. 16 segments is smooth
## at any camera distance the game allows and cheap to triangulate.
static func footprint_polygon(id: StringName, centre: Vector2, segments: int = 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	var radius := radius_m(id)
	if radius <= 0.0:
		return out
	var steps := maxi(segments, 6)
	for i in steps:
		var angle := TAU * float(i) / float(steps)
		out.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return out
