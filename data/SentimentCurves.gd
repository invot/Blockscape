class_name SentimentCurves
extends RefCounted
## Content for the subjective layer (skills/06 §5, P4.3 item 1). Data only: the six
## clamped piecewise-linear curves, their cause labels, and the citizen display
## names. No systems/ or ui/ import.
##
## A curve is an Array of [input, delta] pairs of floats, sorted by input. Outside
## the ends the delta is clamped; between two points it is linear. `evaluate()` is
## exact at every breakpoint (it returns the stored value, never a lerp with
## t == 1), so a test can assert the breakpoint table itself. Pairs, not Vector2:
## Vector2 stores 32-bit floats, and 0.95 would not land on its own breakpoint.

##
## `NEUTRAL_INPUTS` is the input that scores zero on each curve. It is the degraded
## value a missing source reports: a district that has no canopy field must not
## punish every citizen for having no data. A test keeps the two tables in step.

const NOISE_DB := &"noise"
const GROCERY_M := &"grocery"
const CANOPY_PCT := &"canopy"
const COMMUTE_DELAY_MIN := &"commute_delay"
const UTILITY_RELIABILITY := &"utility_reliability"
const POLLUTION_AQI := &"pollution"

## Fixed order. The scorer reports terms in this order, so an exact tie for the
## second cause always keeps the earlier curve.
const CAUSE_IDS := [
	NOISE_DB,
	GROCERY_M,
	CANOPY_PCT,
	COMMUTE_DELAY_MIN,
	UTILITY_RELIABILITY,
	POLLUTION_AQI,
]

## Speech-chip copy. A cause the player cannot read is not actionable, and praise
## must not wear complaint copy: a green chip that says "Power cuts +2" is a copy
## bug (P4.3 check A1). Each curve has a complaint label here and a praise label in
## `PRAISE_LABELS`; the sign of the rounded delta picks one. The noise pair names
## the home parcel, because that is where the score samples it (A5).
const CAUSE_LABELS := {
	NOISE_DB: "Noisy at home",
	GROCERY_M: "Far from shops",
	CANOPY_PCT: "Little greenery",
	COMMUTE_DELAY_MIN: "Long commute",
	UTILITY_RELIABILITY: "Power cuts",
	POLLUTION_AQI: "Polluted air",
}

## The praise half of every pair, chosen when the rounded delta is positive. Same
## fixed order as `CAUSE_LABELS`; a curve that is missing here keeps complaint copy.
const PRAISE_LABELS := {
	NOISE_DB: "Quiet at home",
	GROCERY_M: "Near shops",
	CANOPY_PCT: "Lots of greenery",
	COMMUTE_DELAY_MIN: "Short commute",
	UTILITY_RELIABILITY: "Reliable power",
	POLLUTION_AQI: "Clean air",
}

## Tuned for a 400 m district: ambient noise is 34 dB(A) (MetricConfig), a walk is
## 1.35 m/s (skills/06 §4), so a commute is minutes, not tens of minutes. Deltas
## are score points around the neutral 50 in skills/06 §5.
const BREAKPOINTS := {
	NOISE_DB: [
		[0.0, 6.0], [35.0, 4.0], [45.0, 0.0], [55.0, -6.0],
		[65.0, -14.0], [75.0, -22.0], [90.0, -30.0],
	],
	GROCERY_M: [
		[0.0, 6.0], [150.0, 4.0], [300.0, 0.0], [600.0, -4.0],
		[1200.0, -9.0], [2400.0, -14.0],
	],
	CANOPY_PCT: [
		[0.0, -6.0], [10.0, -3.0], [25.0, 0.0], [50.0, 4.0],
		[75.0, 7.0], [100.0, 9.0],
	],
	COMMUTE_DELAY_MIN: [
		[0.0, 4.0], [3.0, 2.0], [6.0, 0.0], [12.0, -4.0],
		[20.0, -9.0], [35.0, -14.0],
	],
	UTILITY_RELIABILITY: [
		[0.0, -18.0], [0.5, -9.0], [0.8, -3.0], [0.95, 0.0], [1.0, 2.0],
	],
	POLLUTION_AQI: [
		[0.0, 4.0], [20.0, 1.0], [40.0, 0.0], [60.0, -6.0],
		[80.0, -12.0], [100.0, -20.0],
	],
}

## The zero point of every curve, i.e. the value a missing source reports.
const NEUTRAL_INPUTS := {
	NOISE_DB: 45.0,
	GROCERY_M: 300.0,
	CANOPY_PCT: 25.0,
	COMMUTE_DELAY_MIN: 6.0,
	UTILITY_RELIABILITY: 0.95,
	POLLUTION_AQI: 40.0,
}

## Display names are derived from the agent seed, so a reload shows the same
## person and no name column is saved. Appending is safe; reordering is not.
const FIRST_NAMES := [
	"Ada", "Ana", "Ben", "Carla", "Dev", "Elena", "Felix", "Gloria", "Hana", "Ivan",
	"Jonas", "Kira", "Luis", "Maya", "Nadia", "Omar", "Pia", "Quinn", "Rosa", "Sam",
	"Tara", "Ugo", "Vera", "Wes", "Yara", "Zoe",
]
const LAST_NAMES := [
	"Almeida", "Bauer", "Chen", "Diaz", "Erdos", "Fischer", "Garcia", "Haas",
	"Ito", "Jansen", "Kaur", "Lind", "Moreau", "Novak", "Okafor", "Petrov",
	"Quist", "Rossi", "Silva", "Tanaka", "Ueda", "Varga", "Weiss", "Yilmaz",
]


## Clamped piecewise-linear evaluation of one curve. An unknown id answers 0.0, so
## a caller never crashes on a typo.
static func evaluate(curve_id: StringName, x: float) -> float:
	var points: Array = BREAKPOINTS.get(curve_id, [])
	if points.is_empty():
		return 0.0
	var first: Array = points[0]
	var first_x := float(first[0])
	var first_y := float(first[1])
	if x <= first_x:
		return first_y
	var previous_x := first_x
	var previous_y := first_y
	for index in range(1, points.size()):
		var point: Array = points[index]
		var point_x := float(point[0])
		var point_y := float(point[1])
		if x < point_x:
			var span := point_x - previous_x
			if span <= 0.0:
				return point_y
			return lerpf(previous_y, point_y, (x - previous_x) / span)
		previous_x = point_x
		previous_y = point_y
	return previous_y


static func points_for(curve_id: StringName) -> Array:
	return BREAKPOINTS.get(curve_id, [])


## The input where this curve crosses zero. Tests and the degraded path use it.
static func neutral_input(curve_id: StringName) -> float:
	return float(NEUTRAL_INPUTS.get(curve_id, 0.0))


## Chip copy for one cause, chosen by the sign of its rounded delta. `delta`
## defaults to 0, so a caller that only wants the curve's term keeps complaint copy.
static func cause_label(curve_id: StringName, delta: int = 0) -> String:
	if delta > 0:
		return String(PRAISE_LABELS.get(curve_id, String(curve_id).capitalize()))
	return String(CAUSE_LABELS.get(curve_id, String(curve_id).capitalize()))


static func has_curve(curve_id: StringName) -> bool:
	return BREAKPOINTS.has(curve_id)


## Deterministic name from the agent seed (skills/06 §8: the seed, never the
## global RNG). A second RNG instance leaves AgentProfile's draw order untouched.
static func display_name_for_seed(agent_seed: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = agent_seed
	var first: String = FIRST_NAMES[rng.randi_range(0, FIRST_NAMES.size() - 1)]
	var last: String = LAST_NAMES[rng.randi_range(0, LAST_NAMES.size() - 1)]
	return "%s %s" % [first, last]
