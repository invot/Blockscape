class_name SitePrepCalculator
extends RefCounted
## Earthworks analytics for site preparation (skills/02-terrain.md §4).
##
## The grading volume samples a lattice of CELL CENTRES clipped to the
## footprint's AABB at `grading_step()`: 0.5 m normally, doubled only for a site
## that would exceed MAX_SAMPLES cells. So a 10 × 10 m box cut 1 m deep is
## 400 × 0.25 m² × 1 m = 100 m³ exactly instead of the ~110 m³ that inclusive-edge
## sampling produces.
##
## Layout contract with any caller that builds the heights array (see
## lattice_columns/lattice_rows): row-major, row 0 at bounds.position.y,
## columns = round(bounds.size.x / step), rows = round(bounds.size.y / step).

const SAMPLE_STEP := 0.5
const MAX_SAMPLES := 65536
const TARGET_ROUNDING := 0.05


static func lattice_columns(bounds: Rect2, step: float) -> int:
	return maxi(1, int(round(bounds.size.x / step)))


static func lattice_rows(bounds: Rect2, step: float) -> int:
	return maxi(1, int(round(bounds.size.y / step)))


## The lattice step a site of these bounds uses: 0.5 m, doubled while the AABB
## would exceed MAX_SAMPLES cell centres. The bill and the terrain edit both call
## this, so a scaled site still charges exactly the volume it moves.
static func grading_step(bounds: Rect2) -> float:
	var step := SAMPLE_STEP
	while lattice_columns(bounds, step) * lattice_rows(bounds, step) > MAX_SAMPLES:
		step *= 2.0
	return step


## Axis-aligned bounds of a plan polygon. An empty polygon gives a zero rect.
static func bounds_of(footprint: PackedVector2Array) -> Rect2:
	if footprint.is_empty():
		return Rect2()
	var min_point := footprint[0]
	var max_point := footprint[0]
	for point in footprint:
		min_point = Vector2(minf(min_point.x, point.x), minf(min_point.y, point.y))
		max_point = Vector2(maxf(max_point.x, point.x), maxf(max_point.y, point.y))
	return Rect2(min_point, max_point - min_point)


## Cut and fill needed to grade the footprint to target_y.
## -> {"cut_m3": float, "fill_m3": float, "net_m3": float}; net = fill - cut, so a
## positive net means material must be brought in.
static func grading_volume(
	heights: PackedFloat32Array,
	footprint: PackedVector2Array,
	target_y: float,
	cell_area: float
) -> Dictionary:
	var empty := {"cut_m3": 0.0, "fill_m3": 0.0, "net_m3": 0.0}
	if footprint.size() < 3 or cell_area <= 0.0 or heights.is_empty():
		return empty

	var step := sqrt(cell_area)
	var bounds := bounds_of(footprint)
	var columns := lattice_columns(bounds, step)
	var rows := lattice_rows(bounds, step)
	if heights.size() < columns * rows:
		return empty

	var cut := 0.0
	var fill := 0.0
	var index := 0
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			if Geometry2D.is_point_in_polygon(point, footprint):
				var height := heights[index]
				if height > target_y:
					cut += (height - target_y) * cell_area
				else:
					fill += (target_y - height) * cell_area
			index += 1
	return {"cut_m3": cut, "fill_m3": fill, "net_m3": fill - cut}


## Planar mean of the samples inside the footprint, rounded to 5 cm: the design
## rule for a building pad's target height (skills/02 §4).
static func mean_target_height(
	heights: PackedFloat32Array,
	footprint: PackedVector2Array,
	cell_area: float
) -> float:
	if footprint.size() < 3 or cell_area <= 0.0 or heights.is_empty():
		return 0.0

	var step := sqrt(cell_area)
	var bounds := bounds_of(footprint)
	var columns := lattice_columns(bounds, step)
	var rows := lattice_rows(bounds, step)
	if heights.size() < columns * rows:
		return 0.0

	var total := 0.0
	var count := 0
	var index := 0
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			if Geometry2D.is_point_in_polygon(point, footprint):
				total += heights[index]
				count += 1
			index += 1
	if count == 0:
		return 0.0
	return snappedf(total / float(count), TARGET_ROUNDING)


## Heights live in a FORMAT_RF image, so a pad is exactly storable only after its
## target is narrowed to float32. Billing the narrowed target and levelling to it
## makes the charged and moved volumes identical.
static func storage_height(height: float) -> float:
	var narrow := PackedFloat32Array()
	narrow.resize(1)
	narrow[0] = height
	return narrow[0]


## Volume actually moved between two height lattices of the same layout.
## cut = ground removed, fill = ground added; net = fill - cut. With a footprint,
## only samples inside it count, on the same lattice grading_volume() bills with
## this cell_area; without one, every sample counts.
static func moved_volume(
	before_heights: PackedFloat32Array,
	after_heights: PackedFloat32Array,
	cell_area: float,
	footprint: PackedVector2Array = PackedVector2Array()
) -> Dictionary:
	var empty := {"cut_m3": 0.0, "fill_m3": 0.0, "net_m3": 0.0}
	if cell_area <= 0.0 or before_heights.size() != after_heights.size():
		return empty

	var cut := 0.0
	var fill := 0.0
	if footprint.size() < 3:
		for index in before_heights.size():
			var delta := after_heights[index] - before_heights[index]
			if delta > 0.0:
				fill += delta * cell_area
			elif delta < 0.0:
				cut += -delta * cell_area
		return {"cut_m3": cut, "fill_m3": fill, "net_m3": fill - cut}

	var step := sqrt(cell_area)
	var bounds := bounds_of(footprint)
	var columns := lattice_columns(bounds, step)
	var rows := lattice_rows(bounds, step)
	if before_heights.size() < columns * rows:
		return empty
	var index := 0
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			if Geometry2D.is_point_in_polygon(point, footprint):
				var change := after_heights[index] - before_heights[index]
				if change > 0.0:
					fill += change * cell_area
				elif change < 0.0:
					cut += -change * cell_area
			index += 1
	return {"cut_m3": cut, "fill_m3": fill, "net_m3": fill - cut}


## Earthworks are billed on every cubic metre moved, cut or fill, at the single
## rate in TerrainConfig. Nearest cent: fees are integer money.
static func grading_fee_cents(volume: Dictionary) -> int:
	var moved := float(volume.get("cut_m3", 0.0)) + float(volume.get("fill_m3", 0.0))
	if moved <= 0.0:
		return 0
	return int(round(moved * float(TerrainConfig.GRADING_RATE_CENTS_PER_M3)))


## Demolition is billed per square metre of structure footprint clipped by the
## parcel footprint. Each blocker is {"footprint": PackedVector2Array}.
static func demolition_surcharge_cents(
	footprint: PackedVector2Array,
	blockers: Array[Dictionary]
) -> int:
	if footprint.size() < 3 or blockers.is_empty():
		return 0

	var overlap_area := 0.0
	for blocker in blockers:
		var raw: Variant = blocker.get("footprint", null)
		if not (raw is PackedVector2Array):
			continue
		var other: PackedVector2Array = raw
		if other.size() < 3:
			continue
		for piece in Geometry2D.intersect_polygons(footprint, other):
			overlap_area += absf(Geom2D.signed_area(piece))
	if overlap_area <= 0.0:
		return 0
	return int(round(overlap_area * float(TerrainConfig.DEMOLITION_CENTS_PER_M2)))
