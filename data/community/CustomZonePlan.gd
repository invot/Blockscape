class_name CustomZonePlan
extends Resource
## A custom land-use zone inside a community (DESIGN.md §6.7): a closed arc-edged
## polygon plus a category and that category's parameters.
##
## `params` is a PLAIN Dictionary, never a second Resource: the generator, the worker
## snapshot and the save section all read it as data. `default_params()` and
## `param_ranges()` hold SPEC.md §5 converted to metric; each line names the imperial
## source value in feet so the conversion is auditable without the spec open.
##
## Range shape (read by the HUD and by CP2.5): a numeric key maps to [min, max]; an
## enum key maps to its allowed values; a bool or a free list maps to [].

enum Category { RESIDENTIAL, COMMERCIAL, PARK, CIVIC }

const CATEGORY_NAMES: Array[String] = ["Residential", "Commercial", "Park", "Civic"]

## Category -> ZoneParcel.Zone value, by name (ZoneParcel.gd is lane Z; this file
## imports nothing, so the mapping is a constant table):
## RESIDENTIAL 0, COMMERCIAL 1, CIVIC 2, INDUSTRIAL 3, PARK 4.
const ZONE_BY_CATEGORY := {
	Category.RESIDENTIAL: 0,
	Category.COMMERCIAL: 1,
	Category.PARK: 4,
	Category.CIVIC: 2,
}

@export var key: StringName = &""
@export var category: Category = Category.RESIDENTIAL
@export var edges: Array[CommunityEdge] = []
@export var params: Dictionary = {}


## The ZoneParcel.Zone value for a category, by name. Unknown categories fall back to
## residential, which is what an older build can always render.
static func zone_value(category_value: int) -> int:
	if not ZONE_BY_CATEGORY.has(category_value):
		return int(ZONE_BY_CATEGORY[Category.RESIDENTIAL])
	return int(ZONE_BY_CATEGORY[category_value])


static func category_name(category_value: int) -> String:
	return CATEGORY_NAMES[clampi(category_value, 0, CATEGORY_NAMES.size() - 1)]


## SPEC.md §5 defaults, metric. Residential mirrors PlanParams (§6.1) so a zone's
## lots look like the community's own when the player has not touched the sliders.
static func default_params(category_value: int) -> Dictionary:
	match clampi(category_value, 0, Category.size() - 1):
		Category.COMMERCIAL:
			return {
				# Neighborhood Strip / Big-Box Center / Lifestyle Plaza.
				"typology": &"strip",
				# Corner-Flanked / Center Anchor / Outparcel Pads.
				"anchor": &"center",
				# Permitted (max 2) or prohibited.
				"drive_through_max": 0,
				# Rear-loaded dedicated screened bays.
				"loading_bays": false,
				# Perimeter Surface Lot / Central Parking Court / Rear Service Access Alley.
				"parking": &"court",
				"setback_front_m": 10.7,  # 35 ft
				"setback_side_m": 4.6,    # 15 ft
				"setback_rear_m": 9.1,    # 30 ft
			}
		Category.PARK:
			return {
				# Low / Moderate / High loop densities.
				"trail_density": &"moderate",
				# 1.8 m aggregate/concrete perimeter path.
				"perimeter_sidewalk": true,
				# 10 % to 85 % forestation cover.
				"canopy_pct": 0.35,
				# Playground, Pool, Tennis Court, Gazebo.
				"amenities": [],
				# Boundary buffer: 10 ft.
				"boundary_buffer_m": 3.0,
			}
		Category.CIVIC:
			return {
				# Primary School / Place of Worship / Community Center.
				"typology": &"school",
				# Dedicated Bus Loop / Parent Drop-off Lane / None.
				"drop_off": &"none",
				# Stalls per 100 m² GFA (2.5 to 6.0).
				"parking_ratio": 3.0,
				# 15 % to 30 % reserved expansion pad.
				"expansion_pct": 0.15,
				"setback_front_m": 12.2,  # 40 ft
				"setback_side_m": 7.6,    # 25 ft
				"setback_rear_m": 9.1,    # 30 ft
			}
	# Residential subdivision: target width/depth, preset, garage, setbacks.
	return {
		"lot_width_m": 15.2,   # 50 ft (range 30 to 120 ft)
		"lot_depth_m": 33.5,   # 110 ft (range 50 to 200 ft)
		"pattern": &"grid",    # Grid / Curvilinear / Cul-de-Sac / Mixed
		"garage": &"front",    # Front-Load / Rear-Alley / Side-Turn
		"setback_front_m": 7.6,  # 25 ft
		"setback_side_m": 1.5,   # 5 ft
		"setback_rear_m": 6.1,   # 20 ft
	}


## SPEC.md §5 ranges converted to metric. Numeric: [min, max]. Enum: allowed values.
## Anything else: [] (no constraint). Feet values are named on each line.
static func param_ranges(category_value: int) -> Dictionary:
	match clampi(category_value, 0, Category.size() - 1):
		Category.COMMERCIAL:
			return {
				"typology": [&"strip", &"big_box", &"lifestyle"],
				"anchor": [&"corner_flanked", &"center", &"outparcel"],
				"drive_through_max": [0, 2],
				"loading_bays": [],
				"parking": [&"perimeter", &"court", &"rear_alley"],
				"setback_front_m": [10.7, 15.2],  # 35 to 50 ft
				"setback_side_m": [4.6, 7.6],     # 15 to 25 ft
				"setback_rear_m": [9.1, 12.2],    # 30 to 40 ft
			}
		Category.PARK:
			return {
				"trail_density": [&"low", &"moderate", &"high"],
				"perimeter_sidewalk": [],
				"canopy_pct": [0.1, 0.85],          # 10 % to 85 %
				"amenities": [],
				"boundary_buffer_m": [3.0, 6.1],    # 10 to 20 ft
			}
		Category.CIVIC:
			return {
				"typology": [&"school", &"worship", &"community_center"],
				"drop_off": [&"none", &"bus_loop", &"parent_lane"],
				"parking_ratio": [2.5, 6.0],
				"expansion_pct": [0.15, 0.30],
				"setback_front_m": [12.2, 18.3],  # 40 to 60 ft
				"setback_side_m": [7.6, 10.7],    # 25 to 35 ft
				"setback_rear_m": [9.1, 12.2],    # 30 to 40 ft
			}
	return {
		"lot_width_m": [9.1, 36.5],   # 30 to 120 ft
		"lot_depth_m": [15.2, 60.9],  # 50 to 200 ft
		"pattern": [&"grid", &"curving", &"courts", &"mixed"],
		"garage": [&"front", &"rear_alley", &"side_turn"],
		"setback_front_m": [6.1, 9.1],  # 20 to 30 ft
		"setback_side_m": [1.5, 3.0],   # 5 to 10 ft
		"setback_rear_m": [4.6, 7.6],   # 15 to 25 ft
	}


## Clamp the category and every boundary edge. Edges are stored data, so they go through
## `sanitise_stored()` and a finite derived sub-arc is kept (CP1.2 exact split). Params
## are deliberately left alone: they may carry keys this build does not know, and CP2.5
## owns their defaults.
func sanitise() -> void:
	category = clampi(category, 0, Category.size() - 1)
	for edge in edges:
		if edge != null:
			edge.sanitise_stored()


func to_dict() -> Dictionary:
	var edge_rows: Array[Dictionary] = []
	for edge in edges:
		if edge != null:
			edge_rows.append(edge.to_dict())
	return {
		"key": String(key),
		"category": int(category),
		"edges": edge_rows,
		"params": PlanParams.copy_plain(params),
	}


static func from_dict(d: Dictionary) -> CustomZonePlan:
	var out := CustomZonePlan.new()
	out.key = StringName(str(d.get("key", "")))
	var category_value: Variant = d.get("category")
	if category_value is int or category_value is float:
		out.category = clampi(int(category_value), 0, Category.size() - 1)
	var rows: Variant = d.get("edges")
	if rows is Array:
		for row in rows as Array:
			if row is Dictionary:
				# from_dict() normalises as stored data: shallow derived bulges survive.
				out.edges.append(CommunityEdge.from_dict(row))
	var raw_params: Variant = d.get("params")
	if raw_params is Dictionary:
		out.params = PlanParams.copy_plain(raw_params)
	out.sanitise()
	return out


func duplicate_own() -> CustomZonePlan:
	var copy := CustomZonePlan.new()
	copy.key = key
	copy.category = category
	for edge in edges:
		if edge != null:
			copy.edges.append(edge.duplicate_own())
	copy.params = PlanParams.copy_plain(params)
	return copy
