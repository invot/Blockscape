class_name WallSegment
extends Resource
## One exterior wall run on the 0.25 m structural grid. Openings are parametric
## (t along the run, 0..1) so moving a wall carries its windows with it.
## skills/05-building-editor.md §1, §8.
##
## `kind` is presentation only: a diagonal is just a grid move that is not
## axis-aligned, and an arc is a chord plus a sagitta. Cost uses the analytic arc
## length, never the tessellated chord length, so a curve is not free.

## Emitted when an edit setter moves the centreline. FloorData listens so its
## slab is marked dirty; a direct field write skips this signal but is still
## detected by FloorData.is_slab_current().
signal geometry_changed

enum Kind { STRAIGHT, DIAGONAL, ARC }

const STRUCTURAL_GRID := 0.25
const ARC_SEGMENTS := 8
const MIN_LENGTH := 0.25
const MIN_THICKNESS := 0.08
const MAX_THICKNESS := 1.0
const MIN_HEIGHT := 0.5
const MAX_HEIGHT := 12.0
const MIN_OPENING_WIDTH := 0.2
const MAX_OPENING_WIDTH := 12.0
const MAX_ARC_BULGE := 0.49
const OPENING_KINDS := ["door", "window"]

@export var start_pt := Vector2.ZERO
@export var end_pt := Vector2(4.0, 0.0)
@export var kind: Kind = Kind.STRAIGHT
@export_range(MIN_HEIGHT, MAX_HEIGHT, 0.1) var height := 3.2
@export_range(MIN_THICKNESS, MAX_THICKNESS, 0.01) var thickness := 0.2
@export var material_id: StringName = &"brick"
## Sagitta / chord. Positive bulges to the left of start -> end.
@export_range(-MAX_ARC_BULGE, MAX_ARC_BULGE, 0.01) var arc_bulge := 0.0
## {kind: "door"|"window", t: 0..1, width, height, sill}
@export var openings: Array[Dictionary] = []


func chord_length() -> float:
	return start_pt.distance_to(end_pt)


func direction() -> Vector2:
	var delta := end_pt - start_pt
	if delta.length_squared() <= 0.0000001:
		return Vector2.RIGHT
	return delta.normalized()


func left_normal() -> Vector2:
	var d := direction()
	return Vector2(-d.y, d.x)


func is_arc() -> bool:
	return kind == Kind.ARC or absf(arc_bulge) > 0.0001


## Radius of the circular arc through both endpoints with this sagitta.
## 0 when the wall is straight or the chord is degenerate.
func arc_radius() -> float:
	var chord := chord_length()
	var bulge := absf(arc_bulge)
	if chord <= 0.0001 or bulge <= 0.0001:
		return 0.0
	return chord * (1.0 + 4.0 * bulge * bulge) / (8.0 * bulge)


func arc_sweep() -> float:
	var radius := arc_radius()
	if radius <= 0.0001:
		return 0.0
	return 2.0 * asin(clampf(chord_length() / (2.0 * radius), 0.0, 1.0))


## Centre of the arc's circle. Only meaningful when is_arc().
func arc_center() -> Vector2:
	var radius := arc_radius()
	var sagitta := absf(arc_bulge) * chord_length()
	var normal := left_normal()
	var towards_apex := normal if arc_bulge > 0.0 else -normal
	return (start_pt + end_pt) * 0.5 - towards_apex * (radius - sagitta)


## Plan-space length: analytic arc length for a curve, chord for a straight.
func length() -> float:
	var radius := arc_radius()
	if radius > 0.0001:
		return radius * arc_sweep()
	return chord_length()


func wall_area() -> float:
	return length() * height


## Point at t along the wall. Straight walls lerp; arcs follow the circle.
func point_at(t: float) -> Vector2:
	var clamped := clampf(t, 0.0, 1.0)
	if not is_arc():
		return start_pt.lerp(end_pt, clamped)
	var radius := arc_radius()
	if radius <= 0.0001:
		return start_pt.lerp(end_pt, clamped)
	var centre := arc_center()
	var start_angle := (start_pt - centre).angle()
	# A left bulge (positive) sweeps clockwise in plan space (x, z).
	var sweep := -signf(arc_bulge) * arc_sweep()
	var angle := start_angle + sweep * clamped
	return centre + Vector2(cos(angle), sin(angle)) * radius


## Polyline approximation. Straight walls return two points; arcs return
## `segments + 1` points including both ends.
func polyline(segments: int = ARC_SEGMENTS) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not is_arc():
		out.append(start_pt)
		out.append(end_pt)
		return out
	var count := maxi(2, segments)
	for i in count + 1:
		out.append(point_at(float(i) / float(count)))
	return out


## Move both endpoints onto the structural grid (skills/05 §1).
func snap_endpoints(grid: float = STRUCTURAL_GRID) -> void:
	if grid <= 0.0:
		return
	var a := start_pt.snapped(Vector2(grid, grid))
	var b := end_pt.snapped(Vector2(grid, grid))
	if a == start_pt and b == end_pt:
		refresh_kind()
		return
	start_pt = a
	end_pt = b
	refresh_kind()
	geometry_changed.emit()


## Kind follows the geometry; the data model has no separate diagonal mode.
func refresh_kind() -> void:
	if absf(arc_bulge) > 0.0001:
		kind = Kind.ARC
	elif is_zero_approx(start_pt.x - end_pt.x) or is_zero_approx(start_pt.y - end_pt.y):
		kind = Kind.STRAIGHT
	else:
		kind = Kind.DIAGONAL


func set_endpoints(a: Vector2, b: Vector2) -> void:
	if start_pt == a and end_pt == b:
		refresh_kind()
		return
	start_pt = a
	end_pt = b
	refresh_kind()
	geometry_changed.emit()


## Set the sagitta ratio and keep `kind` in step. Prefer this over writing the
## field so a floor's slab is marked dirty.
func set_arc_bulge(value: float) -> void:
	var clamped := clampf(value, -MAX_ARC_BULGE, MAX_ARC_BULGE)
	if is_equal_approx(arc_bulge, clamped):
		return
	arc_bulge = clamped
	refresh_kind()
	geometry_changed.emit()


## Span of an opening in metres along the run: (x0, x1), clamped to the wall.
func opening_span(opening: Dictionary) -> Vector2:
	var run := length()
	if run <= 0.0001:
		return Vector2.ZERO
	var centre_t := clampf(float(opening.get("t", 0.5)), 0.0, 1.0)
	var width := clampf(float(opening.get("width", 1.2)), MIN_OPENING_WIDTH, maxf(MIN_OPENING_WIDTH, run))
	var centre := centre_t * run
	var x0 := clampf(centre - width * 0.5, 0.0, maxf(0.0, run - width))
	return Vector2(x0, x0 + width)


## Clamp openings into legal ranges and drop overlapping ones. Returns how many
## entries were repaired or dropped. Mutates `openings`.
func sanitize_openings() -> int:
	var run := length()
	var dropped := 0
	var cleaned: Array[Dictionary] = []
	for raw in openings:
		if not (raw is Dictionary):
			dropped += 1
			continue
		var opening := (raw as Dictionary).duplicate(true)
		var kind_text := str(opening.get("kind", "window")).to_lower()
		if not OPENING_KINDS.has(kind_text):
			kind_text = "window"
		opening["kind"] = kind_text
		opening["t"] = clampf(float(opening.get("t", 0.5)), 0.0, 1.0)
		opening["width"] = clampf(float(opening.get("width", 1.2)), MIN_OPENING_WIDTH, maxf(MIN_OPENING_WIDTH, run))
		var max_height := maxf(0.2, height - 0.05)
		opening["height"] = clampf(float(opening.get("height", 1.2)), 0.2, max_height)
		var sill := 0.0
		if kind_text != "door":
			sill = clampf(float(opening.get("sill", 1.0)), 0.0, maxf(0.0, height - float(opening["height"])))
		opening["sill"] = sill
		cleaned.append(opening)

	cleaned.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("t", 0.0)) < float(b.get("t", 0.0))
	)

	var kept: Array[Dictionary] = []
	var last_end := -1.0
	for opening in cleaned:
		var span := opening_span(opening)
		if span.x < last_end - 0.0001:
			dropped += 1
			continue
		kept.append(opening)
		last_end = span.y
	openings = kept
	return dropped


func validate() -> bool:
	if not (is_finite(start_pt.x) and is_finite(start_pt.y)):
		return false
	if not (is_finite(end_pt.x) and is_finite(end_pt.y)):
		return false
	if not is_on_structural_grid():
		return false
	if chord_length() < MIN_LENGTH:
		return false
	if thickness < MIN_THICKNESS or thickness > MAX_THICKNESS:
		return false
	if height < MIN_HEIGHT or height > MAX_HEIGHT:
		return false
	if String(material_id).is_empty():
		return false
	if absf(arc_bulge) > MAX_ARC_BULGE:
		return false
	var run := length()
	if run < MIN_LENGTH:
		return false

	var spans: Array[Vector2] = []
	for opening in openings:
		if not (opening is Dictionary):
			return false
		var kind_text := str(opening.get("kind", "")).to_lower()
		if not OPENING_KINDS.has(kind_text):
			return false
		var t := float(opening.get("t", -1.0))
		if t < 0.0 or t > 1.0:
			return false
		var width := float(opening.get("width", 0.0))
		if width < MIN_OPENING_WIDTH or width > MAX_OPENING_WIDTH or width > run + 0.0001:
			return false
		var opening_height := float(opening.get("height", 0.0))
		if opening_height < 0.2 or opening_height > height:
			return false
		var sill := float(opening.get("sill", -1.0))
		if sill < 0.0 or sill + opening_height > height + 0.0001:
			return false
		if kind_text == "door" and not is_zero_approx(sill):
			return false
		var span := opening_span(opening)
		for other in spans:
			if span.x < other.y - 0.0001 and other.x < span.y - 0.0001:
				return false
		spans.append(span)
	return true


func opening_count(kind_name: String = "") -> int:
	var total := 0
	for opening in openings:
		if kind_name.is_empty() or str(opening.get("kind", "")) == kind_name:
			total += 1
	return total


## True when both endpoints sit on a 0.25 m lattice point. A JSON float within
## Godot's approximate tolerance of the lattice counts as on-grid.
func is_on_structural_grid() -> bool:
	return _is_structural_grid_point(start_pt) and _is_structural_grid_point(end_pt)


static func _is_structural_grid_point(point: Vector2) -> bool:
	return point.is_equal_approx(point.snapped(Vector2(STRUCTURAL_GRID, STRUCTURAL_GRID)))


func duplicate_wall() -> WallSegment:
	var copy := WallSegment.new()
	copy.start_pt = start_pt
	copy.end_pt = end_pt
	copy.kind = kind
	copy.height = height
	copy.thickness = thickness
	copy.material_id = material_id
	copy.arc_bulge = arc_bulge
	for opening in openings:
		copy.openings.append((opening as Dictionary).duplicate(true))
	return copy


## Split an arc into straight pieces for meshing, carrying openings onto the
## piece that covers their span. Straight walls return themselves as one piece.
func tessellate(segments: int = ARC_SEGMENTS) -> Array[WallSegment]:
	var out: Array[WallSegment] = []
	if not is_arc():
		out.append(duplicate_wall())
		return out
	var count := maxi(2, segments)
	var total_length := length()
	var points := polyline(count)
	for i in count:
		var piece := WallSegment.new()
		piece.start_pt = points[i]
		piece.end_pt = points[i + 1]
		piece.height = height
		piece.thickness = thickness
		piece.material_id = material_id
		piece.refresh_kind()
		var piece_length := piece.chord_length()
		var piece_start := total_length * float(i) / float(count)
		for opening in openings:
			var span := opening_span(opening)
			var local_start := maxf(span.x, piece_start)
			var local_end := minf(span.y, piece_start + piece_length)
			if local_end - local_start <= MIN_OPENING_WIDTH * 0.5:
				continue
			var carried := (opening as Dictionary).duplicate(true)
			carried["t"] = clampf(((local_start + local_end) * 0.5 - piece_start) / maxf(piece_length, 0.0001), 0.0, 1.0)
			carried["width"] = local_end - local_start
			piece.openings.append(carried)
		out.append(piece)
	return out
