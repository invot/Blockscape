extends RefCounted
## Build mode BM7.1: shows the levelled ground of an open draft. Swaps the meshes of the
## terrain chunks it touches and nothing else: heights, revision and saves stay as they are.

const Grade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")

var _canvas: TerrainCanvas = null
var _cut: Grade.Cut = null
var _shown: Dictionary = {}  ## point of the drawn lattice -> height
var _chunks: Dictionary = {} ## chunk -> {job, lattice: as it is, own: the chunk's mesh, mesh: ours}
var _stamp := Vector2i(-1, -1)


## Draw the ground of `cut`; null, or one that changes nothing, shows the district's own.
func show(cut: Grade.Cut) -> void:
	var canvas := TerrainService.get_canvas()
	if canvas != _canvas:
		hide()
		_canvas = canvas
	if canvas == null or canvas.config == null:
		return
	var stamp := Vector2i(canvas.get_revision(), canvas.relief.revision)
	if cut != null and cut == _cut and stamp == _stamp and _is_up():
		return
	var wanted := _changes(cut)
	if wanted.is_empty():
		hide()
		return
	if stamp != _stamp:
		hide()
		_stamp = stamp
	_cut = cut
	if wanted == _shown and _is_up():
		return
	_shown = wanted
	var quads := canvas.get_chunk_quads()
	var last := canvas.config.chunk_count - 1
	var touched: Dictionary = {}
	for point: Vector2i in wanted:
		# A chunk also knows the points one step beyond its edge.
		var first := Vector2i((Vector2(point - Vector2i.ONE) / quads).ceil()) - Vector2i.ONE
		var end := Vector2i((Vector2(point + Vector2i.ONE) / quads).floor())
		for z in range(maxi(first.y, 0), mini(end.y, last) + 1):
			for x in range(maxi(first.x, 0), mini(end.x, last) + 1):
				touched[Vector2i(x, z)] = true
	for key: Vector2i in _chunks.keys():
		if not touched.has(key):
			_give_back(key)
	for key: Vector2i in touched:
		_draw(key, quads)


func hide() -> void:
	for key: Vector2i in _chunks.keys():
		_give_back(key)
	_shown = {}
	_cut = null


func _changes(cut: Grade.Cut) -> Dictionary:
	var out: Dictionary = {}
	if cut == null:
		return out
	var place := cut.place as Grade.Place
	if place.stride * _canvas.config.mesh_grid != _canvas.get_resolution() - 1:
		return out # The drawn mesh doesn't lie on the heightmap's points.
	for z in range(0, place.rect.size.y, place.stride):
		for x in range(0, place.rect.size.x, place.stride):
			var index := z * place.rect.size.x + x
			if cut.heights[index] != place.live[index]:
				out[(place.rect.position + Vector2i(x, z)) / place.stride] = cut.heights[index]
	return out


func _is_up() -> bool:
	return _chunks.keys().all(func(key: Vector2i) -> bool:
		var chunk := _canvas.get_chunk_node(key.x, key.y)
		return chunk != null and chunk.mesh == _chunks[key]["mesh"])


func _draw(key: Vector2i, quads: int) -> void:
	var chunk := _canvas.get_chunk_node(key.x, key.y)
	if chunk == null:
		return
	if not _chunks.has(key):
		var job := TerrainMeshBuilder.collect(_canvas, key.x, key.y)
		_chunks[key] = {"job": job, "lattice": job["lattice"], "own": chunk.mesh, "mesh": null}
	var held: Dictionary = _chunks[key]
	if held["mesh"] != null and chunk.mesh != held["mesh"]:
		held["own"] = chunk.mesh # The district drew it again meanwhile.
	var lattice: PackedFloat32Array = (held["lattice"] as PackedFloat32Array).duplicate()
	var side := quads + 3
	var changed := false
	for point: Vector2i in _shown:
		var here := point - key * quads + Vector2i.ONE
		if here.x >= 0 and here.y >= 0 and here.x < side and here.y < side:
			lattice[here.y * side + here.x] = _shown[point]
			changed = true
	if not changed:
		_give_back(key)
		return
	held["job"]["lattice"] = lattice
	held["mesh"] = TerrainMeshBuilder.to_mesh(TerrainMeshBuilder.compose(held["job"]))
	chunk.mesh = held["mesh"]


func _give_back(key: Vector2i) -> void:
	var held: Dictionary = _chunks[key]
	_chunks.erase(key)
	if not is_instance_valid(_canvas):
		return
	var chunk := _canvas.get_chunk_node(key.x, key.y)
	if chunk == null or held["mesh"] == null or chunk.mesh != held["mesh"]:
		return
	if _canvas.get_revision() == _stamp.x and _canvas.relief.revision == _stamp.y:
		chunk.mesh = held["own"]
	else:
		# The ground changed: the district draws the chunk itself, in this frame or the next.
		_canvas.mark_rect_dirty(Rect2(_canvas.get_chunk_origin(key.x, key.y), Vector2.ONE * _canvas.get_chunk_size()).grow(-0.1))
