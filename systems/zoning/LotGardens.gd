extends Node3D
## Cosmetic, reproducible gardens. Layouts follow the actual house and parcel
## geometry, so a move, deletion or undo needs no extra command or save rows.
##
## The grass around them belongs to the terrain's GroundCover: it gets the garden paths from
## here, and says where a building being drawn needs the garden out of the way (BM4.1).
## The plants somewhere are others than before. All areas of one change together.
signal garden_changed(areas: Array[Rect2])

const SERVICE_KEY := &"lot_gardens"
const Kit := preload("res://scenes/world/GardenKit.gd")
const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
const BATCH_METRES := 60.0
## Garden plant -> library plant, moved by the shared wind.
const LIBRARY := {"oak": &"oak", "maple": &"maple", "copper": &"copper", "blossom": &"blossom",
	"fir": &"fir", "hedge": &"hedge", "rose": &"rose", "daisy": &"wildflower"}
## A plant this close to a temporary clearance, metres, steps aside for it.
const REACH := {"oak": 1.6, "maple": 1.6, "copper": 1.6, "blossom": 1.6, "fir": 1.6,
	"hedge": 0.5, "rose": 0.5, "daisy": 0.5, "mailbox": 0.2, "path": 0.0}
const PATH_HALF_WIDTH := 0.66
## For get_plants(): the metres round each kind that belong to it. LEAFY: as far as its drawn leaves reach.
const LEAFY := 0.0
const ROOM := {"oak": 0.4, "maple": 0.4, "copper": 0.4, "blossom": 0.4, "fir": 0.6, "hedge": LEAFY, "rose": LEAFY, "daisy": 0.2,
	"mailbox": 0.3, "path": 0.66}
## Air between a crown and a wall or the way to the door, metres.
const CROWN_GAP := 0.3
const FRAME_BUDGET_US := 3200
var manager: ParcelManager
var _revision := []
var _todo: Array[ZoneParcel] = []
var _batches := {}
var _posts := {}
var _registry: Object
var _player_fences: Object ## fences the player drew (BM6.3)
var _rng := RandomNumberGenerator.new()
var _lot: ZoneParcel
var _blocked: Array[Rect2] = []
var _fronts: Array[Rect2] = [] ## the lot's own buildings
var _decks: Array[PackedVector2Array] = [] ## floors and steps of porches, decks and balconies
var _paving: Array[Dictionary] = [] ## streets, junctions and turning circles around the lot
var _paths: Array[PackedVector2Array] = []
var _trees: Array[Vector2] = []
var _front := Vector2.UP
var _tile := Vector2i.ZERO
var _placed := {} ## the batches on show, with what steps aside: key -> {kind, transforms, nodes}
var _coming := {} ## the next ones, hidden until all are ready
var _waiting: Array = [] ## keys of _coming without nodes
var _moved: Array[Rect2] = [] ## clearances that changed meanwhile
var _ribbons := {} ## lot id -> garden paths found in this round
var _sent := {} ## path owner -> lines the ground cover has
var _cover: Object


func _enter_tree() -> void:
	ServiceLocator.register(SERVICE_KEY, self)


func _exit_tree() -> void:
	ServiceLocator.unregister(SERVICE_KEY, self)


## The plants on show that stand in a part of the world: x, z and the metres round it where
## nothing else should stand. The slabs of a garden's own walk count as well, fences do not.
func get_plants(area: Rect2) -> PackedVector3Array:
	var out := PackedVector3Array()
	for batch: Dictionary in _placed.values():
		if not ROOM.has(batch.kind) or not area.intersects(_area_of(batch), true):
			continue
		var room: float = ROOM[batch.kind]
		var leaves := crown_radius(batch.kind) if room == LEAFY else 0.0
		for pose: Transform3D in batch.transforms:
			if area.has_point(Vector2(pose.origin.x, pose.origin.z)):
				out.append(Vector3(pose.origin.x, pose.origin.z, room + leaves * pose.basis.x.length()))
	return out


static func _area_of(batch: Dictionary) -> Rect2:
	if not batch.has("area"):
		var poses: Array = batch.transforms
		var area := Rect2(poses[0].origin.x, poses[0].origin.z, 0.0, 0.0)
		for pose: Transform3D in poses:
			area = area.expand(Vector2(pose.origin.x, pose.origin.z))
		batch["area"] = area
	return batch["area"]


## Where the plants of two gardens differ, one area for each batch.
static func _differences(old: Dictionary, now: Dictionary) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var keys := old.duplicate()
	keys.merge(now)
	for key: String in keys:
		if not ROOM.has(keys[key].kind):
			continue
		var before: Array = old[key].transforms if old.has(key) else []
		var after: Array = now[key].transforms if now.has(key) else []
		if before == after:
			continue
		var there := {}
		for pose: Transform3D in before:
			there[pose.origin] = true
		var changed: Array[Vector3] = []
		for pose: Transform3D in after:
			if not there.erase(pose.origin):
				changed.append(pose.origin)
		changed.append_array(there.keys())
		if changed.is_empty():
			continue
		var area := Rect2(changed[0].x, changed[0].z, 0.0, 0.0)
		for point in changed:
			area = area.expand(Vector2(point.x, point.z))
		out.append(area)
	return out


func _process(_delta: float) -> void:
	if manager == null:
		return
	_registry = ServiceLocator.get_service(&"buildings")
	var buildings := int(_registry.call("get_revision")) if _registry != null and _registry.has_method("get_revision") else 0
	_player_fences = ServiceLocator.get_service(&"fences")
	var fences := int(_player_fences.call("get_revision")) if _player_fences != null and _player_fences.has_method("get_revision") else 0
	var latest := [GridManager.auto_gardens, manager.get_revision(), buildings, TerrainService.get_revision(), RoadService.get_revision(), fences]
	if _revision != latest:
		_revision = latest
		_todo.clear()
		if GridManager.auto_gardens:
			_todo = manager.get_parcels()
		_batches.clear()
		_posts.clear()
		_ribbons.clear()
		var canvas := TerrainService.get_canvas()
		if canvas != null:
			canvas.protection.update()
		_drop(_coming)
		_waiting.clear()
		if _todo.is_empty():
			_prepare()
			_publish()
			return
	var start := Time.get_ticks_usec()
	if _todo.is_empty():
		if not _waiting.is_empty():
			_build(start)
		return
	while not _todo.is_empty():
		_layout(_todo.pop_back())
		if Time.get_ticks_usec() - start >= FRAME_BUDGET_US:
			break
	if _todo.is_empty():
		_prepare()
		_build(start)


func _layout(parcel: ZoneParcel) -> void:
	if parcel == null or parcel.get_area() < 30 or parcel.zone == ZoneParcel.Zone.INDUSTRIAL:
		return
	_lot = parcel
	_rng.seed = String(parcel.id).hash()
	_blocked.clear()
	_fronts.clear()
	_decks.clear()
	_paths.clear()
	_trees.clear()
	var polygon := parcel.get_polygon()
	var center := parcel.get_centroid()
	_tile = Vector2i((center / BATCH_METRES).floor())
	var bounds := ZoneGeom.bounds(polygon)
	var canvas := TerrainService.get_canvas()
	_paving = canvas.protection.paving_near(bounds.grow(10.0)) if canvas != null else ([] as Array[Dictionary])
	var nearest := _street(center, 55)
	_front = center.direction_to(nearest.point) if not nearest.is_empty() else Vector2.UP
	# A planned lot can back onto a busier road outside its community. Its own street wins.
	var planned := parcel.is_community_lot() and not parcel.frontage_dir.is_zero_approx()
	if planned:
		_front = parcel.frontage_dir.normalized()
	var homes: Array = []
	if _registry != null and _registry.has_method("query_aabb"):
		for home: BuildingInstance in _registry.call("query_aabb", bounds.grow(6.0)): # the widest crown
			_blocked.append(home.get_aabb().grow(0.2))
			for porch: Dictionary in PathDoors.porches(home):
				for piece: Dictionary in porch["floors"]:
					_decks.append(piece["outline"])
			if Geometry2D.is_point_in_polygon(Vector2(home.transform.origin.x, home.transform.origin.z), polygon):
				homes.append(home)
				_fronts.append(home.get_aabb())
	for home: BuildingInstance in homes:
		# The way in belongs to the house, not to its garage or shed.
		if home.primary_id == &"":
			_entrances(home, polygon, planned)
	if not _paths.is_empty():
		_ribbons[parcel.id] = _paths.duplicate()
	var residential := parcel.zone == ZoneParcel.Zone.RESIDENTIAL
	var neighbours: Array[ZoneParcel] = []
	if residential and manager != null:
		neighbours = manager.parcels_in_rect(bounds.grow(0.1))
	var fence := "picket" if _rng.randf() < 0.45 else "cedar"
	var spacing := 1.75 if residential else 3.5
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var direction := a.direction_to(b)
		var inside := Vector2(-direction.y, direction.x)
		if not Geometry2D.is_point_in_polygon((a + b) * 0.5 + inside * 0.15, polygon):
			inside = -inside
		var length := a.distance_to(b)
		if length < 1.0:
			continue
		var frontage := inside.dot(_front) < -0.4
		if residential:
			_fence_line(a, b, frontage, fence, neighbours)
		var bays := clampi(roundi(length / spacing), 1, 50)
		var run := length / bays
		var angle := -direction.angle()
		for n in bays:
			var mid := a + direction * (n + 0.5) * run
			var bed := mid + inside * _rng.randf_range(0.85, 1.25)
			if _rng.randf() < (0.78 if frontage else 0.46) and _clear(bed, 0.63):
				var kind := "hedge"
				if frontage or _rng.randf() < 0.3:
					kind = "rose" if i % 2 else "daisy"
				_put(kind, bed, angle, Vector3.ONE * _rng.randf_range(0.72, 1.15))
	# Scatter trees near corners first, then fill larger lawns without rows.
	var budget := clampi(ceili(parcel.get_area() / 175.0), 1, 9)
	var species := ["maple", "oak", "blossom", "maple", "copper"]
	if GridManager.biome == "highlands":
		species = ["fir", "fir", "maple", "oak"]
	elif GridManager.biome == "prairie":
		species = ["oak", "copper", "maple"]
	var shrubs: Array[Vector2] = []
	for i in 30:
		if _trees.size() >= budget:
			break
		var point := bounds.position + bounds.size * Vector2(_rng.randf(), _rng.randf())
		if i < polygon.size():
			var corner := polygon[i]
			point = corner + corner.direction_to(center) * _rng.randf_range(3.3, 5.2)
		if not _clear(point, 1.7):
			continue
		var spaced := true
		for other in _trees:
			if point.distance_to(other) < 5:
				spaced = false
				break
		if spaced:
			var tree: String = species[_rng.randi_range(0, species.size() - 1)]
			var yaw := _rng.randf_range(0, TAU)
			var size := _rng.randf_range(0.78, 1.15)
			if homes.is_empty():
				# A lot without a building keeps the garden it always had. Only a crown that would
				# reach a neighbour's wall gives way to a shrub; it still counts as a tree, so
				# that all the others stay where they were.
				_trees.append(point)
				var fits := _crown_off_walls(point, crown_radius(tree) * size)
				_put(tree if fits else ["hedge", "rose", "daisy"][_trees.size() % 3], point, yaw, Vector3.ONE * size * (1.0 if fits else 0.9))
			elif _crown_fits(point, crown_radius(tree) * size):
				_trees.append(point)
				_put(tree, point, yaw, Vector3.ONE * size)
			elif shrubs.size() < budget + 2 and shrubs.all(func(other: Vector2) -> bool: return point.distance_to(other) > 2.5):
				shrubs.append(point)
				_put(["hedge", "rose", "daisy"][shrubs.size() % 3], point, yaw, Vector3.ONE * size * 0.9)


## Metres from the trunk to the outermost leaf at size 1.
static func crown_radius(kind: String) -> float:
	var box := Plants.mesh(LIBRARY[kind], 0, 0).get_aabb()
	return maxf(maxf(-box.position.x, box.end.x), maxf(-box.position.z, box.end.z))


## No leaf over a roof, on this lot or next door.
func _crown_off_walls(pos: Vector2, radius: float) -> bool:
	return _blocked.all(func(rect: Rect2) -> bool:
		return pos.distance_to(pos.clamp(rect.position, rect.end)) >= radius + CROWN_GAP)


## No leaf over a roof or above the way to the door, and no tree between a front and its
## street: that strip belongs to shrubs and flowers.
func _crown_fits(pos: Vector2, radius: float) -> bool:
	if not _crown_off_walls(pos, radius):
		return false
	var side := _front.orthogonal()
	for rect in _fronts:
		var away := pos - rect.get_center()
		var half := rect.size * 0.5
		if away.dot(_front) > 0.0 and absf(away.dot(side)) < absf(half.x * side.x) + absf(half.y * side.y) + radius:
			return false
	return _away_from_path(pos, radius)


## Partition a property line wherever a neighbour begins or ends. Each
## shared interval has one stable owner, independent of registration order.
func _fence_line(a: Vector2, b: Vector2, frontage: bool, kind: String, neighbours: Array[ZoneParcel]) -> void:
	var length := a.distance_to(b)
	var axis := a.direction_to(b)
	var breaks := PackedFloat32Array([0.0, length])
	var shared: Array[Dictionary] = []
	for other in neighbours:
		if other.id == _lot.id or other.zone != ZoneParcel.Zone.RESIDENTIAL or other.get_area() < 30:
			continue
		var polygon := other.get_polygon()
		for i in polygon.size():
			var p := polygon[i] - a
			var q := polygon[(i + 1) % polygon.size()] - a
			if absf(p.cross(axis)) > 0.012 or absf(q.cross(axis)) > 0.012:
				continue
			var lo := maxf(0.0, minf(p.dot(axis), q.dot(axis)))
			var hi := minf(length, maxf(p.dot(axis), q.dot(axis)))
			if hi - lo < 0.04:
				continue
			breaks.append(lo)
			breaks.append(hi)
			shared.append({"lo": lo, "hi": hi, "owned": String(_lot.id) < String(other.id)})
	# Where the player drew a fence along the line, that one stands alone.
	var drawn: Array[Vector2] = []
	if _player_fences != null and _player_fences.has_method("covered_spans"):
		drawn = _player_fences.call("covered_spans", a, b)
	for span in drawn:
		breaks.append(span.x)
		breaks.append(span.y)
	breaks.sort()
	for i in breaks.size() - 1:
		var start := breaks[i]
		var stop := breaks[i + 1]
		if stop - start < 0.04:
			continue
		var middle := (start + stop) * 0.5
		var build := not frontage
		for span in shared:
			if middle > span.lo and middle < span.hi:
				build = span.owned
				break
		if not build or drawn.any(func(span: Vector2) -> bool: return middle > span.x and middle < span.y):
			continue
		var count := maxi(1, roundi((stop - start) / 1.75))
		var step := (stop - start) / count
		for n in count:
			var left := a + axis * (start + n * step)
			var right := a + axis * (start + (n + 1) * step)
			var mid := (left + right) * 0.5
			if not _on_land(mid) or not _on_land(left) or not _on_land(right) or not _away_from_path(mid, step * 0.5):
				continue
			var clear := true
			for rect in _blocked:
				if rect.has_point(mid) or rect.has_point(left) or rect.has_point(right):
					clear = false
					break
			if not clear:
				continue
			var h0 := _height(left)
			var h1 := _height(right)
			if absf(h0 - h1) > 0.65 or minf(h0, h1) < -0.1:
				continue
			# Shear the rails along the terrain while keeping pickets vertical.
			var basis := Basis(Vector3.UP, -axis.angle())
			basis.x = Vector3(axis.x * step, h1 - h0, axis.y * step)
			_instance(kind, Transform3D(basis, Vector3(mid.x, (h0 + h1) * 0.5, mid.y)))
			for pos: Vector2 in [left, right]:
				var key := Vector2i((pos * 100.0).round())
				if not drawn.is_empty() and bool(_player_fences.call("covers", pos)):
					continue # its own post stands there
				if not _posts.has(key):
					_posts[key] = true
					_put("post", pos)


## `planned`: the lot belongs to a community, so only a door on its own street gets a
## path; a back door never opens one to a road behind the lot.
func _entrances(home: BuildingInstance, outline: PackedVector2Array, planned := false) -> void:
	var house := home.blueprint
	if house == null or house.floors.is_empty():
		return
	for wall in house.floors[0].walls:
		for opening in wall.openings:
			if str(opening.get("kind", "")) != "door":
				continue
			var door := wall.start_pt.lerp(wall.end_pt, float(opening.t)) - house.footprint_centroid()
			var world := home.transform * Vector3(door.x, 0, door.y)
			var start := Vector2(world.x, world.z)
			var along := wall.end_pt - wall.start_pt
			var facing := home.transform.basis * Vector3(along.y, 0, -along.x)
			var normal := Vector2(facing.x, facing.z).normalized()
			if planned and normal.dot(_lot.frontage_dir.normalized()) < 0.7:
				continue
			var at_door := start
			if not _decks.is_empty():
				start = _off_porch(home, start, normal)
				if start != at_door:
					_front = normal
				if not start.is_finite() or _paths.any(func(path: PackedVector2Array) -> bool: return path[0].distance_to(start) < 0.1):
					continue # no way down, or two doors on one porch
			var length := 100.0
			for i in outline.size():
				var hit: Variant = Geometry2D.segment_intersects_segment(start, start + normal * 100, outline[i], outline[(i + 1) % outline.size()])
				if hit is Vector2:
					length = minf(length, start.distance_to(hit))
			if length < 0.5 or length > 35:
				continue
			_front = normal
			if PathDoors.is_reached(start) or PathDoors.is_reached(at_door):
				continue # the player laid a path to this door
			var end := start + normal * length
			# Continue through a short grass verge to the sidewalk. Never pave
			# over the neighbouring parcel or send a path across open land.
			var gate := end
			var edge := _street(end, 18.0)
			if not edge.is_empty() and end.direction_to(edge.point).dot(normal) > 0.98:
				var road := RoadService.get_segment(edge.segment_id)
				var gap := float(edge.distance) - road.get_total_width() * 0.5
				if gap > 0 and gap < 9.0:
					var open := true
					for n in ceili(gap * 2):
						if manager.parcel_at(end + normal * (n + 0.5) * 0.5) != null:
							open = false
							break
					if open:
						length += gap
						end = start + normal * length
			# A turning circle can cut into the lot: the path ends where the paving starts.
			var free := _free_run(start, normal, length)
			if free < 0.5:
				continue
			if free < length:
				length = free
				end = start + normal * length
				if start.distance_to(gate) > length:
					gate = end
			_paths.append(PackedVector2Array([start, end]))
			var count := ceili(length / 1.15)
			for i in count:
				var pos := start.lerp(end, (i + 0.5) / count)
				if _on_land(pos):
					_put("path", pos, -normal.angle(), Vector3(length / count - 0.035, 1, 1.32), 0.045)
			var side := Vector2(-normal.y, normal.x)
			var mailbox := gate - normal * 0.85 + side * 1.17
			if _on_deck(mailbox, REACH["mailbox"]):
				mailbox -= side * 2.34
			if _lot.zone == ZoneParcel.Zone.RESIDENTIAL and _clear(mailbox, 0.25):
				_put("mailbox", mailbox, -normal.angle() + PI / 2)
			for sign_value in [-1.0, 1.0]:
				for n in mini(count, 4):
					var pos: Vector2 = start + normal * (0.95 + n * 0.93) + side * sign_value * 1.38
					if _clear(pos, 0.51):
						_put("rose" if n % 2 else "hedge", pos, 0, Vector3.ONE * 0.85)


## Where the walk to a door begins: at the door, or outside its porch at the foot of the steps. INF when nothing leads down.
func _off_porch(home: BuildingInstance, door: Vector2, normal: Vector2) -> Vector2:
	for row in PathDoors.of(home):
		if not row.has("door") or door.distance_to(row["door"]) > 0.1:
			continue
		if row.has("shut"):
			return Vector2.INF
		var start: Vector2 = row["at"]
		if row.has("way"):
			var away: Vector2 = row["normal"] # steps at the side: the walk passes their landing
			return start + (away * (PATH_HALF_WIDTH + 0.04) - normal * float(row["width"]) * 0.5) * absf(away.cross(normal))
		for i in 150: # a patio
			if not _on_deck(start + normal * 0.05, 0.0):
				break
			start += normal * 0.1
		return start
	return door


func _height(pos: Vector2) -> float:
	return TerrainService.get_height_at(pos.x, pos.y)


## Metres from `start` along `normal` to the first paving, at most `length`.
func _free_run(start: Vector2, normal: Vector2, length: float) -> float:
	var free := 0.0
	while free < length:
		var next := minf(free + 0.25, length)
		if ProtectionMap.on_paving(_paving, start + normal * next):
			for i in 5:
				var middle := (free + next) * 0.5
				if ProtectionMap.on_paving(_paving, start + normal * middle):
					next = middle
				else:
					free = middle
			return free
		free = next
	return length


## The nearest thing a lot can face; a garden path is none.
func _street(pos: Vector2, reach: float) -> Dictionary:
	var network := RoadService.get_network()
	return network.nearest_street(pos, reach) if network != null else {}


## `radius`: how far the piece reaches around `pos`; all of it stays off the paving.
func _on_land(pos: Vector2, radius := 0.0) -> bool:
	if _height(pos) < -0.1 or ProtectionMap.on_paving(_paving, pos, radius):
		return false
	var road := RoadService.nearest_segment(pos, 10.0)
	if road.is_empty():
		return true
	var segment := RoadService.get_segment(road.segment_id)
	if segment == null:
		return true
	if segment.profile != null and segment.profile.is_surfaced():
		if float(road.distance) <= segment.get_total_width() * 0.5 + radius:
			return false
		road = _street(pos, 10.0) # a street may lie just behind the path
		segment = RoadService.get_segment(road.segment_id) if not road.is_empty() else null
	return segment == null or float(road.distance) > segment.get_total_width() * 0.5


func _away_from_path(pos: Vector2, radius: float) -> bool:
	for path in _paths:
		if pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, path[0], path[1])) < 0.68 + radius:
			return false
	return true


func _clear(pos: Vector2, radius: float) -> bool:
	for rect in _blocked:
		if rect.grow(radius).has_point(pos):
			return false
	return Geometry2D.is_point_in_polygon(pos, _lot.get_polygon()) and _lot.distance_to_boundary(pos) >= radius and _away_from_path(pos, radius) and _on_land(pos, radius)


func _put(kind: String, pos: Vector2, yaw := 0.0, dimensions := Vector3.ONE, lift := 0.0) -> void:
	# Left out here and not in _clear(): the rest of the garden stays where it was.
	if kind != "post" and _on_deck(pos, float(REACH.get(kind, 0.0))):
		return
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(dimensions)
	_instance(kind, Transform3D(basis, Vector3(pos.x, _height(pos) + lift, pos.y)))


func _on_deck(pos: Vector2, radius: float) -> bool:
	for outline in _decks:
		if Geometry2D.is_point_in_polygon(pos, outline):
			return true
		for i in outline.size():
			if pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, outline[i], outline[(i + 1) % outline.size()])) < radius:
				return true
	return false


func _instance(kind: String, pose: Transform3D) -> void:
	var key := "%s/%s" % [_tile, kind]
	if not _batches.has(key):
		_batches[key] = {"kind": kind, "transforms": []}
	_batches[key].transforms.append(pose)


func _prepare() -> void:
	_coming = _batches
	_batches = {}
	_waiting = _coming.keys()
	_moved.clear()
	_bind_cover()


## Make the new batches, hidden, over as many frames as the budget asks for.
func _build(start: int) -> void:
	while not _waiting.is_empty():
		var batch: Dictionary = _coming[_waiting.pop_back()]
		_show(batch)
		for node: Node3D in batch.nodes:
			node.visible = false
		if Time.get_ticks_usec() - start >= FRAME_BUDGET_US:
			break
	if _waiting.is_empty():
		_publish()


## All gardens change in the same frame.
func _publish() -> void:
	var news := _differences(_placed, _coming)
	_drop(_placed)
	_placed = _coming
	_coming = {}
	for batch: Dictionary in _placed.values():
		for node: Node3D in batch.nodes:
			node.visible = true
	if not _moved.is_empty():
		_clearance_changed(_moved.duplicate())
		_moved.clear()
	_send_paths()
	if not news.is_empty():
		garden_changed.emit(news)


func _drop(batches: Dictionary) -> void:
	for batch: Dictionary in batches.values():
		for node: Node in batch.get("nodes", []):
			node.queue_free()
	batches.clear()


## Only the lots whose way in is new, moved or gone.
func _send_paths() -> void:
	if _cover == null or not is_instance_valid(_cover):
		return
	var now := {}
	for id: StringName in _ribbons:
		var owner_key := StringName("garden:%s" % id)
		now[owner_key] = _ribbons[id]
		if _sent.get(owner_key) == _ribbons[id]:
			continue
		var ribbons: Array[Dictionary] = []
		for line: PackedVector2Array in _ribbons[id]:
			ribbons.append({"points": line, "half_width": PATH_HALF_WIDTH, "feather": 0.18})
		_cover.call("set_paths", owner_key, ribbons)
	for owner_key: StringName in _sent:
		if not now.has(owner_key):
			_cover.call("clear_paths", owner_key)
	_sent = now


func _bind_cover() -> void:
	var found: Object = ServiceLocator.get_service(&"ground_cover")
	if found == _cover and is_instance_valid(_cover):
		return
	_cover = found
	_sent = {}
	if _cover != null:
		_cover.connect(&"clearance_changed", _clearance_changed)


## Only the batches with something in the changed places are drawn again.
func _clearance_changed(areas: Array[Rect2]) -> void:
	if not _coming.is_empty():
		_moved.append_array(areas)
	for key: String in _placed:
		var batch: Dictionary = _placed[key]
		var reach: float = REACH.get(batch.kind, 0.1)
		var touched := false
		for area in areas:
			area = area.grow(reach)
			for pose: Transform3D in batch.transforms:
				if area.has_point(Vector2(pose.origin.x, pose.origin.z)):
					touched = true
					break
			if touched:
				break
		# The same number may still be other plants while a drag goes on.
		if touched:
			var poses := _standing(batch)
			if poses != batch.standing:
				for node: Node in batch.nodes:
					node.queue_free()
				_show(batch, poses)


## The part of a batch that no temporary clearance covers.
func _standing(batch: Dictionary) -> Array:
	if _cover == null or not is_instance_valid(_cover):
		return batch.transforms
	var reach: float = REACH.get(batch.kind, 0.1)
	return batch.transforms.filter(func(pose: Transform3D) -> bool:
		return not _cover.call("is_cleared", Vector2(pose.origin.x, pose.origin.z), reach))


func _show(batch: Dictionary, poses: Array = _standing(batch)) -> void:
	batch.standing = poses
	batch.shown = poses.size()
	batch.nodes = []
	if poses.is_empty():
		return
	var kind: String = batch.kind
	if not LIBRARY.has(kind):
		var node := _add(batch, Kit.mesh(kind), poses)
		node.visibility_range_end = 305.0
		node.visibility_range_end_margin = 20.0
		return
	var id: StringName = LIBRARY[kind]
	var info := Plants.info(id)
	var spread := BATCH_METRES * 0.7
	var from := 0.0
	for level in Plants.lods(id):
		var node := _add(batch, Plants.mesh(id, 0, level), poses)
		node.visibility_range_begin = from
		from = float(info.ends[level]) + spread
		if level < Plants.lods(id) - 1:
			node.visibility_range_end = from
		else:
			node.visibility_range_end = 520.0 if info.group == &"tree" else 305.0
			node.visibility_range_end_margin = 20.0
		if level > int(info.shadow):
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _add(batch: Dictionary, mesh: Mesh, poses: Array) -> MultiMeshInstance3D:
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = mesh
	instances.instance_count = poses.size()
	for i in poses.size():
		instances.set_instance_transform(i, poses[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = instances
	add_child(node)
	batch.nodes.append(node)
	return node
