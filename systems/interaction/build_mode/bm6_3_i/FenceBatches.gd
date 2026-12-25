extends Node3D
## BM11.3: the fences of a neighbourhood in a few meshes, one surface per material, instead of
## one node with up to four surfaces for each. Every fence keeps its own geometry here, so an
## edit builds only the meshes it is part of. The corners are those of FenceMesh, in district
## metres: a batch looks exactly like its fences one by one.

## Fences that begin in the same square share a mesh, metres.
const CHUNK_M := 96.0
## A mesh takes no further fence beyond this, so that an edit never rebuilds much.
const FULL := 60_000

var _parts := {} ## fence id -> {kind, slots, count, batch}
var _batches := {} ## Vector2i -> Array[Batch]
var _dirty := {} ## Batch -> true


class Batch:
	extends RefCounted
	var home := Vector2i.ZERO
	var ids := {} ## fence id -> true, in the order they came
	var count := 0
	var node: MeshInstance3D = null


## `slots` from FenceMesh.parts(). Shown with the next flush().
func put(id: StringName, kind: StringName, at: Vector2, slots: Dictionary) -> void:
	var home := Vector2i((at / CHUNK_M).floor())
	var count := 0
	for slot: String in slots:
		count += (slots[slot][0] as PackedVector3Array).size()
	var part: Dictionary = _parts.get(id, {})
	var batch: Batch = part.get("batch")
	# It stays where it is while it fits there: redrawing one fence is one mesh, not two.
	if batch != null and (batch.home != home or (batch.ids.size() > 1 and batch.count - int(part["count"]) + count > FULL)):
		drop(id)
		batch = null
	if batch != null:
		batch.count -= int(part["count"])
	else:
		batch = _room_for(home, count)
		batch.ids[id] = true
	batch.count += count
	_parts[id] = {"kind": kind, "slots": slots, "count": count, "batch": batch}
	_dirty[batch] = true


func drop(id: StringName) -> void:
	if not _parts.has(id):
		return
	var batch: Batch = _parts[id]["batch"]
	batch.ids.erase(id)
	batch.count -= int(_parts[id]["count"])
	_parts.erase(id)
	_dirty[batch] = true


func has(id: StringName) -> bool:
	return _parts.has(id)


## The mesh of one fence alone, or null.
func mesh_of(id: StringName) -> ArrayMesh:
	return FenceMesh.to_mesh(_parts[id]["kind"], _parts[id]["slots"]) if _parts.has(id) else null


## Build the meshes that changed. Returns how many.
func flush() -> int:
	var built := 0
	for batch: Batch in _dirty:
		if batch.ids.is_empty():
			if batch.node != null:
				batch.node.queue_free()
				batch.node = null
			var row: Array = _batches[batch.home]
			row.erase(batch)
			if row.is_empty():
				_batches.erase(batch.home)
			continue
		if batch.node == null:
			batch.node = MeshInstance3D.new()
			add_child(batch.node)
		batch.node.mesh = _join(batch.ids)
		built += 1
	_dirty.clear()
	return built


func get_stats() -> Dictionary:
	var out := {"fences": _parts.size(), "batches": 0, "surfaces": 0, "corners": 0}
	for row: Array in _batches.values():
		for batch: Batch in row:
			out["batches"] += 1
			out["corners"] += batch.count
			out["surfaces"] += batch.node.mesh.get_surface_count() if batch.node != null else 0
	return out


func _room_for(home: Vector2i, count: int) -> Batch:
	if not _batches.has(home):
		_batches[home] = []
	for batch: Batch in _batches[home]:
		if batch.count + count <= FULL:
			return batch
	var fresh := Batch.new()
	fresh.home = home
	_batches[home].append(fresh)
	return fresh


func _join(ids: Dictionary) -> ArrayMesh:
	var stores := {} ## material -> [corners, normals]
	for id: StringName in ids:
		var part: Dictionary = _parts[id]
		for slot: String in part["slots"]:
			var material := FenceCatalog.material(part["kind"], slot)
			if not stores.has(material):
				stores[material] = [PackedVector3Array(), PackedVector3Array()]
			var store: Array = stores[material]
			var from: Array = part["slots"][slot]
			store[0].append_array(from[0])
			store[1].append_array(from[1])
	var mesh := ArrayMesh.new()
	for material: Material in stores:
		FenceMesh.add_surface(mesh, stores[material], material)
	return mesh
