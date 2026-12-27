class_name CommunityCommand
extends EditorCommand
## Zone or remove one community. Free: a community is a planning designation, not
## construction. Removing a community that still holds lots is refused, so no lot
## or building is ever left outside one.

enum Kind { CREATE, DELETE }

var kind: Kind = Kind.CREATE
var manager: ParcelManager = null
var _community: Dictionary = {}
var _index := -1


static func create(p_manager: ParcelManager, polygon: PackedVector2Array) -> CommunityCommand:
	var command := CommunityCommand.new(&"community_create", 0)
	command.kind = Kind.CREATE
	command.manager = p_manager
	command._community = {"id": &"", "name": "", "polygon": polygon}
	return command


static func erase(p_manager: ParcelManager, community_id: StringName) -> CommunityCommand:
	var command := CommunityCommand.new(&"community_delete", 0)
	command.kind = Kind.DELETE
	command.manager = p_manager
	if p_manager != null:
		command._community = p_manager.get_community(community_id)
		command._index = p_manager.get_community_index(community_id)
	return command


func execute() -> bool:
	if manager == null:
		push_warning("CommunityCommand.execute(): no parcel manager is available.")
		return false
	match kind:
		Kind.CREATE:
			var id := manager.add_community(
				_community["polygon"], str(_community.get("name", "")), _community.get("id", &"")
			)
			if id == &"":
				EventBus.notice_posted.emit({
					"text": "A community needs to be at least 25 m². Drag out a larger area.",
					"severity": 1,
					"focus": _focus(),
				})
				return false
			_community = manager.get_community(id)
			_index = manager.get_community_index(id)
			return true
		Kind.DELETE:
			if _community.is_empty():
				EventBus.notice_posted.emit({
					"text": "There's no community there. Click inside a community to remove it.",
					"severity": 0,
				})
				return false
			var refusal := delete_problem(manager, _community["id"])
			if not refusal.is_empty():
				var notice := {"text": refusal, "severity": 1}
				var focus := _focus()
				if focus != Vector3.ZERO:
					notice["focus"] = focus
				EventBus.notice_posted.emit(notice)
				return false
			return manager.remove_community(_community["id"])
	return false


func undo() -> bool:
	if manager == null or _community.is_empty():
		return false
	match kind:
		Kind.CREATE:
			if manager.enforce_communities and _holds_lots():
				return false
			return manager.remove_community(_community["id"])
		Kind.DELETE:
			return manager.insert_community(_index, _community)
	return false


func get_description() -> String:
	return "Zone community" if kind == Kind.CREATE else "Remove community"


func to_dict() -> Dictionary:
	return {
		"kind": int(kind),
		"id": String(_community.get("id", "")),
		"polygon": _community.get("polygon", PackedVector2Array()),
	}


func _focus() -> Vector3:
	var value: Variant = _community.get("polygon", PackedVector2Array())
	if not (value is PackedVector2Array):
		return Vector3.ZERO
	var polygon: PackedVector2Array = value
	if polygon.is_empty():
		return Vector3.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	var center := sum / float(polygon.size())
	return Vector3(center.x, TerrainService.get_height_at(center.x, center.y), center.y)


## Why `community_id` has to stay, or "". Shared by the command and the Bulldoze tool,
## so the reason beside the pointer is the one the command would give.
static func delete_problem(p_manager: ParcelManager, community_id: StringName) -> String:
	if p_manager == null:
		return ""
	var community := p_manager.get_community(community_id)
	if community.is_empty() or not holds_lots(p_manager, community):
		return ""
	var community_name := str(community.get("name", "")).strip_edges()
	if community_name.is_empty():
		return "This community still has lots. Remove them first, then try again."
	return "The community %s still has lots. Remove them first, then try again." % community_name


## A lot inside the community that no other community also covers.
static func holds_lots(p_manager: ParcelManager, community: Dictionary) -> bool:
	if p_manager == null or community.is_empty():
		return false
	var polygon: PackedVector2Array = community.get("polygon", PackedVector2Array())
	for parcel in p_manager.parcels_intersecting_polygon(polygon):
		var others: Array[Dictionary] = []
		for other in p_manager.get_communities():
			if other["id"] != community["id"]:
				others.append(other)
		var covered := false
		for other in others:
			if Geometry2D.clip_polygons(parcel.get_polygon(), other["polygon"]).is_empty():
				covered = true
				break
		if not covered:
			return true
	return false


func _holds_lots() -> bool:
	return holds_lots(manager, _community)
