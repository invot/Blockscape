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


static func all() -> Array[BuildingBlueprint]:
	var out: Array[BuildingBlueprint] = [_terrace(), _shop()]
	return out


static func default_blueprint() -> BuildingBlueprint:
	return _terrace()


static func find(id: StringName) -> BuildingBlueprint:
	for blueprint in all():
		if blueprint.id == id:
			return blueprint
	return null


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
