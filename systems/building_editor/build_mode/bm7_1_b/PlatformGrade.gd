extends RefCounted
## Build mode BM7.1: levels the ground under decks, porches and patios, so no floor lies
## under the lawn. Only cuts, never fills: on the lower side posts and skirts still reach
## down. Works on copies of the heightmap; only write() changes the district.
##
## A `Place` is the ground round one building: as it was before this building ever cut it,
## with the house's own pad. Place.cut() lowers it for one design and says what that costs
## and what forbids it. The heights before and after stay with the building
## (`blocks["attachment_cut"]`), so taking the platform away or moving the house brings the
## old ground back to the bit. A design in the library has no such record.

const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")

const KEY := "attachment_cut"
## In `attachment_ground`: pieces of old ground behind a retaining edge, see PlatformMesher.
const BANK := "bank"
## Level ground kept free round a floor, metres.
const MARGIN := 0.4
## The lawn lies at least this far below a floor.
const CLEAR := 0.05
## From this height the cut gets a stone edge instead of a grass slope.
const HIGH := 0.35
const BANK_CELL := 0.5
## Smaller steps than this lie open.
const EDGE := 0.12
const EDGE_CENTS_PER_M2 := 14_000
## Metres the ground may go down along a lot line, along the side of a street (its skirt
## reaches 25 cm into the ground), and beside anything else that is built.
const LOT_GIVE := 0.04
const STREET_GIVE := 0.06
const BUILT_GIVE := 0.01
## A path that ends this close to the building or a floor leads there and follows the ground.
const LEADS := 2.5
const NONE := &""
const CORNERS: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
const REASONS := {
	&"lot": "reach past the lot line", &"street": "reach the street", &"path": "undermine a path",
	&"building": "undermine the building beside it", &"pad": "undermine the house",
}


## Rules that Place needs too: a class inside a script can't call the script's own functions.
class Shared:

	## The plan metres a plan carries the heights of.
	static func extent(ground: Dictionary) -> Rect2:
		var step := float(ground["step_m"])
		var columns := int(ground["columns"])
		return Rect2(ground["x_m"], ground["z_m"], (columns - 1) * step, (float(ground["heights"].size()) / columns - 1.0) * step)


	## Whether the heights a plan carries reach over a piece of plan metres.
	static func covers(ground: Dictionary, area: Rect2) -> bool:
		return not ground.is_empty() and extent(ground).encloses(area)


	## A floor the lawn could cover. One that lies on the open ground takes its height from there.
	static func is_floor(shape: Dictionary) -> bool:
		return shape["status"] != AttachmentRules.LOST and shape["type"] != "awning" and shape["kind"] in [AttachmentRules.WALL, AttachmentRules.ATTACHMENT]


	static func rect_of(record: Dictionary) -> Rect2i:
		var row: Array = record["rect"]
		return Rect2i(int(row[0]), int(row[1]), int(row[2]), int(row[3]))


	## The lattice of TerrainService.apply_grading(): {samples, pixels}.
	static func pad_pixels(footprint: PackedVector2Array, canvas: TerrainCanvas) -> Dictionary:
		var bounds := SitePrepCalculator.bounds_of(footprint)
		var step := SitePrepCalculator.grading_step(bounds)
		var last := canvas.get_resolution() - 1
		var samples: Array[Vector2] = []
		var pixels: Dictionary = {}
		for row in SitePrepCalculator.lattice_rows(bounds, step):
			for column in SitePrepCalculator.lattice_columns(bounds, step):
				var point := bounds.position + Vector2((float(column) + 0.5) * step, (float(row) + 0.5) * step)
				if not Geometry2D.is_point_in_polygon(point, footprint):
					continue
				samples.append(point)
				var pixel := Vector2i(canvas.world_to_pixel(point.x, point.y).floor())
				for corner: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
					pixels[(pixel + corner).clamp(Vector2i.ZERO, Vector2i.ONE * last)] = true
		return {"samples": samples, "pixels": pixels}


## The result for one design.
class Cut:
	extends RefCounted
	var place: RefCounted
	var heights := PackedFloat32Array()
	var changed := Rect2i()  ## pixels of the place that differ from the ground without platforms
	## What the building keeps, and the price of the digging. Worked out when somebody asks.
	var record: Dictionary = {}:
		get:
			_sum_up()
			return record
	var cents := 0:
		get:
			_sum_up()
			return cents
	var short: Dictionary = {} ## lattice point -> reason, where the ground had to stay high


	var ground: Dictionary = {} ## the finished ground as a plan carries it, on the raster of the key
	var ground_key := []
	var _summed := false
	var _steps: Array[Dictionary] = []
	var _stepped := false


	func is_flat() -> bool:
		return changed.size == Vector2i.ZERO


	func _sum_up() -> void:
		if _summed:
			return
		_summed = true
		if is_flat():
			return
		var moved := 0.0
		var before: Array[float] = []
		var after: Array[float] = []
		for z in range(changed.position.y, changed.end.y):
			for x in range(changed.position.x, changed.end.x):
				var index: int = z * place.rect.size.x + x
				moved += maxf(0.0, place.paid[index] - heights[index])
				before.append(place.base[index])
				after.append(heights[index])
		cents = SitePrepCalculator.grading_fee_cents({"cut_m3": moved * place.spacing * place.spacing})
		var spot: Vector2i = changed.position + place.rect.position
		record = {"resolution": place.resolution, "rect": [spot.x, spot.y, changed.size.x, changed.size.y], "before": before, "after": after}


	## Squares of BANK_CELL the cut goes through beside the house: [{middle, row}], row as in
	## bank_of(). None when it is low everywhere.
	func steps(plan: BlockPlan) -> Array[Dictionary]:
		if _stepped:
			return _steps
		_stepped = true
		var highest := 0.0
		for z in range(changed.position.y, changed.end.y):
			for x in range(changed.position.x, changed.end.x):
				var index: int = z * place.rect.size.x + x
				highest = maxf(highest, place.base[index] - heights[index])
		if highest < HIGH:
			return _steps
		var there: Rect2 = place.from_pixel * Rect2(changed.position - Vector2i.ONE * place.stride, changed.size + Vector2i.ONE * place.stride * 2)
		var first := Vector2i((there.position / BANK_CELL).floor())
		var last := Vector2i((there.end / BANK_CELL).ceil())
		# Every corner belongs to four squares: look at each once.
		var wide := last.x - first.x + 1
		var drops := PackedFloat32Array()
		var tops := PackedFloat32Array()
		drops.resize(wide * (last.y - first.y + 1))
		tops.resize(drops.size())
		for i in drops.size():
			var corner := Vector2i(first.x + i % wide, first.y + i / wide)
			tops[i] = place.top_at(corner)
			drops[i] = tops[i] - place.drawn(heights, place.to_pixel * (Vector2(corner) * BANK_CELL))
		for z in range(first.y, last.y):
			for x in range(first.x, last.x):
				var i := (z - first.y) * wide + x - first.x
				var step := maxf(maxf(drops[i], drops[i + 1]), maxf(drops[i + wide], drops[i + wide + 1]))
				if step < 0.004:
					continue
				var middle := (Vector2(x, z) + Vector2(0.5, 0.5)) * BANK_CELL
				var cell := plan.cell_at(middle)
				if plan.has(Vector3i(cell.x, 0, cell.y)):
					continue
				var row: Array = [x * BANK_CELL, z * BANK_CELL]
				for k: int in [i, i + 1, i + wide + 1, i + wide]:
					row.append(snappedf(tops[k] - place.at.origin.y, 0.01))
				for k: int in [i, i + 1, i + wide + 1, i + wide]:
					row.append(snappedf(drops[k], 0.01))
				_steps.append({"middle": middle, "row": row, "step": step})
		return _steps


	## World height of the drawn triangles at a plan point.
	func drawn_at(point: Vector2) -> float:
		return place.drawn(heights, place.to_pixel * point)


	## The drawn squares that go down by more than a blade of grass, in plan metres.
	func lowered() -> Array[PackedVector2Array]:
		var out: Array[PackedVector2Array] = []
		var step: int = place.stride
		var width: int = place.rect.size.x
		for z in range(maxi(changed.position.y - step, 0) / step * step, mini(changed.end.y, place.rect.size.y - step), step):
			var from := -1
			for x in range(maxi(changed.position.x - step, 0) / step * step, changed.end.x + step, step):
				var deep := false
				if x < mini(changed.end.x, width - step):
					for corner: int in [z * width + x, z * width + x + step, (z + step) * width + x, (z + step) * width + x + step]:
						deep = deep or place.base[corner] - heights[corner] > 0.05
				if deep and from < 0:
					from = x
				elif not deep and from >= 0:
					out.append(place.from_pixel * PackedVector2Array([Vector2(from, z), Vector2(x, z), Vector2(x, z + step), Vector2(from, z + step)]))
					from = -1
		return out


class Place:
	extends RefCounted
	var at := Transform3D.IDENTITY
	var area := Rect2() ## plan metres it knows
	var resolution := 0
	var rect := Rect2i()
	var origin := Vector2.ZERO
	var spacing := 1.0
	var stride := 1 ## pixels along the side of a drawn square
	var to_pixel := Transform2D.IDENTITY ## plan metres to pixels of `rect`
	var from_pixel := Transform2D.IDENTITY
	var live := PackedFloat32Array()
	var base := PackedFloat32Array() ## without any cut of this building
	var paid := PackedFloat32Array() ## what stands and is paid for: the live ground with the pad
	var pad := PackedByteArray()
	var lot := PackedVector2Array()
	var _built: Array[Dictionary] = []
	var _paths: Array[Dictionary] = []
	var _limits: Dictionary = {}
	var _tops: Dictionary = {}
	var _last: WeakRef = null ## the latest Cut, while somebody still holds it
	var _last_asked := []
	var _grid_key := []
	var _grid_heights: Array[float] = []


	func _init(terrain: Object, p_at: Transform3D, p_area: Rect2, around: Dictionary) -> void:
		at = p_at
		area = p_area
		var canvas := terrain.call("get_canvas") as TerrainCanvas
		resolution = canvas.get_resolution()
		spacing = canvas.get_pixel_spacing()
		var quads := canvas.config.mesh_grid
		stride = (resolution - 1) / quads if (resolution - 1) % quads == 0 else 1
		var ground := _plan_to_world(at)
		var low := Vector2(INF, INF)
		var high := -low
		for corner: Vector2 in [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]:
			var pixel := ground * corner
			pixel = canvas.world_to_pixel(pixel.x, pixel.y)
			low = low.min(pixel)
			high = high.max(pixel)
		# Whole squares of the drawn mesh, one more on every side.
		var last := resolution - 1
		var from := Vector2i((low / stride).floor()) * stride - Vector2i.ONE * stride
		var to := Vector2i((high / stride).ceil()) * stride + Vector2i.ONE * stride
		from = from.clamp(Vector2i.ZERO, Vector2i.ONE * last)
		to = to.clamp(Vector2i.ZERO, Vector2i.ONE * last)
		rect = Rect2i(from, to - from + Vector2i.ONE)
		origin = canvas.pixel_to_world(from.x, from.y)
		to_pixel = Transform2D(ground.x / spacing, ground.y / spacing, (ground.origin - origin) / spacing)
		from_pixel = to_pixel.affine_inverse()
		live = canvas.get_height_region(rect)
		base = live.duplicate()
		pad.resize(live.size())
		_level_pad(around.get("footprint", PackedVector2Array()), float(around.get("pad_y", at.origin.y)), canvas)
		paid = base.duplicate()
		_restore(around.get("record", {}))
		lot = around.get("lot", PackedVector2Array())
		_find_neighbours(canvas, around.get("ignore", []))


	static func _plan_to_world(transform: Transform3D) -> Transform2D:
		return Transform2D(Vector2(transform.basis.x.x, transform.basis.x.z), Vector2(transform.basis.z.x, transform.basis.z.z),
			Vector2(transform.origin.x, transform.origin.z))


	func knows(wanted: Rect2) -> bool:
		return area.encloses(wanted)


	## The pad as TerrainService.apply_grading() levels it, on the copy.
	func _level_pad(footprint: PackedVector2Array, target: float, canvas: TerrainCanvas) -> void:
		if footprint.size() < 3:
			return
		var level := SitePrepCalculator.storage_height(clampf(target, canvas.get_min_height(), canvas.get_max_height()))
		var marks := Shared.pad_pixels(footprint, canvas)
		var moving := false
		for point: Vector2 in marks["samples"]:
			if canvas.get_height_at(point.x, point.y) != level:
				moving = true
				break
		for pixel: Vector2i in marks["pixels"]:
			if rect.has_point(pixel):
				var index := (pixel.y - rect.position.y) * rect.size.x + pixel.x - rect.position.x
				pad[index] = 1
				if moving:
					base[index] = level


	## The ground as it was before this building's own cut. Pixels someone changed since stay.
	func _restore(record: Dictionary) -> void:
		if int(record.get("resolution", 0)) != resolution:
			return
		var old := Shared.rect_of(record)
		var shared := old.intersection(rect)
		for z in range(shared.position.y, shared.end.y):
			for x in range(shared.position.x, shared.end.x):
				var there := (z - old.position.y) * old.size.x + x - old.position.x
				var here := (z - rect.position.y) * rect.size.x + x - rect.position.x
				if pad[here] == 0 and live[here] == float(record["after"][there]):
					base[here] = record["before"][there]


	func _find_neighbours(canvas: TerrainCanvas, ignored: Array) -> void:
		canvas.protection.update()
		var near := Rect2(origin, Vector2(rect.size - Vector2i.ONE) * spacing).grow(3.0)
		var sources := canvas.protection.get_sources()
		for id: StringName in sources:
			var source: Dictionary = sources[id]
			var line: PackedVector2Array = source["line"]
			if source["kind"] == &"lot" or line.is_empty() or not near.intersects(source["rect"], true):
				continue
			var name := StringName(String(id).get_slice(":", 1))
			var row := {"line": line, "closed": true, "half": 0.0, "code": &"street"}
			match source["kind"]:
				&"building":
					if name in ignored:
						continue
					# Its own pad reaches a little further than its walls.
					row.merge({"code": &"building", "half": spacing * 1.5}, true)
				&"road", &"path":
					row.merge({"closed": false, "half": source["half"]}, true)
					var segment := RoadService.get_segment(name)
					if source["kind"] == &"path" or (segment != null and segment.profile != null and segment.profile.is_path()):
						row["code"] = &"path"
						_paths.append(row)
						continue
			_built.append(row)


	# --- heights --------------------------------------------------------------


	## Between the pixels, as TerrainCanvas.get_height_at().
	func height(values: PackedFloat32Array, pixel: Vector2) -> float:
		var p := pixel.clamp(Vector2.ZERO, Vector2(rect.size - Vector2i.ONE))
		var x := mini(int(p.x), rect.size.x - 2)
		var z := mini(int(p.y), rect.size.y - 2)
		var i := z * rect.size.x + x
		return lerpf(lerpf(values[i], values[i + 1], p.x - x), lerpf(values[i + rect.size.x], values[i + rect.size.x + 1], p.x - x), p.y - z)


	## On the triangles, as TerrainCanvas.get_grade_at().
	func drawn(values: PackedFloat32Array, pixel: Vector2) -> float:
		if stride == 1:
			return height(values, pixel)
		var p := pixel.clamp(Vector2.ZERO, Vector2(rect.size - Vector2i.ONE)) / stride
		var x := mini(int(p.x), (rect.size.x - 1) / stride - 1)
		var z := mini(int(p.y), (rect.size.y - 1) / stride - 1)
		var u := p.x - x
		var v := p.y - z
		var i := (z * rect.size.x + x) * stride
		var a := values[i]
		var c := values[i + (rect.size.x + 1) * stride]
		if u >= v:
			var d := values[i + stride]
			return a + u * (d - a) + v * (c - d)
		var b := values[i + rect.size.x * stride]
		return a + v * (b - a) + u * (c - b)


	## World height of the ground without the cut at a corner of the BANK_CELL raster.
	func top_at(corner: Vector2i) -> float:
		if not _tops.has(corner):
			_tops[corner] = drawn(base, to_pixel * (Vector2(corner) * BANK_CELL))
		return _tops[corner]


	## The heights as a plan carries them, on the raster it already has when that is big enough.
	func grid(done: Cut, wanted: Rect2, kept: Dictionary) -> Dictionary:
		var values := done.heights
		var changed := done.changed
		var from := Vector2.ZERO
		var step := 0.5
		var columns := 0
		var rows := 0
		if Shared.covers(kept, wanted):
			from = Vector2(kept["x_m"], kept["z_m"])
			step = kept["step_m"]
			columns = kept["columns"]
			rows = (kept["heights"] as Array).size() / columns
		else:
			var frame := AttachmentRules.make_ground(wanted.grow(3.0), func(_point: Vector2) -> float: return 0.0)
			from = Vector2(frame["x_m"], frame["z_m"])
			step = frame["step_m"]
			columns = frame["columns"]
			rows = (frame["heights"] as Array).size() / columns
		var key := [from, step, columns, rows]
		if key != _grid_key:
			_grid_key = key
			_grid_heights = []
			_grid_heights.resize(columns * rows)
			_sample(_grid_heights, base, from, step, columns, Rect2i(0, 0, columns, rows))
		if done.ground_key == key:
			return done.ground
		var heights := _grid_heights
		if changed.size != Vector2i.ZERO:
			heights = _grid_heights.duplicate()
			var there := (from_pixel * Rect2(changed.position - Vector2i.ONE, changed.size + Vector2i.ONE))
			var first := Vector2i(((there.position - from) / step).floor()).clamp(Vector2i.ZERO, Vector2i(columns, rows))
			var last := Vector2i(((there.end - from) / step).ceil() + Vector2.ONE).clamp(Vector2i.ZERO, Vector2i(columns, rows))
			_sample(heights, values, from, step, columns, Rect2i(first, last - first))
		var out := {}
		if heights.max() >= 0.015 or heights.min() <= -0.015:
			out = {"x_m": from.x, "z_m": from.y, "step_m": step, "columns": columns, "heights": heights}
		done.ground_key = key
		done.ground = out
		return out


	func _sample(out: Array[float], values: PackedFloat32Array, from: Vector2, step: float, columns: int, cells: Rect2i) -> void:
		for z in range(cells.position.y, cells.end.y):
			for x in range(cells.position.x, cells.end.x):
				# Rounded twice: the builder and the quote come here with a hair's difference.
				out[z * columns + x] = snappedf(snappedf(height(values, to_pixel * (from + Vector2(x, z) * step)) - at.origin.y, 0.0005), AttachmentRules.SNAP_M)


	# --- the cut --------------------------------------------------------------


	func cut(plan: BlockPlan) -> Cut:
		var width := rect.size.x
		var wanted := _wanted(plan)
		var leading: Array[Dictionary] = []
		if not _paths.is_empty() and not wanted.is_empty():
			leading = _strange_paths(plan)
		# A drag asks again for every move, and most moves end in the same squares.
		var latest := _last.get_ref() as Cut if _last != null else null
		if latest != null and _last_asked == [wanted, leading.size()]:
			return latest
		var out := Cut.new()
		out.place = self
		out.heights = base.duplicate()
		_last = weakref(out)
		_last_asked = [wanted, leading.size()]
		var low := Vector2i(1 << 20, 1 << 20)
		var high := -low
		var lowered: Array[Vector2i] = []
		for point: Vector2i in wanted:
			var index := point.y * width + point.x
			var drop: float = base[index] - float(wanted[point])
			if drop <= 0.0:
				continue
			if pad[index] != 0:
				out.short[point] = &"pad"
				continue
			var limit: Array = _limits.get(point, [])
			if limit.is_empty():
				limit = _limit(point, _built, lot)
				_limits[point] = limit
			if not leading.is_empty():
				var other := _limit(point, leading, PackedVector2Array())
				if other[0] < limit[0]:
					limit = other
			# What this building cut before stays allowed.
			var most := maxf(limit[0], base[index] - live[index])
			if most < drop - 0.001:
				out.short[point] = limit[1]
				drop = most
				if drop < 0.005:
					continue
			out.heights[index] = base[index] - drop
			lowered.append(point)
			low = low.min(point - Vector2i.ONE * (stride - 1))
			high = high.max(point + Vector2i.ONE * (stride - 1))
		if lowered.is_empty():
			return out
		low = low.clamp(Vector2i.ZERO, rect.size - Vector2i.ONE)
		high = high.clamp(Vector2i.ZERO, rect.size - Vector2i.ONE)
		out.changed = Rect2i(low, high - low + Vector2i.ONE)
		if stride > 1:
			# Pixels between the points of the mesh go down with its triangles.
			for z in range(low.y, high.y + 1):
				for x in range(low.x, high.x + 1):
					var index := z * width + x
					if pad[index] == 0 and (x % stride != 0 or z % stride != 0):
						out.heights[index] = minf(base[index], drawn(out.heights, Vector2(x, z)))
		return out


	## {lattice point: world height it must not exceed} for every floor near the ground.
	func _wanted(plan: BlockPlan) -> Dictionary:
		var out: Dictionary = {}
		var most := (rect.size - Vector2i.ONE) / stride
		# Half the side of a drawn square, seen from the plan and from the map.
		var side := absf(from_pixel.x.x) + absf(from_pixel.y.x)
		var reach := Vector2.ONE * side * stride * 0.5
		for shape in plan.platforms_placed():
			if not Shared.is_floor(shape):
				continue
			var tiers := int(shape["tiers"])
			# Lower levels as they come out once the ground is level.
			var drop := clampf((float(shape["y"]) - 0.06) / (tiers - 1), 0.05, Layout.TIER_DROP) if tiers > 1 else 0.0
			for piece in Layout.pieces(shape):
				var top: float = float(shape["y"]) - drop * int(piece["tier"]) - CLEAR
				if int(shape["level"]) == 0:
					top = minf(top, 0.0)
				var cap := SitePrepCalculator.storage_height(at.origin.y + top)
				var room := (piece["rect"] as Rect2).grow(MARGIN)
				var there := to_pixel * room
				var first := Vector2i((there.position / stride).floor()).clamp(Vector2i.ZERO, most)
				var last := Vector2i((there.end / stride).ceil()).clamp(Vector2i.ZERO, most)
				for z in range(first.y, last.y):
					for x in range(first.x, last.x):
						var middle := from_pixel * ((Vector2(x, z) + Vector2(0.5, 0.5)) * stride)
						if not room.grow_individual(reach.x, reach.y, reach.x, reach.y).has_point(middle):
							continue
						for corner: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
							var point := (Vector2i(x, z) + corner) * stride
							out[point] = minf(out.get(point, INF), cap)
		return out


	## [how far the ground may go down here, what forbids more].
	func _limit(point: Vector2i, rows: Array[Dictionary], outline: PackedVector2Array) -> Array:
		var spot := origin + Vector2(point) * spacing
		var most := INF
		var code := NONE
		for row in rows:
			var part := _pull(spot, row["line"], row["closed"], row["half"])
			if row["closed"] and Geometry2D.is_point_in_polygon(spot, row["line"]):
				part = 1.0
			var give := STREET_GIVE if row["code"] == &"street" else BUILT_GIVE
			if part > 0.0 and give / part < most:
				most = give / part
				code = row["code"]
		if outline.size() >= 3:
			var part := _pull(spot, outline, true, 0.0) if Geometry2D.is_point_in_polygon(spot, outline) else 1.0
			if part > 0.0 and LOT_GIVE / part < most:
				most = LOT_GIVE / part
				code = &"lot"
		return [most, code]


	## The part of a drop at a point of the drawn mesh that arrives at a line `half` metres
	## wide to each side: the triangles round the point carry it, less and less outwards.
	func _pull(spot: Vector2, line: PackedVector2Array, closed: bool, half: float) -> float:
		var out := 0.0
		var side := stride * spacing
		for i in line.size() if closed else line.size() - 1:
			var a := line[i]
			var b := line[(i + 1) % line.size()]
			var near := Geometry2D.get_closest_point_to_segment(spot, a, b)
			if near.distance_to(spot) >= half + side * sqrt(2.0):
				continue
			var way := (b - a).normalized()
			for k in range(-12, 13):
				var on := Geometry2D.get_closest_point_to_segment(near + way * k * side * 0.12, a, b)
				var away := spot - on
				var gap := maxf(away.length() - half, 0.0)
				away = away.normalized() * gap / side
				out = maxf(out, 1.0 - maxf(maxf(absf(away.x), absf(away.y)), absf(away.x - away.y)))
		return out


	## The paths that only pass by. One that leads here follows the ground.
	func _strange_paths(plan: BlockPlan) -> Array[Dictionary]:
		var rooms: Array[Rect2] = [plan.bounds().grow(LEADS)]
		for shape in plan.platforms_placed():
			if Shared.is_floor(shape):
				for piece in Layout.pieces(shape):
					rooms.append((piece["rect"] as Rect2).grow(LEADS))
		var out: Array[Dictionary] = []
		for row in _paths:
			var line: PackedVector2Array = row["line"]
			var here := [line[0], line[-1]].any(func(end: Vector2) -> bool:
				var spot := from_pixel * ((end - origin) / spacing)
				return rooms.any(func(room: Rect2) -> bool: return room.has_point(spot)))
			if not here:
				out.append(row)
		return out


# --- shared rules -------------------------------------------------------------


static func can_cut(terrain: Object) -> bool:
	return terrain != null and terrain.has_method("write_height_patch") and terrain.has_method("undo_height_patch") \
		and terrain.has_method("get_canvas") and terrain.call("get_canvas") is TerrainCanvas


## What the building's platforms did to the ground, or {}.
static func record_of(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint == null or not blueprint.blocks.get(KEY) is Dictionary:
		return {}
	var record: Dictionary = blueprint.blocks[KEY]
	var row: Variant = record.get("rect")
	if not (row is Array and row.size() == 4 and record.get("before") is Array and record.get("after") is Array):
		return {}
	var size: int = int(row[2]) * int(row[3])
	return record if size > 0 and record["before"].size() == size and record["after"].size() == size else {}


## A design asks for new ground when this differs from the standing building's: its platforms
## or its outline changed. Until then the building keeps what it stands on.
static func shape_key(plan: BlockPlan) -> Array:
	if plan == null:
		return []
	var size := 0.0
	var bounds := Rect2()
	for cell: Vector3i in plan.cells:
		if cell.y == 0:
			var room := plan.rect_of(cell.x, cell.z)
			bounds = room if size == 0.0 else bounds.merge(room)
			size += room.get_area()
	# A trellis never has the ground levelled for it.
	var rows := plan.attachments.filter(func(row: Variant) -> bool: return not (row is Dictionary and str((row as Dictionary).get("type", "")) == "trellis"))
	rows = rows.map(func(row: Variant) -> Variant:
		if not row is Dictionary:
			return row
		var bare: Dictionary = (row as Dictionary).duplicate()
		bare.erase("finishes")
		return bare)
	return [rows, bounds.position.snapped(Vector2.ONE * 0.01), bounds.size.snapped(Vector2.ONE * 0.01), snappedf(size, 0.01)]


## The plan metres a Place has to know so that lay() can fill the plan's raster.
static func room_for(plan: BlockPlan, wanted: Rect2) -> Rect2:
	var out := wanted.grow(4.0)
	return out if plan.attachment_ground.is_empty() else out.merge(Shared.extent(plan.attachment_ground))


## Give the plan the finished ground and the edge behind it. Returns the cut.
static func lay(plan: BlockPlan, place: Place, wanted: Rect2) -> Cut:
	var out := place.cut(plan)
	var ground := place.grid(out, wanted, plan.attachment_ground)
	var carried := plan.attachment_ground.duplicate()
	carried.erase(BANK)
	if carried != ground:
		plan.attachment_ground = ground
		plan.place_platforms()
	elif plan.attachment_ground.has(BANK):
		plan.attachment_ground = carried
	var bank := bank_of(plan, out)
	if not bank.is_empty():
		plan.attachment_ground = plan.attachment_ground.duplicate()
		plan.attachment_ground[BANK] = bank
	return out


# --- the retaining edge -------------------------------------------------------


## Where the cut is high the old ground stays in place behind a stone edge: squares of
## BANK_CELL as [x, z, four heights, four depths of the cut], clockwise from the corner at x, z. The way down stays open.
static func bank_of(plan: BlockPlan, done: Cut) -> Array:
	var out: Array = []
	if done.is_flat():
		return out
	var steps := done.steps(plan)
	if steps.is_empty():
		return out
	var closed: Array[Rect2] = []
	for shape in plan.platforms():
		if not Shared.is_floor(shape):
			continue
		for piece in Layout.pieces(shape):
			closed.append((piece["rect"] as Rect2).grow(MARGIN))
		var access: Dictionary = shape["access"]
		if access.has("edge"):
			# Steps, a ramp or only an opening: straight on to the lawn.
			var from := Layout.edge_point(access["edge"], access["at"])
			var way := Rect2(from, Vector2.ZERO).grow(float(access["width"]) * 0.5 + 0.3)
			if access.has("area"):
				way = way.merge((access["area"] as Rect2).grow(0.3))
			closed.append(way.merge(Rect2(way.position + Vector2(BlockPlan.DIRS[int(access["edge"]["dir"])]) * 5.0, way.size)))
	var highest := 0.0
	for cell in steps:
		var middle: Vector2 = cell["middle"]
		if closed.any(func(room: Rect2) -> bool: return room.has_point(middle)):
			continue
		highest = maxf(highest, cell["step"])
		out.append(cell["row"])
	return out if highest >= HIGH else []


## The open sides of a bank: [{dir, a, b, top_a, top_b, low, area}], plan metres.
static func bank_edges(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Array = plan.attachment_ground.get(BANK, []) if plan.attachment_ground.get(BANK, []) is Array else []
	var taken: Dictionary = {}
	for row: Array in rows:
		taken[Vector2i((Vector2(row[0], row[1]) / BANK_CELL).round())] = true
	for row: Array in rows:
		var cell := Vector2i((Vector2(row[0], row[1]) / BANK_CELL).round())
		for dir in 4:
			var next := cell + BlockPlan.DIRS[dir]
			var beyond := plan.cell_at((Vector2(next) + Vector2(0.5, 0.5)) * BANK_CELL)
			if taken.has(next) or plan.has(Vector3i(beyond.x, 0, beyond.y)):
				continue
			var a := (Vector2(cell) + CORNERS[dir]) * BANK_CELL
			var b := (Vector2(cell) + CORNERS[(dir + 1) % 4]) * BANK_CELL
			var top_a := float(row[2 + dir])
			var top_b := float(row[2 + (dir + 1) % 4])
			var drop_a := float(row[6 + dir])
			var drop_b := float(row[6 + (dir + 1) % 4])
			if maxf(drop_a, drop_b) > EDGE:
				out.append({"dir": dir, "a": a, "b": b, "top_a": top_a, "top_b": top_b, "low": minf(top_a - drop_a, top_b - drop_b),
					"area": (drop_a + drop_b) * 0.5 * BANK_CELL})
	return out


static func bank_cents(plan: BlockPlan) -> int:
	var size := 0.0
	if plan != null and not plan.attachment_ground.is_empty():
		for edge in bank_edges(plan):
			size += float(edge["area"])
	return roundi(size * EDGE_CENTS_PER_M2)


# --- what forbids it ----------------------------------------------------------


## One blocking issue for each floor the lawn would still cover.
static func issues_of(plan: BlockPlan, done: Cut) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if done == null or done.short.is_empty():
		return out
	var place := done.place as Place
	for shape in plan.platforms():
		if not Shared.is_floor(shape):
			continue
		var code := NONE
		var short := 0.0
		for piece in Layout.pieces(shape):
			var room := (piece["rect"] as Rect2).grow(-0.02)
			var top := Layout.tier_y(shape, piece["tier"]) + place.at.origin.y
			var count := Vector2i((room.size / 0.3).ceil()).max(Vector2i.ONE)
			for i in (count.x + 1) * (count.y + 1):
				var point := room.position + room.size * Vector2(i % (count.x + 1), i / (count.x + 1)) / Vector2(count)
				var over := done.drawn_at(point) - top
				if over <= -0.005:
					continue
				short = maxf(short, over)
				var low := Vector2i((place.to_pixel * point / place.stride).floor())
				for corner: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
					var why: StringName = done.short.get((low + corner) * place.stride, NONE)
					if why != NONE and (code == NONE or code == &"pad"):
						code = why
				if code != NONE and code != &"pad":
					break
			if code != NONE and code != &"pad":
				break
		if code == NONE:
			continue
		var name := str(shape["label"]).to_lower()
		var rises := Layout.can_rise(shape, short)
		var remedy := "Raise the floor, make it smaller, or move it." if rises else "Make it smaller or move it."
		if code == &"pad" and rises:
			remedy = "Raise the floor."
		out.append({"code": &"ground_cut", "severity": AttachmentRules.BLOCKING, "target": shape["id"],
			"reason": "The lawn is higher than the floor of the %s, and levelling it would %s." % [name, REASONS[code]],
			"remedy": remedy})
	return out


# --- the district -------------------------------------------------------------


## Put the ground of `old` back and cut that of `new`, after the house's pad. Returns tokens
## for unwrite(). Only pixels that still hold what was known change.
static func write(terrain: Object, old: Dictionary, new: Dictionary, footprint: PackedVector2Array) -> Array:
	var out: Array = []
	if old == new or not can_cut(terrain):
		return out
	var canvas := terrain.call("get_canvas") as TerrainCanvas
	var pad: Dictionary = Shared.pad_pixels(footprint, canvas)["pixels"] if footprint.size() >= 3 else {}
	for step: Array in [[old, "after", "before"], [new, "before", "after"]]:
		var record: Dictionary = step[0]
		if record.is_empty() or int(record["resolution"]) != canvas.get_resolution():
			continue
		var rect := Shared.rect_of(record)
		var values := canvas.get_height_region(rect)
		if values.size() != rect.get_area():
			continue
		for i in values.size():
			if values[i] == float(record[step[1]][i]) and not pad.has(rect.position + Vector2i(i % rect.size.x, i / rect.size.x)):
				values[i] = record[step[2]][i]
		var token: Variant = terrain.call("write_height_patch", {"rect": rect}, values)
		if token != null:
			out.append(token)
	return out


static func unwrite(terrain: Object, tokens: Array) -> void:
	for i in range(tokens.size() - 1, -1, -1):
		terrain.call("undo_height_patch", tokens[i])
	tokens.clear()
