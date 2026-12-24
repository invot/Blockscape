extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/people.gd"
## What is really drawn in the city, vertex by vertex, against the lot polygon, the band people
## walk on, the drawn ribbons of garden paths and the drawn garden plants. Asks nothing of BM9.1.
## real.gd: 30 lots as built, then pushed to the street.

const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const MORE := [[&"suburban", 10.0, 8.0, 2, &"residential", ""], [&"craftsman", 10.0, 8.0, 2, &"residential", ""], [&"brick", 10.0, 8.0, 2, &"residential", ""], [&"contemporary", 10.0, 8.0, 2, &"residential", ""]]
var toward := 0.0 ## metres to the street; moves what is measured: the proof that the measurement sees something
var _corners := {}
var worst := [0.0]


func settled() -> void:
	for i in 600:
		await frames(2)
		if not lane.registry._details.is_processing():
			break
	await frames(10)


func corners_of(mesh: Mesh) -> PackedVector3Array:
	if not _corners.has(mesh):
		var seen := {}
		for s in mesh.get_surface_count():
			for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				seen[v.snappedf(0.005)] = true
		_corners[mesh] = PackedVector3Array(seen.keys())
	return _corners[mesh]


## Outline from above of what is lower than `head` over the ground.
func outline(at: Transform3D, mesh: Mesh, head: float) -> Array:
	var flat := PackedVector2Array()
	var low := INF
	var base := TerrainService.get_height_at(at.origin.x, at.origin.z)
	for v in corners_of(mesh):
		var p := at * v
		low = minf(low, p.y - base)
		if p.y - base < head:
			flat.append(Vector2(p.x, p.z))
	return [Geometry2D.convex_hull(flat) if flat.size() > 2 else PackedVector2Array(), low]


## [{item, foot, low, at}] of every detail in the district.
func shown_items() -> Array:
	var names := {}
	for id: StringName in Decor.ids():
		names[Decor.mesh(id, 0)] = String(id)
	var out := []
	for shown: MultiMeshInstance3D in lane.registry._details.find_children("*", "MultiMeshInstance3D", true, false):
		if shown.visibility_range_begin > 0.0 or shown.is_queued_for_deletion():
			continue
		for i in shown.multimesh.instance_count:
			var at := shown.global_transform * shown.multimesh.get_instance_transform(i)
			var one := outline(at, shown.multimesh.mesh, 2.0)
			if not (one[0] as PackedVector2Array).is_empty():
				out.append({"item": names.get(shown.multimesh.mesh, "house_number"), "foot": one[0], "low": one[1], "at": Vector2(at.origin.x, at.origin.z)})
	return out


func shrubs() -> Array:
	var out := []
	for node in main.find_children("*", "Node3D", true, false):
		if node.get_script() == null or not str(node.get_script().resource_path).ends_with("LotGardens.gd"):
			continue
		for batch: Dictionary in node._placed.values():
			if batch.kind in ["hedge", "rose", "mailbox", "oak", "maple", "copper", "blossom", "fir"]:
				for shown: Node in batch.nodes:
					if shown is MultiMeshInstance3D and shown.visibility_range_begin <= 0.0:
						for i in shown.multimesh.instance_count:
							var one := outline(shown.global_transform * shown.multimesh.get_instance_transform(i), shown.multimesh.mesh, 1.2)
							if not (one[0] as PackedVector2Array).is_empty():
								out.append([batch.kind, one[0]])
	return out


func home_of(at: Vector2) -> BuildingInstance:
	var best: BuildingInstance = null
	var near := INF
	for house in lane.registry.get_all():
		var rect: Rect2 = house.get_aabb()
		var away := at.distance_to(at.clamp(rect.position, rect.end))
		if away < near:
			near = away
			best = house
	return best


## {what: [count, worst metres]}, only what stands on the ground or a floor low down; `hung` apart.
func audit(when: String) -> int:
	var graph: SidewalkGraph = (ServiceLocator.get_service(&"mobility") as MobilityService).get_sidewalk_graph()
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var ribbons := ServiceLocator.get_service(&"path_surfaces")
	var all := shown_items()
	var green := shrubs()
	var bad := {}
	var hung := {}
	var by := {}
	for item: Dictionary in all:
		var foot: PackedVector2Array = item["foot"]
		var house := home_of(item["at"])
		var lot := parcels.get_parcel(house.parcel_id)
		var stands: bool = item["low"] < 0.35
		if toward > 0.0:
			foot = Transform2D(0.0, lot.frontage_dir * toward) * foot
		by[item["item"]] = by.get(item["item"], 0) + 1
		var into: Dictionary = bad if stands else hung
		var past := 0.0
		for p in foot:
			if not Geometry2D.is_point_in_polygon(p, lot.polygon):
				past = maxf(past, lot.distance_to_boundary(p) if lot.distance_to_boundary(p) > 0.0 else -lot.distance_to_boundary(p))
		note(into, "%s past the lot" % item["item"], past, house)
		for row: Dictionary in graph.get_walk_lines():
			if row["tag"] == "P":
				continue
			var line := PackedVector2Array()
			for p: Vector3 in row["points"]:
				line.append(Vector2(p.x, p.z))
			note(into, "%s on the sidewalk" % item["item"], float(row["half"]) - gap(foot, line), house)
		var bounds := Rect2(foot[0], Vector2.ZERO)
		for p in foot:
			bounds = bounds.expand(p)
		for row: Dictionary in ribbons.get_ribbons(bounds.grow(0.5)):
			var points: PackedVector2Array = row["points"]
			for i in points.size() - 1:
				note(into, "%s on a path" % item["item"], minf(row["half_widths"][i], row["half_widths"][i + 1]) - gap(foot, PackedVector2Array([points[i], points[i + 1]])), house)
		if stands:
			for plant: Array in green:
				var both := Geometry2D.intersect_polygons(foot, plant[1])
				for piece in both:
					var size := Rect2(piece[0], Vector2.ZERO)
					for p: Vector2 in piece:
						size = size.expand(p)
					note(bad, "%s in %s" % [item["item"], plant[0]], minf(size.size.x, size.size.y), house)
					if toward == 0.0 and minf(size.size.x, size.size.y) > minf(worst[0], 0.33) and not worst.any(func(w: Variant) -> bool: return w is Vector2 and w.distance_to(item["at"]) < 3.0):
						worst[0] = minf(size.size.x, size.size.y)
						worst.append(item["at"])
	print("INFO %s: %d items below 2 m, %d kinds | standing %s | on a wall %s" % [when, all.size(), by.size(), bad, hung])
	return bad.size()


func note(into: Dictionary, what: String, metres: float, house: BuildingInstance) -> void:
	if metres > 0.02:
		var row: Array = into.get(what, [0, 0.0, ""])
		into[what] = [row[0] + 1, maxf(row[1], snappedf(metres, 0.01)), house.blueprint.name if metres > row[1] else row[2]]


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	camera = main.get_node("%RTSCamera3D")
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var free := lots()
	var made := []
	var kinds := KINDS + MORE
	for round in int(arg(1, "1")):
		for n in free.size():
			var house := build_on(free[n], styled((KINDS if arg(2) != "more" else MORE + KINDS)[n % (7 if arg(2) != "more" else 11)]))
			if house != null:
				made.append([house, free[n], n])
	await frames(200)
	await settled()
	check(audit("as built, %d houses" % made.size()) == 0, "as built")
	toward = 3.0
	check(audit("control: everything measured 3 m nearer to the street") > 5, "the measurement sees a shift of 3 m")
	toward = 0.0
	for one: Array in made:
		if one[2] in [11, 28, 29]:
			await see("real_built_%d" % one[2], one[0], one[1])
	for i in range(1, mini(worst.size(), 4)):
		var spot := Vector3(worst[i].x, TerrainService.get_height_at(worst[i].x, worst[i].y), worst[i].y)
		var out := home_of(worst[i])
		var way := (out.transform.basis * Vector3(0.5, 0, -1)).normalized()
		camera.global_position = spot + way * 3.2 + Vector3.UP * 1.9
		camera.look_at(spot + Vector3.UP * 0.4)
		await frames(20)
		await shot("real_shrub_%d" % i)
	for one: Array in made:
		one.append(pushed(one[0], one[1]))
	await frames(200)
	await settled()
	print("INFO pushed by ", made.map(func(one: Array) -> float: return one[3]))
	check(audit("pushed to the street") == 0, "pushed to the street")
	for one: Array in made:
		if one[2] in [7, 10, 8]:
			await see("real_pushed_%d" % one[2], one[0], one[1])
	print("RESULT real faults %d" % faults)
