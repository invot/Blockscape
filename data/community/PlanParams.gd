class_name PlanParams
extends Resource
## The planner's parameter block (DESIGN.md §6.1): every big-knob and advanced value
## the generator reads, with its default and its legal range in one place.
##
## Every consumer (generator, HUD `param_specs`, presets, save) reads `param_ranges()`
## instead of re-typing a limit. Values are metric metres; the HUD is the only place
## that shows imperial. Money never appears here.
##
## `grid_angle_deg` uses AUTO_GRID_ANGLE (-1) for "align to the longest boundary
## chord" — DESIGN.md's `auto` default without a second boolean key.

## `grid_angle_deg` sentinel: the generator aligns the grid to the longest chord.
const AUTO_GRID_ANGLE := -1.0

const PATTERNS: Array[StringName] = [&"grid", &"curving", &"courts", &"mixed"]
const GARAGES: Array[StringName] = [&"front", &"rear_alley", &"side_turn"]

const KEYS: Array[StringName] = [
	&"pattern",
	&"seed",
	&"grid_angle_deg",
	&"block_length_m",
	&"lot_width_m",
	&"lot_depth_m",
	&"curviness",
	&"collector_profile",
	&"local_profile",
	&"alley_profile",
	&"rear_alleys",
	&"perimeter_street",
	&"setbacks_m",
	&"garage",
	&"greenway",
]

@export var pattern: StringName = &"grid"
## Vary increments this. Any int is legal; the generator hashes it with the pattern.
@export var seed: int = 1
@export var grid_angle_deg: float = AUTO_GRID_ANGLE
@export var block_length_m: float = 120.0
## 15.2 m = 50 ft.
@export var lot_width_m: float = 15.2
## 33.5 m = 110 ft.
@export var lot_depth_m: float = 33.5
@export var curviness: float = 0.35
@export var collector_profile: StringName = &"avenue"
@export var local_profile: StringName = &"street"
## Added by CP2.3 (road lane); the planner stores the id now so saves survive it.
@export var alley_profile: StringName = &"alley"
@export var rear_alleys: bool = false
@export var perimeter_street: bool = false
## Vector3(front, side, rear) in metres: 25 ft, 5 ft, 20 ft.
@export var setbacks_m: Vector3 = Vector3(7.6, 1.5, 6.1)
@export var garage: StringName = &"front"
@export var greenway: bool = true


## Clamp every field into its documented range. Unknown enum values fall back to the
## default (a newer save's new pattern must not crash an older build).
func sanitise() -> void:
	if not PATTERNS.has(pattern):
		pattern = &"grid"
	var angle := _finite(grid_angle_deg, AUTO_GRID_ANGLE)
	grid_angle_deg = AUTO_GRID_ANGLE if angle < 0.0 else clampf(angle, 0.0, 180.0)
	block_length_m = clampf(_finite(block_length_m, 120.0), 60.0, 240.0)
	lot_width_m = clampf(_finite(lot_width_m, 15.2), 9.1, 36.5)
	lot_depth_m = clampf(_finite(lot_depth_m, 33.5), 15.2, 60.9)
	curviness = clampf(_finite(curviness, 0.35), 0.0, 1.0)
	collector_profile = _usable_profile(collector_profile, &"avenue")
	local_profile = _usable_profile(local_profile, &"street")
	alley_profile = _usable_profile(alley_profile, &"alley")
	setbacks_m = Vector3(
		clampf(_finite(setbacks_m.x, 7.6), 6.1, 9.1),
		clampf(_finite(setbacks_m.y, 1.5), 1.5, 3.0),
		clampf(_finite(setbacks_m.z, 6.1), 4.6, 7.6)
	)
	if not GARAGES.has(garage):
		garage = &"front"


func is_grid_angle_auto() -> bool:
	return grid_angle_deg < 0.0


## PLAIN data only: vectors and primitives, no Resource. Enum values become Strings.
func to_dict() -> Dictionary:
	return {
		"pattern": String(pattern),
		"seed": seed,
		"grid_angle_deg": grid_angle_deg,
		"block_length_m": block_length_m,
		"lot_width_m": lot_width_m,
		"lot_depth_m": lot_depth_m,
		"curviness": curviness,
		"collector_profile": String(collector_profile),
		"local_profile": String(local_profile),
		"alley_profile": String(alley_profile),
		"rear_alleys": rear_alleys,
		"perimeter_street": perimeter_street,
		"setbacks_m": setbacks_m,
		"garage": String(garage),
		"greenway": greenway,
	}


## Missing keys load as defaults, unknown keys are ignored, wrong types fall back.
## Silent on purpose: the save entry point (CommunityPlan.from_save_dict) reports
## missing and unknown keys once per load, so a nested call must not double-warn.
static func from_dict(d: Dictionary) -> PlanParams:
	var out := PlanParams.new()
	out.pattern = _name(d.get("pattern"), out.pattern)
	out.seed = _integer(d.get("seed"), out.seed)
	out.grid_angle_deg = _number(d.get("grid_angle_deg"), out.grid_angle_deg)
	out.block_length_m = _number(d.get("block_length_m"), out.block_length_m)
	out.lot_width_m = _number(d.get("lot_width_m"), out.lot_width_m)
	out.lot_depth_m = _number(d.get("lot_depth_m"), out.lot_depth_m)
	out.curviness = _number(d.get("curviness"), out.curviness)
	out.collector_profile = _name(d.get("collector_profile"), out.collector_profile)
	out.local_profile = _name(d.get("local_profile"), out.local_profile)
	out.alley_profile = _name(d.get("alley_profile"), out.alley_profile)
	out.rear_alleys = _flag(d.get("rear_alleys"), out.rear_alleys)
	out.perimeter_street = _flag(d.get("perimeter_street"), out.perimeter_street)
	var setbacks: Variant = d.get("setbacks_m")
	if setbacks is Vector3:
		out.setbacks_m = setbacks
	out.garage = _name(d.get("garage"), out.garage)
	out.greenway = _flag(d.get("greenway"), out.greenway)
	out.sanitise()
	return out


## A fresh default block. Callers own it, so they may mutate it freely.
static func default_dict() -> Dictionary:
	return PlanParams.new().to_dict()


## key -> [min, max] for numeric keys, -> allowed values for enum keys, -> [] when
## unconstrained (bool, free strings, seed). The HUD builds its sliders from this.
static func param_ranges() -> Dictionary:
	return {
		"pattern": PATTERNS.duplicate(),
		"seed": [],
		"grid_angle_deg": [0.0, 180.0],
		"block_length_m": [60.0, 240.0],
		"lot_width_m": [9.1, 36.5],
		"lot_depth_m": [15.2, 60.9],
		"curviness": [0.0, 1.0],
		"collector_profile": [],
		"local_profile": [],
		"alley_profile": [],
		"rear_alleys": [],
		"perimeter_street": [],
		"setbacks_front_m": [6.1, 9.1],
		"setbacks_side_m": [1.5, 3.0],
		"setbacks_rear_m": [4.6, 7.6],
		"garage": GARAGES.duplicate(),
		"greenway": [],
	}


static func param_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(KEYS)
	return out


func duplicate_own() -> PlanParams:
	var copy := PlanParams.new()
	copy.pattern = pattern
	copy.seed = seed
	copy.grid_angle_deg = grid_angle_deg
	copy.block_length_m = block_length_m
	copy.lot_width_m = lot_width_m
	copy.lot_depth_m = lot_depth_m
	copy.curviness = curviness
	copy.collector_profile = collector_profile
	copy.local_profile = local_profile
	copy.alley_profile = alley_profile
	copy.rear_alleys = rear_alleys
	copy.perimeter_street = perimeter_street
	copy.setbacks_m = setbacks_m
	copy.garage = garage
	copy.greenway = greenway
	return copy


## Recursive copy of plain data (Dictionary/Array/Packed*Array). Zone params,
## override records and key-to-id maps go through this so no duplicate aliases its
## source. Objects are returned as-is and must never reach a snapshot.
static func copy_plain(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var out := {}
		for key in source.keys():
			out[key] = copy_plain(source[key])
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(copy_plain(row))
		return rows
	if value is PackedVector2Array:
		return (value as PackedVector2Array).duplicate()
	if value is PackedStringArray:
		return (value as PackedStringArray).duplicate()
	return value


static func _finite(value: float, fallback: float) -> float:
	return value if is_finite(value) else fallback


static func _usable_profile(value: StringName, fallback: StringName) -> StringName:
	return fallback if value == &"" else value


static func _number(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		return float(value)
	return fallback


static func _integer(value: Variant, fallback: int) -> int:
	if value is int:
		return value
	if value is float and is_finite(value):
		return int(value)
	return fallback


static func _name(value: Variant, fallback: StringName) -> StringName:
	if value is StringName:
		return value
	if value is String:
		return StringName(value)
	return fallback


static func _flag(value: Variant, fallback: bool) -> bool:
	return value if value is bool else fallback
