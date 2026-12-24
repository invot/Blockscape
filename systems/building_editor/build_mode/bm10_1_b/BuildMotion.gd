extends RefCounted
## Build mode BM10.1: the short finishing motion after a step. Display only: the model holds the
## final mesh from the first frame, so aiming, prices and saves never wait. While something moves
## the model is not drawn; copies of its pieces are, and finish() ends that at any time.
## Driven by the builder's own frames. No timers or tweens, so nothing can arrive late.

const Diff := preload("res://systems/building_editor/build_mode/bm10_1_b/PieceDiff.gd")
const SECONDS := 0.17
const HITCH := 1.0 / 30.0      ## a slow frame doesn't swallow the motion
const DROP := 0.22             ## metres a storey that was on show already still settles
const CORNERS := 260000        ## a bigger building changes at once
const GONE := 0.004            ## a height of 0 has no normals

var _model: MeshInstance3D = null
var _layers := 1
var _shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
var _still: MeshInstance3D = null
var _pool: Array[MeshInstance3D] = []
var _groups: Array[Dictionary] = []  ## with "node"
var _age := 0.0
var _seconds := 0.0


func is_moving() -> bool:
	return not _groups.is_empty()


## Nodes on show besides the model.
func shown() -> int:
	var count := 1 if _still != null and is_instance_valid(_still) and _still.visible else 0
	for node in _pool:
		if is_instance_valid(node) and node.visible:
			count += 1
	return count


## `model` shows the new mesh already. `seconds` 0 = no motion.
func play(model: MeshInstance3D, old: RefCounted, now: RefCounted, change: Dictionary, seconds: float) -> void:
	finish()
	var moving: Array = change["moving"]
	var leaving: Array = change["leaving"]
	if seconds <= 0.0 or (moving.is_empty() and leaving.is_empty()) or model.mesh == null:
		return
	var total := 0
	for material: StringName in now.materials_used():
		total += now.corners_of(material).size()
	if total > CORNERS:
		return
	_model = model
	_age = 0.0
	_seconds = seconds
	if not moving.is_empty():
		if _still == null or not is_instance_valid(_still):
			_still = _node()
		var rest := _without(now, moving)
		_still.mesh = _mesh(now, rest)
		_still.visible = true
		_layers = model.layers
		_shadow = model.cast_shadow
		model.layers = 0
		model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var next := 0
	for list: Array in [moving, leaving]:
		for group: Dictionary in list:
			while next < _pool.size() and not is_instance_valid(_pool[next]):
				_pool.remove_at(next)
			if next >= _pool.size():
				_pool.append(_node())
			var node := _pool[next]
			next += 1
			node.mesh = _mesh(now if is_same(list, moving) else old, group["take"])
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if is_same(list, moving) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visible = true
			var row := group.duplicate()
			row["node"] = node
			_groups.append(row)
	_pose(0.0)


func advance(delta: float) -> void:
	if _groups.is_empty():
		return
	_age += minf(delta, HITCH)
	if _age >= _seconds or not is_instance_valid(_model):
		finish()
	else:
		_pose(_age / _seconds)


## Everything is where it belongs, now.
func finish() -> void:
	if _groups.is_empty():
		return
	_groups.clear()
	for node in _pool:
		if is_instance_valid(node):
			node.visible = false
			node.mesh = null
	if _still != null and is_instance_valid(_still) and _still.visible:
		_still.visible = false
		_still.mesh = null
		if is_instance_valid(_model):
			_model.layers = _layers
			_model.cast_shadow = _shadow
	_model = null


func _node() -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.visible = false
	_model.get_parent().add_child(node)
	return node


func _pose(share: float) -> void:
	var left := pow(1.0 - share, 3.0) # fast at first, then it comes to rest
	for group in _groups:
		var node: MeshInstance3D = group["node"]
		var tall := maxf(float(group["top"]) - float(group["pivot"]), 0.1)
		var by: Vector3 = group["by"]
		match group["motion"]:
			Diff.RISE:
				node.transform = _tall(group["pivot"], 1.0 - left)
			Diff.SETTLE:
				node.transform = _tall(group["pivot"], 1.0 - left * minf(0.1, DROP / tall))
			Diff.SINK:
				# A roof goes down with its walls; both end where they once began.
				node.transform = Transform3D(Basis.IDENTITY, by * (1.0 - left)) if by != Vector3.ZERO else _tall(group["pivot"], left)
				node.transparency = 1.0 - left # Nothing of it lies about at the end.
			Diff.FADE:
				node.transparency = 1.0 - left
				node.transform = Transform3D.IDENTITY
			Diff.HOLD:
				node.transform = Transform3D.IDENTITY
			_:
				node.transform = Transform3D(Basis.IDENTITY, by * left)
		if not group["motion"] in [Diff.FADE, Diff.SINK]:
			node.transparency = 0.0


static func _tall(pivot: float, share: float) -> Transform3D:
	var up := maxf(share, GONE)
	return Transform3D(Basis.from_scale(Vector3(1.0, up, 1.0)), Vector3(0.0, pivot * (1.0 - up), 0.0))


## {material: [[from, to], ..]} of all that no group takes.
static func _without(sink: RefCounted, groups: Array) -> Dictionary:
	var taken := {}
	for group: Dictionary in groups:
		for material: StringName in group["take"]:
			if not taken.has(material):
				taken[material] = []
			taken[material].append_array(group["take"][material])
	var out := {}
	for material: StringName in sink.materials_used():
		var slices: Array = taken.get(material, [])
		slices.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var rest := []
		var from := 0
		for slice: Array in slices:
			if int(slice[0]) > from:
				rest.append([from, slice[0]])
			from = slice[1]
		if from < sink.corners_of(material).size():
			rest.append([from, sink.corners_of(material).size()])
		if not rest.is_empty():
			out[material] = rest
	return out


static func _mesh(sink: RefCounted, take: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for material: StringName in take:
		var corners: PackedVector3Array = sink.corners_of(material)
		var normals: PackedVector3Array = sink.normals_of(material)
		var slices: Array = take[material]
		if slices.size() != 1 or int(slices[0][0]) != 0 or int(slices[0][1]) != corners.size():
			var some := PackedVector3Array()
			var ways := PackedVector3Array()
			for slice: Array in slices:
				some.append_array(corners.slice(slice[0], slice[1]))
				ways.append_array(normals.slice(slice[0], slice[1]))
			corners = some
			normals = ways
		if corners.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = corners
		arrays[Mesh.ARRAY_NORMAL] = normals
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, BuildingMaterials.surface(material))
	return mesh
