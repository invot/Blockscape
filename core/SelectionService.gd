extends Node
## Hover + selection. Duck-typed inspectables only: an object is storable when it
## implements get_inspect_rows(). Contract: skills/01-architecture-contracts.md §7.

var _hovered: Object = null
var _selected: Object = null


func set_hover(target: Object) -> void:
	if _hovered != null and not is_instance_valid(_hovered):
		_hovered = null
	var next := _validate(target)
	if next == _hovered:
		return
	_hovered = next
	EventBus.hover_changed.emit(_hovered)


func set_selection(target: Object) -> void:
	if _selected != null and not is_instance_valid(_selected):
		_selected = null
	var next := _validate(target)
	if next == _selected:
		return
	_selected = next
	EventBus.selection_changed.emit(_selected)


func clear_hover() -> void:
	set_hover(null)


func clear_selection() -> void:
	set_selection(null)


func get_hovered() -> Object:
	if _hovered != null and not is_instance_valid(_hovered):
		_hovered = null
	return _hovered


func get_selected() -> Object:
	if _selected != null and not is_instance_valid(_selected):
		_selected = null
	return _selected


func has_selection() -> bool:
	return get_selected() != null


func _validate(target: Object) -> Object:
	if target == null:
		return null
	if not is_instance_valid(target):
		return null
	if not target.has_method("get_inspect_rows"):
		return null
	return target
