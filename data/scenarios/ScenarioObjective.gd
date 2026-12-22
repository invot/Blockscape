class_name ScenarioObjective
extends Resource
## One objective from a scenario content file. Pure data: no tree, no services, no
## money formatting, so a headless test can pin every boundary predicate without
## building a world (skills/08 §4).
##
## Kinds:
##   METRIC   a district-wide civic metric must hold a threshold for N game-days.
##            comparison "max" (default) = value >= threshold, "min" = value <=
##            threshold. required_days 0 completes on the predicate alone.
##   BUDGET   the treasury balance, in integer cents, must be >= threshold. With
##            required_days > 0 the floor must hold for N game-days, so a floor that
##            is already true at the start is still a goal.
##   COUNT    use_tag empty: at least `count` lots of `zone` (and at least
##            min_area_m2 each). use_tag set: at least `count` placed buildings
##            with that blueprint use tag, on lots of `zone` when one is given.
##   PRESERVE the parcel `parcel_id` keeps its starting outline and zone.
##
## `after` names an earlier objective: until that one is complete this one neither
## counts days nor completes, so a floor that is true at the start is not a free goal.
##
## The tracker owns progress; this Resource owns the definition and the predicate.
## Money stays integer cents at the source; `threshold` is a float only because a
## metric can be fractional, and a budget threshold is converted with int() at the
## one place that formats it.

enum Kind { METRIC, BUDGET, COUNT, PRESERVE }
enum Comparison { AT_LEAST, AT_MOST }

const KIND_NAMES := {
	"metric": Kind.METRIC,
	"budget": Kind.BUDGET,
	"count": Kind.COUNT,
	"preserve": Kind.PRESERVE,
}
const COMPARISON_NAMES := {"max": Comparison.AT_LEAST, "min": Comparison.AT_MOST}
## ZoneParcel.Zone order, mirrored because data/ may import only data. A new zone
## lands here with a test (data/ZoneParcel.gd).
const ZONE_NAMES := {
	"residential": 0,
	"commercial": 1,
	"civic": 2,
	"industrial": 3,
	"park": 4,
}

@export var id: StringName = &""
@export var kind: Kind = Kind.METRIC
@export var label: String = ""
@export var metric: StringName = &""
@export var comparison: Comparison = Comparison.AT_LEAST
@export var threshold: float = 0.0
@export var required_days: int = 0
## -1 = any zone. Mirrors ZoneParcel.Zone values.
@export var zone: int = -1
@export var use_tag: StringName = &""
@export var count: int = 1
@export var min_area_m2: float = 0.0
@export var parcel_id: StringName = &""
@export var unit: String = ""
@export var after_id: StringName = &""


## Strict parse: null for an unknown kind, a missing field or a malformed value,
## so a content file is either usable or refused as a whole.
static func from_dict(data: Dictionary) -> ScenarioObjective:
	var kind_name := str(data.get("kind", "")).to_lower()
	if not KIND_NAMES.has(kind_name):
		push_warning("ScenarioObjective: unknown kind '%s'." % kind_name)
		return null

	var objective := ScenarioObjective.new()
	objective.id = StringName(str(data.get("id", "")))
	objective.kind = int(KIND_NAMES[kind_name]) as Kind
	objective.label = str(data.get("label", ""))
	objective.metric = StringName(str(data.get("metric", "")))
	objective.comparison = int(
		COMPARISON_NAMES.get(str(data.get("comparison", "max")).to_lower(), Comparison.AT_LEAST)
	) as Comparison
	objective.threshold = float(data.get("threshold", 0.0))
	objective.required_days = int(data.get("required_days", 0))
	objective.zone = zone_from_name(str(data.get("zone", "")))
	objective.use_tag = StringName(str(data.get("use_tag", "")))
	objective.count = int(data.get("count", 1))
	objective.min_area_m2 = float(data.get("min_area_m2", 0.0))
	objective.parcel_id = StringName(str(data.get("parcel_id", "")))
	objective.unit = str(data.get("unit", ""))
	objective.after_id = StringName(str(data.get("after", "")))
	if not objective.validate():
		push_warning("ScenarioObjective: objective '%s' is invalid." % objective.id)
		return null
	return objective


static func zone_from_name(name: String) -> int:
	var key := name.strip_edges().to_lower()
	if key.is_empty():
		return -1
	return int(ZONE_NAMES.get(key, -1))


func validate() -> bool:
	if id == &"" or label.strip_edges().is_empty():
		return false
	if not is_finite(threshold):
		return false
	match kind:
		Kind.METRIC:
			return (
				metric != &""
				and required_days >= 0
				and required_days <= 366
				and threshold >= 0.0
			)
		Kind.BUDGET:
			return threshold >= 0.0 and required_days >= 0 and required_days <= 366
		Kind.COUNT:
			return count >= 1 and (zone >= 0 or use_tag != &"")
		Kind.PRESERVE:
			return parcel_id != &""
	return false


## The completion predicate, on the objective's current observation. Exact at the
## boundary: a value equal to the threshold is met. Values are the district metric
## mean, the balance in cents, an entity count, or 1.0 for a preserved parcel.
func predicate_met(value: float) -> bool:
	if not is_finite(value):
		return false
	match kind:
		Kind.METRIC, Kind.BUDGET:
			if comparison == Comparison.AT_MOST:
				return value <= threshold
			return value >= threshold
		Kind.COUNT:
			return value >= float(count)
		Kind.PRESERVE:
			return value >= 0.5
	return false


## Fraction of the way to the target, for the cumulative kinds. Metric and preserve
## progress is the tracker's job (days held, current state), so this answers 1/0.
func ratio(value: float) -> float:
	match kind:
		Kind.BUDGET:
			if threshold <= 0.0:
				return 1.0
			return clampf(value / threshold, 0.0, 1.0)
		Kind.COUNT:
			return clampf(value / float(maxi(count, 1)), 0.0, 1.0)
	return 1.0 if predicate_met(value) else 0.0


func to_dict() -> Dictionary:
	return {
		"id": String(id),
		"kind": str(KIND_NAMES.keys()[int(kind)]),
		"label": label,
		"metric": String(metric),
		"comparison": "min" if comparison == Comparison.AT_MOST else "max",
		"threshold": threshold,
		"required_days": required_days,
		"zone": zone,
		"use_tag": String(use_tag),
		"count": count,
		"min_area_m2": min_area_m2,
		"parcel_id": String(parcel_id),
		"unit": unit,
		"after": String(after_id),
	}
