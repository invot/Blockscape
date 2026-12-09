extends "res://tests/TestCase.gd"
## P6.1 — money sweep: the cashflow-source API, the municipal budget maths to the
## cent, the report/loan/insolvency state machine, and the formatter over a wide
## range of values. Every expected number is derived from EconomyConfig by hand in
## the comment above it; a change to a tuning constant must fail here on purpose.

const REFERENCE_PARCELS := 60
const REFERENCE_BUILDINGS := 200
const REFERENCE_ROAD_M := 1000.0
const REFERENCE_UTILITY_NODES := 180
## Reference block hourly, by hand (EconomyConfig is the authority):
##   res  120 b x 240 m2 x 40,000 x 1.00 = 1,152,000,000 assessed; 100 bp / 86,400,000 h -> 1,333
##   comm  60 b x 400 m2 x 40,000 x 1.00 =   960,000,000 assessed; 125 bp / 86,400,000 h -> 1,389
##   sales 60 b x 400 m2 / 60 m2 per worker = 400 workers x 4 cents -> 1,600
##   road  1,000 m x 2 cents -> -2,000; utilities 180 x 5 -> -900
const REFERENCE_REVENUE := 1333 + 1389 + 1600
const REFERENCE_EXPENSE := 2000 + 900
const REFERENCE_NET := REFERENCE_REVENUE - REFERENCE_EXPENSE
## The reference block also crosses all six one-time milestones on its first hour:
## parcels 10/25/50 = 50,000 + 100,000 + 200,000; buildings 25/100/200 = 100,000 + 400,000 + 800,000.
const REFERENCE_GRANT := 50_000 + 100_000 + 200_000 + 100_000 + 400_000 + 800_000
const LOOP_ROAD_M := 1000.0
const LOOP_UTILITY_NODES := 180
const LOOP_EXPENSE := 2000 + 900
const LOOP_NET := -LOOP_EXPENSE

var _service: EconomyService = null


func run_all() -> Dictionary:
	var result: Dictionary = super()
	_dispose_service()
	EconomyManager.reset()
	GameClock.reset(1)
	return result


func _make_service() -> EconomyService:
	if _service != null and is_instance_valid(_service):
		return _service
	_service = EconomyService.new()
	get_tree_root().add_child(_service)
	_service.reset_state()
	return _service


func _dispose_service() -> void:
	if _service == null or not is_instance_valid(_service):
		_service = null
		return
	var parent := _service.get_parent()
	if parent != null:
		parent.remove_child(_service)
	_service.free()
	_service = null


func _zero_snapshot() -> Dictionary:
	return {"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 0}


func test_cashflow_sources_add_up_and_replace_their_owner() -> void:
	EconomyManager.reset()
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 0, "reset clears the published figure")
	EconomyManager.set_hourly_cashflow(1000)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 1000, "the unattributed term is published")
	EconomyManager.set_hourly_cashflow_source(&"economy", 500)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 1500, "a named source adds to the unattributed term")
	EconomyManager.set_hourly_cashflow_source(&"utilities", -200)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 1300, "a second source adds too")
	EconomyManager.set_hourly_cashflow_source(&"economy", 700)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 1500, "re-publishing replaces that owner's term only")
	check_eq(EconomyManager.get_hourly_cashflow_source(&"economy"), 700, "the source reads back")
	check_eq(EconomyManager.get_hourly_cashflow_source(&"missing"), 0, "an unknown source is zero")
	check_eq(EconomyManager.get_hourly_cashflow_sources().size(), 2, "two named terms are tracked")
	EconomyManager.clear_hourly_cashflow_sources()
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 1000, "clearing sources keeps the unattributed term")
	EconomyManager.add_hourly_cashflow(-250)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 750, "add_hourly_cashflow adjusts the unattributed term")
	EconomyManager.set_hourly_cashflow_source(&"", 99)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 750, "an empty source id is refused, not applied")
	EconomyManager.reset()


func test_deduct_and_credit_guard_their_sign_and_event_count() -> void:
	EconomyManager.reset()
	var transactions: Array = []
	var funds: Array = []
	var record_transaction := func(amount: int, _reason: String) -> void:
		transactions.append(amount)
	var record_funds := func(balance: int, delta: int) -> void:
		funds.append([balance, delta])
	EventBus.transaction_posted.connect(record_transaction)
	EventBus.funds_changed.connect(record_funds)

	check_true(EconomyManager.deduct(1000, "test"), "a legal spend succeeds")
	check_eq(EconomyManager.get_balance_cents(), EconomyManager.STARTING_BALANCE_CENTS - 1000, "the balance drops by the amount")
	check_true(EconomyManager.credit(400, "refund"), "a refund succeeds")
	check_eq(EconomyManager.get_balance_cents(), EconomyManager.STARTING_BALANCE_CENTS - 600, "the balance rises by the refund")
	check_true(EconomyManager.deduct(0, "noop"), "spending zero is a no-op success")
	check_true(EconomyManager.credit(0, "noop"), "refunding zero is a no-op success")
	check_eq(transactions.size(), 2, "only the two real movements post a transaction")
	check_eq(funds.size(), 2, "and only two funds_changed")
	check_eq(transactions[0], -1000, "a spend posts negative")
	check_eq(transactions[1], 400, "a refund posts positive")

	check_false(EconomyManager.deduct(-5, "bad"), "a negative spend is refused")
	check_false(EconomyManager.credit(-5, "bad"), "a negative refund is refused")
	check_false(EconomyManager.can_afford(-1), "a negative price is never affordable")
	check_eq(transactions.size(), 2, "the refused calls posted nothing")
	EventBus.transaction_posted.disconnect(record_transaction)
	EventBus.funds_changed.disconnect(record_funds)

	var short: Array = []
	var record_short := func(required: int, available: int) -> void:
		short.append([required, available])
	EventBus.insufficient_funds.connect(record_short)
	EconomyManager.set_balance_cents(500)
	check_false(EconomyManager.deduct(501, "too much"), "a spend past the balance is refused")
	check_eq(EconomyManager.get_balance_cents(), 500, "and the balance is untouched")
	check_eq(short.size(), 1, "one insufficient_funds")
	if short.size() == 1:
		check_eq(short[0], [501, 500], "the signal carries both figures")
	EventBus.insufficient_funds.disconnect(record_short)
	EconomyManager.reset()


func test_budget_delta_allows_a_deficit_and_respects_infinite_funds() -> void:
	EconomyManager.reset()
	var transactions: Array = []
	var funds: Array = []
	var record_transaction := func(amount: int, _reason: String) -> void:
		transactions.append(amount)
	var record_funds := func(balance: int, delta: int) -> void:
		funds.append([balance, delta])
	EventBus.transaction_posted.connect(record_transaction)
	EventBus.funds_changed.connect(record_funds)

	EconomyManager.apply_budget_delta(0, "zero")
	check_eq(transactions.size(), 0, "a zero budget delta posts nothing")
	EconomyManager.set_balance_cents(100)
	var funds_before := funds.size()
	EconomyManager.apply_budget_delta(-150, "deficit")
	check_eq(EconomyManager.get_balance_cents(), -50, "a budget delta may go below zero (soft fail)")
	check_eq(transactions.size(), 1, "one transaction")
	check_eq(funds.size(), funds_before + 1, "one funds_changed for the delta")
	if funds.size() == funds_before + 1:
		check_eq(funds[funds.size() - 1][1], -150, "the applied delta is reported")

	EconomyManager.set_balance_cents(1000)
	EconomyManager.is_infinite_funds = true
	EconomyManager.apply_budget_delta(-500, "infinite")
	check_eq(EconomyManager.get_balance_cents(), 1000, "infinite funds do not move the balance")
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 0, "and no cashflow is published")
	check_false(EconomyManager.can_afford(-1), "even infinite funds refuse a negative price")
	check_true(EconomyManager.can_afford(999_999_999), "infinite funds afford anything")
	EventBus.transaction_posted.disconnect(record_transaction)
	EventBus.funds_changed.disconnect(record_funds)
	EconomyManager.reset()


func test_format_cents_round_trips_over_a_wide_range() -> void:
	check_eq(EconomyManager.format_cents(0), "§ 0", "zero")
	check_eq(EconomyManager.format_cents(50), "§ 0.50", "cents only")
	check_eq(EconomyManager.format_cents(100), "§ 1", "a whole unit has no decimal part")
	check_eq(EconomyManager.format_cents(-150), "-§ 1.50", "a negative amount leads with the sign")
	check_eq(EconomyManager.format_cents(25_000_000), "§ 250,000", "the starting treasury")
	check_eq(EconomyManager.format_cents(1_316_652_200), "§ 13,166,522", "docs/04 C11's example")
	check_eq(EconomyManager.format_cents(-100), "-§ 1", "negative whole unit")
	check_eq(EconomyManager.format_cents(1_000_000_000), "§ 10,000,000", "ten million")
	# Round-trip: strip the glyph, separators and sign, then rebuild the cents.
	for index in 400:
		var cents := index * 1_000_003 - 200_000_000
		check_eq(
			_parse_formatted(EconomyManager.format_cents(cents)), cents,
			"amount %d round-trips through the formatter" % cents
		)


func _parse_formatted(text: String) -> int:
	var negative := text.begins_with("-")
	var body := text.replace("-", "").replace("§ ", "").replace(",", "")
	var pieces := body.split(".")
	var units := int(pieces[0]) if pieces.size() > 0 else 0
	var fraction := int(pieces[1]) if pieces.size() > 1 else 0
	var value := units * 100 + fraction
	return -value if negative else value


func test_economy_config_arithmetic_to_the_cent() -> void:
	check_eq(EconomyConfig.round_div(5, 2), 3, "half rounds up")
	check_eq(EconomyConfig.round_div(-5, 2), -3, "negative half rounds away from zero")
	check_eq(EconomyConfig.round_div(1, 0), 0, "division by zero is zero, not a crash")
	check_eq(EconomyConfig.assessed_cents(120.0, 2, 50.0), 9_600_000, "120 m2 x 2 storeys at land value 50")
	check_eq(EconomyConfig.assessed_cents(0.0, 2, 50.0), 0, "no area, no assessment")
	check_eq(EconomyConfig.assessed_cents(120.0, 0, 50.0), 4_800_000, "a zero storey count counts as one")
	check_eq(EconomyConfig.assessed_cents(120.0, 2, 0.0), 4_800_000, "land value 0 halves the assessment")
	check_eq(EconomyConfig.assessed_cents(120.0, 2, 100.0), 14_400_000, "land value 100 raises it by half")
	check_eq(EconomyConfig.land_value_multiplier_bp(50.0), 10_000, "neutral land value is 1.0x")
	check_eq(EconomyConfig.property_tax_hourly_cents(9_600_000, 100), 11, "residential hourly slice")
	check_eq(EconomyConfig.property_tax_hourly_cents(0, 100), 0, "no base, no tax")
	check_eq(EconomyConfig.property_tax_hourly_cents(9_600_000, 0), 0, "no rate, no tax")
	check_eq(EconomyConfig.zone_rate_bp(ZoneParcel.Zone.RESIDENTIAL), 100, "residential rate")
	check_eq(EconomyConfig.zone_rate_bp(ZoneParcel.Zone.CIVIC), 0, "civic land is not taxed")
	check_eq(EconomyConfig.zone_rate_bp(99), 0, "an unknown zone pays nothing")
	# Loan maths: 5,000,000 principal + 1,000 bp = 5,500,000 over 120 days = 2,880 hours.
	check_eq(EconomyConfig.loan_repay_total_cents(5_000_000, 1000), 5_500_000, "principal plus fee")
	check_eq(EconomyConfig.loan_repay_per_hour_cents(5_000_000, 1000, 120), 1910, "5,500,000 / 2,880 rounds to 1,910")
	check_eq(EconomyConfig.loan_repay_per_hour_cents(0, 0, 120), 1, "a repayment is at least one cent")
	check_eq(EconomyConfig.loan_repay_total_cents(15_000_000, 800), 16_200_000, "bridge loan total")
	check_eq(EconomyConfig.month_label(1, 1), "January · Year 1", "the month label")
	check_eq(EconomyConfig.month_label(99, 2), "December · Year 2", "an out-of-range month clamps")


func _line_cents(budget: Dictionary, line_id: StringName) -> int:
	for line in budget["revenue_lines"]:
		if StringName(str(line["id"])) == line_id:
			return int(line["cents"])
	for line in budget["expense_lines"]:
		if StringName(str(line["id"])) == line_id:
			return int(line["cents"])
	return 0


func test_municipal_budget_snapshot_matrix() -> void:
	var residential := MunicipalBudget.compute({
		"parcels": 1,
		"buildings": [{"zone": ZoneParcel.Zone.RESIDENTIAL, "area_m2": 100.0, "storeys": 1, "land_value": 0.0}],
	})
	check_eq(_line_cents(residential, &"property_tax_residential"), 2, "100 m2 at land value 0 earns 2 cents an hour")
	check_eq(int(residential["expense_cents"]), 0, "no road or utility, no expense")
	check_eq(int(residential["net_cents"]), 2, "the net is the tax")
	check_eq(int((residential["counts"] as Dictionary)["taxable_assessed_cents"]), 2_000_000, "the assessed base is one half-value house")

	var industrial := MunicipalBudget.compute({
		"parcels": 1,
		"buildings": [{"zone": ZoneParcel.Zone.INDUSTRIAL, "area_m2": 200.0, "storeys": 1, "land_value": 100.0}],
	})
	check_eq(_line_cents(industrial, &"property_tax_industrial"), 8, "industrial pays the lowest rate")
	check_eq(_line_cents(industrial, &"property_tax_residential"), 0, "and no residential tax")

	var commercial := MunicipalBudget.compute({
		"parcels": 1,
		"buildings": [{"zone": ZoneParcel.Zone.COMMERCIAL, "area_m2": 60.0, "storeys": 1, "land_value": 50.0}],
	})
	check_eq(_line_cents(commercial, &"sales_tax"), 4, "60 m2 of commercial floor is one worker")
	check_eq(_line_cents(commercial, &"property_tax_commercial"), 3, "and its property tax")
	check_eq(int(commercial["revenue_cents"]), 7, "the two commercial lines sum")

	var park := MunicipalBudget.compute({
		"parcels": 1,
		"buildings": [{"zone": ZoneParcel.Zone.PARK, "area_m2": 400.0, "storeys": 1, "land_value": 100.0}],
	})
	check_eq(int(park["revenue_cents"]), 0, "park land is never taxed")
	check_eq(int((park["counts"] as Dictionary)["buildings"]), 1, "but it is a building")

	var road := MunicipalBudget.compute({"parcels": 0, "buildings": [], "road_m": 0.4, "utility_nodes": 0})
	check_eq(_line_cents(road, &"road_maintenance"), 1, "0.4 m of road still rounds to one cent")
	var utilities := MunicipalBudget.compute({"parcels": 0, "buildings": [], "road_m": 0.0, "utility_nodes": 3})
	check_eq(_line_cents(utilities, &"utility_maintenance"), 15, "three utility nodes cost 15 cents an hour")
	check_eq(int(utilities["net_cents"]), -15, "an upkeep-only block runs a deficit")
	var zero_road := MunicipalBudget.compute({"parcels": 0, "buildings": [], "road_m": 0.1, "utility_nodes": 0})
	check_eq(_line_cents(zero_road, &"road_maintenance"), 0, "0.1 m of road rounds to nothing and is dropped")
	check_eq((zero_road["expense_lines"] as Array).size(), 0, "so the line is absent, not zero")


func test_municipal_budget_line_ids_are_stable() -> void:
	var budget := MunicipalBudget.compute(EconomyService.reference_snapshot())
	check_eq(_line_cents(budget, &"property_tax_residential") > 0, true, "the residential tax id is stable")
	check_eq(_line_cents(budget, &"property_tax_commercial") > 0, true, "the commercial tax id is stable")
	check_eq(_line_cents(budget, &"sales_tax") > 0, true, "the sales tax id is stable")
	check_eq(_line_cents(budget, &"road_maintenance") > 0, true, "the road maintenance id is stable")
	check_eq(_line_cents(budget, &"utility_maintenance") > 0, true, "the utility maintenance id is stable")
	check_eq(_line_cents(budget, &"milestone_grants"), 0, "no grant is invented when none was passed")
	check_eq(_line_cents(budget, &"loan_repayment"), 0, "and no repayment when there is no loan")


func test_municipal_budget_reference_block_to_the_cent() -> void:
	var budget := MunicipalBudget.compute(EconomyService.reference_snapshot())
	check_eq(int(budget["revenue_cents"]), REFERENCE_REVENUE, "reference revenue")
	check_eq(int(budget["expense_cents"]), REFERENCE_EXPENSE, "reference expense")
	check_eq(int(budget["net_cents"]), REFERENCE_NET, "reference net")
	var revenue_sum := 0
	for line in budget["revenue_lines"]:
		revenue_sum += int(line["cents"])
	check_eq(revenue_sum, REFERENCE_REVENUE, "the revenue lines sum to the revenue total")
	var expense_sum := 0
	for line in budget["expense_lines"]:
		expense_sum += int(line["cents"])
	check_eq(expense_sum, REFERENCE_EXPENSE, "the expense lines sum to the expense total")
	var counts: Dictionary = budget["counts"]
	check_eq(int(counts["parcels"]), REFERENCE_PARCELS, "parcel count")
	check_eq(int(counts["buildings"]), REFERENCE_BUILDINGS, "building count")
	check_eq(int(counts["commercial_workers"]), 400, "400 commercial workers")
	check_almost(float(counts["road_m"]), REFERENCE_ROAD_M, 0.01, "road metres")
	check_eq(int(counts["utility_nodes"]), REFERENCE_UTILITY_NODES, "utility nodes")
	var taxable := 0
	for line in budget["revenue_lines"]:
		if String(line["id"]).begins_with(MunicipalBudget.PROPERTY_PREFIX):
			taxable += int(line["cents"])
	check_eq(taxable, 1333 + 1389, "property tax lines only")

	var empty := MunicipalBudget.compute({})
	check_eq(int(empty["revenue_cents"]), 0, "an empty district earns nothing")
	check_eq(int(empty["expense_cents"]), 0, "and costs nothing")
	check_eq(empty["revenue_lines"].size(), 0, "no zero-value revenue lines")
	check_eq(empty["expense_lines"].size(), 0, "no zero-value expense lines")
	check_eq(int(empty["counts"]["taxable_assessed_cents"]), 0, "no assessed base")

	var with_extras := MunicipalBudget.compute(EconomyService.reference_snapshot(), 700, 1200, 500)
	check_eq(int(with_extras["expense_cents"]), REFERENCE_EXPENSE + 700 + 1200, "tariffs and loan repayment add to expenses")
	check_eq(int(with_extras["revenue_cents"]), REFERENCE_REVENUE + 500, "milestone grants add to revenue")
	check_eq(int(with_extras["net_cents"]), REFERENCE_NET + 500 - 700 - 1200, "net moves by every extra")
	var has_tariff := false
	for line in with_extras["expense_lines"]:
		if StringName(str(line["id"])) == MunicipalBudget.IMPORT_TARIFFS:
			has_tariff = true
	check_true(has_tariff, "the tariff line is reported once")

	var civic_only := MunicipalBudget.compute({
		"parcels": 1,
		"buildings": [{"zone": ZoneParcel.Zone.CIVIC, "area_m2": 200.0, "storeys": 1, "land_value": 50.0}],
		"road_m": 0.0,
		"utility_nodes": 0,
	})
	check_eq(int(civic_only["revenue_cents"]), 0, "civic land pays no property tax")
	check_eq(int(civic_only["counts"]["buildings"]), 1, "but the building still counts")
	var zero_area := MunicipalBudget.compute({
		"parcels": 0,
		"buildings": [{"zone": ZoneParcel.Zone.RESIDENTIAL, "area_m2": 0.0, "storeys": 2, "land_value": 50.0}],
	})
	check_eq(int(zero_area["counts"]["buildings"]), 0, "a zero-area row is not a building")


func test_accrual_moves_the_treasury_by_the_net_and_publishes_it() -> void:
	var service := _make_service()
	EconomyManager.set_balance_cents(25_000_000)
	service.reset_state()
	service.set_reference_snapshot(EconomyService.reference_snapshot())
	var before := EconomyManager.get_balance_cents()
	service.accrue_hour(9, 1, 1, 1)
	# The first hour also pays every milestone the reference block reaches.
	check_eq(EconomyManager.get_balance_cents(), before + REFERENCE_NET + REFERENCE_GRANT, "one hour moves the balance by the net plus the grants")
	check_eq(EconomyManager.get_hourly_cashflow_source(&"economy"), REFERENCE_NET + REFERENCE_GRANT, "the cashflow source publishes the posted amount")
	var report := service.get_current_report()
	check_true(bool(report["partial"]), "the month in progress is a partial report")
	check_eq(int(report["revenue_cents"]), REFERENCE_REVENUE + REFERENCE_GRANT, "the partial report totals the hour's revenue")
	check_eq(int(report["expense_cents"]), REFERENCE_EXPENSE, "and its expense")
	check_eq(int(report["hours"]), 1, "one hour is recorded")
	check_eq(int(report["opening_balance_cents"]), before, "the month opened at the pre-accrual balance")
	check_eq(int(report["closing_balance_cents"]), before + REFERENCE_NET + REFERENCE_GRANT, "and closes at the new balance")
	check_eq(service.get_history().size(), 0, "no month has closed yet")
	var before_second := EconomyManager.get_balance_cents()
	service.accrue_hour(10, 1, 1, 1)
	check_eq(EconomyManager.get_balance_cents(), before_second + REFERENCE_NET, "the next hour pays no grant again")
	check_eq(EconomyManager.get_hourly_cashflow_source(&"economy"), REFERENCE_NET, "so the published figure is the net")
	_dispose_service()


## GameClock emits hour_changed only when the hour changes, so the first hour a
## listener ever sees is hour 1 of 1 January, not hour 0. Month 1 is 30 days of 24
## emitted hours: exactly 720 of them. The loop below drives that same sequence; the
## h-th accrual carries the timestamp GameClock would emit at total hour h.
func test_seven_hundred_and_twenty_emitted_hours_close_month_one_exactly() -> void:
	var service := _make_service()
	EconomyManager.set_balance_cents(25_000_000)
	service.reset_state()
	# Only road and utility upkeep: no revenue and no milestone to muddy the per-hour sum.
	service.set_reference_snapshot({
		"parcels": 0, "buildings": [], "road_m": LOOP_ROAD_M, "utility_nodes": LOOP_UTILITY_NODES,
	})
	var report_events: Array = []
	var record_report := func(report: Dictionary) -> void:
		report_events.append(report)
	service.report_ready.connect(record_report)
	var balance := EconomyManager.get_balance_cents()
	for hour_index in range(1, 721):
		var hour := hour_index % 24
		var day := 1 + (hour_index / 24) % 30
		var month := 1 + (hour_index / 720) % 12
		var year := 1 + hour_index / 8640
		service.accrue_hour(hour, day, month, year)
		balance += LOOP_NET
		check_eq(EconomyManager.get_balance_cents(), balance, "hour %d: balance is opening + net" % hour_index)
		check_eq(EconomyManager.get_hourly_cashflow_source(&"economy"), LOOP_NET, "hour %d: cashflow is the net" % hour_index)
		if hour_index < 720:
			check_eq(report_events.size(), 0, "hour %d is still inside month 1" % hour_index)
	check_eq(report_events.size(), 1, "month 1 closes exactly once, on its 720th emitted hour")
	check_eq(service.get_history().size(), 1, "the report is kept in history")
	if report_events.size() == 1:
		var report: Dictionary = report_events[0]
		# Not a bug: accrue_hour bills an hour at its end, so the hour that ends at
		# month 2's midnight (total hour 720) is month 1's last hour. The 721-hour
		# figure in the P6.1 report came from driving the service one hour early.
		check_eq(int(report["hours"]), 720, "month 1 has exactly 720 hours")
		check_eq(int(report["revenue_cents"]), 0, "an upkeep-only district earns nothing")
		check_eq(int(report["expense_cents"]), LOOP_EXPENSE * 720, "expense is the hour total times 720")
		check_eq(int(report["net_cents"]), LOOP_NET * 720, "net matches to the cent")
		check_false(bool(report["partial"]), "a closed report is not partial")
		check_eq(int(report["month"]), 1, "it is January")
		check_eq(int(report["year"]), 1, "of year 1")
	check_eq(int(service.get_current_report()["hours"]), 0, "month 2 starts empty")
	_dispose_service()


func test_milestone_grants_pay_once() -> void:
	var service := _make_service()
	EconomyManager.reset()
	service.reset_state()
	service.set_reference_snapshot({"parcels": 10, "buildings": [], "road_m": 0.0, "utility_nodes": 0})
	var before := EconomyManager.get_balance_cents()
	service.accrue_hour(9, 1, 1, 1)
	check_true(service.has_milestone(&"parcels_10"), "ten lots reaches the first milestone")
	check_eq(EconomyManager.get_balance_cents(), before + 50_000, "the 50,000-cent grant is paid")
	service.accrue_hour(10, 1, 1, 1)
	check_eq(EconomyManager.get_balance_cents(), before + 50_000, "the second hour pays nothing more")
	check_eq(service.get_current_report()["revenue_lines"].size(), 1, "one revenue line: the grant")
	# Raise the lot count to 25: only the second milestone is new.
	service.set_reference_snapshot({"parcels": 25, "buildings": [], "road_m": 0.0, "utility_nodes": 0})
	var before_second := EconomyManager.get_balance_cents()
	service.accrue_hour(11, 1, 1, 1)
	check_eq(EconomyManager.get_balance_cents(), before_second + 100_000, "the 25-lot grant is paid")
	check_true(service.has_milestone(&"parcels_25"), "and recorded")
	service.accrue_hour(12, 1, 1, 1)
	check_eq(EconomyManager.get_balance_cents(), before_second + 100_000, "and not repeated")
	_dispose_service()


func test_insolvency_is_a_soft_fail_with_loans() -> void:
	var service := _make_service()
	EconomyManager.reset()
	service.reset_state()
	service.set_reference_snapshot(_zero_snapshot())
	EconomyManager.set_balance_cents(-1)
	service.reset_state()
	check_false(service.is_insolvent(), "a single negative day is not insolvency")
	var started: Array = []
	var record := func(_report: Dictionary) -> void:
		started.append(1)
	service.insolvency_started.connect(record)
	for day in EconomyConfig.INSOLVENCY_DAYS - 1:
		service.close_day()
	check_false(service.is_insolvent(), "one day short of the limit is still solvent")
	check_true(service.close_day(), "the limit day starts the soft fail")
	check_true(service.is_insolvent(), "the service is insolvent")
	check_eq(started.size(), 1, "one insolvency_started")
	check_almost(service.get_service_level(), EconomyConfig.INSOLVENT_SERVICE_LEVEL, 0.0001, "services run at 60 %")
	check_eq(service.get_deficit_days(), EconomyConfig.INSOLVENCY_DAYS, "the deficit counter is at the limit")
	check_eq(service.get_loan_options().size(), 3, "three loan offers")
	var options := service.get_loan_options()
	check_eq(int(options[0]["repay_total_cents"]), 5_500_000, "the emergency loan repays 5.5m")
	check_eq(int(options[0]["repay_per_hour_cents"]), 1910, "at 1,910 cents an hour")
	check_false(service.take_loan(99), "an out-of-range offer is refused")

	var balance_before := EconomyManager.get_balance_cents()
	check_true(service.take_loan(0), "the emergency loan is taken")
	check_eq(EconomyManager.get_balance_cents(), balance_before + 5_000_000, "the principal is credited")
	check_false(service.is_insolvent(), "the loan clears the soft fail")
	check_eq(service.get_active_loans().size(), 1, "one active loan")
	var cleared: Array = []
	var record_clear := func() -> void:
		cleared.append(1)
	service.insolvency_cleared.connect(record_clear)
	check_false(service.take_loan(1), "a second loan is refused while solvent")
	check_eq(cleared.size(), 0, "and does not emit a clear")

	# The next hour repays 1,910 cents, the only movement in an empty district.
	var before_hour := EconomyManager.get_balance_cents()
	service.accrue_hour(1, 1, 1, 1)
	check_eq(EconomyManager.get_balance_cents(), before_hour - 1910, "the hourly repayment is charged")
	check_eq(int(service.get_current_report()["expense_lines"].size()), 1, "the repayment is one expense line")
	# Thirty days of deficit clears nothing while the balance stays negative.
	EconomyManager.set_balance_cents(-500)
	service.close_day()
	check_false(service.is_insolvent(), "the counter needs its full run again")
	_dispose_service()
	EconomyManager.reset()


func test_economy_service_state_round_trips_through_the_save_contract() -> void:
	var service := _make_service()
	EconomyManager.reset()
	service.reset_state()
	service.set_reference_snapshot(EconomyService.reference_snapshot())
	service.accrue_hour(9, 1, 1, 1)
	var saved := service.save_state()
	check_eq(int(saved["hours_this_month"]), 1, "one hour in the section")
	check_eq((saved["revenue"] as Array).size(), 4, "four revenue rows (three taxes plus the grants)")
	check_eq((saved["expense"] as Array).size(), 2, "two expense rows")
	check_eq(service.get_save_version(), EconomyService.SAVE_VERSION, "the provider version")

	var fresh := EconomyService.new() ## not in the tree: no signals, no service key
	check_eq(fresh.load_state(saved), OK, "the section loads")
	var reloaded := fresh.save_state()
	check_eq(int(reloaded["month_key"]), int(saved["month_key"]), "month key survives")
	check_eq(int(reloaded["hours_this_month"]), 1, "hour counter survives")
	check_eq((reloaded["revenue"] as Array).size(), 4, "revenue rows survive")
	check_eq(int(fresh.get_current_report()["revenue_cents"]), REFERENCE_REVENUE + REFERENCE_GRANT, "and still total the same cents")
	fresh.free()

	check_eq(service.load_state({}), OK, "an empty section is tolerated")
	check_eq(int(service.save_state()["hours_this_month"]), 0, "an empty section clears the month")
	_dispose_service()
