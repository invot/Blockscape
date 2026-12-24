extends RefCounted
## Turns the Quaternius nature models already in the repository into lighter,
## wind-weighted meshes in real metres (BM4.2 generator).

const Writer := preload("res://assets/build_mode/bm4_2_a/plant_writer.gd")
const PACK := "res://assets/models/quaternius/nature/"
const OUT := "res://assets/build-mode/vegetation/"

## size: metres per model unit. wood, stems, fronds and blades: triangles a level.
## leaves and petals: share of the cards kept a level.
const SOURCES := {
	&"oak": {"model": "commontree_1", "size": 1.0, "tint": ["254627", "679540"], "wood": [1100, 170], "leaves": [0.8, 0.2]},
	&"maple": {"model": "commontree_2", "size": 1.0, "tint": ["34542b", "99b950"], "wood": [1100, 170], "leaves": [0.9, 0.26]},
	&"copper": {"model": "commontree_3", "size": 0.87, "tint": ["71371d", "d98233"], "wood": [800, 150], "leaves": [0.8, 0.2]},
	&"blossom": {"model": "commontree_5", "size": 0.74, "tint": ["8d4551", "f5bbc1"], "wood": [800, 150], "leaves": [1.0, 0.28]},
	&"fir": {"model": "pine_2", "size": 1.0, "tint": ["143e35", "4c8460"], "wood": [900, 150], "leaves": [1.0, 0.42]},
	&"pine": {"model": "pine_4", "size": 1.0, "tint": ["1e4032", "6f9353"], "wood": [900, 150], "leaves": [1.0, 0.4]},
	&"apple": {"model": "commontree_5", "size": 0.62, "tint": ["2f5a2a", "8db04a"], "wood": [800, 150], "leaves": [1.0, 0.28], "fruit": ["cf3a2b", 26, 0.062]},
	&"plum": {"model": "commontree_3", "size": 0.5, "tint": ["2b4a2f", "7f9f58"], "wood": [700, 140], "leaves": [0.7, 0.2], "fruit": ["6a4587", 34, 0.042]},
	&"hedge": {"model": "bush_common", "size": 0.8, "tint": ["244522", "759338"], "leaves": [0.7, 0.2]},
	&"rose": {"model": "bush_common_flowers", "size": 0.73, "tint": ["355b26", "88a545"], "leaves": [0.7, 0.2], "petals": [0.8, 0.3]},
	&"shrub": {"model": "bush_common", "size": 0.8, "tint": ["2c5230", "86a24c"], "leaves": [0.55, 0.16],
		"shapes": [Vector3(1.2, 0.68, 1.2), Vector3(0.72, 1.35, 0.72), Vector3(0.62, 0.55, 0.62)],
		"tints": [["2c5230", "86a24c"], ["3d4f2a", "b0a94e"], ["4d6656", "a9bfa4"]]},
	&"fern": {"model": "fern_1", "size": 0.23, "tint": ["1e422c", "6ba23e"], "fronds": [192, 130]},
	&"daisy": {"model": "flower_3_group", "size": 0.49, "stems": [230, 130], "petals": [1.0, 1.0]},
	&"lupine": {"model": "flower_4_group", "size": 0.42, "stems": [180, 180], "petals": [0.3, 0.12]},
	&"grass": {"model": "grass_common_short", "size": 0.48, "tint": ["344a21", "b9c759"], "blades": [155, 48]},
}
const TREES: Array[StringName] = [&"oak", &"maple", &"copper", &"blossom", &"fir", &"pine", &"apple", &"plum"]

var materials := {}
var _models := {}
var _height := 1.0
var _tree := false
var _shape := Vector3.ONE


func make_materials() -> void:
	var mask := OUT + "textures/variation_mask.png"
	_material("plant", "plant", {"variation_mask": mask, "wind_beat": 3})
	_material("crown", "plant", {"variation_mask": mask, "wind_beat": 1, "tint_amount": 0.45, "wrap": 0.9, "glow": 0.09})
	_material("leaf_broad", "leaf", {"leaves": PACK + "leaves_normaltree_c.png", "wind_beat": 1})
	_material("leaf_round", "leaf", {"leaves": PACK + "leaves_twistedtree_c.png", "wind_beat": 2})
	_material("leaf_pine", "leaf", {"leaves": PACK + "leaf_pine_c.png", "wind_beat": 1})
	_material("leaf_shrub", "leaf", {"leaves": PACK + "leaves_normaltree_c.png", "wind_beat": 2})
	_material("blade", "leaf", {"leaves": PACK + "grass.png", "wind_beat": 2})
	_material("frond", "leaf", {"leaves": PACK + "leaves.png", "wind_beat": 2})
	_material("stem", "leaf", {"leaves": PACK + "leaves.png", "painted": 1.0, "wind_beat": 2})
	_material("petal", "leaf", {"leaves": PACK + "flowers.png", "painted": 1.0, "wind_beat": 2})
	_material("bark", "bark", {"leaves": PACK + "bark_normaltree.png", "relief": PACK + "bark_normaltree_normal.png", "wind_beat": 1})


func _material(id: String, shader: String, values: Dictionary) -> void:
	var material := ShaderMaterial.new()
	material.resource_name = id
	material.shader = load(OUT + shader + ".gdshader")
	for key: String in values:
		material.set_shader_parameter(key, load(values[key]) if values[key] is String else values[key])
	var file := OUT + "materials/" + id + ".tres"
	ResourceSaver.save(material, file)
	material.take_over_path(file)
	materials[id] = material


func build(mesh: ArrayMesh, id: StringName, variant: int, lod: int) -> void:
	var source: Dictionary = SOURCES[id]
	var tints: Array = source.tints[variant] if source.has("tints") else source.get("tint", ["ffffff", "ffffff"])
	var pack := _model(source.model)
	_tree = id in TREES
	_shape = Vector3.ONE * float(source.size)
	if source.has("shapes"):
		_shape *= source.shapes[variant]
	var tall := pack.get_aabb().end.y
	_height = tall * _shape.y
	if lod == 2:
		_silhouette(mesh, pack, id, tints, tall)
		return
	for s in pack.get_surface_count():
		var arrays := pack.surface_get_arrays(s)
		var kind := pack.surface_get_material(s).resource_name
		if kind.begins_with("Bark"):
			_emit(mesh, arrays, _simplify(arrays, source.wood[lod]), "bark", ["ffffff", "ffffff"], tall)
		elif kind == "Flowers":
			_cards(mesh, arrays, source.petals[lod], "petal", ["ffffff", "ffffff"], tall, 0)
		elif kind == "Grass":
			_emit(mesh, arrays, _simplify(arrays, source.blades[lod]), "blade", tints, tall)
		elif kind == "Leaves":
			if source.has("fronds"):
				var picked: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				var parts := _parts(arrays)
				picked = PackedInt32Array()
				for i in parts.size():
					if i % 3 != variant + 1:
						picked.append_array(parts[i])
				arrays[Mesh.ARRAY_INDEX] = picked
				_emit(mesh, arrays, picked if lod == 0 else _simplify(arrays, source.fronds[lod]), "frond", tints, tall)
			else:
				_emit(mesh, arrays, _simplify(arrays, source.stems[lod]), "stem", ["ffffff", "ffffff"], tall)
		else:
			var material := "leaf_pine" if kind == "Leaves_Pine" else ("leaf_round" if kind == "Leaves_TwistedTree" else "leaf_broad" if _tree else "leaf_shrub")
			var share: float = source.leaves[lod]
			if kind == "Leaves_Pine":
				var all: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				_emit(mesh, arrays, all if lod == 0 else _simplify(arrays, int(all.size() / 3 * share)), material, tints, tall)
			else:
				_cards(mesh, arrays, share, material, tints, tall, variant)
	if source.has("fruit"):
		_fruit(mesh, pack, source.fruit, lod)


func _model(file: String) -> ArrayMesh:
	if not _models.has(file):
		var scene := (load(PACK + file + ".gltf") as PackedScene).instantiate()
		var body := scene as MeshInstance3D
		if body == null:
			body = scene.find_child("*", true, false) as MeshInstance3D
		_models[file] = body.mesh
		scene.free()
	return _models[file]


## Metres of movement at a point of the finished plant. A function of the position
## alone, so bark, leaves and fruit that touch stay together.
func weigh(p: Vector3, flutter: float) -> Color:
	var level := clampf(p.y / _height, 0.0, 1.0)
	var out := Vector2(p.x, p.z).length()
	var phase := fposmod(atan2(p.z, p.x) / TAU, 1.0)
	if _tree:
		var limb := smoothstep(0.35, 2.4, out) * smoothstep(0.2, 0.55, level)
		return Color(0.026 * _height * pow(level, 1.8), 0.14 * limb, flutter * smoothstep(0.1, 0.3, level), phase)
	return Color(minf(0.22, 0.2 * _height) * level * level, 0.03 * smoothstep(0.1, 0.8, out) * level, flutter * level, phase)


func _emit(mesh: ArrayMesh, arrays: Array, picked: PackedInt32Array, material: String, tints: Array, tall: float) -> void:
	var writer := Writer.new()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var shades: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var known := {}
	for old in picked:
		if not known.has(old):
			known[old] = _point(writer, points[old], points[old], normals[old], uvs[old], shades[old], material, tints, tall)
		writer.indices.append(known[old])
	writer.commit(mesh, materials[material], material)


## `at` is the model's own point, which colours and shades; `p` is where it ends up.
func _point(writer: RefCounted, p: Vector3, at: Vector3, normal: Vector3, uv: Vector2, shade: Color, material: String, tints: Array, tall: float) -> int:
	var place := p * _shape
	var tint := shade
	var flutter := 0.0
	if material == "stem" or material == "petal":
		tint = _packed(shade)
		flutter = 0.012
	elif material != "bark":
		# The district's first canopy shader, baked: dark inside and low, light at the tips.
		var level := clampf(at.y / tall, 0.0, 1.0)
		var light := clampf(0.6 * level + 0.16 * Vector2(at.x, at.z).length() + 0.09 * sin(at.dot(Vector3(4.2, 2.1, 5.4))), 0.0, 1.0)
		tint = _packed(Color(tints[0]).srgb_to_linear().lerp(Color(tints[1]).srgb_to_linear(), light))
		normal = (Vector3(at.x * 0.46, 1.0, at.z * 0.46) + normal * 0.32).normalized()
		flutter = 0.035 if _tree else 0.015
	return writer.vertex(place, normal, tint, weigh(place, flutter), uv)


func _packed(linear: Color) -> Color:
	return Color(pow(linear.r, 1.0 / 2.2), pow(linear.g, 1.0 / 2.2), pow(linear.b, 1.0 / 2.2), 1.0)


func _simplify(arrays: Array, triangles: int) -> PackedInt32Array:
	var all: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if all.size() <= triangles * 3:
		return all
	var slim := []
	slim.resize(Mesh.ARRAY_MAX)
	for key in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
		slim[key] = arrays[key]
	var tool := ImporterMesh.new()
	tool.add_surface(Mesh.PRIMITIVE_TRIANGLES, slim)
	tool.generate_lods(60.0, 60.0, [])
	var best := all
	for i in tool.get_surface_lod_count(0):
		var picked := tool.get_surface_lod_indices(0, i)
		if absi(picked.size() - triangles * 3) < absi(best.size() - triangles * 3):
			best = picked
	return best


## Connected pieces: leaf cards, fronds.
func _parts(arrays: Array) -> Array[PackedInt32Array]:
	var all: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var owner := {}
	var parts: Array[PackedInt32Array] = []
	for i in range(0, all.size(), 3):
		var found := -1
		for k in 3:
			if owner.has(all[i + k]):
				var other: int = owner[all[i + k]]
				if found >= 0 and other != found:
					for v in parts[other]:
						owner[v] = found
					parts[found].append_array(parts[other])
					parts[other] = PackedInt32Array()
				else:
					found = other
		if found < 0:
			found = parts.size()
			parts.append(PackedInt32Array())
		for k in 3:
			owner[all[i + k]] = found
			parts[found].append(all[i + k])
	return parts.filter(func(part: PackedInt32Array) -> bool: return not part.is_empty())


## Keeps a share of the leaf cards and grows those, so the crown keeps its mass.
func _cards(mesh: ArrayMesh, arrays: Array, share: float, material: String, tints: Array, tall: float, salt: int) -> void:
	var parts := _parts(arrays)
	var order := range(parts.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 77 + salt
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: int = order[i]
		order[i] = order[j]
		order[j] = swap
	var keep := maxi(1, roundi(parts.size() * share))
	var grow := minf(2.1, pow(1.0 / share, 0.46))
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var shades: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var writer := Writer.new()
	# Bigger cards would swell the crown and make it jump between levels: lay the
	# grown cards out first, then fit them back into the crown's own box.
	var middles := PackedVector3Array()
	var full := AABB(points[0], Vector3.ZERO)
	var grown := AABB()
	for p in points:
		full = full.expand(p)
	for n in keep:
		var part := parts[order[n]]
		var middle := Vector3.ZERO
		for v in part:
			middle += points[v] / part.size()
		middles.append(middle)
		for v in part:
			var p := middle + (points[v] - middle) * grow
			grown = AABB(p, Vector3.ZERO) if grown.size == Vector3.ZERO and n == 0 and v == part[0] else grown.expand(p)
	var fit := full.size / grown.size
	for n in keep:
		var part := parts[order[n]]
		var middle := middles[n]
		var known := {}
		for v in part:
			if not known.has(v):
				known[v] = _point(writer, full.position + (middle + (points[v] - middle) * grow - grown.position) * fit, points[v], normals[v], uvs[v], shades[v], material, tints, tall)
			writer.indices.append(known[v])
	writer.commit(mesh, materials[material], material)


func _centres(pack: ArrayMesh) -> PackedVector3Array:
	var result := PackedVector3Array()
	for s in pack.get_surface_count():
		if pack.surface_get_material(s).resource_name.begins_with("Leaves"):
			var arrays := pack.surface_get_arrays(s)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for part in _parts(arrays):
				var middle := Vector3.ZERO
				for v in part:
					middle += points[v] / part.size()
				result.append(middle * _shape)
	return result


func _fruit(mesh: ArrayMesh, pack: ArrayMesh, spec: Array, lod: int) -> void:
	var writer := Writer.new()
	var spots := _centres(pack)
	var rng := RandomNumberGenerator.new()
	rng.seed = 311
	var count: int = spec[1] if lod == 0 else int(spec[1]) / 3
	var made := 0
	for attempt in 4000:
		if made == count:
			break
		var p := spots[rng.randi_range(0, spots.size() - 1)]
		# Outside the crown and low enough to be seen from the garden.
		if Vector2(p.x, p.z).length() < 0.62 or p.y > _height * 0.86:
			continue
		p += Vector3(p.x, -0.4, p.z).normalized() * 0.16
		var size: float = spec[2] * (1.0 if lod == 0 else 1.5)
		writer.gem(p, Vector3.ONE * size, Color(Color(spec[0]).darkened(rng.randf_range(0.0, 0.2)), 0.0), weigh(p, 0.0))
		made += 1
	writer.commit(mesh, materials.crown, "fruit")


## Under 200 triangles: a trunk and faceted lumps (or tiers) where the leaves are.
func _silhouette(mesh: ArrayMesh, pack: ArrayMesh, id: StringName, tints: Array, tall: float) -> void:
	var writer := Writer.new()
	var spots := _centres(pack)
	var low := INF
	for p in spots:
		low = minf(low, p.y)
	var girth := 0.036 * _height
	var bark := Color("6b4a38", 0.0)
	for i in 5:
		var a := i * TAU / 5.0
		var b := (i + 1) * TAU / 5.0
		var d := Vector3(cos(a), 0, sin(a))
		var e := Vector3(cos(b), 0, sin(b))
		var top := Vector3.UP * (low + _height * 0.12)
		var row: Array[int] = []
		for corner: Vector3 in [d * girth * 1.5 + Vector3.DOWN * 0.2, e * girth * 1.5 + Vector3.DOWN * 0.2, d * girth * 0.7 + top, e * girth * 0.7 + top]:
			row.append(writer.vertex(corner, d + e + Vector3.UP * 0.4, bark, weigh(corner, 0.0)))
		writer.tri(row[0], row[2], row[1])
		writer.tri(row[1], row[2], row[3])
	if id in [&"fir", &"pine"]:
		_tiers(writer, spots, low, tints, tall)
	else:
		_lumps(writer, spots, tints, tall)
	writer.commit(mesh, materials.crown, "crown")


func _crown_tint(p: Vector3, tints: Array, tall: float) -> Color:
	var at := p / _shape
	var light := clampf(0.6 * clampf(at.y / tall, 0.0, 1.0) + 0.16 * Vector2(at.x, at.z).length() - 0.04, 0.0, 1.0)
	var tint := Color(tints[0]).srgb_to_linear().lerp(Color(tints[1]).srgb_to_linear(), light) * 0.96
	return _packed(tint)


func _tiers(writer: RefCounted, spots: PackedVector3Array, low: float, tints: Array, tall: float) -> void:
	var count := 5
	for tier in count:
		var from := lerpf(low, _height, float(tier) / count) - 0.25
		var top := minf(_height, from + (_height - low) / count * 1.9)
		var reach := lerpf(2.55, 0.75, float(tier) / (count - 1)) * _shape.x
		var hub := Vector3.UP * top
		for i in 8:
			var a := i * TAU / 8.0 + tier * 0.4
			var b := a + TAU / 8.0
			var d := Vector3(cos(a), 0, sin(a)) * reach * (1.0 + 0.14 * sin(i * 4.1 + tier))
			var e := Vector3(cos(b), 0, sin(b)) * reach * (1.0 + 0.14 * sin(((i + 1) % 8) * 4.1 + tier))
			var row: Array[int] = []
			for corner: Vector3 in [d + Vector3.UP * from, e + Vector3.UP * from, hub]:
				row.append(writer.vertex(corner, d + e + Vector3.UP * reach * 1.6, _crown_tint(corner, tints, tall), weigh(corner, 0.0)))
			writer.tri(row[0], row[2], row[1])


func _lumps(writer: RefCounted, spots: PackedVector3Array, tints: Array, tall: float) -> void:
	# A few rounds of k-means over the leaf cards. Fixed start, so always the same crown.
	var hubs := PackedVector3Array()
	var count := 8
	for i in count:
		hubs.append(spots[(i * spots.size()) / count])
	var groups: Array = []
	for round in 8:
		groups = []
		for i in count:
			groups.append([])
		for p in spots:
			var best := 0
			for i in count:
				if p.distance_squared_to(hubs[i]) < p.distance_squared_to(hubs[best]):
					best = i
			groups[best].append(p)
		for i in count:
			var sum := Vector3.ZERO
			for p: Vector3 in groups[i]:
				sum += p
			if not groups[i].is_empty():
				hubs[i] = sum / groups[i].size()
	for i in count:
		if groups[i].is_empty():
			continue
		var spread := Vector3.ZERO
		for p: Vector3 in groups[i]:
			spread += (p - hubs[i]).abs() / groups[i].size()
		_lump(writer, hubs[i], spread * 2.15 + Vector3.ONE * 0.5 * _shape.x, tints, tall, i)


func _lump(writer: RefCounted, at: Vector3, size: Vector3, tints: Array, tall: float, salt: int) -> void:
	var rows := [[1.0, 1], [0.45, 5], [-0.5, 5], [-0.95, 1]]
	var rings := []
	for r in rows.size():
		var ring: Array[int] = []
		for i in rows[r][1]:
			var a: float = (i + r * 0.5) * TAU / 5.0 + salt
			var out := sqrt(1.0 - rows[r][0] * rows[r][0]) if rows[r][1] > 1 else 0.0
			var d := Vector3(cos(a) * out, rows[r][0], sin(a) * out)
			var p := at + d * size * (1.0 + 0.12 * sin(i * 3.3 + r * 2.1 + salt))
			var tint := _crown_tint(p, tints, tall).darkened(0.12 - 0.1 * float(rows[r][0]))
			ring.append(writer.vertex(p, d + Vector3.UP * 0.7, tint, weigh(p, 0.0)))
		rings.append(ring)
	for i in 5:
		var j := (i + 1) % 5
		writer.tri(rings[0][0], rings[1][i], rings[1][j])
		writer.tri(rings[1][i], rings[2][i], rings[1][j])
		writer.tri(rings[1][j], rings[2][i], rings[2][j])
		writer.tri(rings[2][i], rings[3][0], rings[2][j])
