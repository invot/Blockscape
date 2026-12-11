class_name SiteCost
extends RefCounted
## Site work quantities and cost, all in integer cents (BC3.4).
##
## Rates are cents per square metre, per metre or per piece. Geometry quantities
## are floats (area, length); money is never a float. One quote serves the preview,
## the tool's get_cost_preview() and the city command, so the three cannot disagree.

const GARAGE_SHELL_PER_M2 := 62_000
const GARAGE_DOOR := 135_000
const SERVICE_DOOR := 92_000
const DETACHED_PERCENT := 112 ## × 100, applied in integer arithmetic
const PAVING_PER_M2 := 9_200
const PARKING_PER_M2 := 6_800
const ACCESS_AISLE_PER_M2 := 4_200
const LOADING_PER_M2 := 12_500
const DOCK_PER_DOOR := 380_000
const MARKING_PER_M2 := 3_200
const SIGN_EACH := 34_000
const BOLLARD_EACH := 22_000
const WHEEL_STOP_EACH := 8_500
const LIGHT_EACH := 145_000
const CURB_CUT_EACH := 120_000

const ORDER: Array[StringName] = [
	&"garage_shell",
	&"garage_doors",
	&"service_doors",
	&"paving",
	&"parking",
	&"access_aisle",
	&"loading",
	&"dock_doors",
	&"markings",
	&"signs",
	&"bollards",
	&"wheel_stops",
	&"lights",
	&"curb_cuts",
]

const LABELS := {
	&"garage_shell": "Garage shell",
	&"garage_doors": "Garage doors",
	&"service_doors": "Service doors",
	&"paving": "Driveway and apron paving",
	&"parking": "Parking surface",
	&"access_aisle": "Accessible aisles",
	&"loading": "Loading apron",
	&"dock_doors": "Dock levellers",
	&"markings": "Accessibility markings",
	&"signs": "Site signs",
	&"bollards": "Bollards",
	&"wheel_stops": "Wheel stops",
	&"lights": "Site lights",
	&"curb_cuts": "Curb transitions",
}

const UNITS := {
	&"garage_shell": "m²",
	&"garage_doors": "each",
	&"service_doors": "each",
	&"paving": "m²",
	&"parking": "m²",
	&"access_aisle": "m²",
	&"loading": "m²",
	&"dock_doors": "each",
	&"markings": "m²",
	&"signs": "each",
	&"bollards": "each",
	&"wheel_stops": "each",
	&"lights": "each",
	&"curb_cuts": "each",
}


## Aggregated quote. Shape matches ToolBase.get_cost_preview():
## {items: [{id, label, quantity, unit, cents}], total_cents: int}.
static func quote(items: Array[Dictionary], curb: Dictionary = {}) -> Dictionary:
	var lines := {}
	for entry in items:
		var local: Dictionary = entry["local"]
		var quantities: Dictionary = local.get("quantities", {})
		var kind := StringName(entry.get("kind", &""))
		match kind:
			&"garage":
				var shell := roundi(float(quantities.get("shell_m2", 0.0)) * float(GARAGE_SHELL_PER_M2))
				var garage_details: Dictionary = local.get("details", {})
				var mount := str(garage_details.get("mount", "attached"))
				if mount == "detached":
					shell = roundi(float(shell) * float(DETACHED_PERCENT) / 100.0)
				_add(lines, &"garage_shell", shell, float(quantities.get("shell_m2", 0.0)))
				_add(lines, &"garage_doors", int(quantities.get("doors", 0)) * GARAGE_DOOR,
					float(quantities.get("doors", 0)))
				_add(lines, &"service_doors", int(quantities.get("service_doors", 0)) * SERVICE_DOOR,
					float(quantities.get("service_doors", 0)))
				_add_paving(lines, float(quantities.get("apron_m2", 0.0)))
			&"driveway", &"drive_through":
				_add_paving(lines, float(quantities.get("paving_m2", 0.0)))
			&"parking":
				var parking_area := float(quantities.get("parking_m2", 0.0)) + float(
					quantities.get("aisle_m2", 0.0)
				)
				_add(lines, &"parking", _cents(parking_area, PARKING_PER_M2), parking_area)
				var access_area := float(quantities.get("access_m2", 0.0))
				_add(lines, &"access_aisle", _cents(access_area, ACCESS_AISLE_PER_M2), access_area)
			&"loading":
				var loading_area := float(quantities.get("paving_m2", 0.0))
				_add(lines, &"loading", _cents(loading_area, LOADING_PER_M2), loading_area)
				_add(lines, &"dock_doors", int(quantities.get("docks", 0)) * DOCK_PER_DOOR,
					float(quantities.get("docks", 0)))
			&"accessibility":
				var marking_area := float(quantities.get("marking_m2", 0.0))
				_add(lines, &"markings", _cents(marking_area, MARKING_PER_M2), marking_area)
			&"sign":
				_add(lines, &"signs", SIGN_EACH, 1.0)
			&"bollard":
				_add(lines, &"bollards", BOLLARD_EACH, 1.0)
			&"wheel_stop":
				_add(lines, &"wheel_stops", WHEEL_STOP_EACH, 1.0)
			&"light":
				_add(lines, &"lights", LIGHT_EACH, 1.0)
			&"curb_transition":
				_add(lines, &"curb_cuts", CURB_CUT_EACH, 1.0)
				_add_paving(lines, float(quantities.get("paving_m2", 0.0)))
	var apron: Dictionary = curb.get("apron", {})
	if curb.size() > 0 and bool(apron.get("ok", false)):
		_add_paving(lines, float(apron.get("area_m2", 0.0)))

	var rows: Array[Dictionary] = []
	var total := 0
	for cost_id in ORDER:
		if not lines.has(cost_id):
			continue
		var row: Dictionary = lines[cost_id]
		var cents := int(row["cents"])
		if cents == 0:
			continue
		total += cents
		rows.append({
			"id": cost_id,
			"label": str(LABELS.get(cost_id, String(cost_id))),
			"quantity": float(row["quantity"]),
			"unit": str(UNITS.get(cost_id, "")),
			"cents": cents,
		})
	return {"version": 1, "items": rows, "total_cents": total}


## Sum of every quantity key plus the curb apron area. Quantity values are
## numbers only; the caller never derives money from this dictionary.
static func aggregate_quantities(items: Array[Dictionary], curb: Dictionary = {}) -> Dictionary:
	var out := {}
	for entry in items:
		var quantities: Dictionary = (entry["local"] as Dictionary).get("quantities", {})
		for key in quantities.keys():
			var value: Variant = quantities[key]
			if not (value is int or value is float):
				continue
			var name := StringName(str(key))
			out[name] = float(out.get(name, 0.0)) + float(value)
	var apron: Dictionary = curb.get("apron", {})
	if curb.size() > 0 and bool(apron.get("ok", false)):
		out[&"curb_apron_m2"] = float(out.get(&"curb_apron_m2", 0.0)) + float(
			apron.get("area_m2", 0.0)
		)
	if out.has(&"doors"):
		out[&"garage_doors"] = out[&"doors"]
	return out


static func _add_paving(lines: Dictionary, area: float) -> void:
	if area <= 0.0:
		return
	_add(lines, &"paving", _cents(area, PAVING_PER_M2), area)


## A quantity is snapped to 0.1 mm² before it is priced. Rotating or translating a
## plan leaves a float area unchanged in maths but noisy in the last bits; the
## snap keeps the quote in exact cents across equivalent plans.
static func _cents(quantity: float, rate: int) -> int:
	if quantity <= 0.0:
		return 0
	return roundi(snappedf(quantity, 0.0001) * float(rate))


static func _add(lines: Dictionary, cost_id: StringName, cents: int, quantity: float) -> void:
	if cents <= 0 and quantity <= 0.0:
		return
	var row: Dictionary = lines.get(cost_id, {"quantity": 0.0, "cents": 0})
	row["quantity"] = float(row["quantity"]) + quantity
	row["cents"] = int(row["cents"]) + cents
	lines[cost_id] = row
