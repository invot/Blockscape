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

## Deepest Dictionary/Array nesting a plain copy keeps. Deeper input is truncated to
## null; a self-referential payload therefore terminates instead of overflowing.
const MAX_PLAIN_DEPTH := 32

## The only Variant types allowed in a snapshot or a save section. Object, Resource,
## Callable, Signal, RID and Dictionary/Array (handled structurally) are excluded.
const PLAIN_TYPES: Array[int] = [
	TYPE_NIL,
	TYPE_BOOL,
	TYPE_INT,
	TYPE_FLOAT,
	TYPE_STRING,
	TYPE_STRING_NAME,
	TYPE_NODE_PATH,
	TYPE_VECTOR2,
	TYPE_VECTOR2I,
	TYPE_VECTOR3,
	TYPE_VECTOR3I,
	TYPE_VECTOR4,
	TYPE_VECTOR4I,
	TYPE_RECT2,
	TYPE_RECT2I,
	TYPE_TRANSFORM2D,
	TYPE_TRANSFORM3D,
	TYPE_PLANE,
	TYPE_QUATERNION,
	TYPE_AABB,
	TYPE_BASIS,
	TYPE_PROJECTION,
	TYPE_COLOR,
]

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

const LAND_USES := [&"housing", &"commercial", &"office", &"mixed", &"industrial", &"public"]
@export var land_use: StringName = &""
@export var auto_grow := true
## Which layout rules drew this plan. A built community is compared with its own regenerated
## streets and lots when it is edited, so it keeps the rules it was built with. 2 stands the
## turning heads back from the boundary; 3 folds leftover wedges and slivers into the lot
## beside them. Only written with a `land_use`.
const LAYOUT := 3
@export var layout: int = LAYOUT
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
	if not LAND_USES.has(land_use):
		land_use = &""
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
	var result := {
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
	if land_use != &"":
		result["land_use"] = String(land_use)
		result["auto_grow"] = auto_grow
		result["layout"] = layout
	return result


## Missing keys load as defaults, unknown keys are ignored, wrong types fall back.
## Silent on purpose: the save entry point (CommunityPlan.from_save_dict) reports
## missing and unknown keys once per load, so a nested call must not double-warn.
static func from_dict(d: Dictionary) -> PlanParams:
	var out := PlanParams.new()
	out.land_use = _name(d.get("land_use"), &"")
	out.auto_grow = _flag(d.get("auto_grow"), true)
	out.layout = _integer(d.get("layout"), LAYOUT if out.land_use == &"" else 1)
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
	copy.land_use = land_use
	copy.auto_grow = auto_grow
	copy.layout = layout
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


## Recursive copy of PLAIN data. Zone params, override metadata and key-to-id maps go
## through this, so no duplicate aliases its source and a snapshot never carries an
## Object, Resource, Callable, Signal or RID (skills/01 §5b, DESIGN §12).
##
## The copy is a whitelist, not a pass-through: a value outside PLAIN_TYPES becomes
## null (the key stays, so a record keeps its shape), a dictionary key outside it is
## dropped, and nesting deeper than MAX_PLAIN_DEPTH is truncated to null so a cyclic
## or absurdly deep payload cannot overflow the stack. Supported values — vectors,
## rects, transforms, colours, node paths, packed arrays and every primitive — are
## copied unchanged, never discarded.
static func copy_plain(value: Variant) -> Variant:
	return _copy_plain(value, 0)


## True for a single Variant that is safe inside a snapshot or a save section.
static func is_plain_value(value: Variant) -> bool:
	return PLAIN_TYPES.has(typeof(value))


static func _copy_plain(value: Variant, depth: int) -> Variant:
	if depth > MAX_PLAIN_DEPTH:
		return null
	if value is Dictionary:
		var source: Dictionary = value
		var out := {}
		for key in source.keys():
			if not is_plain_value(key):
				continue
			out[key] = _copy_plain(source[key], depth + 1)
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(_copy_plain(row, depth + 1))
		return rows
	if is_packed_array(value):
		var packed: Variant = value
		return packed.duplicate()
	if is_plain_value(value):
		return value
	return null


## PackedByteArray … PackedVector4Array: the contiguous TYPE_PACKED_* range. They are
## value types with a real duplicate(), so a copy never aliases the source.
static func is_packed_array(value: Variant) -> bool:
	var kind := typeof(value)
	return kind >= TYPE_PACKED_BYTE_ARRAY and kind <= TYPE_PACKED_VECTOR4_ARRAY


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
