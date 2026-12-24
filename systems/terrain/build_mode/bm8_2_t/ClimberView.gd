class_name ClimberView
extends Node3D
## BM8.2: draws climbing plants, on whatever they grow. Service `climber_view`.
## Interface: agent-runs/build-mode/wave-8/BM8.2.interface.md.
##
## Growing happens on worker threads; until it is done the last picture stays. A plant whose
## row and support did not change is only moved along. Standing plants cost no script time.

## Something about the plants on fences changed: ask lost_plants() again.
signal lost_changed

const KEY := &"climber_view"
const HOLDER := "Climbers"
const MAX_JOBS := 3
const APPLY_BUDGET_US := 2000
## Skeletons and finished plants kept for the next time: sliders go back and forth, and the
## applied building is the one of the preview.
const KEEP := 96
const Library := preload("res://assets/build-mode/climbers/climber_library.gd")

## Plants grown since the start, for tests and the report.
var grown := 0

var _wanted: Array[Plant] = []
var _running: Array[Job] = []
var _bones := {}
var _packs := {}
var _kinds := {}
var _store: ClimberStore = null
var _spare := false


## One plant under the building or fence that carries it.
class Plant:
	extends Node3D
	var id: Variant
	var plant := {}
	var sheet := {}
	var bones := {}
	var look := [] ## species, colour, season
	var frame_stamp := 0 ## what the stems follow from
	var stamp := 0 ## what is wanted
	var shown := 0 ## what is drawn
	var waiting := false


class Job:
	extends RefCounted
	var task := -1
	var plant := {}
	var sheet := {}
	var kind := {}
	var bones := {}
	var batches := {}
	var frame_stamp := 0
	var stamp := 0
	var targets: Array[Plant] = []

	func work() -> void:
		if bones.is_empty():
			bones = ClimberGrowth.skeleton(plant, sheet, kind)
		batches = ClimberMesher.pack(ClimberGrowth.dress(bones, plant), sheet, kind)


func _init() -> void:
	name = "ClimberView"
	set_process(false)


## The service; without a district (the builder of the title screen) one of its own.
static func ensure() -> ClimberView:
	var found := ServiceLocator.get_service(KEY) as ClimberView
	if found == null:
		found = ClimberView.new()
		found._spare = true
		ServiceLocator.add_child(found)
	return found


func _enter_tree() -> void:
	var other := ServiceLocator.get_service(KEY) as ClimberView
	if other != null and other != self and other._spare:
		ServiceLocator.unregister(KEY, other)
		other.queue_free()
	ServiceLocator.register(KEY, self)


func _exit_tree() -> void:
	for job in _running:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_running.clear()
	_wanted.clear()
	ServiceLocator.unregister(KEY, self)


# --- drawing -----------------------------------------------------------------------


## Draw the plants of `rows` under `parent`, in the space of `surfaces`. Replaces what this
## call drew there before; no rows clears it. options: {"now": true} grows them at once.
func dress(parent: Node3D, rows: Array, surfaces: Array, options := {}) -> void:
	var seen := {}
	for row: Variant in rows:
		if not ClimberRules.is_usable(row) or not Library.has(StringName(str(row["species"]))) or int(row.get("gen", 1)) > ClimberRules.GEN:
			continue
		var spot := ClimberRules.locate(row, surfaces)
		if spot["status"] == ClimberRules.LOST:
			continue
		if _dress_one(parent, row, spot, surfaces, options):
			seen[str(row["id"])] = true
	var holder := parent.get_node_or_null(HOLDER)
	if holder == null:
		return
	for old: Node in holder.get_children():
		if old is Plant and not seen.has(str((old as Plant).id)):
			holder.remove_child(old)
			old.queue_free()
	if holder.get_child_count() == 0:
		parent.remove_child(holder)
		holder.queue_free()


func _dress_one(parent: Node3D, row: Dictionary, spot: Dictionary, surfaces: Array, options: Dictionary) -> bool:
	var plant := ClimberRules.plant_of(row, spot)
	var sheet := ClimberSurface.lay_out(spot["surface"], surfaces)
	if (sheet["panels"] as Array).is_empty():
		return false
	var holder := parent.get_node_or_null(HOLDER) as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = HOLDER
		parent.add_child(holder)
	var node: Plant = null
	for old: Node in holder.get_children():
		if old is Plant and str((old as Plant).id) == str(row["id"]):
			node = old
			break
	if node == null:
		node = Plant.new()
		node.id = row["id"]
		node.name = "Plant_%s" % str(row["id"]).validate_node_name()
		holder.add_child(node)
	node.transform = ClimberMesher.home_of(sheet)
	node.sheet = sheet
	node.plant = plant
	node.frame_stamp = _stem_stamp(plant, sheet)
	node.look = [StringName(str(row["species"])), StringName(str(plant.get("bloom", ""))), StringName(str(row.get("season", "summer")))]
	node.stamp = hash([node.frame_stamp, plant.get("maturity", 1.0), plant.get("density", 0.6), node.look])
	if node.stamp == node.shown:
		return true
	if _packs.has(node.stamp):
		_show(node, _packs[node.stamp])
	elif options.get("now", false):
		var job := _job_of(node)
		job.work()
		_finish(job)
	elif not node.waiting:
		node.waiting = true
		_wanted.append(node)
		set_process(true)
	return true


## Everything the stems follow from. Where the host stands is not part of it, only how its
## panels lie to each other.
static func _stem_stamp(plant: Dictionary, sheet: Dictionary) -> int:
	var home := ClimberMesher.home_of(sheet).affine_inverse()
	var facts := [plant["species"], plant["seed"], (plant["root_m"] as Vector2).snappedf(0.001), plant["pruned"], sheet["cling"]]
	for key: String in ["coverage", "height_m", "spread_m", "direction"]:
		facts.append(plant.get(key, 0.0))
	for panel: Dictionary in sheet["panels"]:
		var frame: Transform3D = home * (panel["frame"] as Transform3D)
		facts.append_array([Vector3i((frame.origin * 500.0).round()), Vector3i((frame.basis.x * 200.0).round()), Vector3i((frame.basis.y * 200.0).round()),
			_rounded(panel["outline"]), roundi(float(panel["thickness"]) * 1000.0)])
	facts.append_array([_rounded(sheet["holes"]), _rounded(sheet["battens"]), _rounded(sheet["foot"])])
	return hash(facts)


## Whole millimetres: a host that moved gives the last bits of a float another value.
static func _rounded(shape: Variant) -> Variant:
	if shape is Array:
		return (shape as Array).map(_rounded)
	if shape is Rect2:
		return [Vector2i(((shape as Rect2).position * 1000.0).round()), Vector2i(((shape as Rect2).size * 1000.0).round())]
	var out := PackedInt32Array()
	for point: Vector2 in shape:
		out.append(roundi(point.x * 1000.0))
		out.append(roundi(point.y * 1000.0))
	return out


func _job_of(node: Plant) -> Job:
	var job := Job.new()
	job.plant = node.plant
	job.sheet = node.sheet
	job.kind = _kind(String(node.look[0]))
	job.bones = _bones.get(node.frame_stamp, {})
	job.frame_stamp = node.frame_stamp
	job.stamp = node.stamp
	job.targets = [node]
	return job


## Read here once: the library builds its meshes on first use, which no worker may do.
func _kind(species: String) -> Dictionary:
	if not _kinds.has(species):
		_kinds[species] = ClimberGrowth.habit(species)
	return _kinds[species]


func _process(_delta: float) -> void:
	var start := Time.get_ticks_usec()
	for i in range(_running.size() - 1, -1, -1):
		var job := _running[i]
		if not WorkerThreadPool.is_task_completed(job.task):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_running.remove_at(i)
		_finish(job)
		if Time.get_ticks_usec() - start > APPLY_BUDGET_US:
			break
	while _running.size() < MAX_JOBS and not _wanted.is_empty():
		var node: Variant = _wanted.pop_front()
		if not is_instance_valid(node) or (node as Plant).is_queued_for_deletion():
			continue
		var plant: Plant = node
		if _packs.has(plant.stamp):
			plant.waiting = false
			_show(plant, _packs[plant.stamp])
			if Time.get_ticks_usec() - start > APPLY_BUDGET_US:
				break
			continue
		var same := _running.filter(func(job: Job) -> bool: return job.stamp == plant.stamp)
		if not same.is_empty():
			(same[0] as Job).targets.append(plant)
			continue
		var job := _job_of(plant)
		job.task = WorkerThreadPool.add_task(job.work, false, "Climber")
		_running.append(job)
	if _running.is_empty() and _wanted.is_empty():
		set_process(false)


func _finish(job: Job) -> void:
	grown += 1
	_remember(_bones, job.frame_stamp, job.bones)
	_remember(_packs, job.stamp, {"batches": job.batches, "bones": job.bones})
	for node: Variant in job.targets:
		if not is_instance_valid(node):
			continue
		var plant: Plant = node
		plant.waiting = false
		if plant.stamp != job.stamp:
			# It changed meanwhile. While a slider moves this picture is nearer than the last.
			if plant.frame_stamp == job.frame_stamp:
				_show(plant, _packs[job.stamp], job.stamp)
			plant.waiting = true
			_wanted.append(plant)
			set_process(true)
			continue
		_show(plant, _packs[job.stamp])


func _show(node: Plant, pack: Dictionary, stamp := 0) -> void:
	ClimberMesher.show(node, pack["batches"], node.look[0], node.look[1], node.look[2])
	node.bones = pack["bones"]
	node.shown = node.stamp if stamp == 0 else stamp


static func _remember(shelf: Dictionary, stamp: int, value: Dictionary) -> void:
	shelf.erase(stamp)
	shelf[stamp] = value
	if shelf.size() > KEEP:
		shelf.erase(shelf.keys()[0])


## True while a plant is still growing somewhere.
func is_busy() -> bool:
	return not _running.is_empty() or not _wanted.is_empty()


# --- picking -----------------------------------------------------------------------


## The plant under `parent` nearest to a place on a surface, as ClimberRules.hit() gives it:
## {id, at: Vector2 from its root, for ClimberRules.pruned() and regrown()} or {}. With `id`
## only that plant, wherever on its supports the pointer is; that is what a prune drag needs.
func plant_at(parent: Node3D, key: String, uv: Vector2, reach := 0.35, id: Variant = null) -> Dictionary:
	var holder := parent.get_node_or_null(HOLDER) if parent != null else null
	var best := {}
	var nearest := reach
	for node: Node in holder.get_children() if holder != null else ([] as Array[Node]):
		var plant := node as Plant
		if plant == null or (id != null and str(id) != str(plant.id)):
			continue
		var place := ClimberSurface.place_of(plant.sheet, key, uv)
		if place == Vector2.INF:
			continue
		var root: Vector2 = plant.plant["root_m"]
		if id != null:
			return {"id": plant.id, "at": place - root}
		var time := 0.04 + 0.96 * float(plant.plant.get("maturity", 1.0))
		var spots: PackedVector2Array = plant.bones.get("spots", PackedVector2Array([root]))
		var birth: PackedFloat32Array = plant.bones.get("birth", PackedFloat32Array([0.0]))
		for i in spots.size():
			if birth[i] <= time and spots[i].distance_to(place) < nearest:
				nearest = spots[i].distance_to(place)
				best = {"id": plant.id, "at": place - root}
	return best


# --- the plants on fences ------------------------------------------------------------


## Draws what the store holds and follows it.
func follow(store: ClimberStore) -> void:
	_store = store
	store.plants_changed.connect(_plants_changed)
	_plants_changed(store.get_plants().map(func(row: Dictionary) -> StringName: return StringName(str(row["id"]))))


## The node that carries a plant of the store, for plant_at().
func bed_of(id: StringName) -> Node3D:
	return get_node_or_null(NodePath("Fence_%s" % String(id).validate_node_name())) as Node3D


## Another look for one plant without storing it. {} puts the stored one back.
func preview(id: StringName, row: Dictionary) -> void:
	_draw_stored(id, row)


## Plants on fences that have nowhere to grow, so nothing to click on:
## [{id, species, label, reason, at: Vector3 where they last stood}]. Empty while a load runs.
func lost_plants() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in _store.lost() if _store != null else ([] as Array[Dictionary]):
		var x: float = row["x_m"]
		var z: float = row["z_m"]
		out.append({"id": row["id"], "species": row["species"], "reason": row["reason"],
			"label": str(Library.info(StringName(str(row["species"]))).get("label", "Climbing plant")),
			"at": Vector3(x, TerrainService.get_height_at(x, z), z)})
	return out


## Remove lost plants for good, [] for all of them. One step, free, and undo brings them back.
## Plants that have found a fence again meanwhile stay.
func remove_lost(ids: Array = []) -> bool:
	var rows: Array[Dictionary] = []
	for lost in lost_plants():
		if ids.is_empty() or lost["id"] in ids:
			rows.append(_store.get_plant(lost["id"]))
	if rows.is_empty():
		return false
	var none: Array[Dictionary] = []
	return CommandStack.commit(ClimberCommand.create(_store, "Remove climber" if rows.size() == 1 else "Remove climbers", rows, none))


func _plants_changed(ids: Array) -> void:
	lost_changed.emit()
	for id: Variant in ids:
		_draw_stored(StringName(str(id)))


func _draw_stored(id: StringName, other := {}) -> void:
	var row: Dictionary = other if not other.is_empty() else _store.get_plant(id)
	var spot := _store.spot_of(id) if not row.is_empty() else {}
	var bed := bed_of(id)
	if spot.is_empty() or spot["status"] not in [ClimberRules.OK, ClimberRules.MOVED] or not Library.has(StringName(str(row["species"]))):
		if bed != null:
			remove_child(bed)
			bed.queue_free()
		return
	if bed == null:
		bed = Node3D.new()
		bed.name = "Fence_%s" % String(id).validate_node_name()
		add_child(bed)
	_dress_one(bed, row, spot, _store.surfaces_of(id), {})
