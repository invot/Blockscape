class_name EconomyService
extends Node
## The municipal budget loop: hourly accrual, monthly rollup, insolvency, loans.
##
## Registers as ServiceLocator &"economy" and as the SaveService provider of the
## same id; both are released in _exit_tree(). Reads the world through the service
## locator only (parcels, buildings, metrics, utilities) and tolerates every one of
## them being absent: an empty district simply earns nothing.
##
## Hourly accrual (one EconomyManager transaction, reason "Municipal budget"):
##   property tax   per building, by the zone of the lot it stands on and by the
##                  land value sampled at its origin
##   sales tax      per commercial worker (floor area / WORKER_AREA_M2)
##   grants         one-time milestone grants when a count first reaches a threshold
##   maintenance    per metre of road and per utility node
##   tariffs        booked from the utility lane's own hourly transaction, so the
##                  report shows exactly what the treasury paid; a bill that lane
##                  refuses to pay is not reported and not charged again
##   loan repayment per active emergency loan
##
## Monthly rollup: the first accrual of a new month closes the previous one into a
## report object and emits report_ready. The report's revenue lines, expense lines
## and net match what the "Monthly Financial Report" card renders.
##
## Insolvency: `close_day()` runs at each day boundary. A negative balance for
## EconomyConfig.INSOLVENCY_DAYS consecutive days sets the soft fail: service_level
## drops to 0.6, a toast fires once, and the report card opens itself with the loan
## offers (no HUD wiring needed). Nothing crashes and nothing silently ends the
## game. Balance back at or above zero, or a loan, clears it. Nothing consumes
## service_level yet; CR-043 assigns that consumer.
##
## Tests drive accrue_hour()/close_day() with explicit timestamps. set_reference_
## snapshot() replaces the live world read with a fixed block, which is how the
## balance pass measures 60 parcels / 200 buildings / 1 km of road with no scene.

signal report_ready(report: Dictionary)
signal insolvency_started(report: Dictionary)
signal insolvency_cleared()

const SERVICE_KEY := &"economy"
## Not "economy": that id is the core EconomyManager's save section (SaveService.
## CORE_PROVIDER_PATHS), and a lane provider under it would replace the treasury's.
const SAVE_KEY := &"budget"
const SAVE_VERSION := 1
const CASHFLOW_SOURCE := &"economy"
const REASON := "Municipal budget"
const REPORT_TITLE := "Monthly Financial Report"
const LOAN_ACTION_PREFIX := "economy_loan_"
const MAX_HISTORY := 24
## UtilityService.IMPORT_REASON's value when the service cannot be asked; CR-049
## asks the contract to freeze the reason of the hourly import transaction.
const TARIFF_REASON_FALLBACK := "Utility imports"

var _month_revenue: Dictionary = {} ## StringName -> {id, label, cents}
var _month_expense: Dictionary = {}
var _month_key := 0
var _month := 1
var _year := 1
var _opening_balance_cents := 0
var _hours_this_month := 0
var _last_day_index := -1
var _deficit_days := 0
var _insolvent := false
var _milestones_done: Dictionary = {} ## StringName -> true
var _loans: Array[Dictionary] = []
var _history: Array[Dictionary] = []
var _last_report: Dictionary = {}
## Tariff cents booked since the month's ledger opened, before its first accrual.
var _tariff_since_open_cents := 0
## Non-empty replaces the live world read (reference block, scenario, tests).
var _snapshot_override: Dictionary = {}


func _ready() -> void:
	ServiceLocator.register(SERVICE_KEY, self)
	SaveService.register_provider(SAVE_KEY, self)
	_month_key = int(GameClock.get_year()) * 12 + int(GameClock.get_month())
	_month = int(GameClock.get_month())
	_year = int(GameClock.get_year())
	_opening_balance_cents = EconomyManager.get_balance_cents()
	_last_day_index = _day_index(_month, int(GameClock.get_day()), _year)
	if not EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.connect(_on_hour_changed)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	if not EventBus.transaction_posted.is_connected(_on_transaction_posted):
		EventBus.transaction_posted.connect(_on_transaction_posted)


func _exit_tree() -> void:
	ServiceLocator.unregister(SERVICE_KEY, self)
	SaveService.unregister_provider(SAVE_KEY, self)
	# The published figure must not outlive the producer that owned it.
	EconomyManager.set_hourly_cashflow_source(CASHFLOW_SOURCE, 0)
	if EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.disconnect(_on_hour_changed)
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if EventBus.transaction_posted.is_connected(_on_transaction_posted):
		EventBus.transaction_posted.disconnect(_on_transaction_posted)


# --- hourly accrual ---------------------------------------------------------

func _on_hour_changed(hour: int, day: int, month: int, year: int) -> void:
	accrue_hour(hour, day, month, year)


## One hour of municipal accrual. The timestamps are explicit so a test (or a
## scenario fast-forward) never has to run the clock.
func accrue_hour(hour: int, day: int, month: int, year: int) -> void:
	var month_key := year * 12 + month
	if _hours_this_month == 0:
		_month_key = month_key
		_month = month
		_year = year
		# A tariff paid before this first accrual is already booked and already out
		# of the balance, so add it back: the month opens with the balance it really
		# started from.
		_opening_balance_cents = EconomyManager.get_balance_cents() + _tariff_since_open_cents
		_tariff_since_open_cents = 0
		_last_day_index = _day_index(month, day, year)

	var budget := _compute_hour_budget()
	EconomyManager.apply_budget_delta(int(budget.get("posted_cents", 0)), REASON)
	_record(budget)
	# The published rate is projected over a month, so a one-time grant stays out of it.
	EconomyManager.set_hourly_cashflow_source(
		CASHFLOW_SOURCE, int(budget.get("posted_cents", 0)) - _grants_in(budget)
	)

	# The hour is billed at its end, so the hour that ends on the 1st at 00:00 is
	# the month's last hour: close the day, then the month, after recording it.
	var day_index := _day_index(month, day, year)
	if day_index != _last_day_index:
		_last_day_index = day_index
		close_day()
	if month_key != _month_key:
		_close_month(month_key, month, year)


func _compute_hour_budget() -> Dictionary:
	var snapshot := build_snapshot()
	var budget := MunicipalBudget.compute(
		snapshot, 0, _take_loan_repayment(), _take_milestones(snapshot)
	)
	# The utility lane charges its own tariff, in its own transaction. The report
	# books that charge when it arrives (_on_transaction_posted); this post never
	# includes it, so the same money cannot be charged twice.
	budget["posted_cents"] = (
		int(budget.get("revenue_cents", 0)) - int(budget.get("expense_cents", 0))
	)
	return budget


static func _without_accessories(rows: Variant) -> Array:
	return (rows as Array).filter(func(row: Variant) -> bool:
		return not (row is Dictionary and bool((row as Dictionary).get("accessory", false)))
	) if rows is Array else []


static func _grants_in(budget: Dictionary) -> int:
	var total := 0
	for line in budget.get("revenue_lines", []):
		if StringName(str((line as Dictionary).get("id", ""))) == MunicipalBudget.GRANTS:
			total += int((line as Dictionary).get("cents", 0))
	return total


func _record(budget: Dictionary) -> void:
	_hours_this_month += 1
	for line in budget.get("revenue_lines", []):
		_accumulate(_month_revenue, line)
	for line in budget.get("expense_lines", []):
		_accumulate(_month_expense, line)


static func _accumulate(target: Dictionary, line: Dictionary) -> void:
	var id := StringName(str(line.get("id", "")))
	if id == &"":
		return
	var row: Dictionary = target.get(id, {})
	row["id"] = id
	row["label"] = String(line.get("label", ""))
	row["cents"] = int(row.get("cents", 0)) + int(line.get("cents", 0))
	target[id] = row


# --- monthly rollup ---------------------------------------------------------

func _close_month(new_key: int, month: int, year: int) -> void:
	var report := _build_report(false)
	_last_report = report
	_history.push_front(report)
	while _history.size() > MAX_HISTORY:
		_history.pop_back()
	_month_revenue.clear()
	_month_expense.clear()
	_hours_this_month = 0
	_month_key = new_key
	_month = month
	_year = year
	_opening_balance_cents = EconomyManager.get_balance_cents()
	_tariff_since_open_cents = 0
	report_ready.emit(report)


func _build_report(partial: bool) -> Dictionary:
	var revenue := _sorted_lines(_month_revenue)
	var expenses := _sorted_lines(_month_expense)
	var revenue_cents := 0
	for line in revenue:
		revenue_cents += int(line["cents"])
	var expense_cents := 0
	for line in expenses:
		expense_cents += int(line["cents"])
	return {
		"title": REPORT_TITLE,
		"month": _month,
		"year": _year,
		"label": EconomyConfig.month_label(_month, _year),
		"revenue_lines": revenue,
		"expense_lines": expenses,
		"revenue_cents": revenue_cents,
		"expense_cents": expense_cents,
		"net_cents": revenue_cents - expense_cents,
		"opening_balance_cents": _opening_balance_cents,
		"closing_balance_cents": EconomyManager.get_balance_cents(),
		"deficit_days": _deficit_days,
		"insolvent": _insolvent,
		"partial": partial,
		"hours": _hours_this_month,
		"service_level": get_service_level(),
	}


## Report lines, largest first. A stable order matters for save/load and for a
## reader scanning the month; equal amounts tie-break on the line id.
static func _sorted_lines(source: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key in source.keys():
		out.append((source[key] as Dictionary).duplicate(true))
	out.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var a_cents := int(a.get("cents", 0))
			var b_cents := int(b.get("cents", 0))
			if a_cents != b_cents:
				return a_cents > b_cents
			return String(a.get("id", "")) < String(b.get("id", ""))
	)
	return out


## The month in progress, in the same shape as a closed report. The card reuses one
## renderer for both; `partial` tells them apart.
func get_current_report() -> Dictionary:
	return _build_report(true)


func get_last_report() -> Dictionary:
	if not _last_report.is_empty():
		return _last_report.duplicate(true)
	return get_current_report()


func get_history() -> Array[Dictionary]:
	return _history.duplicate(true)


# --- insolvency -------------------------------------------------------------

## One game-day boundary. Returns true on the day the soft fail starts.
func close_day() -> bool:
	if EconomyManager.get_balance_cents() < 0:
		_deficit_days += 1
	else:
		_deficit_days = 0
		if _insolvent:
			_clear_insolvency()
	if _insolvent:
		return false
	if _deficit_days < EconomyConfig.INSOLVENCY_DAYS:
		return false
	_insolvent = true
	EventBus.toast.emit(
		2,
		"The treasury has been in deficit for %d days; emergency loans are available."
		% _deficit_days
	)
	insolvency_started.emit(get_current_report())
	return true


func _clear_insolvency() -> void:
	_insolvent = false
	_deficit_days = 0
	EventBus.toast.emit(0, "The treasury is solvent again.")
	insolvency_cleared.emit()


func is_insolvent() -> bool:
	return _insolvent


func get_deficit_days() -> int:
	return _deficit_days


## 1.0 normally, 0.6 while insolvent. Published for a future consumer (CR-043):
## no system multiplies its output by it yet, so no surface claims that it does.
func get_service_level() -> float:
	return EconomyConfig.INSOLVENT_SERVICE_LEVEL if _insolvent else 1.0


# --- loans ------------------------------------------------------------------

func get_loan_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for offer in EconomyConfig.LOANS:
		var principal := int(offer.get("principal_cents", 0))
		var fee_bp := int(offer.get("fee_bp", 0))
		var term_days := int(offer.get("term_days", 1))
		var row := offer.duplicate(true)
		row["repay_total_cents"] = EconomyConfig.loan_repay_total_cents(principal, fee_bp)
		row["repay_per_hour_cents"] = EconomyConfig.loan_repay_per_hour_cents(
			principal, fee_bp, term_days
		)
		out.append(row)
	return out


func get_active_loans() -> Array[Dictionary]:
	return _loans.duplicate(true)


## Credit the principal now, repay it hourly as an expense line. False when the
## index is out of range, the treasury is not insolvent (the soft fail is the only
## state that offers loans), or the loan book is full.
func take_loan(index: int) -> bool:
	if not _insolvent:
		EventBus.toast.emit(1, "Emergency loans are offered only while the treasury is insolvent.")
		return false
	var offers := EconomyConfig.LOANS
	if index < 0 or index >= offers.size():
		return false
	if _loans.size() >= EconomyConfig.MAX_ACTIVE_LOANS:
		EventBus.toast.emit(1, "The loan book is full; repay a loan first.")
		return false
	var offer: Dictionary = offers[index]
	var principal := int(offer.get("principal_cents", 0))
	var fee_bp := int(offer.get("fee_bp", 0))
	var term_days := int(offer.get("term_days", 1))
	_loans.append({
		"id": offer.get("id", &"loan"),
		"label": String(offer.get("label", "Loan")),
		"principal_cents": principal,
		"remaining_cents": EconomyConfig.loan_repay_total_cents(principal, fee_bp),
		"repay_per_hour_cents": EconomyConfig.loan_repay_per_hour_cents(
			principal, fee_bp, term_days
		),
	})
	EconomyManager.credit(principal, "Loan: %s" % String(offer.get("label", "Loan")))
	EventBus.toast.emit(0, "Loan taken: %s" % EconomyManager.format_cents(principal))
	if _insolvent and EconomyManager.get_balance_cents() >= 0:
		_clear_insolvency()
	return true


func _take_loan_repayment() -> int:
	var total := 0
	for i in range(_loans.size() - 1, -1, -1):
		var loan: Dictionary = _loans[i]
		var remaining := int(loan.get("remaining_cents", 0))
		var payment := mini(int(loan.get("repay_per_hour_cents", 0)), remaining)
		if payment <= 0:
			_loans.remove_at(i)
			continue
		loan["remaining_cents"] = remaining - payment
		total += payment
		if int(loan["remaining_cents"]) <= 0:
			_loans.remove_at(i)
	return total


# --- milestones -------------------------------------------------------------

func _take_milestones(snapshot: Dictionary) -> int:
	var granted := 0
	var parcels_count := int(snapshot.get("parcels", 0))
	# A shed is not one more building towards a grant (CR-094).
	var buildings_count := _without_accessories(snapshot.get("buildings", [])).size()
	for row in EconomyConfig.MILESTONES:
		var id := StringName(str(row.get("id", "")))
		if id == &"" or _milestones_done.has(id):
			continue
		var kind := StringName(str(row.get("kind", "")))
		var reached := buildings_count if kind == &"buildings" else parcels_count
		if reached < int(row.get("at", 0)):
			continue
		_milestones_done[id] = true
		granted += int(row.get("cents", 0))
	if granted > 0:
		EventBus.toast.emit(0, "Milestone grant: %s" % EconomyManager.format_cents(granted))
	return granted


func has_milestone(id: StringName) -> bool:
	return _milestones_done.has(id)


# --- world read -------------------------------------------------------------

## Replace the live world with a fixed block. Empty restores the live read.
func set_reference_snapshot(snapshot: Dictionary) -> void:
	_snapshot_override = snapshot.duplicate(true) if not snapshot.is_empty() else {}


## The block the balance pass measures: 60 lots, 200 buildings, 1 km of road.
static func reference_snapshot() -> Dictionary:
	var buildings: Array[Dictionary] = []
	for i in 120:
		buildings.append({"zone": ZoneParcel.Zone.RESIDENTIAL, "area_m2": 120.0, "storeys": 2, "land_value": 50.0})
	for i in 60:
		buildings.append({"zone": ZoneParcel.Zone.COMMERCIAL, "area_m2": 200.0, "storeys": 2, "land_value": 50.0})
	for i in 20:
		buildings.append({"zone": ZoneParcel.Zone.CIVIC, "area_m2": 150.0, "storeys": 1, "land_value": 50.0})
	return {"parcels": 60, "buildings": buildings, "road_m": 1000.0, "utility_nodes": 180}


func build_snapshot() -> Dictionary:
	if not _snapshot_override.is_empty():
		return _snapshot_override.duplicate(true)
	var parcels_service := ServiceLocator.get_service(&"parcels")
	var buildings_service := ServiceLocator.get_service(&"buildings")
	var metrics := ServiceLocator.get_service(&"metrics")
	var parcels_count := 0
	if parcels_service != null and parcels_service.has_method("get_count"):
		parcels_count = int(parcels_service.call("get_count"))
	var buildings: Array[Dictionary] = []
	if buildings_service != null and buildings_service.has_method("get_all"):
		var all: Variant = buildings_service.call("get_all")
		if all is Array:
			for raw in all:
				var row := _building_row(raw, parcels_service, metrics)
				if not row.is_empty():
					buildings.append(row)
	return {
		"parcels": parcels_count,
		"buildings": buildings,
		"road_m": _road_length_m(),
		"utility_nodes": _utility_node_count(),
	}


func _building_row(instance: Variant, parcels_service: Object, metrics: Object) -> Dictionary:
	if instance == null or not (instance is Object) or not is_instance_valid(instance):
		return {}
	var object := instance as Object
	if not object.has_method("get_footprint_world"):
		return {}
	var footprint: Variant = object.call("get_footprint_world")
	if not (footprint is PackedVector2Array) or (footprint as PackedVector2Array).size() < 3:
		return {}
	var area := absf(Geom2D.signed_area(footprint as PackedVector2Array))
	if area <= 0.0:
		return {}
	var transform_value: Variant = object.get("transform")
	var origin := Vector3.ZERO
	if transform_value is Transform3D:
		origin = (transform_value as Transform3D).origin
	var point := Vector2(origin.x, origin.z)
	var blueprint_value: Variant = object.get("blueprint")
	var storeys := 1
	var use_tag := &""
	if blueprint_value is Object and is_instance_valid(blueprint_value as Object):
		var blueprint := blueprint_value as Object
		use_tag = StringName(str(blueprint.get("use_tag")))
		if blueprint.has_method("storeys"):
			storeys = maxi(int(blueprint.call("storeys")), 1)
	var zone := _zone_for(point, parcels_service, use_tag)
	var land_value := 50.0
	if metrics != null and metrics.has_method("sample_land_value"):
		land_value = clampf(float(metrics.call("sample_land_value", point)), 0.0, 100.0)
	var row := {"zone": zone, "area_m2": area, "storeys": storeys, "land_value": land_value}
	if BuildingLotPolicy.is_accessory(object):
		row["accessory"] = true
	return row


func _zone_for(point: Vector2, parcels_service: Object, use_tag: StringName) -> int:
	if parcels_service != null and parcels_service.has_method("parcel_at"):
		var parcel: Variant = parcels_service.call("parcel_at", point)
		if parcel is Object and is_instance_valid(parcel as Object):
			var zone: Variant = (parcel as Object).get("zone")
			if zone is int:
				return clampi(zone, 0, EconomyConfig.PROPERTY_TAX_BP.size() - 1)
	match use_tag:
		&"commercial", &"shop", &"office":
			return ZoneParcel.Zone.COMMERCIAL
		&"civic", &"school", &"clinic":
			return ZoneParcel.Zone.CIVIC
		&"industrial", &"factory":
			return ZoneParcel.Zone.INDUSTRIAL
		&"park":
			return ZoneParcel.Zone.PARK
	return ZoneParcel.Zone.RESIDENTIAL


func _road_length_m() -> float:
	var total := 0.0
	for segment in RoadService.get_segments():
		if segment != null and segment.has_method("get_length"):
			total += float(segment.call("get_length"))
	return total


func _utility_node_count() -> int:
	var utilities := ServiceLocator.get_service(&"utilities")
	if utilities == null or not utilities.has_method("get_nodes"):
		return 0
	var total := 0
	for raw_service in UtilityConfig.SERVICES:
		var nodes: Variant = utilities.call("get_nodes", StringName(str(raw_service)))
		if nodes is Array:
			total += (nodes as Array).size()
	return total


## The utility lane pays its hourly import bill with its own transaction. Booking
## the tariff only when that transaction arrives keeps the report exact: a refused
## bill (that lane cuts its tie-ins instead) is not an expense the treasury paid,
## so report net always equals the balance movement.
func _on_transaction_posted(amount_cents: int, reason: String) -> void:
	if amount_cents >= 0 or reason != _tariff_reason():
		return
	var paid := -amount_cents
	_accumulate(_month_expense, {
		"id": MunicipalBudget.IMPORT_TARIFFS,
		"label": "Import tariffs",
		"cents": paid,
	})
	_tariff_since_open_cents += paid


## The utility lane's bill reason, read from the service it publishes
## (UtilityService.IMPORT_REASON) without importing that script. The literal is the
## last resort; CR-049 asks the contract to freeze the reason.
func _tariff_reason() -> String:
	var utilities := ServiceLocator.get_service(&"utilities")
	if utilities == null:
		return TARIFF_REASON_FALLBACK
	var script: Variant = utilities.get_script()
	if script is Script:
		var constants: Dictionary = (script as Script).get_script_constant_map()
		var reason := String(constants.get("IMPORT_REASON", ""))
		if not reason.is_empty():
			return reason
	return TARIFF_REASON_FALLBACK


# --- bus --------------------------------------------------------------------

func _on_action_requested(action_id: StringName, _target: Object) -> void:
	var text := String(action_id)
	if not text.begins_with(LOAN_ACTION_PREFIX):
		return
	var index_text := text.trim_prefix(LOAN_ACTION_PREFIX)
	if not index_text.is_valid_int():
		return
	take_loan(int(index_text))


# --- state ------------------------------------------------------------------

## Clear every running total and take the current balance as the month's opening.
## Tests and a fresh scenario both need a known starting point.
func reset_state() -> void:
	_month_revenue.clear()
	_month_expense.clear()
	_hours_this_month = 0
	_deficit_days = 0
	_insolvent = false
	_milestones_done.clear()
	_loans.clear()
	_history.clear()
	_last_report = {}
	_tariff_since_open_cents = 0
	_opening_balance_cents = EconomyManager.get_balance_cents()
	_month_key = int(GameClock.get_year()) * 12 + int(GameClock.get_month())
	_month = int(GameClock.get_month())
	_year = int(GameClock.get_year())
	_last_day_index = -1
	EconomyManager.set_hourly_cashflow_source(CASHFLOW_SOURCE, 0)


func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var milestones: Array[String] = []
	for key in _milestones_done.keys():
		milestones.append(String(key))
	var history: Array[Dictionary] = []
	for report in _history:
		history.append((report as Dictionary).duplicate(true))
	return {
		"month_key": _month_key,
		"month": _month,
		"year": _year,
		"opening_balance_cents": _opening_balance_cents,
		"hours_this_month": _hours_this_month,
		"last_day_index": _last_day_index,
		"revenue": _lines_to_rows(_month_revenue),
		"expense": _lines_to_rows(_month_expense),
		"deficit_days": _deficit_days,
		"insolvent": _insolvent,
		"milestones": milestones,
		"loans": _loans.duplicate(true),
		"last_report": _last_report.duplicate(true),
		"history": history,
	}


func load_state(state: Dictionary) -> Error:
	_tariff_since_open_cents = 0
	_month_key = int(state.get("month_key", int(GameClock.get_year()) * 12 + int(GameClock.get_month())))
	_month = clampi(int(state.get("month", 1)), 1, 12)
	_year = maxi(int(state.get("year", 1)), 1)
	_opening_balance_cents = int(state.get("opening_balance_cents", EconomyManager.get_balance_cents()))
	_hours_this_month = maxi(int(state.get("hours_this_month", 0)), 0)
	_last_day_index = int(state.get("last_day_index", -1))
	_deficit_days = maxi(int(state.get("deficit_days", 0)), 0)
	_insolvent = bool(state.get("insolvent", false))
	_month_revenue = _rows_to_lines(state.get("revenue", []))
	_month_expense = _rows_to_lines(state.get("expense", []))
	_milestones_done.clear()
	var milestones: Variant = state.get("milestones", [])
	if milestones is Array:
		for raw in milestones:
			var id := StringName(str(raw))
			if id != &"":
				_milestones_done[id] = true
	_loans.clear()
	var loans: Variant = state.get("loans", [])
	if loans is Array:
		for raw in loans:
			if raw is Dictionary:
				_loans.append((raw as Dictionary).duplicate(true))
	_history.clear()
	var history: Variant = state.get("history", [])
	if history is Array:
		for raw in history:
			if raw is Dictionary:
				_history.append((raw as Dictionary).duplicate(true))
	_last_report = {}
	var last_report: Variant = state.get("last_report", {})
	if last_report is Dictionary:
		_last_report = (last_report as Dictionary).duplicate(true)
	return OK


static func _lines_to_rows(source: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for key in source.keys():
		var line: Dictionary = source[key]
		rows.append({
			"id": String(line.get("id", key)),
			"label": String(line.get("label", "")),
			"cents": int(line.get("cents", 0)),
		})
	return rows


static func _rows_to_lines(rows: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (rows is Array):
		return out
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var id := StringName(str(row.get("id", "")))
		if id == &"":
			continue
		out[id] = {
			"id": id,
			"label": String(row.get("label", "")),
			"cents": int(row.get("cents", 0)),
		}
	return out


static func _day_index(month: int, day: int, year: int) -> int:
	return (maxi(year, 1) - 1) * 360 + (clampi(month, 1, 12) - 1) * 30 + (maxi(day, 1) - 1)
