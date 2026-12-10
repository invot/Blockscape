class_name VitalsFeed
extends RefCounted
## Real readings for the five vitals meters: Happy, Safety, School, Green, Water.
##
## CR-008 left the meters without a core source and they showed fixed stub values
## forever, even in an empty district. This reads the late-bound services through
## ServiceLocator, duck-typed (ui/ never imports systems/), and weights every civic
## reading by the residents of each parcel, so an empty lot never moves a meter:
##   Happy  - the parcel's published sentiment mean (metrics.get_sentiment, 0..100)
##   Safety - metrics.sample_safety at the parcel centroid (0..100)
##   School - metrics.sample_education at the centroid (0..100)
##   Green  - 100 - metrics.sample_pollution (AQI 0..100)
##   Water  - the share of residents whose parcel utilities.is_served(id, &"water")
## Nobody living in the district is no reading at all: every value is 0 and
## `residents` is 0, which the HUD says in each meter's tooltip.

const COUNT := 5
const WATER := &"water"


## {values: Array[float] (0..1, meter order), residents: int, available: bool}.
## available is false when the parcel or metrics service is missing.
static func compute() -> Dictionary:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	var metrics: Object = ServiceLocator.get_service(&"metrics")
	return compute_from(parcels, metrics, ServiceLocator.get_service(&"utilities"))


## The same reading from explicit services, so a test can pass fakes.
static func compute_from(parcels: Object, metrics: Object, utilities: Object) -> Dictionary:
	var result := {"values": _zeros(), "residents": 0, "available": false}
	if parcels == null or metrics == null:
		return result
	if not parcels.has_method("get_parcels") or not metrics.has_method("get_sentiment"):
		return result
	result["available"] = true
	var can_serve := utilities != null and utilities.has_method("is_served")
	var list: Variant = parcels.call("get_parcels")
	if not (list is Array):
		return result
	var sums := _zeros()
	var residents := 0
	var parcel_array: Array = list
	for position in parcel_array.size():
		var parcel: Object = parcel_array[position] as Object
		if parcel == null:
			continue
		var parcel_id := StringName(str(parcel.get("id")))
		var index := position
		if parcels.has_method("get_parcel_index"):
			var found := int(parcels.call("get_parcel_index", parcel_id))
			if found >= 0:
				index = found
		var rollup: Variant = metrics.call("get_sentiment", index)
		if not (rollup is Dictionary):
			continue
		var count := int((rollup as Dictionary).get("count", 0))
		if count <= 0:
			continue
		residents += count
		var weight := float(count)
		sums[0] += float((rollup as Dictionary).get("mean", 0.0)) * weight
		var centroid := Vector2.ZERO
		if parcel.has_method("get_centroid"):
			centroid = parcel.call("get_centroid")
		sums[1] += _sample(metrics, &"sample_safety", centroid) * weight
		sums[2] += _sample(metrics, &"sample_education", centroid) * weight
		sums[3] += (100.0 - _sample(metrics, &"sample_pollution", centroid)) * weight
		if can_serve and bool(utilities.call("is_served", parcel_id, WATER)):
			sums[4] += 100.0 * weight
	result["residents"] = residents
	if residents <= 0:
		return result
	var values := _zeros()
	for i in COUNT:
		values[i] = clampf(sums[i] / float(residents) / 100.0, 0.0, 1.0)
	result["values"] = values
	return result


static func _sample(metrics: Object, method: StringName, xz: Vector2) -> float:
	if not metrics.has_method(method):
		return 0.0
	return clampf(float(metrics.call(method, xz)), 0.0, 100.0)


static func _zeros() -> Array[float]:
	var out: Array[float] = []
	out.resize(COUNT)
	out.fill(0.0)
	return out
