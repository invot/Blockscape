class_name ZoneParcel
extends Resource
## A zoned lot: one simple polygon in plan space (x, z), metres, CCW.
##
## `polygon` is NEVER mutated in place. Assign through assign_polygon(), which snaps
## to the grid increment, drops vertices closer than MIN_VERTEX_SPACING, normalises
## winding and refreshes the cached area (skills/04 §1). A caller that writes
## polygon[i] = ... invalidates area_m2; call recompute() if it ever does.
##
## Geom2D is the project's single winding authority (skills/04 §2). It is stateless
## core maths, not a service, so this Resource may call it without pulling a system in.

enum Zone { RESIDENTIAL, COMMERCIAL, CIVIC, INDUSTRIAL, PARK }

const ZONE_NAMES := ["Residential", "Commercial", "Civic", "Industrial", "Park"]
const DENSITY_NAMES := ["Low", "Medium", "High"]
const MIN_VERTEX_SPACING := 0.05

@export var id: StringName = &""
@export var polygon: PackedVector2Array = PackedVector2Array()
@export var zone: Zone = Zone.RESIDENTIAL
@export var subdivision_id: StringName = &""
@export var density: int = 0
@export var area_m2: float = 0.0


static func zone_name(zone_value: int) -> String:
	if ZONE_NAMES.is_empty():
		return ""
	return String(ZONE_NAMES[clampi(zone_value, 0, ZONE_NAMES.size() - 1)])


## Store a new outline. Returns false (and leaves the previous polygon untouched)
## for degenerate, self-intersecting or duplicated-vertex input.
func assign_polygon(points: PackedVector2Array, snap_increment: float = 0.0) -> bool:
	var clean := _clean(points, snap_increment)
	if clean.size() < 3:
		return false
	if not Geom2D.is_simple(clean):
		return false
	polygon = clean
	recompute()
	return true


## Copy: callers draw and clip with it; they never own the stored array.
func get_polygon() -> PackedVector2Array:
	return polygon.duplicate()


## Recompute the cached area from the stored polygon. No-op below three vertices.
func recompute() -> void:
	if polygon.size() < 3:
		area_m2 = 0.0
		return
	area_m2 = absf(Geom2D.signed_area(polygon))


func get_area() -> float:
	if area_m2 <= 0.0 and polygon.size() >= 3:
		recompute()
	return area_m2


## Area-weighted centroid; falls back to the vertex average for a degenerate outline.
func get_centroid() -> Vector2:
	var count := polygon.size()
	if count == 0:
		return Vector2.ZERO
	if count < 3:
		return _average_point()
	var twice_area := 0.0
	var sum := Vector2.ZERO
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var cross := a.x * b.y - b.x * a.y
		twice_area += cross
		sum += (a + b) * cross
	if absf(twice_area) <= 0.000001:
		return _average_point()
	return sum / (3.0 * twice_area)


## Unsigned distance from `point` to the nearest edge (0 on the boundary).
func distance_to_boundary(point: Vector2) -> float:
	var count := polygon.size()
	if count < 2:
		return 0.0
	var best := INF
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		best = minf(best, point.distance_to(closest))
	return best


## An independent copy: commands snapshot the whole parcel, so later edits to the
## live one can never leak into an undo record.
func duplicate_parcel() -> ZoneParcel:
	var copy := ZoneParcel.new()
	copy.id = id
	copy.polygon = polygon.duplicate()
	copy.zone = zone
	copy.subdivision_id = subdivision_id
	copy.density = density
	copy.area_m2 = area_m2
	return copy


# --- Inspectable contract §7 ------------------------------------------------
## SelectionService only stores objects that answer get_inspect_rows(); the HUD's
## card reads title/kind/rows and anchors itself on get_centroid().

func get_inspect_kind() -> StringName:
	return &"parcel"


func get_inspect_title() -> String:
	return "%s lot" % zone_name(int(zone))


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({"label": "Zone", "value": zone_name(int(zone)), "tone": 0})
	rows.append({"label": "Area", "value": "%.0f m²" % get_area(), "tone": 0})
	rows.append({"label": "Density", "value": DENSITY_NAMES[clampi(density, 0, DENSITY_NAMES.size() - 1)], "tone": 0})
	if subdivision_id != &"":
		rows.append({"label": "Subdivision", "value": String(subdivision_id), "tone": 0})
	return rows


func _average_point() -> Vector2:
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


## Snap (optional), drop an explicit closing duplicate, dedupe consecutive vertices
## and normalise winding to CCW.
func _clean(points: PackedVector2Array, snap_increment: float) -> PackedVector2Array:
	var snapped := PackedVector2Array()
	var step := Vector2(snap_increment, snap_increment)
	for point in points:
		snapped.append(point.snapped(step) if snap_increment > 0.0 else point)

	var out := PackedVector2Array()
	for point in snapped:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > MIN_VERTEX_SPACING:
			out.append(point)
	while out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= MIN_VERTEX_SPACING:
		out.remove_at(out.size() - 1)
	if out.size() < 3:
		return PackedVector2Array()
	return Geom2D.to_ccw(out)
