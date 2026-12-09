class_name EconomyConfig
extends RefCounted
## Municipal budget tuning: every rate, fee, milestone and loan in one table.
##
## Money is integer cents everywhere (ADR-008). Areas stay floats because they are
## geometry, not money; every cents value is rounded to an int exactly once, by the
## helper that owns the formula.
##
## Rates are annual basis points of assessed value and are billed per in-game hour
## so the treasury moves continuously instead of jumping on the first of a month.
## 1 basis point = 0.01 %.

## Mirrors the GameClock calendar (24 h, 30-day months, 12 months). GameClock is
## the authority; these stay local so the pure budget maths never needs a tree.
const HOURS_PER_DAY := 24
const DAYS_PER_MONTH := 30
const HOURS_PER_MONTH := HOURS_PER_DAY * DAYS_PER_MONTH ## 720
const HOURS_PER_YEAR := HOURS_PER_MONTH * 12 ## 8,640

const MONTH_NAMES: Array[String] = [
	"January", "February", "March", "April", "May", "June",
	"July", "August", "September", "October", "November", "December",
]

## Assessed value of one square metre of floor area. A 120 m² two-storey house is
## assessed at 28,800,000 cents (§288,000), roughly its build cost.
const ASSESSED_CENTS_PER_M2_FLOOR := 40_000

## Annual property tax per zone, indexed by ZoneParcel.Zone. Civic and park land is
## not taxed; industrial is taxed lowest because it is the hardest to keep.
const PROPERTY_TAX_BP: Array[int] = [100, 125, 0, 60, 0]

## One job per this many floor square metres of commercial building.
const WORKER_AREA_M2 := 60.0
## Net sales-tax yield of one commercial worker for one in-game hour.
const SALES_TAX_CENTS_PER_WORKER_HOUR := 4

const ROAD_MAINTENANCE_CENTS_PER_M_HOUR := 2
const UTILITY_MAINTENANCE_CENTS_PER_NODE_HOUR := 5

## Balance below zero for this many game-days is the soft fail state.
const INSOLVENCY_DAYS := 30
## What services run at while insolvent (the degraded state, never a hard stop).
const INSOLVENT_SERVICE_LEVEL := 0.6

## One-time grants, checked on every hourly accrual. A grant is paid in the hour the
## count first reaches its threshold and never again (the reached set is saved).
const MILESTONES: Array[Dictionary] = [
	{"id": &"parcels_10", "label": "10 lots zoned", "kind": &"parcels", "at": 10, "cents": 50_000},
	{"id": &"parcels_25", "label": "25 lots zoned", "kind": &"parcels", "at": 25, "cents": 100_000},
	{"id": &"parcels_50", "label": "50 lots zoned", "kind": &"parcels", "at": 50, "cents": 200_000},
	{"id": &"buildings_25", "label": "25 buildings", "kind": &"buildings", "at": 25, "cents": 100_000},
	{"id": &"buildings_100", "label": "100 buildings", "kind": &"buildings", "at": 100, "cents": 400_000},
	{"id": &"buildings_200", "label": "200 buildings", "kind": &"buildings", "at": 200, "cents": 800_000},
]

## Emergency loans the soft-fail card offers. Fee is in basis points of principal,
## spread over the term so the hourly repayment is a whole number of cents.
const LOANS: Array[Dictionary] = [
	{
		"id": &"emergency",
		"label": "Emergency loan",
		"principal_cents": 5_000_000,
		"fee_bp": 1000,
		"term_days": 120,
	},
	{
		"id": &"bridge",
		"label": "Bridge loan",
		"principal_cents": 15_000_000,
		"fee_bp": 800,
		"term_days": 240,
	},
	{
		"id": &"recovery",
		"label": "Recovery bond",
		"principal_cents": 40_000_000,
		"fee_bp": 600,
		"term_days": 360,
	},
]

const MAX_ACTIVE_LOANS := 3


## Integer division rounded half-up, the one rounding rule for cents.
static func round_div(numerator: int, denominator: int) -> int:
	if denominator == 0:
		return 0
	if numerator >= 0:
		return (numerator + denominator / 2) / denominator
	return -((-numerator + denominator / 2) / denominator)


## Annual property tax for a zone, in basis points. Unknown zones pay nothing.
static func zone_rate_bp(zone: int) -> int:
	if zone < 0 or zone >= PROPERTY_TAX_BP.size():
		return 0
	return PROPERTY_TAX_BP[zone]


## Land value 0..100 becomes 0.5x .. 1.5x of the neutral assessment, in basis points.
static func land_value_multiplier_bp(land_value: float) -> int:
	return 5000 + int(round(clampf(land_value, 0.0, 100.0) * 100.0))


## Assessed value of a building: floor area x value per m² x land-value multiplier.
static func assessed_cents(area_m2: float, storeys: int, land_value: float) -> int:
	var floor_m2 := maxf(area_m2, 0.0) * float(maxi(storeys, 1))
	var scale := float(ASSESSED_CENTS_PER_M2_FLOOR) * float(land_value_multiplier_bp(land_value)) / 10000.0
	return int(round(floor_m2 * scale))


## The hourly slice of an annual tax on `assessed_cents` at `rate_bp`.
static func property_tax_hourly_cents(assessed_cents_value: int, rate_bp: int) -> int:
	if assessed_cents_value <= 0 or rate_bp <= 0:
		return 0
	return round_div(assessed_cents_value * rate_bp, 10_000 * HOURS_PER_YEAR)


## Total repayment for one loan offer, principal plus fee.
static func loan_repay_total_cents(principal_cents: int, fee_bp: int) -> int:
	return round_div(principal_cents * (10_000 + maxi(fee_bp, 0)), 10_000)


## Hourly repayment slice for one loan offer, at least one cent.
static func loan_repay_per_hour_cents(principal_cents: int, fee_bp: int, term_days: int) -> int:
	var hours := maxi(term_days, 1) * HOURS_PER_DAY
	return maxi(round_div(loan_repay_total_cents(principal_cents, fee_bp), hours), 1)


static func zone_key(zone: int) -> String:
	var names: Array = ZoneParcel.Zone.keys()
	return String(names[clampi(zone, 0, names.size() - 1)]).to_lower()


static func month_label(month: int, year: int) -> String:
	var name: String = MONTH_NAMES[clampi(month - 1, 0, MONTH_NAMES.size() - 1)]
	return "%s · Year %d" % [name, year]
