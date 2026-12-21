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
##
## Association and protection (BC4.4, for BC5.3 and the live-lot transaction):
## a lot records which buildings it owns and which of them were placed by hand.
## A manual placement locks the lot against automatic replacement; releasing the last
## protected building releases the lock (DESIGN.md "Studio, live lots, and placement").
## Both survive save/load, and a v1 save with none of these keys loads unprotected
## with the `legacy` provenance (ParcelManager owns the versioned default).
##
## Community plan fields (CP2.4, docs/community-planner/DESIGN.md §12): a lot the
## planner committed names the zoning community it belongs to and the stable plan
## key it was generated from. Every default means "not a community lot" and is what
## an older save loads, so zoning needs no knowledge of the planner (CR-062/CR-067).

enum Zone { RESIDENTIAL, COMMERCIAL, CIVIC, INDUSTRIAL, PARK }

const ZONE_NAMES := ["Residential", "Commercial", "Civic", "Industrial", "Park"]
const DENSITY_NAMES := ["Low", "Medium", "High"]
const MIN_VERTEX_SPACING := 0.05

## Where the lot outline came from. Unknown future values are kept verbatim, so a
## newer save never loses its provenance to an older build.
const PROVENANCE_DRAWN := &"drawn"       ## drawn with the Lots tool
const PROVENANCE_FRONTAGE := &"frontage" ## generated from a road edge
const PROVENANCE_AUTO := &"auto"         ## created by automatic growth
const PROVENANCE_LEGACY := &"legacy"     ## v1 save with no recorded origin

@export var id: StringName = &""
@export var polygon: PackedVector2Array = PackedVector2Array()
@export var zone: Zone = Zone.RESIDENTIAL
@export var subdivision_id: StringName = &""
@export var density: int = 0
@export var area_m2: float = 0.0
## Protection against automatic replacement. Set by a manual building placement and
## cleared by release_building() when no protected manual building remains.
@export var locked: bool = false
## How the outline came to exist; one of the PROVENANCE_* constants in this build.
@export var provenance: StringName = PROVENANCE_DRAWN
## Every building associated with this lot (BC5.3 reads it; the lot transaction
## keeps it across a boundary edit).
@export var building_ids: Array[StringName] = []
## The subset of building_ids that belongs to a manual placement. This is what keeps
## the lock alive while another manual building is still on the lot.
@export var protected_building_ids: Array[StringName] = []
## The zoning community this lot belongs to (a ParcelManager community id). Empty
## for every lot the Lots tool draws: zoning does not depend on the planner.
@export var community_id: StringName = &""
## The planner's stable plan key (`block_3/lot_2`), kept across regeneration. Never
## an entity id and never derived from a position (skills/12 §2.2).
@export var lot_key: StringName = &""
## Outward frontage normal in plan space (x, z); zero when the lot has no frontage.
@export var frontage_dir: Vector2 = Vector2.ZERO
## The direction a garage door or rear access faces; zero when unspecified.
@export var access_dir: Vector2 = Vector2.ZERO
## `&"front"`, `&"rear_alley"`, `&"side_turn"`, or empty for "unspecified".
@export var garage: StringName = &""
## `Vector3(front, side, rear)` in metres; zero when the lot carries no setbacks.
@export var setbacks_m: Vector3 = Vector3.ZERO
## A manually pinned planner lot: regeneration re-flows around it, never over it.
@export var pinned: bool = false


static func zone_name(zone_value: int) -> String:
	if ZONE_NAMES.is_empty():
		return ""
	return String(ZONE_NAMES[clampi(zone_value, 0, ZONE_NAMES.size() - 1)])


## Store a new outline. Returns false (and leaves the previous polygon untouched)
## for degenerate, self-intersecting or duplicated-vertex input.
func assign_polygon(points: PackedVector2Array, snap_increment: float = 0.0) -> bool:
	var clean := canonical_outline(points, snap_increment)
	if clean.is_empty():
		return false
	polygon = clean
	recompute()
	return true


## The array assign_polygon() would store for `points`: snapped when a caller asks,
## with vertices closer than MIN_VERTEX_SPACING dropped, a closing duplicate removed
## and the winding normalised to CCW. Empty means the shape is unusable. A caller that
## stages an edit before writing uses this exact array, so an undo compares the
## vertices the manager actually stored (BC4 review D3).
static func canonical_outline(
	points: PackedVector2Array,
	snap_increment: float = 0.0
) -> PackedVector2Array:
	var clean := _clean(points, snap_increment)
	if clean.size() < 3:
		return PackedVector2Array()
	if not Geom2D.is_simple(clean):
		return PackedVector2Array()
	return clean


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


# --- association and protection --------------------------------------------

## Associate a building with this lot. `protect` marks a manual placement, which
## locks the lot against automatic replacement.
func assign_building(building_id: StringName, protect: bool = false) -> bool:
	if building_id == &"":
		return false
	if not building_ids.has(building_id):
		building_ids.append(building_id)
	if protect and not protected_building_ids.has(building_id):
		protected_building_ids.append(building_id)
		locked = true
	return true


## Remove one association. A manual building releases the lock only when no other
## protected manual building remains on this lot (DESIGN.md).
func release_building(building_id: StringName) -> bool:
	if building_id == &"" or not building_ids.has(building_id):
		return false
	building_ids.erase(building_id)
	var was_protected := protected_building_ids.has(building_id)
	protected_building_ids.erase(building_id)
	if was_protected and protected_building_ids.is_empty():
		locked = false
	return true


func has_building(building_id: StringName) -> bool:
	return building_ids.has(building_id)


func is_locked() -> bool:
	return locked


func set_locked(value: bool) -> void:
	locked = value


func set_provenance(value: StringName) -> void:
	provenance = value


## Defensive copies: a caller can read the association without rewriting it.
func get_building_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(building_ids)
	return out


func get_protected_building_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(protected_building_ids)
	return out


## True when the planner generated this lot. The overlay styles these differently
## and the Lots tool leaves them to the planner; nothing else changes.
func is_community_lot() -> bool:
	return community_id != &""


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
	copy.locked = locked
	copy.provenance = provenance
	copy.building_ids.assign(building_ids)
	copy.protected_building_ids.assign(protected_building_ids)
	copy.community_id = community_id
	copy.lot_key = lot_key
	copy.frontage_dir = frontage_dir
	copy.access_dir = access_dir
	copy.garage = garage
	copy.setbacks_m = setbacks_m
	copy.pinned = pinned
	return copy


# --- Inspectable contract §7 ------------------------------------------------
## SelectionService only stores objects that answer get_inspect_rows(); the HUD's
## card reads title/kind/rows and anchors itself on get_centroid().

func get_inspect_kind() -> StringName:
	return &"parcel"


func get_inspect_title() -> String:
	return "%s lot" % zone_name(int(zone))


## Existing row order is frozen by the inspector tests (zone, area, density):
## association rows are appended, never inserted.
func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({"label": "Zone", "value": zone_name(int(zone)), "tone": 0})
	rows.append({"label": "Area", "value": "%.0f m²" % get_area(), "tone": 0})
	rows.append({"label": "Density", "value": DENSITY_NAMES[clampi(density, 0, DENSITY_NAMES.size() - 1)], "tone": 0})
	if subdivision_id != &"":
		rows.append({"label": "Subdivision", "value": String(subdivision_id), "tone": 0})
	if not building_ids.is_empty():
		rows.append({"label": "Buildings", "value": str(building_ids.size()), "tone": 0})
	if locked:
		rows.append({"label": "Protection", "value": "Protected", "tone": 2})
	if provenance != PROVENANCE_DRAWN:
		rows.append({"label": "Origin", "value": String(provenance).capitalize(), "tone": 0})
	# CP2.4: planner rows appear only when the lot carries them, so an ordinary
	# parcel's card is unchanged (test_zoning pins its three rows).
	if community_id != &"":
		rows.append({"label": "Community", "value": _community_label(), "tone": 0})
	if garage != &"":
		rows.append({"label": "Garage", "value": String(garage).capitalize(), "tone": 0})
	return rows


## The name the player gave the community. Its id only shows when no manager knows it.
func _community_label() -> String:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("get_community"):
		var label := str((parcels.call("get_community", community_id) as Dictionary).get("name", ""))
		if not label.is_empty():
			return label
	return String(community_id)


func _average_point() -> Vector2:
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


## Snap (optional), drop an explicit closing duplicate, dedupe consecutive vertices
## and normalise winding to CCW.
static func _clean(points: PackedVector2Array, snap_increment: float) -> PackedVector2Array:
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
