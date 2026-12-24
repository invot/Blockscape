extends RefCounted
## Build mode BM9.1: small details as batches. dress() draws those of one plan on its own node,
## for the builder; DetailField does it for the whole district.

const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const HOLDER := "Details"
const FLOATS := 20
const REACH := 0.04


## How far something on the lawn stands above its place in the plan, which knows the ground only
## roughly or not at all. `lawn` gives the real height over a Vector2 in plan metres.
static func lift(entry: Dictionary, lawn: Callable) -> float:
	if not lawn.is_valid() or not entry["lawn"]:
		return 0.0
	var middle: Vector3 = (entry["box"] as AABB).get_center()
	return float(lawn.call(Vector2(middle.x, middle.z))) - float(entry["floor"])


## The boxes of a detail where it is drawn.
static func boxes(entry: Dictionary, lawn: Callable) -> Array[AABB]:
	var out: Array[AABB] = []
	for box: AABB in entry.get("boxes", []):
		out.append(AABB(box.position + Vector3.UP * lift(entry, lawn), box.size))
	return out


## What to draw of a plan: [item, text, Transform3D in plan metres, first tint, second tint, height
## of the lawn it is meant to stand on in the plan, NAN when it stands on something else] each.
static func pieces(plan: BlockPlan) -> Array[Array]:
	var out: Array[Array] = []
	for entry in plan.details():
		if (entry["parts"] as Array).is_empty() or entry["state"] == DetailRules.OFF:
			continue
		var tints := Decor.tints(StringName(entry["item"]), entry["colours"])
		for part: Transform3D in entry["parts"]:
			out.append([StringName(entry["item"]), entry["text"], part, tints[0], tints[1], float(entry["floor"]) if entry["lawn"] else NAN])
	return out


## Add one piece to the numbers of its batch.
static func write(into: PackedFloat32Array, at: Transform3D, first: Color, second: Color) -> void:
	var b := at.basis
	var o := at.origin
	into.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
		first.r, first.g, first.b, first.a, second.r, second.g, second.b, second.a]))


static func batch(mesh: Mesh, numbers: PackedFloat32Array) -> MultiMesh:
	var out := MultiMesh.new()
	out.transform_format = MultiMesh.TRANSFORM_3D
	out.use_colors = true
	out.use_custom_data = true
	out.mesh = mesh
	out.instance_count = numbers.size() / FLOATS
	out.buffer = numbers
	return out


## Draw the details of a plan as children of its node, in place of what was there.
static func dress(node: Node3D, plan: BlockPlan, lawn: Callable = Callable()) -> void:
	var holder := node.get_node_or_null(HOLDER) as Node3D
	var all := pieces(plan) if plan != null else ([] as Array[Array])
	if all.is_empty() and holder == null:
		return
	if holder == null:
		holder = Node3D.new()
		holder.name = HOLDER
		node.add_child(holder)
	var groups := {}
	for piece in all:
		var key := [piece[0], piece[1]]
		var numbers: PackedFloat32Array = groups.get(key, PackedFloat32Array())
		var at: Transform3D = piece[2]
		if not is_nan(piece[5]) and lawn.is_valid():
			at.origin.y += float(lawn.call(Vector2(at.origin.x, at.origin.z))) - float(piece[5])
		write(numbers, at, piece[3], piece[4])
		groups[key] = numbers
	var free := holder.get_children()
	for key: Array in groups:
		var shown: MultiMeshInstance3D = free.pop_back() if not free.is_empty() else null
		if shown == null:
			shown = MultiMeshInstance3D.new()
			shown.material_override = Decor.instanced_material()
			holder.add_child(shown)
		shown.multimesh = batch(Decor.mesh(key[0], 0, key[1]), groups[key])
	for left: Node in free:
		holder.remove_child(left)
		left.queue_free()


## The detail a ray meets first: {id, point, distance, box} or {}.
static func hit(plan: BlockPlan, origin: Vector3, direction: Vector3, lawn: Callable = Callable()) -> Dictionary:
	var best := {}
	for entry in plan.details():
		for box in boxes(entry, lawn):
			var at: Variant = box.grow(REACH).intersects_ray(origin, direction)
			if at != null and (best.is_empty() or origin.distance_to(at) < float(best["distance"])):
				best = {"id": entry["id"], "point": at, "distance": origin.distance_to(at), "box": box}
	return best
