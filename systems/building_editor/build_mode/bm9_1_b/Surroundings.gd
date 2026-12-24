extends RefCounted
## Build mode BM9.1: what lies round a building, in the metres of its plan: the lot line, garden
## paths, streets and the plants of the garden. Generated details keep off all of it. A plan
## holds one while its place is known (BlockPlan.look_round()); it is never saved, for the same
## design stands in many places.

const GARDENS := &"lot_gardens"
const REACH := 5.0         ## metres round a building that are looked at
const FAR := 25.0          ## and round one with details of the player's, which may stand farther out
const HEAD := 2.1          ## what hangs higher than this is in nobody's way
const FLAT := 0.1          ## metres a house number, a sign or a shutter stands out from its wall
const HUNG_PAST := 0.35    ## a lamp of the player's on a wall on the lot line may hang over it this far
const TOUCH := 0.01
const PATH := &"path"
const STREET := &"street"
const PAST_LOT := &"detail_past_lot"
const ON_PATH := &"detail_on_path"
const PAST := "It would reach past the lot line."
const REMEDY := "Move it closer to the building or remove it."
const GROWS := "A garden plant grows there."
const REASONS := {PATH: "A path is there.", STREET: "The sidewalk is there."}

var lot := PackedVector2Array()      ## counter-clockwise, empty without a lot
var strips: Array[Dictionary] = []   ## {kind, a, b, half, rect}
var pavings: Array[PackedVector2Array] = [] ## junctions and turning circles
var plants := PackedVector3Array()   ## x, z and how far it reaches
var stamp := 0                       ## the same for the same surroundings
var _edges := PackedVector2Array()   ## pairs: the lot line near the building


## `at`: plan metres to the world. `line`: the lot in the world. `area`: what to look at, in the world.
static func of(at: Transform3D, line: PackedVector2Array, area: Rect2) -> RefCounted:
	var out := new()
	var back := at.affine_inverse()
	var flat := flat_of(back)
	if line.size() >= 3:
		out.lot = Geom2D.to_ccw(flat * line)
	var facts := []
	for i in line.size() if line.size() >= 3 else 0:
		var a := line[i]
		var b := line[(i + 1) % line.size()]
		if Rect2(a, Vector2.ZERO).expand(b).grow(TOUCH).intersects(area) and _touches(area, a, b):
			out._edges.append_array([flat * a, flat * b])
			facts.append_array([_cm(flat * a), _cm(flat * b)])
	facts.append(out.lot.is_empty() or Geometry2D.is_point_in_polygon(flat * area.get_center(), out.lot))
	var ribbons := ServiceLocator.get_service(&"path_surfaces")
	if ribbons != null and ribbons.has_method(&"get_ribbons"):
		for row: Dictionary in ribbons.call(&"get_ribbons", area):
			var points: PackedVector2Array = row["points"]
			var halves: PackedFloat32Array = row["half_widths"]
			for i in points.size() - 1:
				out._strip(PATH, points[i], points[i + 1], maxf(halves[i], halves[i + 1]), area, flat, facts)
	var network := RoadService.get_network()
	if network != null:
		for row in StreetZones.of(network).near(area):
			if row.has("outline"):
				var shape: PackedVector2Array = flat * (row["outline"] as PackedVector2Array)
				out.pavings.append(shape)
				for point in shape:
					facts.append(_cm(point))
			else:
				var points: PackedVector2Array = row["line"]
				for i in points.size() - 1:
					out._strip(STREET, points[i], points[i + 1], row["half"], area, flat, facts)
	var gardens := ServiceLocator.get_service(GARDENS)
	if gardens != null and gardens.has_method(&"get_plants"):
		for plant: Vector3 in gardens.call(&"get_plants", area):
			var there := flat * Vector2(plant.x, plant.y)
			out.plants.append(Vector3(there.x, there.y, plant.z))
			facts.append_array([_cm(there), roundi(plant.z * 100.0)])
	out.stamp = hash(facts)
	return out


func _strip(kind: StringName, a: Vector2, b: Vector2, half: float, area: Rect2, flat: Transform2D, facts: Array) -> void:
	if not Rect2(a, Vector2.ZERO).expand(b).grow(half).intersects(area):
		return
	var from := flat * a
	var to := flat * b
	strips.append({"kind": kind, "a": from, "b": to, "half": half, "rect": Rect2(from, Vector2.ZERO).expand(to).grow(half)})
	facts.append_array([_cm(from), _cm(to), roundi(half * 100.0)])


## A place that moved with its house gives the last bits another value.
static func _cm(point: Vector2) -> Vector2i:
	return Vector2i((point * 100.0).round())


static func _touches(rect: Rect2, a: Vector2, b: Vector2) -> bool:
	return away(rect, a, b) < 0.001 # Lines that cross are not always exactly 0 apart.


## Metres between a rectangle and a line, 0 where they meet.
static func away(rect: Rect2, a: Vector2, b: Vector2) -> float:
	if rect.has_point(a) or rect.has_point(b):
		return 0.0
	var around := corners(rect)
	var best := INF
	for i in 4:
		var pair := Geometry2D.get_closest_points_between_segments(a, b, around[i], around[(i + 1) % 4])
		best = minf(best, pair[0].distance_to(pair[1]))
	return best


static func corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


## Seen from above.
static func flat_of(at: Transform3D) -> Transform2D:
	return Transform2D(Vector2(at.basis.x.x, at.basis.x.z), Vector2(at.basis.z.x, at.basis.z.z), Vector2(at.origin.x, at.origin.z))


## Plan metres to the world, as LinkWorld.place().
static func place(transform: Transform3D, pivot: Vector2) -> Transform3D:
	return transform * Transform3D(Basis.IDENTITY, Vector3(-pivot.x, 0.0, -pivot.y))


static func foot(box: AABB) -> Rect2:
	return Rect2(box.position.x, box.position.z, box.size.x, box.size.z)


# --- asking -------------------------------------------------------------------


## Why a generated detail can't be there, or "". `stands`: on a floor or the ground, else it hangs
## on a wall. `lawn`: on open ground, where paths and garden plants are.
func refusal(box: AABB, stands: bool, lawn: bool) -> String:
	if box.position.y >= HEAD or (not stands and minf(box.size.x, box.size.z) <= FLAT):
		return ""
	var rect := foot(box)
	if not holds(rect):
		return PAST
	if stands and not lawn:
		return ""
	var on := covered_by(rect)
	if on != &"":
		return REASONS[on]
	if lawn:
		for plant in plants:
			var at := Vector2(plant.x, plant.y)
			if at.distance_to(at.clamp(rect.position, rect.end)) < plant.z:
				return GROWS
	return ""


## Whether a rectangle is inside the lot, bends and curves included.
func holds(rect: Rect2) -> bool:
	if lot.is_empty():
		return true
	var tight := rect.grow(-TOUCH)
	for i in range(0, _edges.size(), 2):
		if _touches(tight, _edges[i], _edges[i + 1]):
			return false
	return Geometry2D.is_point_in_polygon(rect.get_center(), lot)


## PATH or STREET where one lies under a rectangle, else &"".
func covered_by(rect: Rect2) -> StringName:
	for strip in strips:
		if rect.intersects(strip["rect"]) and away(rect, strip["a"], strip["b"]) < float(strip["half"]) - TOUCH:
			return strip["kind"]
	for shape in pavings:
		if not Geometry2D.intersect_polygons(shape, corners(rect)).is_empty():
			return STREET
	return &""


static func past_text(label: String, metres: float) -> String:
	return "The %s reaches %.1f m past the lot line." % [label, maxf(metres, 0.1)]


## Metres one of the player's own details reaches past the lot line, 0 when it may be there.
static func past(box: AABB, stands: bool, line: PackedVector2Array) -> float:
	if line.size() < 3 or (not stands and box.position.y >= HEAD):
		return 0.0
	var out := AttachmentRules.past_lot(corners(foot(box)), line)
	return out if out > (AttachmentRules.LOT_TOLERANCE_M if stands else HUNG_PAST) else 0.0
