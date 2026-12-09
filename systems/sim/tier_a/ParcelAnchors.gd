class_name ParcelAnchors
extends RefCounted
## The parcel facts one Tier A step needs: plan centroid, resident capacity, land
## value and utility coverage, per parcel index. Primitives only, so a worker thread
## may read it while the main thread replaces the whole object with the next
## snapshot (skills/06 §2, §8).
##
## Index space is ParcelManager's dense array order: `get_parcels()[index]`. A test
## or a scenario may install an explicit snapshot through SimService instead.

var count: int = 0
var centroid: PackedVector2Array = PackedVector2Array()
var capacity: PackedInt32Array = PackedInt32Array()
var land_value: PackedFloat32Array = PackedFloat32Array()
var utility_score: PackedFloat32Array = PackedFloat32Array()


func clear() -> void:
	count = 0
	centroid.clear()
	capacity.clear()
	land_value.clear()
	utility_score.clear()


## Append one parcel. `residents` is clamped at zero; a zero-capacity parcel still
## gets a row so an index survives, it just never houses anybody.
func add_parcel(
	centroid_xz: Vector2, residents: int, land_value_0_100: float, utility_0_1: float
) -> int:
	var index := count
	centroid.append(centroid_xz)
	capacity.append(maxi(residents, 0))
	land_value.append(clampf(land_value_0_100, 0.0, 100.0))
	utility_score.append(clampf(utility_0_1, 0.0, 1.0))
	count += 1
	return index


func set_parcel(
	index: int, centroid_xz: Vector2, residents: int, land_value_0_100: float, utility_0_1: float
) -> void:
	if index < 0 or index >= count:
		return
	centroid[index] = centroid_xz
	capacity[index] = maxi(residents, 0)
	land_value[index] = clampf(land_value_0_100, 0.0, 100.0)
	utility_score[index] = clampf(utility_0_1, 0.0, 1.0)


func has_parcel(index: int) -> bool:
	return index >= 0 and index < count


func get_centroid(index: int) -> Vector2:
	if not has_parcel(index):
		return Vector2.ZERO
	return centroid[index]


func get_capacity(index: int) -> int:
	if not has_parcel(index):
		return 0
	return capacity[index]


## Total resident slots in the district. Demand is capped by this, not by a global
## target: a city with no parcels can never gain a citizen.
func total_capacity() -> int:
	var total := 0
	for value in capacity:
		total += value
	return total
