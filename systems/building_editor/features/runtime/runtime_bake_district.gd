class_name RuntimeBakeDistrict
extends Node3D
## BC5.4 — many placed buildings, compiled once for the district view.
##
## A per-building mount cannot lower draw calls: the existing path already merges
## each building into one surface per material. The win is here — every copy of a
## design shares one asset, and each static group or component batch becomes ONE
## MultiMeshInstance3D whose instances are all the copies:
##
##   Group_<n>_<group>   the whole group mesh, N building transforms
##   Batch_<n>           one component prototype, N × M component transforms
##   Shadow_<n>_<group>  the shadow of a group whose mesh brings one (BM11.2): solid surfaces
##                       cast together, and the group itself casts none
##
## Draw calls then scale with the number of distinct designs, not with the number of
## buildings. Collision stays per building (a physics body cannot be instanced) but
## the concave shape itself is shared by every copy of that design.
##
## Registry hookup is deliberately not here: BuildingRegistry stays the owner of
## placement. The integrator hands this node the registry's instances.

const ShadowMesh := preload("res://systems/building_editor/build_mode/bm11_2_b/ShadowMesh.gd")

var cache: RuntimeBakeCache = null
var bake_options: Dictionary = {}
var collision_enabled := true
var collision_mode: StringName = RuntimeBakeInstance.COLLISION_TRIMESH
var collision_layer := 1
var occluders_enabled := true

var _entries: Array[Dictionary] = []
var _entry_assets: Array[RuntimeAsset] = []  ## one per entry, from the last rebuild
var _assets: Dictionary = {}                 ## String -> RuntimeAsset
var _usage: Dictionary = {}                  ## String -> int
## One row per mounted design: {asset, transforms, occluded, groups, batches, occluders,
## triangles}. A rebuild frees and mounts only the designs whose row no longer fits.
var _mounts: Dictionary = {}
var _group_nodes: Array[MultiMeshInstance3D] = []
var _batch_nodes: Array[MultiMeshInstance3D] = []
var _body_nodes: Array[StaticBody3D] = []
var _occluder_roots: Array[Node3D] = []
var _site_root: Node3D = null
var _last_stats: Dictionary = {}
var _site_revision := Vector2i(-1, -1)


func _process(_delta: float) -> void:
	if _site_root == null:
		return
	var revision := Vector2i(TerrainService.get_revision(), TerrainService.get_cover_revision())
	if _site_revision == revision:
		return
	_site_revision = revision
	for node: MultiMeshInstance3D in _site_root.get_children():
		if node.has_meta("site_source"):
			var mesh := SitePreview.at_grade(node.get_meta("site_source"), node.get_meta("placement"))
			node.multimesh.mesh = mesh
			node.custom_aabb = _instance_bounds(mesh, [node.get_meta("placement")])


func setup(p_cache: RuntimeBakeCache = null, options: Dictionary = {}) -> void:
	cache = p_cache if p_cache != null else RuntimeBakeCache.new()
	bake_options = options.duplicate(true)
	collision_enabled = bool(options.get("collision_enabled", true))
	collision_mode = StringName(str(options.get("collision", RuntimeBakeInstance.COLLISION_TRIMESH)))
	collision_layer = maxi(1, int(options.get("collision_layer", 1)))
	occluders_enabled = bool(options.get("occluders", true))


## `entries` accepts BuildingInstance objects or {id, blueprint, transform} rows.
func set_entries(entries: Array) -> void:
	_entries.clear()
	for raw in entries:
		var row := entry_row(raw)
		if not row.is_empty():
			_entries.append(row)
	rebuild()


## Bring the mounted nodes in line with the entries. A design whose asset and copies are
## the same as last time keeps its nodes, so one edited building costs one design.
func rebuild() -> void:
	var started := Time.get_ticks_usec()
	_entry_assets.clear()
	_assets.clear()
	_usage.clear()
	if cache == null:
		cache = RuntimeBakeCache.new()
	# Every design that stands has to fit, or each rebuild bakes all of them again.
	cache.reserve(_entries.size())
	# Resolve every entry exactly once: the group mount, the bodies and the
	# occluders all read this table, so a district never recomputes a key per row.
	var usage := {}
	for row in _entries:
		var blueprint: BuildingBlueprint = row["blueprint"]
		var asset := cache.get_asset(blueprint, bake_options, {}, int(row.get("revision", -1)))
		_entry_assets.append(asset)
		if asset == null:
			continue
		var row_usage: Dictionary = usage.get(asset.key, {"asset": asset, "transforms": []})
		(row_usage["transforms"] as Array).append(row["transform"])
		usage[asset.key] = row_usage
	cache.trim()
	var keys: Array = usage.keys()
	keys.sort()
	for key: String in _mounts.keys():
		if not usage.has(key) or not _still_fits(_mounts[key], usage[key]):
			_unmount(key)
	var mounted := 0
	for key: String in keys:
		var asset: RuntimeAsset = usage[key]["asset"]
		var transforms: Array = usage[key]["transforms"]
		_assets[key] = asset
		_usage[key] = transforms.size()
		if not _mounts.has(key):
			_mount_asset(asset, transforms)
			mounted += 1
	_collect_nodes(keys)
	for body in _body_nodes:
		remove_child(body)
		body.free()
	_body_nodes.clear()
	if collision_enabled:
		_mount_collision()
	_last_stats = _compute_stats()
	_last_stats["designs_mounted"] = mounted
	_last_stats["rebuild_ms"] = float(Time.get_ticks_usec() - started) / 1000.0


func get_multimesh_nodes() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	out.append_array(_group_nodes)
	out.append_array(_batch_nodes)
	return out


func get_body_nodes() -> Array[StaticBody3D]:
	return _body_nodes.duplicate()


func get_occluder_roots() -> Array[Node3D]:
	return _occluder_roots.duplicate()


func get_assets() -> Array[RuntimeAsset]:
	var out: Array[RuntimeAsset] = []
	for key in _assets.keys():
		out.append(_assets[key] as RuntimeAsset)
	return out


func get_entry_count() -> int:
	return _entries.size()


func stats() -> Dictionary:
	return _last_stats.duplicate(true)


# --- mount --------------------------------------------------------------------


func _still_fits(mount: Dictionary, wanted: Dictionary) -> bool:
	return is_same(mount["asset"], wanted["asset"]) and mount["transforms"] == wanted["transforms"] \
		and bool(mount["occluded"]) == occluders_enabled


func _unmount(key: String) -> void:
	var mount: Dictionary = _mounts[key]
	for kind: String in ["groups", "batches", "shadows", "occluders"]:
		for node: Node in mount[kind]:
			node.get_parent().remove_child(node)
			node.free()
	_mounts.erase(key)


## The flat lists the getters and the stats read, in key order.
func _collect_nodes(keys: Array) -> void:
	_group_nodes.clear()
	_batch_nodes.clear()
	_occluder_roots.clear()
	for key: String in keys:
		var mount: Dictionary = _mounts[key]
		_group_nodes.append_array(mount["groups"])
		_batch_nodes.append_array(mount["batches"])
		_occluder_roots.append_array(mount["occluders"])


func _mount_asset(asset: RuntimeAsset, transforms: Array) -> void:
	var groups: Array[MultiMeshInstance3D] = []
	var batches: Array[MultiMeshInstance3D] = []
	var shadows: Array[MultiMeshInstance3D] = []
	var occluders: Array[Node3D] = []
	var short := asset.key.left(12).validate_node_name()
	var detail_cull := float(asset.options.get("detail_cull", RuntimeBake.DEFAULT_DETAIL_CULL))
	var far_lod := bool(asset.options.get("far_lod", false))
	var far_begin := float(asset.options.get("far_begin", RuntimeBake.DEFAULT_FAR_BEGIN))
	for group_id in asset.group_order:
		var mesh := asset.get_group_mesh(group_id)
		if mesh == null:
			continue
		# Pavement follows each lot independently. Shells and repeated
		# components still share their per-design MultiMeshes.
		if group_id == &"site" and TerrainService.get_canvas() != null:
			for placement: Transform3D in transforms:
				var graded := SitePreview.at_grade(mesh, placement)
				var site := _make_multimesh(graded, [placement])
				site.set_meta("site_source", mesh)
				site.set_meta("placement", placement)
				_ensure_site_root().add_child(site)
				groups.append(site)
			continue
		var node := _make_multimesh(mesh, transforms)
		node.name = "Group_%s_%s" % [short, String(group_id)]
		if far_lod:
			node.visibility_range_end = far_begin
		elif detail_cull > 0.0 and (group_id == &"facade" or group_id == &"details"):
			node.visibility_range_end = detail_cull
		if asset.is_detached(group_id):
			_ensure_site_root().add_child(node)
		else:
			add_child(node)
		groups.append(node)
		var caster: ArrayMesh = mesh.get_meta(ShadowMesh.META) as ArrayMesh if mesh.has_meta(ShadowMesh.META) else null
		if caster != null:
			var shadow := _make_multimesh(caster, transforms)
			shadow.name = "Shadow_%s_%s" % [short, String(group_id)]
			shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shadow.visibility_range_end = node.visibility_range_end
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.get_parent().add_child(shadow)
			shadows.append(shadow)
	for batch in asset.batches:
		# One MultiMesh holds every copy's copies: building transform × part transform.
		var expanded: Array = []
		var per_building := batch.count()
		for building_index in transforms.size():
			var building_transform: Transform3D = transforms[building_index]
			for part_index in per_building:
				expanded.append(building_transform * batch.transforms[part_index])
		var node := _make_multimesh(batch.mesh, expanded)
		var name_slot := String(batch.primary_material())
		node.name = "Batch_%s_%s_%s" % [short, String(batch.kind), name_slot if not name_slot.is_empty() else "mix"]
		if far_lod:
			node.visibility_range_end = far_begin
		elif detail_cull > 0.0 and (batch.kind == &"facade" or batch.kind == &"details"):
			node.visibility_range_end = detail_cull
		add_child(node)
		batches.append(node)
	if occluders_enabled:
		occluders = _mount_occluders(asset, transforms)
	_mounts[asset.key] = {"asset": asset, "transforms": transforms, "occluded": occluders_enabled,
		"groups": groups, "batches": batches, "shadows": shadows, "occluders": occluders, "triangles": asset.expanded_triangle_count()}


func _make_multimesh(mesh: ArrayMesh, transforms: Array) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for index in transforms.size():
		var value: Variant = transforms[index]
		var transform: Transform3D = value if value is Transform3D else Transform3D.IDENTITY
		multimesh.set_instance_transform(index, transform)
	node.multimesh = multimesh
	var bounds := _instance_bounds(mesh, transforms)
	if bounds.size.x > 0.0 and bounds.size.y > 0.0 and bounds.size.z > 0.0:
		node.custom_aabb = bounds
	return node


## Union of the instanced copies in district space. A batch is one node, so this
## is the only frustum test the engine can run on it.
static func _instance_bounds(mesh: ArrayMesh, transforms: Array) -> AABB:
	if mesh == null or transforms.is_empty():
		return AABB()
	var box := mesh.get_aabb()
	var out := AABB()
	var first := true
	for raw in transforms:
		var transform: Transform3D = raw if raw is Transform3D else Transform3D.IDENTITY
		var candidate := _transformed_aabb(transform, box)
		out = candidate if first else out.merge(candidate)
		first = false
	return out


static func _transformed_aabb(transform: Transform3D, box: AABB) -> AABB:
	var out := AABB(transform * box.position, Vector3.ZERO)
	for x in 2:
		for y in 2:
			for z in 2:
				out = out.expand(transform * (box.position + Vector3(
					box.size.x * float(x), box.size.y * float(y), box.size.z * float(z)
				)))
	return out


func _mount_collision() -> void:
	for index in _entries.size():
		var row := _entries[index]
		var asset := _entry_assets[index]
		if asset == null:
			continue
		var body := StaticBody3D.new()
		body.name = "Body_%s" % String(row["id"])
		body.collision_layer = collision_layer
		body.collision_mask = 0
		var shape_node := CollisionShape3D.new()
		shape_node.name = "Shape"
		if collision_mode == RuntimeBakeInstance.COLLISION_BOX:
			var box := BoxShape3D.new()
			var bounds := asset.local_bounds()
			box.size = bounds.size
			shape_node.shape = box
			shape_node.position = bounds.get_center()
		else:
			shape_node.shape = asset.build_collision_shape()
		body.add_child(shape_node)
		body.transform = row["transform"]
		add_child(body)
		_body_nodes.append(body)


func _mount_occluders(asset: RuntimeAsset, transforms: Array) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var boxes: Array = asset.occlusion.get("boxes", [])
	if boxes.is_empty():
		return out
	for building_index in transforms.size():
		var root := Node3D.new()
		root.name = "Occlusion_%s_%d" % [asset.key.left(12).validate_node_name(), building_index]
		root.transform = transforms[building_index]
		for index in boxes.size():
			var box_value: Variant = boxes[index]
			if not (box_value is AABB):
				continue
			var box: AABB = box_value
			if box.size.x <= 0.0 or box.size.y <= 0.0 or box.size.z <= 0.0:
				continue
			var node := OccluderInstance3D.new()
			node.name = "Box_%d" % index
			var shape := BoxOccluder3D.new()
			shape.size = box.size
			node.occluder = shape
			node.position = box.get_center()
			root.add_child(node)
		add_child(root)
		out.append(root)
	return out


func _ensure_site_root() -> Node3D:
	if _site_root == null:
		_site_root = Node3D.new()
		_site_root.name = "Site"
		add_child(_site_root)
	return _site_root


# --- stats --------------------------------------------------------------------


func _compute_stats() -> Dictionary:
	var static_surfaces := 0
	var triangles := 0
	var batch_instances := 0
	var group_nodes := 0
	var batch_nodes := 0
	var instance_count := 0
	for node in _group_nodes:
		if node.multimesh != null and node.multimesh.mesh != null:
			static_surfaces += node.multimesh.mesh.get_surface_count()
			group_nodes += 1
			instance_count += node.multimesh.instance_count
	for node in _batch_nodes:
		batch_nodes += 1
		if node.multimesh != null:
			batch_instances += node.multimesh.instance_count
	for asset_key in _assets.keys():
		triangles += int(_mounts[asset_key]["triangles"]) * int(_usage.get(asset_key, 0))
	# One MultiMeshInstance3D is one draw per mesh surface (one instanced pass).
	var draw_calls := static_surfaces + batch_nodes
	return {
		"buildings": _entries.size(),
		"designs": _assets.size(),
		"group_nodes": group_nodes,
		"batch_nodes": batch_nodes,
		"batch_instances": batch_instances,
		"instances": instance_count,
		"static_surfaces": static_surfaces,
		"triangles": triangles,
		"draw_calls_estimate": draw_calls,
		"collision_bodies": _body_nodes.size(),
		"occluder_roots": _occluder_roots.size(),
	}


# --- internals ----------------------------------------------------------------


static func entry_row(value: Variant) -> Dictionary:
	if value is BuildingInstance:
		var instance: BuildingInstance = value
		if instance.blueprint == null:
			return {}
		return {
			"id": instance.id,
			"blueprint": instance.blueprint,
			"transform": instance.transform,
			"revision": instance.revision,
		}
	if value is Dictionary:
		var row: Dictionary = value
		var blueprint_value: Variant = row.get("blueprint", null)
		if not (blueprint_value is BuildingBlueprint):
			return {}
		var transform_value: Variant = row.get("transform", Transform3D.IDENTITY)
		return {
			"id": StringName(str(row.get("id", &""))),
			"blueprint": blueprint_value,
			"transform": transform_value if transform_value is Transform3D else Transform3D.IDENTITY,
			"revision": int(row.get("revision", -1)),
		}
	return {}
