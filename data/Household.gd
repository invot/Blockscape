class_name Household
extends Resource
## A household: one home parcel, its member agent indices, an income band in int
## cents per month (ADR-008), a vehicle count and the move-out counter.
##
## Households drive demand; agents drive behaviour (skills/06 §2). Member indices
## are AgentTable indices, which are stable for the life of a save, so a household
## row never has to be rewritten on reload.

## Monthly income per band, int cents. Index = income tier 0..4.
const MONTHLY_INCOME_CENTS := [90_000, 180_000, 300_000, 480_000, 700_000]

@export var id: StringName = &""
@export var home_parcel_index: int = -1
@export var members: PackedInt32Array = PackedInt32Array()
@export var income_tier: int = 1
@export var monthly_income_cents: int = 0
@export var vehicle_count: int = 0
## Consecutive daily checks with a mean member sentiment below 25 (P4.1 item 5).
## DemandModel evicts the household at one full game-week.
@export var bad_days: int = 0


static func make(
	household_id: StringName, home_parcel: int, income_tier_value: int, _agent_seed: int = 0
) -> Household:
	var household := Household.new()
	household.id = household_id
	household.home_parcel_index = home_parcel
	household.income_tier = clampi(income_tier_value, 0, MONTHLY_INCOME_CENTS.size() - 1)
	household.monthly_income_cents = monthly_income(household.income_tier)
	household.vehicle_count = 1 if household.income_tier >= 2 else 0
	return household


static func monthly_income(tier: int) -> int:
	return int(MONTHLY_INCOME_CENTS[clampi(tier, 0, MONTHLY_INCOME_CENTS.size() - 1)])


func add_member(agent_index: int) -> bool:
	if agent_index < 0 or members.has(agent_index):
		return false
	members.append(agent_index)
	return true


func remove_member(agent_index: int) -> bool:
	var position := members.find(agent_index)
	if position < 0:
		return false
	members.remove_at(position)
	return true


func get_member_count() -> int:
	return members.size()


# --- save contract §5b ------------------------------------------------------

func to_row() -> Dictionary:
	return {
		"id": String(id),
		"home_parcel": home_parcel_index,
		"members": members.duplicate(),
		"income_tier": income_tier,
		"monthly_income_cents": monthly_income_cents,
		"vehicle_count": vehicle_count,
		"bad_days": bad_days,
	}


static func from_row(row: Dictionary) -> Household:
	var household := Household.new()
	household.id = StringName(str(row.get("id", "")))
	household.home_parcel_index = int(row.get("home_parcel", -1))
	var raw_members: Variant = row.get("members", PackedInt32Array())
	if raw_members is PackedInt32Array:
		household.members = raw_members
	elif raw_members is Array:
		for raw in raw_members:
			household.members.append(int(raw))
	household.income_tier = clampi(
		int(row.get("income_tier", 1)), 0, MONTHLY_INCOME_CENTS.size() - 1
	)
	household.monthly_income_cents = int(
		row.get("monthly_income_cents", monthly_income(household.income_tier))
	)
	household.vehicle_count = maxi(int(row.get("vehicle_count", 0)), 0)
	household.bad_days = maxi(int(row.get("bad_days", 0)), 0)
	return household
