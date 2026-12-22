class_name BlockPlan
extends RefCounted
## The Block Builder's model of a building: stacked blocks on a plan grid, each with
## a paint and an optional roof of its own, plus per-face detail overrides and yard
## decor. Every window, door, awning and roof is derived from this, so a player only
## ever places blocks and the building finishes itself.
##
## compile() turns a plan into an ordinary BuildingBlueprint (walls, openings, roof
## type) so cost, lots, saves and growth keep working unchanged; the plan travels in
## `BuildingBlueprint.blocks` and BlockMeshBuilder draws it.

const VERSION := 1
const DEFAULT_CELL := 2.0
const GRID := 0.25
const MAX_LEVELS := 20
## Cell indices stay inside this range on both axes.
const MIN_INDEX := -24
const MAX_INDEX := 40
const MAX_CELLS := 3000
const MAX_DECOR := 200
const WALL_THICKNESS := 0.2
const MAX_RUN_UNITS := 12

## 0 = front (-Z, the side that faces the street), 1 = +X, 2 = back, 3 = -X.
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const DIR_UP := 4

const STYLES: Array[StringName] = [&"cottage", &"townhouse", &"modern", &"shop", &"industrial"]
const ROOFS: Array[StringName] = [&"gable", &"hip", &"mansard", &"parapet", &"flat", &"terrace"]
const PITCHED: Array[StringName] = [&"gable", &"hip", &"mansard"]
## The click cycle of one wall face.
const DETAILS: Array[StringName] = [&"window", &"tall", &"arch", &"round", &"balcony", &"door", &"shop", &"blank"]
const DECOR: Array[StringName] = [&"tree", &"bush", &"flowers", &"lamp", &"bench", &"fence"]
const PAINTS: Array[StringName] = [
	&"paint_white", &"paint_cream", &"paint_yellow", &"paint_orange", &"paint_red",
	&"paint_pink", &"paint_plum", &"paint_blue", &"paint_teal", &"paint_sage",
	&"paint_charcoal", &"paint_brick", &"paint_siding",
]
const ROOF_COLORS: Array[StringName] = [&"roof_red", &"roof_slate", &"roof_teal", &"roof_brown", &"roof_green"]

## Cell (x, level, z) -> {"p": paint, "r": roof or &"", "rc": roof colour or &""}
var cells: Dictionary = {}
## Face Vector4i(x, level, z, dir) -> detail id. A face without an entry is automatic.
var faces: Dictionary = {}
var decor: Array[Dictionary] = []
var name := "New building"
var style: StringName = &"cottage"
var paint: StringName = &"paint_cream"
var accent: StringName = &"paint_teal"
var roof: StringName = &"gable"
var roof_color: StringName = &"roof_red"
var facade: StringName = &"render"
var use_tag: StringName = &"residential"
## Grid lines in metres; indices past either end continue at DEFAULT_CELL.
var xs := PackedFloat64Array()
var zs := PackedFloat64Array()
var heights: Array[float] = []
var ground_height := 3.0
var story_height := 3.0
var seed_value := 1
## Draggable volumes (see BlockMass). While `massed`, they are the truth and the cells
## are derived from them by rebuild_cells(); otherwise the cells are edited directly.
var masses: Array[Dictionary] = []
var massed := false
var _owners: Dictionary = {} ## cell -> index into masses


# --- masses -------------------------------------------------------------------


func mass_index(id: int) -> int:
	for i in masses.size():
		if int(masses[i]["id"]) == id:
			return i
	return -1


func next_mass_id() -> int:
	var top := 0
	for mass in masses:
		top = maxi(top, int(mass["id"]))
	return top + 1


## The mass that dresses `cell`, or {} for a plan edited cell by cell.
func mass_of(cell: Vector3i) -> Dictionary:
	var index: int = _owners.get(cell, -1)
	return masses[index] if index >= 0 else {}


func in_tower(cell: Vector3i) -> bool:
	var mass := mass_of(cell)
	return not mass.is_empty() and mass["shape"] == "tower"


## A wall face that shows: nothing beside it, or only a round tower, whose own walls
## leave the corners of its square open.
func shows_wall(cell: Vector3i, dir: int) -> bool:
	if exposed(cell, dir):
		return true
	var step := DIRS[dir]
	return massed and in_tower(Vector3i(cell.x + step.x, cell.y, cell.z + step.y))


## Cell range [x0, x1, z0, z1] a mass covers on the current grid lines.
func mass_cells(mass: Dictionary) -> Array[int]:
	var area := BlockMass.area(mass)
	return [
		index_at(xs, area.position.x + 0.01), index_at(xs, area.end.x - 0.01),
		index_at(zs, area.position.y + 0.01), index_at(zs, area.end.y - 0.01),
	]


## Lay the grid through every mass edge and refill the cells from the masses.
func rebuild_cells() -> void:
	if not massed:
		return
	cells.clear()
	faces.clear()
	_owners.clear()
	var x_breaks: Array = []
	var z_breaks: Array = []
	for mass in masses:
		var area := BlockMass.area(mass)
		x_breaks.append_array([area.position.x, area.end.x])
		z_breaks.append_array([area.position.y, area.end.y])
	xs = make_lines(x_breaks)
	zs = make_lines(z_breaks)
	for index in masses.size():
		var mass := masses[index]
		var span := mass_cells(mass)
		for level in range(int(mass["base"]), mini(int(mass["base"]) + int(mass["floors"]), MAX_LEVELS)):
			for x in range(span[0], span[1] + 1):
				for z in range(span[2], span[3] + 1):
					var cell := Vector3i(x, level, z)
					set_cell(cell, StringName(mass["paint"]), StringName(mass["roof"]), StringName(mass["roof_color"]))
					_owners[cell] = index
	for mass in masses:
		var span := mass_cells(mass)
		for key: String in mass["faces"]:
			var parts := key.split(":")
			if parts.size() != 3:
				continue
			var dir := int(parts[0])
			var level := int(parts[1])
			var bay := int(parts[2])
			var cell := Vector3i(span[0] + bay, level, span[2] if dir == 0 else span[3])
			if dir % 2 == 1:
				cell = Vector3i(span[1] if dir == 1 else span[0], level, span[2] + bay)
			if cells.has(cell):
				faces[Vector4i(cell.x, cell.y, cell.z, dir)] = StringName(mass["faces"][key])


## The key a mass stores one face's detail under: it survives resizing.
func face_key(cell: Vector3i, dir: int) -> String:
	var mass := mass_of(cell)
	if mass.is_empty():
		return ""
	var span := mass_cells(mass)
	return "%d:%d:%d" % [dir, cell.y, (cell.x - span[0]) if dir % 2 == 0 else (cell.z - span[2])]


## Forget the masses and keep the cells: cell-by-cell editing takes over.
func drop_masses() -> void:
	massed = false
	masses.clear()
	_owners.clear()


## Describe the cells as as few boxes as possible, so any design can be reshaped by
## dragging. The outline and heights are kept exactly.
func to_masses() -> void:
	if massed:
		return
	var left := cells.duplicate()
	var order := left.keys()
	order.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return a.y < b.y if a.y != b.y else (a.z < b.z if a.z != b.z else a.x < b.x))
	var boxes: Array[Dictionary] = []
	var found: Array[Dictionary] = []
	var in_box: Dictionary = {} ## cell -> [mass index, x0, z0]
	# A roof only shows on an open top, so covered cells need not agree about it.
	var same := func(cell: Vector3i, like: Vector3i) -> bool:
		if not left.has(cell) or paint_of(cell) != paint_of(like):
			return false
		return has(cell + Vector3i.UP) or has(like + Vector3i.UP) \
			or (roof_of(cell) == roof_of(like) and roof_color_of(cell) == roof_color_of(like))
	for start: Vector3i in order:
		if not left.has(start):
			continue
		var end := start
		while same.call(Vector3i(end.x + 1, start.y, start.z), start):
			end.x += 1
		var grows := true
		while grows:
			for x in range(start.x, end.x + 1):
				grows = grows and same.call(Vector3i(x, start.y, end.z + 1), start)
			if grows:
				end.z += 1
		grows = true
		while grows:
			for x in range(start.x, end.x + 1):
				for z in range(start.z, end.z + 1):
					grows = grows and same.call(Vector3i(x, end.y + 1, z), start)
			if grows:
				end.y += 1
		var roofed := end
		for x in range(start.x, end.x + 1):
			for z in range(start.z, end.z + 1):
				if not has(Vector3i(x, end.y + 1, z)):
					roofed = Vector3i(x, end.y, z)
		var from := Vector2(line(xs, start.x), line(zs, start.z))
		var to := Vector2(line(xs, end.x + 1), line(zs, end.z + 1))
		var mass := BlockMass.make(Rect2(from, to - from), start.y, end.y - start.y + 1, {
			"paint": String(paint_of(start)), "roof": String(roof_of(roofed)),
			"roof_color": String(roof_color_of(roofed)), "style": String(style), "accent": String(accent),
		})
		# The exact size, even under the drag minimum: converting never moves a wall.
		mass["w"] = to.x - from.x
		mass["d"] = to.y - from.y
		mass["id"] = found.size() + 1
		for x in range(start.x, end.x + 1):
			for y in range(start.y, end.y + 1):
				for z in range(start.z, end.z + 1):
					left.erase(Vector3i(x, y, z))
					in_box[Vector3i(x, y, z)] = [found.size(), start.x, start.z]
		found.append(mass)
	for key: Vector4i in faces:
		var row: Array = in_box.get(Vector3i(key.x, key.y, key.z), [])
		if row.is_empty():
			continue
		var bay: int = (key.x - int(row[1])) if key.w % 2 == 0 else (key.z - int(row[2]))
		(found[row[0]]["faces"] as Dictionary)["%d:%d:%d" % [key.w, key.y, bay]] = String(faces[key])
	masses = found
	massed = true
	rebuild_cells()


# --- looks --------------------------------------------------------------------


func style_of(cell: Vector3i) -> StringName:
	var mass := mass_of(cell)
	return style if mass.is_empty() else StringName(mass["style"])


## The wall surface of a block: a paint id, or "<material>|<paint>".
func wall_material_of(cell: Vector3i) -> StringName:
	var mass := mass_of(cell)
	var colour := paint_of(cell)
	if mass.is_empty() or mass["material"] == "paint":
		return colour
	return StringName("%s|%s" % [mass["material"], colour])


# --- grid ---------------------------------------------------------------------


static func line(lines: PackedFloat64Array, index: int) -> float:
	var count := lines.size()
	if count == 0:
		return index * DEFAULT_CELL
	if index < 0:
		return lines[0] + index * DEFAULT_CELL
	if index >= count:
		return lines[count - 1] + (index - count + 1) * DEFAULT_CELL
	return lines[index]


static func index_at(lines: PackedFloat64Array, value: float) -> int:
	var count := lines.size()
	if count == 0:
		return floori(value / DEFAULT_CELL)
	if value < lines[0]:
		return floori((value - lines[0]) / DEFAULT_CELL)
	if value >= lines[count - 1]:
		return count - 1 + floori((value - lines[count - 1]) / DEFAULT_CELL)
	for i in count - 1:
		if value < lines[i + 1]:
			return i
	return count - 1


## Grid lines through every breakpoint, with each span split into cells near `cell` m.
static func make_lines(breaks: Array, cell: float = 2.4) -> PackedFloat64Array:
	var sorted: Array[float] = []
	for value in breaks:
		sorted.append(snappedf(float(value), GRID))
	sorted.sort()
	var out := PackedFloat64Array()
	for i in sorted.size():
		if out.is_empty():
			out.append(sorted[i])
			continue
		var from := out[out.size() - 1]
		var span := sorted[i] - from
		if span < 0.5:
			continue
		var count := maxi(1, roundi(span / cell))
		for k in range(1, count + 1):
			var value := snappedf(from + span * k / count, GRID)
			if value - out[out.size() - 1] >= 0.5:
				out.append(value)
	return out


func rect_of(x: int, z: int) -> Rect2:
	var a := Vector2(line(xs, x), line(zs, z))
	return Rect2(a, Vector2(line(xs, x + 1), line(zs, z + 1)) - a)


func cell_at(point: Vector2) -> Vector2i:
	return Vector2i(index_at(xs, point.x), index_at(zs, point.y))


func level_height(level: int) -> float:
	if level < heights.size():
		return heights[level]
	return ground_height if level == 0 else story_height


func level_base(level: int) -> float:
	var total := 0.0
	for i in level:
		total += level_height(i)
	return total


# --- cells --------------------------------------------------------------------


func is_empty() -> bool:
	return cells.is_empty()


func has(cell: Vector3i) -> bool:
	return cells.has(cell)


static func in_range(cell: Vector3i) -> bool:
	return cell.x >= MIN_INDEX and cell.x <= MAX_INDEX and cell.z >= MIN_INDEX \
		and cell.z <= MAX_INDEX and cell.y >= 0 and cell.y < MAX_LEVELS


func set_cell(cell: Vector3i, cell_paint: StringName = &"", cell_roof: StringName = &"", cell_roof_color: StringName = &"") -> void:
	cells[cell] = {"p": cell_paint, "r": cell_roof, "rc": cell_roof_color}


## Fill cells x0..x1, z0..z1 on levels y0..y1, all inclusive.
func fill(x0: int, z0: int, x1: int, z1: int, y0: int, y1: int, cell_paint: StringName = &"") -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				set_cell(Vector3i(x, y, z), cell_paint)


func erase_cell(cell: Vector3i) -> void:
	cells.erase(cell)
	for dir in 4:
		faces.erase(Vector4i(cell.x, cell.y, cell.z, dir))


func level_count() -> int:
	var top := 0
	for cell: Vector3i in cells:
		top = maxi(top, cell.y + 1)
	return top


func paint_of(cell: Vector3i) -> StringName:
	var row: Dictionary = cells.get(cell, {})
	var value: StringName = row.get("p", &"")
	return value if value != &"" else paint


func roof_of(cell: Vector3i) -> StringName:
	var row: Dictionary = cells.get(cell, {})
	var value: StringName = row.get("r", &"")
	return value if value != &"" else roof


func roof_color_of(cell: Vector3i) -> StringName:
	var row: Dictionary = cells.get(cell, {})
	var value: StringName = row.get("rc", &"")
	return value if value != &"" else roof_color


## Ground shadow: every (x, z) column that has a block on any level.
func columns() -> Dictionary:
	var out: Dictionary = {}
	for cell: Vector3i in cells:
		out[Vector2i(cell.x, cell.z)] = true
	return out


## True when the shadow is one 4-connected piece: one building, one footprint.
func is_connected_plan() -> bool:
	var shadow := columns()
	if shadow.is_empty():
		return true
	var start: Vector2i = shadow.keys()[0]
	var open: Array[Vector2i] = [start]
	var seen := {start: true}
	while not open.is_empty():
		var at: Vector2i = open.pop_back()
		for step in DIRS:
			var next := at + step
			if shadow.has(next) and not seen.has(next):
				seen[next] = true
				open.append(next)
	return seen.size() == shadow.size()


func exposed(cell: Vector3i, dir: int) -> bool:
	var step := DIRS[dir]
	return not cells.has(Vector3i(cell.x + step.x, cell.y, cell.z + step.y))


## Plan-space bounds of the shadow.
func bounds() -> Rect2:
	var out := Rect2()
	var first := true
	for column: Vector2i in columns():
		var rect := rect_of(column.x, column.y)
		out = rect if first else out.merge(rect)
		first = false
	return out


# --- automatic details --------------------------------------------------------


## Stable per-face number, so details never shimmer while the player builds.
func face_hash(cell: Vector3i, dir: int) -> int:
	return absi(hash(Vector4i(cell.x * 7 + seed_value, cell.y * 13, cell.z * 31, dir)))


## The front door of a building nobody has given one: the most forward ground face,
## nearest the middle. Vector4i(0, -1, 0, 0) when there is no ground face.
func auto_door() -> Vector4i:
	for key: Vector4i in faces:
		if faces[key] == &"door" or faces[key] == &"shop":
			if key.y == 0 and cells.has(Vector3i(key.x, 0, key.z)) and exposed(Vector3i(key.x, 0, key.z), key.w):
				return Vector4i(0, -1, 0, 0)
	var middle := bounds().get_center().x
	var best := Vector4i(0, -1, 0, 0)
	var score := INF
	for dir in [0, 1, 3, 2]:
		for cell: Vector3i in cells:
			if cell.y != 0 or not exposed(cell, dir):
				continue
			var rect := rect_of(cell.x, cell.z)
			var value := rect.position.y * 1000.0 + absf(rect.get_center().x - middle) + cell.x * 0.001
			if value < score:
				score = value
				best = Vector4i(cell.x, 0, cell.z, dir)
		if best.y == 0:
			return best
	return best


## The detail one exposed face shows. `door` is auto_door(), passed in so a caller
## walking every face computes it once.
func detail_at(cell: Vector3i, dir: int, door: Vector4i) -> StringName:
	var key := Vector4i(cell.x, cell.y, cell.z, dir)
	if faces.has(key):
		return faces[key]
	var roll := face_hash(cell, dir)
	var mass := mass_of(cell)
	var look := style
	if not mass.is_empty():
		if cell.y == 0 and key == door:
			return &"door"
		look = StringName(mass["style"])
		var span := mass_cells(mass)
		var bay := (cell.x - span[0]) if dir % 2 == 0 else (cell.z - span[2])
		if mass["spacing"] == "alternate" and bay % 2 == 1:
			return &"blank"
		match StringName(mass["windows"]):
			&"balcony":
				return &"balcony" if cell.y > 0 and bay % 2 == 0 else &"window"
			&"shop":
				return &"shop" if cell.y == 0 and dir == 0 else &"window"
			&"window", &"arch", &"tall", &"round", &"blank":
				return StringName(mass["windows"])
	if cell.y == 0:
		if key == door:
			return &"door"
		if look == &"shop" and dir == 0:
			return &"shop"
		if dir == 2 and roll % 3 == 0:
			return &"blank"
		return &"arch" if look == &"industrial" else &"window"
	match look:
		&"townhouse":
			if dir == 0 and cell.y == 1 and roll % 4 == 0:
				return &"balcony"
			if cell.y == 1:
				return &"arch"
		&"modern":
			if dir == 0 and roll % 3 == 0:
				return &"balcony"
			return &"tall"
		&"industrial":
			return &"window"
	if dir != 0 and roll % 9 == 0:
		return &"blank"
	return &"window"


## Opening rect for a detail on a face `width` wide and `height` tall:
## {kind, width, height, sill}, or empty when the detail cuts no opening.
static func opening_for(detail: StringName, width: float, height: float) -> Dictionary:
	var room := width - 0.35
	if room < 0.6:
		return {}
	var spec: Array
	match detail:
		&"window":
			spec = ["window", 1.2, 1.3, 0.9]
		&"arch":
			spec = ["window", 1.1, 1.5, 0.8]
		&"tall":
			spec = ["window", 1.5, 2.1, 0.3]
		&"round":
			spec = ["window", 0.8, 0.8, 1.3]
		&"balcony":
			spec = ["window", 1.1, 2.2, 0.0]
		&"door":
			spec = ["door", 1.1, 2.3, 0.0]
		&"shop":
			spec = ["window", width - 0.4, 2.0, 0.4]
		_:
			return {}
	var tall := minf(float(spec[2]), height - 0.2)
	var sill := clampf(float(spec[3]), 0.0, maxf(0.0, height - tall - 0.05))
	return {
		"kind": str(spec[0]),
		"width": clampf(float(spec[1]), 0.5, room),
		"height": tall,
		"sill": sill,
	}


# --- compile ------------------------------------------------------------------


## The blueprint every other system reads. Null when the plan has no blocks.
func compile(id: StringName = &"") -> BuildingBlueprint:
	if cells.is_empty():
		return null
	var blueprint := BuildingBlueprint.new()
	blueprint.id = id
	blueprint.name = name
	blueprint.facade_material_id = facade
	blueprint.use_tag = use_tag
	blueprint.roof_type = roof_enum(_dominant_roof())
	var door := auto_door()
	var ground := columns()
	_close_pinches(ground)
	for level in level_count():
		var floor_data := FloorData.new()
		floor_data.floor_index = level
		floor_data.ceiling_height = clampf(level_height(level), FloorData.MIN_CEILING, FloorData.MAX_CEILING)
		var occupied: Dictionary = ground
		if level > 0:
			occupied = {}
			for cell: Vector3i in cells:
				if cell.y == level:
					occupied[Vector2i(cell.x, cell.z)] = true
		for run in wall_runs(occupied, xs, zs):
			_add_run(floor_data, level, run, door)
		floor_data.rebuild_slab()
		blueprint.floors.append(floor_data)
	blueprint.blocks = to_dict()
	blueprint.rebuild_slabs()
	return blueprint


static func roof_enum(value: StringName) -> int:
	match value:
		&"gable":
			return BuildingBlueprint.RoofType.GABLE
		&"hip":
			return BuildingBlueprint.RoofType.HIP
		&"mansard":
			return BuildingBlueprint.RoofType.MANSARD
		&"parapet", &"terrace":
			return BuildingBlueprint.RoofType.PARAPET
	return BuildingBlueprint.RoofType.FLAT


## The roof on the highest storey: setback terraces below do not rename a building.
func _dominant_roof() -> StringName:
	var counts: Dictionary = {}
	var top := level_count() - 1
	for cell: Vector3i in cells:
		if cell.y == top:
			var kind := roof_of(cell)
			counts[kind] = int(counts.get(kind, 0)) + 1
	var best := roof
	var most := 0
	for kind in counts:
		if int(counts[kind]) > most:
			most = counts[kind]
			best = kind
	return best


## Two columns touching only at a corner would pinch the outline into a figure
## eight, which has no floor slab. The footprint walls fill one of the gaps.
static func _close_pinches(shadow: Dictionary) -> void:
	var changed := true
	while changed:
		changed = false
		for column: Vector2i in shadow.keys():
			for dx in [-1, 1]:
				var diagonal := column + Vector2i(dx, 1)
				var side := column + Vector2i(dx, 0)
				var below := column + Vector2i(0, 1)
				if shadow.has(diagonal) and not shadow.has(side) and not shadow.has(below):
					shadow[below] = true
					changed = true


## Merged, counter-clockwise boundary runs of a cell set:
## {dir, units: [Vector2i in walking order], start: Vector2, end: Vector2}
static func wall_runs(occupied: Dictionary, x_lines: PackedFloat64Array, z_lines: PackedFloat64Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for dir in 4:
		var rows: Dictionary = {}
		for column: Vector2i in occupied:
			if occupied.has(column + DIRS[dir]):
				continue
			var across := column.y if dir % 2 == 0 else column.x
			var along := column.x if dir % 2 == 0 else column.y
			if not rows.has(across):
				rows[across] = []
			(rows[across] as Array).append(along)
		var keys := rows.keys()
		keys.sort()
		for across: int in keys:
			var values: Array = rows[across]
			values.sort()
			var start := 0
			for i in values.size():
				var last: bool = i == values.size() - 1 or int(values[i + 1]) != int(values[i]) + 1 \
					or i - start + 1 >= MAX_RUN_UNITS
				if not last:
					continue
				var a := int(values[start])
				var b := int(values[i])
				start = i + 1
				var units: Array[Vector2i] = []
				for value in range(a, b + 1):
					units.append(Vector2i(value, across) if dir % 2 == 0 else Vector2i(across, value))
				var from: Vector2
				var to: Vector2
				match dir:
					0:
						from = Vector2(line(x_lines, a), line(z_lines, across))
						to = Vector2(line(x_lines, b + 1), from.y)
					1:
						from = Vector2(line(x_lines, across + 1), line(z_lines, a))
						to = Vector2(from.x, line(z_lines, b + 1))
					2:
						from = Vector2(line(x_lines, b + 1), line(z_lines, across + 1))
						to = Vector2(line(x_lines, a), from.y)
						units.reverse()
					_:
						from = Vector2(line(x_lines, across), line(z_lines, b + 1))
						to = Vector2(from.x, line(z_lines, a))
						units.reverse()
				out.append({"dir": dir, "units": units, "start": from, "end": to})
	return out


func _add_run(floor_data: FloorData, level: int, run: Dictionary, door: Vector4i) -> void:
	var wall := floor_data.add_wall(run["start"], run["end"], facade, WALL_THICKNESS)
	var length := wall.chord_length()
	var walked := 0.0
	var dir: int = run["dir"]
	for unit: Vector2i in run["units"]:
		var rect := rect_of(unit.x, unit.y)
		var width := rect.size.x if dir % 2 == 0 else rect.size.y
		var cell := Vector3i(unit.x, level, unit.y)
		if cells.has(cell) and exposed(cell, dir):
			var opening := opening_for(detail_at(cell, dir, door), width, floor_data.ceiling_height)
			if not opening.is_empty():
				opening["t"] = (walked + width * 0.5) / length
				wall.openings.append(opening)
		walked += width


# --- import -------------------------------------------------------------------


## A plan for a building that was not made of blocks (an older save or a design from
## the advanced editor): its floor outlines rasterised, its openings kept in place.
static func from_blueprint(blueprint: BuildingBlueprint) -> BlockPlan:
	if blueprint == null:
		return null
	if not blueprint.blocks.is_empty():
		return from_dict(blueprint.blocks)
	var plan := BlockPlan.new()
	plan.name = blueprint.name
	plan.use_tag = blueprint.use_tag
	plan.facade = blueprint.facade_material_id
	match blueprint.facade_material_id:
		&"brick":
			plan.paint = &"paint_brick"
		&"timber":
			plan.paint = &"paint_siding"
		&"concrete":
			plan.paint = &"paint_white"
			plan.style = &"modern"
		_:
			plan.paint = &"paint_cream"
	if blueprint.use_tag == &"commercial":
		plan.style = &"shop"
	plan.roof = [&"flat", &"gable", &"hip", &"mansard", &"parapet"][int(blueprint.roof_type)]
	var x_breaks: Array = []
	var z_breaks: Array = []
	for level in blueprint.floors.size():
		for point in blueprint.get_floor_slab(level):
			x_breaks.append(point.x)
			z_breaks.append(point.y)
		plan.heights.append(blueprint.floors[level].ceiling_height)
	if x_breaks.is_empty():
		return null
	plan.xs = make_lines(x_breaks)
	plan.zs = make_lines(z_breaks)
	if plan.xs.size() < 2 or plan.zs.size() < 2:
		return null
	for level in mini(blueprint.floors.size(), MAX_LEVELS):
		var slab := blueprint.get_floor_slab(level)
		for x in plan.xs.size() - 1:
			for z in plan.zs.size() - 1:
				if Geometry2D.is_point_in_polygon(plan.rect_of(x, z).get_center(), slab):
					plan.set_cell(Vector3i(x, level, z))
	for cell: Vector3i in plan.cells:
		for dir in 4:
			if plan.exposed(cell, dir):
				plan.faces[Vector4i(cell.x, cell.y, cell.z, dir)] = &"blank"
	for level in mini(blueprint.floors.size(), MAX_LEVELS):
		for wall in blueprint.floors[level].walls:
			for opening in wall.openings:
				var at := wall.point_at(float(opening.get("t", 0.5)))
				var key := plan._face_near(at, level)
				if key.y < 0:
					continue
				var detail: StringName = &"window"
				if str(opening.get("kind", "")) == "door":
					detail = &"door"
				elif level == 0 and float(opening.get("width", 1.0)) > 1.7 and blueprint.use_tag == &"commercial":
					detail = &"shop"
				elif float(opening.get("height", 1.0)) > 1.8:
					detail = &"tall"
				if plan.faces.get(key, &"blank") != &"door":
					plan.faces[key] = detail
	return plan if not plan.cells.is_empty() else null


func _face_near(point: Vector2, level: int) -> Vector4i:
	var best := Vector4i(0, -1, 0, 0)
	var nearest := 1.6
	for cell: Vector3i in cells:
		if cell.y != level:
			continue
		var rect := rect_of(cell.x, cell.z)
		for dir in 4:
			if not exposed(cell, dir):
				continue
			var middle := rect.get_center() + Vector2(DIRS[dir]) * rect.size * 0.5
			var distance := middle.distance_to(point)
			if distance < nearest:
				nearest = distance
				best = Vector4i(cell.x, level, cell.z, dir)
	return best


# --- serialisation ------------------------------------------------------------


## Primitives only, sorted, so the same building always produces the same data.
func to_dict() -> Dictionary:
	var cell_keys := cells.keys()
	cell_keys.sort()
	var cell_rows: Array = []
	for cell: Vector3i in cell_keys:
		var row: Dictionary = cells[cell]
		cell_rows.append([cell.x, cell.y, cell.z, String(row["p"]), String(row["r"]), String(row["rc"])])
	var face_keys := faces.keys()
	face_keys.sort()
	var face_rows: Array = []
	for key: Vector4i in face_keys:
		face_rows.append([key.x, key.y, key.z, key.w, String(faces[key])])
	var decor_rows: Array = []
	for item in decor:
		decor_rows.append([String(item["id"]), float(item["x"]), float(item["z"]), int(item.get("turn", 0))])
	var out := {
		"version": VERSION, "name": name, "style": String(style), "paint": String(paint),
		"accent": String(accent), "roof": String(roof), "roof_color": String(roof_color),
		"facade": String(facade), "use_tag": String(use_tag),
		"xs": Array(xs), "zs": Array(zs), "heights": heights.duplicate(),
		"ground_height": ground_height, "story_height": story_height, "seed": seed_value,
		"cells": cell_rows, "faces": face_rows, "decor": decor_rows,
	}
	if massed:
		var rows: Array = []
		for mass in masses:
			rows.append(mass.duplicate(true))
		out["masses"] = rows
	return out


## Null for data that is not a block plan.
static func from_dict(data: Dictionary) -> BlockPlan:
	if int(data.get("version", 0)) != VERSION or not data.get("cells") is Array:
		return null
	var plan := BlockPlan.new()
	plan.name = str(data.get("name", plan.name))
	plan.style = StringName(str(data.get("style", plan.style)))
	plan.paint = StringName(str(data.get("paint", plan.paint)))
	plan.accent = StringName(str(data.get("accent", plan.accent)))
	plan.roof = StringName(str(data.get("roof", plan.roof)))
	plan.roof_color = StringName(str(data.get("roof_color", plan.roof_color)))
	plan.facade = StringName(str(data.get("facade", plan.facade)))
	plan.use_tag = StringName(str(data.get("use_tag", plan.use_tag)))
	plan.xs = PackedFloat64Array(data.get("xs", []))
	plan.zs = PackedFloat64Array(data.get("zs", []))
	for value in data.get("heights", []):
		plan.heights.append(float(value))
	plan.ground_height = float(data.get("ground_height", 3.0))
	plan.story_height = float(data.get("story_height", 3.0))
	plan.seed_value = int(data.get("seed", 1))
	var rows: Array = data.get("cells", [])
	if rows.size() > MAX_CELLS:
		return null
	for row in rows:
		if not row is Array or row.size() < 6:
			return null
		var cell := Vector3i(int(row[0]), int(row[1]), int(row[2]))
		if not in_range(cell):
			return null
		plan.set_cell(cell, StringName(str(row[3])), StringName(str(row[4])), StringName(str(row[5])))
	for row in data.get("faces", []):
		if row is Array and row.size() >= 5:
			plan.faces[Vector4i(int(row[0]), int(row[1]), int(row[2]), int(row[3]))] = StringName(str(row[4]))
	for row in data.get("decor", []):
		if row is Array and row.size() >= 4 and plan.decor.size() < MAX_DECOR:
			plan.decor.append({"id": StringName(str(row[0])), "x": float(row[1]), "z": float(row[2]), "turn": int(row[3])})
	var mass_rows: Variant = data.get("masses", null)
	if mass_rows is Array and (mass_rows as Array).size() <= MAX_CELLS:
		for row in mass_rows:
			var mass := BlockMass.from_row(row)
			if mass.is_empty():
				return null
			# from_row() holds a mass to the drag minimum; a converted one may be thinner.
			mass["w"] = float(row["w"])
			mass["d"] = float(row["d"])
			plan.masses.append(mass)
		plan.massed = true
		plan.rebuild_cells()
	return plan


func duplicate_plan() -> BlockPlan:
	return from_dict(to_dict())
