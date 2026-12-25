extends Node3D
## Visual traffic has no graph edges, trips or save payload. The road root already
## knows precisely when a junction, terrain or driveway changes, so rebuild then.
const Vehicles := preload("res://systems/roads/VehicleModels.gd")
const BEAM_BUDGET := 10
const BEAM_RANGE := 95.0
const StreetCircuit := preload("res://systems/roads/StreetCircuit.gd")
const MAX_PARKED := 250
const MAX_LOCAL := 180
const POLL_SECONDS := 0.35
const CELL_M := 24.0
const INFLUENCE_M := 92.0
const THROUGH_SPACING_M := 42.0
const LOCAL_SPACING_M := 19.0
const FADE_SECONDS := 0.65
const HORIZON := 2400.0
const GOLDEN_STEP := 0.61803398875


## Route geometry remains the engine's arc-length bake. A separate clock
## records travel times at 2 m intervals. All cars on this circuit share
## that clock so slowing into a hairpin never lets a follower overtake.
class Circuit:
	var curve: Curve3D
	var times := PackedFloat32Array([0.0])
	var interval: float

	func _init(path: Curve3D) -> void:
		curve = path
		var length := path.get_baked_length()
		var spans := ceili(length / 2.0)
		interval = length / spans
		for i in spans:
			var d := (float(i) + 0.5) * interval
			var center := curve.sample_baked(d)
			var incoming := center - curve.sample_baked(fposmod(d - 4.0, length))
			var outgoing := curve.sample_baked(fposmod(d + 4.0, length)) - center
			var alignment := incoming.normalized().dot(outgoing.normalized())
			var speed := lerpf(2.5, 6.2, smoothstep(-0.4, 1.0, alignment))
			times.append(times[-1] + interval / speed)

	func distance_at(seconds: float) -> float:
		var t := fposmod(seconds, times[-1])
		var i := clampi(times.bsearch(t), 1, times.size() - 1)
		return interval * (float(i - 1) + inverse_lerp(times[i - 1], times[i], t))

	func slowing_at(distance: float) -> bool:
		var count := times.size() - 1
		var i := clampi(floori(distance / interval), 0, count - 1)
		var ahead := (i + 2) % count
		return times[ahead + 1] - times[ahead] > (times[i + 1] - times[i]) * 1.06


## Each possible car owns a fixed phase. Adding a building fills some empty
## slots without teleporting the cars already travelling along this circuit.
class Slot:
	var car: MeshInstance3D
	var start_time: float
	var rank: float
	var score: float
	var wanted := false
	var circuit: Circuit
	var through_index := -1
	var braking := false

var junction_raises: Dictionary = {}
var _parked := 0
var _last_registry := 0
var _last_revision := -1
var _poll := 0.0
var _slots: Array[Slot] = []
var _driving: Array[Slot] = []
var _through_slots: Array[Slot] = []
var _local_count := 0
var _through_count := 0
var _through_limits := PackedFloat32Array()

var _night := false
var _beams: Dictionary = {}
var _beam_poll := 0.0
var _moving: Array[MeshInstance3D] = []
var _route: Array[RoadSegment] = []
var _elapsed := 0.0
var _axis := Vector3.RIGHT
var _span := 0.0


## Only straight edge avenues get continuations. A split into several segments
## must not add another extension or restart the traffic stream.
static func edge_axis(segment: RoadSegment) -> Vector3:
	if segment.is_curve or segment.profile == null or segment.profile.profile_id != &"avenue":
		return Vector3.ZERO
	var a := segment.get_start_position()
	var b := segment.get_end_position()
	var half := GridManager.get_bounds().end.x
	if absf(a.z - b.z) < 0.01 and absf(a.z) > half - 30.0:
		return Vector3.RIGHT
	if absf(a.x - b.x) < 0.01 and absf(a.x) > half - 30.0:
		return Vector3.BACK
	return Vector3.ZERO


static func extends_at(segment: RoadSegment, point: Vector3) -> bool:
	var axis := edge_axis(segment)
	return absf(axis.dot(point)) >= GridManager.get_bounds().end.x - 1.1


func get_vehicle_counts() -> Dictionary:
	return {"local": _local_count, "through": _moving.size() + _through_count, "parked": _parked}


var _heights: StreetHeights


func rebuild(network: RoadNetwork, aprons: Dictionary) -> void:
	_heights = StreetHeights.new(network)
	_beams.clear()
	_beam_poll = 0.0
	_night = Vehicles.night_at(GameClock.get_hour())
	_slots.clear()
	_driving.clear()
	_through_slots.clear()
	_route.clear()
	_through_limits.clear()
	_moving.clear()
	for child in get_children():
		child.free()
	_parked = 0
	_local_count = 0
	_through_count = 0
	var edge_pieces := {}
	for segment in network.get_segments():
		if segment.profile == null or segment.profile.is_path():
			continue
		var axis := edge_axis(segment)
		if axis != Vector3.ZERO:
			edge_pieces[segment] = true
		if axis != Vector3.ZERO and extends_at(segment, segment.get_start_position()) and _route.is_empty():
			_axis = axis
			_follow_avenue(segment, network)
		if not segment.is_bridge and _parked < MAX_PARKED:
			_parked += _park(segment, aprons, MAX_PARKED - _parked)
	if not _route.is_empty():
		for piece in _route:
			_through_limits.append(maxf(piece.get_start_position().dot(_axis), piece.get_end_position().dot(_axis)))
		_span = HORIZON - 8.0
		for i in 2 * ceili(2.0 * _span / THROUGH_SPACING_M):
			_moving.append(_spawn(i * 7 + i / 3))
			var slot := Slot.new()
			slot.through_index = i
			slot.rank = fposmod(i * GOLDEN_STEP, 1.0)
			_through_slots.append(slot)
	for path in StreetCircuit.build(network, edge_pieces, junction_raises):
		var circuit := Circuit.new(path)
		var length := path.get_baked_length()
		var capacity := maxi(1, floori(length / LOCAL_SPACING_M))
		var seed_phase := fposmod(path.get_point_position(0).dot(Vector3(0.37, 0, 0.79)), 1.0)
		for i in capacity:
			var slot := Slot.new()
			slot.circuit = circuit
			slot.start_time = (float(i) + seed_phase) * circuit.times[-1] / capacity
			# Low-discrepancy order distributes light traffic along the circuit.
			slot.rank = fposmod(seed_phase + i * GOLDEN_STEP, 1.0)
			_slots.append(slot)
	_refresh_density(true)
	_process(0.0)
	# Save providers restore roads before buildings. Even a saved revision
	# equal to the old one must be sampled after the synchronous load.
	_last_revision = -2


func _follow_avenue(first: RoadSegment, network: RoadNetwork) -> void:
	var current := first
	var origin := first.get_start_position()
	while current != null and not _route.has(current):
		_route.append(current)
		if extends_at(current, current.get_end_position()):
			if origin.dot(_axis) * current.get_end_position().dot(_axis) < 0.0:
				if origin.dot(_axis) > 0:
					_route.reverse()
				return
			break
		var tip := network.get_road_node(current.end_node_id)
		current = null
		for id in tip.segment_ids:
			var next := network.get_segment(id)
			if next.start_node_id == tip.id and edge_axis(next) == _axis:
				current = next
				break
	_route.clear()


## Build a sparse 24 m field once per registry revision. Work scales with
## buildings and lane slots, never their product. Treat footprint × storeys as
## a floor-area estimate. Saturating each source limits the reach of towers.
static func _activity_field(registry: Object) -> Dictionary:
	var field := {}
	if registry == null or not registry.has_method(&"get_all"):
		return field
	var by_design := {}
	var sources := {}
	for raw in registry.call(&"get_all"):
		var instance := raw as BuildingInstance
		if instance == null or instance.blueprint == null:
			continue
		var design := instance.blueprint
		if not by_design.has(design):
			var area := design.footprint_area() * design.storeys()
			by_design[design] = clampf(0.45 + area / 240.0, 0.45, 10.0)
		var weight := float(by_design[design])
		var origin := instance.transform.origin
		var point := Vector2(origin.x, origin.z)
		var center := Vector2i((point / CELL_M).floor())
		# Combine occupied cells before spreading. At high densities the
		# cost depends on the developed area, not on the number of towers.
		sources[center] = float(sources.get(center, 0.0)) + weight
	var extent := ceili(INFLUENCE_M / CELL_M)
	for center: Vector2i in sources:
		var weight := float(sources[center])
		for x in range(center.x - extent, center.x + extent + 1):
			for y in range(center.y - extent, center.y + extent + 1):
				var cell := Vector2i(x, y)
				var distance := Vector2(cell - center).length() * CELL_M
				if distance < INFLUENCE_M:
					field[cell] = float(field.get(cell, 0.0)) + weight * (1.0 - distance / INFLUENCE_M)
	return field


static func _activity(field: Dictionary, point: Vector3) -> float:
	var cell := Vector2i((Vector2(point.x, point.z) / CELL_M).floor())
	var demand := float(field.get(cell, 0.0))
	return demand / (demand + 4.0)


func _refresh_density(force: bool = false) -> void:
	_poll = POLL_SECONDS
	var registry := ServiceLocator.get_service(&"buildings")
	var identity := registry.get_instance_id() if registry != null else 0
	var revision := int(registry.call(&"get_revision")) if registry != null and registry.has_method(&"get_revision") else -1
	if not force and identity == _last_registry and revision == _last_revision:
		return
	_last_registry = identity
	_last_revision = revision
	if _slots.is_empty() and _moving.is_empty():
		return
	var field := _activity_field(registry)
	var candidates: Array[Slot] = []
	for slot in _slots:
		slot.wanted = false
		var demand := _activity(field, slot.circuit.curve.sample_baked(slot.circuit.distance_at(slot.start_time)))
		slot.score = 0.11 + 0.89 * demand - slot.rank
		if slot.score > 0.0:
			candidates.append(slot)
	if candidates.size() > MAX_LOCAL:
		candidates.sort_custom(func(a: Slot, b: Slot) -> bool: return a.score > b.score)
	_local_count = mini(MAX_LOCAL, candidates.size())
	for i in _local_count:
		_select(candidates[i], force)

	# Through trips stay on the entire avenue. Estimate the activity along
	# its playable length only, so the scenic extensions never dilute demand.
	_through_count = 0
	if not _moving.is_empty():
		var origin := _route[0].get_start_position()
		var half := GridManager.get_bounds().end.x
		var bins := ceili(2.0 * half / CELL_M)
		var demand := 0.0
		for i in bins:
			var x := lerpf(-half, half, (float(i) + 0.5) / bins)
			demand += _activity(field, origin + _axis * (x - origin.dot(_axis)))
		var fill := clampf(demand * 1.5 / bins, 0.0, 1.0)
		for slot in _through_slots:
			slot.wanted = false
			if slot.rank < fill:
				_select(slot, force)
				_through_count += 1


func _select(slot: Slot, immediate: bool) -> void:
	slot.wanted = true
	if slot.car != null:
		return
	slot.car = _spawn(int(slot.rank * 391.0))
	slot.braking = false
	slot.car.transparency = 0.0 if immediate else 1.0
	_driving.append(slot)


func _process(delta: float) -> void:
	_poll -= delta
	if _poll <= 0.0:
		_refresh_density()
	var step := delta * GameClock.get_speed_index()
	_elapsed += step
	if step > 0.0 or delta == 0.0:
		for i in _moving.size():
			_moving[i].transform = _through_transform(i, false)
	for i in range(_driving.size() - 1, -1, -1):
		var slot := _driving[i]
		var car := slot.car
		car.transparency = move_toward(car.transparency, 0.0 if slot.wanted else 1.0, delta / FADE_SECONDS)
		if not slot.wanted and car.transparency >= 1.0:
			_beams.erase(car)
			car.free()
			slot.car = null
			_driving.remove_at(i)
			continue
		if step == 0.0 and delta > 0.0 and car.transform != Transform3D.IDENTITY:
			continue
		if slot.through_index >= 0:
			car.transform = _through_transform(slot.through_index, true)
		else:
			var curve := slot.circuit.curve
			var length := curve.get_baked_length()
			var d := slot.circuit.distance_at(slot.start_time + _elapsed)
			var slowing := slot.circuit.slowing_at(d)
			if slot.braking != slowing:
				slot.braking = slowing
				car.set_instance_shader_parameter(&"braking", 1.0 if slowing else 0.0)
			var front := curve.sample_baked(fposmod(d + 0.9, length))
			var rear := curve.sample_baked(fposmod(d - 0.9, length))
			var heading := front - rear
			if heading.length_squared() > 0.001:
				var point := curve.sample_baked(d)
				var y := _heights.height_at(Vector2(point.x, point.z))
				if is_finite(y):
					point.y = y
				car.transform = Transform3D(Basis.looking_at(heading), point)
	_beam_poll -= delta
	if _beam_poll <= 0.0:
		_beam_poll = 0.18
		_refresh_lights(Vehicles.night_at(GameClock.get_hour()))


func _through_transform(i: int, extra: bool) -> Transform3D:
	var dir := 1.0 if i % 2 == 0 else -1.0
	var speed := 11.0 if dir > 0 else 9.4
	var spacing := 4.0 * _span / _moving.size()
	# Extra trips slot halfway between existing vehicles, leaving at
	# least 13 m to either neighbour even after the visual timing jitter.
	var phase := spacing * 0.5 if extra else sin(i * 4.1) * 8.0
	var x := fposmod((i + 0.5) * spacing * 0.5 + _elapsed * speed + phase, 2.0 * _span) - _span
	x *= dir
	var segment := _route[mini(_through_limits.bsearch(x), _route.size() - 1)]
	var a := segment.get_start_position()
	var b := segment.get_end_position()
	var t := clampf((x - a.dot(_axis)) / (b - a).dot(_axis), 0, 1)
	var point := a.lerp(b, t)
	var direction := _axis * dir
	var right := direction.cross(Vector3.UP)
	if t == 0.0 or t == 1.0:
		point.y = maxf(point.y, 0.0) + RoadMeshBuilder.SURFACE_LIFT_M + RoadMeshBuilder.DRAPE_CLEARANCE_M
	else:
		point.y = _road_height(segment, point, right)
	point += (x - point.dot(_axis)) * _axis
	var outer_lane := (i % 3 == 0) != extra
	var offset := segment.profile.get_median_width() * 0.5 + (1.5 if outer_lane else 0.5) * segment.profile.lane_width
	return Transform3D(Basis.looking_at(direction), point + right * offset)


func _park(segment: RoadSegment, aprons: Dictionary, budget: int) -> int:
	var count := 0
	var cuts := RoadService.get_curb_cuts_for_segment(segment.id)
	var start := RoadRoot.trim_at(segment, segment.start_node_id, aprons)
	var end := RoadRoot.trim_at(segment, segment.end_node_id, aprons)
	var network := _heights.get_network() if _heights != null else null
	for band in segment.profile.get_bands():
		if band.kind != &"parking_l" and band.kind != &"parking_r":
			continue
		var offset := (float(band.a) + float(band.b)) * 0.5
		var side := -1 if band.kind == &"parking_l" else 1
		var slots := RoadMeshBuilder.parking_slots(segment, cuts, side, start, end, network)
		# The two sides are out of step after a junction; a row that goes on starts with its first bay.
		var i := 0 if side > 0 or slots.size() < 2 or network != null and RoadMeshBuilder.goes_on(network, segment, true) else 1
		while i < slots.size() and count < budget:
			if _park_at(segment, band, slots[i], offset, side):
				count += 1
				i += 2 if count % 3 == 1 else 3
			else:
				i += 1
	return count


## At a tight bend the inner bay can be shorter than the vehicle. Check
## the whole bounding box against its own side of the measured road.
static func fits_bay(segment: RoadSegment, band: Dictionary, distance: float, point: Vector3,
		facing: Vector3, box: AABB) -> bool:
	if not segment.is_curve and segment.control_points.size() <= 2:
		return true # every model fits a straight bay, see tests/test_vehicle_models.gd
	var line := PackedVector2Array()
	for i in 33:
		var pos := segment.sample_point(distance + (i - 16) * 0.25)
		line.append(Vector2(pos.x, pos.z))
	var side := 1.0 if band.kind == &"parking_r" else -1.0
	var basis := Basis.looking_at(facing * side)
	for x: float in [box.position.x, box.end.x]:
		for z: float in [box.position.z, box.end.z]:
			var p := point + basis * Vector3(x, 0.0, z)
			var q := Vector2(p.x, p.z)
			var nearest := PathShape.nearest(line, q)
			var lateral := side * float(nearest.distance)
			if lateral < band.a or lateral > band.b or not StreetZones.alongside(line, q):
				return false
	return true


func _park_at(segment: RoadSegment, band: Dictionary, distance: float, offset: float, side: int) -> bool:
	var point := segment.sample_point(distance)
	var facing := segment.sample_point(distance + 2.0) - segment.sample_point(distance - 2.0)
	facing = Vector3(facing.x, 0.0, facing.z).normalized()
	var right := facing.cross(Vector3.UP).normalized()
	point += right * offset
	var model := int(distance) + segment.id.hash()
	if not fits_bay(segment, band, distance, point, facing, Vehicles.mesh(model).get_aabb()):
		return false
	# Wheels stand on the street as it is drawn, also where it eases into a junction.
	var axle := facing * 1.4
	var front := _road_height(segment, point + axle, right)
	var rear := _road_height(segment, point - axle, right)
	point.y = (front + rear) * 0.5
	var car := _spawn(model, true)
	car.transform = Transform3D(Basis.looking_at((axle * 2.0 + Vector3.UP * (front - rear)) * side), point)
	return true


func _road_height(segment: RoadSegment, point: Vector3, right: Vector3) -> float:
	if _heights != null:
		var contact := _heights.height_at(Vector2(point.x, point.z))
		if is_finite(contact):
			return contact
	var half := segment.get_total_width() * 0.5
	var height := point.y
	for lateral in [-half, 0.0, half]:
		var probe: Vector3 = point + right * lateral
		height = maxf(height, TerrainService.get_height_at(probe.x, probe.z))
	return height + RoadMeshBuilder.SURFACE_LIFT_M + RoadMeshBuilder.DRAPE_CLEARANCE_M


func _spawn(index: int, parked := false) -> MeshInstance3D:
	var car := MeshInstance3D.new()
	car.mesh = Vehicles.mesh(index)
	Vehicles.paint(car, floori(float(index) / Vehicles.MODELS.size()) + index * 3)
	if not parked:
		Vehicles.switch_lamps(car, _night)
	add_child(car)
	return car


func _refresh_lights(night: bool) -> void:
	if _night != night:
		_night = night
		for car in _moving:
			Vehicles.switch_lamps(car, night)
		for slot in _driving:
			Vehicles.switch_lamps(slot.car, night)
	var camera := get_viewport().get_camera_3d() if night and is_inside_tree() else null
	var nearest: Array[MeshInstance3D] = []
	if camera != null:
		var eye := to_local(camera.global_position)
		for car in _moving:
			if car.position.distance_squared_to(eye) < BEAM_RANGE * BEAM_RANGE:
				nearest.append(car)
		for slot in _driving:
			if slot.car.transparency < 0.5 and slot.car.position.distance_squared_to(eye) < BEAM_RANGE * BEAM_RANGE:
				nearest.append(slot.car)
		if nearest.size() > BEAM_BUDGET:
			nearest.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool:
				return a.position.distance_squared_to(eye) < b.position.distance_squared_to(eye))
			nearest.resize(BEAM_BUDGET)
	var spare: Array[Node3D] = []
	for car: MeshInstance3D in _beams.keys():
		if not nearest.has(car):
			spare.append(_beams[car])
			_beams.erase(car)
	for car in nearest:
		if _beams.has(car):
			continue
		var pair: Node3D
		if spare.is_empty():
			pair = Vehicles.headlights()
			car.add_child(pair)
		else:
			pair = spare.pop_back()
			pair.reparent(car, false)
		var box := car.mesh.get_aabb()
		var height := clampf(box.size.y * 0.47, 0.52 * Vehicles.VISUAL_SCALE, 0.88 * Vehicles.VISUAL_SCALE)
		pair.position = Vector3(0, height, box.position.z - 0.04 * Vehicles.VISUAL_SCALE)
		_beams[car] = pair
	for pair in spare:
		pair.free()
