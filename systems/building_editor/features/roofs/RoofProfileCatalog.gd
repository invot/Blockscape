class_name RoofProfileCatalog
extends RefCounted
## BC3.1 — data-only descriptors for every roof profile the creator supports.
##
## Ten stable ids cover the nine DESIGN.md families (flat and parapet stay two
## ids because BuildingBlueprint already separates them). A descriptor is what the
## Studio catalog and the BC4.5 UI render: a stable id, a player label, whether the
## profile needs a convex footprint, whether the planner may subdivide a concave
## one, and the controls with units, ranges and defaults.
##
## Defaults match the frozen RoofGenerator so an unconfigured roof keeps the look
## and price it had before this module existed: 30 deg pitch, 0.4 m overhang,
## 0.9 m parapet, 0.3 m fascia. Nothing here touches the scene tree, a save or the
## treasury; money stays in integer cents at every caller.

const PROFILE_GABLE := &"gable"
const PROFILE_HIP := &"hip"
const PROFILE_DUTCH := &"dutch"
const PROFILE_MANSARD := &"mansard"
const PROFILE_GAMBREL := &"gambrel"
const PROFILE_SHED := &"shed"
const PROFILE_FLAT := &"flat"
const PROFILE_PARAPET := &"parapet"
const PROFILE_BARREL := &"barrel"
const PROFILE_DOME := &"dome"

const PROFILE_IDS: Array[StringName] = [
	PROFILE_GABLE,
	PROFILE_HIP,
	PROFILE_DUTCH,
	PROFILE_MANSARD,
	PROFILE_GAMBREL,
	PROFILE_SHED,
	PROFILE_FLAT,
	PROFILE_PARAPET,
	PROFILE_BARREL,
	PROFILE_DOME,
]

const PITCH_MIN := 0.0
const PITCH_MAX := 60.0
const PITCH_DEFAULT := 30.0
const OVERHANG_MIN := 0.0
const OVERHANG_MAX := 2.0
const OVERHANG_DEFAULT := 0.4
const PARAPET_MIN := 0.3
const PARAPET_MAX := 1.8
const PARAPET_DEFAULT := 0.9

## Named colourway slots. A piece may map each slot to a different material id
## without changing the geometry or the measurements.
const MATERIAL_SLOTS: Array[StringName] = [&"roof", &"trim", &"gutter"]

const TRIM_PITCHED: Array[StringName] = [
	&"fascia", &"soffit", &"gutter", &"downspout", &"rake", &"ridge",
]
const TRIM_HIP: Array[StringName] = [
	&"fascia", &"soffit", &"gutter", &"downspout", &"hip",
]
const TRIM_PARAPET: Array[StringName] = [&"coping", &"downspout"]
const TRIM_CURVED: Array[StringName] = [
	&"fascia", &"soffit", &"gutter", &"downspout", &"ridge",
]


## Every descriptor, in catalog order. Each entry is a fresh deep copy.
static func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for profile in PROFILE_IDS:
		out.append(descriptor(profile))
	return out


static func descriptor(profile: StringName) -> Dictionary:
	var id := profile if PROFILE_IDS.has(profile) else PROFILE_FLAT
	match id:
		PROFILE_GABLE:
			return _row(id, "Gable", &"pitched", true, true, true, false, &"slope", TRIM_PITCHED)
		PROFILE_HIP:
			return _row(id, "Hip", &"pitched", true, true, true, false, &"slope", TRIM_HIP)
		PROFILE_DUTCH:
			return _row(id, "Dutch / half-hip", &"pitched", true, true, true, false, &"slope", TRIM_PITCHED)
		PROFILE_MANSARD:
			return _row(id, "Mansard", &"pitched", true, true, true, false, &"slope", TRIM_HIP)
		PROFILE_GAMBREL:
			return _row(id, "Gambrel", &"pitched", true, true, true, false, &"slope", TRIM_PITCHED)
		PROFILE_SHED:
			return _row(id, "Shed", &"pitched", false, false, true, false, &"slope", TRIM_PITCHED)
		PROFILE_FLAT:
			return _row(id, "Flat", &"flat", false, false, false, false, &"none", TRIM_PITCHED)
		PROFILE_PARAPET:
			return _row(id, "Flat / parapet", &"flat", false, false, false, true, &"none", TRIM_PARAPET)
		PROFILE_BARREL:
			return _row(id, "Barrel vault", &"curved", true, false, true, false, &"curvature", TRIM_CURVED)
		PROFILE_DOME:
			return _row(id, "Dome / cupola", &"curved", true, false, true, false, &"curvature", TRIM_CURVED)
	return _row(PROFILE_FLAT, "Flat", &"flat", false, false, false, false, &"none", TRIM_PITCHED)


static func is_valid_id(profile: StringName) -> bool:
	return PROFILE_IDS.has(profile)


static func is_known(value: Variant) -> bool:
	var text := str(value).strip_edges()
	if text.is_empty():
		return false
	var lower := StringName(text.to_lower())
	if PROFILE_IDS.has(lower):
		return true
	match text.to_upper():
		"FLAT", "GABLE", "HIP", "MANSARD", "PARAPET", "DUTCH", "HALF_HIP", "HALF-HIP", "GAMBREL", "SHED", "BARREL", "DOME":
			return true
	return false


## A catalog id, a legacy BuildingBlueprint roof name, or flat. Never empty.
static func resolve(value: Variant) -> StringName:
	var text := str(value).strip_edges()
	if text.is_empty():
		return PROFILE_FLAT
	var lower := StringName(text.to_lower())
	if PROFILE_IDS.has(lower):
		return lower
	return legacy_profile(text)


## Map a BuildingBlueprint.RoofType name (or a friendly synonym) to a profile.
static func legacy_profile(roof_type: Variant) -> StringName:
	match str(roof_type).strip_edges().to_upper():
		"GABLE":
			return PROFILE_GABLE
		"HIP":
			return PROFILE_HIP
		"MANSARD":
			return PROFILE_MANSARD
		"PARAPET":
			return PROFILE_PARAPET
		"DUTCH", "HALF_HIP", "HALF-HIP":
			return PROFILE_DUTCH
		"GAMBREL":
			return PROFILE_GAMBREL
		"SHED":
			return PROFILE_SHED
		"BARREL", "BARREL_VAULT":
			return PROFILE_BARREL
		"DOME", "CUPOLA":
			return PROFILE_DOME
		_:
			return PROFILE_FLAT


## The handle set a new piece starts with. All three keys exist for every
## profile so a later switch keeps the player's value; has_pitch/has_parapet
## decide which controls are shown and which are used by the geometry.
static func default_handles(profile: StringName) -> Dictionary:
	var row := descriptor(profile)
	return (row["defaults"] as Dictionary).duplicate(true)


## Coerce any authored handle dictionary into the typed, in-range set. A missing,
## non-numeric, NaN or infinite value falls back to the profile default; a finite
## value is clamped to the DESIGN.md range. `pitch` is accepted as an alias.
static func clamp_handles(profile: StringName, handles: Variant) -> Dictionary:
	var out := default_handles(profile)
	var source: Dictionary = handles if handles is Dictionary else {}
	var pitch := _as_float(source.get("pitch_deg", source.get("pitch", null)))
	if not is_nan(pitch):
		out["pitch_deg"] = clampf(pitch, PITCH_MIN, PITCH_MAX)
	var overhang := _as_float(source.get("overhang", null))
	if not is_nan(overhang):
		out["overhang"] = clampf(overhang, OVERHANG_MIN, OVERHANG_MAX)
	var parapet := _as_float(source.get("parapet_height", source.get("parapet", null)))
	if not is_nan(parapet):
		out["parapet_height"] = clampf(parapet, PARAPET_MIN, PARAPET_MAX)
	return out


## Catalog controls for one profile: stable id, label, live slider range, unit and
## default. The UI types no tool code; it renders this array.
static func control_specs(profile: StringName) -> Array[Dictionary]:
	var row := descriptor(profile)
	var out: Array[Dictionary] = []
	for raw in row["controls"] as Array:
		out.append((raw as Dictionary).duplicate(true))
	return out


static func slot_ids(profile: StringName) -> Array[StringName]:
	var row := descriptor(profile)
	var out: Array[StringName] = []
	for raw in row["material_slots"] as Array:
		out.append(StringName(raw))
	return out


static func trim_kinds(profile: StringName) -> Array[StringName]:
	var row := descriptor(profile)
	var out: Array[StringName] = []
	for raw in row["trim"] as Array:
		out.append(StringName(raw))
	return out


# --- internals ---------------------------------------------------------------


static func _row(
	id: StringName,
	label: String,
	kind: StringName,
	needs_convex: bool,
	subdivides: bool,
	has_pitch: bool,
	has_parapet: bool,
	pitch_role: StringName,
	trim: Array[StringName]
) -> Dictionary:
	var controls: Array[Dictionary] = []
	if has_pitch:
		controls.append({
			"id": &"pitch",
			"label": "Pitch",
			"kind": &"slider",
			"min": PITCH_MIN,
			"max": PITCH_MAX,
			"step": 1.0,
			"default": PITCH_DEFAULT,
			"unit": "°",
			"live_preview": true,
		})
	if kind != &"flat" or id == PROFILE_FLAT:
		controls.append({
			"id": &"overhang",
			"label": "Overhang",
			"kind": &"slider",
			"min": OVERHANG_MIN,
			"max": OVERHANG_MAX,
			"step": 0.05,
			"default": OVERHANG_DEFAULT,
			"unit": "m",
			"live_preview": true,
		})
	if has_parapet:
		controls.append({
			"id": &"parapet_height",
			"label": "Parapet height",
			"kind": &"slider",
			"min": PARAPET_MIN,
			"max": PARAPET_MAX,
			"step": 0.05,
			"default": PARAPET_DEFAULT,
			"unit": "m",
			"live_preview": true,
		})
	var trim_copy: Array[StringName] = []
	for raw in trim:
		trim_copy.append(raw)
	return {
		"id": id,
		"label": label,
		"kind": kind,
		"needs_convex": needs_convex,
		"subdivides": subdivides,
		"has_pitch": has_pitch,
		"has_parapet": has_parapet,
		"pitch_role": pitch_role,
		"controls": controls,
		"trim": trim_copy,
		"material_slots": MATERIAL_SLOTS.duplicate(),
		"defaults": {
			"pitch_deg": PITCH_DEFAULT,
			"overhang": OVERHANG_DEFAULT,
			"parapet_height": PARAPET_DEFAULT,
		},
	}


static func _as_float(value: Variant) -> float:
	if value is float:
		return float(value) if is_finite(float(value)) else NAN
	if value is int:
		return float(value)
	return NAN
