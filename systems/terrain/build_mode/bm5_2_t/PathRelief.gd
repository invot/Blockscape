class_name PathRelief
extends RefCounted
## BM5.2: what paths do to the ground they lie on. The heightmap keeps the original grade;
## this object holds the path ribbons that lane R publishes and works out, for any place, how
## far the ground dips there, how much of it is worn earth or gravel, and where feet stand.
##
## Nothing is stored or saved: the answer depends only on the ribbons present now, so
## replacing or removing a path never leaves a trace. Paths that cross are laid over each
## other from the lowest rank up (PathSurfaces.covers()), never added.
## Interface: agent-runs/build-mode/wave-5/BM5.2.interface.md.

## Places where a ribbon came, changed or went, in district metres.
signal changed(areas: Array[Rect2])

const SERVICE_KEY := &"path_surfaces"
const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")
## Worn earth and gravel end within this distance outside the walkable edge, their ragged
## edge included. terrain_surface.gdshader has the same number.
const EDGE_REACH := 0.5
## Size of the refined ground cells, metres.
const COARSE_CELL := 0.5
const COARSE_LIMIT := 60000
const FINE_CELL := 0.2
## The ground is level with the grade again at this distance from a kerb or a wall.
const GUARD_M := 0.4
## Raised ground runs this far below a sidewalk; less than LIP_M is no raise.
const UNDER_M := 0.3
const LIP_M := 0.015
## A dip ends over this distance before the side of something built.
const BUILT_EDGE := 0.1

## A straight stretch of one row, ready for the loop in shape().
class Piece:
	extends RefCounted
	var row: Dictionary
	var index := 0
	var stamp := 0
	var path := &""
	var surface := &""
	var a := Vector2.ZERO
	var along := Vector2.ZERO
	var per_length := 0.0 ## 1 / length squared
	var half := 0.0
	var widening := 0.0
	var offset := 0.0
	var next_offset := 0.0
	var reach := 0.0 ## squared
	var gravel := false
	var clean := false
	var on_grade := true ## a built surface that rests on the ground
	var first := false
	var last := false

	func _init(from: Dictionary, i: int) -> void:
		row = from
		index = i
		stamp = row["print"]
		path = row["path"]
		surface = row["surface"]
		var points: PackedVector2Array = row["points"]
		var halves: PackedFloat32Array = row["halves"]
		var offsets: PackedFloat32Array = row["offsets"]
		a = points[i]
		along = points[i + 1] - a
		per_length = 1.0 / maxf(along.length_squared(), 0.000001)
		half = halves[i]
		widening = halves[i + 1] - half
		offset = offsets[i]
		next_offset = offsets[i + 1]
		reach = pow(maxf(half, halves[i + 1]) + EDGE_REACH, 2.0)
		gravel = row["gravel"]
		clean = row["clean"]
		on_grade = not row["bridge"] and (row["level"] as PackedFloat32Array).is_empty()
		first = i == 0
		last = i == points.size() - 2


## Rises with every change of a ribbon.
var revision := 0

var _canvas: TerrainCanvas
var _source: Object
var _rows: Dictionary = {} ## int print -> row, see read_row(). A row is never altered.
var _loose: Dictionary = {} ## Vector2i quad -> Array[Piece], lowest rank first
var _built: Dictionary = {} ## the same for the surfaces lane R draws
var _nothing: Array[Piece] = []
var _coarse: Dictionary = {} ## cell -> walking height
var _coarse_stamp := -1
var _guards: Dictionary = {} ## Vector2i quad -> Array of protection sources, worked out on demand
const BED_GAP := 0.016
var _bed := {} # lattice vertex -> offset, sampled on the main thread only
var _lifts := {} # lattice vertex -> offset before its neighbours are looked at
var _tops := {} # place in half quads, a vertex or the middle of an edge -> top of the road, NAN beside it
## The ground between two lattice vertices is a straight line; it stays this far below the road.
const CHORD_GAP := 0.012
## Earth is raised to a road that stands up to KEEP_M above the grade. From BARE_M on the ground
## keeps its grade and the kerb wall of the road shows instead: a steep bank turns brown (BM11.8).
const KEEP_M := 0.4
const BARE_M := 0.8
## Only a driveway has its earth at any height, this far out from the street and to both sides.
const RAMP_OUT_M := 4.0
const RAMP_FADE_M := 4.0
## The six edges of the triangles that meet at a lattice vertex.
const EDGES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE, Vector2i.LEFT, Vector2i.UP, Vector2i(-1, -1)]
const BUCKET := 8
var _near := {} # groups of 8 x 8 lattice vertices -> nearby protection rows
var _roads := -1
var _streets := {} # street or junction in the protection map -> print of its heights
var _curbs := -1
var _ramps := {} # id of a driveway's kerb cut -> {"at", "to", "half", "rect"}
var _moved := false # the ground changed, so streets may stand higher or lower
var _step := 0.0
var _half := 0.0


func _init(canvas: TerrainCanvas) -> void:
	_canvas = canvas
	_canvas.protection.planting_changed.connect(_construction_changed)


# --- following lane R ----------------------------------------------------------


## Find the ribbon service, whenever it comes or goes. Cheap, called every frame.
func follow() -> void:
	if _canvas.config == null:
		return
	var roads := RoadService.get_revision()
	if _roads != roads:
		_roads = roads
		_canvas.protection.update()
		_moved = true
	if _curbs != RoadService.get_curb_revision():
		_curbs = RoadService.get_curb_revision()
		_follow_driveways()
	var found := ServiceLocator.get_service(SERVICE_KEY)
	if found == _source and (found == null or is_instance_valid(_source)):
		if _step != _canvas.get_quad_spacing() or _half != _canvas.config.district_size * 0.5:
			refresh()
		if _moved:
			_moved = false
			_follow_streets()
		return
	if is_instance_valid(_source) and _source.is_connected(&"surfaces_changed", refresh):
		_source.disconnect(&"surfaces_changed", refresh)
	_source = found
	_bed.clear()
	_lifts.clear()
	_tops.clear()
	_near.clear()
	_coarse.clear()
	_canvas.protection.update()
	if _source != null and _source.has_signal(&"surfaces_changed"):
		_source.connect(&"surfaces_changed", refresh)
	refresh()
	for row: Dictionary in _canvas.protection.get_sources().values():
		if row.kind in [&"road", &"junction"]:
			_canvas.mark_rect_dirty(row.rect.grow(4.0 * _step))


## A street moves with the junctions at its ends: one more arm or a stroke at the far end can lift
## all of it while its own row stays the same (BM11.8).
func _follow_streets() -> void:
	var heights: StreetHeights = _source.get(&"heights") if is_instance_valid(_source) else null
	if heights == null:
		_streets.clear()
		return
	var now := {}
	for id: StringName in _canvas.protection.get_sources():
		var row: Dictionary = _canvas.protection.get_sources()[id]
		if not row.kind in [&"road", &"junction"]:
			continue
		now[id] = heights.print_of(StringName(String(id).trim_prefix("road:").trim_prefix("node:")), row.kind == &"junction")
		if _streets.get(id, now[id]) != now[id]:
			_invalidate(row.rect)
	_streets = now


func _follow_driveways() -> void:
	var now := {}
	for plan in RoadService.get_curb_plans():
		var at := Vector2(plan.point[0], plan.point[1])
		var out := Vector2(plan.approach[0], plan.approach[1]).normalized() * RAMP_OUT_M
		var half := float(plan.width_m) * 0.5
		now[plan.id] = {"at": at - out, "to": at + out, "half": half,
			"rect": Rect2(at - out, Vector2.ZERO).expand(at + out).grow(half + RAMP_FADE_M)}
	var changed_ramps: Array[Rect2] = []
	for id: String in _ramps:
		if now.get(id) != _ramps[id]:
			changed_ramps.append(_ramps[id].rect)
	for id: String in now:
		if _ramps.get(id) != now[id]:
			changed_ramps.append(now[id].rect)
	_ramps = now
	for area in changed_ramps:
		if _stands_high(area):
			_invalidate(area)


## Whether the ground around a driveway depends on it at all: on level ground nothing is redone.
func _stands_high(area: Rect2) -> bool:
	if not is_instance_valid(_source) or not _source.has_method(&"surface_height_at"):
		return false
	var top := -INF
	var low := INF
	for x in 5:
		for z in 5:
			var p := area.position + area.size * Vector2(x, z) * 0.25
			var street := float(_source.call(&"surface_height_at", p))
			top = maxf(top, street if is_finite(street) else -INF)
			low = minf(low, _canvas.get_height_at(p.x, p.y))
	return top - low > KEEP_M


## 1 at a driveway, 0 away from it.
func _ramp_at(p: Vector2) -> float:
	var share := 0.0
	for ramp: Dictionary in _ramps.values():
		if (ramp.rect as Rect2).has_point(p):
			var away := p.distance_to(Geometry2D.get_closest_point_to_segment(p, ramp.at, ramp.to)) - float(ramp.half)
			share = maxf(share, 1.0 - smoothstep(_step * 0.5, RAMP_FADE_M, away))
	return share


## Read the ribbons in `area` again (default: all) and keep what did not change.
func refresh(area: Variant = null) -> void:
	var step := _canvas.get_quad_spacing()
	var half := _canvas.config.district_size * 0.5
	var areas: Array[Rect2] = []
	if step != _step or half != _half:
		for row: Dictionary in _rows.values():
			areas.append(row["rect"])
		_rows.clear()
		_loose.clear()
		_built.clear()
		_bed.clear()
		_lifts.clear()
		_tops.clear()
		_near.clear()
		_step = step
		_half = half
		area = null
	var place: Rect2 = area if area is Rect2 else Rect2(-Vector2.ONE * half, Vector2.ONE * half * 2.0).grow(1000.0)
	var found := {}
	if is_instance_valid(_source) and _source.has_method(&"get_ribbons"):
		# A little more than asked, so that a row is never missed because of its width.
		for raw: Dictionary in _source.call(&"get_ribbons", place.grow(8.0)):
			var row := read_row(raw)
			if not row.is_empty():
				found[row["print"]] = row
	for stamp: int in _rows.keys():
		var old: Dictionary = _rows[stamp]
		if not found.has(stamp) and place.intersects(old["bounds"], true):
			_index(old, false)
			_rows.erase(stamp)
			areas.append(old["rect"])
	for stamp: int in found:
		if not _rows.has(stamp):
			_rows[stamp] = found[stamp]
			_index(found[stamp], true)
			areas.append(found[stamp]["rect"])
	if areas.is_empty():
		return
	revision += 1
	for changed_area in areas:
		_invalidate(changed_area)
	changed.emit(areas)


## One ribbon as this file uses it, or {} when there is nothing to draw (BM5.5 section 7).
static func read_row(raw: Dictionary) -> Dictionary:
	var line: PackedVector2Array = raw.get("points", PackedVector2Array())
	var halves: PackedFloat32Array = raw.get("half_widths", PackedFloat32Array())
	if line.size() < 2 or halves.size() != line.size():
		return {}
	var surface: StringName = raw.get("surface", &"")
	var offsets: PackedFloat32Array = raw.get("offsets", PackedFloat32Array())
	if offsets.size() != line.size():
		offsets = PackedFloat32Array()
		offsets.resize(line.size())
		offsets.fill(float(PathSurfaces.row(surface).get("offset_m", RoadProfile.CURB_RISE)))
	var level: PackedFloat32Array = raw.get("level_y", PackedFloat32Array())
	if level.size() != line.size():
		level = PackedFloat32Array()
	var kept := _bends(line, halves, offsets, level)
	line = _pick(line, kept)
	halves = _pick(halves, kept)
	offsets = _pick(offsets, kept)
	if not level.is_empty():
		level = _pick(level, kept)
	var row := {"path": StringName(raw.get("path_id", &"")), "piece": StringName(raw.get("piece_id", &"")),
		"surface": surface, "points": line, "halves": halves, "offsets": offsets, "level": level,
		"bridge": bool(raw.get("bridge", false)), "clean": raw.get("edge", &"") == PathSurfaces.EDGE_CLEAN,
		"loose": PathSurfaces.is_drawn_by_terrain(surface), "gravel": surface == PathSurfaces.GRAVEL}
	row["print"] = hash(row)
	var widest := 0.0
	for half in halves:
		widest = maxf(widest, half)
	row["bounds"] = ProtectionMap.bounds_of(line)
	row["rect"] = (row["bounds"] as Rect2).grow(widest + EDGE_REACH)
	return row


## The points a row needs: a ribbon is sampled every half metre, a straight one needs two.
static func _bends(line: PackedVector2Array, halves: PackedFloat32Array, offsets: PackedFloat32Array, level: PackedFloat32Array) -> PackedInt32Array:
	var kept := PackedInt32Array([0])
	for i in range(1, line.size() - 1):
		var from := kept[-1]
		for k in range(from + 1, i + 1):
			var t := line[from].distance_to(line[k]) / maxf(line[from].distance_to(line[i + 1]), 0.0001)
			if line[k].distance_to(line[from].lerp(line[i + 1], t)) > 0.004 \
					or absf(halves[k] - lerpf(halves[from], halves[i + 1], t)) > 0.004 \
					or absf(offsets[k] - lerpf(offsets[from], offsets[i + 1], t)) > 0.0005 \
					or (not level.is_empty() and absf(level[k] - lerpf(level[from], level[i + 1], t)) > 0.002):
				kept.append(i)
				break
	kept.append(line.size() - 1)
	return kept


static func _pick(values: Variant, kept: PackedInt32Array) -> Variant:
	var out: Variant = values.duplicate()
	out.resize(kept.size())
	for i in kept.size():
		out[i] = values[kept[i]]
	return out


## Enter a row in every quad it reaches, or strike it out.
func _index(row: Dictionary, enter: bool) -> void:
	var line: PackedVector2Array = row["points"]
	var halves: PackedFloat32Array = row["halves"]
	var loose: bool = row["loose"] and not row["bridge"]
	var cells := _loose if loose else _built
	var touched := {}
	for i in line.size() - 1:
		var piece := Piece.new(row, i) if enter else null
		var reach := maxf(halves[i], halves[i + 1]) + EDGE_REACH + FINE_CELL
		if row.surface == PathSurfaces.LEGACY:
			reach += 1.75 * _step
		var box := Rect2(line[i], Vector2.ZERO).expand(line[i + 1]).grow(reach)
		var first := quad_of(box.position)
		var last := quad_of(box.end)
		for z in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				var key := Vector2i(x, z)
				if not enter:
					touched[key] = true
				elif _reaches(Rect2(Vector2(key) * _step - Vector2.ONE * _half, Vector2.ONE * _step), line[i], line[i + 1], reach):
					touched[key] = true
					if not cells.has(key):
						cells[key] = [] as Array[Piece]
					cells[key].append(piece)
	for key: Vector2i in touched:
		if not cells.has(key):
			continue
		if enter:
			cells[key].sort_custom(_below)
			continue
		var stamp: int = row["print"]
		cells[key] = cells[key].filter(func(piece: Piece) -> bool: return piece.stamp != stamp)
		if cells[key].is_empty():
			cells.erase(key)


## The order in which paths are laid. Complete, so that it never depends on a list.
static func _below(low: Piece, high: Piece) -> bool:
	if low.path != high.path:
		return PathSurfaces.covers(high.surface, high.path, low.surface, low.path)
	if low.stamp != high.stamp:
		return low.stamp < high.stamp
	return low.index < high.index


static func _reaches(area: Rect2, a: Vector2, b: Vector2, reach: float) -> bool:
	var limit := reach * reach
	for end: Vector2 in [a, b]:
		if end.distance_squared_to(end.clamp(area.position, area.end)) <= limit:
			return true
	var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	for i in 4:
		var corner: Vector2 = corners[i]
		if corner.distance_squared_to(Geometry2D.get_closest_point_to_segment(corner, a, b)) <= limit:
			return true
		if Geometry2D.segment_intersects_segment(a, b, corner, corners[(i + 1) % 4]) != null:
			return true
	return false


func quad_of(point: Vector2) -> Vector2i:
	return Vector2i(((point + Vector2.ONE * _half) / _step).floor())


func get_rows() -> Array:
	return _rows.values()


## Any earth or gravel at all?
func has_loose() -> bool:
	return not _loose.is_empty()


## Half the side of the district, metres.
func get_half() -> float:
	return _half


# --- what stays level ----------------------------------------------------------


func _construction_changed(areas: Array[Rect2]) -> void:
	for area in areas:
		_invalidate(area)
		if _step > 0.0 and not _near.is_empty():
			var region := area.grow(_step * 2.0)
			var first := _bucket(quad_of(region.position))
			var last := _bucket(quad_of(region.end))
			for z in range(first.y, last.y + 1):
				for x in range(first.x, last.x + 1):
					_near.erase(Vector2i(x, z))

	if _loose.is_empty():
		return
	var touched: Array[Rect2] = []
	for area in areas:
		for row: Dictionary in _rows.values():
			if row["loose"] and area.grow(GUARD_M).intersects(row["rect"], true):
				touched.append(area.grow(GUARD_M).intersection(row["rect"]))
	if not touched.is_empty():
		changed.emit(touched)


## Crossfall changes can raise the opposite verge. Only affected street widths
## need rebuilding. A road's provider has refreshed its drape by the next frame.
func ground_changed(area: Rect2) -> void:
	if _step <= 0.0:
		return
	_moved = true
	_invalidate(area, false)
	for row: Dictionary in _canvas.protection.paving_near(area.grow(_step)):
		if not row.bridge and row.kind != &"path":
			_invalidate(area.grow(float(row.get("half", 10.0)) * 2.0 + 2.0).intersection(row.rect))


func _invalidate(area: Rect2, mesh := true) -> void:
	if _step <= 0.0:
		return
	var region := area.grow(4.0 * _step)
	if mesh and is_instance_valid(_source):
		_canvas.mark_rect_dirty(region)
	for cache: Dictionary in [_bed, _lifts, _tops, _guards, _coarse]:
		if cache.is_empty():
			continue
		var spacing := COARSE_CELL if is_same(cache, _coarse) else _step * 0.5 if is_same(cache, _tops) else _step
		var origin := 0.0 if is_same(cache, _coarse) else _half
		var first := Vector2i(((region.position + Vector2.ONE * origin) / spacing).floor())
		var last := Vector2i(((region.end + Vector2.ONE * origin) / spacing).ceil())
		for z in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				cache.erase(Vector2i(x, z))


static func _bucket(key: Vector2i) -> Vector2i:
	return Vector2i((Vector2(key) / BUCKET).floor())


## Raise just the visible lattice. Project to the centre so neither a curb nor
## a driveway ramp can raise the support into the running lanes.
##
## The triangles between the vertices are flat. Where a road dips or a junction ends they would
## stand above it, so both ends of such an edge come down by what is too much (BM11.8).
func bed_vertex(key: Vector2i) -> float:
	if _step <= 0.0 or not is_instance_valid(_source) or not _source.has_method(&"surface_height_at"):
		return 0.0
	if _bed.has(key):
		return _bed[key]
	var lift := _lift_of(key)
	if lift > 0.0 and not _is_even(key):
		var height := _grade_of(key) + lift
		var over := 0.0
		var aside := is_nan(_top_at(key * 2))
		for edge in EDGES:
			if aside and is_nan(_top_at((key + edge) * 2)):
				continue # the whole edge lies beside the road
			var top := _top_at(key * 2 + edge)
			if is_finite(top):
				over = maxf(over, (height + _grade_of(key + edge) + _lift_of(key + edge)) * 0.5 - top + CHORD_GAP)
		lift = maxf(0.0, lift - over)
	_bed[key] = lift
	return lift


func _grade_of(key: Vector2i) -> float:
	return _canvas.get_height_at(key.x * _step - _half, key.y * _step - _half)


## Inside a carriageway without kerb, dip or crest nothing can stand out; most vertices are such.
func _is_even(key: Vector2i) -> bool:
	var top := _top_at(key * 2)
	if is_nan(top):
		return false
	for edge: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
		# Never true with a neighbour beside the road, whose top is NAN.
		if not absf(_top_at((key + edge) * 2) + _top_at((key - edge) * 2) - top * 2.0) < 0.008:
			return false
	return true


func _top_at(half_key: Vector2i) -> float:
	if not _tops.has(half_key):
		_tops[half_key] = float(_source.call(&"surface_height_at", Vector2(half_key) * _step * 0.5 - Vector2.ONE * _half))
	return _tops[half_key]


func _lift_of(key: Vector2i) -> float:
	if _lifts.has(key):
		return _lifts[key]
	var p := Vector2(key) * _step - Vector2.ONE * _half
	var grade := _canvas.get_height_at(p.x, p.y)
	var lift := 0.0
	if grade >= _canvas.config.water_level:
		var shoulder := 1.75 * _step
		var crossing := 0.0 # what junctions ask for
		var street := INF # the lowest carriageway of the streets this vertex lies under
		var beside := INF # the same with their verges
		var stands := 0.0 # how high the highest road near by stands above the grade
		var bucket := _bucket(key)
		if not _near.has(bucket):
			var corner := Vector2(bucket * BUCKET) * _step - Vector2.ONE * _half
			_near[bucket] = _canvas.protection.paving_near(Rect2(corner, Vector2.ONE * BUCKET * _step).grow(shoulder))
		for row: Dictionary in _near[bucket]:
			if not (row.rect as Rect2).grow(shoulder).has_point(p):
				continue
			if row.bridge or row.kind == &"path" or row.get("walk", false):
				continue
			var line: PackedVector2Array = row.line
			var center := Vector2.ZERO
			var outside := INF
			if row.kind == &"junction":
				center = row.center
				outside = 0.0 if Geometry2D.is_point_in_polygon(p, line) else ProtectionMap.edge_distance(line, p, true)
			else:
				for i in range(1, line.size()):
					var q := Geometry2D.get_closest_point_to_segment(p, line[i - 1], line[i])
					var distance := p.distance_to(q) - float(row.half)
					if distance < outside:
						center = q
						outside = distance
			if outside >= shoulder:
				continue
			var top := float(_source.call(&"surface_height_at", center))
			if is_finite(top):
				stands = maxf(stands, top - BED_GAP - grade)
				var blend := 1.0 - smoothstep(0.75 * _step, shoulder, outside)
				if row.kind == &"junction":
					crossing = maxf(crossing, (top - BED_GAP - grade) * blend)
					continue
				lift = maxf(lift, (top - BED_GAP - grade) * blend)
				if outside <= 0.75 * _step:
					beside = minf(beside, top)
				if outside <= 0.0:
					street = minf(street, top)
		# Under a sidewalk the carriageway beside it counts, not the walk, and beside a street
		# its own height, not that of a junction uphill: the ground would fill the kerb and
		# stand in the road next to it (BM11.8).
		if is_finite(beside):
			crossing = minf(crossing, maxf(0.0, beside - BED_GAP - grade))
		lift = maxf(lift, crossing)
		if is_finite(street):
			lift = minf(lift, maxf(0.0, street - BED_GAP - grade))
		if lift > 0.0 and stands > KEEP_M:
			lift *= lerpf(1.0 - smoothstep(KEEP_M, BARE_M, stands), 1.0, _ramp_at(p))
		# Old raised walks have absolute tops, published separately from
		# street bands. Preserve their curb and exclude boardwalks and spans.
		for piece in _built_at(key):
			if piece.surface != PathSurfaces.LEGACY or piece.row.bridge:
				continue
			var levels: PackedFloat32Array = piece.row.level
			if levels.is_empty():
				continue
			var at := _inside(p, piece)
			var top := lerpf(levels[piece.index], levels[piece.index + 1], at.y)
			var blend := 1.0 - smoothstep(0.75 * _step, shoulder, -at.x)
			lift = maxf(lift, (top - RoadProfile.CURB_RISE - BED_GAP - grade) * blend)
	# A higher junction's shoulder must never mask a lower approach.
	if lift > 0.0:
		var local := _top_at(key * 2)
		if is_finite(local):
			lift = minf(lift, maxf(0.0, local - BED_GAP - grade))
	_lifts[key] = lift
	return lift


func _corners(key: Vector2i) -> Vector4:
	return Vector4(bed_vertex(key), bed_vertex(key + Vector2i.RIGHT),
		bed_vertex(key + Vector2i.DOWN), bed_vertex(key + Vector2i.ONE))


static func bed_offset(c: Vector4, f: Vector2) -> float:
	if f.x >= f.y:
		return c.x + f.x * (c.y - c.x) + f.y * (c.w - c.y)
	return c.x + f.y * (c.z - c.x) + f.x * (c.w - c.z)


## Streets, junctions, buildings and old raised walks near a quad.
func _guards_of(quad: Vector2i) -> Array:
	if _guards.has(quad):
		return _guards[quad]
	var area := Rect2(Vector2(quad) * _step - Vector2.ONE * _half, Vector2.ONE * _step).grow(GUARD_M + FINE_CELL)
	var out := []
	for source: Dictionary in _canvas.protection.get_sources().values():
		if source["kind"] in [&"lot", &"path"] or not area.intersects(source["rect"], true) or (source["line"] as PackedVector2Array).is_empty():
			continue
		out.append(source)
	_guards[quad] = out
	return out


## 0 on a street or under a building, 1 from GUARD_M away.
## `under`: on a street begin this far inside its edge and be whole at the edge.
static func _guard(point: Vector2, sources: Array, under: float) -> float:
	var share := 1.0
	for source: Dictionary in sources:
		var line: PackedVector2Array = source["line"]
		var closed: bool = source["kind"] != &"road"
		var away := ProtectionMap.edge_distance(line, point, closed)
		if not closed:
			away -= float(source["half"])
		elif Geometry2D.is_point_in_polygon(point, line):
			return 0.0
		share = minf(share, smoothstep(0.0, GUARD_M, away) if closed or under <= 0.0 else smoothstep(-under, 0.0, away))
	return share


# --- the shape -----------------------------------------------------------------


## Offset of the ground from its grade (x), then the reach into worn earth (y) and into
## gravel (z): metres inside the walkable edge plus EDGE_REACH, 0 where there is none. w is 1
## where the edge is cut clean. Runs on worker threads: it only reads.
static func shape(point: Vector2, loose: Array[Piece], built: Array[Piece], guards: Array, bed := 0.0) -> Vector4:
	var out := Vector4.ZERO
	var best: Piece = null
	var best_inside := 0.0
	var best_t := 0.0
	for piece in loose:
		var from := point - piece.a
		var t := clampf(from.dot(piece.along) * piece.per_length, 0.0, 1.0)
		var away := (from - piece.along * t).length_squared()
		if away >= piece.reach:
			continue
		var inside := piece.half + piece.widening * t - sqrt(away) + EDGE_REACH
		if inside <= 0.0:
			continue
		if best != null and best.path != piece.path:
			out.x = _lay(out.x, best, best_inside, best_t)
			best = null
		if best == null or inside > best_inside:
			best = piece
			best_inside = inside
			best_t = t
		if piece.gravel:
			out.z = maxf(out.z, inside)
		elif inside > out.y:
			out.y = inside
			out.w = 1.0 if piece.clean else 0.0
	if best == null:
		return out
	out.x = _lay(out.x, best, best_inside, best_t)
	# Offsets in a row are relative to raw grade. A positive approach to
	# a sidewalk replaces the bed instead of stacking both heights.
	if out.x > 0.0 and bed > 0.0:
		out.x = maxf(0.0, out.x - bed)
	if out.x != 0.0:
		# The ground comes back up below a slab, before its side.
		for piece in built:
			if piece.on_grade:
				out.x *= 1.0 - smoothstep(-BUILT_EDGE, 0.0, _inside(point, piece).x)
		if not guards.is_empty():
			var share := _guard(point, guards, 0.0)
			if out.x > LIP_M:
				# A way up to a raised sidewalk goes right to its side and ends below its top.
				share = lerpf(share, _guard(point, guards, UNDER_M), smoothstep(LIP_M, LIP_M * 3.0, out.x))
			out.x *= share
	return out


## One path over what lies below it: its own offset where it is whole, a blend in its shoulder.
static func _lay(below: float, piece: Piece, inside: float, t: float) -> float:
	var half := piece.half + piece.widening * t
	var share := PathSurfaces.cross_weight(piece.surface, half + EDGE_REACH - inside, half)
	return lerpf(below, lerpf(piece.offset, piece.next_offset, t), share)


## Metres inside the side of a built path (negative: outside) and the place along the piece.
## It ends square at its ends and is round in its bends.
static func _inside(point: Vector2, piece: Piece) -> Vector2:
	var from := point - piece.a
	var t := from.dot(piece.along) * piece.per_length
	var beyond := 0.0
	if t < 0.0 and piece.first:
		beyond = -t * piece.along.length()
	elif t > 1.0 and piece.last:
		beyond = (t - 1.0) * piece.along.length()
	t = clampf(t, 0.0, 1.0)
	var inside := piece.half + piece.widening * t - (from - piece.along * t).length()
	return Vector2(inside if beyond <= 0.0 else minf(inside, -beyond), t)


## What a worker needs to shape one quad, or an empty array for ordinary ground.
func recipe(quad: Vector2i) -> Array:
	if not _loose.has(quad):
		return []
	return [_loose[quad].duplicate(), _built_at(quad).duplicate(), _guards_of(quad), _corners(quad)]


func _built_at(quad: Vector2i) -> Array[Piece]:
	return _built[quad] if _built.has(quad) else _nothing


func is_refined(quad: Vector2i) -> bool:
	return _loose.has(quad)


## Fine cells along the side of a refined quad.
static func cells_per_quad(step: float) -> int:
	return clampi(roundi(step / FINE_CELL), 2, 16)


## The exact offset of the ground at a place, metres.
func offset_at(point: Vector2) -> float:
	if _step <= 0.0:
		return 0.0
	var quad := quad_of(point)
	var bed := bed_offset(_corners(quad), (point + Vector2.ONE * _half) / _step - Vector2(quad))
	if not _loose.has(quad):
		return bed
	return bed + shape(point, _loose[quad], _built_at(quad), _guards_of(quad), bed).x


## The same as the triangles show it: the fine lattice of ReliefMesh.
func drawn_offset_at(point: Vector2) -> float:
	if _step <= 0.0:
		return 0.0
	var quad := quad_of(point)
	if not _loose.has(quad):
		return offset_at(point)
	var support := _corners(quad)
	var cell := _step / cells_per_quad(_step)
	var fine := (point + Vector2.ONE * _half) / cell
	var low := fine.floor()
	var part := fine - low
	var corners := PackedFloat32Array()
	for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
		var p := (low + corner) * cell - Vector2.ONE * _half
		var bed := bed_offset(support, (low + corner) / cells_per_quad(_step) - Vector2(quad))
		corners.append(bed + shape(p, _loose[quad], _built_at(quad), _guards_of(quad), bed).x)
	if part.x >= part.y:
		return corners[0] + part.x * (corners[1] - corners[0]) + part.y * (corners[3] - corners[1])
	return corners[0] + part.y * (corners[2] - corners[0]) + part.x * (corners[3] - corners[2])


## Whether the ground may step near here: a path, a street with its kerbs, a building. Cheap:
## three lookups once a quad is known.
func is_stepped(point: Vector2) -> bool:
	var quad := quad_of(point)
	return _built.has(quad) or _loose.has(quad) or not _guards_of(quad).is_empty()


## Where a walking citizen's feet are, for the crowd that asks hundreds of times a tick.
## Exact with `near`; else the middle of a COARSE_CELL counts, remembered until a road, a path
## or the ground changes. A street laid in this very frame may be missed until the next.
func crowd_height_at(point: Vector2, near: bool) -> float:
	if _guards_of(quad_of(point)).is_empty():
		var grade := _canvas.get_grade_at(point.x, point.y)
		return grade + offset_at(point) if _rows.is_empty() else _on_paths(point, grade)
	if near:
		return _canvas.get_surface_height_at(point.x, point.y)
	var stamp := RoadService.get_curb_revision()
	if stamp != _coarse_stamp or _coarse.size() > COARSE_LIMIT:
		_coarse_stamp = stamp
		_coarse.clear()
	var cell := Vector2i((point / COARSE_CELL).floor())
	var known: Variant = _coarse.get(cell)
	if known != null:
		return known
	var middle := (Vector2(cell) + Vector2(0.5, 0.5)) * COARSE_CELL
	var height := _canvas.get_surface_height_at(middle.x, middle.y)
	_coarse[cell] = height
	return height


## Where feet stand on ground whose grade is `grade`.
func walk_height_at(point: Vector2, grade: float) -> float:
	var street := NAN
	if is_instance_valid(_source) and _source.has_method(&"surface_height_at"):
		street = float(_source.call(&"surface_height_at", point))
	if not is_nan(street):
		return street
	return grade + offset_at(point) if _rows.is_empty() else _on_paths(point, grade)


func _on_paths(point: Vector2, grade: float) -> float:
	var quad := quad_of(point)
	var height := grade + drawn_offset_at(point)
	var path := &""
	var best := -INF
	# Lowest first: the last path that covers the point is the one on top.
	for piece in _built_at(quad):
		var place := _inside(point, piece)
		if place.x < 0.0:
			continue
		if piece.path != path:
			path = piece.path
			best = -INF
		if place.x > best:
			best = place.x
			var level: PackedFloat32Array = piece.row["level"]
			if level.is_empty():
				height = grade + lerpf(piece.offset, piece.next_offset, place.y)
			else:
				height = lerpf(level[piece.index], level[piece.index + 1], place.y)
	return height


# --- planting ------------------------------------------------------------------


## Whether a path keeps a plant of this reach away. `chance` (0..1) belongs to the plant:
## on a loose surface that is not fully worn some plants stay.
func clears(point: Vector2, reach: float, chance: float) -> bool:
	if _rows.is_empty():
		return false
	var quad := quad_of(point)
	for cells: Dictionary in [_loose, _built]:
		for piece: Piece in cells.get(quad, _nothing):
			if piece.row["bridge"] or not PathSurfaces.has(piece.surface):
				continue
			var cover: Dictionary = Finishes.finish(piece.surface)["cover"]
			var hard := is_same(cells, _built)
			var extra := maxf(cover["extra"], 0.0) if hard else float(cover["extra"])
			if (hard or chance < float(cover["wear"])) and _inside(point, piece).x > -reach - extra:
				return true
	return false


## What GroundCover.set_paths() needs, by path id. A path that changes its width goes in
## pieces: each has one width. Old raised walks are cleared like streets, not here.
func planting() -> Dictionary:
	var out := {}
	for row: Dictionary in _rows.values():
		if row["bridge"] or not PathSurfaces.has(row["surface"]):
			continue
		var cover: Dictionary = Finishes.finish(row["surface"])["cover"]
		# Planting looks at cells, not at the exact line: no tuft through the rim of a slab.
		var spare := 0.0 if row["loose"] else CoverPlanter.RASTER_CELL * 0.5
		# Planting cannot tell a stepping stone from the gap beside it, so hard surfaces are
		# cleared whole. The lawn's colour still shows between the stones.
		var wear: float = cover["wear"] if row["loose"] else 1.0
		var extra := float(cover["extra"]) if row["loose"] else maxf(cover["extra"], 0.0)
		var line: PackedVector2Array = row["points"]
		var halves: PackedFloat32Array = row["halves"]
		if not out.has(row["path"]):
			out[row["path"]] = [] as Array[Dictionary]
		var from := 0
		for i in range(1, line.size()):
			if i < line.size() - 1 and absf(halves[i + 1] - halves[from]) <= 0.05:
				continue
			var half := 0.0
			for k in range(from, i + 1):
				half = maxf(half, halves[k])
			out[row["path"]].append({"points": ProtectionMap.simplify(line.slice(from, i + 1), 0.01),
				"half_width": maxf(half + extra + spare, 0.05), "feather": cover["feather"], "wear": wear})
			from = i
	return out
