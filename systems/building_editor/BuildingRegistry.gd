class_name BuildingRegistry
extends Node
## Placed buildings, keyed by StringName. A 20 m uniform grid indexes each
## instance's world AABB, so overlap and pick queries touch a handful of cells
## instead of every building. Registered as ServiceLocator &"buildings" and as a
## save provider; both are released in _exit_tree (contract §5b, §9).
##
## One ArrayMesh per blueprint signature is shared by every copy of that shell.

const DetailField := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailField.gd")
const SERVICE_KEY := &"buildings"
const SAVE_VERSION := 1
const CELL_SIZE := 20.0
const MAX_CACHED_MESHES := 64
const MAX_CELLS_PER_QUERY := 4096

var _instances: Dictionary = {} ## StringName -> BuildingInstance
var _order: Array[StringName] = []
var _aabbs: Dictionary = {} ## StringName -> Rect2
var _grid: Dictionary = {} ## Vector2i -> Array[StringName]
var _nodes: Dictionary = {} ## StringName -> MeshInstance3D (no-bake fallback only)
var _mesh_cache: Dictionary = {} ## int -> ArrayMesh
var _display: Node3D = null
## Normal district views mount the Wave 5 bake district instead of one
## MeshInstance3D per building. The bake is a rendering detail: all save, pick and
## collision-free selection state stays in the instance dictionaries above.
var _bake: RuntimeBakeDistrict = null
var _bulk_load := false
var _hidden: Dictionary = {} ## StringName -> true, drawn by an editor instead
var _planted: Dictionary = {} ## StringName -> {node, blueprint}: climbing plants on it (CR-103)
var _details: DetailField = null ## small details of every building that has some (CR-104)
var _revision := 0
var _stock_ids: Array[StringName] = []


## Register the service and point it at the lane's display root. Call once from
## BuildingRoot; tests call it with a null parent.
func setup(display_parent: Node3D = null) -> void:
	_destroy_bake()
	_display = display_parent
	ServiceLocator.register(SERVICE_KEY, self)
	SaveService.register_provider(SERVICE_KEY, self)
	_mount_bake()
	_sync_bake()


## Unregister without leaving it to _exit_tree (used by tests and teardown).
func shutdown() -> void:
	ServiceLocator.unregister(SERVICE_KEY, self)
	SaveService.unregister_provider(SERVICE_KEY)
	_destroy_bake()


func _exit_tree() -> void:
	shutdown()


## Registry writes also validate ownership. This covers silent growth and restore
## as well as ordinary player commands. Isolated preview meshes never come here.
func accepts_instance(instance: BuildingInstance, destination: StringName = &"") -> bool:
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots == null or not lots.enforce_communities:
		return true
	if instance == null or instance.blueprint == null:
		return false
	var lot := lots.get_parcel(destination if destination != &"" else instance.parcel_id)
	if not lots.accepts_site(lot):
		return false
	if not _ownership_ok(instance, lot):
		return false
	return ParcelManager.contains_outline(lot.get_polygon(), instance.get_footprint_world())


## One main building per lot, and its own garage or shed beside it (CR-094). While a
## whole property moves, its main building may already stand on the other lot.
func _ownership_ok(instance: BuildingInstance, lot: ZoneParcel) -> bool:
	var rows: Array[Dictionary] = [{"id": instance.id, "primary_id": instance.primary_id}]
	if String(instance.id).is_empty():
		rows[0]["id"] = &"new"
	for id in lot.building_ids:
		# A save made before bulldozing freed its lot can name a building that is gone.
		if id != instance.id and _instances.has(id):
			rows.append({"id": id, "primary_id": (_instances[id] as BuildingInstance).primary_id})
	var primary := instance.primary_id
	if primary != &"" and _instances.has(primary) and not lot.building_ids.has(primary):
		rows.append({"id": primary, "primary_id": (_instances[primary] as BuildingInstance).primary_id})
	return PropertyLotRules.check_ownership(rows).is_empty()


func add(instance: BuildingInstance) -> bool:
	if not accepts_instance(instance):
		return false
	if instance == null or not instance.is_valid():
		return false
	var id := instance.id
	if String(id).is_empty():
		id = Ids.next(&"bld")
		instance.id = id
	if _instances.has(id):
		return false
	_insert(instance, true)
	return true


## Put an instance back without announcing a placement. An undo of a replacement
## must not look like a new building to metrics, audio or save listeners.
func restore(instance: BuildingInstance) -> bool:
	if not accepts_instance(instance):
		return false
	if instance == null or not instance.is_valid():
		return false
	if _instances.has(instance.id):
		return false
	_insert(instance, false)
	return true


## Remove and return the instance so an undo can put the same object back.
func remove(id: StringName) -> BuildingInstance:
	return _erase(id, true)


## Remove without announcing a demolition. A composite transaction owns its
## notifications: it detaches what it replaces, and publishes building_removed once
## the whole edit has committed (BC5.1). An undo path uses restore() to put the
## same object back silently.
func detach(id: StringName) -> BuildingInstance:
	return _erase(id, false)


func _erase(id: StringName, announce: bool) -> BuildingInstance:
	if not _instances.has(id):
		return null
	var instance: BuildingInstance = _instances[id]
	_instances.erase(id)
	_order.erase(id)
	_remove_from_index(id)
	var node: Node = _nodes.get(id)
	if node != null and is_instance_valid(node):
		node.free()
	_nodes.erase(id)
	_sync_bake()
	_revision += 1
	if announce:
		EventBus.building_removed.emit(id)
	return instance


## Swap the shell on a placed instance without touching its id, order or money.
## The display node is rebuilt from the new blueprint and the spatial index is
## refilled at the new bounds. Nothing is announced: the owning command publishes
## once the commit succeeded. Used by ApplyLotEditCommand's revision path and its
## undo.
func replace_blueprint(id: StringName, blueprint: BuildingBlueprint, transform: Transform3D) -> bool:
	if not _instances.has(id):
		return false
	if blueprint == null or not blueprint.validate():
		return false
	var instance: BuildingInstance = _instances[id]
	if instance == null:
		return false
	var candidate := BuildingInstance.new()
	candidate.id = id
	candidate.blueprint = blueprint
	candidate.transform = transform
	candidate.primary_id = instance.primary_id
	if not accepts_instance(candidate, instance.parcel_id):
		return false
	_remove_from_index(id)
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = transform
	instance.id = id
	instance.revision += 1
	var bounds := instance.get_aabb()
	_aabbs[id] = bounds
	_index_insert(id, bounds)
	var node: Node = _nodes.get(id)
	if node != null and is_instance_valid(node):
		node.free()
	_nodes.erase(id)
	if _bake == null:
		var created := _create_display(instance)
		if created != null:
			_nodes[id] = created
	_sync_bake()
	_revision += 1
	return true


## Move a placed instance to a new transform without touching its id, order or
## display node. RelocateBuildingCommand owns the money and the undo; this method
## only retransforms the world and reindexes the spatial grid.
func move(id: StringName, transform: Transform3D) -> bool:
	if not _instances.has(id):
		return false
	var instance: BuildingInstance = _instances[id]
	if instance == null or instance.blueprint == null:
		return false
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots != null and lots.enforce_communities:
		var destination := lots.parcel_at(Vector2(transform.origin.x, transform.origin.z))
		var candidate := BuildingInstance.new()
		candidate.blueprint = instance.blueprint
		candidate.transform = transform
		candidate.id = id
		candidate.primary_id = instance.primary_id
		if destination == null or not accepts_instance(candidate, destination.id):
			return false
	_remove_from_index(id)
	instance.transform = transform
	instance.revision += 1
	var bounds := instance.get_aabb()
	_aabbs[id] = bounds
	_index_insert(id, bounds)
	var node: Node3D = _nodes.get(id) as Node3D
	if node != null and is_instance_valid(node):
		node.transform = transform
	elif _bake != null:
		_sync_bake()
	_revision += 1
	return true


func has(id: StringName) -> bool:
	return _instances.has(id)


func get_instance(id: StringName) -> BuildingInstance:
	return _instances.get(id)


## The main building of the property `id` belongs to: itself for a main building.
func get_primary(id: StringName) -> BuildingInstance:
	var found: BuildingInstance = _instances.get(id)
	if found == null or found.primary_id == &"":
		return found
	return _instances.get(found.primary_id)


## The garages and sheds of one main building, oldest first whatever was undone since.
func get_accessories(id: StringName) -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	if id == &"":
		return out
	for other in _order:
		var instance: BuildingInstance = _instances.get(other)
		if instance != null and instance.primary_id == id:
			out.append(instance)
	out.sort_custom(func(a: BuildingInstance, b: BuildingInstance) -> bool:
		return String(a.id).naturalnocasecmp_to(String(b.id)) < 0
	)
	return out


## Every building of the property `id` belongs to, main building first.
func get_property(id: StringName) -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	var primary := get_primary(id)
	if primary == null:
		if _instances.has(id):
			out.append(_instances[id])
		return out
	out.append(primary)
	out.append_array(get_accessories(primary.id))
	return out


func get_all() -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	for id in _order:
		var instance: BuildingInstance = _instances.get(id)
		if instance != null:
			out.append(instance)
	return out


func get_count() -> int:
	return _order.size()


## The mounted Wave 5 district renderer, or null in tests and headless fixtures
## that have no display root. Public so the release evidence can inspect its
## MultiMesh nodes and draw-call estimate without reaching into private state.
func get_bake_district() -> RuntimeBakeDistrict:
	return _bake


## The registry-wide edit counter. Every add, remove, swap and move bumps it, so a
## cache, a listener or a staged quote can tell that the city changed.
func get_revision() -> int:
	return _revision


## Put the counter back to the value a transaction recorded before it changed the
## content, once that transaction restored the exact same content inside one
## synchronous failed apply. It is never a save or undo path: an undo keeps its
## new revision so an old quote cannot commit over a real edit.
func restore_revision(value: int) -> void:
	_revision = maxi(value, 0)


## The build menu must also work before the district contains a single building.
## Stock is immutable. User designs can be saved or deleted between menu opens.
func get_catalog_types() -> Array[StringName]:
	if _stock_ids.is_empty():
		for design in BlueprintLibrary.list_stock():
			_stock_ids.append(design.id)
	var ids := _stock_ids.duplicate()
	for design in BlueprintLibrary.list_user():
		if not ids.has(design.id):
			ids.append(design.id)
	return ids


func get_saved_designs() -> Dictionary:
	var titles := {}
	for design in BlueprintLibrary.list_user():
		titles[design.id] = design.name
	return titles


## The catalog reuses the same
## mesh cache as placed buildings and never creates a district instance.
func get_catalog_preview(id: StringName) -> Dictionary:
	var blueprint := BlueprintLibrary.load_blueprint(id)
	if blueprint == null:
		return {}
	return {
		"mesh": get_mesh_for(blueprint),
		"name": blueprint.name,
		"floors": blueprint.floors.size(),
		"price": blueprint.calculate_base_cost(),
		"use": String(blueprint.use_tag).capitalize(),
	}


## Unique blueprint ids already placed.
func get_types() -> Array[StringName]:
	var out: Array[StringName] = []
	for instance in get_all():
		if not out.has(instance.blueprint_id):
			out.append(instance.blueprint_id)
	return out


func query_aabb(rect: Rect2) -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	var seen: Dictionary = {}
	for cell in _cells_for_rect(rect):
		for id in _grid.get(cell, []):
			if seen.has(id):
				continue
			seen[id] = true
			var instance: BuildingInstance = _instances.get(id)
			var bounds: Rect2 = _aabbs.get(id, Rect2())
			if instance != null and bounds.intersects(rect):
				out.append(instance)
	out.sort_custom(func(a: BuildingInstance, b: BuildingInstance) -> bool:
		return String(a.id) < String(b.id)
	)
	return out


func query_at(point: Vector2) -> BuildingInstance:
	var cell := _cell_of(point)
	for id in _grid.get(cell, []):
		var instance: BuildingInstance = _instances.get(id)
		if instance != null and Geom2D.point_in_polygon(point, instance.get_footprint_world()):
			return instance
	return null


## Instances whose world footprint overlaps `polygon`. `ignore_id` lets a
## relocation check ignore the building being moved.
func overlaps_polygon(polygon: PackedVector2Array, ignore_id: StringName = &"") -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	if polygon.size() < 3:
		return out
	var bounds := _bounds_of(polygon)
	for instance in query_aabb(bounds):
		if instance.id == ignore_id:
			continue
		if _polygons_overlap(polygon, instance.get_footprint_world()):
			out.append(instance)
	return out


func get_mesh_for(blueprint: BuildingBlueprint) -> ArrayMesh:
	if blueprint == null:
		return null
	var signature := blueprint.get_signature()
	if _mesh_cache.has(signature):
		return _mesh_cache[signature]
	if _mesh_cache.size() >= MAX_CACHED_MESHES:
		_mesh_cache.clear()
	var mesh := BuildingShellBuilder.build_mesh(blueprint)
	_mesh_cache[signature] = mesh
	return mesh


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var list: Array[Dictionary] = []
	for id in _order:
		var instance: BuildingInstance = _instances.get(id)
		if instance == null:
			continue
		# A placed shell can be mutated after add; never serialize an off-grid one.
		if not instance.is_valid():
			push_warning("BuildingRegistry.save_state(): skipping invalid instance %s." % id)
			continue
		list.append(instance.to_dict())
	return {
		"save_version": SAVE_VERSION,
		"revision": _revision,
		"instances": list,
	}


## Validate both sections before SaveService replaces anything in the live world.
## An obsolete open-land district stays intact on disk for the earlier build.
func district_load_problem(sections: Dictionary) -> String:
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots == null or not lots.enforce_communities:
		return ""
	var zoning: Variant = sections.get(&"parcels", {})
	var buildings: Variant = sections.get(&"buildings", {})
	if not zoning is Dictionary or not buildings is Dictionary:
		return "The lot or building section is damaged."
	var owners: Dictionary = {}
	var sites: Dictionary = {}
	var households: Dictionary = {} ## lot -> ownership rows
	var communities: Variant = zoning.get("communities", [])
	var parcels: Variant = zoning.get("parcels", [])
	var instances: Variant = buildings.get("instances", [])
	if not communities is Array or not parcels is Array or not instances is Array:
		return "The community, lot or building list is damaged."
	for row in communities:
		if not row is Dictionary or not row.get("polygon") is PackedVector2Array:
			return "A community has no usable boundary."
		owners[str(row.get("id", ""))] = row.polygon
	for site in parcels:
		if not site is Dictionary or not site.get("polygon") is PackedVector2Array:
			return "A lot has no usable outline."
		var owner := str(site.get("community_id", ""))
		var id := str(site.get("id", ""))
		var found := false
		for key in owners:
			if (owner == "" or owner == key) and ParcelManager.contains_outline(owners[key], site.polygon):
				found = true
				break
		if not found or sites.has(id) or id.is_empty():
			return "Lot %s needs a single enclosing community." % id
		sites[id] = site
	for row in instances:
		var instance := BuildingInstance.from_dict(row) if row is Dictionary else null
		if instance == null:
			return "A building record is damaged."
		var id := String(instance.parcel_id)
		if not sites.has(id) or not ParcelManager.contains_outline(sites[id].polygon, instance.get_footprint_world()):
			return "Building %s needs its own lot inside a community." % instance.id
		if not sites[id].get("building_ids", []).has(String(instance.id)):
			return "Building %s has no matching lot record." % instance.id
		var rows: Array[Dictionary] = []
		if households.has(id):
			rows = households[id]
		rows.append({"id": instance.id, "primary_id": instance.primary_id})
		households[id] = rows
	for id: String in households:
		var household: Array[Dictionary] = households[id]
		var problems := PropertyLotRules.check_ownership(household)
		if not problems.is_empty():
			return "Building %s needs its own lot inside a community." % problems[0]["structure"]
	return ""


func load_state(state: Dictionary) -> Error:
	_bulk_load = true
	_clear_silent()
	var raw_list: Variant = state.get("instances", [])
	var rows: Array = []
	if raw_list is Array:
		rows = raw_list as Array
	else:
		push_warning("BuildingRegistry.load_state(): 'instances' is not an array; nothing loaded.")
	var skipped := 0
	var loaded: Array[BuildingInstance] = []
	for raw in rows:
		if not (raw is Dictionary):
			skipped += 1
			continue
		var instance := BuildingInstance.from_dict(raw as Dictionary)
		if instance == null:
			skipped += 1
			continue
		loaded.append(instance)
	# An undo can leave a garage in front of its house, so the houses go in first. The
	# saved order stays the order.
	for accessories: bool in [false, true]:
		for instance in loaded:
			if (instance.primary_id != &"") != accessories:
				continue
			if _instances.has(instance.id) or not accepts_instance(instance):
				skipped += 1
				continue
			_insert(instance, false)
	_order.clear()
	for instance in loaded:
		if _instances.get(instance.id) == instance:
			_order.append(instance.id)
	if skipped > 0:
		push_warning("BuildingRegistry.load_state(): skipped %d malformed entr(ies)." % skipped)
	# _clear_silent() and every _insert() above bump _revision. The saved counter must
	# win, or save -> load -> save changes one int and a cache keyed on revision keeps
	# the pre-load world. Clamp at zero: a hand-edited save could carry a negative.
	_revision = maxi(int(state.get("revision", _revision)), 0)
	_bulk_load = false
	_sync_bake()
	return OK


# --- internals --------------------------------------------------------------


func _insert(instance: BuildingInstance, announce: bool) -> void:
	var id := instance.id
	_instances[id] = instance
	_order.append(id)
	var bounds := instance.get_aabb()
	_aabbs[id] = bounds
	_index_insert(id, bounds)
	if _bake == null:
		var node := _create_display(instance)
		if node != null:
			_nodes[id] = node
	elif not _bulk_load:
		_sync_bake()
	Ids.observe(id)
	_revision += 1
	if announce:
		EventBus.building_placed.emit(id)


func _clear_silent() -> void:
	for id in _nodes.keys():
		var node: Node = _nodes[id]
		if node != null and is_instance_valid(node):
			node.free()
	_nodes.clear()
	_instances.clear()
	_order.clear()
	_aabbs.clear()
	_grid.clear()
	_revision += 1
	if not _bulk_load:
		_sync_bake()


func _mount_bake() -> void:
	if _bake != null or _display == null or not is_instance_valid(_display):
		return
	_bake = RuntimeBakeDistrict.new()
	_bake.name = "BakedBuildingDistrict"
	# Own the renderer under the registry so freeing the registry frees it too.
	# top_level keeps its instance transforms in district/world space even if the
	# registry is parented under a transformed lane root.
	add_child(_bake)
	_bake.top_level = true
	_bake.transform = Transform3D.IDENTITY
	# Collision stays off: the registry never owned collision before, and the
	# district's ground raycasts must keep seeing through placed shells. Occluders
	# are a rendering-only win and stay on for normal views.
	_bake.setup(null, {"collision_enabled": false, "occluders": true})


func _destroy_bake() -> void:
	if _bake != null and is_instance_valid(_bake):
		_bake.free()
	_bake = null
	for held: Dictionary in _planted.values():
		if is_instance_valid(held["node"]):
			(held["node"] as Node3D).free()
	_planted.clear()
	if _details != null and is_instance_valid(_details):
		_details.free()
	_details = null


## Rebuild the district MultiMesh groups from the live instance list. The bake
## shares one asset per design and one MultiMesh per group/batch, so draw calls
## scale with distinct designs rather than placed copies.
func _sync_bake() -> void:
	if _bake == null or _bulk_load or not is_instance_valid(_bake):
		return
	_sync_plants()
	if _details == null:
		_details = DetailField.new()
		add_child(_details)
	_details.sync(_instances, _hidden)
	if _hidden.is_empty():
		_bake.set_entries(get_all())
		return
	var shown: Array[BuildingInstance] = []
	for instance in get_all():
		if not _hidden.has(instance.id):
			shown.append(instance)
	_bake.set_entries(shown)


## The plants of every building that has some. They move with their building; only another
## design is laid out again.
func _sync_plants() -> void:
	for id: StringName in _planted.keys():
		var instance: BuildingInstance = _instances.get(id)
		if instance == null or _hidden.has(id) or not _has_plants(instance):
			(_planted[id]["node"] as Node3D).free()
			_planted.erase(id)
	for id in _order:
		var instance: BuildingInstance = _instances[id]
		if _hidden.has(id) or not _has_plants(instance):
			continue
		var held: Dictionary = _planted.get(id, {})
		if held.is_empty():
			var node := Node3D.new()
			node.name = "Plants_%s" % String(id).validate_node_name()
			node.top_level = true
			add_child(node)
			held = {"node": node, "blueprint": null}
			_planted[id] = held
		(held["node"] as Node3D).global_transform = instance.transform
		if not is_same(held["blueprint"], instance.blueprint):
			held["blueprint"] = instance.blueprint
			ClimberView.ensure().dress(held["node"], instance.blueprint.blocks[ClimberRules.KEY], GrowthSurfaces.rows(instance.blueprint, Transform3D.IDENTITY))


static func _has_plants(instance: BuildingInstance) -> bool:
	if instance.blueprint == null:
		return false
	var rows: Variant = instance.blueprint.blocks.get(ClimberRules.KEY)
	return rows is Array and not (rows as Array).is_empty()


## Stop (or resume) drawing one placed building while an editor draws it itself.
## Rendering only: the instance, its lot and its save record are untouched.
func set_hidden(id: StringName, hidden: bool) -> void:
	if hidden == _hidden.has(id):
		return
	if hidden:
		_hidden[id] = true
	else:
		_hidden.erase(id)
	var node := _nodes.get(id) as Node3D
	if node != null and is_instance_valid(node):
		node.visible = not hidden
	_sync_bake()


func _create_display(instance: BuildingInstance) -> MeshInstance3D:
	if _bake != null:
		return null
	if _display == null or not is_instance_valid(_display):
		return null
	if instance.blueprint == null:
		return null
	var mesh := get_mesh_for(instance.blueprint)
	if mesh == null:
		return null
	var node := MeshInstance3D.new()
	node.name = String(instance.id)
	node.mesh = mesh
	node.transform = instance.transform
	_display.add_child(node)
	return node


func _index_insert(id: StringName, bounds: Rect2) -> void:
	for cell in _cells_for_rect(bounds):
		var list: Array = _grid.get(cell, [])
		if not list.has(id):
			list.append(id)
			_grid[cell] = list


func _remove_from_index(id: StringName) -> void:
	var bounds: Rect2 = _aabbs.get(id, Rect2())
	for cell in _cells_for_rect(bounds):
		var list: Array = _grid.get(cell, [])
		list.erase(id)
		if list.is_empty():
			_grid.erase(cell)
		else:
			_grid[cell] = list
	_aabbs.erase(id)


func _cells_for_rect(rect: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var first := _cell_of(rect.position)
	var last := _cell_of(rect.end)
	# A malformed footprint must not spin this into millions of cells.
	last.x = mini(last.x, first.x + 63)
	last.y = mini(last.y, first.y + 63)
	var budget := MAX_CELLS_PER_QUERY
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			out.append(Vector2i(x, y))
			budget -= 1
			if budget <= 0:
				return out
	return out


func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL_SIZE), floori(point.y / CELL_SIZE))


func _polygons_overlap(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	if not Geometry2D.intersect_polygons(a, b).is_empty():
		return true
	for point in a:
		if Geom2D.point_in_polygon(point, b):
			return true
	for point in b:
		if Geom2D.point_in_polygon(point, a):
			return true
	return false


static func _bounds_of(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)
