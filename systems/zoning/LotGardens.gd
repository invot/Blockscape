extends Node3D
## Cosmetic, reproducible gardens. Layouts follow the actual house and parcel
## geometry, so a move, deletion or undo needs no extra command or save rows.
const Kit := preload("res://scenes/world/GardenKit.gd")
const BATCH_METRES := 120.0
const FRAME_BUDGET_US := 3200
var manager: ParcelManager
var _revision := []
var _todo: Array[ZoneParcel] = []
var _batches := {}
var _posts := {}
var _registry: Object
var _rng := RandomNumberGenerator.new()
var _lot: ZoneParcel
var _blocked: Array[Rect2] = []
var _paths: Array[PackedVector2Array] = []
var _trees: Array[Vector2] = []
var _front := Vector2.UP
var _tile := Vector2i.ZERO


func _process(_delta: float) -> void:
	if manager == null:
		return
	_registry = ServiceLocator.get_service(&"buildings")
	var buildings := int(_registry.call("get_revision")) if _registry != null and _registry.has_method("get_revision") else 0
	var latest := [GridManager.auto_gardens, manager.get_revision(), buildings, TerrainService.get_revision(), RoadService.get_revision()]
	if _revision != latest:
		_revision = latest
		_todo.clear()
		if GridManager.auto_gardens:
			_todo = manager.get_parcels()
		_batches.clear()
		_posts.clear()
		if _todo.is_empty():
			_publish()
			return
	if _todo.is_empty():
		return
	var start := Time.get_ticks_usec()
	while not _todo.is_empty():
		_layout(_todo.pop_back())
		if Time.get_ticks_usec() - start >= FRAME_BUDGET_US:
			break
	if _todo.is_empty():
		_publish()


func _layout(parcel: ZoneParcel) -> void:
	if parcel == null or parcel.get_area() < 30 or parcel.zone == ZoneParcel.Zone.INDUSTRIAL:
		return
	_lot = parcel
	_rng.seed = String(parcel.id).hash()
	_blocked.clear()
	_paths.clear()
	_trees.clear()
	var polygon := parcel.get_polygon()
	var center := parcel.get_centroid()
	_tile = Vector2i((center / BATCH_METRES).floor())
	var bounds := ZoneGeom.bounds(polygon)
	var nearest := RoadService.nearest_segment(center, 55)
	_front = center.direction_to(nearest.point) if not nearest.is_empty() else Vector2.UP
	# A planned lot can back onto a busier road outside its community. Its own street wins.
	var planned := parcel.is_community_lot() and not parcel.frontage_dir.is_zero_approx()
	if planned:
		_front = parcel.frontage_dir.normalized()
	var homes: Array = []
	if _registry != null and _registry.has_method("query_aabb"):
		for home: BuildingInstance in _registry.call("query_aabb", bounds.grow(2.0)):
			_blocked.append(home.get_aabb().grow(0.2))
			if Geometry2D.is_point_in_polygon(Vector2(home.transform.origin.x, home.transform.origin.z), polygon):
				homes.append(home)
	for home: BuildingInstance in homes:
		_entrances(home, polygon, planned)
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
			_trees.append(point)
			var tree: String = species[_rng.randi_range(0, species.size() - 1)]
			_put(tree, point, _rng.randf_range(0, TAU), Vector3.ONE * _rng.randf_range(0.78, 1.15))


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
		if not build:
			continue
		var count := maxi(1, roundi((stop - start) / 1.75))
		var step := (stop - start) / count
		for n in count:
			var left := a + axis * (start + n * step)
			var right := a + axis * (start + (n + 1) * step)
			var mid := (left + right) * 0.5
			if not _on_land(mid) or not _away_from_path(mid, step * 0.5):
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
			var length := 100.0
			for i in outline.size():
				var hit: Variant = Geometry2D.segment_intersects_segment(start, start + normal * 100, outline[i], outline[(i + 1) % outline.size()])
				if hit is Vector2:
					length = minf(length, start.distance_to(hit))
			if length < 0.5 or length > 35:
				continue
			_front = normal
			var end := start + normal * length
			# Continue through a short grass verge to the sidewalk. Never pave
			# over the neighbouring parcel or send a path across open land.
			var gate := end
			var edge := RoadService.nearest_segment(end, 18.0)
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
			_paths.append(PackedVector2Array([start, end]))
			var count := ceili(length / 1.15)
			for i in count:
				var pos := start.lerp(end, (i + 0.5) / count)
				if _on_land(pos):
					_put("path", pos, -normal.angle(), Vector3(length / count - 0.035, 1, 1.32), 0.045)
			var side := Vector2(-normal.y, normal.x)
			var mailbox := gate - normal * 0.85 + side * 1.17
			if _lot.zone == ZoneParcel.Zone.RESIDENTIAL and _clear(mailbox, 0.25):
				_put("mailbox", mailbox, -normal.angle() + PI / 2)
			for sign_value in [-1.0, 1.0]:
				for n in mini(count, 4):
					var pos: Vector2 = start + normal * (0.95 + n * 0.93) + side * sign_value * 1.38
					if _clear(pos, 0.51):
						_put("rose" if n % 2 else "hedge", pos, 0, Vector3.ONE * 0.85)


func _height(pos: Vector2) -> float:
	return TerrainService.get_height_at(pos.x, pos.y)


func _on_land(pos: Vector2) -> bool:
	if _height(pos) < -0.1:
		return false
	var road := RoadService.nearest_segment(pos, 10.0)
	if road.is_empty():
		return true
	var segment := RoadService.get_segment(road.segment_id)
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
	return Geometry2D.is_point_in_polygon(pos, _lot.get_polygon()) and _lot.distance_to_boundary(pos) >= radius and _away_from_path(pos, radius) and _on_land(pos)


func _put(kind: String, pos: Vector2, yaw := 0.0, dimensions := Vector3.ONE, lift := 0.0) -> void:
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(dimensions)
	_instance(kind, Transform3D(basis, Vector3(pos.x, _height(pos) + lift, pos.y)))


func _instance(kind: String, pose: Transform3D) -> void:
	var key := "%s/%s" % [_tile, kind]
	if not _batches.has(key):
		_batches[key] = {"kind": kind, "transforms": []}
	_batches[key].transforms.append(pose)

func _publish() -> void:
	for child in get_children():
		child.queue_free()
	for batch: Dictionary in _batches.values():
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = Kit.mesh(batch.kind)
		instances.instance_count = batch.transforms.size()
		for i in instances.instance_count:
			instances.set_instance_transform(i, batch.transforms[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = instances
		node.visibility_range_end = 520.0 if batch.kind in ["fir", "oak", "maple", "blossom", "copper"] else 305.0
		node.visibility_range_end_margin = 20.0
		add_child(node)
	_batches.clear()
