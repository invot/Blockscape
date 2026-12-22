class_name StockBlueprints
extends RefCounted
## The stock library, built in code so it exists before lane A populates
## assets/blueprints. BlueprintLibrary lists .tres files from that folder first and
## appends these only when an id is not already on disk, so shipping presets win.
##
## Returned shells are fresh instances: editing one in the studio must never mutate
## the library.

const TERRACE_ID := &"stock_terrace"
const SHOP_ID := &"stock_corner_shop"

# Label, frontage, depth, storeys, roof, finish, use, facade bays.
# BlockTemplates turns each row into blocks; the openings it derives are part of
# the editable walls and the normal construction quote.
const DESIGNS := {
	&"stock_cottage": ["Cottage", 7, 8, 1, BuildingBlueprint.RoofType.GABLE, &"timber", &"residential", 3],
	&"stock_garden_house": ["Garden House", 10, 9, 1, BuildingBlueprint.RoofType.HIP, &"render", &"residential", 4],
	&"stock_duplex": ["Duplex", 14, 9, 2, BuildingBlueprint.RoofType.GABLE, &"brick", &"residential", 6],
	&"stock_row_house": ["Row House", 6, 12, 3, BuildingBlueprint.RoofType.MANSARD, &"brick", &"residential", 3],
	&"stock_apartments": ["Apartments", 16, 12, 4, BuildingBlueprint.RoofType.MANSARD, &"render", &"residential", 5],
	&"stock_lofts": ["Lofts", 12, 16, 5, BuildingBlueprint.RoofType.PARAPET, &"brick", &"residential", 4],
	&"stock_cafe": ["Cafe", 8, 8, 1, BuildingBlueprint.RoofType.PARAPET, &"brick", &"commercial", 3],
	&"stock_workshop": ["Workshop", 10, 12, 1, BuildingBlueprint.RoofType.GABLE, &"brick", &"industrial", 3],
	&"stock_warehouse": ["Warehouse", 18, 20, 1, BuildingBlueprint.RoofType.PARAPET, &"concrete", &"industrial", 4],
	&"stock_market": ["Market", 18, 12, 1, BuildingBlueprint.RoofType.HIP, &"timber", &"commercial", 5],
	&"stock_office": ["Office", 15, 14, 6, BuildingBlueprint.RoofType.FLAT, &"concrete", &"commercial", 5],
	&"stock_library": ["Library", 18, 14, 2, BuildingBlueprint.RoofType.GABLE, &"brick", &"civic", 7],
	&"stock_clinic": ["Clinic", 12, 12, 2, BuildingBlueprint.RoofType.FLAT, &"render", &"civic", 4],
	&"stock_school": ["School", 24, 16, 3, BuildingBlueprint.RoofType.HIP, &"brick", &"civic", 9],
	&"stock_craftsman": ["Craftsman", 11, 9, 2, BuildingBlueprint.RoofType.GABLE, &"timber", &"residential", 3],
	&"stock_villa": ["Villa", 15, 12, 2, BuildingBlueprint.RoofType.HIP, &"render", &"residential", 5],
	&"stock_brownstone": ["Brownstone", 7, 14, 4, BuildingBlueprint.RoofType.PARAPET, &"brick", &"residential", 3],
	&"stock_penthouse": ["Penthouse", 15, 15, 8, BuildingBlueprint.RoofType.FLAT, &"concrete", &"residential", 5],
	&"stock_marina_apartments": ["Marina Apartments", 22, 13, 6, BuildingBlueprint.RoofType.FLAT, &"render", &"residential", 7],
	&"stock_office_tower": ["Office Tower", 22, 18, 12, BuildingBlueprint.RoofType.PARAPET, &"concrete", &"commercial", 7],
	&"stock_station": ["Station", 20, 11, 2, BuildingBlueprint.RoofType.GABLE, &"brick", &"civic", 7],
	&"stock_bakery_shop": ["Bakery Shop", 9, 11, 2, BuildingBlueprint.RoofType.MANSARD, &"render", &"commercial", 3],
}

# Insets are real storey outlines, in metres from each edge of the ground
# footprint. The editor, roof mesh, wall costs and slab areas see the same shape.
const SETBACKS := {
	&"stock_craftsman": {1: Vector2(1, 0.75)},
	&"stock_villa": {1: Vector2(2, 1.5)},
	&"stock_penthouse": {5: Vector2(1, 1), 7: Vector2(3, 3)},
	&"stock_marina_apartments": {3: Vector2(2, 1), 5: Vector2(4, 2)},
	&"stock_office_tower": {2: Vector2(2, 2), 9: Vector2(4, 3), 11: Vector2(6, 5)},
	&"stock_station": {1: Vector2(5, 1)},
}


static func all() -> Array[BuildingBlueprint]:
	var out: Array[BuildingBlueprint] = [_terrace(), _shop()]
	for id in DESIGNS:
		out.append(_design(id))
	return out


static func default_blueprint() -> BuildingBlueprint:
	return _terrace()


static func find(id: StringName) -> BuildingBlueprint:
	if id == TERRACE_ID:
		return _terrace()
	if id == SHOP_ID:
		return _shop()
	if DESIGNS.has(id):
		return _design(id)
	return null


static func _design(id: StringName) -> BuildingBlueprint:
	var reductions: Dictionary = SETBACKS.get(id, {})
	return BlockTemplates.from_spec(id, DESIGNS[id], reductions).compile(id)


static func _terrace() -> BuildingBlueprint:
	return BlockTemplates.terrace().compile(TERRACE_ID)


static func _shop() -> BuildingBlueprint:
	return BlockTemplates.corner_shop().compile(SHOP_ID)
