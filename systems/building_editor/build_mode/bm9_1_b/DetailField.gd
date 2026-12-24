extends Node3D
## Build mode BM9.1: the small details of every building in the district (CR-104), in one batch
## for each item and square of the map. sync() compares what stands with what is drawn and only
## touches the squares where something changed; with nothing changed nothing runs.
## A design is worked out once and shared by its copies, except where a lot line, a path or a
## garden plant keeps something out: there it is worked out for that place. Many new ones at a
## time, as after loading, are worked out over the next frames, nearest first.
##
## Service `building_details`: get_details() tells what stands at a building in the city.

const View := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailView.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailLayout.gd")
const Surroundings := Layout.Surroundings
const Decor := View.Decor
const KEY := &"building_details"
const SQUARE := 32.0
## Half the diagonal of a square: distances are measured from its middle.
const HALF := 23.0
const AT_ONCE := 2              ## that many designs are worked out in the same call
const BUDGET_USEC := 10000      ## for each frame while more are waiting
const FEW := 8                  ## that many buildings look round in the call that brought the news
const KEEP_DESIGNS := 512
const REACH := 24.0             ## how far from its building something may stand

var _held := {}                 ## building id -> {blueprint, transform, design, key, around, area, square, at}
var _squares := {}              ## Vector2i -> {ids: {id: true}, node: Node3D or null}
var _designs := {}              ## design, or design and surroundings -> {pieces, parts: [[box, stands, lawn]] of what is generated, own}
var _dirty := {}                ## squares to draw again
var _waiting: Array[StringName] = []  ## buildings whose design isn't worked out yet, the next one last
var _instances := {}            ## what stood at the last sync()
var _look := {}                 ## buildings whose surroundings may have changed
var _streets := 0               ## the streets the surroundings were last compared with
var _paths: WeakRef = null      ## whose changes are followed
var _gardens: WeakRef = null
var _in_the_way: Array[String] = [] ## details of the player's that a change just put on a path
var _where := Vector3.ZERO      ## the last of them
var _said := -1                 ## the frame that was in
## For tests and measurements.
var solved := 0
var drawn_squares := 0


func _init() -> void:
	name = "BuildingDetails"
	top_level = true
	set_process(false)
	EventBus.terrain_edited.connect(_on_terrain_edited)
	EventBus.road_network_changed.connect(_on_streets_changed)
	EventBus.parcel_changed.connect(_on_lot_changed)
	EventBus.command_committed.connect(_tell)
	EventBus.command_redone.connect(_tell)


func _enter_tree() -> void:
	ServiceLocator.register(KEY, self)


func _exit_tree() -> void:
	ServiceLocator.unregister(KEY, self)


## The details at a standing building in plan metres, as BlockPlan.details() gives them, with
## what the lot line, paths and garden change about them. For everybody who needs to know what
## stands where in the city.
func get_details(id: StringName) -> Array[Dictionary]:
	var instance: BuildingInstance = _instances.get(id)
	if instance == null or not _has_details(instance):
		return []
	var plan := BlockPlan.from_blueprint(instance.blueprint)
	if plan == null:
		return []
	plan.look_round(_around(instance)["around"])
	return plan.details()


# --- what lies round them -----------------------------------------------------


## {around, area: the part of the world that was looked at}.
func _around(instance: BuildingInstance) -> Dictionary:
	var area := instance.get_aabb().grow(Surroundings.FAR if _own_rows(instance.blueprint) else Surroundings.REACH)
	return {"area": area, "around": Surroundings.of(World.place(instance.transform, instance.blueprint.footprint_centroid()), lot_of(instance.parcel_id), area)}


static func _own_rows(blueprint: BuildingBlueprint) -> bool:
	var rows: Variant = blueprint.blocks.get(DetailRules.KEY)
	return rows is Array and not (rows as Array).is_empty()


static func lot_of(id: StringName) -> PackedVector2Array:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var lot := parcels.get_parcel(id) if parcels != null and id != &"" else null
	return lot.get_polygon() if lot != null else PackedVector2Array()


## Paths and gardens say where they changed. Both may be replaced by a load.
func _follow() -> void:
	var paths := ServiceLocator.get_service(&"path_surfaces")
	if paths != null and paths.has_signal(&"surfaces_changed") and not paths.is_connected(&"surfaces_changed", _on_paths_changed):
		_leave(_paths, &"surfaces_changed", _on_paths_changed)
		paths.connect(&"surfaces_changed", _on_paths_changed)
		_paths = weakref(paths)
	var gardens := ServiceLocator.get_service(Surroundings.GARDENS)
	if gardens != null and gardens.has_signal(&"garden_changed") and not gardens.is_connected(&"garden_changed", _on_gardens_changed):
		_leave(_gardens, &"garden_changed", _on_gardens_changed)
		gardens.connect(&"garden_changed", _on_gardens_changed)
		_gardens = weakref(gardens)


static func _leave(source: WeakRef, news: StringName, hear: Callable) -> void:
	var old: Object = source.get_ref() if source != null else null
	if old != null and old.is_connected(news, hear):
		old.disconnect(news, hear)


func _on_paths_changed(area: Rect2) -> void:
	_on_gardens_changed([area] as Array[Rect2])


func _on_gardens_changed(areas: Array[Rect2]) -> void:
	_ask(func(held: Dictionary, _id: StringName) -> bool:
		return areas.any(func(area: Rect2) -> bool: return area.intersects(held["area"], true)))


func _on_lot_changed(parcel_id: StringName) -> void:
	_ask(func(_row: Dictionary, id: StringName) -> bool:
		var instance: BuildingInstance = _instances.get(id)
		return instance != null and instance.parcel_id == parcel_id)


## Every path is news about the network too. Only another street makes a building look round.
func _on_streets_changed() -> void:
	if _held.is_empty():
		return
	var now := _streets_now()
	if now == _streets:
		return
	_streets = now
	var network := RoadService.get_network()
	_ask(func(held: Dictionary, _id: StringName) -> bool: return _streets_at(held["area"], network) != held["streets"])


static func _streets_now() -> int:
	var facts := []
	var network := RoadService.get_network()
	for segment in network.get_segments() if network != null else ([] as Array[RoadSegment]):
		if segment.profile == null or not segment.profile.is_path():
			facts.append_array([segment.control_points, segment.get_total_width()])
	for node in network.get_nodes() if network != null else ([] as Array[RoadNode]):
		if node.turnaround_m > 0.0:
			facts.append_array([node.position, node.turnaround_m])
	return hash(facts)


static func _streets_at(area: Rect2, network: RoadNetwork) -> int:
	return hash(StreetZones.of(network).near(area).map(func(zone: Dictionary) -> int: return zone["print"])) if network != null else 0


func _ask(whether: Callable) -> void:
	for id: StringName in _held:
		if whether.call(_held[id], id):
			_look[id] = true
	if _look.is_empty():
		return
	var few := _look.size() <= FEW or not is_inside_tree()
	for id: StringName in _look.keys():
		# The player hears at once about what is his own.
		if few or _own_rows(_held[id]["blueprint"]):
			_look_again(id)
	_go_on()
	if not _look.is_empty():
		set_process(true)


## Compare the surroundings of one building with what was drawn for it.
func _look_again(id: StringName) -> void:
	_look.erase(id)
	if not _held.has(id) or not _instances.has(id):
		return
	var held: Dictionary = _held[id]
	var found := _around(_instances[id])
	held["area"] = found["area"]
	held["streets"] = _streets_at(held["area"], RoadService.get_network())
	if (found["around"] as Surroundings).stamp == (held["around"] as Surroundings).stamp:
		return
	_notice(held, found["around"])
	held["around"] = found["around"]
	var before: String = held["key"]
	if not _choose(held):
		if not id in _waiting:
			_waiting.append(id)
	if held["key"] != before:
		_dirty[held["square"]] = true


## The key of what is right for this place: the design as it is, or one of its own. False while
## that has to be worked out.
func _choose(held: Dictionary) -> bool:
	var around: Surroundings = held["around"]
	var design: String = held["design"]
	held["key"] = "%s:%d" % [design, around.stamp]
	if _designs.has(held["key"]):
		return true
	if _designs.has(design) and _designs[design]["parts"].all(func(part: Array) -> bool: return around.refusal(part[0], part[1], part[2]).is_empty()):
		held["key"] = design
		return true
	return false


## Remember what of the player's stands on a path now and did not before.
func _notice(held: Dictionary, now: Surroundings) -> void:
	if not _designs.has(held["design"]) and not _designs.has(held["key"]):
		return
	var record: Dictionary = _designs.get(held["key"], _designs.get(held["design"]))
	for part: Array in record["own"]:
		var rect := Surroundings.foot(part[0])
		if now.covered_by(rect) == Surroundings.PATH and (held["around"] as Surroundings).covered_by(rect) != Surroundings.PATH:
			if _said != Engine.get_process_frames():
				_in_the_way.clear()
				_said = Engine.get_process_frames()
			if not part[1] in _in_the_way:
				_in_the_way.append(part[1])
				_where = (held["at"] as Transform3D) * (part[0] as AABB).get_center()


## Only what the player just did is worth a word, not a load.
func _tell(_command: EditorCommand) -> void:
	if _in_the_way.is_empty() or _said != Engine.get_process_frames():
		return
	var one := _in_the_way.size() == 1
	EventBus.notice_posted.emit({"severity": 1, "focus": _where, "text": "%s now stand%s on the path. Move %s, or lay the path round." % [
		"Your %s" % _in_the_way[0] if one else "%d of your details" % _in_the_way.size(), "s" if one else "", "it" if one else "them"]})
	_in_the_way.clear()


# --- the ground ---------------------------------------------------------------


## What stands on the lawn goes up and down with it.
func _on_terrain_edited(rect: Rect2) -> void:
	for square: Vector2i in _squares:
		if _squares[square].get("lawn", false) and (not rect.has_area() or rect.grow(REACH).intersects(Rect2(Vector2(square) * SQUARE, Vector2.ONE * SQUARE))):
			_dirty[square] = true
	if not _dirty.is_empty():
		set_process(true)


## Show the details of these buildings and of no other. `hidden` has the ids drawn by an editor.
func sync(instances: Dictionary, hidden: Dictionary) -> void:
	_instances = instances
	_follow()
	for id: StringName in _held.keys():
		if not instances.has(id) or hidden.has(id) or not _has_details(instances[id]):
			_take(id)
	for id: StringName in instances:
		var instance: BuildingInstance = instances[id]
		if hidden.has(id) or not _has_details(instance):
			continue
		var held: Dictionary = _held.get(id, {})
		if not held.is_empty() and is_same(held["blueprint"], instance.blueprint) and held["transform"] == instance.transform:
			continue
		var design: String = held["design"] if not held.is_empty() and is_same(held["blueprint"], instance.blueprint) else _design_of(instance.blueprint)
		_take(id)
		var square := Vector2i((Vector2(instance.transform.origin.x, instance.transform.origin.z) / SQUARE).floor())
		var found := _around(instance)
		_held[id] = {"blueprint": instance.blueprint, "transform": instance.transform, "design": design, "square": square, "around": found["around"],
			"area": found["area"], "streets": _streets_at(found["area"], RoadService.get_network()), "at": World.place(instance.transform, instance.blueprint.footprint_centroid())}
		if not _squares.has(square):
			_squares[square] = {"ids": {}, "node": null}
		_squares[square]["ids"][id] = true
		_dirty[square] = true
		if not _choose(_held[id]) and not id in _waiting:
			_waiting.append(id)
	if _streets == 0 and not _held.is_empty():
		_streets = _streets_now()
	_go_on()


## Work out and draw what is due: at once, or over the next frames when it is much.
func _go_on() -> void:
	if _dirty.is_empty() and _waiting.is_empty():
		return
	var fresh := {}
	for id in _waiting:
		if _held.has(id):
			fresh[_held[id]["key"]] = true
	if fresh.size() <= AT_ONCE or not is_inside_tree():
		flush()
		return
	var camera := get_viewport().get_camera_3d()
	var from := camera.global_position if camera != null else Vector3.ZERO
	_waiting.sort_custom(func(a: StringName, b: StringName) -> bool: return _away(a, from) > _away(b, from))
	_draw_ready()
	set_process(true)


## Work out and draw everything that waits.
func flush() -> void:
	for id: StringName in _look.keys():
		_look_again(id)
	while not _waiting.is_empty():
		_solve_next()
	_draw_ready()
	set_process(false)
	_forget()


func _process(_delta: float) -> void:
	var until := Time.get_ticks_usec() + BUDGET_USEC
	for id: StringName in _look.keys():
		if Time.get_ticks_usec() >= until:
			return
		_look_again(id)
	while not _waiting.is_empty() and Time.get_ticks_usec() < until:
		_solve_next()
	_draw_ready()
	if _waiting.is_empty():
		set_process(false)
		_forget()


static func _has_details(instance: BuildingInstance) -> bool:
	if instance == null or instance.blueprint == null:
		return false
	return instance.blueprint.blocks.get(DetailRules.KEY_RULES) is Dictionary or _own_rows(instance.blueprint)


## Copies of one design hold dictionaries of their own after loading.
static func _design_of(blueprint: BuildingBlueprint) -> String:
	return "%d:%d" % [blueprint.blocks.hash(), hash(var_to_bytes(blueprint.blocks))]


func _away(id: StringName, from: Vector3) -> float:
	return (_held[id]["transform"] as Transform3D).origin.distance_squared_to(from) if _held.has(id) else INF


func _take(id: StringName) -> void:
	if not _held.has(id):
		return
	var square: Vector2i = _held[id]["square"]
	(_squares[square]["ids"] as Dictionary).erase(id)
	_dirty[square] = true
	_held.erase(id)
	_look.erase(id)
	_waiting.erase(id)


func _solve_next() -> void:
	var id: StringName = _waiting.pop_back()
	var held: Dictionary = _held.get(id, {})
	if held.is_empty() or _choose(held):
		return
	var plan := BlockPlan.from_blueprint(held["blueprint"])
	var record := {"pieces": [] as Array[Array], "parts": [], "own": []}
	if plan != null:
		plan.look_round(held["around"])
		record["pieces"] = View.pieces(plan)
		for entry in plan.details():
			for box: AABB in entry["boxes"]:
				if entry["id"] is String:
					record["parts"].append([box, Layout.Catalog.stands(Layout.Catalog.item(entry["item"])), entry["lawn"]])
				elif entry["lawn"]:
					record["own"].append([box, str(entry["label"]).to_lower()])
		if not plan.detail_site().kept_off:
			held["key"] = held["design"] # Nothing here made a difference.
	_designs[held["key"]] = record
	solved += 1


## Draw the squares that changed and have all they need.
func _draw_ready() -> void:
	for square: Vector2i in _dirty.keys():
		var ids: Dictionary = _squares[square]["ids"]
		if ids.keys().all(func(id: StringName) -> bool: return _designs.has(_held[id]["key"])):
			_dirty.erase(square)
			_draw(square)


func _draw(square: Vector2i) -> void:
	drawn_squares += 1
	var held: Dictionary = _squares[square]
	held["lawn"] = false
	if held["node"] != null:
		(held["node"] as Node3D).free()
		held["node"] = null
	var groups := {}
	var middle := Vector3((square.x + 0.5) * SQUARE, 0.0, (square.y + 0.5) * SQUARE)
	for id: StringName in held["ids"]:
		var at := Transform3D(Basis.IDENTITY, -middle) * (_held[id]["at"] as Transform3D)
		for piece: Array in _designs[_held[id]["key"]]["pieces"]:
			var key := [piece[0], piece[1]]
			var numbers: PackedFloat32Array = groups.get(key, PackedFloat32Array())
			var there := at * (piece[2] as Transform3D)
			if not is_nan(piece[5]):
				held["lawn"] = true
				# What is lifted off the lawn stays so.
				there.origin.y += TerrainService.get_height_at(there.origin.x + middle.x, there.origin.z + middle.z) - (_held[id]["at"] as Transform3D).origin.y - float(piece[5])
			View.write(numbers, there, piece[3], piece[4])
			groups[key] = numbers
	if groups.is_empty():
		if (held["ids"] as Dictionary).is_empty():
			_squares.erase(square)
		return
	var node := Node3D.new()
	node.position = middle
	add_child(node)
	held["node"] = node
	for key: Array in groups:
		var ends: Array = Decor.info(key[0])["ends"]
		var near := float(ends[0]) + HALF
		_show(node, View.batch(Decor.mesh(key[0], 0, key[1]), groups[key]), 0.0, near, true)
		if str(key[1]).is_empty(): # Writing can't be read from farther away.
			_show(node, View.batch(Decor.mesh(key[0], 1), groups[key]), near, float(ends[1]) + HALF, false)


func _show(node: Node3D, batch: MultiMesh, from: float, to: float, shadow: bool) -> void:
	var shown := MultiMeshInstance3D.new()
	shown.multimesh = batch
	shown.material_override = Decor.instanced_material()
	shown.visibility_range_begin = from
	shown.visibility_range_end = to
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(shown)


## Designs nobody has any more, once there are many.
func _forget() -> void:
	if _designs.size() <= KEEP_DESIGNS:
		return
	var used := {}
	for held: Dictionary in _held.values():
		used[held["design"]] = true
		used[held["key"]] = true
	for design: String in _designs.keys():
		if not used.has(design):
			_designs.erase(design)


## How many pieces are drawn of a building's square, and of all: for tests.
func count() -> int:
	var out := 0
	for held: Dictionary in _squares.values():
		if held["node"] != null:
			for shown: MultiMeshInstance3D in (held["node"] as Node3D).get_children():
				if shown.visibility_range_begin <= 0.0:
					out += shown.multimesh.instance_count
	return out
