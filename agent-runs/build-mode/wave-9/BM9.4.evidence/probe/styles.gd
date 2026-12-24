extends "res://agent-runs/build-mode/wave-8/BM8.5.evidence/probe/plants.gd"
## All ten styles at low, middle and high density, with climbers on their walls, near by from the
## front corner. Counts what stands inside something else, what repeats and what fails to fit.

const FAMILIES: Array[StringName] = [&"cottage", &"suburban", &"craftsman", &"victorian", &"brick", &"contemporary", &"urban", &"commercial", &"industrial", &"civic"]
const USES := {&"commercial": &"commercial", &"industrial": &"industrial", &"civic": &"civic", &"urban": &"mixed_use"}


func run() -> void:
	percent = 100
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for node in get_tree().root.find_children("*", "HUDRoot", true, false):
		node.visible = false
	var free := lots()
	var climb := arg(1) == "climb"
	var houses := []
	for f in FAMILIES.size():
		var family := FAMILIES[f]
		for d in 3:
			var floors := 4 if family == &"urban" else 2
			var plan := styled([[Rect2(0, 0, 11, 8), 0, floors, {}]], family)
			plan.use_tag = USES.get(family, &"residential")
			plan.seed_value = 40 + f
			plan.set_detail_rules(DetailRules.rules([0.2, 0.5, 1.0][d]))
			if climb:
				if d < 2:
					continue
				for n in 2:
					var species: String = ["ivy", "wisteria", "rose"][(f + n) % 3]
					plan.climbers.append(ClimberRules.make(90 + n, species, ClimberRules.wall_host(1, 0 if n == 0 else 1, 11.0 if n == 0 else 8.0, 1.2 if n == 0 else 4.0), 5 + f))
			plan.rebuild_cells()
			var ids := {}
			for e in plan.details():
				if not e["parts"].is_empty():
					ids[e["item"]] = ids.get(e["item"], 0) + 1
			var bad := []
			var all := plan.details()
			for i in all.size():
				for j in range(i + 1, all.size()):
					for a: AABB in all[i].get("boxes", []):
						for b: AABB in all[j].get("boxes", []):
							if a.abs().grow(-0.02).intersects(b.abs().grow(-0.02)):
								bad.append("%s in %s" % [all[i]["item"], all[j]["item"]])
			print("INFO %s %d set %s | %d: %s | inside each other %s" % [family, d, BlockSession.Details.Catalog.set_for(plan), all.size(), ids, bad])
			check(bad.is_empty(), "%s %d: nothing inside anything" % [family, d])
			var house := build_on(free[(f * 3 + d) % free.size()], plan)
			if house == null:
				continue
			await frames(20)
			houses.append([house, "%s %d" % [family, d]])
			if climb:
				await grown()
				var node: Node3D = lane.registry._planted.get(house.id, {}).get("node")
				var said := nodes(node).map(facts) if is_instance_valid(node) else []
				check(said.size() == 2 and said.all(func(one: Array) -> bool: return one[0] > 5 and one[1] == 0), "%s: plants [leaves, in an opening or a detail, digest] %s" % [family, said])
			var at := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd").place(house.transform, house.blueprint.footprint_centroid())
			var camera: Camera3D = main.get_node("%RTSCamera3D")
			camera.set_process(false)
			camera.set_physics_process(false)
			camera.global_position = at * Vector3(13.0, 4.6, -11.5)
			camera.look_at(at * Vector3(5.6, 2.2 if floors == 2 else 3.4, 0))
			await frames(20)
			await shot("%s_%d%d_%s" % ["c" if climb else "s", f, d, family])
	await frames(200)
	shrubs(houses)
	print("RESULT styles faults %d" % faults)


## Garden plants of the lot that stand in an item.
func shrubs(houses: Array) -> void:
	var gardens: Node = null
	for node in main.find_children("*", "Node3D", true, false):
		if node.get_script() != null and str(node.get_script().resource_path).ends_with("LotGardens.gd"):
			gardens = node
	var count := {}
	var said := {}
	for one: Array in houses:
		var house: BuildingInstance = one[0]
		var at := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd").place(house.transform, house.blueprint.footprint_centroid())
		for e in BlockPlan.from_dict(house.blueprint.blocks).details():
			for box: AABB in e.get("boxes", []):
				if box.position.y > 0.6:
					continue
				for batch: Dictionary in gardens._placed.values():
					if batch.kind not in ["hedge", "rose", "mailbox", "oak", "maple", "copper", "blossom", "fir"]:
						continue
					for pose: Transform3D in gardens._standing(batch):
						var p := at.affine_inverse() * pose.origin
						var away := Rect2(box.position.x, box.position.z, box.size.x, box.size.z).abs()
						var gap := Vector2(p.x, p.z).distance_to(Vector2(clampf(p.x, away.position.x, away.end.x), clampf(p.z, away.position.y, away.end.y)))
						if gap < (0.35 if batch.kind in ["hedge", "rose"] else 0.2):
							var key := "%s in %s" % [e["item"], batch.kind]
							count[key] = count.get(key, 0) + 1
							said[one[1]] = snappedf(gap, 0.01)
	check(count.is_empty(), "items and garden shrubs: %s at %s" % [count, said])
