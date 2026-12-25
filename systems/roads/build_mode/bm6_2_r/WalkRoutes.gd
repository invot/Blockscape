class_name WalkRoutes
extends RefCounted
## Asks WalkNet on a worker thread for the walks people are drawn on (BM6.2b). The main thread
## only notices what changed in the district, a little per tick, and hands out finished walks.
## Without a &"mobility" service or without streets and paths it is closed.

## Time per tick for looking at changed houses and lots; more while there is no network yet.
const LOOK_USEC := 200
const FIRST_LOOK_USEC := 800
## Longest list one job works through, so that answers keep coming.
const JOB_SIZE := 160
## A district that changes all the time gets a new network at most this often.
const REST_TICKS := 10
const FLOOR_CELL_M := 4.0
## A walker is looked at every ten ticks; meanwhile he comes this much nearer.
const FLOOR_REACH_M := 1.0

## Rises with every new network: walks asked for before may lead over what is gone.
var revision := 0

var _net: WalkNet
var _task := -1
var _job := {}
var _asks: Array[Array] = []
var _answers: Array[Array] = []
var _graph: SidewalkGraph
var _stamps: Array[int] = [-1, -1, -1, -1] ## streets, houses, fences, lots
var _dirty := false
var _rest := 0
var _look: Array = [] ## houses and lots still to look at
var _at := 0
var _houses := {} ## id -> facts
var _floors := {} ## Vector2i -> {house id: floors of its porches there}, see floor_at()
var _floors_revision := 0
var _lots := {}
var _fences: Array[Dictionary] = []


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


## Whether there is anything to walk on.
func is_open() -> bool:
	return _graph != null and _graph.has_graph()


## Forget what is asked and not answered.
func forget() -> void:
	_asks.clear()
	_answers.clear()
	if not _job.is_empty():
		_job["void"] = true


## `slot` and `ticket` come back with the answer. See WalkNet.route() for the rest.
func ask(slot: int, ticket: int, from: Vector2, to: Vector2, side: float, rest: bool) -> void:
	_asks.append([slot, ticket, from, to, side, rest])


## Up to `most` finished walks: [slot, ticket, walk, WalkNet.OPEN and so on]. An empty walk
## means there is no way.
func take(most: int) -> Array[Array]:
	if _answers.size() <= most:
		var all := _answers
		_answers = []
		return all
	var some := _answers.slice(0, most)
	_answers = _answers.slice(most)
	return some


## Once per crowd tick.
func tick() -> void:
	_collect(false)
	_notice()
	_rest = maxi(_rest - 1, 0)
	if not is_open():
		_close()
		return
	if _dirty:
		_examine(LOOK_USEC if _net != null else FIRST_LOOK_USEC)
	_start()


## Everything at once: tests and probes.
func finish() -> void:
	for i in 1000:
		_collect(true)
		_notice()
		_rest = 0
		if not is_open():
			_close()
			return
		_examine(1 << 40)
		_start()
		if _task < 0:
			return


## The last street is gone: whoever still waits for a walk goes straight.
func _close() -> void:
	for row in _asks:
		_answers.append([row[0], row[1], PackedVector2Array(), WalkNet.NO_WAY])
	_asks.clear()
	if _net != null and _task < 0:
		_net = null
		_stamps = [-1, -1, -1, -1]
		revision += 1


func is_busy() -> bool:
	return _task >= 0 or _dirty or not _asks.is_empty()


func _collect(wait: bool) -> void:
	if _task < 0 or not (wait or WorkerThreadPool.is_task_completed(_task)):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _job.has("lines"):
		_net = _job["net"]
		revision += 1
	if not _job.has("void"):
		_answers.append_array(_job["answers"])
	_job = {}


## Look at the counters of everything a walk depends on.
func _notice() -> void:
	var mobility := ServiceLocator.get_service(&"mobility") as MobilityService
	_graph = mobility.get_sidewalk_graph() if mobility != null else null
	if _graph == null:
		return
	var homes := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var fences := ServiceLocator.get_service(&"fences") as FenceField
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	var now: Array[int] = [_graph.get_revision(), homes.get_revision() if homes != null else 0,
		fences.get_revision() if fences != null else 0, lots.get_revision() if lots != null else 0]
	if now == _stamps:
		return
	if now[2] != _stamps[2]:
		_fences = fences.get_fences() if fences != null else ([] as Array[Dictionary])
	if now[1] != _stamps[1] or now[3] != _stamps[3]:
		_look = []
		if homes != null:
			_look.append_array(homes.get_all())
		if lots != null:
			_look.append_array(lots.get_parcels())
		_at = 0
	_stamps = now
	_dirty = true


## Bring the facts about houses and lots up to date, for `limit` microseconds.
func _examine(limit: int) -> void:
	var until := Time.get_ticks_usec() + limit
	while _at < _look.size() and Time.get_ticks_usec() < until:
		var thing: Resource = _look[_at]
		_at += 1
		if thing is BuildingInstance:
			var home := thing as BuildingInstance
			var known: Dictionary = _houses.get(home.id, {})
			if known.is_empty() or not is_same(known["blueprint"], home.blueprint) or known["transform"] != home.transform:
				var porches := PathDoors.porches(home)
				_houses[home.id] = {"blueprint": home.blueprint, "transform": home.transform,
					"outline": home.get_footprint_world(), "doors": PathDoors.of(home), "porches": porches}
				_lay_floors(home.id, known.get("porches", []), porches)
		else:
			var lot := thing as ZoneParcel
			var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
			var stamp := lots.get_parcel_revision(lot.id) if lots != null else 0
			var known: Dictionary = _lots.get(lot.id, {})
			if known.is_empty() or known["stamp"] != stamp or not is_same(known["lot"], lot):
				_lots[lot.id] = {"stamp": stamp, "lot": lot, "id": lot.id, "outline": lot.get_polygon().duplicate(),
					"front": lot.frontage_dir.normalized() if lot.is_community_lot() else Vector2.ZERO,
					"fenced": lot.zone == ZoneParcel.Zone.RESIDENTIAL and lot.get_area() >= WalkNet.LOT_FENCE_AREA_M2}


func _start() -> void:
	if _task >= 0:
		return
	var job := {"answers": [] as Array[Array], "net": _net}
	if _dirty and _at >= _look.size() and _rest == 0:
		_dirty = false
		_rest = REST_TICKS
		job["net"] = WalkNet.new()
		job["lines"] = _graph.get_walk_lines()
		job["nodes"] = _graph.get_walk_nodes()
		job["fences"] = _fences
		for part: Array in [["houses", _houses], ["lots", _lots]]:
			var here := []
			for thing: Resource in _look:
				if (thing is BuildingInstance) == (part[0] == "houses"):
					here.append(part[1][thing.get("id")])
			job[part[0]] = here
		if _houses.size() + _lots.size() > _look.size():
			_drop_gone()
	elif _net == null or _asks.is_empty():
		return
	job["asks"] = _asks.slice(0, JOB_SIZE)
	_asks = _asks.slice(JOB_SIZE)
	_job = job
	_task = WorkerThreadPool.add_task(_work.bind(job), false, "walks")


# --- the floors of porches ------------------------------------------------------------


## Rises when a floor somebody may stand on came, went or moved.
func get_floors_revision() -> int:
	return _floors_revision


## Whether a porch is within the next steps. Cheap.
func is_near_floor(point: Vector2) -> bool:
	return not _floors.is_empty() and _floors.has(Vector2i((point / FLOOR_CELL_M).floor()))


## The height of the porch, deck or step at a point, or NAN beside them all.
func floor_at(point: Vector2) -> float:
	var out := NAN
	var here: Dictionary = _floors.get(Vector2i((point / FLOOR_CELL_M).floor()), {})
	for pieces: Array in here.values():
		for piece: Dictionary in pieces:
			if not Geometry2D.is_point_in_polygon(point, piece["outline"]):
				continue
			var y: float = piece["y"]
			if piece.has("y_end"):
				var along: Vector2 = piece["to"] - piece["from"]
				y = lerpf(y, piece["y_end"], clampf((point - piece["from"]).dot(along) / along.length_squared(), 0.0, 1.0))
			if not out >= y:
				out = y
	return out


## Only what stands on the ground floor's level: under an upper deck one walks on the ground.
func _lay_floors(id: StringName, old: Array, new: Array) -> void:
	if old.is_empty() and new.is_empty():
		return
	_floors_revision += 1
	for rows: Array in [old, new]:
		for row: Dictionary in rows:
			if int(row["level"]) != 0:
				continue
			for piece: Dictionary in row["floors"]:
				var box := StreetZones.bounds(piece["outline"]).grow(FLOOR_REACH_M)
				var first := Vector2i((box.position / FLOOR_CELL_M).floor())
				var last := Vector2i((box.end / FLOOR_CELL_M).floor())
				for x in range(first.x, last.x + 1):
					for y in range(first.y, last.y + 1):
						var cell := Vector2i(x, y)
						if is_same(rows, old):
							if _floors.has(cell):
								(_floors[cell] as Dictionary).erase(id)
								if (_floors[cell] as Dictionary).is_empty():
									_floors.erase(cell)
						else:
							((_floors.get_or_add(cell, {}) as Dictionary).get_or_add(id, []) as Array).append(piece)


func _drop_gone() -> void:
	var here := {}
	for thing: Resource in _look:
		here[thing.get("id")] = true
	for facts: Dictionary in [_houses, _lots]:
		for id: StringName in facts.keys():
			if not here.has(id):
				_lay_floors(id, facts[id].get("porches", []), [])
				facts.erase(id)


## On a worker: nobody else holds the network or the rows meanwhile.
static func _work(job: Dictionary) -> void:
	var net: WalkNet = job["net"]
	if job.has("lines"):
		net.build(job["lines"], job["nodes"], job["houses"], job["fences"], job["lots"])
	var answers: Array[Array] = job["answers"]
	for row: Array in job["asks"]:
		var trip := net.trip(row[2], row[3], row[4], row[5])
		answers.append([row[0], row[1], trip["walk"], trip["state"]])
