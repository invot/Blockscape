extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/styles.gd"
## BM9.4's styles.gd, but what stands in garden shrubs is measured on the city's details, as in gate_people.gd.


func shrubs(houses: Array) -> void:
	var gardens: Object = ServiceLocator.get_service(&"lot_gardens")
	var bad := []
	var items := 0
	for one: Array in houses:
		var house: BuildingInstance = one[0]
		var at := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd").place(house.transform, house.blueprint.footprint_centroid())
		for e: Dictionary in ServiceLocator.get_service(&"building_details").get_details(house.id):
			for box: AABB in e["boxes"]:
				if box.position.y > 0.6:
					continue
				items += 1
				for batch: Dictionary in gardens._placed.values():
					if batch.kind not in ["hedge", "rose", "mailbox", "oak", "maple", "copper", "blossom", "fir"]:
						continue
					for pose: Transform3D in gardens._standing(batch):
						var p := at.affine_inverse() * pose.origin
						var gap := Vector2(p.x, p.z).distance_to(Vector2(clampf(p.x, box.position.x, box.end.x), clampf(p.z, box.position.z, box.end.z)))
						if gap < (0.35 if batch.kind in ["hedge", "rose"] else 0.2):
							bad.append("%s: %s in %s %.2f" % [one[1], e["item"], batch.kind, gap])
	check(bad.is_empty(), "%d items low down, in garden shrubs: %s" % [items, bad])
