extends "res://tests/TestCase.gd"
## BM9.1: generated details, the ones a player made his own, and what must never happen to them.

const Details := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailEdits.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailLayout.gd")
const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const Service := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinkService.gd")
const ALL := {"scope": &"building", "part": 1, "surface": {}}

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _registry: BuildingRegistry
var _service: Service
var _old: Dictionary = {}


# --- a small city, as in test_bm6_1_b.gd ---------------------------------------


func _begin(ground: Callable = Callable()) -> void:
	_old = {"network": RoadService.get_network(), "district": GridManager.district_settings(), "canvas": TerrainService.get_canvas(),
		"cents": EconomyManager.get_balance_cents(), "services": {}}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels", &"communities", &"building_links", &"fence_links"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	TerrainService.register_canvas(_canvas)
	if ground.is_valid():
		var side := _canvas.get_resolution()
		var values := PackedFloat32Array()
		values.resize(side * side)
		for i in values.size():
			var at := _canvas.pixel_to_world(i % side, i / side)
			values[i] = ground.call(at.x, at.y)
		_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_ribbons = PathRibbons.new()
	_ribbons.setup(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	ServiceLocator.register(&"buildings", _registry)
	_service = Service.new(_registry)
	ServiceLocator.register(Service.KEY, _service)
	EconomyManager.credit(100000000, "test")
	CommandStack.clear()


func _end() -> void:
	CommandStack.clear()
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	ServiceLocator.unregister(Service.KEY, _service)
	_service = null
	ServiceLocator.unregister(&"buildings", _registry)
	_registry.shutdown()
	_registry.free()
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	_ribbons.close()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	GridManager.configure_district(_old["district"])
	var over: int = EconomyManager.get_balance_cents() - int(_old["cents"])
	if over > 0:
		EconomyManager.deduct(over, "test")
	elif over < 0:
		EconomyManager.credit(-over, "test")


## Build a new house through the city command. Returns its id, or &"" when it was refused.
func _build(blueprint: BuildingBlueprint, at: Vector2, kind: StringName = LiveLotQuote.KIND_NEW, id: StringName = &"") -> StringName:
	var asked := {"kind": kind, "blueprint": blueprint, "anchor": at, "rotation": 0.0, "snap": false,
		"registry": _registry, "terrain": TerrainService}
	if kind == LiveLotQuote.KIND_REVISION:
		asked.merge({"building_id": id, "anchor_transform": _registry.get_instance(id).transform}, true)
	elif kind == LiveLotQuote.KIND_RELOCATE:
		asked.merge({"building_id": id, "transform": Transform3D(Basis.IDENTITY, Vector3(at.x, 0, at.y))}, true)
	var quote := LiveLotQuote.compute(asked)
	var before := EconomyManager.get_balance_cents()
	var command := ApplyLotEditCommand.prepare(asked)
	if not CommandStack.commit(command):
		return &""
	check_eq(before - EconomyManager.get_balance_cents(), int(quote["charge_cents"]), "charged what was quoted")
	return command.get_building_id()


func _stands(id: StringName) -> BlockPlan:
	return BlockPlan.from_blueprint(_registry.get_instance(id).blueprint)


func _world_of(id: StringName) -> Transform3D:
	var home := _registry.get_instance(id)
	return World.place(home.transform, home.blueprint.footprint_centroid())


# --- plans --------------------------------------------------------------------


func _plan(family: StringName = &"suburban", size := Vector2(8, 6), floors: int = 2, use: StringName = &"residential", density: float = 1.0) -> BlockPlan:
	var plan := BlockPlan.new()
	var house := BlockMass.make(Rect2(Vector2.ZERO, size), 0, floors)
	house["id"] = 1
	plan.masses.append(house)
	plan.massed = true
	plan.seed_value = 7
	plan.use_tag = use
	plan.rebuild_cells()
	BlockSession.Choices.set_family(plan, family, ALL)
	if density > 0.0:
		plan.set_detail_rules(DetailRules.rules(density))
	return plan


func _session(plan: BlockPlan) -> BlockSession:
	var session := BlockSession.new()
	session.plan = plan
	session.selected = 1
	return session


func _of(plan: BlockPlan, item: String, state: String = "auto") -> Array[Dictionary]:
	return plan.details().filter(func(entry: Dictionary) -> bool: return entry["item"] == item and entry["state"] == state)


func _do(session: BlockSession, action: StringName, payload: Dictionary = {}) -> void:
	var said: Array[String] = []
	var hear := func(text: String, _kind: Variant = null) -> void: said.append(text)
	session.message_posted.connect(hear)
	check_true(session.request_action(action, payload), "%s %s: %s" % [action, payload, said])
	session.message_posted.disconnect(hear)


## Ids are unique, nothing stands in the way in, and nothing overlaps.
func _sound(plan: BlockPlan, when: String) -> void:
	var ids := {}
	for entry in plan.details():
		var key := "%s:%s" % [typeof(entry["id"]), entry["id"]]
		check_false(ids.has(key), "%s: %s is there once" % [when, key])
		ids[key] = true
	var rows := {}
	for mass in plan.masses:
		rows[int(mass["id"])] = true
	for row: Dictionary in plan.detail_rows:
		check_false(rows.has(int(row["id"])), "%s: number %d is its own" % [when, row["id"]])
		rows[int(row["id"])] = true
		check_true(int(row["id"]) < plan.next_mass_id(), "%s: the next number is free" % when)
	var site: Layout = plan.detail_site()
	for entry in plan.details():
		for box: AABB in entry["boxes"]:
			for i in site._boxes.size():
				if site._kinds[i] == &"way":
					check_false(AABB(box.position + box.size * 0.1, box.size * 0.8).intersects(site._boxes[i]), "%s: %s leaves the entrance clear" % [when, entry["item"]])


func _reload(session: BlockSession) -> BlockSession:
	var blueprint := session.blueprint()
	var path := "user://bm9_1_b_house.res"
	check_eq(ResourceSaver.save(blueprint, path), OK, "saved")
	var next := BlockSession.new()
	check_true(next.load_blueprint(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE), true), "opened again")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return next


# --- the acceptance of the prompt ---------------------------------------------


func test_personal_touches_survive() -> void:
	var session := _session(_plan(&"commercial", Vector2(12, 9), 2, &"commercial"))
	# A window box to lock: shops have none of their own, so the front gets a cottage's set.
	_do(session, &"set_detail_rules", {"key": "set", "value": "cottage"})
	var plan := session.plan
	var pots := _of(plan, "pot_round") + _of(plan, "planter_box")
	var lights := _of(plan, "light_lantern")
	var boxes := _of(plan, "window_box")
	check_true(pots.size() > 0 and lights.size() > 0 and boxes.size() > 0, "there is something to work with: %d %d %d" % [pots.size(), lights.size(), boxes.size()])
	if pots.is_empty() or lights.is_empty() or boxes.is_empty():
		return
	var light_slot := DetailRules.slot_key(lights[0]["slot"])
	session.request_action(&"select_detail", {"value": pots[0]["id"]})
	_do(session, &"detach_detail")
	var planter: int = session.selected_detail
	check_true(planter > 0, "it has a number now")
	check_true((session.plan.detail_site().find(planter)["box"] as AABB).is_equal_approx(pots[0]["box"]), "taking it out moved nothing")
	_do(session, &"add_detail", {"item": "chair_bistro"})
	var chair: int = session.selected_detail
	_do(session, &"duplicate_detail")
	var copy: int = session.selected_detail
	check_true(copy != chair and copy != planter, "the copy has a number of its own")
	_do(session, &"remove_detail", {"id": light_slot})
	_do(session, &"lock_detail", {"id": boxes[0]["id"]})
	var locked := _of(session.plan, "window_box", DetailRules.LOCKED)
	check_eq(locked.size(), 1, "one box is locked")
	if locked.is_empty():
		return
	var number: int = locked[0]["id"]
	var rows := session.plan.detail_rows.size()
	_sound(session.plan, "at first")
	var steps: Array[Callable] = [
		func() -> void: _do(session, &"shuffle"),
		func() -> void: _do(session, &"shuffle"),
		func() -> void: check_true(session.set_mass(1, {"w": 14.0}), "wider"),
		func() -> void: session = _reload(session),
		func() -> void: _do(session, &"choose", {"field": &"wall", "value": "bm_brick_red", "scope": &"building"}),
		func() -> void: _do(session, &"shuffle_details"),
	]
	for i in steps.size():
		steps[i].call()
		var now := session.plan
		var when := "step %d" % i
		check_eq(now.detail_rows.size(), rows, when + ": as many rows")
		for id: int in [planter, chair, copy, number]:
			var entry: Dictionary = now.detail_site().find(id)
			check_true(entry.get("status") in [AttachmentRules.OK, AttachmentRules.MOVED], "%s: %d is there (%s)" % [when, id, entry.get("reason")])
		check_eq(now.detail_site().find(number).get("item"), "window_box", when + ": the locked box")
		for entry in now.details():
			if not (entry["slot"] as Dictionary).is_empty() and DetailRules.slot_key(entry["slot"]) == light_slot:
				check_eq(entry["state"], DetailRules.OFF, when + ": the light stays gone")
		_sound(now, when)


func test_every_kind_of_building() -> void:
	for spec: Array in [[&"cottage", Vector2(6, 6), 1, &"residential"], [&"suburban", Vector2(10, 8), 2, &"residential"], [&"victorian", Vector2(9, 8), 2, &"residential"],
			[&"urban", Vector2(14, 10), 5, &"residential"], [&"commercial", Vector2(12, 9), 2, &"commercial"], [&"contemporary", Vector2(12, 9), 5, &"commercial"],
			[&"industrial", Vector2(16, 12), 1, &"industrial"], [&"civic", Vector2(14, 10), 2, &"civic"]]:
		for density: float in [0.5, 1.0]:
			var plan := _plan(spec[0], spec[1], spec[2], spec[3], density)
			var count := plan.details().size()
			check_true(count >= 4 and count <= DetailRules.MAX_AUTO, "%s has %d details" % [spec[0], count])
			_sound(plan, spec[0])
			check_eq(var_to_str(plan.duplicate_plan().details().map(func(entry: Dictionary) -> Array: return [entry["id"], entry["item"], entry["box"]])),
				var_to_str(plan.details().map(func(entry: Dictionary) -> Array: return [entry["id"], entry["item"], entry["box"]])), "the same every time")


func test_old_buildings_stay_as_they_were() -> void:
	var plan := _plan(&"suburban", Vector2(8, 6), 2, &"residential", 0.0)
	check_eq(plan.details().size(), 0, "nothing by itself")
	var data := plan.to_dict()
	for key: String in ["detail_rules", "details"]:
		check_false(data.has(key), "no " + key)
	var session := _session(plan)
	session.request_action(&"shuffle")
	check_eq(session.plan.details().size(), 0, "nor after a shuffle")
	_do(session, &"set_detail_rules", {"on": true})
	check_true(session.plan.details().size() > 0, "only when asked")
	session.undo()
	check_eq(session.plan.details().size(), 0, "undone")
	session.new_building()
	check_false(session.plan.detail_rules.is_empty(), "a new building starts with them")


# --- one detail ---------------------------------------------------------------


func test_choose_without_rolling() -> void:
	var session := _session(_plan())
	var light: Variant = _of(session.plan, "light_lantern")[0]["id"]
	session.request_action(&"select_detail", {"value": light})
	var info: Dictionary = session.get_snapshot()["detail"]
	check_true(info["items"].size() > 1, "other lights to choose from")
	var other: String = info["items"].filter(func(one: Dictionary) -> bool: return one["id"] != "light_lantern")[0]["id"]
	var before := session.plan.details().size()
	check_true(session.preview_action(&"set_detail", {"key": "item", "value": other}), "shown first")
	session.clear_preview()
	check_eq(session.plan.detail_rows.size(), 0, "a preview keeps nothing")
	_do(session, &"set_detail", {"key": "item", "value": other})
	check_eq(session.plan.detail_site().find(session.selected_detail)["item"], other, "chosen, and still selected")
	check_eq(session.plan.details().size(), before, "nothing else came or went")
	_do(session, &"restore_detail")
	check_eq(session.selected_detail, light, "automatic again")
	check_eq(session.plan.detail_rows.size(), 0, "no row left")


func test_select_move_turn_delete_undo() -> void:
	var session := _session(_plan(&"cottage", Vector2(10, 6), 1))
	_do(session, &"add_detail", {"item": "planter_box"})
	var id: int = session.selected_detail
	var box: AABB = session.plan.detail_site().find(id)["box"]
	var moved := false
	for along: float in [0.5, -0.5, 1.0, -1.0]:
		moved = moved or session.request_action(&"move_detail", {"along": along})
	check_true(moved, "it moves")
	check_false((session.plan.detail_site().find(id)["box"] as AABB).is_equal_approx(box), "to another place")
	_do(session, &"rotate_detail", {"by_deg": 90.0})
	_do(session, &"remove_mass")
	check_true(session.plan.detail_site().find(id).is_empty(), "Delete takes the item, not the house")
	check_eq(session.plan.masses.size(), 1, "the house stands")
	session.undo()
	check_eq(session.selected_detail, id, "undo brings it and its selection back")


func test_locked_refuses() -> void:
	var session := _session(_plan())
	session.request_action(&"select_detail", {"value": _of(session.plan, "window_box")[0]["id"]})
	_do(session, &"lock_detail")
	for action: StringName in [&"remove_detail", &"detach_detail", &"move_detail"]:
		check_false(session.request_action(action, {"along": 0.4}), "%s is refused" % action)
	_do(session, &"unlock_detail")
	check_eq(session.plan.detail_rows.size(), 0, "a lock on an automatic one leaves no trace")
	_do(session, &"detach_detail")
	check_eq(_of(session.plan, "window_box", DetailRules.DETACHED).size(), 1, "a window box can be taken out")


# --- for the HUD (BM9.3) ------------------------------------------------------


func test_matching_and_affected() -> void:
	var plan := _plan()
	var wing := BlockMass.make(Rect2(8, 0, 6, 6), 0, 1)
	wing["id"] = 2
	plan.masses.append(wing)
	plan.next_id = 3
	plan.rebuild_cells()
	BlockSession.Choices.set_family(plan, &"suburban", ALL)
	var session := _session(plan)
	_do(session, &"choose", {"field": &"wall", "value": "bm_brick_red", "scope": &"building"})
	_do(session, &"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"part", "part": 2})
	var white := str(session.plan.look_of(session.plan.masses[0])["wall"])
	var asked := {"field": &"wall", "value": "bm_lap_mist", "scope": &"matching", "like": white}
	var data := session.plan.to_dict()
	var will := session.affected(&"choose", asked)
	check_eq(session.plan.to_dict(), data, "asking changes nothing")
	var shown := session.plan.masses.filter(func(mass: Dictionary) -> bool: return str(session.plan.look_of(mass)["wall"]) == white).size()
	check_eq(will["count"], shown, "counted: %s" % will)
	_do(session, &"choose", asked)
	check_eq(session.plan.masses.filter(func(mass: Dictionary) -> bool: return str(session.plan.look_of(mass)["wall"]) == "bm_lap_mist").size(), shown, "all of them changed")
	check_false(session.request_action(&"choose", asked), "nothing left to change")
	var several := {"values": {&"wall": "bm_brick_red", &"trim": "bm_trim_stone"}, "scope": &"building"}
	check_eq(session.affected(&"choose", several)["count"], 2, "a palette touches both sections")
	var steps := session.plan.to_dict()
	_do(session, &"choose", several)
	session.undo()
	check_eq(session.plan.to_dict(), steps, "a palette is one step")


# --- where things stand -------------------------------------------------------


## BM9.2's items have their origin in the middle of their footprint: they stand clear of the
## walls, on a floor, and never over the edge of a deck or a roof.
func test_everything_stands_free() -> void:
	var seen := {}
	for spec: Array in [[&"suburban", Vector2(10, 8), 2, &"residential"], [&"commercial", Vector2(12, 9), 2, &"commercial"], [&"urban", Vector2(14, 10), 5, &"residential"],
			[&"industrial", Vector2(16, 12), 1, &"industrial"]]:
		var plan := _plan(spec[0], spec[1], spec[2], spec[3])
		var house := AABB(Vector3.ZERO, Vector3(spec[1].x, plan.level_base(spec[2]), spec[1].y))
		for item: Dictionary in Details.Catalog.items():
			if Details.Catalog.stands(item):
				var made: Array = []
				if Details.add(plan, item["id"], {}, {}, [], made):
					seen[item["id"]] = true
		for entry in plan.details():
			for box: AABB in entry["boxes"]:
				check_false(AABB(box.position + box.size * 0.05, box.size * 0.9).intersects(house), "%s: %s is not in the wall" % [spec[0], entry["item"]])
			if entry["box"].size != Vector3.ZERO and Details.Catalog.stands(Details.Catalog.item(entry["item"])):
				var box: AABB = entry["box"]
				for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
					var at := Vector2(box.position.x, box.position.z) + Vector2(box.size.x, box.size.z) * corner
					var level := 0
					for i in spec[2]:
						if box.position.y > plan.level_base(i) - 1.0:
							level = i
					var floor_here: float = house.end.y if box.position.y > house.end.y - 0.3 else plan.detail_site().floor_at(at, level)
					check_almost(floor_here, box.position.y, 0.35, "%s: %s has a floor under each corner" % [spec[0], entry["item"]])
	for id: String in ["chair_bistro", "chair_slat", "planter_box", "planter_trough", "bench", "table_round"]:
		check_true(seen.has(id), id + " could be placed")


func test_items_on_a_deck_stay_on_it() -> void:
	var session := _session(_plan(&"suburban", Vector2(10, 8), 2, &"residential", 0.0))
	_do(session, &"add_attachment", {"preset": &"porch_covered"})
	var shape := session.plan.platform(session.selected_attachment)
	var rect: Rect2 = shape["rects"][0]
	var stood := 0
	for x in 12:
		for z in 6:
			var at := rect.position + rect.size * Vector2(x + 0.5, z + 0.5) / Vector2(12, 6)
			for item: String in ["chair_bistro", "planter_box"]:
				var trial := session.plan.duplicate_plan()
				var made: Array = []
				if Details.put(trial, 0, item, {"point": Vector3(at.x, shape["y"], at.y)}, 0.0, [], made):
					var box: AABB = trial.detail_site().find(made[0])["box"]
					stood += 1
					check_almost(box.position.y, float(shape["y"]), 0.02, "on the boards")
					check_true(rect.grow(0.02).encloses(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)), "%s is not over the edge" % item)
					check_true(box.position.z >= 7.98 or box.end.z <= 0.02 or box.position.x >= 9.98 or box.end.x <= 0.02, "nor in the wall")
	check_true(stood > 10, "there is room on a porch: %d" % stood)


## Automatic, own and copied ones of one item next to each other: the HUD reads them all.
func test_snapshot_with_mixed_ids() -> void:
	var session := _session(_plan(&"commercial", Vector2(12, 9), 2, &"commercial"))
	_do(session, &"set_detail_rules", {"key": "set", "value": "cafe"})
	_do(session, &"add_detail", {"item": "chair_bistro"})
	_do(session, &"duplicate_detail")
	for entry in session.plan.details():
		session.request_action(&"select_detail", {"value": entry["id"]})
		var info: Dictionary = session.get_snapshot()["detail"]
		check_eq(info.get("id"), entry["id"], "%s can be read" % [entry["id"]])
		check_false(info.get("matching", []).any(func(id: Variant) -> bool: return is_same(id, entry["id"])), "the others alike, not itself")
	var chairs := session.plan.details().filter(func(entry: Dictionary) -> bool: return entry["item"] == "chair_bistro")
	check_true(chairs.any(func(entry: Dictionary) -> bool: return entry["id"] is String) and chairs.any(func(entry: Dictionary) -> bool: return entry["id"] is int), "both kinds are there")


# --- in the view --------------------------------------------------------------


func _view(session: BlockSession) -> BlockBuilder:
	var builder := BlockBuilder.new()
	get_tree_root().add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(session)
	return builder


func _screen(builder: BlockBuilder, point: Vector3) -> Vector2:
	return builder.camera.unproject_position(point) / builder._stretch()


static func _button(builder: BlockBuilder, at: Vector2, down: bool, shift := false, ctrl := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	builder._on_button(event)


static func _move(builder: BlockBuilder, at: Vector2, held := true, shift := false, ctrl := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.relative = at - builder._mouse
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	builder._on_motion(event)


func _drag(builder: BlockBuilder, from: Vector3, by: Vector3, shift := false, ctrl := false) -> void:
	_button(builder, _screen(builder, from), true, shift, ctrl)
	_move(builder, _screen(builder, from + by * 0.5), true, shift, ctrl)
	_move(builder, _screen(builder, from + by), true, shift, ctrl)
	_button(builder, _screen(builder, from + by), false, shift, ctrl)


func _middle(builder: BlockBuilder, id: Variant) -> Vector3:
	return (builder.session.plan.detail_site().find(id)["box"] as AABB).get_center()


func _drawn(node: Node3D) -> int:
	var holder := node.get_node_or_null("Details")
	var out := 0
	if holder != null:
		for shown: MultiMeshInstance3D in holder.get_children():
			out += shown.multimesh.instance_count
	return out


func _parts(plan: BlockPlan) -> int:
	var out := 0
	for entry in plan.details():
		out += entry["parts"].size()
	return out


func test_pointing_at_details() -> void:
	var session := _session(_plan(&"cottage", Vector2(10, 6), 1, &"residential", 0.0))
	var builder := _view(session)
	builder._rebuild()
	check_eq(_drawn(builder._model), 0, "a house without details draws none")
	_do(session, &"add_detail", {"item": "planter_box", "host": AttachmentRules.ground_host(Vector2(8, -2))})
	var id: int = session.selected_detail
	session.select_mass(0)
	builder.yaw = PI
	for i in 4:
		builder.yaw = i * PI * 0.5
		builder._aim()
		if (builder.camera.global_position - Vector3(5, 0, 3)).z < -5.0:
			break
	builder._rebuild()
	check_eq(_drawn(builder._model), 1, "one planter is drawn")
	var at := _screen(builder, _middle(builder, id))
	_button(builder, at, true)
	_button(builder, at, false)
	check_eq(session.selected_detail, id, "a click picks it")
	check_eq(session.selected, 0, "and not the house")
	var before := _middle(builder, id)
	var steps := session.plan.to_dict()
	_drag(builder, before, Vector3(1.5, 0, 0))
	builder._rebuild()
	check_almost(_middle(builder, id).x, before.x + 1.5, 0.3, "a drag moves it")
	check_almost(_middle(builder, id).z, before.z, 0.3, "only that way")
	check_eq(session.selected_detail, id, "it stays selected")
	session.undo()
	check_eq(session.plan.to_dict(), steps, "one step back")
	builder._rebuild()
	# Escape in the middle of a drag.
	_button(builder, _screen(builder, before), true)
	_move(builder, _screen(builder, before + Vector3(1, 0, 0)))
	check_true(builder.is_editing(), "held")
	builder.cancel_gesture(&"escape")
	check_eq(session.plan.to_dict(), steps, "a cancelled drag changes nothing")
	# A second click takes what is behind: here the ground.
	session.select_detail(id)
	_button(builder, at, true)
	_button(builder, at, false)
	check_true(not is_same(session.selected_detail, id), "a second click looks past it")
	# The tool places one where the pointer is and stays armed.
	_do(session, &"set_detail_tool", {"item": "pot_round"})
	var spot := Vector3(2, 0, -2)
	_move(builder, _screen(builder, spot), false)
	check_eq(_drawn(builder._model), 2, "shown before the click")
	check_eq(session.plan.detail_rows.size(), 1, "and not there yet")
	_button(builder, _screen(builder, spot), true)
	_button(builder, _screen(builder, spot), false)
	check_eq(session.plan.detail_rows.size(), 2, "placed")
	check_almost(_middle(builder, session.selected_detail).x, 2.0, 0.15, "where the pointer was")
	check_eq(session.tool, &"detail", "ready for the next")
	builder.free()


# --- in the district ----------------------------------------------------------


func _field() -> Node:
	return _registry._details


func test_district_draws_what_stands() -> void:
	_begin()
	var shown := Node3D.new()
	_registry._display = shown
	_registry._mount_bake()
	_registry._sync_bake()
	var plan := _plan(&"suburban", Vector2(8, 6), 2)
	var each := _parts(plan)
	var blueprint := plan.compile(&"decorated")
	var first := _build(blueprint, Vector2(10, 10))
	var second := _build(blueprint.duplicate(true), Vector2(200, 10))
	check_true(first != &"" and second != &"", "both are built")
	check_eq(_field().count(), each * 2, "all of both are drawn")
	check_eq(_field().solved, 1, "the same design is worked out once")
	var drawn: int = _field().drawn_squares
	_registry._sync_bake()
	check_eq(_field().drawn_squares, drawn, "nothing changed, nothing drawn")
	check_false(_field().is_processing(), "nothing runs")
	_registry.set_hidden(first, true)
	check_eq(_field().count(), each, "the edited building is left to the editor")
	check_eq(_field().drawn_squares, drawn + 1, "one square was touched")
	_registry.set_hidden(first, false)
	check_eq(_field().count(), each * 2, "and back")
	# Every piece stands where the builder shows it.
	var world := _world_of(first)
	var wanted: AABB = world * (plan.details()[0]["box"] as AABB)
	check_true(Rect2(_registry.get_instance(first).get_aabb()).grow(3.0).has_point(Vector2(wanted.get_center().x, wanted.get_center().z)), "at its house")
	var moved := _build(blueprint, Vector2(10, 90), LiveLotQuote.KIND_RELOCATE, first)
	check_eq(moved, first, "moved")
	check_eq(_field().count(), each * 2, "moved, not doubled")
	CommandStack.undo()
	check_eq(_field().count(), each * 2, "undone")
	var bare := _plan(&"suburban", Vector2(8, 6), 2, &"residential", 0.0).compile(&"bare")
	check_eq(_build(bare, Vector2.ZERO, LiveLotQuote.KIND_REVISION, first), first, "rebuilt without details")
	check_eq(_field().count(), each, "none left behind")
	var state := _registry.save_state()
	check_eq(_registry.load_state(state), OK, "loaded")
	_field().flush()
	check_eq(_field().count(), each, "the same after loading")
	check_eq(_field().solved, 1, "without working it out again")
	_registry.remove(second)
	check_eq(_field().count(), 0, "bulldozed")
	check_eq(_field().get_child_count(), 0, "no empty batches")
	_end()
	shown.free()


# --- G1: a saved design on a lot that bends inwards ---------------------------


func test_porch_opens_inside_a_bent_lot() -> void:
	var tried := 0
	for depth: float in [2.4, 3.6]:
		var session := _session(_plan(&"suburban", Vector2(8, 6), 1, &"residential", 0.0))
		_do(session, &"add_attachment", {"preset": &"porch_covered"})
		_do(session, &"set_attachment", {"key": "depth_m", "value": depth})
		var blueprint := session.plan.compile(&"porch")
		var pivot := blueprint.footprint_centroid()
		for bite: float in [3.0, 5.0, 7.0]:
			for side: float in [-1.0, 0.0, 1.0]:
				# A turning circle bites into the front of a 22 x 30 m lot.
				var lot := PackedVector2Array([Vector2(22, 0), Vector2(22, 30), Vector2(0, 30), Vector2(0, 0)])
				var middle := 11.0 + side * 6.0
				for i in 9:
					var at := Vector2(middle, 0.0) + Vector2.from_angle(PI - PI * i / 8.0) * bite
					lot.append(Vector2(clampf(at.x, 0.0, 22.0), maxf(at.y, 0.0)))
				for x: float in [6.0, 11.0, 16.0]:
					var stood := Transform3D(Basis.IDENTITY, Vector3(x, 0, 6.0))
					var there := PlatformSite.inside_lot(blueprint, stood, lot)
					tried += 1
					for outline: PackedVector2Array in PlatformSite.outlines(blueprint, there).values() + [_walls(session.plan, there, pivot)]:
						check_true(AttachmentRules.past_lot(outline, lot) <= AttachmentRules.LOT_TOLERANCE_M, "inside: porch %s, bite %s at %s, x %s" % [depth, bite, middle, x])
					check_true(there.origin.distance_to(stood.origin) < 14.0, "and not far away")
	check_eq(tried, 54, "all of them")
	# Without room it stays where it was.
	var narrow := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 30), Vector2(0, 30)])
	var session := _session(_plan(&"suburban", Vector2(8, 6), 1, &"residential", 0.0))
	_do(session, &"add_attachment", {"preset": &"porch_covered"})
	var here := Transform3D(Basis.IDENTITY, Vector3(2.5, 0, 8))
	check_eq(PlatformSite.inside_lot(session.plan.compile(&"porch"), here, narrow), here, "no room, no move")


func _walls(plan: BlockPlan, at: Transform3D, pivot: Vector2) -> PackedVector2Array:
	var bounds := plan.bounds()
	var out := PackedVector2Array()
	for corner: Vector2 in [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		var there := PlatformSite.place(at, pivot) * Vector3(corner.x, 0, corner.y)
		out.append(Vector2(there.x, there.z))
	return out


# --- together with parts ------------------------------------------------------


func _spots(plan: BlockPlan) -> Dictionary:
	var out := {}
	for entry in plan.details():
		if entry["id"] is int and entry["state"] != DetailRules.OFF:
			var middle: Vector3 = (entry["box"] as AABB).get_center()
			out[entry["id"]] = Vector2(middle.x, middle.z)
	return out


func test_mirror_takes_own_items_along() -> void:
	for sideways: bool in [true, false]:
		var session := _session(_plan(&"suburban", Vector2(10, 8), 2, &"residential", 0.0))
		_do(session, &"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(Vector2(-4, -6))})
		_do(session, &"add_detail", {"item": "planter_box", "host": AttachmentRules.wall_host(1, 1, 0, 8.0, 2.0).merged({"off_m": 0.4})})
		_do(session, &"add_detail", {"item": "vent_wall", "host": DetailRules.on_wall(AttachmentRules.wall_host(1, 0, 0, 10.0, 1.0), 0.0, 2.4)})
		var before := _spots(session.plan)
		check_eq(before.size(), 3, "three items")
		session.select_mass(1)
		_do(session, &"mirror", {"axis": "x" if sideways else "z"})
		var after := _spots(session.plan)
		for id: int in before:
			var want := Vector2(10.0 - before[id].x, before[id].y) if sideways else Vector2(before[id].x, 8.0 - before[id].y)
			check_almost((after.get(id, Vector2.INF) as Vector2).distance_to(want), 0.0, 0.06, "%d is mirrored (%s)" % [id, sideways])


func test_copied_part_takes_details_along() -> void:
	var session := _session(_plan(&"cottage", Vector2(8, 6), 1, &"residential", 0.0))
	_do(session, &"add_detail", {"item": "meter_box", "host": DetailRules.on_wall(AttachmentRules.wall_host(1, 2, 0, 8.0, 2.0), 0.0, 1.2)})
	var id: int = session.selected_detail
	session.select_mass(1)
	_do(session, &"duplicate_mass")
	check_eq(session.plan.detail_rows.size(), 2, "the copy has one too")
	check_true(int(session.plan.detail_rows[1]["id"]) != id, "with a number of its own")
	_sound(session.plan, "copied")
	session.undo()
	check_eq(session.plan.detail_rows.size(), 1, "gone with it")


func test_lost_and_back() -> void:
	var session := _session(_plan(&"suburban", Vector2(8, 6), 2, &"residential", 0.0))
	_do(session, &"add_detail", {"item": "vent_wall", "host": DetailRules.on_wall(AttachmentRules.wall_host(1, 2, 1, 8.0, 2.0), 0.0, 2.4)})
	var id: int = session.selected_detail
	var cost := session.plan.compile(&"a").calculate_base_cost()
	check_true(session.set_mass(1, {"floors": 1}), "one floor less")
	var entry: Dictionary = session.plan.detail_site().find(id)
	check_eq(entry["status"], AttachmentRules.LOST, "its wall is gone")
	check_eq(session.plan.detail_rows.size(), 1, "but it is kept")
	check_eq((entry["parts"] as Array).size(), 0, "and not drawn in the air")
	check_true(session.set_mass(1, {"floors": 2}), "the floor comes back")
	check_eq(session.plan.detail_site().find(id)["status"], AttachmentRules.OK, "and so does the item")
	check_eq(session.plan.compile(&"a").calculate_base_cost(), cost, "for the same price")


func test_price_only_for_placed_items() -> void:
	var bare := _plan(&"suburban", Vector2(8, 6), 2, &"residential", 0.0)
	var price := bare.compile(&"a").calculate_base_cost()
	check_eq(_plan(&"suburban", Vector2(8, 6), 2).compile(&"a").calculate_base_cost(), price, "generated ones are free")
	var session := _session(_plan(&"suburban", Vector2(8, 6), 2))
	_do(session, &"add_detail", {"item": "bench"})
	check_eq(session.blueprint().calculate_base_cost(), price + Details.Catalog.cents_of("bench"), "a placed one costs what it says")
	check_eq(session.get_snapshot()["detail"]["cost_cents"], Details.Catalog.cents_of("bench"), "and shows it")


func test_cut_and_split_keep_details() -> void:
	var session := _session(_plan(&"suburban", Vector2(14, 8), 1, &"residential", 0.0))
	_do(session, &"add_detail", {"item": "meter_box", "host": DetailRules.on_wall(AttachmentRules.wall_host(1, 2, 0, 14.0, 1.5), 0.0, 1.2)})
	_do(session, &"add_detail", {"item": "vent_wall", "host": DetailRules.on_wall(AttachmentRules.wall_host(1, 2, 0, 14.0, 12.5), 0.0, 2.2)})
	var before := _spots(session.plan)
	var gone: Array = []
	var middle: Vector2i = session.plan.cell_at(Vector2(7, 7.5))
	var trial := session.plan.duplicate_plan()
	trial.to_masses()
	for cell: Vector3i in session.plan.cells:
		if cell.z == middle.y and absi(cell.x - middle.x) <= 1:
			gone.append(cell)
	session.remove_cells(gone)
	var after := _spots(session.plan)
	for id: int in before:
		check_true(after.has(id) and (after[id] as Vector2).distance_to(before[id]) < 0.1, "%d stays on its wall: %s, %s" % [id, before[id], after.get(id)])
	_sound(session.plan, "cut")


## A kept shutter whose window is taken away waits for it.
func test_a_place_that_goes_away_comes_back() -> void:
	var session := _session(_plan(&"cottage", Vector2(10, 7), 1))
	var box: Dictionary = _of(session.plan, "window_box")[0]
	var bay: Dictionary = box["at"]["bay"]
	_do(session, &"set_detail", {"id": box["id"], "key": "finish:bloom", "value": "#ffffff"})
	var id: int = session.plan.detail_rows[0]["id"]
	var place := session.plan.place_of(bay["cell"], int(box["at"]["wall"]["face"]))
	session.select_mass(1)
	session.select_surface(bay["cell"], int(box["at"]["wall"]["face"]))
	_do(session, &"choose", {"field": &"detail", "value": "blank", "scope": &"surface"})
	var entry: Dictionary = session.plan.detail_site().find(id)
	check_eq(entry["status"], &"dormant" if entry["status"] is StringName else "dormant", "it waits: %s" % entry["reason"])
	check_eq((entry["parts"] as Array).size(), 0, "without hanging in the air")
	_do(session, &"choose", {"field": &"detail", "value": "window", "scope": &"surface"})
	check_eq(session.plan.detail_site().find(id)["status"], "ok", "back with its window at %s" % [place])
	check_eq(session.plan.detail_rows[0]["finishes"], {"bloom": "#ffffff"}, "in the player's colour")


func test_plants_and_details_make_room() -> void:
	var session := _session(_plan(&"cottage", Vector2(10, 7), 1, &"residential", 0.0))
	var bare := 0
	for surface in session.plan.surfaces():
		bare += (surface.get("clear", []) as Array).size()
	_do(session, &"add_detail", {"item": "meter_box", "host": DetailRules.on_wall(AttachmentRules.wall_host(1, 2, 0, 10.0, 2.0), 0.0, 1.2)})
	var with := 0
	for surface in session.plan.surfaces():
		with += (surface.get("clear", []) as Array).size()
	check_true(with > bare, "plants grow round a meter box: %d, %d" % [bare, with])


## What the player set by hand is never written over by a rule for all.
func test_rules_leave_the_players_own() -> void:
	var session := _session(_plan(&"suburban", Vector2(10, 8), 2))
	var light: Variant = _of(session.plan, "light_lantern")[0]["id"]
	_do(session, &"set_detail", {"id": light, "key": "item", "value": "light_globe"})
	_do(session, &"add_detail", {"item": "bench"})
	var rows := session.plan.detail_rows.duplicate(true)
	_do(session, &"set_detail_rules", {"key": "density", "value": 0.2})
	_do(session, &"set_detail_rules", {"key": "set", "value": "industrial"})
	_do(session, &"set_detail_rules", {"on": false})
	check_eq(session.plan.detail_rows, rows, "the rows are as they were")
	check_eq(session.plan.details().filter(func(e: Dictionary) -> bool: return e["id"] is String).size(), 0, "off means no automatic ones")
	check_true(session.plan.details().size() == rows.size(), "the own ones stay")


func test_lamps_stand_apart() -> void:
	for size: Vector2 in [Vector2(10, 8), Vector2(14, 10), Vector2(18, 10)]:
		var plan := _plan(&"urban", size, 4)
		var lamps := plan.details().filter(func(e: Dictionary) -> bool: return e["family"] == &"light")
		check_true(lamps.size() >= 2, "there are lamps")
		for lamp in lamps:
			for other in lamps:
				if lamp["slot"]["role"] == "wall_light" and not is_same(lamp["id"], other["id"]):
					check_true((lamp["box"] as AABB).get_center().distance_to((other["box"] as AABB).get_center()) >= 1.99, "none beside another")


## Without a deck a plan knows nothing of the ground: what stands on the lawn follows it all the same.
func test_items_follow_the_lawn() -> void:
	_begin(func(x: float, z: float) -> float: return 12.0 + z * 0.08)
	_registry._display = Node3D.new()
	_registry._mount_bake()
	_registry._sync_bake()
	var session := _session(_plan(&"cottage", Vector2(8, 6), 1, &"residential", 0.0))
	for spot: Vector2 in [Vector2(1, -5), Vector2(-5, 3), Vector2(4, 11)]:
		_do(session, &"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(spot)})
	var id := _build(session.plan.compile(&"hill"), Vector2(10, 10))
	check_true(id != &"", "built")
	_field().flush()
	check_almost(_worst_gap(), 0.0, 0.03, "on the lawn")
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	for i in values.size():
		values[i] = _canvas.pixel_to_world(i % side, i / side).x * 0.05 + 15.0
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	EventBus.terrain_edited.emit(Rect2(-20, -20, 60, 60))
	check_true(_field().is_processing(), "a change of the ground is noticed")
	_field().flush()
	check_almost(_worst_gap(), 0.0, 0.03, "and followed")
	var drawn: int = _field().drawn_squares
	EventBus.terrain_edited.emit(Rect2(300, 300, 5, 5))
	_field().flush()
	check_eq(_field().drawn_squares, drawn, "far away it is not")
	var shown := _registry._display
	_end()
	shown.free()


func _worst_gap() -> float:
	var worst := 0.0
	var count := 0
	for node: Node3D in _field().get_children():
		for shown: MultiMeshInstance3D in node.get_children():
			for i in shown.multimesh.instance_count:
				var numbers := shown.multimesh.buffer.slice(i * 20, i * 20 + 12)
				var foot := node.position + Vector3(numbers[3], numbers[7], numbers[11])
				worst = maxf(worst, absf(foot.y - TerrainService.get_height_at(foot.x, foot.z)))
				count += 1
	check_true(count >= 3, "%d pieces drawn" % count)
	return worst


# --- repair round 1: the lot line, paths, plants and falling ground -----------


const Surroundings := Layout.Surroundings
const Gardens := preload("res://systems/zoning/LotGardens.gd")


## The city with something to draw in, as test_district_draws_what_stands() has it.
func _begin_city(ground: Callable = Callable()) -> Node3D:
	_begin(ground)
	_registry._display = Node3D.new()
	_registry._mount_bake()
	_registry._sync_bake()
	return _registry._display


func _end_city(shown: Node3D) -> void:
	_end()
	shown.free()


func _add_lot(line: PackedVector2Array) -> ParcelManager:
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	var lot := ZoneParcel.new()
	lot.id = &"lot_bm91"
	lot.assign_polygon(line, 0.0)
	parcels.insert_parcel_at(0, lot)
	ServiceLocator.register(&"parcels", parcels)
	return parcels


func _drop_lot(parcels: ParcelManager) -> void:
	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()


## Put a building there without asking anybody.
func _set_down(plan: BlockPlan, at: Vector2, lot: StringName = &"lot_bm91") -> StringName:
	var home := BuildingInstance.new()
	home.id = &"bld_bm91"
	home.blueprint = plan.compile(&"bp_bm91")
	home.blueprint_id = home.blueprint.id
	home.parcel_id = lot
	home.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, TerrainService.get_height_at(at.x, at.y), at.y))
	check_true(_registry.restore(home), "it stands")
	_registry._sync_bake()
	_field().flush()
	return home.id


## [entry, outline in the world] of each box that is low enough to be in the way.
func _low(entries: Array[Dictionary], at: Transform3D) -> Array:
	var out := []
	for entry in entries:
		for box: AABB in entry["boxes"]:
			if box.position.y < Surroundings.HEAD and minf(box.size.x, box.size.z) > Surroundings.FLAT:
				out.append([entry, Surroundings.flat_of(at) * Surroundings.corners(Surroundings.foot(box))])
	return out


func _past(entries: Array[Dictionary], at: Transform3D, line: PackedVector2Array) -> Array:
	return _low(entries, at).filter(func(one: Array) -> bool: return AttachmentRules.past_lot(one[1], line) > 0.02).map(func(one: Array) -> String: return one[0]["item"])


func _draw_path(points: Array, width: float = 1.6) -> RoadCommand:
	var plan := PathPlan.stroke(_network, {"grips": PackedVector2Array(points), "surface": &"gravel", "width": width, "curved": false})
	check_true(plan["ok"], "the path can be drawn: %s" % [plan.get("reason", "")])
	var command := RoadCommand.new(_network, plan)
	check_true(CommandStack.commit(command), "and is")
	return command


func _on_path(entries: Array[Dictionary], at: Transform3D, a: Vector2, b: Vector2, half: float) -> Array:
	return _low(entries, at).filter(func(one: Array) -> bool:
		return Geometry2D.offset_polyline(PackedVector2Array([a, b]), half - 0.03, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT).any(func(band: PackedVector2Array) -> bool:
			return not Geometry2D.intersect_polygons(band, one[1]).is_empty())).map(func(one: Array) -> String: return one[0]["item"])


## D1: straight, bent inwards and tight lots.
func test_generated_items_stay_inside_the_lot() -> void:
	var shown := _begin_city()
	var were_out := 0
	for family: StringName in [&"cottage", &"commercial", &"urban", &"industrial"]:
		for room: float in [0.3, 1.0]:
			for bent: bool in [false, true]:
				var plan := _plan(family, Vector2(11, 8), 2, {&"commercial": &"commercial", &"urban": &"mixed_use", &"industrial": &"industrial"}.get(family, &"residential"))
				var line := PackedVector2Array([Vector2(5.5 + room, 4 + room), Vector2(-5.5 - room, 4 + room), Vector2(-5.5 - room, -4 - room)])
				if bent: # A turning circle comes up to the front.
					for i in 9:
						line.append(Vector2(0, -8 - room) + Vector2.from_angle(PI - PI * i / 8.0) * Vector2(5.4, 4.0))
				line.append(Vector2(5.5 + room, -4 - room))
				var parcels := _add_lot(line)
				var id := _set_down(plan, Vector2.ZERO)
				var at := _world_of(id)
				were_out += _past(_stands(id).details(), at, line).size()
				var there: Array[Dictionary] = _field().get_details(id)
				check_eq(_past(there, at, line), [], "%s with %.1f m round it%s" % [family, room, ", bent" if bent else ""])
				var pieces := 0
				for entry in there:
					pieces += (entry["parts"] as Array).size()
				check_eq(_field().count(), pieces, "and that is what is drawn")
				_registry.remove(id)
				_drop_lot(parcels)
	check_true(were_out > 20, "on open land %d of them would be past the line" % were_out)
	_end_city(shown)


## D1: an item of the player's is refused while it is placed, and holds up a new place of its house.
func test_own_items_need_the_lot() -> void:
	var shown := _begin_city()
	var line := PackedVector2Array([Vector2(8, 12), Vector2(-8, 12), Vector2(-8, -7), Vector2(8, -7)])
	var parcels := _add_lot(line)
	var id := _set_down(_plan(&"cottage", Vector2(8, 6), 1, &"residential", 0.0), Vector2.ZERO)
	var session := BlockSession.new()
	check_true(session.load_blueprint(_registry.get_instance(id).blueprint, true), "opened")
	session.instance_id = id
	session.site = BlockLotSite.for_instance(_registry.get_instance(id))
	session._emit_plan()
	# The front of the lot is 4 m from the wall.
	check_false(session.request_action(&"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(Vector2(1, -5.1))}), "past the line it is refused")
	var why: Array = []
	check_true(session.trial_detail(&"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(Vector2(1, -5.1))}, why) == null, "also under the pointer")
	check_true(str(why).contains("past the lot line"), "with the reason: %s" % [why])
	_do(session, &"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(Vector2(1, -2.5))})
	var bench: Variant = session.plan.detail_rows[0]["id"]
	check_false(session.request_action(&"move_detail", {"id": bench, "host": AttachmentRules.ground_host(Vector2(1, -5.1))}), "nor moved past it")
	var blueprint := session.plan.compile(&"bench")
	check_eq(PlatformSite.lot_issues(blueprint, Transform3D.IDENTITY, line).size(), 0, "fits here")
	var asked := {"kind": LiveLotQuote.KIND_REVISION, "building_id": id, "blueprint": blueprint, "anchor": Vector2.ZERO, "rotation": 0.0, "snap": false,
		"registry": _registry, "terrain": TerrainService, "parcel_id": &"lot_bm91", "anchor_transform": Transform3D(Basis.IDENTITY, Vector3(0, 0, -2.5))}
	var issues := PlatformSite.lot_issues(blueprint, asked["anchor_transform"], line)
	check_eq(issues.map(func(issue: Dictionary) -> Array: return [issue["code"], issue["severity"], issue["detail"]]), [[&"detail_past_lot", &"blocking", bench]], "the house moved forward")
	check_true(str(issues[0]["reason"]).begins_with("The bench reaches"), "in words: %s" % issues[0]["reason"])
	var quote := LiveLotQuote.compute(asked)
	check_true((quote["blocking"] as Array).any(func(issue: Dictionary) -> bool: return issue["code"] == &"detail_past_lot"), "holds up Apply")
	var gate := BuildingPlacer.new(_registry).gate_footprint(blueprint, PackedVector2Array([Vector2(-4, -5.5), Vector2(4, -5.5), Vector2(4, 0.5), Vector2(-4, 0.5)]),
		&"lot_bm91", [], {"ignore_id": id, "stands_at": asked["anchor_transform"]})
	check_true(not gate["can_apply"] and (gate["codes"] as Array).size() == 0 and str(gate["reason"]).begins_with("The bench reaches"), "nor is it relocated there: %s" % [gate["reason"]])
	# A place found for it by itself counts the bench.
	var there := PlatformSite.inside_lot(blueprint, Transform3D(Basis.IDENTITY, Vector3(0, 0, -2.5)), line)
	check_eq(PlatformSite.lot_issues(blueprint, there, line).size(), 0, "and a free place is found with the bench")
	_drop_lot(parcels)
	_end_city(shown)


## D2: a path drawn past a standing house, and taken away again.
func test_details_make_room_for_a_path() -> void:
	var shown := _begin_city()
	var session := _session(_plan(&"commercial", Vector2(11, 8), 2, &"commercial"))
	var id := _set_down(session.plan, Vector2.ZERO, &"")
	var far := _registry.get_instance(id)
	var other := BuildingInstance.new()
	other.id = &"bld_far"
	other.blueprint = far.blueprint
	other.blueprint_id = far.blueprint_id
	other.transform = Transform3D(Basis.IDENTITY, Vector3(120, 0, 0))
	check_true(_registry.restore(other), "a second one")
	_registry._sync_bake()
	_field().flush()
	var at := _world_of(id)
	var a := Vector2(-9, -4.9)
	var b := Vector2(9, -4.9)
	var before: int = _field().count()
	var solved: int = _field().solved
	check_true(_on_path(_field().get_details(id), at, a, b, 0.8).size() > 1, "there are things in front of the shop")
	var drawn: int = _field().drawn_squares
	_draw_path([a, b])
	check_eq(_on_path(_field().get_details(id), at, a, b, 0.8), [], "they step aside for the path")
	check_eq(_field().solved, solved + 1, "one building was worked out again, not the city")
	check_eq(_field().drawn_squares, drawn + 1, "and its square drawn")
	check_true(_field().count() < before, "what was in the way is not drawn")
	check_false(_field().is_processing(), "nothing runs on")
	_draw_path([Vector2(-60, 90), Vector2(-40, 90)])
	check_eq([_field().solved, _field().drawn_squares], [solved + 1, drawn + 1], "a path elsewhere is nothing to it")
	CommandStack.undo()
	CommandStack.undo()
	check_eq(_field().count(), before, "back without the path")
	check_eq(_field().solved, solved + 1, "as it was known")
	_end_city(shown)


## D2: what the player placed or locked is told about, never moved or deleted.
func test_a_path_leaves_own_items_alone() -> void:
	var shown := _begin_city()
	var session := _session(_plan(&"cottage", Vector2(8, 6), 1, &"residential", 0.0))
	_do(session, &"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(Vector2(1, -3))})
	var id := _set_down(session.plan, Vector2.ZERO, &"")
	var rows := _stands(id).detail_rows.duplicate(true)
	var count: int = _field().count()
	var said: Array[String] = []
	var hear := func(notice: Dictionary) -> void: said.append(notice["text"])
	EventBus.notice_posted.connect(hear)
	_draw_path([Vector2(-9, -6), Vector2(9, -6)])
	EventBus.notice_posted.disconnect(hear)
	check_true(said.any(func(text: String) -> bool: return text.contains("bench") and text.contains("path")), "the player is told: %s" % [said])
	check_eq(_field().count(), count, "it still stands there")
	check_eq(_stands(id).detail_rows, rows, "and is the player's")
	var open := BlockSession.new()
	check_true(open.load_blueprint(_registry.get_instance(id).blueprint, true), "opened")
	open.instance_id = id
	open.site = BlockLotSite.for_instance(_registry.get_instance(id))
	open._emit_plan()
	var problem: Dictionary = open.plan.own_details()[0]["problem"]
	check_eq(problem.get("code"), &"detail_on_path", "the editor shows it as a problem")
	check_true(str(open.request_action(&"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(Vector2(-1, -3))})) == "false", "and no other is put on it")
	_end_city(shown)


## D4: not a leaf less with details than without, and nothing generated among the leaves.
func test_plants_come_before_generated_details() -> void:
	for family: StringName in [&"cottage", &"brick", &"suburban"]:
		var leaves := []
		for density: float in [0.0, 0.5, 1.0]:
			var plan := _plan(family, Vector2(11, 8), 2, &"residential", density)
			for n in 3:
				plan.climbers.append(ClimberRules.make(90 + n, ["ivy", "ivy", "rose"][n], ClimberRules.wall_host(1, [0, 1, 2][n], [11.0, 8.0, 11.0][n], [1.4, 4.0, 3.0][n]), 5 + n))
			plan.rebuild_cells()
			var grown := []
			for plant in plan.plants():
				if plant["grows"]:
					var made := ClimberRules.plant_of(plant["row"], plant["spot"])
					var sheet := ClimberSurface.lay_out(plant["spot"]["surface"], plan.surfaces())
					grown.append(ClimberGrowth.dress(ClimberGrowth.skeleton(made, sheet), made)["leaves"])
			leaves.append(grown)
			var site: Layout = plan.detail_site()
			for entry in plan.details():
				for box: AABB in entry["boxes"]:
					check_false(site._in_leaves(AABB(box.position + box.size * 0.1, box.size * 0.8)), "%s %.1f: %s is not in the leaves" % [family, density, entry["item"]])
		check_true((leaves[0] as Array).any(func(rows: PackedFloat32Array) -> bool: return rows.size() > 80), "%s: there are leaves" % family)
		check_true(leaves[0] == leaves[1] and leaves[0] == leaves[2], "%s: the same leaves" % family)


## D5: furniture keeps off the plants of the garden, and comes back when they are gone.
func test_generated_items_avoid_garden_plants() -> void:
	var shown := _begin_city()
	var gardens: Node3D = Gardens.new()
	ServiceLocator.register(Gardens.SERVICE_KEY, gardens)
	var id := _set_down(_plan(&"commercial", Vector2(11, 8), 2, &"commercial"), Vector2.ZERO, &"")
	var at := _world_of(id)
	var free := _field().get_details(id) as Array[Dictionary]
	var before: int = _field().count()
	var poses := []
	for one: Array in _low(free, at):
		if one[0]["lawn"]:
			var middle: Vector2 = ((one[1] as PackedVector2Array)[0] + (one[1] as PackedVector2Array)[2]) * 0.5
			poses.append(Transform3D(Basis.IDENTITY, Vector3(middle.x, 0, middle.y)))
	check_true(poses.size() > 1, "%d places to plant roses in" % poses.size())
	gardens._coming = {"t/rose": {"kind": "rose", "transforms": poses, "standing": [], "nodes": []}}
	gardens._publish()
	_field().flush()
	for one: Array in _low(_field().get_details(id), at):
		for pose: Transform3D in poses:
			var there := Vector2(pose.origin.x, pose.origin.z)
			check_false(one[0]["lawn"] and Geometry2D.is_point_in_polygon(there, one[1]), "%s doesn't stand in a rose" % one[0]["item"])
	check_true(_field().count() < before, "something gave way")
	gardens._coming = {}
	gardens._publish()
	_field().flush()
	check_eq(_field().count(), before, "back when the roses are gone")
	ServiceLocator.unregister(Gardens.SERVICE_KEY, gardens)
	gardens.free()
	_end_city(shown)


## D3: beside a porch, where the plan has the ground only roughly.
func test_items_beside_a_porch_follow_the_lawn() -> void:
	var shown := _begin_city(func(x: float, z: float) -> float: return 12.0 + z * 0.12 + sin(x * 0.9) * 0.15)
	var session := _session(_plan(&"cottage", Vector2(8, 6), 1, &"residential", 0.0))
	_do(session, &"add_attachment", {"preset": &"porch_covered"})
	for spot: Vector2 in [Vector2(-3, -4), Vector2(-5, 3), Vector2(4, 11)]:
		_do(session, &"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(spot)})
	var id := _build(session.plan.compile(&"hill"), Vector2(10, 10))
	check_true(id != &"", "built")
	check_false(_stands(id).attachment_ground.is_empty(), "the plan knows some of the ground")
	_field().flush()
	check_almost(_worst_gap(), 0.0, 0.02, "on the lawn")
	_end_city(shown)


## An item that stepped aside and is then locked stays where the player saw it.
func test_locking_beside_a_path_keeps_the_place() -> void:
	var plan := _plan(&"commercial", Vector2(11, 8), 2, &"commercial")
	var open := plan.details().filter(func(e: Dictionary) -> bool: return e["lawn"])
	var tried := 0
	for depth: float in [1.2, 1.7, 2.2]:
		var session := _session(plan.duplicate_plan())
		var near := Surroundings.new()
		near.lot = PackedVector2Array([Vector2(-3, -depth), Vector2(14, -depth), Vector2(14, 12), Vector2(-3, 12)])
		near._edges = PackedVector2Array([near.lot[0], near.lot[1]])
		session.plan.look_round(near)
		for entry in session.plan.details().filter(func(e: Dictionary) -> bool: return e["lawn"] and int(e["nth"]) > 0):
			tried += 1
			var one := _session(session.plan.duplicate_plan())
			_do(one, &"lock_detail", {"id": entry["id"]})
			var row: Dictionary = one.plan.detail_rows[-1]
			check_eq(one.plan.detail_site().find(row["id"])["box"], entry["box"], "%s stays" % entry["item"])
			var again := _reload(one)
			again.plan.look_round(near)
			check_eq(again.plan.detail_site().find(row["id"])["box"], entry["box"], "also after saving")
	check_true(open.size() > 0 and tried > 0, "%d had stepped aside" % tried)
