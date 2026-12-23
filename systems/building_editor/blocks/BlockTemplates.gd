class_name BlockTemplates
extends RefCounted
## Every shipped building, built out of the same blocks the player uses, so any of
## them opens in the Block Builder and can be reshaped. Footprints, storeys, roof
## types and uses match the original catalog; the look comes from the block style.

## id -> [style, paint, accent, roof colour]
const LOOKS := {
	&"stock_terrace": [&"cottage", &"paint_brick", &"paint_white", &"roof_slate"],
	&"stock_corner_shop": [&"shop", &"paint_cream", &"paint_teal", &"roof_slate"],
	&"stock_cottage": [&"cottage", &"paint_sage", &"paint_blue", &"roof_slate"],
	&"stock_garden_house": [&"cottage", &"paint_cream", &"paint_sage", &"roof_red"],
	&"stock_duplex": [&"cottage", &"paint_yellow", &"paint_teal", &"roof_slate"],
	&"stock_row_house": [&"townhouse", &"paint_red", &"paint_teal", &"roof_slate"],
	&"stock_apartments": [&"townhouse", &"paint_cream", &"paint_plum", &"roof_teal"],
	&"stock_lofts": [&"industrial", &"paint_brick", &"paint_charcoal", &"roof_slate"],
	&"stock_cafe": [&"shop", &"paint_yellow", &"paint_teal", &"roof_red"],
	&"stock_workshop": [&"industrial", &"paint_brick", &"paint_blue", &"roof_brown"],
	&"stock_warehouse": [&"industrial", &"paint_white", &"paint_charcoal", &"roof_slate"],
	&"stock_market": [&"shop", &"paint_siding", &"paint_red", &"roof_teal"],
	&"stock_office": [&"modern", &"paint_white", &"paint_charcoal", &"roof_slate"],
	&"stock_library": [&"townhouse", &"paint_brick", &"paint_sage", &"roof_green"],
	&"stock_clinic": [&"modern", &"paint_white", &"paint_teal", &"roof_slate"],
	&"stock_school": [&"townhouse", &"paint_orange", &"paint_blue", &"roof_brown"],
	&"stock_craftsman": [&"cottage", &"paint_siding", &"paint_sage", &"roof_brown"],
	&"stock_villa": [&"townhouse", &"paint_pink", &"paint_white", &"roof_red"],
	&"stock_brownstone": [&"townhouse", &"paint_brick", &"paint_plum", &"roof_slate"],
	&"stock_penthouse": [&"modern", &"paint_charcoal", &"paint_orange", &"roof_slate"],
	&"stock_marina_apartments": [&"modern", &"paint_white", &"paint_blue", &"roof_slate"],
	&"stock_office_tower": [&"modern", &"paint_blue", &"paint_charcoal", &"roof_slate"],
	&"stock_station": [&"townhouse", &"paint_cream", &"paint_red", &"roof_green"],
	&"stock_bakery_shop": [&"shop", &"paint_pink", &"paint_sage", &"roof_brown"],
	&"stock_terrace_porch": [&"cottage", &"paint_blue", &"paint_white", &"roof_slate"],
	&"stock_corner_storefront": [&"shop", &"paint_cream", &"paint_red", &"roof_slate"],
	&"stock_highstreet_tower": [&"modern", &"paint_white", &"paint_teal", &"roof_slate"],
}

const CREATOR := {
	&"stock_terrace_porch": {"family": &"brick", "rows": {"entrance": "porch"}},
	&"stock_corner_storefront": {"family": &"commercial", "rows": {}},
	&"stock_highstreet_tower": {"family": &"urban", "rows": {"wall": "bm_panel_graphite_blue", "trim": "bm_trim_stone"}, "doors_only": true},
}
const TERRACE_ROOFS := [&"stock_penthouse", &"stock_marina_apartments", &"stock_office_tower"]


static func _dress(plan: BlockPlan, id: StringName) -> void:
	var look: Array = LOOKS.get(id, [&"cottage", plan.paint, plan.accent, plan.roof_color])
	plan.style = look[0]
	plan.paint = look[1]
	plan.accent = look[2]
	plan.roof_color = look[3]
	plan.seed_value = absi(String(id).hash()) % 997 + 1


## The plan for one of the catalog's rectangular designs.
## `spec` is a StockBlueprints.DESIGNS row, `setbacks` its {level: inset} rows.
static func from_spec(id: StringName, spec: Array, setbacks: Dictionary) -> BlockPlan:
	var width := float(spec[1])
	var depth := float(spec[2])
	var levels := int(spec[3])
	var plan := BlockPlan.new()
	plan.name = spec[0]
	plan.roof = [&"flat", &"gable", &"hip", &"mansard", &"parapet"][int(spec[4])]
	plan.facade = spec[5]
	plan.use_tag = spec[6]
	_dress(plan, id)
	plan.ground_height = 3.0 if plan.use_tag == &"residential" else 3.75
	var x_breaks: Array = [0.0, width]
	var z_breaks: Array = [0.0, depth]
	for level in setbacks:
		var inset: Vector2 = setbacks[level]
		x_breaks.append_array([inset.x, width - inset.x])
		z_breaks.append_array([inset.y, depth - inset.y])
	plan.xs = BlockPlan.make_lines(x_breaks)
	plan.zs = BlockPlan.make_lines(z_breaks)
	var inset := Vector2.ZERO
	for level in levels:
		inset = setbacks.get(level, inset)
		var area := Rect2(inset, Vector2(width, depth) - inset * 2.0).grow(0.01)
		for x in plan.xs.size() - 1:
			for z in plan.zs.size() - 1:
				if area.encloses(plan.rect_of(x, z)):
					plan.set_cell(Vector3i(x, level, z))
	_touches(plan, id, levels)
	return plan


## Per-building character: entrances, two-tone fronts, towers and a little garden.
static func _touches(plan: BlockPlan, id: StringName, levels: int) -> void:
	var columns := plan.xs.size() - 1
	var rows := plan.zs.size() - 1
	var width := plan.xs[columns]
	var middle := columns / 2
	match id:
		&"stock_duplex":
			for cell: Vector3i in plan.cells.keys():
				if cell.x >= middle:
					plan.cells[cell]["p"] = &"paint_brick"
			_door(plan, 1)
			_door(plan, columns - 2)
		&"stock_brownstone", &"stock_bakery_shop":
			_door(plan, 0)
		&"stock_station":
			_door(plan, middle - 1)
			_door(plan, middle)
			_door(plan, middle + 1)
			# The clock tower over the middle of the concourse.
			for level in range(levels, levels + 2):
				var cell := Vector3i(middle, level, rows / 2)
				plan.set_cell(cell, &"paint_brick", &"hip", &"roof_teal")
				for dir in 4:
					plan.faces[Vector4i(cell.x, cell.y, cell.z, dir)] = &"round" if level == levels + 1 else &"window"
		_:
			if plan.style == &"shop" or plan.use_tag != &"residential":
				_door(plan, middle)
	if id == &"stock_bakery_shop":
		for cell: Vector3i in plan.cells.keys():
			if cell.y > 0:
				plan.cells[cell]["p"] = &"paint_siding"
	if id == &"stock_craftsman" or id == &"stock_penthouse":
		for cell: Vector3i in plan.cells.keys():
			if cell.y == 0:
				plan.cells[cell]["p"] = &"paint_brick"
	if id in TERRACE_ROOFS:
		# Setbacks become roof terraces; the crown keeps the design's own roof.
		for cell: Vector3i in plan.cells.keys():
			if cell.y < levels - 1 and not plan.has(cell + Vector3i.UP):
				plan.cells[cell]["r"] = &"terrace"
	if id in [&"stock_cottage", &"stock_garden_house", &"stock_villa", &"stock_craftsman"]:
		_decor(plan, &"flowers", 0.9, -0.55)
		_decor(plan, &"bush", width - 0.6, -0.55)


static func _door(plan: BlockPlan, column: int) -> void:
	plan.faces[Vector4i(clampi(column, 0, plan.xs.size() - 2), 0, 0, 0)] = &"door"


static func _decor(plan: BlockPlan, id: StringName, x: float, z: float) -> void:
	plan.decor.append({"id": id, "x": x, "z": z, "turn": 0})


static func terrace() -> BlockPlan:
	return from_spec(&"stock_terrace", ["Terrace House", 10, 8, 2, BuildingBlueprint.RoofType.GABLE, &"brick", &"residential"], {})


static func corner_shop() -> BlockPlan:
	var plan := from_spec(&"stock_corner_shop", ["Corner Shop", 12, 9, 1, BuildingBlueprint.RoofType.FLAT, &"render", &"commercial"], {})
	plan.ground_height = 3.6
	return plan


## A block version of a shipped .tres design: its own storeys and massing, with
## the block style's windows, doors and roof. Null for any other blueprint.
static func restyle(source: BuildingBlueprint) -> BlockPlan:
	if source == null or not LOOKS.has(source.id):
		return null
	var plan := BlockPlan.outline_of(source)
	if plan == null:
		return null
	if CREATOR.has(source.id):
		# These carry a detailed record: the block version keeps its openings to the
		# centimetre and dresses them in the family nearest to it.
		load("res://systems/building_editor/build_mode/bm2_2_b/ShellImport.gd").dress(plan, source, CREATOR[source.id])
		return plan
	for key: Vector4i in plan.faces.keys():
		if plan.faces[key] != &"door":
			plan.faces.erase(key)
	_dress(plan, source.id)
	return plan
