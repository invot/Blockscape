class_name RuntimeBakeInstance
extends Node3D
## BC5.4 — one baked building in the scene.
##
## The node owns the mount, not the data: the asset it renders is shared with every
## other copy of the same design, so moving or freeing this node never touches the
## bake or the editor. Children:
##   Static_<group>        one MeshInstance3D per static group, one surface per material
##   Batch_<kind>_<slot>   one MultiMeshInstance3D per compatible component group
##   Site                  detached group, so a building never drags its apron
##   Collision             StaticBody3D + one concave shape, shared via the asset
##   Occluder_<n>          BoxOccluder3D volumes that stay off windows and courtyards
##
## Engine LOD: batches and the facade/details groups stop at `detail_cull`; with
## `far_lod` the whole building stops at `far_begin` and one box impostor carries it
## to `far_end`. Both are `visibility_range_*`, no per-frame work.

const COLLISION_TRIMESH := &"trimesh"
const COLLISION_BOX := &"box"
const COLLISION_NONE := &"none"

var asset: RuntimeAsset = null
var blueprint: BuildingBlueprint = null
var bake_options: Dictionary = {}
var collision_mode: StringName = COLLISION_TRIMESH
var collision_layer := 1
var occluders_enabled := true

var _static_nodes: Array[MeshInstance3D] = []
var _batch_nodes: Array[MultiMeshInstance3D] = []
var _occluder_nodes: Array[OccluderInstance3D] = []
var _far_nodes: Array[MeshInstance3D] = []
var _body: StaticBody3D = null
var _shape_node: CollisionShape3D = null
var _site_root: Node3D = null


## Mount an asset. Safe before the node enters the tree: children are created now
## and become visible when the node is added.
func setup(
	p_asset: RuntimeAsset,
	p_blueprint: BuildingBlueprint = null,
	options: Dictionary = {}
) -> void:
	asset = p_asset
	blueprint = p_blueprint
	bake_options = options.duplicate(true)
	collision_mode = StringName(str(options.get("collision", COLLISION_TRIMESH)))
	collision_layer = maxi(1, int(options.get("collision_layer", 1)))
	occluders_enabled = bool(options.get("occluders", true))
	_rebuild()


## Re-key against the cache and rebuild only when the value changed. Returns true
## when the mount was replaced.
func sync(cache: RuntimeBakeCache) -> bool:
	if blueprint == null or cache == null:
		return false
	# Re-key with the options the mounted asset was baked with, not the mount
	# options: a LOD change is a new bake, a collision change is not.
	var current := asset.options if asset != null else bake_options
	var key := cache.key_for(blueprint, current)
	if asset != null and key == asset.key:
		return false
	asset = cache.get_asset(blueprint, current)
	_rebuild()
	return true


func get_asset() -> RuntimeAsset:
	return asset


func get_static_nodes() -> Array[MeshInstance3D]:
	return _static_nodes.duplicate()


func get_batch_nodes() -> Array[MultiMeshInstance3D]:
	return _batch_nodes.duplicate()


func get_occluder_nodes() -> Array[OccluderInstance3D]:
	return _occluder_nodes.duplicate()


func get_far_nodes() -> Array[MeshInstance3D]:
	return _far_nodes.duplicate()


func get_collision_body() -> StaticBody3D:
	return _body


func get_collision_shape_node() -> CollisionShape3D:
	return _shape_node


func get_site_root() -> Node3D:
	return _site_root


func stats() -> Dictionary:
	var surfaces := 0
	var batch_instances := 0
	for node in _static_nodes:
		if node.mesh != null:
			surfaces += node.mesh.get_surface_count()
	for node in _batch_nodes:
		batch_instances += node.multimesh.instance_count if node.multimesh != null else 0
	return {
		"asset_key": asset.key if asset != null else "",
		"mode": String(asset.mode) if asset != null else "",
		"static_nodes": _static_nodes.size(),
		"batch_nodes": _batch_nodes.size(),
		"batch_instances": batch_instances,
		"far_nodes": _far_nodes.size(),
		"static_surfaces": surfaces,
		"occluders": _occluder_nodes.size(),
		"collision": String(collision_mode),
		"draw_calls_estimate": surfaces + _batch_nodes.size() + _far_nodes.size(),
	}


# --- mount --------------------------------------------------------------------


func _rebuild() -> void:
	_clear()
	if asset == null:
		return
	var detail_cull := float(asset.options.get("detail_cull", RuntimeBake.DEFAULT_DETAIL_CULL))
	var far_lod := bool(asset.options.get("far_lod", false))
	var far_begin := float(asset.options.get("far_begin", RuntimeBake.DEFAULT_FAR_BEGIN))
	for group_id in asset.group_order:
		var mesh := asset.get_group_mesh(group_id)
		if mesh == null:
			continue
		var node := MeshInstance3D.new()
		node.name = "Static_%s" % String(group_id)
		node.mesh = mesh
		_apply_lod(node, group_id, detail_cull, far_lod, far_begin)
		if asset.is_detached(group_id):
			_ensure_site_root().add_child(node)
		else:
			add_child(node)
		_static_nodes.append(node)
	for batch in asset.batches:
		var node := MultiMeshInstance3D.new()
		var name_slot := String(batch.primary_material())
		node.name = "Batch_%s_%s" % [String(batch.kind), name_slot if not name_slot.is_empty() else "mix"]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = batch.mesh
		multimesh.instance_count = batch.count()
		for index in batch.count():
			multimesh.set_instance_transform(index, batch.transforms[index])
		node.multimesh = multimesh
		if far_lod:
			node.visibility_range_end = far_begin
		elif detail_cull > 0.0 and (batch.kind == &"facade" or batch.kind == &"details"):
			# Detail batches cull first; a shell batch must not vanish at 160 m.
			node.visibility_range_end = detail_cull
		add_child(node)
		_batch_nodes.append(node)
	if far_lod:
		_append_far_impostor(far_begin)
	_append_collision()
	_append_occluders()


func _apply_lod(
	node: GeometryInstance3D,
	group_id: StringName,
	detail_cull: float,
	far_lod: bool,
	far_begin: float
) -> void:
	if far_lod:
		node.visibility_range_end = far_begin
		return
	if detail_cull <= 0.0:
		return
	if group_id == &"facade" or group_id == &"details":
		node.visibility_range_end = detail_cull


## One box impostor at distance. No per-frame work, and the real shell takes over
## as soon as the camera crosses `far_begin` back inwards.
func _append_far_impostor(far_begin: float) -> void:
	var bounds := asset.local_bounds()
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0 or bounds.size.z <= 0.0:
		return
	var node := MeshInstance3D.new()
	node.name = "Far_Shell"
	var box := BoxMesh.new()
	box.size = bounds.size
	node.mesh = box
	node.position = bounds.get_center()
	node.material_override = BuildingMaterials.get_material(&"concrete")
	node.visibility_range_begin = far_begin
	node.visibility_range_end = float(asset.options.get("far_end", RuntimeBake.DEFAULT_FAR_END))
	node.visibility_range_begin_margin = 4.0
	node.visibility_range_end_margin = 4.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_far_nodes.append(node)


func _append_collision() -> void:
	if collision_mode == COLLISION_NONE:
		return
	_body = StaticBody3D.new()
	_body.name = "Collision"
	_body.collision_layer = collision_layer
	_body.collision_mask = 0
	_shape_node = CollisionShape3D.new()
	_shape_node.name = "Shape"
	if collision_mode == COLLISION_BOX:
		var box := BoxShape3D.new()
		var bounds := asset.local_bounds()
		box.size = bounds.size
		_shape_node.shape = box
		_shape_node.position = bounds.get_center()
	else:
		_shape_node.shape = asset.build_collision_shape()
	_body.add_child(_shape_node)
	add_child(_body)


func _append_occluders() -> void:
	if not occluders_enabled or asset.occlusion.is_empty():
		return
	var boxes: Array = asset.occlusion.get("boxes", [])
	for index in boxes.size():
		var raw: Variant = boxes[index]
		if not (raw is AABB):
			continue
		var box: AABB = raw
		if box.size.x <= 0.0 or box.size.y <= 0.0 or box.size.z <= 0.0:
			continue
		var node := OccluderInstance3D.new()
		node.name = "Occluder_%d" % index
		var shape := BoxOccluder3D.new()
		shape.size = box.size
		node.occluder = shape
		node.position = box.get_center()
		add_child(node)
		_occluder_nodes.append(node)


func _ensure_site_root() -> Node3D:
	if _site_root == null:
		_site_root = Node3D.new()
		_site_root.name = "Site"
		add_child(_site_root)
	return _site_root


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_static_nodes.clear()
	_batch_nodes.clear()
	_occluder_nodes.clear()
	_far_nodes.clear()
	_body = null
	_shape_node = null
	_site_root = null
