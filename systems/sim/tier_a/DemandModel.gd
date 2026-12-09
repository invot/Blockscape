class_name DemandModel
extends RefCounted
## Move-in pressure and the move-out rule (P4.1 item 5). Integer and float maths
## only, no RNG here, so a test can assert exact quotas at exact inputs.
##
## Pressure is land value + utility coverage + how the residents feel, scaled by how
## much room the parcel has left. Capacity is per parcel, from area and density, so
## demand can never overfill a lot no matter how attractive it is.

## A household below this mean sentiment starts its bad-day counter (P4.1 item 5).
const MOVE_OUT_SENTIMENT := 25.0
## One game-week of consecutive daily checks.
const BAD_DAYS_PER_WEEK := 7
## Resident area by ZoneParcel density band: Low, Medium, High.
const AREA_PER_RESIDENT_M2 := [60.0, 35.0, 20.0]
## Households a fully attractive parcel would add per demand pass.
const BASE_MOVES_PER_DAY := 2.0
const LAND_VALUE_WEIGHT := 0.4
const UTILITY_WEIGHT := 0.3
const SENTIMENT_WEIGHT := 0.3
## Below this, nothing moves in; above it, at least one household does.
const MIN_PRESSURE := 0.05


## Resident slots for a lot. A 1 200 m² low-density lot holds 20, a 600 m²
## high-density lot holds 30. Zero for a degenerate polygon.
static func parcel_capacity(area_m2: float, density: int) -> int:
	if area_m2 <= 0.0:
		return 0
	var per_resident := float(
		AREA_PER_RESIDENT_M2[clampi(density, 0, AREA_PER_RESIDENT_M2.size() - 1)]
	)
	return maxi(int(area_m2 / per_resident), 1)


## Resident slots for a lot, by zone: industry and parks house nobody.
## Zone ids are ZoneParcel.Zone (data, not a system import).
static func parcel_capacity_for_zone(zone: int, area_m2: float, density: int) -> int:
	if zone == ZoneParcel.Zone.INDUSTRIAL or zone == ZoneParcel.Zone.PARK:
		return 0
	return parcel_capacity(area_m2, density)


## 0..1 willingness to fill the free slots. `occupancy_ratio` is 0 (empty) .. 1 (full).
static func move_in_pressure(
	land_value_0_100: float, utility_0_1: float, sentiment_0_100: float, occupancy_ratio: float
) -> float:
	var room := 1.0 - clampf(occupancy_ratio, 0.0, 1.0)
	if room <= 0.0:
		return 0.0
	var value_term := clampf(land_value_0_100 / 100.0, 0.0, 1.0)
	var utility_term := clampf(utility_0_1, 0.0, 1.0)
	var mood_term := clampf(sentiment_0_100 / 100.0, 0.0, 1.0)
	var pull := (
		LAND_VALUE_WEIGHT * value_term
		+ UTILITY_WEIGHT * utility_term
		+ SENTIMENT_WEIGHT * mood_term
	)
	return clampf(pull * room, 0.0, 1.0)


## Households that may move in this pass. Never exceeds the free slots, so the
## capacity rule holds even when the pressure is 1.0.
static func move_in_quota(pressure: float, free_slots: int) -> int:
	if free_slots <= 0:
		return 0
	var clamped := clampf(pressure, 0.0, 1.0)
	if clamped < MIN_PRESSURE:
		return 0
	var wanted := maxi(int(floor(clamped * BASE_MOVES_PER_DAY)), 1)
	return mini(wanted, free_slots)


static func should_move_out(bad_days: int) -> bool:
	return bad_days >= BAD_DAYS_PER_WEEK


static func occupancy_ratio(occupancy: int, capacity: int) -> float:
	if capacity <= 0:
		return 1.0
	return clampf(float(occupancy) / float(capacity), 0.0, 1.0)
