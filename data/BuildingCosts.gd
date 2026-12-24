class_name BuildingCosts
extends RefCounted
## The building price table, all in integer cents. One pure function prices every
## shell: no terrain, no economy, no scene tree (skills/05 §4).
##
## Constants not given a number by skill 05 (foundation, props, roof pitch,
## mansard area factor) are chosen here once and used by the studio, the placement
## ghost and the command, so the three can never disagree.

const WALL_PER_M2 := 18_500 ## $185 / m² of wall face
const SLAB_PER_M2 := 12_000 ## $120 / m²
const FOUNDATION_PER_M2 := 8_500 ## $85 / m² of footprint, per storey
const ROOF_PER_M2 := {
	&"FLAT": 9_000,
	&"GABLE": 14_000,
	&"HIP": 15_500,
	&"MANSARD": 19_000,
	&"PARAPET": 11_000,
}
const OPENING_DOOR := 45_000 ## $450 each
const OPENING_WINDOW := 28_000 ## $280 each
const FACADE_MULT := {
	&"brick": 1.15,
	&"concrete": 1.0,
	&"render": 0.95,
	&"timber": 1.05,
}
const PROP_COSTS := {
	&"awning": 38_000,
	&"hvac": 120_000,
	&"signage": 65_000,
}
const ROOF_PITCH_DEG := 30.0
## A mansard is two-stage; costing uses the projected area times this average
## slope factor rather than re-deriving the band split (documented approximation).
const MANSARD_AREA_FACTOR := 1.35
const ROUND_TO_CENTS := 100
## Written by ExteriorAssembly after it resolves the built slab. Keep in sync.
const NET_SLAB_AREAS_KEY := "net_slab_areas_m2"


## Pure: depends only on the blueprint's geometry, facade, props and the resolved
## feature total. A stale derived slab cache may be repaired during the read; the
## result still depends only on the walls. The assembly writes `feature_cents`
## into the blueprint authoring after it resolves the meshes, so a placed shell
## and the Studio draft quote the same construction value.
static func calculate(blueprint: Resource) -> int:
	return shell_cost(blueprint) + feature_cost(blueprint)


## The shell only: walls, slabs, openings, the legacy roof allowance, foundation
## and props. ExteriorAssembly calls this for its construction line so the
## feature total is added once.
##
## Slab and foundation use the net built area the assembly stored (outer loop
## minus its courtyards). A legacy or hand-built shell has no such record and
## keeps the polygon estimate, to the cent.
static func shell_cost(blueprint: Resource) -> int:
	if blueprint == null:
		return 0
	var floors: Array = blueprint.get("floors")
	if floors == null:
		return 0
	var net_areas := stored_net_slab_areas(blueprint)

	var subtotal := 0.0
	for i in floors.size():
		var floor: FloorData = floors[i]
		subtotal += floor.wall_area() * float(WALL_PER_M2)
		var slab_area := absf(polygon_area(blueprint.get_floor_slab(i)))
		if not net_areas.is_empty():
			slab_area = net_areas[i]
		subtotal += slab_area * float(SLAB_PER_M2)
		for wall in floor.walls:
			for opening in wall.openings:
				subtotal += float(opening_cost(opening))

	var roof_name: StringName = blueprint.effective_roof_type_name()
	subtotal += roof_area(blueprint) * float(roof_unit_cost(roof_name))

	# The foundation keeps its per-storey rule; the base is the net built area.
	var footprint := absf(polygon_area(blueprint.get_floor_slab(0)))
	if not net_areas.is_empty():
		footprint = net_areas[0]
	subtotal += footprint * float(floors.size()) * float(FOUNDATION_PER_M2)

	var props: Array = blueprint.get("props")
	for prop in props:
		subtotal += float(prop_cost(prop.get("prop_id", &"")))

	var multiplier := facade_multiplier(blueprint.get("facade_material_id"))
	return round_to_100(int(roundf(subtotal * multiplier)))


## Feature cost resolved by ExteriorAssembly, plus the decks, porches and balconies of a
## block design (CR-102), its climbing plants (CR-103) and the small
## items the player added (CR-104). A legacy or hand-built shell has neither.
static func feature_cost(blueprint: Resource) -> int:
	if blueprint == null:
		return 0
	var blocks: Variant = blueprint.get("blocks")
	var attached := AttachmentRules.price_of(blocks) + ClimberRules.price_of(blocks) + DetailRules.price_of(blocks) if blocks is Dictionary else 0
	var value: Variant = blueprint.get("authoring")
	if not (value is Dictionary):
		return attached
	return attached + int((value as Dictionary).get("feature_cents", 0))


## Stored net slab areas from ExteriorAssembly, one per floor. Empty when the
## record is absent or stale, so a legacy shell keeps the polygon estimate.
static func stored_net_slab_areas(blueprint: Resource) -> Array[float]:
	var out: Array[float] = []
	if blueprint == null:
		return out
	var floors_value: Variant = blueprint.get("floors")
	if not (floors_value is Array):
		return out
	var floors: Array = floors_value
	var authoring_value: Variant = blueprint.get("authoring")
	if not (authoring_value is Dictionary):
		return out
	var raw: Variant = (authoring_value as Dictionary).get(NET_SLAB_AREAS_KEY, null)
	if not (raw is Array):
		return out
	var rows: Array = raw
	if rows.is_empty() or rows.size() != floors.size():
		return out
	for value in rows:
		if not (value is float or value is int):
			return out
		var area := float(value)
		if not is_finite(area) or area < 0.0:
			return out
		out.append(area)
	return out


## Charge the projected footprint times the slope factor. Gable and hip share one
## pitch, so every roof plane has the same gradient and the factor is exact. The
## legacy generator draws this outline, so the allowance follows it even when the
## slab is net; the feature line adds only a positive excess over it.
static func roof_area(blueprint: Resource) -> float:
	var polygon: PackedVector2Array = blueprint.compute_footprint_polygon()
	var projected := absf(polygon_area(polygon))
	if projected <= 0.0:
		return 0.0
	var roof_name := String(blueprint.effective_roof_type_name())
	match roof_name:
		"GABLE", "HIP":
			return projected / cos(deg_to_rad(ROOF_PITCH_DEG))
		"MANSARD":
			return projected * MANSARD_AREA_FACTOR
		_:
			return projected


static func opening_cost(opening: Dictionary) -> int:
	return OPENING_DOOR if str(opening.get("kind", "")).to_lower() == "door" else OPENING_WINDOW


static func prop_cost(prop_id: Variant) -> int:
	return int(PROP_COSTS.get(StringName(str(prop_id)), 0))


static func roof_unit_cost(roof_name: StringName) -> int:
	return int(ROOF_PER_M2.get(roof_name, ROOF_PER_M2[&"FLAT"]))


static func facade_multiplier(facade_id: Variant) -> float:
	return float(FACADE_MULT.get(StringName(str(facade_id)), 1.0))


static func is_known_facade(facade_id: Variant) -> bool:
	return FACADE_MULT.has(StringName(str(facade_id)))


static func round_to_100(cents: int) -> int:
	if cents <= 0:
		return 0
	return int(roundf(float(cents) / float(ROUND_TO_CENTS))) * ROUND_TO_CENTS


static func polygon_area(poly: PackedVector2Array) -> float:
	return Geom2D.signed_area(poly)
