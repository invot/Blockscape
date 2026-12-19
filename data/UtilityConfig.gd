class_name UtilityConfig
extends Resource
## Utility sizes, demands, prices and import tariffs. One source of truth for the
## utility lane: the overlay, the tool preview, the commands and the hourly bill all
## read these numbers, so they cannot drift apart.
##
## data layer: no imports, no tree access. Capacities are kW for power and m³/h for
## water and sewage; money is int cents (docs/04 ADR-008).

## Service ids. Every dictionary below is keyed by one of these (contract §5c).
const SERVICE_POWER := &"power"
const SERVICE_WATER := &"water"
const SERVICE_SEWAGE := &"sewage"
## Untyped on purpose: `const SERVICES: Array[StringName]` is not a constant
## expression on 4.8-beta3. Callers cast with StringName(str(...)).
const SERVICES := [SERVICE_POWER, SERVICE_WATER, SERVICE_SEWAGE]

const SERVICE_LABELS := {
	&"power": "Power",
	&"water": "Water",
	&"sewage": "Sewage",
}
const SERVICE_UNITS := {
	&"power": "kW",
	&"water": "m³/h",
	&"sewage": "m³/h",
}

# --- on-site sources (GDD §3 "on-site vs import") ---------------------------

const SOURCE_SUBSTATION := &"substation"
const SOURCE_WATER_TOWER := &"water_tower"
const SOURCE_COMPACTOR := &"compactor"
const SOURCE_KINDS := [SOURCE_SUBSTATION, SOURCE_WATER_TOWER, SOURCE_COMPACTOR]

const SOURCE_LABELS := {
	&"substation": "Substation",
	&"water_tower": "Water tower",
	&"compactor": "Waste compactor",
}
const SOURCE_SERVICE := {
	&"substation": &"power",
	&"water_tower": &"water",
	&"compactor": &"sewage",
}
## Capacity one source adds to its grid. A 120 kW substation serves 15 low-density
## 400 m² lots at the default 8 kW draw; a tower and a compactor serve their blocks.
const SOURCE_CAPACITY := {
	&"substation": 120.0,
	&"water_tower": 90.0,
	&"compactor": 60.0,
}
## Capital cost. A source is an editor gesture, so its command charges this exactly.
const SOURCE_COST_CENTS := {
	&"substation": 1_800_000, ## §18,000
	&"water_tower": 1_200_000, ## §12,000
	&"compactor": 900_000, ## §9,000
}

# --- regional interconnect (perimeter tie-in) -------------------------------

## Capacity bought per tie-in, and the flat hourly fee for holding it. The fee is a
## reservation charge, not a per-unit price: one transaction per in-game hour.
const IMPORT_CAPACITY := {
	&"power": 100.0,
	&"water": 80.0,
	&"sewage": 60.0,
}
const IMPORT_TARIFF_CENTS_PER_HOUR := {
	&"power": 1_500,
	&"water": 1_000,
	&"sewage": 750,
}
## One-off paperwork and trenching fee when the tie-in is built.
const IMPORT_CONNECTION_FEE_CENTS := 25_000 ## §250

# --- lot demand -------------------------------------------------------------

## Units per m² at low density and a residential multiplier of 1.0.
const POWER_DEMAND_PER_M2 := 0.020 ## 400 m² residential lot -> 8 kW
const WATER_DEMAND_PER_M2 := 0.0040 ## -> 1.6 m³/h
const SEWAGE_DEMAND_PER_M2 := 0.0035 ## -> 1.4 m³/h

## ZoneParcel.Zone order: Residential, Commercial, Civic, Industrial, Park.
const ZONE_DEMAND_FACTOR := [1.0, 1.2, 1.1, 1.8, 0.15]
const DENSITY_DEMAND_FACTOR := [1.0, 1.6, 2.4]

## One combined "load" number in get_parcel_status() cannot add kW to m³/h, so the
## water and sewage draws are converted to kW-equivalent pumping energy.
const WATER_KW_EQUIVALENT := 0.6
const SEWAGE_KW_EQUIVALENT := 0.4

# --- behaviour --------------------------------------------------------------

## A grid is "strained" (amber) from this fraction of capacity upward (prompt P3.1).
const STRAIN_FRACTION := 0.9
## Perimeter tie-ins sit this far inside the district fence, on the perimeter band.
const PERIMETER_INSET := 6.0
## A click within this many metres of a node picks that node.
const NODE_PICK_RADIUS := 12.0
## Two sources of the same service may not be closer than this.
const MIN_SOURCE_SPACING := 8.0
## Above/below an edge, so the three grids do not z-fight when they overlap. The
## clearance is intentionally larger than the zoning fill's 0.06 m: a line steps
## between samples and a shallow clearance sinks it under a rolling slope.
const SERVICE_HEIGHT := {
	&"power": 0.30,
	&"water": 0.26,
	&"sewage": 0.22,
}
## Sideways separation of the three service lines on a shared trench, in metres.
## Five metres keeps them apart at the default 350 m camera height (a 1 m spacing
## blends into one line on screen, which hides an amber grid behind a green one).
const SERVICE_LATERAL := {
	&"power": -5.0,
	&"water": 0.0,
	&"sewage": 5.0,
}

# --- inspector connect action (UX1.5) ---------------------------------------

## Reach of the one-click lot hookup: a lot can join a served point of a grid
## within this many metres. Farther out the player has to lay a line first.
const CONNECT_REACH_M := 120.0
## Normal one-off connection fee per service when a lot joins a grid. Same value
## as the import tie-in's connection fee, applied once per missing service.
const CONNECT_FEE_CENTS := 25_000
## Player-facing names of each grid's main and of a line the player lays.
const SERVICE_MAIN_LABELS := {
	&"power": "power line",
	&"water": "water main",
	&"sewage": "sewer main",
}
const SERVICE_LINE_LABELS := {
	&"power": "power line",
	&"water": "water line",
	&"sewage": "sewer line",
}


static func is_service(service_id: StringName) -> bool:
	for raw_service in SERVICES:
		if StringName(str(raw_service)) == service_id:
			return true
	return false


static func service_label(service_id: StringName) -> String:
	return str(SERVICE_LABELS.get(service_id, String(service_id)))


static func service_unit(service_id: StringName) -> String:
	return str(SERVICE_UNITS.get(service_id, ""))


static func service_main_label(service_id: StringName) -> String:
	return str(SERVICE_MAIN_LABELS.get(service_id, "utility line"))


static func service_line_label(service_id: StringName) -> String:
	return str(SERVICE_LINE_LABELS.get(service_id, "utility line"))


static func service_index(service_id: StringName) -> int:
	for index in SERVICES.size():
		if StringName(str(SERVICES[index])) == service_id:
			return index
	return -1


static func source_service(kind: StringName) -> StringName:
	return StringName(str(SOURCE_SERVICE.get(kind, &"")))


static func source_label(kind: StringName) -> String:
	return str(SOURCE_LABELS.get(kind, String(kind)))


static func source_capacity(kind: StringName) -> float:
	return maxf(float(SOURCE_CAPACITY.get(kind, 0.0)), 0.0)


static func source_cost(kind: StringName) -> int:
	return maxi(int(SOURCE_COST_CENTS.get(kind, 0)), 0)


static func import_capacity(service_id: StringName) -> float:
	return maxf(float(IMPORT_CAPACITY.get(service_id, 0.0)), 0.0)


static func import_tariff(service_id: StringName) -> int:
	return maxi(int(IMPORT_TARIFF_CENTS_PER_HOUR.get(service_id, 0)), 0)


## The three draws of one lot, sized by area, zone and density. Pure: the tool, the
## parcel node and any future building hook call this one function.
static func parcel_demand(zone_value: int, area_m2: float, density: int) -> Dictionary:
	var area := maxf(area_m2, 0.0)
	if area <= 0.0:
		return {&"power": 0.0, &"water": 0.0, &"sewage": 0.0}
	var zone_factor := float(ZONE_DEMAND_FACTOR[clampi(zone_value, 0, ZONE_DEMAND_FACTOR.size() - 1)])
	var density_factor := float(DENSITY_DEMAND_FACTOR[clampi(density, 0, DENSITY_DEMAND_FACTOR.size() - 1)])
	var scale := area * zone_factor * density_factor
	return {
		&"power": POWER_DEMAND_PER_M2 * scale,
		&"water": WATER_DEMAND_PER_M2 * scale,
		&"sewage": SEWAGE_DEMAND_PER_M2 * scale,
	}


static func demand_for(service_id: StringName, zone_value: int, area_m2: float, density: int) -> float:
	var demand := parcel_demand(zone_value, area_m2, density)
	return maxf(float(demand.get(service_id, 0.0)), 0.0)


## A lot's combined draw in kW-equivalent, for the one float get_parcel_status()
## publishes next to the three booleans.
static func combined_load(demand: Dictionary) -> float:
	var power := maxf(float(demand.get(&"power", 0.0)), 0.0)
	var water := maxf(float(demand.get(&"water", 0.0)), 0.0) * WATER_KW_EQUIVALENT
	var sewage := maxf(float(demand.get(&"sewage", 0.0)), 0.0) * SEWAGE_KW_EQUIVALENT
	return power + water + sewage
