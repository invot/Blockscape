extends RefCounted
## What the city draws of the details at a building, read from its batches and not from any plan:
## [{item, id, foot: outline in the world, low}] of everything low down. What lies flat on a wall
## (10 cm: numbers, signs, shutters) is left out: BM9.4 allows it on the lot line.

const Catalog := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailCatalog.gd")
static var names := {}


static func standing(lane: Object, house: BuildingInstance) -> Array:
	if names.is_empty():
		for about: Dictionary in Catalog.items():
			names[Catalog.Decor.mesh(StringName(str(about["id"])))] = str(about["id"])
	var field: Node3D = lane.registry._details
	field.flush()
	var out := []
	for shown: MultiMeshInstance3D in field.find_children("*", "MultiMeshInstance3D", true, false):
		if shown.visibility_range_begin > 0.0:
			continue
		var box := shown.multimesh.mesh.get_aabb()
		if minf(box.size.x, box.size.z) <= 0.1:
			continue
		for i in shown.multimesh.instance_count:
			var at := shown.global_transform * shown.multimesh.get_instance_transform(i)
			var middle := at * box.get_center()
			if at.origin.y + box.position.y > house.get_base_y() + 2.05 or nearest(lane, Vector2(middle.x, middle.z)) != house.id:
				continue
			var foot := PackedVector2Array()
			for c: Vector3 in [box.position, box.position + Vector3(box.size.x, 0, 0), box.position + Vector3(box.size.x, 0, box.size.z), box.position + Vector3(0, 0, box.size.z)]:
				foot.append(Vector2((at * c).x, (at * c).z))
			out.append({"item": names.get(shown.multimesh.mesh, "?"), "id": i, "foot": foot, "low": (at * box.position).y})
	return out


static func nearest(lane: Object, point: Vector2) -> StringName:
	var best := &""
	var far := INF
	for other: BuildingInstance in lane.registry.get_all():
		var rect := other.get_aabb()
		var away := point.distance_to(point.clamp(rect.position, rect.end))
		if away < far:
			far = away
			best = other.id
	return best
