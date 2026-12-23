extends RefCounted
## The buildings a lot names, put back in their exact order (BM3.1). The lot lists its
## main building first; linking them again one by one would leave a garage in front.


## Order only: every id of `ids` must already be linked. The caller restores the lot's
## own lock afterwards, because letting go of a building can open it.
static func reorder(lots: Object, lot_id: StringName, ids: Array[StringName], protected: Array[StringName]) -> void:
	if lots == null or ids.size() < 2:
		return
	for method in ["get_parcel", "release_building", "assign_building"]:
		if not lots.has_method(method):
			return
	var lot: Object = lots.call("get_parcel", lot_id)
	if lot == null or not lot.has_method("get_building_ids"):
		return
	var now: Array[StringName] = []
	for raw: Variant in lot.call("get_building_ids"):
		now.append(StringName(str(raw)))
	if now == ids:
		return
	for id in ids:
		if not now.has(id):
			return
	for id in now:
		lots.call("release_building", lot_id, id)
	for id in ids:
		lots.call("assign_building", lot_id, id, protected.has(id))
	for id in now:
		if not ids.has(id):
			lots.call("assign_building", lot_id, id, protected.has(id))
