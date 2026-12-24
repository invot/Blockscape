extends "res://agent-runs/build-mode/wave-8/BM8.5.evidence/probe/beds.gd"
## Retired: works the design out without its place in the city. Use real.gd and pathway.gd.
## Furniture against people. Buildings of every kind at full density, where the game puts them and
## pushed to the street as far as Build allows: does any item reach the band people walk on, a
## path, another lot, a wall or a garden shrub? Then a path drawn with the mouse past the tables.
## people.gd [fall of the ground]

const Family := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const KINDS := [[&"commercial", 12.0, 9.0, 2, &"commercial", "cafe"], [&"commercial", 10.0, 9.0, 2, &"commercial", "shop"], [&"cottage", 9.0, 7.0, 2, &"residential", ""],
	[&"urban", 14.0, 10.0, 5, &"residential", ""], [&"civic", 12.0, 9.0, 2, &"civic", "office"], [&"industrial", 14.0, 10.0, 1, &"industrial", ""], [&"victorian", 9.0, 8.0, 2, &"residential", ""]]


func styled(spec: Array) -> BlockPlan:
	var plan := design("%s %s" % [spec[0], spec[5]], [[Rect2(0, 0, spec[1], spec[2]), 0, spec[3], {}]])
	Family.set_family(plan, spec[0], {"scope": &"building", "part": 1, "surface": {}})
	plan.use_tag = spec[4]
	plan.set_detail_rules(DetailRules.with_rules(DetailRules.rules(1.0), {"set": spec[5]}))
	plan.rebuild_cells()
	return plan


## Every item on the ground: {item, id, foot: its outline in the world, low}.
func standing(house: BuildingInstance) -> Array:
	var plan := BlockPlan.from_dict(house.blueprint.blocks)
	var at := World.place(house.transform, house.blueprint.footprint_centroid())
	var out := []
	for entry in plan.details():
		if not entry["status"] in ["ok", "moved", &"ok", &"moved"] or entry["parts"].is_empty():
			continue
		var box: AABB = entry["box"]
		if box.position.y > 2.0:
			continue
		var foot := PackedVector2Array()
		for c: Vector3 in [box.position, box.position + Vector3(box.size.x, 0, 0), box.position + Vector3(box.size.x, 0, box.size.z), box.position + Vector3(0, 0, box.size.z)]:
			var w := at * c
			foot.append(Vector2(w.x, w.z))
		out.append({"item": entry["item"], "id": entry["id"], "foot": foot, "low": (at * box.position).y})
	return out


static func gap(foot: PackedVector2Array, line: PackedVector2Array) -> float:
	var best := INF
	for i in line.size() - 1:
		for j in foot.size():
			var pair := Geometry2D.get_closest_points_between_segments(line[i], line[i + 1], foot[j], foot[(j + 1) % foot.size()])
			best = minf(best, pair[0].distance_to(pair[1]))
		if Geometry2D.is_point_in_polygon(line[i], foot):
			best = 0.0
	return best


func measure(when: String, house: BuildingInstance, lot: ZoneParcel) -> int:
	var graph: SidewalkGraph = (ServiceLocator.get_service(&"mobility") as MobilityService).get_sidewalk_graph()
	if graph == null:
		check(false, "no sidewalk graph")
		return 0
	var said := {}
	var bad := 0
	for item: Dictionary in standing(house):
		var foot: PackedVector2Array = item["foot"]
		for row: Dictionary in graph.get_walk_lines():
			# `points` are already in the middle of the band.
			var line := PackedVector2Array()
			for p: Vector3 in row["points"]:
				line.append(Vector2(p.x, p.z))
			var over := float(row["half"]) - gap(foot, line)
			if over > 0.02:
				bad += 1
				var key := "%s on %s" % [item["item"], "a path" if row["tag"] == "P" else "the sidewalk"]
				said[key] = maxf(said.get(key, 0.0), snappedf(over, 0.01))
		var past := AttachmentRules.past_lot(foot, lot.polygon)
		if past > 0.02:
			bad += 1
			said["%s past the lot line" % item["item"]] = maxf(said.get("%s past the lot line" % item["item"], 0.0), snappedf(past, 0.01))
		var ground := TerrainService.get_height_at((foot[0].x + foot[2].x) * 0.5, (foot[0].y + foot[2].y) * 0.5)
		item["gap"] = float(item["low"]) - ground
	print("INFO %s | %s | %d items low down | bad %d %s" % [when, house.blueprint.name, standing(house).size(), bad, said])
	return bad


func pushed(house: BuildingInstance, lot: ZoneParcel) -> float:
	# As a drag of the whole house in the builder would: the last place the quote allows.
	var far := 0.0
	var made := house.blueprint
	for i in range(1, 60):
		var at := house.transform
		at.origin += Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * i * 0.25
		var quote := LiveLotQuote.compute({"kind": LiveLotQuote.KIND_REVISION, "building_id": house.id, "blueprint": made, "parcel_id": lot.id, "registry": lane.registry,
			"anchor_transform": at, "terrain": TerrainService})
		if not (quote.get("blocking", []) as Array).is_empty():
			break
		far = i * 0.25
	if far > 0.0:
		house.transform.origin += Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * far
		lane.registry._sync_bake()
	return far


func see(name: String, house: BuildingInstance, lot: ZoneParcel, turn := 0.55) -> void:
	var at := World.place(house.transform, house.blueprint.footprint_centroid())
	var w: float = BlockPlan.from_dict(house.blueprint.blocks).masses[0]["w"]
	camera.set_process(false)
	camera.set_physics_process(false)
	camera.global_position = at * Vector3(w * 0.5 + 9.0 * turn, 4.2, -11.0)
	camera.look_at(at * Vector3(w * 0.5, 0.8, 0))
	await frames(20)
	await shot(name)


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	camera = main.get_node("%RTSCamera3D")
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	tool = main.find_children("*", "FenceTool", true, false)[0]
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var free := lots()
	var total := [0, 0]
	var cafe: Array = []
	for n in free.size():
		var spec: Array = KINDS[n % KINDS.size()]
		var lot: ZoneParcel = free[n]
		var house := build_on(lot, styled(spec))
		if house == null:
			continue
		await frames(4)
		var worst := measure("as built, lot %d" % n, house, lot)
		total[0] += worst
		if n in [0, 11, 28, 29]:
			await see("w_built_%d" % n, house, lot)
		var far := pushed(house, lot)
		var then := measure("pushed %.2f m to the street, lot %d" % [far, n], house, lot)
		total[1] += then
		if n in [7, 10, 1]:
			cafe = [house, lot]
			await see("w_pushed_%d" % n, house, lot)
	check(total[0] == 0, "as built: %d items where people walk or past the lot" % total[0])
	check(total[1] == 0, "pushed to the street: %d" % total[1])
	print("RESULT people faults %d" % faults)
