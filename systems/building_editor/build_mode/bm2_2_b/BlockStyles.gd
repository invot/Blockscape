extends RefCounted
## Build mode BM2.2: how each of the ten families turns a plain volume into architecture.
## Pure functions of the plan: roof, windows, entrance and materials follow the part's
## size, its place in the building, the family and the seed; the player's `overrides`
## rows win over all of it.

const Manifest := preload("res://assets/build-mode/styles/style_manifest.gd")
const DEFAULT: StringName = &"cottage"
## A wall bay narrower than this only gets the front door when no other can take it.
const DOOR_ROOM := 1.5
## Buildings this tall are no longer houses: no porch, hood instead, fewer extras.
const HOUSE_LEVELS := 3
const MATERIAL_FIELDS: Array[StringName] = [&"wall", &"roof_finish", &"foundation", &"trim", &"frame", &"accent"]
const TOGGLES: Array[StringName] = [&"drainage", &"lights"]
const ENTRANCES: Array[StringName] = [&"auto", &"plain", &"hood", &"porch", &"portico"]
const EXTRAS: Array[StringName] = [&"full", &"simple"]
## How far a player can pull the eaves out, in metres.
const OVERHANG_MAX := 1.2
## Fields a whole part or building can have a choice for.
const PART_FIELDS: Array[StringName] = [
	&"wall", &"roof_finish", &"foundation", &"trim", &"frame", &"accent", &"roof", &"pitch", &"overhang", &"gables",
	&"windows", &"spacing", &"entrance", &"extras", &"drainage", &"lights",
]

## ground / upper: storey heights. facade: the priced wall. eave: overhang. openings:
## detail -> [width, height, sill], in metres; anything missing is taken from COMMON.
const FORMS := {
	&"cottage": {"ground": 2.8, "upper": 2.7, "facade": &"render", "eave": 0.42, "pitch": 44.0, "plinth": 0.45,
		"openings": {&"window": [1.15, 1.2, 0.92], &"door": [1.0, 2.05, 0.0]}},
	&"suburban": {"ground": 2.9, "upper": 2.75, "facade": &"timber", "eave": 0.45, "pitch": 34.0, "plinth": 0.4,
		"openings": {&"window": [1.2, 1.45, 0.82], &"tall": [1.8, 1.6, 0.67]}},
	&"craftsman": {"ground": 3.0, "upper": 2.75, "facade": &"timber", "eave": 0.8, "pitch": 25.0, "plinth": 0.62,
		"openings": {&"window": [1.75, 1.35, 0.92], &"tall": [1.75, 1.7, 0.62]}},
	&"victorian": {"ground": 3.3, "upper": 3.1, "facade": &"timber", "eave": 0.45, "pitch": 50.0, "plinth": 0.55,
		"openings": {&"window": [1.0, 1.9, 0.72], &"tall": [1.45, 2.15, 0.5], &"arch": [1.05, 2.05, 0.65], &"door": [1.1, 2.3, 0.0]}},
	&"brick": {"ground": 3.2, "upper": 3.0, "facade": &"brick", "eave": 0.3, "pitch": 38.0, "plinth": 0.5,
		"openings": {&"window": [1.1, 1.7, 0.8], &"arch": [1.2, 2.0, 0.65]}},
	&"contemporary": {"ground": 3.1, "upper": 3.0, "facade": &"render", "eave": 0.55, "pitch": 20.0, "plinth": 0.28,
		"openings": {&"window": [1.9, 0.8, 1.55], &"tall": [2.3, 2.4, 0.12], &"balcony": [2.0, 2.4, 0.0], &"door": [1.15, 2.4, 0.0]}},
	&"urban": {"ground": 3.7, "upper": 3.1, "facade": &"concrete", "eave": 0.12, "pitch": 20.0, "plinth": 0.35,
		"openings": {&"window": [1.8, 1.6, 0.85], &"tall": [2.4, 2.3, 0.38], &"balcony": [2.0, 2.45, 0.0], &"door": [1.7, 2.6, 0.0], &"shop": [9.0, 2.75, 0.3]}},
	&"commercial": {"ground": 4.0, "upper": 3.2, "facade": &"brick", "eave": 0.3, "pitch": 30.0, "plinth": 0.45,
		"openings": {&"window": [1.65, 1.75, 0.75], &"arch": [1.65, 2.05, 0.65], &"door": [1.6, 2.5, 0.0], &"shop": [9.0, 2.35, 0.48]}},
	&"industrial": {"ground": 4.2, "upper": 3.6, "facade": &"concrete", "eave": 0.28, "pitch": 16.0, "plinth": 0.7,
		"openings": {&"window": [1.9, 1.9, 1.25], &"tall": [1.9, 2.5, 0.8], &"door": [1.8, 2.6, 0.0], &"shop": [9.0, 2.8, 0.0]}},
	&"civic": {"ground": 4.2, "upper": 3.6, "facade": &"concrete", "eave": 0.45, "pitch": 24.0, "plinth": 0.8,
		"openings": {&"window": [1.2, 2.0, 0.85], &"tall": [1.25, 2.55, 0.95], &"arch": [1.3, 2.6, 0.95], &"door": [1.7, 2.9, 0.0]}},
}
const COMMON := {
	&"window": [1.2, 1.4, 0.85], &"tall": [1.4, 2.0, 0.4], &"arch": [1.1, 1.6, 0.8], &"round": [0.85, 0.85, 1.25],
	&"balcony": [1.2, 2.15, 0.0], &"door": [1.05, 2.15, 0.0], &"shop": [9.0, 2.2, 0.45], &"garden_door": [1.5, 2.15, 0.0],
}


static func ids() -> Array[StringName]:
	return Manifest.style_ids()


static func form(family: StringName) -> Dictionary:
	return FORMS.get(family, FORMS[DEFAULT])


## The family an old `style` value belongs to now.
static func from_style(style: StringName) -> StringName:
	return Manifest.resolve_style(style)


## The nearest old `style`, for the parts of the drawing the two share.
static func to_style(family: StringName) -> StringName:
	match family:
		&"brick", &"victorian", &"civic":
			return &"townhouse"
		&"contemporary", &"urban":
			return &"modern"
		&"commercial":
			return &"shop"
		&"industrial":
			return &"industrial"
	return &"cottage"


# --- the look of one part -----------------------------------------------------


## Every choice of a part, resolved: place beats part beats building beats automatic.
## `states` names where each came from: "auto", "custom", "locked" or "off".
static func look(plan: BlockPlan, mass: Dictionary) -> Dictionary:
	var id := int(mass["id"])
	var rows := part_rows(plan, id)
	var family := StringName(str(mass.get("family", "")))
	if not FORMS.has(family):
		family = DEFAULT  # A family from a newer build: drawn as the plainest, stored as it is.
	var seed_here := plan.seed_value
	if rows.has("roll"):
		seed_here = int(rows["roll"]["value"])
	var out := automatic(plan, mass, family, seed_here)
	out["states"] = {}
	for field in PART_FIELDS:
		var row: Dictionary = rows.get(String(field), {})
		if row.is_empty():
			out["states"][field] = "auto"
			continue
		out["states"][field] = str(row.get("state", BuildDetail.CUSTOM))
		if row.get("state") == BuildDetail.OFF:
			if field in TOGGLES:
				out[field] = false
			continue
		var value: Variant = row["value"]
		match field:
			&"pitch":
				out[field] = clampf(float(value), BlockMass.PITCH_MIN, BlockMass.PITCH_MAX)
			&"overhang":
				out[field] = clampf(float(value), 0.0, OVERHANG_MAX)
			&"gables":
				out[field] = clampi(int(value), BlockMass.GABLES_AUTO, 15)
			&"drainage", &"lights":
				out[field] = bool(value)
			&"entrance":
				if StringName(str(value)) in ENTRANCES and str(value) != "auto":
					out[field] = StringName(str(value))
			&"roof":
				if StringName(str(value)) in BlockPlan.ROOFS:
					out[field] = StringName(str(value))
			_:
				out[field] = StringName(str(value))
	return out


## Whether the roof of a part has an edge that sticks out past the walls.
static func has_eaves(mass: Dictionary, look: Dictionary) -> bool:
	return mass["shape"] != "tower" and (look["roof"] in BlockPlan.PITCHED or (look["roof"] == &"flat" and look["family"] in [&"contemporary", &"urban"]))


## The part-wide rows that count for one part: {field: row}, the part's own winning.
static func part_rows(plan: BlockPlan, id: int) -> Dictionary:
	var out: Dictionary = {}
	for sid: int in [BuildDetail.SID_BUILDING, id]:
		for row: Variant in plan.overrides:
			if BuildDetail.is_usable(row) and int(row["face"]) == BuildDetail.FACE_PART and int(row["sid"]) == sid:
				out[str(row["field"])] = row
	return out


static func automatic(plan: BlockPlan, mass: Dictionary, family: StringName, seed_here: int) -> Dictionary:
	var shape := form(family)
	var width := float(mass["w"])
	var depth := float(mass["d"])
	var levels := int(mass["base"]) + int(mass["floors"])
	var house := levels <= HOUSE_LEVELS
	var out := {"family": family, "seed": seed_here, "windows": &"auto", "spacing": &"every",
		"gables": BlockMass.GABLES_AUTO, "pitch": float(shape["pitch"]), "overhang": float(shape["eave"]), "drainage": true, "lights": true,
		"extras": &"full" if levels <= HOUSE_LEVELS + 1 else &"simple"}
	for slot: StringName in Manifest.SLOTS:
		var choices := Manifest.slot_choices(family, slot)
		var pick := BuildDetail.roll(seed_here, 0, BuildDetail.FACE_PART, 0, 0, slot) % maxi(1, choices.size())
		out[&"roof_finish" if slot == &"roof" else slot] = choices[pick]
	# A colour that would vanish into the wall next to it gives way to the other one.
	if family == &"contemporary" and not plan.masses.is_empty() and int(plan.masses[0]["id"]) != int(mass["id"]):
		out["wall"] = &"bm_accent_cedar"
	out["roof"] = _auto_roof(family, width, depth, levels)
	if out["roof"] == &"gable":
		var narrow_front := width <= depth * 1.15
		if family == &"craftsman" or family == &"victorian" or family == &"industrial":
			# These turn a gable to the street whenever the front is not a long one.
			if width <= 11.0 and width <= depth * 1.6:
				out["gables"] = 5
		elif narrow_front:
			out["gables"] = 5
	# A wide span under a steep roof would be taller than the walls that carry it.
	var span := minf(width, depth)
	if int(out["gables"]) == 5:
		span = width
	elif int(out["gables"]) == 10:
		span = depth
	var most := 2.6 + 0.9 * minf(levels, 3.0)
	if out["roof"] in BlockPlan.PITCHED and span > 0.1:
		out["pitch"] = snappedf(clampf(minf(float(out["pitch"]), rad_to_deg(atan(most / (span * 0.5)))),
			BlockMass.PITCH_MIN, BlockMass.PITCH_MAX), 0.5)
	out["entrance"] = _auto_entrance(family, width, house)
	return out


static func _auto_roof(family: StringName, width: float, depth: float, levels: int) -> StringName:
	var broad := minf(width, depth) > 11.0
	match family:
		&"cottage":
			return &"gable" if levels <= 3 else &"mansard"
		&"suburban":
			return &"hip" if levels > 2 or broad else &"gable"
		&"craftsman":
			return &"hip" if levels > 3 or broad else &"gable"
		&"victorian":
			return &"mansard" if levels > 3 or broad else &"gable"
		&"brick":
			if levels > 3:
				return &"parapet"
			return &"hip" if broad or levels == 3 else &"gable"
		&"industrial":
			return &"gable" if levels == 1 and not broad else &"parapet"
		&"civic":
			return &"hip" if levels <= 3 else &"parapet"
		&"commercial":
			return &"parapet"
	return &"flat"


static func _auto_entrance(family: StringName, width: float, house: bool) -> StringName:
	match family:
		&"suburban", &"craftsman", &"victorian":
			return &"porch" if house and width >= 4.5 else &"hood"
		&"civic":
			return &"portico" if width >= 6.5 else &"hood"
		&"commercial":
			return &"plain"
	return &"hood"


# --- one wall bay -------------------------------------------------------------


## The automatic detail of an exposed bay. Choices repeat from both ends of a wall, so
## a front stays symmetrical and keeps its rhythm when either end is dragged.
static func detail(plan: BlockPlan, cell: Vector3i, dir: int, is_door: bool) -> StringName:
	if is_door:
		return &"door"
	var mass := plan.mass_of(cell)
	var look := plan.look_of(mass)
	var span := plan.mass_cells(mass)
	var bays := (span[1] - span[0] if dir % 2 == 0 else span[3] - span[2]) + 1
	var bay := (cell.x - span[0]) if dir % 2 == 0 else (cell.z - span[2])
	if look["spacing"] == &"alternate" and bay % 2 == 1:
		return &"blank"
	var ground := cell.y == 0
	match StringName(look["windows"]):
		&"balcony":
			return &"balcony" if not ground and bay % 2 == 0 else &"window"
		&"shop":
			return &"shop" if ground and dir == 0 else &"window"
		&"window", &"arch", &"tall", &"round", &"blank":
			return look["windows"]
	var from_end := mini(bay, bays - 1 - bay)
	var middle := bays % 2 == 1 and from_end == bays / 2
	var storey := cell.y - int(mass["base"])
	var top := storey == int(mass["floors"]) - 1
	var sid := int(mass["id"])
	# One number per column (a stack of balconies) and one per bay.
	var column := BuildDetail.roll(look["seed"], sid, dir, 0, from_end, &"column")
	var roll := plan.roll_at(cell, dir, &"detail")
	# Sides and backs of houses may leave a bay plain; a tall wall never does.
	var quiet := dir != 0 and bays > 2 and int(mass["base"]) + int(mass["floors"]) <= HOUSE_LEVELS and not middle
	if plan.placed_at(cell, dir).has("roll"):
		# This one bay was shuffled by itself.
		var other: Array[StringName] = [&"window", &"tall", &"arch", &"window", &"round", &"blank"]
		if not ground:
			other.append(&"balcony")
		return other[roll % other.size()]
	match StringName(look["family"]):
		&"cottage":
			return &"blank" if quiet and column % 5 == 0 else &"window"
		&"suburban":
			if ground and dir == 0 and bays >= 3:
				return &"tall"
			return &"blank" if quiet and column % 5 == 0 else &"window"
		&"craftsman":
			return &"blank" if quiet and column % 4 == 0 else &"window"
		&"victorian":
			if dir == 0 and ground:
				return &"tall"
			if dir == 0 and top and middle and int(mass["floors"]) > 1:
				return &"arch"
			return &"blank" if quiet and column % 5 == 0 else &"window"
		&"brick":
			if dir == 0 and storey == 1 and middle and int(mass["floors"]) <= 3:
				return &"arch"
			return &"blank" if dir % 2 == 1 and bays > 2 and column % 5 == 0 else &"window"
		&"contemporary":
			if dir == 0:
				if not ground and column % 3 == 0:
					return &"balcony"
				return &"tall"
			if dir == 2:
				return &"tall" if roll % 3 != 0 else &"window"
			return &"window" if (column + storey) % 2 == 0 or bays == 1 else &"blank"
		&"urban":
			if ground:
				return &"shop" if dir == 0 else &"tall"
			if dir % 2 == 0 and bays > 1 and (from_end == 0) == (int(look["seed"]) % 2 == 0):
				return &"balcony"
			return &"tall"
		&"commercial":
			if ground:
				# The shopfront turns the corner, as on any high street.
				return &"shop" if dir == 0 or (dir % 2 == 1 and bay == 0) else (&"blank" if quiet and column % 3 == 0 else &"window")
			return &"arch" if top and storey > 1 else &"window"
		&"industrial":
			if ground and dir != 0 and bays > 2 and from_end % 2 == 1:
				return &"blank"
			return &"window"
		&"civic":
			if ground and dir == 0:
				return &"arch" if int(mass["floors"]) > 1 else &"tall"
			return &"tall" if ground else &"window"
	return &"window"


## The wall finish of one bay. Contemporary houses clad a column of the front in timber.
static func wall(plan: BlockPlan, cell: Vector3i, dir: int, look: Dictionary) -> StringName:
	if look["family"] != &"contemporary" or dir != 0 or look["states"].get(&"wall", "auto") != "auto":
		return look["wall"]
	var mass := plan.mass_of(cell)
	var span := plan.mass_cells(mass)
	var bays := span[1] - span[0] + 1
	var from_end := mini(cell.x - span[0], bays - 1 - (cell.x - span[0]))
	var clad := bays / 2 if int(look["seed"]) % 2 == 0 else 0
	return &"bm_accent_cedar" if from_end == clad and look["wall"] != &"bm_accent_cedar" else look["wall"]


## {kind, width, height, sill} of a detail in a family, or empty when the bay is too
## tight for one. Secondary width goes first: an opening never leaves its bay.
static func opening(_plan: BlockPlan, look: Dictionary, detail_id: StringName, width: float, height: float,
		_cell: Vector3i, _dir: int) -> Dictionary:
	var sizes: Dictionary = form(look["family"])["openings"]
	var spec: Array = sizes.get(detail_id, COMMON.get(detail_id, []))
	if spec.is_empty():
		return {}
	var room := width - (0.3 if detail_id == &"shop" else 0.42)
	if room < 0.55:
		return {}
	var wide := minf(float(spec[0]), room)
	if detail_id == &"round":
		wide = minf(wide, 0.9)
	var tall := minf(float(spec[1]), height - 0.45)
	var sill := clampf(float(spec[2]), 0.0, maxf(0.0, height - tall - 0.35))
	return {"kind": "door" if detail_id in [&"door", &"garden_door"] else "window", "width": wide, "height": tall, "sill": sill}
