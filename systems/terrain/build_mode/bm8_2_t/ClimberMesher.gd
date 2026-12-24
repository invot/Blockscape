class_name ClimberMesher
extends RefCounted
## BM8.2: turns a grown plant into instances of the shared stem, leaf, flower and hanging
## meshes of BM8.3. pack() is pure and safe on a worker thread; show() makes the nodes.
##
## Three ranges: everything with the near meshes, everything with the light ones, and far
## away fewer and larger clusters. Within a range nothing is done per frame.

const Library := preload("res://assets/build-mode/climbers/climber_library.gd")
## Floats per instance: a MultiMesh transform.
const STRIDE := 12
const MIDDLE := 58.0
const FAR_LEAVES := 0.36
const FAR_SIZE := 1.6
const FAR_GIRTH := 1.15

## The species material -> its twin for the ends that swing free.
static var _loose := {}


## The space a plant is packed in: its first panel, always right-handed. A host that moves
## only moves the node.
static func home_of(sheet: Dictionary) -> Transform3D:
	var frame: Transform3D = sheet["panels"][0]["frame"]
	return Transform3D(Basis(frame.basis.y.cross(frame.basis.z), frame.basis.y, frame.basis.z), frame.origin)


## [range, part, stage, variant] -> PackedFloat32Array of STRIDE. `kind` as in ClimberGrowth.
static func pack(plant: Dictionary, sheet: Dictionary, kind: Dictionary) -> Dictionary:
	var out := {}
	if (sheet["panels"] as Array).is_empty():
		return out
	var back := home_of(sheet).affine_inverse()
	var world_up := (back.basis * Vector3.UP).normalized()
	for stem: Dictionary in plant["stems"]:
		_stem(out, stem, sheet, back, float(kind["stem_radius"]))
	var leaves: PackedFloat32Array = plant["leaves"]
	for at in range(0, leaves.size(), ClimberGrowth.STRIDE):
		var pose := _cluster(leaves, at, sheet, back)
		var tone := leaves[at + 5]
		var stage := 0 if leaves[at + 7] < 0.35 else 1 if leaves[at + 7] < 0.8 else 2
		_put(out, [0, &"leaf", stage, int(tone * 8.0) % 2], pose)
		_put(out, [1, &"leaf", 2, 0], pose)
		if tone < FAR_LEAVES:
			_put(out, [2, &"leaf", 2, 0], pose.scaled_local(Vector3.ONE * FAR_SIZE))
	var blooms: PackedFloat32Array = plant["blooms"]
	for at in range(0, blooms.size(), ClimberGrowth.STRIDE):
		var pose := _cluster(blooms, at, sheet, back)
		var tone := blooms[at + 5]
		_put(out, [0, &"flower", 1 if blooms[at + 7] > 0.12 else 0, int(tone * 8.0) % 2], pose)
		_put(out, [1, &"flower", 1, 0], pose)
		if int(tone * 64.0) % 2 == 0:
			_put(out, [2, &"flower", 1, 0], pose.scaled_local(Vector3.ONE * 1.35))
	var tips: PackedFloat32Array = plant["tips"]
	for at in range(0, tips.size(), ClimberGrowth.STRIDE):
		var place := Vector2(tips[at], tips[at + 1])
		var panel := ClimberSurface.panel_at(sheet, place)
		var side := tips[at + 6]
		var frame: Transform3D = back * (panel["frame"] as Transform3D)
		var away := frame.basis.z * side
		away = (away - world_up * away.dot(world_up)) if not panel["level"] else frame.basis.x
		if away.length_squared() < 0.0001:
			away = world_up.cross(Vector3.RIGHT)
		away = away.normalized().rotated(world_up, tips[at + 3])
		var off := tips[at + 2] if side > 0.0 else -float(panel["thickness"]) - tips[at + 2]
		if panel["level"]:
			off = -float(panel["thickness"])
		var uv: Vector2 = (panel["back"] as Transform2D) * place
		var pose := Transform3D(Basis(world_up.cross(away), world_up, away), frame * Vector3(uv.x, uv.y, off))
		pose = pose.scaled_local(Vector3.ONE * (tips[at + 4] / float(kind["hang_m"])))
		_put(out, [0, &"hang", 0, int(tips[at + 5] * 8.0) % 2], pose)
		_put(out, [1, &"hang", 0, 0], pose)
		_put(out, [2, &"hang", 0, 0], pose)
	return out


static func _cluster(rows: PackedFloat32Array, at: int, sheet: Dictionary, back: Transform3D) -> Transform3D:
	var place := Vector2(rows[at], rows[at + 1])
	var panel := ClimberSurface.panel_at(sheet, place)
	var frame: Transform3D = back * (panel["frame"] as Transform3D)
	var side := rows[at + 6]
	var off := rows[at + 2] if side > 0.0 else -float(panel["thickness"]) - rows[at + 2]
	var uv: Vector2 = (panel["back"] as Transform2D) * place
	var away := frame.basis.z * side
	var up := frame.basis.y.rotated(away.normalized(), rows[at + 3])
	if panel["level"]:
		# On top of a pergola the clusters stand up in all directions instead of lying flat.
		var tilt := up.cross(away).normalized()
		away = away.rotated(tilt, (rows[at + 5] - 0.5) * 1.9)
		up = up.rotated(tilt, (rows[at + 5] - 0.5) * 1.9)
	return Transform3D(Basis(up.cross(away), up, away).scaled(Vector3.ONE * rows[at + 4]), frame * Vector3(uv.x, uv.y, off))


## A chain of straight pieces along the stem, rounder where it is thick enough to be seen.
static func _stem(out: Dictionary, stem: Dictionary, sheet: Dictionary, back: Transform3D, radius: float) -> void:
	var points: PackedVector3Array = stem["points"]
	var girths: PackedFloat32Array = stem["girths"]
	var line := PackedVector3Array()
	for i in points.size():
		var place := Vector2(points[i].x, points[i].y)
		var panel := ClimberSurface.panel_at(sheet, place)
		var uv: Vector2 = (panel["back"] as Transform2D) * place
		var off := points[i].z
		off = maxf(off, radius * girths[i] * 0.8) if off > 0.0 else off - radius * girths[i] * 0.5
		line.append(back * ((panel["frame"] as Transform3D) * Vector3(uv.x, uv.y, off)))
	for i in line.size() - 1:
		var girth := maxf(girths[i + 1], 0.5)
		var a := line[i]
		var b := line[i + 1]
		if girth < 0.95:
			_piece(out, a, b, girth, i)
			continue
		var before := line[maxi(i - 1, 0)]
		var after := line[mini(i + 2, line.size() - 1)]
		var middle := a.cubic_interpolate(b, before, after, 0.5)
		_piece(out, a, middle, lerpf(girths[i], girth, 0.25), i)
		_piece(out, middle, b, lerpf(girths[i], girth, 0.75), i + 1)


static func _piece(out: Dictionary, a: Vector3, b: Vector3, girth: float, turn: int) -> void:
	var length := a.distance_to(b)
	if length < 0.01:
		return
	var along := (b - a) / length
	var side := along.cross(Vector3.BACK if absf(along.z) < 0.9 else Vector3.RIGHT).normalized()
	# A little over the joint, so that no gap shows in a bend.
	var pose := Transform3D(Basis(side * girth, along * (length + 0.012), side.cross(along) * girth), a - along * 0.006)
	_put(out, [0, &"stem", 0, turn % 2], pose)
	_put(out, [1, &"stem", 0, 0], pose)
	if girth > FAR_GIRTH:
		_put(out, [2, &"stem", 0, 0], pose)


static func _put(out: Dictionary, slot: Array, pose: Transform3D) -> void:
	if not out.has(slot):
		out[slot] = PackedFloat32Array()
	var x := pose.basis.x
	var y := pose.basis.y
	var z := pose.basis.z
	var o := pose.origin
	out[slot].append_array(PackedFloat32Array([x.x, y.x, z.x, o.x, x.y, y.y, z.y, o.y, x.z, y.z, z.z, o.z]))


# --- nodes -------------------------------------------------------------------------


## One twin per shared material, moved by the same wind. A uniform of the material, not of the
## instance: thousands of nodes would run out of instance uniforms.
static func loose_material(material: ShaderMaterial) -> ShaderMaterial:
	if material == null:
		return null
	if not _loose.has(material):
		var twin := material.duplicate() as ShaderMaterial
		twin.set_shader_parameter(&"hanging", 1.0)
		_loose[material] = twin
	var made: ShaderMaterial = _loose[material]
	if not made.has_meta(&"wind_bound"):
		var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
		if environment != null:
			environment.bind(made)
			made.set_meta(&"wind_bound", true)
	return made


## Fill `node` with one MultiMesh per batch.
static func show(node: Node3D, batches: Dictionary, species: StringName, colour := &"", season := &"summer") -> void:
	for old in node.get_children():
		node.remove_child(old)
		old.queue_free()
	var ends: Array = Library.info(species).get("ends", [25.0, 140.0])
	var ranges := [Vector2(0, ends[0]), Vector2(ends[0], MIDDLE), Vector2(MIDDLE, ends[1])]
	var material := Library.material(species, season, colour)
	for slot: Array in batches:
		var level: int = slot[0]
		var part: StringName = slot[1]
		if not Library.shows(species, part, season):
			continue
		var mesh := Library.mesh(species, part, slot[2], slot[3], mini(level, 1))
		if mesh == null:
			continue
		var buffer: PackedFloat32Array = batches[slot]
		var data := MultiMesh.new()
		data.transform_format = MultiMesh.TRANSFORM_3D
		data.mesh = mesh
		data.instance_count = buffer.size() / STRIDE
		data.buffer = buffer
		var visual := MultiMeshInstance3D.new()
		visual.name = "%s_%d_%d_%d" % [part, level, slot[2], slot[3]]
		visual.multimesh = data
		visual.material_override = loose_material(material) if part == &"hang" else material
		visual.visibility_range_begin = (ranges[level] as Vector2).x
		visual.visibility_range_end = (ranges[level] as Vector2).y
		if level == 2 or (level == 1 and part != &"leaf"):
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(visual)
