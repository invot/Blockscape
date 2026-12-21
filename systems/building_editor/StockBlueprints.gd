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
# Every opening is part of the editable wall and the normal construction quote.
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
	var spec: Array = DESIGNS[id]
	var house := BuildingBlueprint.new()
	house.id = id
	house.name = spec[0]
	house.roof_type = spec[4]
	house.facade_material_id = spec[5]
	house.use_tag = spec[6]
	var frontage := int(spec[7])
	var reductions: Dictionary = SETBACKS.get(id, {})
	var inset := Vector2.ZERO
	for level in int(spec[3]):
		var floor := FloorData.new()
		floor.floor_index = level
		var public_floor := level == 0 and house.use_tag != &"residential"
		floor.ceiling_height = 3.75 if public_floor else 3.0
		inset = reductions.get(level, inset)
		var size := Vector2(spec[1], spec[2]) - inset * 2
		var finish := house.facade_material_id
		if level == 0 and id in [&"stock_craftsman", &"stock_penthouse"]:
			finish = &"brick"
		if level > 0 and id == &"stock_bakery_shop":
			finish = &"timber"
		floor.rect_walls(Rect2(inset, size), finish)
		for side in 4:
			var wall := floor.walls[side]
			var bays := maxi(2, frontage - int(inset.x / 1.5)) if side % 2 == 0 else maxi(2, int(wall.chord_length() / 3.5))
			var spacing := wall.chord_length() / bays
			for bay in bays:
				var t := (bay + 0.5) / bays
				var entry := bay == floori(bays * 0.5)
				if id == &"stock_duplex":
					entry = bay == 1 or bay == 4
				elif id in [&"stock_brownstone", &"stock_bakery_shop"]:
					entry = bay == 0
				elif id == &"stock_station":
					entry = bay in [2, 3, 4]
				if level == 0 and side == 0 and entry:
					wall.openings.append(_opening("door", t, 1.65 if public_floor else 1.0, 2.4, 0.0))
				elif id in [&"stock_office_tower", &"stock_penthouse", &"stock_marina_apartments"]:
					wall.openings.append(_opening("window", t, spacing * 0.88, 2.35, 0.25))
				elif public_floor or id in [&"stock_lofts", &"stock_office"]:
					wall.openings.append(_opening("window", t, spacing * 0.78, 2.1, 0.5))
				else:
					wall.openings.append(_opening("window", t, minf(1.55, spacing * 0.62), 1.5, 0.9))
		house.floors.append(floor)
	house.rebuild_slabs()
	return house


static func _terrace() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = TERRACE_ID
	blueprint.name = "Terrace House"
	blueprint.roof_type = BuildingBlueprint.RoofType.GABLE
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"

	for storey in 2:
		var floor := FloorData.new()
		floor.floor_index = storey
		floor.ceiling_height = 3.2 if storey == 0 else 3.0
		floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0), &"brick", 0.2)
		var south := floor.walls[0] as WallSegment
		var east := floor.walls[1] as WallSegment
		var north := floor.walls[2] as WallSegment
		var west := floor.walls[3] as WallSegment
		if storey == 0:
			south.openings.append(_opening("door", 0.5, 0.9, 2.1, 0.0))
			south.openings.append(_opening("window", 0.18, 1.4, 1.2, 1.0))
			south.openings.append(_opening("window", 0.82, 1.4, 1.2, 1.0))
		else:
			south.openings.append(_opening("window", 0.3, 1.4, 1.2, 1.0))
			south.openings.append(_opening("window", 0.7, 1.4, 1.2, 1.0))
		east.openings.append(_opening("window", 0.5, 1.2, 1.2, 1.0))
		north.openings.append(_opening("window", 0.3, 1.4, 1.2, 1.0))
		north.openings.append(_opening("window", 0.7, 1.4, 1.2, 1.0))
		if storey == 0:
			west.openings.append(_opening("window", 0.5, 1.2, 1.2, 1.0))
		floor.rebuild_slab()
		blueprint.floors.append(floor)

	blueprint.rebuild_slabs()
	return blueprint


static func _shop() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = SHOP_ID
	blueprint.name = "Corner Shop"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"render"
	blueprint.use_tag = &"commercial"

	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.6
	floor.rect_walls(Rect2(0.0, 0.0, 12.0, 9.0), &"render", 0.25)
	var south := floor.walls[0] as WallSegment
	var east := floor.walls[1] as WallSegment
	south.openings.append(_opening("door", 0.35, 1.2, 2.4, 0.0))
	south.openings.append(_opening("window", 0.68, 2.4, 1.6, 0.9))
	east.openings.append(_opening("window", 0.5, 2.0, 1.4, 0.9))
	floor.rebuild_slab()
	blueprint.floors.append(floor)

	blueprint.props.append({
		"prop_id": "awning",
		"xform": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 3.0, 2.8, 0.8],
	})
	blueprint.rebuild_slabs()
	return blueprint


static func _opening(kind: String, t: float, width: float, height: float, sill: float) -> Dictionary:
	return {
		"kind": kind,
		"t": t,
		"width": width,
		"height": height,
		"sill": sill,
	}
