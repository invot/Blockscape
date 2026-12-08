extends Node
## Save/load facade. P0.1 ships the provider registry only; save_to/load_from are
## wired in P2.2 but their signatures are final now. Contract §5b.
##
## Every provider implements:
##   get_save_version() -> int
##   save_state() -> Dictionary
##   load_state(state: Dictionary) -> Error
## and unregisters itself in _exit_tree().

const SAVE_VERSION := 1

var _providers: Dictionary = {} ## StringName -> Node


func register_provider(id: StringName, node: Node) -> void:
	if id == &"":
		push_error("SaveService.register_provider(): empty id.")
		return
	if node == null or not is_instance_valid(node):
		push_error("SaveService.register_provider('%s'): null or freed node." % id)
		return
	if not node.has_method("get_save_version") or not node.has_method("save_state") or not node.has_method("load_state"):
		push_error("SaveService.register_provider('%s'): missing get_save_version()/save_state()/load_state()." % id)
		return
	_providers[id] = node


func unregister_provider(id: StringName) -> void:
	_providers.erase(id)


func has_provider(id: StringName) -> bool:
	return get_provider(id) != null


func get_provider(id: StringName) -> Node:
	var node: Variant = _providers.get(id)
	if node == null or not is_instance_valid(node):
		return null
	return node as Node


func get_provider_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in _providers.keys():
		out.append(key)
	return out


func save_to(_path: String = "user://saves/autosave.res") -> Error:
	return ERR_UNAVAILABLE


func load_from(_path: String = "user://saves/autosave.res") -> Error:
	return ERR_UNAVAILABLE
