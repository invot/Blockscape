class_name RoadProfile
extends Resource
## A road cross-section: lane counts, lane width, parking, median, sidewalks and a
## price in integer cents per metre. Money is never a float (ADR-008).
##
## This file is the single source of truth for the band table: the mesh builder
## extrudes get_bands(), the shader receives get_divider_offsets(), and the lot tools
## read get_total_width()/get_sidewalk_width(). skills/03-roads-geometry.md §3.
##
## Bands run left to right in plan space. "Left" is the -lateral side of the travel
## direction; the mesh builder's right vector is tangent x UP, so a band at a larger
## offset sits on the right of the road.

## ALLEY is appended: a shared carriageway with no sidewalk, parking, median or paint (CP2.3).
enum Kind { STREET, WALKWAY, BIKE, ALLEY }
enum Parking { NONE, PARALLEL, ANGLED }
enum Median { NONE, PAINTED, RAISED, PLANTED }
enum Surface { ASPHALT, SIDEWALK, MARKINGS }

const CURB_RISE := 0.15
const MEDIAN_RISE := 0.20
const PAINT_LIFT := 0.0
const PARALLEL_PARKING_WIDTH := 2.4
const ANGLED_PARKING_WIDTH := 4.8
const LANE_COUNT_MIN := 1
const LANE_COUNT_MAX := 3
const LANE_WIDTH_MIN := 2.8
const LANE_WIDTH_MAX := 4.0
const SIDEWALK_MIN := 0.0
const SIDEWALK_MAX := 6.0
const MEDIAN_WIDTH_MAX := 6.0
const MIN_TOTAL_WIDTH := 0.5
## Three shared alleys including curbs. Applies to new construction, not legacy saves.
const MAX_STREET_WIDTH := 3.0 * 5.6

## Cents per square metre of finished surface. The price is derived, so editing a
## cross-section re-prices the draft live (P1.2 §5b).
const ASPHALT_CENTS_PER_M2 := 220
const SIDEWALK_CENTS_PER_M2 := 380
const MEDIAN_CENTS_PER_M2 := 300

@export var profile_id: StringName = &"street"
@export var display_name: String = "Street"
@export var kind: Kind = Kind.STREET
@export_range(1, 3) var lane_fwd: int = 1
@export_range(1, 3) var lane_back: int = 1
@export_range(2.8, 4.0, 0.05) var lane_width: float = 3.4
@export_range(0.0, 6.0, 0.1) var sidewalk_l: float = 2.0
@export_range(0.0, 6.0, 0.1) var sidewalk_r: float = 2.0
@export var parking_l: Parking = Parking.PARALLEL
@export var parking_r: Parking = Parking.PARALLEL
@export var median_type: Median = Median.NONE
@export_range(0.0, 6.0, 0.1) var median_width: float = 0.0
## Integer cents per metre of centreline. recompute_cost() keeps it in step with the
## cross-section; `length_m * cost_per_meter_cents` is the money the command charges.
@export var cost_per_meter_cents: int = 0
## Paths only (CR-099): an id from PathSurfaces and its edge. Empty = a path from before
## Wave 5, which keeps its look, height and price.
@export var surface: StringName = &""
@export var edge: StringName = &""
## Wave 4 (RB4.2): 0 keeps the legacy two-way cross-section; +1 is forward-only
## (lane_back becomes 0) and -1 is backward-only (lane_fwd becomes 0).
@export var one_way: int = 0


static func parking_span(parking: Parking) -> float:
	match parking:
		Parking.PARALLEL:
			return PARALLEL_PARKING_WIDTH
		Parking.ANGLED:
			return ANGLED_PARKING_WIDTH
	return 0.0


static func median_floor(median: Median) -> float:
	match median:
		Median.PAINTED:
			return 0.4
		Median.RAISED:
			return 1.5
		Median.PLANTED:
			return 2.5
	return 0.0


## A path drawn with one of the seven surfaces, not a legacy walk.
func is_surfaced() -> bool:
	return is_path() and PathSurfaces.has(surface)


func is_path() -> bool:
	# An alley is a drivable carriageway, not a ribbon: it keeps the street band table.
	return kind != Kind.STREET and kind != Kind.ALLEY


## Lane-less ribbons carry their whole width on the two sidewalk fields.
func get_total_width() -> float:
	if is_path():
		return sidewalk_l + sidewalk_r
	return (
		sidewalk_l
		+ parking_span(parking_l)
		+ float(lane_back) * lane_width
		+ get_median_width()
		+ float(lane_fwd) * lane_width
		+ parking_span(parking_r)
		+ sidewalk_r
	)


func get_median_width() -> float:
	if median_type == Median.NONE:
		return 0.0
	return maxf(median_width, median_floor(median_type))


func get_sidewalk_width() -> float:
	return maxf(sidewalk_l, sidewalk_r)


## Widths in metres, one band per surface strip, left to right. Zero-width bands are
## omitted so the mesh builder never emits a degenerate quad.
func get_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var total := get_total_width()
	var cursor := -total * 0.5
	if is_path():
		out.append(_band(&"path", cursor, cursor + total, CURB_RISE, Surface.SIDEWALK))
		return out

	cursor = _append_band(out, &"sidewalk_l", cursor, sidewalk_l, CURB_RISE, Surface.SIDEWALK)
	cursor = _append_band(out, &"parking_l", cursor, parking_span(parking_l), 0.0, Surface.ASPHALT)
	cursor = _append_band(out, &"lanes_back", cursor, float(lane_back) * lane_width, 0.0, Surface.ASPHALT)
	var median := get_median_width()
	if median > 0.0:
		if median_type == Median.PAINTED:
			cursor = _append_band(out, &"median", cursor, median, 0.0, Surface.ASPHALT)
		else:
			cursor = _append_band(out, &"median", cursor, median, MEDIAN_RISE, Surface.SIDEWALK)
	cursor = _append_band(out, &"lanes_fwd", cursor, float(lane_fwd) * lane_width, 0.0, Surface.ASPHALT)
	cursor = _append_band(out, &"parking_r", cursor, parking_span(parking_r), 0.0, Surface.ASPHALT)
	cursor = _append_band(out, &"sidewalk_r", cursor, sidewalk_r, CURB_RISE, Surface.SIDEWALK)
	return out


## [lo, hi] of the asphalt strip, or empty for a lane-less ribbon.
func get_asphalt_span() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for band in get_bands():
		if int(band["surface"]) != int(Surface.ASPHALT):
			continue
		var a := float(band["a"])
		var b := float(band["b"])
		if out.is_empty():
			out.append(a)
			out.append(b)
		else:
			out[0] = minf(out[0], a)
			out[1] = maxf(out[1], b)
	return out


## Coplanar source intervals for material paint: edge lines, the centre pair when there is no
## median, and a painted median fill. Dashed lane dividers are the shader's job
## (get_divider_offsets), which is what keeps per-lane geometry out of the mesh.
func get_marking_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# An alley shares its carriageway and carries no paint: no edge lines, no centre pair.
	if is_path() or kind == Kind.ALLEY:
		return out
	var span := get_asphalt_span()
	if span.is_empty():
		return out
	var lo := span[0]
	var hi := span[1]
	# At a parking lane the white edge separates travelling and parked cars.
	# Keep the paint inside the parking band so the full lane stays clear.
	if hi - lo >= 1.0:
		var left := lo + (parking_span(parking_l) - 0.12 if parking_l != Parking.NONE else 0.10)
		var right := hi - (parking_span(parking_r) - 0.12 if parking_r != Parking.NONE else 0.10)
		out.append({"a": left, "b": left + 0.12, "lift": PAINT_LIFT})
		out.append({"a": right - 0.12, "b": right, "lift": PAINT_LIFT})
	if median_type == Median.NONE and lane_fwd > 0 and lane_back > 0 and maxi(lane_fwd, lane_back) > 1 and hi - lo >= 1.2:
		var center := lo + parking_span(parking_l) + lane_back * lane_width
		out.append({"a": center - 0.23, "b": center - 0.13, "lift": PAINT_LIFT})
		out.append({"a": center + 0.13, "b": center + 0.23, "lift": PAINT_LIFT})
	elif median_type == Median.PAINTED:
		for band in get_bands():
			if band["kind"] == &"median":
				out.append({"a": float(band["a"]), "b": float(band["b"]), "lift": PAINT_LIFT})
	return out


## Lateral offsets of same-direction lane boundaries, in metres. The shader draws a
## dashed line at each one from UV2 — no per-lane geometry. Max 7 (uniform array 8).
func get_divider_offsets() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if is_path() or kind == Kind.ALLEY:
		return out
	for band in get_bands():
		var band_kind: StringName = band["kind"]
		var lanes := 0
		if band_kind == &"lanes_back":
			lanes = lane_back
		elif band_kind == &"lanes_fwd":
			lanes = lane_fwd
		else:
			continue
		for lane in range(1, lanes):
			out.append(float(band["a"]) + float(lane) * lane_width)
			if out.size() >= 7:
				return out
	return out


## Clamp every field to a legal value and keep at least one drivable metre.
func sanitise() -> void:
	if is_path():
		lane_fwd = 0
		lane_back = 0
		one_way = 0
		parking_l = Parking.NONE
		parking_r = Parking.NONE
		median_type = Median.NONE
		median_width = 0.0
		sidewalk_l = clampf(sidewalk_l, SIDEWALK_MIN, SIDEWALK_MAX)
		sidewalk_r = clampf(sidewalk_r, SIDEWALK_MIN, SIDEWALK_MAX)
		if get_total_width() < MIN_TOTAL_WIDTH:
			sidewalk_l = 1.0
			sidewalk_r = 1.0
		return

	one_way = clampi(one_way, -1, 1)
	if one_way > 0:
		lane_fwd = clampi(lane_fwd, LANE_COUNT_MIN, LANE_COUNT_MAX)
		lane_back = 0
	elif one_way < 0:
		lane_fwd = 0
		lane_back = clampi(lane_back, LANE_COUNT_MIN, LANE_COUNT_MAX)
	else:
		lane_fwd = clampi(lane_fwd, LANE_COUNT_MIN, LANE_COUNT_MAX)
		lane_back = clampi(lane_back, LANE_COUNT_MIN, LANE_COUNT_MAX)
	lane_width = clampf(lane_width, LANE_WIDTH_MIN, LANE_WIDTH_MAX)
	sidewalk_l = clampf(sidewalk_l, SIDEWALK_MIN, SIDEWALK_MAX)
	sidewalk_r = clampf(sidewalk_r, SIDEWALK_MIN, SIDEWALK_MAX)
	if median_type == Median.NONE:
		median_width = 0.0
	else:
		median_width = clampf(maxf(median_width, median_floor(median_type)), 0.0, MEDIAN_WIDTH_MAX)


## Re-derive the price from the finished areas. Combined width x one metre, priced by
## surface. Rounds once, at the end, to integer cents.
func recompute_cost() -> void:
	if is_surfaced():
		cost_per_meter_cents = maxi(1, PathSurfaces.cost_cents(surface, get_total_width()))
		return
	var asphalt := 0.0
	var sidewalk := 0.0
	var median := 0.0
	for band in get_bands():
		var width := float(band["b"]) - float(band["a"])
		if width <= 0.0:
			continue
		if band["kind"] == &"median" and int(band["surface"]) != int(Surface.ASPHALT):
			median += width
		elif int(band["surface"]) == int(Surface.ASPHALT):
			asphalt += width
		else:
			sidewalk += width
	var cents := (
		asphalt * float(ASPHALT_CENTS_PER_M2)
		+ sidewalk * float(SIDEWALK_CENTS_PER_M2)
		+ median * float(MEDIAN_CENTS_PER_M2)
	)
	cost_per_meter_cents = maxi(1, int(round(cents)))


func get_cost_cents(length_m: float) -> int:
	return int(round(maxf(length_m, 0.0) * float(cost_per_meter_cents)))


## Stable key for material caching: two profiles with the same cross-section share a
## shader material, so the divider uniform array is only uploaded once.
func signature() -> String:
	var finish := "" if surface.is_empty() else "|%s|%s" % [surface, edge]
	return "%s|%.3f|%.3f|%.3f|%.3f|%.3f|%d|%d|%d|%d|%d" % [
		String(profile_id),
		get_total_width(),
		lane_width,
		sidewalk_l,
		sidewalk_r,
		get_median_width(),
		int(kind),
		int(parking_l),
		int(parking_r),
		int(median_type),
		lane_back * 10 + lane_fwd + one_way * 100,
	] + finish


## Deep copy for authoring: the tool must never mutate a library profile.
func copy() -> RoadProfile:
	var out := RoadProfile.new()
	out.profile_id = profile_id
	out.display_name = display_name
	out.kind = kind
	out.lane_fwd = lane_fwd
	out.lane_back = lane_back
	out.lane_width = lane_width
	out.sidewalk_l = sidewalk_l
	out.sidewalk_r = sidewalk_r
	out.parking_l = parking_l
	out.parking_r = parking_r
	out.median_type = median_type
	out.median_width = median_width
	out.cost_per_meter_cents = cost_per_meter_cents
	out.surface = surface
	out.edge = edge
	out.one_way = one_way
	return out


func to_dict() -> Dictionary:
	var out := {
		"id": String(profile_id),
		"name": display_name,
		"kind": int(kind),
		"lane_fwd": lane_fwd,
		"lane_back": lane_back,
		"lane_width": lane_width,
		"sidewalk_l": sidewalk_l,
		"sidewalk_r": sidewalk_r,
		"parking_l": int(parking_l),
		"parking_r": int(parking_r),
		"median_type": int(median_type),
		"median_width": median_width,
		"cost": cost_per_meter_cents,
	}
	if not surface.is_empty():
		out["surface"] = String(surface)
	if not edge.is_empty():
		out["edge"] = String(edge)
	if one_way != 0:
		out["one_way"] = one_way
	return out


static func from_dict(data: Dictionary) -> RoadProfile:
	var out := RoadProfile.new()
	out.profile_id = StringName(data.get("id", "custom"))
	out.display_name = String(data.get("name", "Custom"))
	out.kind = clampi(int(data.get("kind", 0)), 0, Kind.size() - 1)
	out.lane_fwd = int(data.get("lane_fwd", 1))
	out.lane_back = int(data.get("lane_back", 1))
	out.lane_width = float(data.get("lane_width", 3.4))
	out.sidewalk_l = float(data.get("sidewalk_l", 2.0))
	out.sidewalk_r = float(data.get("sidewalk_r", 2.0))
	out.parking_l = clampi(int(data.get("parking_l", 0)), 0, Parking.size() - 1)
	out.parking_r = clampi(int(data.get("parking_r", 0)), 0, Parking.size() - 1)
	out.median_type = clampi(int(data.get("median_type", 0)), 0, Median.size() - 1)
	out.median_width = float(data.get("median_width", 0.0))
	out.cost_per_meter_cents = int(data.get("cost", 0))
	out.surface = StringName(str(data.get("surface", "")))
	out.edge = StringName(str(data.get("edge", "")))
	out.one_way = int(data.get("one_way", 0))
	out.sanitise()
	if out.cost_per_meter_cents <= 0:
		out.recompute_cost()
	return out


func _append_band(
	out: Array[Dictionary], band_kind: StringName, from: float, width: float, lift: float, surface: Surface
) -> float:
	if width <= 0.001:
		return from
	out.append(_band(band_kind, from, from + width, lift, surface))
	return from + width


func _band(band_kind: StringName, a: float, b: float, lift: float, surface: Surface) -> Dictionary:
	return {"kind": band_kind, "a": a, "b": b, "lift": lift, "surface": int(surface)}
