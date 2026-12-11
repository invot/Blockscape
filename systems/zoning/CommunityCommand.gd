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
		EventBus.toast.emit(2, "Parcel registry is not ready.")
		return false
	match kind:
		Kind.CREATE:
			var id := manager.add_community(
				_community["polygon"], str(_community.get("name", "")), _community.get("id", &"")
			)
			if id == &"":
				EventBus.toast.emit(1, "Community too small (25 m² minimum).")
				return false
			_community = manager.get_community(id)
			_index = manager.get_community_index(id)
			return true
		Kind.DELETE:
			if _community.is_empty():
				EventBus.toast.emit(0, "No community there.")
				return false
			if _holds_lots():
				EventBus.toast.emit(1, "Remove the lots in %s first." % str(_community.get("name", "this community")))
				return false
			return manager.remove_community(_community["id"])
	return false


func undo() -> bool:
	if manager == null or _community.is_empty():
		return false
	match kind:
		Kind.CREATE:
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


## A lot inside the community that no other community also covers.
func _holds_lots() -> bool:
	var polygon: PackedVector2Array = _community.get("polygon", PackedVector2Array())
	for parcel in manager.parcels_intersecting_polygon(polygon):
		var others: Array[Dictionary] = []
		for community in manager.get_communities():
			if community["id"] != _community["id"]:
				others.append(community)
		var covered := false
		for community in others:
			if Geometry2D.clip_polygons(parcel.get_polygon(), community["polygon"]).is_empty():
				covered = true
				break
		if not covered:
			return true
	return false
