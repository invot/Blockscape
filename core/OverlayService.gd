extends Node
## Info overlays: provider registry, exclusive groups, heatmaps.
## COMPLETE in P0.1 — five later prompts depend on it. Contract §5c.
##
## A provider is any Object with:
##   get_overlay_group() -> StringName        ("info" | "grids"); optional, defaults "info"
##   get_heatmap() -> Texture2D               or draw_overlay(canvas: CanvasItem)
##   get_overlay_label() -> String            optional, for the chip/legend
## Overlays are exclusive within a group; different groups may be active together.

var _providers: Dictionary = {} ## StringName -> Object
var _active: Array[StringName] = []


func register_provider(id: StringName, provider: Object) -> void:
	if id == &"":
		push_error("OverlayService.register_provider(): empty id.")
		return
	if provider == null or not is_instance_valid(provider):
		push_error("OverlayService.register_provider('%s'): null or freed provider." % id)
		return
	_providers[id] = provider
	# Replacing a live provider must not break group exclusivity.
	if _active.has(id):
		_disable_group_peers(id)


func unregister_provider(id: StringName) -> void:
	if not _providers.has(id):
		return
	_providers.erase(id)
	if _active.has(id):
		_active.erase(id)
		EventBus.overlay_toggled.emit(id, false)


func has_provider(id: StringName) -> bool:
	return _provider(id) != null


func get_provider(id: StringName) -> Object:
	return _provider(id)


func get_group(id: StringName) -> StringName:
	var provider := _provider(id)
	if provider != null and provider.has_method("get_overlay_group"):
		var group: Variant = provider.get_overlay_group()
		if group is StringName or group is String:
			return StringName(group)
	return &"info"


func set_overlay(id: StringName, enabled: bool) -> void:
	if _provider(id) == null:
		return
	if enabled:
		if _active.has(id):
			return
		_disable_group_peers(id)
		_active.append(id)
		EventBus.overlay_toggled.emit(id, true)
	else:
		if not _active.has(id):
			return
		_active.erase(id)
		EventBus.overlay_toggled.emit(id, false)


func toggle_overlay(id: StringName) -> void:
	set_overlay(id, not is_active(id))


func is_active(id: StringName) -> bool:
	if not _active.has(id):
		return false
	if _provider(id) == null:
		_active.erase(id)
		return false
	return true


func get_active() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _active.duplicate():
		if is_active(id):
			out.append(id)
	return out


func get_label(id: StringName) -> String:
	var provider := _provider(id)
	if provider != null and provider.has_method("get_overlay_label"):
		var label: Variant = provider.get_overlay_label()
		if label is String and not (label as String).is_empty():
			return label
	return String(id).capitalize()


func get_heatmap(id: StringName) -> Texture2D:
	var provider := _provider(id)
	if provider == null or not provider.has_method("get_heatmap"):
		return null
	var texture: Variant = provider.get_heatmap()
	if texture is Texture2D:
		return texture as Texture2D
	return null


func _provider(id: StringName) -> Object:
	var provider: Variant = _providers.get(id)
	if provider == null:
		return null
	if not is_instance_valid(provider):
		_providers.erase(id)
		return null
	return provider


func _disable_group_peers(id: StringName) -> void:
	var group := get_group(id)
	for other in _active.duplicate():
		if other == id:
			continue
		if get_group(other) == group:
			_active.erase(other)
			EventBus.overlay_toggled.emit(other, false)
