class_name MunicipalBudget
extends RefCounted
## Pure hourly budget maths: a world snapshot in, revenue and expense lines out.
## No tree, no services, no signals, so the arithmetic is testable to the cent.
##
## Snapshot (built by EconomyService, or injected by a test):
##   {
##     "parcels": int,
##     "buildings": [{"zone": int, "area_m2": float, "storeys": int, "land_value": float}],
##     "road_m": float,
##     "utility_nodes": int,
##   }
##
## Result:
##   {
##     "revenue_lines": [{"id": StringName, "label": String, "cents": int}],
##     "expense_lines": [...same shape...],
##     "revenue_cents": int, "expense_cents": int, "net_cents": int,
##     "counts": {"parcels", "buildings", "commercial_workers", "road_m",
##                "utility_nodes", "taxable_assessed_cents"},
##   }
##
## Lines with a zero amount are dropped: a report lists what happened, and a tax
## with no assessed base did not happen. The line ids are stable for save and UI.

const PROPERTY_PREFIX := "property_tax_"
const SALES_TAX := &"sales_tax"
const GRANTS := &"milestone_grants"
const ROAD_MAINTENANCE := &"road_maintenance"
const UTILITY_MAINTENANCE := &"utility_maintenance"
const IMPORT_TARIFFS := &"import_tariffs"
const LOAN_REPAYMENT := &"loan_repayment"


## `tariffs_cents` is the utility lane's bill for this hour. It is reported here but
## charged there, so EconomyService adds it back to the municipal post (see there).
static func compute(
	snapshot: Dictionary,
	tariffs_cents: int = 0,
	loan_repayment_cents: int = 0,
	grants_cents: int = 0
) -> Dictionary:
	var assessed_by_zone: Dictionary = {}
	var commercial_floor_m2 := 0.0
	var building_count := 0
	var buildings: Variant = snapshot.get("buildings", [])
	if buildings is Array:
		for raw in buildings:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var zone := clampi(int(row.get("zone", 0)), 0, EconomyConfig.PROPERTY_TAX_BP.size() - 1)
			var storeys := maxi(int(row.get("storeys", 1)), 1)
			var area := maxf(float(row.get("area_m2", 0.0)), 0.0)
			if area <= 0.0:
				continue
			building_count += 1
			var assessed := EconomyConfig.assessed_cents(
				area, storeys, float(row.get("land_value", 50.0))
			)
			assessed_by_zone[zone] = int(assessed_by_zone.get(zone, 0)) + assessed
			# A shop's garage or shed is taxed for its floor, but nobody works there (CR-094).
			if zone == ZoneParcel.Zone.COMMERCIAL and not bool(row.get("accessory", false)):
				commercial_floor_m2 += area * float(storeys)

	var revenue_lines: Array[Dictionary] = []
	var taxable_assessed := 0
	for zone in range(EconomyConfig.PROPERTY_TAX_BP.size()):
		var assessed_sum := int(assessed_by_zone.get(zone, 0))
		taxable_assessed += assessed_sum
		var rate_bp := EconomyConfig.zone_rate_bp(zone)
		var cents := EconomyConfig.property_tax_hourly_cents(assessed_sum, rate_bp)
		if cents <= 0:
			continue
		revenue_lines.append({
			"id": StringName(PROPERTY_PREFIX + EconomyConfig.zone_key(zone)),
			"label": "Property tax · %s" % ZoneParcel.zone_name(zone),
			"cents": cents,
		})

	var workers := int(round(commercial_floor_m2 / EconomyConfig.WORKER_AREA_M2))
	var sales_cents := workers * EconomyConfig.SALES_TAX_CENTS_PER_WORKER_HOUR
	if sales_cents > 0:
		revenue_lines.append({
			"id": SALES_TAX,
			"label": "Sales tax (%s workers)" % _grouped(workers),
			"cents": sales_cents,
		})

	if grants_cents > 0:
		revenue_lines.append({
			"id": GRANTS,
			"label": "Milestone grants",
			"cents": grants_cents,
		})

	var expense_lines: Array[Dictionary] = []
	var road_m := maxf(float(snapshot.get("road_m", 0.0)), 0.0)
	var road_cents := int(round(road_m * float(EconomyConfig.ROAD_MAINTENANCE_CENTS_PER_M_HOUR)))
	if road_cents > 0:
		expense_lines.append({
			"id": ROAD_MAINTENANCE,
			"label": "Road maintenance (%s m)" % _grouped(int(round(road_m))),
			"cents": road_cents,
		})

	var utility_nodes := maxi(int(snapshot.get("utility_nodes", 0)), 0)
	var utility_cents := utility_nodes * EconomyConfig.UTILITY_MAINTENANCE_CENTS_PER_NODE_HOUR
	if utility_cents > 0:
		expense_lines.append({
			"id": UTILITY_MAINTENANCE,
			"label": "Utility maintenance (%s nodes)" % _grouped(utility_nodes),
			"cents": utility_cents,
		})

	if tariffs_cents > 0:
		expense_lines.append({
			"id": IMPORT_TARIFFS,
			"label": "Import tariffs",
			"cents": tariffs_cents,
		})

	if loan_repayment_cents > 0:
		expense_lines.append({
			"id": LOAN_REPAYMENT,
			"label": "Loan repayment",
			"cents": loan_repayment_cents,
		})

	var revenue_cents := 0
	for line in revenue_lines:
		revenue_cents += int(line["cents"])
	var expense_cents := 0
	for line in expense_lines:
		expense_cents += int(line["cents"])

	return {
		"revenue_lines": revenue_lines,
		"expense_lines": expense_lines,
		"revenue_cents": revenue_cents,
		"expense_cents": expense_cents,
		"net_cents": revenue_cents - expense_cents,
		"counts": {
			"parcels": maxi(int(snapshot.get("parcels", 0)), 0),
			"buildings": building_count,
			"commercial_workers": workers,
			"road_m": road_m,
			"utility_nodes": utility_nodes,
			"taxable_assessed_cents": taxable_assessed,
		},
	}


## Thousands grouping without a currency glyph, for labels only. The grouping rule
## lives in core (docs/04 C11), so this strips the glyph instead of inventing a
## second separator rule; `systems/` may read `core/`.
static func _grouped(value: int) -> String:
	return EconomyManager.format_cents(value * 100).trim_prefix("§ ")

