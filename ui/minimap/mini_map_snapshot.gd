class_name MiniMapSnapshot
extends RefCounted
## World-space data for one minimap frame (P1.5 item 3, skill 07 §7).
##
## Everything here is in metres, not pixels: the view maps it with its own 76 px
## rectangle, so the snapshot is testable without a Control or a draw pass.
## Null services produce an empty snapshot — never an error.

const CONTOUR_INTERVAL := 5.0
const CONTOUR_STEP := 10.0

var bounds := Rect2()
## {"id": StringName, "polygon": PackedVector2Array, "color": Color, "zone": StringName}
var parcels: Array[Dictionary] = []
var roads: Array[Dictionary] = []  ## {"a": Vector2, "b": Vector2}
var contours := PackedVector2Array()  ## segment pairs, world space
var frustum := PackedVector2Array()  ## camera quad on Y = 0, world space
## Set by the view from SelectionService; the render model turns these into outlines.
var hovered_id := &""
var selected_id := &""


## Read the live district through the services/facades the HUD is allowed to use.
static func gather(
	bounds_rect: Rect2, cached_contours: PackedVector2Array = PackedVector2Array()
) -> MiniMapSnapshot:
	return build(bounds_rect, WorldRead.parcels(), WorldRead.road_segments(), cached_contours)


## Explicit form, for tests and for a caller that already has the arrays.
static func build(
	bounds_rect: Rect2,
	parcel_list: Array,
	segments: Array,
	contour_segments: PackedVector2Array = PackedVector2Array()
) -> MiniMapSnapshot:
	var snapshot := MiniMapSnapshot.new()
	snapshot.bounds = bounds_rect
	for parcel in parcel_list:
		var polygon := WorldRead.parcel_polygon(parcel)
		if polygon.size() < 3:
			continue
		var zone := WorldRead.parcel_zone(parcel)
		var color := WorldRead.zone_color(zone)
		color.a = 0.7
		snapshot.parcels.append({
			"id": WorldRead.parcel_id(parcel),
			"polygon": polygon,
			"color": color,
			"zone": zone,
		})
	for segment in segments:
		var line := WorldRead.segment_polyline(segment)
		for i in range(0, line.size() - 1):
			snapshot.roads.append({"a": line[i], "b": line[i + 1]})
	snapshot.contours = contour_segments
	return snapshot


func is_empty() -> bool:
	return parcels.is_empty() and roads.is_empty() and contours.is_empty() and frustum.is_empty()


func get_parcel_count() -> int:
	return parcels.size()


func get_road_count() -> int:
	return roads.size()


func get_contour_segment_count() -> int:
	return contours.size() / 2


## The snapshot entry for a parcel id, or {} when that lot is not on the map.
func parcel_entry(parcel_id: StringName) -> Dictionary:
	if parcel_id == &"":
		return {}
	for entry in parcels:
		if StringName(entry.get("id", &"")) == parcel_id:
			return entry
	return {}


func get_parcel_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in parcels:
		var parcel_id := StringName(entry.get("id", &""))
		if parcel_id != &"":
			out.append(parcel_id)
	return out


# --- terrain contours -------------------------------------------------------

## 5 m contours from TerrainService's 10 m height grid, cached by the caller on
## TerrainService.get_revision(). A flat district returns no levels, so nothing is
## drawn and nothing is logged.
static func contours_from_terrain(
	bounds_rect: Rect2, step: float = CONTOUR_STEP, interval: float = CONTOUR_INTERVAL
) -> PackedVector2Array:
	if step <= 0.0 or interval <= 0.0:
		return PackedVector2Array()
	if not is_instance_valid(TerrainService) or not TerrainService.has_method("sample_height_grid"):
		return PackedVector2Array()
	var samples := TerrainService.sample_height_grid(bounds_rect, step)
	var columns := int(floor(maxf(bounds_rect.size.x, 0.0) / step)) + 1
	var rows := int(floor(maxf(bounds_rect.size.y, 0.0) / step)) + 1
	if samples.size() < columns * rows:
		return PackedVector2Array()
	return contours_from_grid(samples, columns, rows, bounds_rect, step, interval)


## Marching squares over a row-major grid, emitting segment pairs in world space.
## Cells with four crossings (a saddle) pair their edge hits in edge order; the
## minimap is 76 px wide and the ambiguity is below one pixel.
static func contours_from_grid(
	samples: PackedFloat32Array,
	columns: int,
	rows: int,
	bounds_rect: Rect2,
	step: float,
	interval: float
) -> PackedVector2Array:
	var out := PackedVector2Array()
	if columns < 2 or rows < 2 or samples.size() < columns * rows:
		return out
	var minimum := INF
	var maximum := -INF
	for i in columns * rows:
		minimum = minf(minimum, samples[i])
		maximum = maxf(maximum, samples[i])
	if maximum - minimum < 0.001:
		return out

	var levels: Array[float] = []
	var level := ceilf(minimum / interval) * interval
	while level < maximum - 0.0001:
		if level > minimum + 0.0001:
			levels.append(level)
		level += interval

	for height in levels:
		for row in rows - 1:
			for column in columns - 1:
				var index := row * columns + column
				var h00 := samples[index]
				var h10 := samples[index + 1]
				var h01 := samples[index + columns]
				var h11 := samples[index + columns + 1]
				var p00 := bounds_rect.position + Vector2(column * step, row * step)
				var p10 := p00 + Vector2(step, 0.0)
				var p01 := p00 + Vector2(0.0, step)
				var p11 := p00 + Vector2(step, step)

				var hits: Array[Vector2] = []
				var hit := _edge_crossing(h00, h10, p00, p10, height)
				if hit != Vector2.INF:
					hits.append(hit)
				hit = _edge_crossing(h10, h11, p10, p11, height)
				if hit != Vector2.INF:
					hits.append(hit)
				hit = _edge_crossing(h11, h01, p11, p01, height)
				if hit != Vector2.INF:
					hits.append(hit)
				hit = _edge_crossing(h01, h00, p01, p00, height)
				if hit != Vector2.INF:
					hits.append(hit)

				if hits.size() == 2:
					out.append(hits[0])
					out.append(hits[1])
				elif hits.size() == 4:
					out.append(hits[0])
					out.append(hits[1])
					out.append(hits[2])
					out.append(hits[3])
	return out


static func _edge_crossing(
	h_a: float, h_b: float, p_a: Vector2, p_b: Vector2, level: float
) -> Vector2:
	var above_a := h_a > level
	var above_b := h_b > level
	if above_a == above_b:
		return Vector2.INF
	var t := (level - h_a) / (h_b - h_a)
	return p_a.lerp(p_b, clampf(t, 0.0, 1.0))
