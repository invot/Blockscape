class_name DistrictGroup
extends RefCounted
## Several buildings and props picked together (BM3.2). SelectionService keeps holding one
## target, the last one picked; this holds the others beside it. A pick returns a fresh
## PropHandle every time, so members are known by id.

signal changed(count: int)

var prop_field: PropField = null

var _members: Dictionary = {} ## key -> Object


## "" for a thing that cannot be in a group (a lot, a road, bare ground).
static func key_of(target: Object) -> String:
	if target == null or not is_instance_valid(target):
		return ""
	if target is PropHandle:
		return "prop:%s" % (target as PropHandle).id
	if target is BuildingInstance:
		return "building:%s" % (target as BuildingInstance).id
	return ""


func has(target: Object) -> bool:
	return _members.has(key_of(target))


## Members that still exist, in the order they were picked.
func members() -> Array[Object]:
	var out: Array[Object] = []
	for key: String in _members.keys():
		if is_live(_members[key]):
			out.append(_members[key])
		else:
			_members.erase(key)
	return out


func is_live(target: Object) -> bool:
	if target is PropHandle:
		return prop_field != null and is_instance_valid(prop_field) \
			and prop_field.has_prop((target as PropHandle).id)
	if target is BuildingInstance:
		var buildings: Object = ServiceLocator.get_service(&"buildings")
		return buildings != null and buildings.has_method(&"has") \
			and bool(buildings.call(&"has", (target as BuildingInstance).id))
	return false


## True when `target` is a member afterwards.
func toggle(target: Object) -> bool:
	var key := key_of(target)
	if key.is_empty():
		return false
	var added := not _members.has(key)
	if added:
		_members[key] = target
	else:
		_members.erase(key)
	changed.emit(members().size())
	return added


func add_all(targets: Array[Object]) -> void:
	for target in targets:
		var key := key_of(target)
		if not key.is_empty():
			_members[key] = target
	changed.emit(members().size())


func clear() -> void:
	if _members.is_empty():
		return
	_members.clear()
	changed.emit(0)


func outlines() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for member in members():
		if member is PropHandle:
			var prop := member as PropHandle
			out.append(PropCatalog.footprint_polygon(
				prop.entry_id, Vector2(prop.position.x, prop.position.z)))
		else:
			out.append((member as BuildingInstance).get_footprint_world())
	return out


## Every building and prop whose centre lies inside a plan polygon.
func inside(polygon: PackedVector2Array) -> Array[Object]:
	var out: Array[Object] = []
	if polygon.size() < 3:
		return out
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method(&"overlaps_polygon"):
		for item: Variant in buildings.call(&"overlaps_polygon", polygon) as Array:
			var instance := item as BuildingInstance
			if instance != null and Geometry2D.is_point_in_polygon(
					instance.get_aabb().get_center(), polygon):
				out.append(instance)
	if prop_field != null and is_instance_valid(prop_field):
		for handle in prop_field.handles_in_polygon(polygon):
			out.append(handle)
	return out
