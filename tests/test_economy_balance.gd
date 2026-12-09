extends "res://tests/TestCase.gd"
## Municipal budget loop: hourly tax/upkeep arithmetic to the cent, the monthly
## rollup against real balance movement, the 30-day insolvency gate, loans, the
## reference-block balance pass, and the report card's shape.
##
## Contract: skills/01 §2/§5b, docs/04 ADR-008, skills/08.

## The balance-pass block: 60 lots, 200 buildings, 1 km of road, 180 utility nodes.
## Hourly figures at the tuned rates; the test asserts them so a rate edit that
## quietly breaks the balance pass fails here and not in a playtest.
const REF_REVENUE_HOURLY := 4_322
const REF_EXPENSE_HOURLY := 2_900
const REF_NET_HOURLY := 1_422
const REF_GRANTS_TOTAL := 1_650_000


class FakeParcel:
	var zone := 0


class FakeBlueprint:
	var use_tag: StringName = &"residential"
	var floors: Array = [null, null]

	func storeys() -> int:
		return floors.size()


class FakeBuilding:
	var blueprint: Variant = null
	var transform := Transform3D.IDENTITY

	func get_footprint_world() -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)
		])


class FakeParcels:
	var count := 2
	var parcel_zone := 0

	func get_count() -> int:
		return count

	func parcel_at(_point: Vector2) -> Object:
		var parcel := FakeParcel.new()
		parcel.zone = parcel_zone
		return parcel


class FakeBuildings:
	var items: Array = []

	func get_all() -> Array:
		return items


class FakeUtilities:
	## Mirrors UtilityService.IMPORT_REASON: the reason on the hourly import bill.
	const IMPORT_REASON := "Utility imports"
	var tariff := 0
	var nodes_per_service := 0
	var pays := false

	func get_import_cost_per_hour() -> int:
		return tariff

	func get_nodes(_service_id: StringName) -> Array:
		if nodes_per_service <= 0:
			return []
		return range(nodes_per_service)

	## Models UtilityService._bill_imports(): one transaction when the treasury can
	## cover the quoted bill. False means the lane refuses to pay.
	func bill() -> bool:
		if tariff <= 0:
			return true
		if not pays:
			return false
		return EconomyManager.deduct(tariff, IMPORT_REASON)


class FakeRoadSegment extends RoadSegment:
	var length_m := 0.0

	func get_length() -> float:
		return length_m


class FakeRoadNetwork extends RoadNetwork:
	var length_m := 0.0

	func get_segments() -> Array[RoadSegment]:
		var out: Array[RoadSegment] = []
		if length_m <= 0.0:
			return out
		var segment := FakeRoadSegment.new()
		segment.length_m = length_m
		out.append(segment)
		return out


# --- the pure arithmetic ----------------------------------------------------

func test_property_tax_arithmetic_to_the_cent() -> void:
	var snapshot := {
		"parcels": 0,
		"buildings": [
			# 120 m² x 2 floors x §400/m² = 9,600,000 assessed; 1 %/yr = 96,000 cents;
			# 96,000 / 8,640 h = 11.11 -> 11 cents.
			{"zone": ZoneParcel.Zone.RESIDENTIAL, "area_m2": 120.0, "storeys": 2, "land_value": 50.0},
			# 200 m² x 2 x §400 = 16,000,000; 1.25 %/yr = 200,000 cents; /8,640 = 23.14 -> 23.
			{"zone": ZoneParcel.Zone.COMMERCIAL, "area_m2": 200.0, "storeys": 2, "land_value": 50.0},
			{"zone": ZoneParcel.Zone.CIVIC, "area_m2": 150.0, "storeys": 1, "land_value": 50.0},
		],
		"road_m": 0.0,
		"utility_nodes": 0,
	}
	var budget := MunicipalBudget.compute(snapshot)
	var by_id := _lines_by_id(budget["revenue_lines"])
	check_eq(int(by_id[&"property_tax_residential"]["cents"]), 11, "residential hourly tax")
	check_eq(int(by_id[&"property_tax_commercial"]["cents"]), 23, "commercial hourly tax")
	check_false(by_id.has(&"property_tax_civic"), "civic land pays no property tax")
	# The 200 m² two-storey shop also supplies 400 floor-m² / 60 = 7 jobs at 4 cents.
	check_eq(int(by_id[&"sales_tax"]["cents"]), 28, "7 commercial workers x 4 cents")
	check_eq(int(budget["revenue_cents"]), 62, "the two taxed zones plus sales tax")


func test_land_value_scales_the_assessment() -> void:
	var cheap := MunicipalBudget.compute(_one_building_snapshot(0, 120.0, 2, 0.0))
	var neutral := MunicipalBudget.compute(_one_building_snapshot(0, 120.0, 2, 50.0))
	var dear := MunicipalBudget.compute(_one_building_snapshot(0, 120.0, 2, 100.0))
	var cheap_cents := int(_lines_by_id(cheap["revenue_lines"])[&"property_tax_residential"]["cents"])
	var neutral_cents := int(_lines_by_id(neutral["revenue_lines"])[&"property_tax_residential"]["cents"])
	var dear_cents := int(_lines_by_id(dear["revenue_lines"])[&"property_tax_residential"]["cents"])
	check_eq(neutral_cents, 11, "neutral land value at 50")
	check_eq(cheap_cents, 6, "half value: 48,000 cents/yr / 8,640 -> 5.55 -> 6")
	check_eq(dear_cents, 17, "1.5x value: 144,000 cents/yr / 8,640 -> 16.67 -> 17")


func test_sales_tax_counts_commercial_workers_only() -> void:
	var snapshot := {
		"parcels": 0,
		"buildings": [
			# 120 m² x 2 floors / 60 m² per job = 4 commercial workers.
			{"zone": ZoneParcel.Zone.COMMERCIAL, "area_m2": 120.0, "storeys": 2, "land_value": 50.0},
			# Same floor area, residential: no sales tax and no worker count.
			{"zone": ZoneParcel.Zone.RESIDENTIAL, "area_m2": 120.0, "storeys": 2, "land_value": 50.0},
		],
		"road_m": 0.0,
		"utility_nodes": 0,
	}
	var budget := MunicipalBudget.compute(snapshot)
	var by_id := _lines_by_id(budget["revenue_lines"])
	check_eq(int(budget["counts"]["commercial_workers"]), 4, "four commercial workers")
	check_eq(int(by_id[&"sales_tax"]["cents"]), 16, "4 workers x 4 cents per hour")
	check_eq(int(budget["counts"]["buildings"]), 2, "both buildings counted")


func test_maintenance_uses_road_metres_and_utility_nodes() -> void:
	var budget := MunicipalBudget.compute({
		"parcels": 3,
		"buildings": [],
		"road_m": 250.0,
		"utility_nodes": 12,
	})
	var by_id := _lines_by_id(budget["expense_lines"])
	check_eq(int(by_id[&"road_maintenance"]["cents"]), 500, "250 m x 2 cents")
	check_eq(int(by_id[&"utility_maintenance"]["cents"]), 60, "12 nodes x 5 cents")
	check_eq(int(budget["expense_cents"]), 560, "expense total")
	check_eq(int(budget["net_cents"]), -560, "no income, so the hour is a loss")


# --- the balance pass -------------------------------------------------------

func test_reference_block_is_profitable_but_not_trivial() -> void:
	var budget := MunicipalBudget.compute(EconomyService.reference_snapshot())
	var by_id := _lines_by_id(budget["revenue_lines"])
	var expenses := _lines_by_id(budget["expense_lines"])
	check_eq(int(budget["revenue_cents"]), REF_REVENUE_HOURLY, "reference revenue per hour")
	check_eq(int(budget["expense_cents"]), REF_EXPENSE_HOURLY, "reference upkeep per hour")
	check_eq(int(budget["net_cents"]), REF_NET_HOURLY, "reference net per hour")
	check_eq(int(by_id[&"property_tax_residential"]["cents"]), 1_333, "residential tax line")
	check_eq(int(by_id[&"property_tax_commercial"]["cents"]), 1_389, "commercial tax line")
	check_eq(int(by_id[&"sales_tax"]["cents"]), 1_600, "400 commercial workers x 4 cents")
	check_eq(int(expenses[&"road_maintenance"]["cents"]), 2_000, "1 km x 2 cents")
	check_eq(int(expenses[&"utility_maintenance"]["cents"]), 900, "180 nodes x 5 cents")
	check_eq(int(budget["counts"]["commercial_workers"]), 400, "worker count")

	# Profitable, but the operating margin is a third of revenue: a district that
	# overspends on road or utility upkeep goes negative at the same tax rates.
	check_true(REF_NET_HOURLY > 0, "the reference block earns money")
	check_true(REF_NET_HOURLY * 5 > REF_REVENUE_HOURLY, "margin above 20 % of revenue")
	check_true(REF_NET_HOURLY * 2 < REF_REVENUE_HOURLY, "margin below 50 % of revenue")
	check_eq(REF_NET_HOURLY * 720, 1_023_840, "monthly net: §10,238.40 on §250,000")


# --- the live service -------------------------------------------------------

func test_monthly_rollup_equals_the_sum_of_hourly_transactions() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service(EconomyService.reference_snapshot())
	var start := EconomyManager.get_balance_cents()
	for i in 720:
		_accrue(service, i + 1)

	var report := service.get_last_report()
	check_eq(String(report.get("label", "")), "January · Year 1", "the closed month is January")
	check_eq(int(report.get("hours", 0)), 720, "720 hourly accruals in the month")
	check_eq(EconomyManager.get_balance_cents() - start, int(report["net_cents"]), "net equals real balance movement")
	check_eq(int(report["revenue_cents"]), 4_761_840, "revenue includes the one-time grants")
	check_eq(int(report["expense_cents"]), 2_088_000, "720 x 2,900 cents")
	check_eq(int(report["net_cents"]), 2_673_840, "revenue minus expenses")

	var revenue := _lines_by_id(report["revenue_lines"])
	var expense := _lines_by_id(report["expense_lines"])
	check_eq(int(revenue[&"property_tax_residential"]["cents"]), 959_760, "residential tax over the month")
	check_eq(int(revenue[&"property_tax_commercial"]["cents"]), 1_000_080, "commercial tax over the month")
	check_eq(int(revenue[&"sales_tax"]["cents"]), 1_152_000, "sales tax over the month")
	check_eq(int(revenue[&"milestone_grants"]["cents"]), REF_GRANTS_TOTAL, "all six milestones paid once")
	check_eq(int(expense[&"road_maintenance"]["cents"]), 1_440_000, "road upkeep over the month")
	check_eq(int(expense[&"utility_maintenance"]["cents"]), 648_000, "utility upkeep over the month")
	check_eq(int(report["opening_balance_cents"]), start, "opening balance recorded")
	check_eq(int(report["closing_balance_cents"]), start + int(report["net_cents"]), "closing balance recorded")
	check_eq(service.get_history().size(), 1, "one month in history")
	service.free()


func test_the_real_clock_at_3x_drives_the_accrual() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 100.0, "utility_nodes": 0
	})
	GameClock.reset(1)
	GameClock.set_speed(3)
	GameClock.advance(10.0) ## 200 real-time steps x 3 = 3 game hours
	var report := service.get_current_report()
	check_eq(int(report.get("hours", 0)), 3, "three hour_changed emissions drove three accruals")
	check_eq(int(report.get("expense_cents", 0)), 3 * 200, "3 hours x 100 m x 2 cents")
	check_eq(EconomyManager.get_balance_cents(), 10_000_000 - 600, "the clock path moves the real balance")
	GameClock.reset(1)
	service.free()


func test_a_negative_day_on_the_real_clock_counts_one_deficit_day() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	EconomyManager.set_balance_cents(-1_000)
	GameClock.reset(1)
	GameClock.set_speed(1)
	GameClock.advance(240.0) ## 240 s at 1x = 24 game hours, one day boundary
	check_eq(service.get_deficit_days(), 1, "the clock's day boundary closed one deficit day")
	check_false(service.is_insolvent(), "one day is not thirty")
	GameClock.reset(1)
	service.free()


func test_budget_save_round_trip() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service(EconomyService.reference_snapshot())
	_accrue(service, 1)
	EconomyManager.set_balance_cents(-1_000, "test deficit")
	for day in EconomyConfig.INSOLVENCY_DAYS:
		service.close_day()
	check_true(service.take_loan(0), "a loan is on the book")
	EconomyManager.set_balance_cents(-1_000, "test deficit")
	service.close_day()
	var state := service.save_state()
	var revenue_before := int(service.get_current_report()["revenue_cents"])
	check_eq(service.get_save_version(), 1, "budget save version")
	check_eq(service.get_deficit_days(), 1, "one deficit day saved")

	service.reset_state()
	EconomyManager.set_balance_cents(10_000_000)
	check_eq(int(service.get_current_report()["revenue_cents"]), 0, "the reset cleared the ledger")
	check_eq(service.get_active_loans().size(), 0, "and the loan book")

	check_eq(service.load_state(state), OK, "the budget section loads")
	check_eq(int(service.get_current_report()["revenue_cents"]), revenue_before, "ledger restored")
	check_eq(service.get_deficit_days(), 1, "deficit days restored")
	check_eq(service.get_active_loans().size(), 1, "loan restored")
	check_eq(int(service.get_active_loans()[0]["remaining_cents"]), 5_500_000, "loan balance restored")
	check_true(service.has_milestone(&"parcels_10"), "milestone flag restored")
	check_eq(service.load_state({}), OK, "an empty section is tolerated")
	service.free()


func test_report_lines_sum_to_the_net() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service(EconomyService.reference_snapshot())
	for i in 5:
		_accrue(service, i + 1)
	var report := service.get_current_report()
	var revenue_sum := 0
	for line in report["revenue_lines"]:
		var cents := int((line as Dictionary)["cents"])
		check_true(cents > 0, "no zero-sent revenue line")
		revenue_sum += cents
	var expense_sum := 0
	for line in report["expense_lines"]:
		var cents := int((line as Dictionary)["cents"])
		check_true(cents > 0, "no zero-sent expense line")
		expense_sum += cents
	check_eq(revenue_sum, int(report["revenue_cents"]), "revenue lines sum to the revenue total")
	check_eq(expense_sum, int(report["expense_cents"]), "expense lines sum to the expense total")
	check_eq(revenue_sum - expense_sum, int(report["net_cents"]), "lines sum to the net")
	var descending := true
	for i in range(1, (report["revenue_lines"] as Array).size()):
		var previous := int((report["revenue_lines"] as Array)[i - 1]["cents"])
		var current := int((report["revenue_lines"] as Array)[i]["cents"])
		if previous < current:
			descending = false
	check_true(descending, "report lines are sorted largest first")
	check_true(bool(report["partial"]), "an in-progress month is marked partial")
	check_eq(String(report["title"]), MonthlyReportCard.TITLE, "report title matches the card")
	service.free()


func test_insolvency_triggers_at_exactly_30_days() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service()
	EconomyManager.set_balance_cents(-1_000, "test deficit")
	var triggered_on := 0
	for day in 29:
		if service.close_day():
			triggered_on = day + 1
	check_eq(triggered_on, 0, "29 deficit days are not insolvency")
	check_false(service.is_insolvent(), "still solvent after 29 days")
	check_eq(service.get_deficit_days(), 29, "29 consecutive deficit days")
	check_true(service.close_day(), "the 30th deficit day triggers the soft fail")
	check_true(service.is_insolvent(), "insolvent flag set")
	check_eq(service.get_deficit_days(), 30, "30 consecutive deficit days")
	check_almost(service.get_service_level(), 0.6, 0.0001, "services degrade, they do not stop")
	check_false(service.close_day(), "the state does not re-trigger every day")

	check_true(service.take_loan(0), "the offered loan is taken")
	check_eq(EconomyManager.get_balance_cents(), 4_999_000, "principal lifts the treasury")
	check_false(service.is_insolvent(), "a loan clears the soft fail")
	check_almost(service.get_service_level(), 1.0, 0.0001, "services restored")
	service.free()


func test_positive_balance_resets_the_deficit_counter() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service()
	EconomyManager.set_balance_cents(-500, "test deficit")
	for day in 10:
		service.close_day()
	check_eq(service.get_deficit_days(), 10, "ten deficit days counted")
	EconomyManager.credit(1_000, "test recovery")
	service.close_day()
	check_eq(service.get_deficit_days(), 0, "a positive day resets the run")
	check_false(service.is_insolvent(), "never entered the soft fail")
	service.free()


func test_loans_are_offered_only_while_insolvent() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	check_false(service.take_loan(0), "a solvent treasury is not offered a loan")
	check_eq(EconomyManager.get_balance_cents(), 10_000_000, "a refused loan moves nothing")
	check_eq(service.get_active_loans().size(), 0, "and stays off the book")
	EconomyManager.set_balance_cents(-1_000, "test deficit")
	for day in EconomyConfig.INSOLVENCY_DAYS:
		service.close_day()
	check_true(service.is_insolvent(), "thirty deficit days reached the soft fail")
	check_false(service.take_loan(99), "an invalid offer is still refused")
	check_true(service.take_loan(0), "first offer accepted while insolvent")
	check_eq(EconomyManager.get_balance_cents(), 4_999_000, "principal credited in full")
	service.free()


func test_loans_repay_and_are_reported() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	EconomyManager.set_balance_cents(-1_000, "test deficit")
	for day in EconomyConfig.INSOLVENCY_DAYS:
		service.close_day()
	check_true(service.take_loan(0), "first offer accepted while insolvent")
	check_eq(EconomyManager.get_balance_cents(), 4_999_000, "principal lifts the treasury")
	_accrue(service, 1)
	var by_id := _lines_by_id(service.get_current_report()["expense_lines"])
	check_eq(int(by_id[&"loan_repayment"]["cents"]), 1_910, "§55,000 over 2,880 h = 1,910 cents/h")
	check_eq(EconomyManager.get_balance_cents(), 4_997_090, "one hour of the loan repaid")
	check_eq(service.get_active_loans().size(), 1, "one active loan")
	service.free()


func test_milestones_grant_once() -> void:
	EconomyManager.reset(10_000_000)
	var service := _make_service({
		"parcels": 10, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	_accrue(service, 1)
	check_true(service.has_milestone(&"parcels_10"), "10-lot milestone recorded")
	check_eq(int(service.get_current_report()["revenue_cents"]), 50_000, "grant paid in the hour it was reached")
	_accrue(service, 2)
	check_eq(int(service.get_current_report()["revenue_cents"]), 50_000, "the grant is never paid twice")
	service.free()


func test_a_paid_tariff_is_booked_and_the_net_matches_the_treasury() -> void:
	EconomyManager.reset(1_000_000)
	var utilities := FakeUtilities.new()
	utilities.tariff = 250
	utilities.pays = true
	ServiceLocator.register(&"utilities", utilities)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	var start := EconomyManager.get_balance_cents()
	check_true(utilities.bill(), "the utility lane pays its tie-in")
	_accrue(service, 1)
	var report := service.get_current_report()
	var by_id := _lines_by_id(report["expense_lines"])
	check_eq(int(by_id[&"import_tariffs"]["cents"]), 250, "the tariff is an expense line")
	check_eq(int(report["net_cents"]), -250, "the tariff is in the net")
	check_eq(int(report["opening_balance_cents"]), start, "the opening balance is before the charge")
	check_eq(
		EconomyManager.get_balance_cents() - start,
		int(report["net_cents"]),
		"report net equals the treasury movement"
	)
	service.free()
	ServiceLocator.unregister(&"utilities", utilities)


func test_an_unpaid_tariff_is_not_booked() -> void:
	EconomyManager.reset(100)
	var utilities := FakeUtilities.new()
	utilities.tariff = 250
	utilities.pays = false
	ServiceLocator.register(&"utilities", utilities)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	var start := EconomyManager.get_balance_cents()
	check_false(utilities.bill(), "the utility lane cannot cover the quoted bill")
	_accrue(service, 1)
	var report := service.get_current_report()
	check_false(
		_lines_by_id(report["expense_lines"]).has(&"import_tariffs"),
		"a refused bill is not an expense line"
	)
	check_eq(int(report["net_cents"]), 0, "nothing moved and nothing was booked")
	check_eq(
		EconomyManager.get_balance_cents() - start,
		int(report["net_cents"]),
		"report net equals the treasury movement"
	)
	service.free()
	ServiceLocator.unregister(&"utilities", utilities)


func test_a_tariff_across_the_month_close_keeps_the_opening_balance() -> void:
	EconomyManager.reset(10_000_000)
	var utilities := FakeUtilities.new()
	utilities.tariff = 250
	utilities.pays = true
	ServiceLocator.register(&"utilities", utilities)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	for i in 720:
		utilities.bill()
		_accrue(service, i + 1)
	var january := service.get_last_report()
	check_eq(int(january["net_cents"]), -250 * 720, "January books every paid hour")
	check_eq(
		int(january["closing_balance_cents"]) - int(january["opening_balance_cents"]),
		int(january["net_cents"]),
		"January closes on its own movement"
	)
	var february_opening := EconomyManager.get_balance_cents()
	check_true(utilities.bill(), "February's first bill is paid")
	_accrue(service, 721)
	var february := service.get_current_report()
	check_eq(int(february["opening_balance_cents"]), february_opening, "the new month opens where January closed")
	check_eq(int(february["net_cents"]), -250, "the first hour's tariff is booked")
	check_eq(
		int(february["closing_balance_cents"]) - int(february["opening_balance_cents"]),
		int(february["net_cents"]),
		"opening + net = closing across the month boundary"
	)
	service.free()
	ServiceLocator.unregister(&"utilities", utilities)


func test_live_road_and_utility_reads_feed_the_upkeep() -> void:
	EconomyManager.reset(1_000_000)
	var roads := FakeRoadNetwork.new()
	roads.length_m = 250.0
	RoadService.set_network(roads)
	var utilities := FakeUtilities.new()
	utilities.nodes_per_service = 4
	ServiceLocator.register(&"utilities", utilities)
	var service := _make_service()
	var snapshot := service.build_snapshot()
	check_almost(float(snapshot.get("road_m", 0.0)), 250.0, 0.001, "250 m of road read from the network")
	check_eq(int(snapshot.get("utility_nodes", 0)), 12, "4 nodes on each of the three services")
	_accrue(service, 1)
	var expenses := _lines_by_id(service.get_current_report()["expense_lines"])
	check_eq(int(expenses[&"road_maintenance"]["cents"]), 500, "250 m x 2 cents")
	check_eq(int(expenses[&"utility_maintenance"]["cents"]), 60, "12 nodes x 5 cents")
	check_eq(EconomyManager.get_balance_cents(), 1_000_000 - 560, "the upkeep reached the treasury")
	service.free()
	RoadService.set_network(null)
	roads.free()
	ServiceLocator.unregister(&"utilities", utilities)


func test_world_read_uses_parcels_buildings_and_metrics() -> void:
	EconomyManager.reset(1_000_000)
	var parcels := FakeParcels.new()
	parcels.count = 2
	parcels.parcel_zone = ZoneParcel.Zone.COMMERCIAL
	var buildings := FakeBuildings.new()
	var building := FakeBuilding.new()
	var blueprint := FakeBlueprint.new()
	blueprint.use_tag = &"commercial"
	building.blueprint = blueprint
	buildings.items = [building]
	ServiceLocator.register(&"parcels", parcels)
	ServiceLocator.register(&"buildings", buildings)
	var service := _make_service()
	var snapshot := service.build_snapshot()
	check_eq(int(snapshot.get("parcels", 0)), 2, "parcel count from the registry")
	check_eq((snapshot.get("buildings", []) as Array).size(), 1, "one building read")
	var row: Dictionary = (snapshot.get("buildings", []) as Array)[0]
	check_eq(int(row.get("zone", -1)), int(ZoneParcel.Zone.COMMERCIAL), "zone from the lot under it")
	check_almost(float(row.get("area_m2", 0.0)), 100.0, 0.001, "area from the world footprint")
	check_eq(int(row.get("storeys", 0)), 2, "storeys from the blueprint")
	check_almost(float(row.get("land_value", -1.0)), 50.0, 0.001, "neutral land value with no metrics service")
	service.free()
	ServiceLocator.unregister(&"parcels", parcels)
	ServiceLocator.unregister(&"buildings", buildings)


func test_root_scene_registers_and_releases_the_service() -> void:
	EconomyManager.reset(1_000_000)
	var packed := load("res://systems/economy/EconomyRoot.tscn") as PackedScene
	check_true(packed != null, "EconomyRoot.tscn loads")
	if packed == null:
		return
	var root := packed.instantiate()
	check_true(root != null, "EconomyRoot.tscn instantiates")
	if root == null:
		return
	get_tree_root().add_child(root)
	var service := ServiceLocator.get_service(&"economy")
	check_true(service is EconomyService, "ServiceLocator &\"economy\" holds the service")
	check_eq(service, root.get_node_or_null("%EconomyService"), "the scene owns that service")
	root.free()
	check_eq(ServiceLocator.get_service(&"economy"), null, "the service unregisters with its root")


# --- the report card --------------------------------------------------------

func test_report_card_renders_the_report_in_shape() -> void:
	EconomyManager.reset(1_000_000)
	var service := _make_service()
	var packed := load("res://ui/economy/MonthlyReportCard.tscn") as PackedScene
	check_true(packed != null, "the report card scene loads")
	if packed == null:
		return
	var card := packed.instantiate() as MonthlyReportCard
	check_true(card != null, "the card instantiates with its script")
	if card == null:
		return
	get_tree_root().add_child(card)
	var report := {
		"title": MonthlyReportCard.TITLE,
		"month": 1,
		"year": 1,
		"label": "January · Year 1",
		"revenue_lines": [
			{"id": &"sales_tax", "label": "Sales tax (400 workers)", "cents": 100_000},
			{"id": &"property_tax_residential", "label": "Property tax · Residential", "cents": 50_000},
		],
		"expense_lines": [
			{"id": &"road_maintenance", "label": "Road maintenance (1,000 m)", "cents": 60_000},
			{"id": &"utility_maintenance", "label": "Utility maintenance (180 nodes)", "cents": 10_000},
		],
		"revenue_cents": 150_000,
		"expense_cents": 70_000,
		"net_cents": 80_000,
		"opening_balance_cents": 1_000_000,
		"closing_balance_cents": 1_080_000,
		"deficit_days": 0,
		"insolvent": false,
		"partial": false,
		"hours": 720,
		"service_level": 1.0,
	}
	card.show_report(report)
	check_true(card.is_showing(), "the card opens")
	check_eq(card.get_title_text(), "Monthly Financial Report", "the mock title, verbatim")
	check_eq(card.get_revenue_row_count(), 2, "two revenue rows")
	check_eq(card.get_expense_row_count(), 2, "two expense rows")
	check_eq(card.get_net_text(), EconomyManager.format_cents(80_000), "net is the report's net")
	check_true(card.get_treasury_text().contains("→"), "treasury shows opening → closing")
	check_eq(card.get_loan_button_count(), 0, "no loan buttons while solvent")
	card.layout_centred(Vector2(1600, 900))
	check_almost(card.position.x, (1600.0 - card.size.x) * 0.5, 1.0, "layout_centred centres the card")
	card.show_report(_insolvent_report())
	check_true(card.get_loan_button_count() > 0, "an insolvent report offers loans")
	card.free()
	service.free()


func test_thirty_deficit_days_open_the_card_with_the_loan_offers() -> void:
	EconomyManager.reset(1_000_000)
	var service := _make_service({
		"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0
	})
	var packed := load("res://ui/economy/MonthlyReportCard.tscn") as PackedScene
	var card := packed.instantiate() as MonthlyReportCard
	get_tree_root().add_child(card)
	check_false(card.is_showing(), "the card starts closed")
	EconomyManager.set_balance_cents(-1_000, "test deficit")
	for day in 29:
		service.close_day()
	check_false(card.is_showing(), "29 deficit days do not open the card")
	check_true(service.close_day(), "the 30th deficit day starts the soft fail")
	check_true(card.is_showing(), "insolvency opens the card with no HUD action")
	check_eq(card.get_loan_button_count(), EconomyConfig.LOANS.size(), "one button per loan offer")
	check_true(bool(card.get_report().get("insolvent", false)), "the card shows the insolvent report")
	var viewport := card.get_viewport_rect().size
	check_almost(
		card.position.x, floor((viewport.x - card.size.x) * 0.5), 1.0, "the opened card is centred"
	)
	# The loan path rereads the service; move the card off centre first so the
	# refresh must really re-centre it (review 5.9).
	card.position = Vector2(4.0, 4.0)
	card._refresh_from_service()
	var area := card.get_viewport_rect().size
	check_almost(
		card.position.x, floor((area.x - card.size.x) * 0.5), 1.0, "a loan refresh keeps the card centred"
	)
	check_almost(
		card.position.y, floor((area.y - card.size.y) * 0.5), 1.0, "on both axes"
	)
	card.free()
	service.free()


func test_card_opens_on_the_budget_action() -> void:
	EconomyManager.reset(1_000_000)
	var service := _make_service(EconomyService.reference_snapshot())
	_accrue(service, 1)
	var packed := load("res://ui/economy/MonthlyReportCard.tscn") as PackedScene
	var card := packed.instantiate() as MonthlyReportCard
	get_tree_root().add_child(card)
	EventBus.action_requested.emit(MonthlyReportCard.OPEN_ACTION, null)
	check_true(card.is_showing(), "the report action opens the card")
	# Property (2 zones) + sales tax + the milestone grant line = four.
	check_eq(card.get_revenue_row_count(), 4, "one paid hour shows its revenue lines")
	card.free()
	service.free()


# --- helpers ----------------------------------------------------------------

func _make_service(snapshot: Dictionary = {}) -> EconomyService:
	var service := EconomyService.new()
	get_tree_root().add_child(service)
	if not snapshot.is_empty():
		service.set_reference_snapshot(snapshot)
	service.reset_state()
	return service


func _accrue(service: EconomyService, total_hours: int) -> void:
	var stamp := _stamp(total_hours)
	service.accrue_hour(
		int(stamp["hour"]), int(stamp["day"]), int(stamp["month"]), int(stamp["year"])
	)


## A 30-day month, 12 months, 24 hours: the GameClock calendar in pure numbers.
func _stamp(total_hours: int) -> Dictionary:
	return {
		"hour": total_hours % 24,
		"day": 1 + (total_hours % 720) / 24,
		"month": 1 + (total_hours / 720) % 12,
		"year": 1 + total_hours / 8640,
	}


func _one_building_snapshot(zone: int, area: float, storeys: int, land_value: float) -> Dictionary:
	return {
		"parcels": 1,
		"buildings": [{
			"zone": zone, "area_m2": area, "storeys": storeys, "land_value": land_value
		}],
		"road_m": 0.0,
		"utility_nodes": 0,
	}


func _lines_by_id(lines: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (lines is Array):
		return out
	for raw in lines:
		if raw is Dictionary:
			var row: Dictionary = raw
			out[StringName(str(row.get("id", "")))] = row
	return out


func _insolvent_report() -> Dictionary:
	return {
		"title": MonthlyReportCard.TITLE,
		"month": 2,
		"year": 1,
		"label": "February · Year 1",
		"revenue_lines": [],
		"expense_lines": [],
		"revenue_cents": 0,
		"expense_cents": 0,
		"net_cents": 0,
		"opening_balance_cents": -10_000,
		"closing_balance_cents": -20_000,
		"deficit_days": 30,
		"insolvent": true,
		"partial": true,
		"hours": 12,
		"service_level": 0.6,
	}
