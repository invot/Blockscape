extends Node
## Build mode BM4.3: tells the district's ground cover what every standing building lays
## outside its footprint (steps, porches, flower beds). The cover clears the footprints
## itself. Only reads the city; the result is derived and never saved.

const GroundPlan := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")
const LIFT_OWNER := &"builder"
## Working out one design takes about a millisecond; a loaded city has hundreds.
const BUDGET_USEC := 2000

var registry: BuildingRegistry = null

var _revision := -1
var _cover: Object = null
var _queue: Array[StringName] = []
var _sent: Dictionary = {}   ## id -> [blueprint, transform] the cover was told about
var _shapes: Dictionary = {} ## blueprint signature -> outlines in metres from its middle
var _lifted: Array[StringName] = []


static func cover_service() -> Object:
	var cover := ServiceLocator.get_service(&"ground_cover") as Object
	return cover if cover != null and is_instance_valid(cover) else null


static func owner_of(id: StringName) -> StringName:
	return StringName("building:%s" % id)


## A building under reshaping steps aside with everything it lays on the ground.
func lift(ids: Array[StringName]) -> void:
	_lifted = ids.duplicate()
	var cover := cover_service()
	if cover == null:
		return
	for id in _lifted:
		cover.call("clear_clearance", owner_of(id))
		_sent.erase(id)
	if cover.has_method("set_lifted"):
		cover.call("set_lifted", LIFT_OWNER, _lifted)


## Back to what stands there now.
func settle() -> void:
	if _lifted.is_empty():
		return
	_lifted.clear()
	_revision = -1
	var cover := cover_service()
	if cover != null and cover.has_method("clear_lifted"):
		cover.call("clear_lifted", LIFT_OWNER)
	update()


## The registry's counter can return to an earlier value (a redo does), so these ask for
## a look at the content as well.
func _ready() -> void:
	EventBus.building_placed.connect(_look_again.unbind(1))
	EventBus.building_removed.connect(_look_again.unbind(1))
	EventBus.command_committed.connect(_look_again.unbind(1))
	EventBus.command_undone.connect(_look_again.unbind(1))
	EventBus.command_redone.connect(_look_again.unbind(1))


func _look_again() -> void:
	_revision = -1


func _process(_delta: float) -> void:
	update()


func update(budget_usec: int = BUDGET_USEC) -> void:
	var cover := cover_service()
	if cover == null or registry == null:
		return
	if not is_same(cover, _cover):
		_cover = cover
		_sent.clear()
		_revision = -1
	if _revision != registry.get_revision():
		_revision = registry.get_revision()
		_find_changes(cover)
	var start := Time.get_ticks_usec()
	while not _queue.is_empty():
		_send(cover, _queue.pop_back())
		if Time.get_ticks_usec() - start > budget_usec:
			return


func _find_changes(cover: Object) -> void:
	_queue.clear()
	for id: StringName in _sent.keys():
		if not registry.has(id):
			cover.call("clear_clearance", owner_of(id))
			_sent.erase(id)
	for instance in registry.get_all():
		if instance.id in _lifted:
			continue
		var held: Array = _sent.get(instance.id, [])
		if held.is_empty() or not is_same(held[0], instance.blueprint) or held[1] != instance.transform:
			_queue.append(instance.id)


func _send(cover: Object, id: StringName) -> void:
	var instance := registry.get_instance(id)
	if instance == null or instance.blueprint == null:
		return
	var design := instance.blueprint.get_signature()
	if not _shapes.has(design):
		if _shapes.size() >= 256:
			_shapes.clear()
		_shapes[design] = GroundPlan.of_blueprint(instance.blueprint)
	_sent[id] = [instance.blueprint, instance.transform]
	var there := GroundPlan.placed(_shapes[design], instance.transform)
	if there.is_empty():
		cover.call("clear_clearance", owner_of(id))
	else:
		cover.call("set_clearance", owner_of(id), GroundPlan.clearance(there))
