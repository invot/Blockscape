class_name FenceMesh
extends RefCounted
## Builds the mesh of one fence or garden wall in district coordinates: posts, sections,
## and at every opening two gate posts with leaves, an arch, or nothing between them.
## One surface per material. The materials map in metres, so there are no UVs.

const ARCH_CLEAR_M := 2.05
const GROUND_M := 0.35 ## how far a wall reaches into the ground
const LEAF_SWING := 1.25 ## radians: gates stand open, a path leads through them

static var _order := PackedInt32Array()

var _slots := {}
var _kind: StringName
var _height := 1.0
var _wall := false
var _points: PackedVector2Array


## `holes`: Array of {"from_m", "to_m", "form"}, sorted. `blocked(point) -> bool` leaves out
## the sections where a street or a house stands. `detail` false draws sections as slabs.
static func build(record: Dictionary, holes: Array, blocked := Callable(), detail := true) -> ArrayMesh:
	return to_mesh(StringName(record["kind"]), parts(record, holes, blocked, detail))


## The same as plain geometry, for FenceBatches: slot -> [corners, normals], four corners to a face.
static func parts(record: Dictionary, holes: Array, blocked := Callable(), detail := true) -> Dictionary:
	return new()._build(record, holes, blocked, detail)


func _build(record: Dictionary, holes: Array, blocked: Callable, detail: bool) -> Dictionary:
	_kind = StringName(record["kind"])
	_height = float(record["height_m"])
	_points = record["points"]
	_wall = FenceCatalog.is_wall(_kind)
	var spans: Array[Vector2] = []
	for hole: Dictionary in holes:
		spans.append(Vector2(hole["from_m"], hole["to_m"]))
	var standing := {} ## metre in cm -> true: one post each
	for section in FenceShape.sections(_points, spans):
		var from := float(section["from_m"])
		var to := float(section["to_m"])
		if blocked.is_valid() and bool(blocked.call(FenceShape.at(_points, (from + to) * 0.5))):
			continue
		_section(from, to, detail)
		standing[roundi(from * 100.0)] = from
		standing[roundi(to * 100.0)] = to
	for hole: Dictionary in holes:
		var from := float(hole["from_m"])
		var to := float(hole["to_m"])
		var form := StringName(hole["form"])
		if form == &"gap" or to - from < 0.4:
			continue
		if blocked.is_valid() and bool(blocked.call(FenceShape.at(_points, (from + to) * 0.5))):
			continue
		for end: float in [from, to]:
			standing.erase(roundi(end * 100.0))
		if form == &"arch":
			_arch(from, to)
		else:
			_gate(from, to)
	var closed := FenceShape.is_closed(_points)
	var last := roundi(FenceShape.length(_points) * 100.0)
	for key: int in standing:
		if not (closed and key == last and standing.has(0)):
			_post(float(standing[key]), 0.0, 1.0)
	return _slots


# --- parts ------------------------------------------------------------------

func _section(from: float, to: float, detail: bool) -> void:
	var a := _ground(FenceShape.at(_points, from))
	var b := _ground(FenceShape.at(_points, to))
	var run := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
	if run < 0.03:
		return
	if _wall:
		_beam("body", a, b, -GROUND_M, _height - 0.07, _thickness())
		_beam("cap", a, b, _height - 0.07, _height, _thickness() + 0.1)
		return
	if not detail:
		_beam("body", a, b, 0.05, _height, 0.05)
		return
	match _kind:
		&"picket":
			_beam("body", a, b, _height * 0.24, _height * 0.24 + 0.08, 0.04, -0.03)
			_beam("body", a, b, _height * 0.72, _height * 0.72 + 0.08, 0.04, -0.03)
			_uprights(a, b, run, 0.15, 0.09, 0.022, 0.05, _height - 0.07, 0.07)
		&"cedar":
			_beam("post", a, b, _height * 0.18, _height * 0.18 + 0.09, 0.05, -0.04)
			_beam("post", a, b, _height * 0.78, _height * 0.78 + 0.09, 0.05, -0.04)
			_uprights(a, b, run, 0.15, 0.142, 0.024, 0.05, _height - 0.05, 0.0)
			_beam("cap", a, b, _height - 0.05, _height, 0.11)
		_:
			_beam("body", a, b, 0.1, 0.14, 0.04)
			_beam("body", a, b, _height - 0.18, _height - 0.14, 0.04)
			_uprights(a, b, run, 0.12, 0.018, 0.018, 0.08, _height - 0.05, 0.05)


## Evenly spaced boards or bars. `point_m`: height of a pointed top above the board.
func _uprights(a: Vector3, b: Vector3, run: float, spacing: float, width: float, thick: float,
		low: float, high: float, point_m: float) -> void:
	var count := maxi(1, roundi(run / spacing))
	var along := (b - a) / float(count)
	var flat := Vector3(along.x, 0, along.z).normalized()
	for n in count:
		var foot := a + along * (n + 0.5)
		var side := flat * minf(width, run / count - 0.004) * 0.5
		var deep := flat.cross(Vector3.UP) * thick * 0.5
		var base := foot + Vector3.UP * low
		var top := foot + Vector3.UP * high
		_hexa("body", [base - side - deep, base + side - deep, base + side + deep, base - side + deep],
			[top - side - deep, top + side - deep, top + side + deep, top - side + deep])
		if point_m > 0.0:
			var tip := side * 0.12
			var peak := top + Vector3.UP * point_m
			_hexa("body", [top - side - deep, top + side - deep, top + side + deep, top - side + deep],
				[peak - tip - deep, peak + tip - deep, peak + tip + deep, peak - tip + deep])


func _thickness() -> float:
	return 0.36 if _kind == &"stone" else 0.24


## `extra` metres higher and `scale` times as thick as an ordinary post.
func _post(distance: float, extra: float, scale: float) -> void:
	var at := _ground(FenceShape.at(_points, distance))
	var way := FenceShape.tangent(_points, distance)
	var ahead := Vector3(way.x, 0, way.y)
	if _wall:
		# Between ordinary sections the pier only closes the joint; a gate pier stands out.
		var size := _thickness() * (1.0 if scale <= 1.0 else 1.5)
		if _kind == &"brick" and scale <= 1.0:
			size = _thickness() + 0.12
			extra = maxf(extra, 0.06)
		_pillar("post", at, ahead, size, -GROUND_M, _height - 0.07 + extra)
		_pillar("cap", at, ahead, size + 0.1, _height - 0.07 + extra, _height + extra)
		return
	var width := (0.05 if _kind == &"iron" else 0.1) * scale
	_pillar("post", at, ahead, width, -0.2, _height + 0.06 + extra)
	_pillar("cap", at, ahead, width + 0.03, _height + 0.06 + extra, _height + 0.1 + extra)


func _gate(from: float, to: float) -> void:
	_post(from, 0.12, 1.4)
	_post(to, 0.12, 1.4)
	var a := _ground(FenceShape.at(_points, from))
	var b := _ground(FenceShape.at(_points, to))
	var way := Vector3(b.x - a.x, 0, b.z - a.z)
	var clear := way.length() - 0.2
	if clear < 0.3:
		return
	way = way.normalized()
	var pair := clear > 1.5
	var wide := clear * 0.5 if pair else clear
	_leaf(a + way * 0.1, way.rotated(Vector3.UP, LEAF_SWING), wide)
	if pair:
		_leaf(b - way * 0.1, (-way).rotated(Vector3.UP, -LEAF_SWING), wide)


func _leaf(hinge: Vector3, way: Vector3, wide: float) -> void:
	var tall := clampf(_height * 0.94, 0.5, 1.7)
	var end := hinge + way * wide
	for y: float in [0.1, tall * 0.5, tall - 0.12]:
		_beam("leaf", hinge, end, y, y + 0.07, 0.045)
	for t: float in [0.03, wide - 0.03]:
		_pillar("leaf", hinge + way * t, way, 0.06, 0.06, tall)
	var count := maxi(2, roundi(wide / 0.14))
	for n in range(1, count):
		_pillar("leaf", hinge + way * (wide * n / count), way, 0.03 if _kind == &"iron" else 0.05, 0.08, tall)


## Masonry arch in a wall, a light round arbour in a fence.
func _arch(from: float, to: float) -> void:
	var a := _ground(FenceShape.at(_points, from))
	var b := _ground(FenceShape.at(_points, to))
	var floor_y := maxf(a.y, b.y)
	a.y = floor_y
	b.y = floor_y
	var way := Vector3(b.x - a.x, 0, b.z - a.z)
	var wide := way.length()
	way = way.normalized()
	var deep := maxf(_thickness() + 0.08, 0.4) if _wall else 0.5
	var bar := 0.3 if _wall else 0.09
	var spring := maxf(ARCH_CLEAR_M, _height)
	var rise := clampf(wide * 0.4, 0.3, 1.1)
	var across := way.cross(Vector3.UP)
	for end: Vector3 in [a, b]:
		if _wall:
			_hexa_pillar("post", end, way, across, bar, deep, -GROUND_M - 0.3, spring)
		else:
			for side: float in [-0.5, 0.5]:
				_pillar("post", end + across * side * deep, way, bar, -0.4, spring)
	var middle := (a + b) * 0.5 + Vector3.UP * spring
	var steps := 14
	for n in steps:
		var from_angle := PI - PI * n / steps
		var to_angle := PI - PI * (n + 1) / steps
		var inner := wide * 0.5 - bar * 0.5
		var outer := wide * 0.5 + bar * 0.5
		var ring: Array[Vector3] = []
		for spot: Vector2 in [Vector2(cos(from_angle) * inner, sin(from_angle) * rise), Vector2(cos(to_angle) * inner, sin(to_angle) * rise),
				Vector2(cos(to_angle) * outer, sin(to_angle) * (rise + bar)), Vector2(cos(from_angle) * outer, sin(from_angle) * (rise + bar))]:
			ring.append(middle + way * spot.x + Vector3.UP * spot.y)
		if _wall:
			_slab("post", ring, across, deep)
		else:
			for side: float in [-0.5, 0.5]:
				_slab("post", ring.map(func(p: Vector3) -> Vector3: return p + across * side * deep), across, bar)
			if n % 2 == 1:
				var rung := (ring[0] + ring[3]) * 0.5
				_beam("body", rung - across * deep * 0.5, rung + across * deep * 0.5, -0.02, 0.04, 0.05)


# --- solids -----------------------------------------------------------------

func _ground(point: Vector2) -> Vector3:
	return Vector3(point.x, FenceField.ground_at(point), point.y)


## A bar from a to b, `low` to `high` above them; it leans with the ground.
func _beam(slot: String, a: Vector3, b: Vector3, low: float, high: float, thick: float, shift := 0.0) -> void:
	var across := Vector3(b.x - a.x, 0, b.z - a.z).normalized().cross(Vector3.UP)
	var deep := across * thick * 0.5
	var move := across * shift
	var down := Vector3.UP * low + move
	var up := Vector3.UP * high + move
	_hexa(slot, [a - deep + down, b - deep + down, b + deep + down, a + deep + down],
		[a - deep + up, b - deep + up, b + deep + up, a + deep + up])


func _pillar(slot: String, at: Vector3, way: Vector3, size: float, low: float, high: float) -> void:
	_hexa_pillar(slot, at, way, way.cross(Vector3.UP), size, size, low, high)


func _hexa_pillar(slot: String, at: Vector3, way: Vector3, across: Vector3, wide: float, deep: float, low: float, high: float) -> void:
	var a := way * wide * 0.5
	var b := across * deep * 0.5
	var down := at + Vector3.UP * low
	var up := at + Vector3.UP * high
	_hexa(slot, [down - a - b, down + a - b, down + a + b, down - a + b], [up - a - b, up + a - b, up + a + b, up - a + b])


## A flat ring of four corners with a thickness across it.
func _slab(slot: String, ring: Array, across: Vector3, deep: float) -> void:
	var half := across * deep * 0.5
	_hexa(slot, ring.map(func(p: Vector3) -> Vector3: return p - half), ring.map(func(p: Vector3) -> Vector3: return p + half))


## Six faces between two rings of four corners, each turned outwards.
func _hexa(slot: String, low: Array, high: Array) -> void:
	var middle := Vector3.ZERO
	for i in 4:
		middle += low[i] + high[i]
	middle /= 8.0
	_face(slot, low[0], low[1], low[2], low[3], middle)
	_face(slot, high[0], high[1], high[2], high[3], middle)
	for i in 4:
		var j := (i + 1) % 4
		_face(slot, low[i], low[j], high[j], high[i], middle)


func _face(slot: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, middle: Vector3) -> void:
	var normal := (c - a).cross(b - a) + (d - a).cross(c - a)
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	if normal.dot((a + c) * 0.5 - middle) < 0.0:
		normal = -normal
		var swap := b
		b = d
		d = swap
	if not _slots.has(slot):
		_slots[slot] = [PackedVector3Array(), PackedVector3Array()]
	var store: Array = _slots[slot]
	store[0].append_array(PackedVector3Array([a, b, c, d]))
	store[1].append_array(PackedVector3Array([normal, normal, normal, normal]))


static func to_mesh(kind: StringName, slots: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for slot: String in ["body", "post", "cap", "leaf"]:
		if slots.has(slot):
			add_surface(mesh, slots[slot], FenceCatalog.material(kind, slot))
	return mesh


static func add_surface(mesh: ArrayMesh, store: Array, material: Material) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = store[0]
	arrays[Mesh.ARRAY_NORMAL] = store[1]
	arrays[Mesh.ARRAY_INDEX] = _indices((store[0] as PackedVector3Array).size() / 4)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## Two triangles for each four corners. The list only ever grows and is shared.
static func _indices(faces: int) -> PackedInt32Array:
	var known := _order.size() / 6
	if known < faces:
		_order.resize(faces * 6)
		for face in range(known, faces):
			var first := face * 4
			var at := face * 6
			_order[at] = first
			_order[at + 1] = first + 1
			_order[at + 2] = first + 2
			_order[at + 3] = first
			_order[at + 4] = first + 2
			_order[at + 5] = first + 3
	return _order if _order.size() == faces * 6 else _order.slice(0, faces * 6)
