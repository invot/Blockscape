class_name RoadMaskStore
extends RoadAsphaltMask
## The asphalt mask of a district that is kept between edits (BM5.1): the pieces of one road
## or junction can be taken out again. Cuts are made in a fixed order, so a street comes out
## the same whether it was rebuilt alone or with all the others.

var _of_owner := {} ## owner -> PackedInt32Array
var _keys := {} ## index -> sort key


func add(polygon: PackedVector2Array, height: float, owner: StringName) -> void:
	var from := _polygons.size()
	super.add(polygon, height, owner)
	var own: PackedInt32Array = _of_owner.get(owner, PackedInt32Array())
	for index in range(from, _polygons.size()):
		_keys[index] = "%s/%05d" % [owner, own.size()]
		own.append(index)
	_of_owner[owner] = own


func remove(owner: StringName) -> void:
	for index: int in _of_owner.get(owner, PackedInt32Array()):
		for cell in _cells_of(_bounds[index]):
			var list: PackedInt32Array = _cells.get(cell, PackedInt32Array())
			var at := list.find(index)
			if at >= 0:
				list.remove_at(at)
				_cells[cell] = list
		_polygons[index] = PackedVector2Array()
		_keys.erase(index)
	_of_owner.erase(owner)


## The places a road or junction covers.
func bounds_of(owner: StringName) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for index: int in _of_owner.get(owner, PackedInt32Array()):
		out.append(_bounds[index])
	return out


func _near(box: Rect2, height: float, own: Array[StringName]) -> PackedInt32Array:
	var found := super._near(box, height, own)
	if found.size() < 2:
		return found
	var order := Array(found)
	order.sort_custom(func(a: int, b: int) -> bool: return _keys[a] < _keys[b])
	return PackedInt32Array(order)
