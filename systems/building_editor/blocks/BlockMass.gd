class_name BlockMass
extends RefCounted
## One draggable volume of a block building: a footprint in plan metres, the storeys it
## spans and how it is dressed. BlockPlan turns its masses into cells, so walls,
## windows and roofs follow by themselves whenever a mass is moved or resized.
##
## A mass is a plain Dictionary (primitives only), so plans stay easy to copy and save.

const STEP := 0.5
const MIN_SIZE := 2.0
const MAX_SIZE := 32.0

const SHAPES: Array[StringName] = [&"box", &"tower"]
## What can be dragged out; L and U are groups of boxes.
const KINDS: Array[StringName] = [&"box", &"l", &"u", &"tower"]
const STYLES: Array[StringName] = [&"cottage", &"townhouse", &"modern", &"industrial", &"shop"]
const WINDOWS: Array[StringName] = [&"auto", &"window", &"arch", &"tall", &"round", &"balcony", &"shop", &"blank"]
const SPACINGS: Array[StringName] = [&"every", &"alternate"]
const MATERIALS: Array[StringName] = [&"paint", &"siding", &"brick", &"stone"]
const PITCH_MIN := 15.0
const PITCH_MAX := 60.0
const PITCH_DEFAULT := 38.0
## Which wall faces get a gable end (bits 0 front, 1 right, 2 back, 3 left); this
## value leaves it to the shape of the roof.
const GABLES_AUTO := -1

const LOOK_KEYS: Array[String] = [
	"paint", "trim", "accent", "material", "style", "windows", "spacing",
	"roof", "roof_color", "pitch", "gables",
]


static func make(area: Rect2, base: int = 0, floors: int = 1, look: Dictionary = {}) -> Dictionary:
	var out := {
		"id": 0, "shape": "box", "x": 0.0, "z": 0.0, "w": MIN_SIZE, "d": MIN_SIZE,
		"base": base, "floors": floors, "paint": "paint_cream", "trim": "", "accent": "paint_teal",
		"material": "paint", "style": "cottage", "windows": "auto", "spacing": "every",
		"roof": "gable", "roof_color": "roof_red", "pitch": PITCH_DEFAULT, "gables": GABLES_AUTO,
		"faces": {},
	}
	for key in LOOK_KEYS:
		if look.has(key):
			out[key] = look[key]
	set_area(out, area)
	return out


static func area(mass: Dictionary) -> Rect2:
	return Rect2(float(mass["x"]), float(mass["z"]), float(mass["w"]), float(mass["d"]))


static func set_area(mass: Dictionary, rect: Rect2) -> void:
	mass["x"] = rect.position.x
	mass["z"] = rect.position.y
	mass["w"] = clampf(rect.size.x, MIN_SIZE, MAX_SIZE)
	mass["d"] = clampf(rect.size.y, MIN_SIZE, MAX_SIZE)


## On the half-metre grid, at least `least` across.
static func snap_area(rect: Rect2, least: float = MIN_SIZE) -> Rect2:
	var from := rect.position.snapped(Vector2(STEP, STEP))
	var size := rect.size.snapped(Vector2(STEP, STEP)).clamp(Vector2(least, least), Vector2(MAX_SIZE, MAX_SIZE))
	return Rect2(from, size)


## The boxes a dragged `kind` is made of, inside `rect`.
static func parts(kind: StringName, rect: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var size := rect.size
	var arm := snappedf(clampf(size.x * 0.4, MIN_SIZE, size.x), STEP)
	var bar := snappedf(clampf(size.y * 0.5, MIN_SIZE, size.y), STEP)
	match kind:
		&"l":
			out.append(Rect2(rect.position.x, rect.end.y - bar, size.x, bar))
			out.append(Rect2(rect.position.x, rect.position.y, arm, size.y - bar + STEP * 2.0))
		&"u":
			arm = snappedf(clampf(size.x * 0.3, MIN_SIZE, size.x * 0.5), STEP)
			out.append(Rect2(rect.position.x, rect.end.y - bar, size.x, bar))
			out.append(Rect2(rect.position.x, rect.position.y, arm, size.y - bar + STEP * 2.0))
			out.append(Rect2(rect.end.x - arm, rect.position.y, arm, size.y - bar + STEP * 2.0))
		_:
			out.append(rect)
	return out


## Hold a part to the storeys a building can have, counted from the ground.
static func limit_floors(mass: Dictionary) -> void:
	mass["base"] = clampi(int(mass["base"]), 0, BlockPlan.MAX_LEVELS - 1)
	mass["floors"] = clampi(int(mass["floors"]), 1, BlockPlan.MAX_LEVELS - int(mass["base"]))


## A tidy copy of saved data, or {} when it is not a mass.
static func from_row(row: Variant) -> Dictionary:
	if not row is Dictionary or not (row as Dictionary).has("w"):
		return {}
	var data: Dictionary = row
	var out := make(Rect2(float(data.get("x", 0.0)), float(data.get("z", 0.0)),
		float(data.get("w", MIN_SIZE)), float(data.get("d", MIN_SIZE))),
		clampi(int(data.get("base", 0)), 0, BlockPlan.MAX_LEVELS - 1),
		clampi(int(data.get("floors", 1)), 1, BlockPlan.MAX_LEVELS))
	out["id"] = int(data.get("id", 0))
	out["shape"] = "tower" if str(data.get("shape", "")) == "tower" else "box"
	for key in LOOK_KEYS:
		if not data.has(key):
			continue
		match key:
			"pitch":
				out[key] = clampf(float(data[key]), PITCH_MIN, PITCH_MAX)
			"gables":
				out[key] = clampi(int(data[key]), GABLES_AUTO, 15)
			_:
				out[key] = str(data[key])
	var faces: Variant = data.get("faces", {})
	if faces is Dictionary:
		for key in faces:
			(out["faces"] as Dictionary)[str(key)] = str(faces[key])
	# `family`, and whatever a newer build wrote, stay on the part (CR-093).
	var known: Array[String] = []
	known.assign(out.keys())
	out.merge(BuildDetail.unknown_keys(data, known))
	return out


## Distance to slide `rect` so it touches the nearest of `others`. Zero when it already does.
static func gap_to(rect: Rect2, others: Array[Rect2]) -> Vector2:
	var best := Vector2.ZERO
	var nearest := INF
	for other in others:
		var move := Vector2.ZERO
		if rect.position.x >= other.end.x:
			move.x = other.end.x - rect.position.x
		elif rect.end.x <= other.position.x:
			move.x = other.position.x - rect.end.x
		if rect.position.y >= other.end.y:
			move.y = other.end.y - rect.position.y
		elif rect.end.y <= other.position.y:
			move.y = other.position.y - rect.end.y
		# Corner to corner is not a join: overlap the shorter side by one step.
		var apart_x := rect.position.x >= other.end.x or rect.end.x <= other.position.x
		var apart_y := rect.position.y >= other.end.y or rect.end.y <= other.position.y
		if apart_x and apart_y:
			if absf(move.x) < absf(move.y):
				# Edges in line have no distance to take a sign from.
				move.x += MIN_SIZE * (-1.0 if rect.position.x >= other.end.x else 1.0)
			else:
				move.y += MIN_SIZE * (-1.0 if rect.position.y >= other.end.y else 1.0)
		if move.length() < nearest:
			nearest = move.length()
			best = move
	return best
