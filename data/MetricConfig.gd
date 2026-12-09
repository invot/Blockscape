class_name MetricConfig
extends Resource
## Tuning for the civic metric fields (lane M). Data only: no systems/ or ui/
## imports, so this Resource stays cheap to load and safe to serialise.
##
## The 400 m district is covered by 100 x 100 cells of 4 m. Every coefficient that
## shapes noise, pollution, safety, education and land value lives here so a
## scenario can retune a metric without touching systems/metrics/.

## 4 m cells over the 400 m district: 100 x 100 (contract §5c get_cell_size()).
const CELL_SIZE := 4.0
const FIELD_SIZE := 100
const WORLD_MIN := Vector2(-200.0, -200.0)

const NOISE := &"noise"
const POLLUTION := &"pollution"
## The UtilityBar's Traffic id. Lane V owns that overlay (P3.3's congestion
## provider), so this lane registers no provider for it: the id stays here because
## the fields still compute a congestion value the models read.
const TRAFFIC := &"traffic"
const SAFETY := &"safety"
const EDUCATION := &"education"
const LAND_VALUE := &"land_value"

const METRIC_IDS := [NOISE, POLLUTION, TRAFFIC, SAFETY, EDUCATION, LAND_VALUE]

# --- noise: dB(A) ------------------------------------------------------------
## Quiet district floor. A point with no source nearby reports this.
@export var ambient_db := 34.0
## A road's class level is its near-field level at the edge of the asphalt. The
## reference distance is how far that near field reaches before the -20log10
## spreading decay starts, so a point on the road never reads louder than its class.
@export var noise_reference_m := 10.0
## Beyond this distance a road's contribution is below the ambient floor.
@export var noise_radius_m := 130.0
@export var road_db_base := 42.0
@export var road_db_per_kph := 0.20
@export var road_db_per_lane := 2.2
## A fully loaded road (load = 1.0) gets this much extra level.
@export var road_volume_bonus_db := 6.0
@export var industrial_noise_db := 62.0
@export var industrial_noise_radius_m := 55.0

# --- pollution: AQI 0..100 --------------------------------------------------
@export var base_pollution := 4.0
@export var industry_pollution_aqi := 48.0
@export var industry_pollution_radius_m := 70.0
@export var road_pollution_aqi := 16.0
@export var road_pollution_radius_m := 45.0

# --- traffic: congestion index 0..100 ---------------------------------------
@export var traffic_radius_m := 40.0
## Load a road carries with no development beside it: a base, plus one term per
## lane and one per km/h of its class, plus the load each building beside it
## adds. This is the volume proxy the noise model also reads.
@export var traffic_base_load := 0.15
@export var traffic_load_per_lane := 0.05
@export var traffic_load_per_kph := 0.0015
@export var traffic_load_per_building := 0.06
@export var traffic_search_m := 50.0

# --- safety: 0..100 ----------------------------------------------------------
@export var base_safety := 50.0
@export var road_lighting := 9.0
@export var road_lighting_radius_m := 28.0
@export var building_lighting := 3.0
@export var building_lighting_radius_m := 22.0
@export var park_safety := 8.0
@export var park_radius_m := 50.0
## Response-time proxy: full credit at the road edge, none past `zero`, and up to
## `response_penalty` points lost in between.
@export var response_distance_full_m := 15.0
@export var response_distance_zero_m := 260.0
@export var response_penalty := 22.0

# --- education: 0..100 -------------------------------------------------------
@export var school_radius_m := 90.0
## Inside this fraction of the radius coverage is 1.0 (the catchment proper).
@export var school_full_radius_ratio := 0.45
@export var school_education := 62.0
@export var library_radius_m := 45.0
@export var library_full_radius_ratio := 0.5
@export var library_education := 26.0
@export var education_base := 5.0

# --- land value: 0..100 ------------------------------------------------------
@export var value_weight_noise := 0.25
@export var value_weight_pollution := 0.20
@export var value_weight_safety := 0.20
@export var value_weight_education := 0.20
@export var value_weight_access := 0.15
## Noise mapped to 100..0 on the land-value axis.
@export var land_value_good_db := 38.0
@export var land_value_bad_db := 85.0
@export var commercial_value_bonus := 10.0
@export var commercial_radius_m := 45.0

# --- LUTs: low value first, high value last --------------------------------
## Noise reads hot: green is quiet, red is loud.
const RAMP_NOISE := [
	Color(0.20, 0.62, 0.34, 1.0),
	Color(0.80, 0.79, 0.28, 1.0),
	Color(0.95, 0.55, 0.18, 1.0),
	Color(0.85, 0.18, 0.14, 1.0),
]
## Lane V's traffic overlay reads as a warning: free flow green, jam red. Kept
## here beside the other ramps for a scenario that shows the congestion field.
const RAMP_TRAFFIC := [
	Color(0.22, 0.64, 0.38, 1.0),
	Color(0.86, 0.84, 0.26, 1.0),
	Color(0.94, 0.52, 0.16, 1.0),
	Color(0.82, 0.16, 0.18, 1.0),
]
## Pollution is the only "bad when hot" field with a provider and no UI chip yet.
const RAMP_POLLUTION := [
	Color(0.24, 0.66, 0.36, 1.0),
	Color(0.86, 0.82, 0.28, 1.0),
	Color(0.92, 0.50, 0.20, 1.0),
	Color(0.52, 0.20, 0.58, 1.0),
]
## Safety, education and land value read as "good when green".
const RAMP_SAFETY := [
	Color(0.82, 0.18, 0.16, 1.0),
	Color(0.94, 0.60, 0.20, 1.0),
	Color(0.94, 0.90, 0.34, 1.0),
	Color(0.22, 0.66, 0.36, 1.0),
]
const RAMP_EDUCATION := [
	Color(0.42, 0.24, 0.62, 1.0),
	Color(0.24, 0.52, 0.80, 1.0),
	Color(0.24, 0.72, 0.62, 1.0),
	Color(0.25, 0.68, 0.32, 1.0),
]
const RAMP_LAND_VALUE := [
	Color(0.45, 0.31, 0.20, 1.0),
	Color(0.78, 0.62, 0.26, 1.0),
	Color(0.68, 0.82, 0.36, 1.0),
	Color(0.24, 0.66, 0.40, 1.0),
]


## Every provider this lane registers: noise, pollution, safety, education and
## land value. Traffic is **not** here — lane V owns that overlay id, and two
## providers under one id would fight (CR-026/§5c: one owner per overlay).
## Pollution has no chip in the frozen HUD catalogue, so its provider is ready for
## the day lane H adds one; the other four light their disabled toggles today.
static func overlay_specs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append({
		"id": NOISE, "field": NOISE, "label": "Noise",
		"min": 30.0, "max": 85.0, "ramp": RAMP_NOISE,
	})
	out.append({
		"id": POLLUTION, "field": POLLUTION, "label": "Pollution",
		"min": 0.0, "max": 100.0, "ramp": RAMP_POLLUTION,
	})
	out.append({
		"id": SAFETY, "field": SAFETY, "label": "Safety",
		"min": 0.0, "max": 100.0, "ramp": RAMP_SAFETY,
	})
	out.append({
		"id": EDUCATION, "field": EDUCATION, "label": "Education",
		"min": 0.0, "max": 100.0, "ramp": RAMP_EDUCATION,
	})
	out.append({
		"id": LAND_VALUE, "field": LAND_VALUE, "label": "Land value",
		"min": 0.0, "max": 100.0, "ramp": RAMP_LAND_VALUE,
	})
	return out


static func metric_label(id: StringName) -> String:
	match id:
		NOISE:
			return "Noise"
		POLLUTION:
			return "Pollution"
		TRAFFIC:
			return "Traffic"
		SAFETY:
			return "Safety"
		EDUCATION:
			return "Education"
		LAND_VALUE:
			return "Land value"
	return String(id).capitalize()


## The neutral value a metric reports before its first recompute. A call must
## answer honestly, never with an error (contract §1).
static func neutral_value(id: StringName) -> float:
	match id:
		NOISE:
			return 34.0
		POLLUTION:
			return 4.0
		SAFETY:
			return 50.0
		LAND_VALUE:
			return 50.0
	return 0.0
