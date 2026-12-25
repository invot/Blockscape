extends RefCounted
## Build mode BM11.2: keeps the drawn pieces of an open draft, so a preview draws only what a
## drag changed. A piece is found by everything that shapes it, never by where it is in the
## plan: a changed building asks for other keys and nothing can go stale. Put back, the corners
## are the very ones that were drawn, in the same order.
##
## The mesher asks `sink.book.take(sink, key)`; when that is false it draws the piece and calls
## `done(sink, key)`. Without a book everything is drawn, which is what bakes and pictures do.

## Corners kept in each of the two halves; the older half goes when the newer one is full.
const MOST := 600_000

var hits := 0
var misses := 0
var _now: Dictionary = {}    ## key -> [vertices, normals, ground] as in the collector
var _before: Dictionary = {}
var _corners := 0
var _held: Array = []        ## the collector's own while a piece is drawn
var _looks: Dictionary = {}  ## resolved look -> small number


## Pour a known piece into the collector, or start to draw it.
func take(sink: RefCounted, key: Array) -> bool:
	var known: Variant = _now.get(key)
	if known == null:
		known = _before.get(key)
		if known != null:
			_keep(key, known)
	if known != null:
		hits += 1
		_pour(sink, known)
		return true
	misses += 1
	_held = [sink._vertices, sink._normals, sink.ground]
	sink._vertices = {}
	sink._normals = {}
	sink.ground = [] as Array[PackedVector2Array]
	return false


func done(sink: RefCounted, key: Array) -> void:
	var piece := [sink._vertices, sink._normals, sink.ground]
	sink._vertices = _held[0]
	sink._normals = _held[1]
	sink.ground = _held[2]
	_held = []
	_keep(key, piece)
	_pour(sink, piece)


## Equal looks give the same number: a look is long to compare for every bay.
func number_of(look: Dictionary) -> int:
	if not _looks.has(look):
		_looks[look.duplicate(true)] = _looks.size() + 1
	return _looks[look]


func corners() -> int:
	return _corners


func _keep(key: Array, piece: Array) -> void:
	if _corners > MOST:
		_before = _now
		_now = {}
		_corners = 0
	_now[key] = piece
	for material: StringName in piece[0]:
		_corners += (piece[0][material] as PackedVector3Array).size()


func _pour(sink: RefCounted, piece: Array) -> void:
	for material: StringName in piece[0]:
		sink._add(piece[0][material], piece[1][material], material)
	(sink.ground as Array).append_array(piece[2])
