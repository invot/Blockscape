extends "res://tests/TestCase.gd"
## BM7.1: decks, porches and balconies as rows of a block plan.

const Rules := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Mesher := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformMesher.gd")
const Edits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")
const Site := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const Handles := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformHandles.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const Service := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinkService.gd")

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


## Every post of a platform ends on the ground of the city, and not under it.
func _check_grounded(id: StringName, text: String) -> void:
	var at := _world_of(id)
	var plan := _stands(id)
	for shape in plan.platforms():
		for post: Dictionary in shape["posts"]:
			if post["role"] == &"cover":
				check_almost(post["foot"], shape["y"], 0.01, "%s: a post of the roof stands on the floor" % text)
				continue
			var there := at * Vector3(post["at"].x, post["foot"], post["at"].y)
			check_almost(there.y, TerrainService.get_height_at(there.x, there.z), 0.12, "%s: a post of the %s" % [text, shape["label"]])


# --- plans ---------------------------------------------------------------------


## The house of the shared fixture: part 1, 8 x 6 m, two floors of 3 m, front at z = 0.
func _plan(floors: int = 2, size := Vector2(8, 6), family: StringName = &"suburban", roof: StringName = &"") -> BlockPlan:
	var plan := BlockPlan.new()
	var house := BlockMass.make(Rect2(Vector2.ZERO, size), 0, floors)
	house["id"] = 1
	plan.masses.append(house)
	plan.massed = true
	plan.seed_value = 7
	plan.rebuild_cells()
	if family != &"":
		var all := {"scope": &"building", "part": 1, "surface": {}}
		BlockSession.Choices.set_family(plan, family, all)
		if roof != &"":
			BlockSession.Choices.choose(plan, &"roof", roof, BuildDetail.CUSTOM, all)
		plan.rebuild_cells()
	return plan


func _session(plan: BlockPlan) -> BlockSession:
	var session := BlockSession.new()
	session.plan = plan
	session.selected = 1
	return session


func _codes(shape: Dictionary) -> Array:
	return (shape["issues"] as Array).map(func(issue: Dictionary) -> String: return String(issue["code"]))


func test_every_preset_builds() -> void:
	for preset in Rules.PRESETS:
		var plan := _plan(2, Vector2(8, 6), &"suburban", &"flat" if preset.has("roof") else &"")
		var session := _session(plan)
		var said: Array = []
		session.message_posted.connect(func(text: String) -> void: said.append(text))
		check_true(session.request_action(&"add_attachment", {"preset": preset["id"]}), "%s: %s" % [preset["id"], said])
		var info: Dictionary = session.get_snapshot()["attachment"]
		if info.is_empty():
			continue
		var shape := session.plan.platform(info["id"])
		check_true(info["status"] in [&"ok", &"moved"], "%s is %s" % [preset["id"], info["status"]])
		check_true(int(info["cost_cents"]) > 0, "it costs something")
		var compiled := session.site_blueprint()
		check_true(compiled.validate(), "it can be built")
		check_true(BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_surface_count() > 0, "it is drawn")
		check_true(session.undo(), "undo")
		check_true(session.plan.attachments.is_empty(), "one undo takes it away")


func test_every_action() -> void:
	var session := _session(_plan())
	check_true(session.request_action(&"add_attachment", {"preset": &"porch_covered"}), "a porch")
	var id := session.selected_attachment
	check_eq(session.selected, 0, "the part is no longer selected")
	var shown := session.get_snapshot()
	check_eq((shown["attachments"] as Array).size(), 1, "one row for the HUD")
	check_eq((shown["attachment_presets"] as Array).size(), 15, "all presets")
	var asked := {}
	for property: Dictionary in shown["attachment"]["properties"]:
		asked[property["id"]] = property
		check_true(property["enabled"] == str(property["why"]).is_empty(), "%s says why" % property["id"])
	for key: String in ["width_m", "depth_m", "lift_m", "full_width", "wrap_start_m", "wrap_end_m", "cover", "column_height", "screen", "columns",
			"column_spacing", "post_style", "brackets", "skirt", "rail_sides", "rail_infill", "rail_height", "connection", "connection_side",
			"connection_at", "connection_width", "door"]:
		check_true(asked.has(key), "property " + key)
	var before := session.plan.to_dict()
	for change: Array in [["width_m", 5.0], ["depth_m", 2.5], ["lift_m", 0.2], ["wrap_end_m", 2.0], ["cover", "pergola"], ["screen", "privacy"],
			["columns", "corners"], ["post_style", "round"], ["skirt", "brick"], ["rail_infill", "glass"], ["rail_height", 1.1], ["connection", "ramp"],
			["connection_side", "end"], ["connection_at", 0.3], ["connection_width", 1.5], ["door", "none"]]:
		check_true(session.request_action(&"set_attachment", {"key": change[0], "value": change[1]}), "set %s" % change[0])
		var found := false
		for property: Dictionary in session.get_snapshot()["attachment"]["properties"]:
			if property["id"] == change[0]:
				found = property["value"] is String and property["value"] == change[1] or property["value"] is float and absf(property["value"] - change[1]) < 0.01
		check_true(found, "%s reads back" % change[0])
	for slot: Dictionary in session.get_snapshot()["attachment"]["slots"]:
		if slot["id"] == &"post":
			check_true(&"bx_board_oak:turn" in slot["choices"], "boards on a post stand upright")
	for i in 16:
		session.undo()
	check_eq(session.plan.to_dict(), before, "sixteen undos later")
	check_false(session.request_action(&"set_attachment", {"key": "cover", "value": "thatch"}), "an unknown cover")
	check_true(session.request_action(&"set_attachment_finish", {"slot": "floor", "value": "bx_composite"}), "a floor")
	check_true(session.get_snapshot()["attachment"]["slots"][0]["chosen"], "chosen")
	check_true(session.request_action(&"set_attachment_finish", {"slot": "floor", "value": ""}), "automatic again")
	check_eq(session.plan.to_dict(), before, "nothing is left of it")
	check_true(session.request_action(&"set_attachment_finish", {"finishes": {"rail": "bx_iron", "post": "bx_board_oak"}, "ids": [id]}), "two at once")
	check_true(session.request_action(&"set_attachment_preset", {"value": &"porch_screened"}), "another preset")
	check_eq(session.plan.attachments[0]["finishes"], {"rail": "bx_iron", "post": "bx_board_oak"}, "finishes stay")
	check_true(session.request_action(&"reset_attachment", {"what": "all"}), "reset")
	check_true((session.plan.attachments[0]["finishes"] as Dictionary).is_empty(), "all automatic")
	check_true(session.request_action(&"move_attachment", {"along": 1.0}), "move")
	check_true(session.preview_action(&"set_attachment", {"key": "cover", "value": "flat"}), "a preview")
	check_eq(session.plan.attachments[0]["params"], {}, "changes nothing")
	session.clear_preview()
	session.request_action(&"select_mass", {"value": 1})
	check_eq(session.selected_attachment, 0, "a part takes the selection")
	session.request_action(&"select_attachment", {"value": id})
	check_eq([session.selected, session.selected_attachment], [0, id], "and gives it back")
	check_true(session.request_action(&"remove_mass"), "Delete takes the porch")
	check_true(session.plan.attachments.is_empty() and session.plan.masses.size() == 1, "and only that")
	check_true(session.request_action(&"set_attachment_tool", {"preset": &"deck_raised"}) and session.tool == &"attach", "the tool is armed")


func test_balcony_goes_in_and_out() -> void:
	var session := _session(_plan())
	check_true(session.request_action(&"add_attachment", {"preset": &"balcony_plain"}), "a balcony")
	var before := session.plan.to_dict()
	check_true(session.request_action(&"set_attachment_preset", {"value": &"balcony_recessed"}), "into the house")
	check_eq(BlockSession.Cuts.count(session.plan), 1, "one recess")
	check_true(session.request_action(&"set_attachment", {"key": "depth_m", "value": 2.0}), "deeper")
	check_almost(session.plan.platform(session.selected_attachment)["depth"], 2.0, 0.01, "the floor follows")
	check_true(session.request_action(&"set_attachment_preset", {"value": &"balcony_plain"}), "and out again")
	check_eq(BlockSession.Cuts.count(session.plan), 0, "the wall is whole")
	check_eq(session.plan.platform(session.selected_attachment)["anchor"], BlockPlan.from_dict(before).platforms()[0]["anchor"], "the same place")


func _add(session: BlockSession, preset: StringName, near: Dictionary = {}) -> Dictionary:
	var payload := {"preset": preset}
	payload.merge(near)
	check_true(session.request_action(&"add_attachment", payload), "add %s" % preset)
	return session.plan.platform(session.selected_attachment)


## Put one where a drag from `from` to `to` (plan metres on the ground) puts it.
func _drag(session: BlockSession, preset: StringName, from: Vector2, to: Vector2) -> Dictionary:
	var made: Array[int] = []
	var why: Array = []
	var trial := session.trial_attach(preset, {"kind": &"ground", "point": Vector3(from.x, 0, from.y)}, Rect2(from, to - from).abs(), why, made)
	check_true(trial != null and session.commit_attachment(trial, made[0]), "drag %s: %s" % [preset, why])
	return session.plan.platform(session.selected_attachment)


## No rail stands where somebody walks, and every way down starts at an edge of the floor.
func _check_open(shape: Dictionary, text: String) -> void:
	var access: Dictionary = shape["access"]
	if not access.has("edge"):
		return
	var edge: Dictionary = access["edge"]
	var half := float(access["width"]) * 0.5 - 0.05
	for rail: Dictionary in shape["rails"]:
		var on: Dictionary = rail["edge"]
		if on["dir"] == edge["dir"] and absf(float(on["line"]) - float(edge["line"])) < 0.01:
			check_true(rail["to"] <= float(access["at"]) - half or rail["from"] >= float(access["at"]) + half,
				"%s: no rail across the way down" % text)
	check_true(float(access["at"]) - half >= float(edge["from"]) - 0.06 and float(access["at"]) + half <= float(edge["to"]) + 0.06, "%s: it starts on the floor" % text)


func test_every_way_down_is_open() -> void:
	for preset: StringName in [&"deck_raised", &"deck_upper", &"porch_open", &"porch_covered", &"porch_screened", &"porch_wrap", &"balcony_posts"]:
		var session := _session(_plan())
		var id: int = _add(session, preset)["id"]
		for kind: String in ["stair", "ramp"]:
			for side: String in ["front", "start", "end"]:
				for at: float in [0.0, 0.5, 1.0]:
					session.request_action(&"set_attachment", {"id": id, "values": {"connection": kind, "connection_side": side, "connection_at": at}})
					var shape := session.plan.platform(id)
					var said := "%s %s %s %.1f" % [preset, kind, side, at]
					_check_open(shape, said)
					check_true(shape["access"].has("edge") or "blocked_access" in _codes(shape), "%s: a way down or the reason" % said)


func test_the_door_stands_free_of_the_porch() -> void:
	var session := _session(_plan())
	var shape := _add(session, &"porch_covered")
	check_true((shape["doors"] as Array).size() >= 1, "the front door opens onto it")
	var door: Dictionary = shape["doors"][0]
	check_true(absf(float(shape["y"]) - float(door["sill"])) < 0.16, "one low step from its sill at most")
	for post: Dictionary in shape["posts"]:
		check_true((post["at"] as Vector2).distance_to(door["at"]) > float(door["width"]) * 0.5 + 0.1, "no post in the door")
	check_true(float(shape["eaves"]) > 2.05, "and headroom under the roof")
	check_eq(shape["access"]["kind"], &"level", "on level ground it is one step to the lawn")
	check_true(shape["access"]["valid"], "with room for it")


func test_what_lies_under_and_over_it_makes_room() -> void:
	var session := _session(_plan())
	var porch := _add(session, &"porch_covered")
	var noted: Array[PackedVector2Array] = []
	BlockMeshBuilder.build_on_ground(session.plan, noted)
	var middle: Vector2 = Layout.pieces(porch)[0]["rect"].get_center()
	check_true(noted.any(func(piece: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(middle, piece)), "no plant grows through the floor in the builder")
	session = _session(_plan())
	var door := session.plan.auto_door()
	var cell := Vector3i(door.x, door.y, door.z)
	check_false(session.plan.hung_over(cell, door.w, 0.0, 1.5), "nothing over the front door")
	_add(session, &"balcony_wide", {"cell": cell + Vector3i.UP, "dir": door.w})
	check_true(session.plan.hung_over(cell, door.w, 0.0, 1.5), "the balcony hangs over it, so the house leaves out its own hood")


func test_posts_reach_uneven_ground() -> void:
	# 0.3 m a metre down towards the street, and a hump to one side.
	var ground := func(point: Vector2) -> float: return minf(point.y, 0.0) * 0.3 + (0.12 * sin(point.x) if point.y < 0.0 else 0.0)
	var plan := _plan()
	plan.attachment_ground = AttachmentRules.make_ground(Rect2(-10, -12, 28, 30), ground)
	var session := _session(plan)
	for preset: StringName in [&"deck_raised", &"porch_covered", &"deck_upper"]:
		session = _session(plan.duplicate_plan())
		var shape := _drag(session, preset, Vector2(1, 0), Vector2(6, -3)) if preset == &"deck_raised" else _add(session, preset)
		var posts := (shape["posts"] as Array).filter(func(post: Dictionary) -> bool: return post["role"] == &"support")
		check_true(posts.size() >= 2, "%s has posts" % preset)
		for post: Dictionary in posts:
			check_almost(post["foot"], ground.call(post["at"]), 0.06, "%s: a post ends on the ground" % preset)
			check_true(float(post["top"]) > float(post["base"]), "%s: and not upside down" % preset)
		if shape["access"].has("area"):
			var end := Rect2(shape["access"]["area"])
			check_true(float(shape["access"]["foot"]) <= ground.call(end.get_center()) + 0.4, "%s: the steps reach it too" % preset)
	var lawn := _drag(session, &"deck_raised", Vector2(12, -6), Vector2(16, -3))
	check_eq(lawn["kind"], AttachmentRules.GROUND, "a deck of its own on the lawn")
	check_false("ground_above" in _codes(lawn), "stands clear of the slope")
	for post: Dictionary in lawn["posts"]:
		check_almost(post["foot"], ground.call(post["at"]), 0.06, "and on it")


func test_a_deck_in_an_inside_corner() -> void:
	var plan := _plan()
	var wing := BlockMass.make(Rect2(8, -5, 5, 11), 0, 1)
	wing["id"] = 2
	plan.masses.append(wing)
	plan.rebuild_cells()
	var session := _session(plan)
	var shape := _drag(session, &"deck_raised", Vector2(4, 0), Vector2(8, -4))
	check_eq(shape["status"], &"ok", "it fits the corner")
	var walls := (shape["edges"] as Array).filter(func(edge: Dictionary) -> bool: return edge["wall"])
	check_eq(walls.map(func(edge: Dictionary) -> int: return edge["dir"]), [1, 2], "two sides against walls")
	for rail: Dictionary in shape["rails"]:
		check_false(int(rail["edge"]["dir"]) in [1, 2], "no rail along a wall")
	for piece in Layout.pieces(shape):
		for cell: Vector3i in session.plan.cells:
			check_false(cell.y == 0 and (piece["rect"] as Rect2).grow(-0.05).intersects(session.plan.rect_of(cell.x, cell.z)), "no floor inside the house")
	check_eq((shape["posts"] as Array).any(func(post: Dictionary) -> bool: return session.plan.has(Vector3i(session.plan.cell_at(post["at"]).x, 0, session.plan.cell_at(post["at"]).y))), false, "no post in it")
	_check_open(shape, "corner")
	# Round the outside of the same house the porch passes the wing by.
	var round := _add(session, &"porch_wrap", {"face": 2})
	check_true(round["status"] in [&"ok", &"moved"] and round["wraps"][0] + round["wraps"][1] > 0.0, "a porch round the back")


func test_missing_support_is_said_and_stops_the_build() -> void:
	var session := _session(_plan())
	var id: int = _add(session, &"balcony_posts")["id"]
	check_true(session.build_status(session.site_blueprint())["ok"], "with posts it can be built")
	check_true(session.request_action(&"set_attachment", {"values": {"columns": "none", "brackets": false}}), "take them away")
	check_true("support_required" in _codes(session.plan.platform(id)), "it says so")
	var status := session.build_status(session.site_blueprint())
	check_false(status["ok"], "and is not built like that")
	check_true(str(status["reason"]).contains("nothing under it"), "with the reason: %s" % status["reason"])
	check_true(session.request_action(&"set_attachment", {"key": "depth_m", "value": 1.0}), "a shallow one")
	check_true(session.build_status(session.site_blueprint())["ok"], "carries itself")


func test_blocked_access_is_said() -> void:
	var plan := _plan()
	var shed := BlockMass.make(Rect2(0, -5, 8, 2.5), 0, 1)
	shed["id"] = 2
	var link := BlockMass.make(Rect2(-3, -5, 3, 11), 0, 1)
	link["id"] = 3
	plan.masses.append_array([shed, link])
	plan.rebuild_cells()
	plan.attachment_ground = AttachmentRules.make_ground(Rect2(-10, -12, 28, 30), func(_point: Vector2) -> float: return -0.9)
	var session := _session(plan)
	var shape := _drag(session, &"deck_raised", Vector2(1, 0), Vector2(7, -2))
	check_true(session.request_action(&"set_attachment", {"values": {"connection": "stair", "connection_side": "front"}}), "steps to the front")
	shape = session.plan.platform(shape["id"])
	check_true("blocked_access" in _codes(shape), "there is no room: %s" % [_codes(shape)])
	check_false(shape["access"].has("edge"), "and none are drawn")
	check_true(session.build_status(session.site_blueprint())["ok"], "but the deck can stay")


func test_deleting_the_wall_keeps_the_balcony_in_the_plan() -> void:
	var plan := _plan()
	var tower := BlockMass.make(Rect2(8, 0, 5, 6), 0, 2)
	tower["id"] = 2
	plan.masses.append(tower)
	plan.rebuild_cells()
	var session := _session(plan)
	session.selected = 2
	var id: int = _add(session, &"balcony_plain")["id"]
	check_eq(int(session.plan.attachments[0]["host"]["sid"]), 2, "on the second part")
	var row: Dictionary = (session.plan.attachments[0] as Dictionary).duplicate(true)
	var cents := session.plan.attachment_cents()
	check_true(cents > 0, "it costs something")
	session.select_mass(2)
	check_true(session.request_action(&"remove_mass"), "take its part away")
	check_eq(session.plan.attachments, [row], "nobody deleted the balcony")
	var shape := session.plan.platform(id)
	check_eq([shape["status"], session.plan.attachment_cents()], [&"lost", 0], "it has no wall and no price")
	check_eq((shape["issues"] as Array).size(), 1, "and that is said")
	check_eq((session.get_snapshot()["attachments"] as Array).size(), 1, "the HUD lists it")
	check_true(session.build_status(session.site_blueprint())["ok"], "the house can be built")
	check_true(session.request_action(&"move_attachment", {"id": id, "rehost": true}), "give it another wall")
	check_eq(session.plan.platform(id)["status"], &"ok", "there it stands again")
	check_true(session.undo() and session.undo(), "back")
	check_eq([session.plan.platform(id)["status"], session.plan.attachment_cents()], [&"ok", cents], "with its wall")


func test_resizing_and_moving_the_house_carries_it_along() -> void:
	var session := _session(_plan())
	var porch: int = _add(session, &"porch_wrap")["id"]
	var balcony: int = _add(session, &"balcony_plain")["id"]
	var gap := func(id: int) -> float: return session.plan.platform(id)["anchor"].y
	check_true(session.set_mass(1, {"w": 11.0, "d": 7.0}), "a bigger house")
	check_almost(session.plan.platform(porch)["to"], 11.0, 0.05, "the porch follows its wall")
	check_eq([session.plan.platform(porch)["status"], session.plan.platform(balcony)["status"]], [&"ok", &"ok"], "both stand")
	check_true((session.plan.platform(balcony)["doors"] as Array).size() == 1, "the balcony still has a door")
	check_true(session.set_mass(1, {"z": -2.0}), "a house further out")
	check_almost(gap.call(balcony), -2.0, 0.05, "with everything on it")
	check_true(session.set_mass(1, {"w": 2.5}), "a narrow one")
	check_true(float(session.plan.platform(balcony)["to"]) <= 2.51, "nothing sticks out past the wall")


func test_copy_and_mirror() -> void:
	var session := _session(_plan())
	_add(session, &"porch_covered")
	check_true(session.request_action(&"set_attachment_finish", {"slot": "floor", "value": "bx_composite"}), "a floor of its own")
	check_true(session.request_action(&"set_attachment", {"key": "wrap_end_m", "value": 2.0}), "round a corner")
	check_true(session.duplicate_mass(1), "copy the house")
	check_eq(session.plan.attachments.size(), 2, "and its porch")
	var ids := AttachmentRules.ids(session.plan.attachments)
	check_true(ids[0] != ids[1], "with its own number")
	check_eq(session.plan.attachments[1]["finishes"], {"floor": "bx_composite"}, "and floor")
	check_true(int(session.plan.attachments[1]["host"]["sid"]) != 1, "on the copy")
	check_true(session.undo(), "one step")
	check_eq(session.plan.attachments.size(), 1, "for both")
	var one: Array[int] = [1]
	check_true(session.commit_trial(session.trial_mirror(one, true)), "mirror")
	var shape := session.plan.platform(session.plan.attachments[0]["id"])
	check_true(shape["wraps"][0] > 1.9 and shape["wraps"][1] == 0.0, "it turns the other corner: %s" % [shape["wraps"]])


func test_handles() -> void:
	var session := _session(_plan())
	var id: int = _add(session, &"porch_open")["id"]
	var was := session.plan.platform(id)
	var pulls := {"depth": 1.0, "start": 0.5, "end": 0.5, "lift": 0.1}
	for edit: String in pulls:
		var trial := session.trial_platform({"id": id, "edit": edit, "metres": pulls[edit], "step": 0.25})
		check_true(trial != null, edit)
		var now := trial.platform(id)
		check_almost([float(now["depth"]) - float(was["depth"]), float(was["from"]) - float(now["from"]), float(now["to"]) - float(was["to"]), float(now["y"]) - float(was["y"])][pulls.keys().find(edit)],
			pulls[edit], 0.13, "%s moves its own edge" % edit)
		if edit in ["start", "end"]:
			check_almost(now["to" if edit == "start" else "from"], was["to" if edit == "start" else "from"], 0.01, "and leaves the other")
		check_eq(session.plan.platform(id)["depth"], was["depth"], "a drag changes nothing yet")
	var round := session.trial_platform({"id": id, "edit": "end", "metres": 5.0, "step": 0.25})
	check_true(round.platform(id)["wraps"][1] > 0.5, "pulled past the corner it goes round")
	var moved := session.trial_platform({"id": id, "edit": "move", "by": Vector2(-1.0, 0.0), "step": 0.25})
	check_almost(moved.platform(id)["from"], maxf(float(was["from"]) - 1.0, 0.0), 0.13, "along the wall")
	check_true(Handles.of_shape(session.plan, was).size() >= 5, "it has handles")
	var above := Handles.hit(session.plan, Vector3(float(was["from"]) + 0.4, 9.0, -1.0), Vector3.DOWN)
	check_eq(above.get("id"), id, "and a click finds it")
	check_true(Handles.hit(session.plan, Vector3(30, 9, 30), Vector3.DOWN).is_empty(), "but not the lawn")


## Triangles and finishes of a mesh, to tell two apart.
func _drawn(plan: BlockPlan) -> Array:
	var sink := BlockMeshBuilder.GroundSink.new()
	BlockMeshBuilder.append(plan, sink, Vector2.ZERO)
	var out: Array = []
	for material: Variant in sink._vertices:
		out.append([str(material), hash(sink._vertices[material])])
	out.sort()
	return out


func test_preview_applied_and_restored_are_the_same() -> void:
	var session := _session(_plan())
	_add(session, &"porch_covered")
	check_true(session.request_action(&"set_attachment_finish", {"finishes": {"floor": "bx_composite", "post": "bx_board_painted:paint_blue", "rail": "bx_iron"}}), "finishes")
	var before := _drawn(session.plan)
	var wanted := {"values": {"cover": "pergola", "rail_infill": "glass", "connection": "ramp"}}
	var preview := session.trial_attachment(&"set_attachment", wanted)
	var shown := _drawn(preview)
	check_true(shown != before, "the preview looks different")
	check_true(session.request_action(&"set_attachment", wanted), "apply")
	check_eq(_drawn(session.plan), shown, "and is what is built")
	var path := "user://bm7_1_test.tres"
	var kept := session.site_blueprint()
	check_eq(ResourceSaver.save(kept, path), OK, "save")
	var loaded: BuildingBlueprint = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	DirAccess.remove_absolute(path)
	check_eq(_drawn(BlockPlan.from_blueprint(loaded)), shown, "after loading too")
	check_eq(loaded.calculate_base_cost(), kept.calculate_base_cost(), "for the same price")
	check_eq(session.plan.attachments[0]["finishes"]["post"], "bx_board_painted:paint_blue", "with its paint")
	check_true(session.undo(), "undo")
	check_eq(_drawn(session.plan), before, "and as before")


func test_houses_without_any_stay_as_they_are() -> void:
	var plan := _plan()
	var data := plan.to_dict()
	for key: String in [AttachmentRules.KEY, AttachmentRules.KEY_CENTS, AttachmentRules.KEY_GROUND]:
		check_false(data.has(key), "no key %s" % key)
	var compiled := plan.compile(&"plain")
	for key: String in [AttachmentRules.KEY, AttachmentRules.KEY_CENTS, AttachmentRules.KEY_GROUND]:
		check_false(compiled.blocks.has(key), "nor in the design: %s" % key)
	check_true(is_same(Site.settled(compiled, Transform3D(Basis.IDENTITY, Vector3(9, 3, 9))), compiled), "no place changes it")
	# Rows of a kind this build doesn't know stay and draw nothing.
	var before := _drawn(plan)
	data[AttachmentRules.KEY] = [{"id": 9, "type": "greenhouse", "host": {"kind": "wall", "sid": 1, "face": 0, "storey": 0, "length_m": 8.0, "along_m": 4.0, "anchor": "middle"},
		"width_m": 2.0, "depth_m": 2.0, "lift_m": 0.0, "params": {}, "finishes": {}}]
	var strange := BlockPlan.from_dict(data)
	check_eq(strange.attachments.size(), 1, "an unknown kind stays in the design")
	check_eq(_drawn(strange), before, "and draws nothing")


## Steps at one side of a porch: the way goes there, up, along the floor and to the door.
func test_the_way_to_the_door() -> void:
	_begin(func(_x: float, z: float) -> float: return 6.0 + z * 0.08)
	for side: String in ["front", "start", "end"]:
		var session := _session(_plan())
		_add(session, &"porch_covered")
		session.request_action(&"set_attachment", {"key": "lift_m", "value": 0.0})
		session.request_action(&"set_attachment", {"key": "connection_side", "value": side})
		var plan := session.plan
		plan.attachment_ground = AttachmentRules.make_ground(Rect2(-12, -14, 32, 32), func(_point: Vector2) -> float: return -0.8)
		plan.place_platforms()
		var blueprint := plan.compile(&"ways")
		var at := Transform3D(Basis(Vector3.UP, 0.7), Vector3(5, 6, 9))
		var rows := PlatformWays.rows(blueprint, at)
		check_eq(rows.size(), 1, "one platform")
		var door: Dictionary = rows[0]["doors"][0]
		check_true(door["open"], "%s: one gets to the door" % side)
		var way: PackedVector3Array = door["way"]
		var place := World.place(at, blueprint.footprint_centroid())
		check_almost(way[0].y, 6.0 - 0.8, 0.05, "%s: from the lawn" % side)
		check_almost(way[-1].y, door["y"], 0.001, "%s: to the floor at the door" % side)
		check_almost(Vector2(way[-1].x, way[-1].z).distance_to(door["at"]), 0.0, 0.01, "%s: and to the door" % side)
		check_eq(PlatformWays.to_door(blueprint, at, (door["at"] as Vector2) + Vector2(0.2, 0.1)).get("foot"), door["foot"], "found from near the door")
		check_almost((rows[0]["access"]["foot"] as Vector2).distance_to(Vector2(way[0].x, way[0].z)), 0.0, 0.7, "the landing")
		# Nothing in the way, and floor under every step of it.
		var rails: PackedVector2Array = rows[0]["rails"]
		check_true(rails.size() >= 6, "%s: rails" % side)
		for i in way.size() - 1:
			var a := Vector2(way[i].x, way[i].z)
			var b := Vector2(way[i + 1].x, way[i + 1].z)
			for k in range(0, rails.size(), 2):
				check_true(Geometry2D.segment_intersects_segment(a, b, rails[k], rails[k + 1]) == null, "%s: not through a rail" % side)
			for part: float in [0.1, 0.5, 0.9]:
				var here := way[i].lerp(way[i + 1], part)
				var stands := PlatformWays.floor_at(blueprint, at, Vector2(here.x, here.z))
				check_false(is_nan(stands), "%s: something to stand on" % side)
				check_almost(stands, here.y, 0.2, "%s: at the height of the way" % side)
		check_true(is_nan(PlatformWays.floor_at(blueprint, at, Vector2(80, 80))), "nothing out there")
		check_true(place.basis.is_equal_approx(at.basis), "turned with the house")
	check_eq(PlatformWays.rows(_plan().compile(&"bare"), Transform3D.IDENTITY), [] as Array[Dictionary], "a house without any")
	_end()


func test_built_on_a_slope() -> void:
	_begin(func(x: float, z: float) -> float: return 6.0 + z * 0.08 + 0.1 * sin(x * 0.7))
	var session := _session(_plan())
	_add(session, &"porch_covered")
	_add(session, &"deck_upper")
	var id := _build(session.blueprint(), Vector2(10, 10))
	check_true(id != &"", "it is built")
	if id == &"":
		_end()
		return
	check_false(_stands(id).attachment_ground.is_empty(), "it knows its ground")
	_check_grounded(id, "built")
	var first := _registry.get_instance(id).blueprint.to_dict()
	var built := _drawn(_stands(id))
	# Elsewhere the posts are other posts.
	check_eq(_build(null, Vector2(-22, -30), LiveLotQuote.KIND_RELOCATE, id), id, "moved")
	_check_grounded(id, "moved")
	check_true(CommandStack.undo(), "undo")
	check_eq(_registry.get_instance(id).blueprint.to_dict(), first, "back where it was")
	check_true(CommandStack.redo(), "redo")
	_check_grounded(id, "redone")
	var older := RelocateBuildingCommand.new(_registry, _registry.get_instance(id), {"transform": Transform3D(Basis.IDENTITY, Vector3(25, 0, -8))})
	check_true(CommandStack.commit(older), "the older move")
	check_true(CommandStack.undo() and CommandStack.undo(), "back to the first place")
	check_eq(_drawn(_stands(id)), built, "the same house")
	# Opened in the builder it is unchanged, and an edit costs what it says.
	var home := _registry.get_instance(id)
	var open := BlockSession.new()
	check_true(open.load_blueprint(home.blueprint, true), "opens")
	open.mode = &"edit"
	open.instance_id = id
	open.site = BlockLotSite.for_instance(home)
	open.mark_opened(home.blueprint)
	open.open_links()
	check_false(open.dirty, "looking is no change")
	# While it is dragged the posts already stand where they will end, also far from the house.
	var made: Array[int] = []
	var lawn := open.trial_attach(&"deck_raised", {"kind": &"ground", "point": Vector3(4, 0, -11)}, Rect2(2, -14, 4, 3), [], made)
	var deck := lawn.platform(made[0])
	check_true(not deck.is_empty(), "a deck out on the lawn")
	var posts: Array = deck["posts"]
	check_true(open.commit_attachment(lawn, made[0]), "put down")
	check_eq(open.plan.platform(made[0])["posts"].size(), posts.size(), "as many posts")
	for i in posts.size():
		check_almost(open.plan.platform(made[0])["posts"][i]["foot"], posts[i]["foot"], 0.011, "the preview had it right")
	check_true(open.undo(), "without it")
	# Taken away altogether and put back, it still stands on the same slope.
	var again := BlockSession.new()
	again.load_blueprint(_plan().compile(&"again"))
	again.site = open.site
	again.open_links()
	var first_posts: Array = _add(again, &"deck_upper")["posts"]
	check_true(again.undo() and again.plan.attachments.is_empty(), "gone")
	var second_posts: Array = _add(again, &"deck_upper")["posts"]
	check_eq(second_posts.map(func(post: Dictionary) -> float: return post["foot"]), first_posts.map(func(post: Dictionary) -> float: return post["foot"]), "the same posts")
	check_true(first_posts.any(func(post: Dictionary) -> bool: return absf(float(post["foot"])) > 0.05), "on ground that isn't level")
	open.select_attachment(int(open.plan.attachments[0]["id"]))
	check_true(open.request_action(&"set_attachment", {"key": "depth_m", "value": 3.0}), "a deeper porch")
	var asked := BlockLotSite.request(open, open.blueprint(), _registry)
	check_true((asked["blueprint"] as BuildingBlueprint).blocks.has(AttachmentRules.KEY_GROUND), "with its ground")
	check_eq(_build(asked["blueprint"], Vector2.ZERO, LiveLotQuote.KIND_REVISION, id), id, "applied")
	_check_grounded(id, "changed")
	check_eq(_drawn(_stands(id)), _drawn(open.plan), "what was shown was built")
	check_false(open.blueprint().blocks.has(AttachmentRules.KEY_GROUND), "the design for the library has no ground")
	_end()


# --- the ground under them (gate defect D1) -------------------------------------


## One in the middle of the front (0) or the back (2).
func _put(session: BlockSession, preset: StringName, face: int) -> void:
	var made: Array[int] = []
	var last := session.plan.cell_at(Vector2(4.1, 5.9))
	var trial := session.trial_attach(preset, {"kind": &"wall", "cell": Vector3i(last.x, 0, 0 if face == 0 else last.y), "dir": face, "point": Vector3(4, 1, 0 if face == 0 else 6)}, Rect2(), [], made)
	check_true(trial != null and session.commit_attachment(trial, made[0]), "%s put on side %d" % [preset, face])


## Share of the floors of a standing building that lies under the drawn lawn.
func _covered(id: StringName) -> float:
	var at := _world_of(id)
	var plan := _stands(id)
	var under := 0
	var all := 0
	for shape in plan.platforms():
		for piece in Layout.pieces(shape):
			var rect: Rect2 = piece["rect"]
			for i in 81:
				var point := rect.position + rect.size * Vector2(i % 9 + 0.5, i / 9 + 0.5) / 9.0
				var there := at * Vector3(point.x, Layout.tier_y(shape, piece["tier"]), point.y)
				all += 1
				if TerrainService.get_drawn_height_at(there.x, there.z) > there.y or Layout.ground_at(plan, point) > there.y - at.origin.y:
					under += 1
	return float(under) / maxi(all, 1)


func _heights() -> PackedFloat32Array:
	var side := _canvas.get_resolution()
	return _canvas.get_height_region(Rect2i(0, 0, side, side))


func _open(id: StringName) -> BlockSession:
	var home := _registry.get_instance(id)
	var open := BlockSession.new()
	check_true(open.load_blueprint(home.blueprint, true), "opens")
	open.mode = &"edit"
	open.instance_id = id
	open.site = BlockLotSite.for_instance(home)
	open.mark_opened(home.blueprint)
	open.open_links()
	return open


func test_no_floor_lies_under_the_lawn() -> void:
	for fall: float in [0.02, 0.05, -0.03, -0.08]:
		_begin(func(x: float, z: float) -> float: return 12.0 + z * fall + x * 0.01)
		for i in 6:
			var preset: StringName = [&"porch_open", &"porch_covered", &"porch_wrap", &"deck_patio", &"deck_raised", &"deck_stepped"][i]
			for face in 2:
				var session := _session(_plan())
				_put(session, preset, face * 2)
				check_eq(int(session.plan.platforms()[0]["dir"]), face * 2, "on that wall")
				var id := _build(session.blueprint(), Vector2(-60 + i * 24, -30 + face * 40))
				check_true(id != &"", "%s built" % preset)
				if id != &"":
					check_eq(_covered(id), 0.0, "%s on side %d at %.2f" % [preset, face * 2, fall])
		_end()


func test_the_old_ground_comes_back() -> void:
	_begin(func(x: float, z: float) -> float: return 9.0 - z * 0.06 + 0.2 * sin(x * 0.9))
	var wild := _heights()
	var bare := _plan()
	var plain := _build(bare.compile(&"bare"), Vector2(10, 10))
	var pad_only := _heights()
	var built := _registry.get_instance(plain).blueprint
	var session := _session(BlockPlan.from_dict(built.blocks))
	_add(session, &"porch_covered")
	var cents := EconomyManager.get_balance_cents()
	check_eq(_build(session.plan.compile(built.id), Vector2.ZERO, LiveLotQuote.KIND_REVISION, plain), plain, "a porch is added")
	var with_porch := _heights()
	var cost := cents - EconomyManager.get_balance_cents()
	check_true(with_porch != pad_only, "the lawn under it went down")
	check_eq(_covered(plain), 0.0, "and lies below the floor")
	for i in wild.size():
		if with_porch[i] > pad_only[i]:
			check_true(false, "nothing is filled")
			break
	var asked := {"kind": LiveLotQuote.KIND_REVISION, "blueprint": session.plan.compile(built.id), "building_id": plain,
		"registry": _registry, "terrain": TerrainService}
	check_true(LiveLotQuote.compute(asked)["is_noop"], "the same again is no change")
	check_true(CommandStack.undo(), "undo")
	check_true(_heights() == pad_only, "exactly the ground before")
	check_eq(EconomyManager.get_balance_cents(), cents, "and the money")
	check_true(CommandStack.redo() and _heights() == with_porch, "redo")
	check_eq(cents - EconomyManager.get_balance_cents(), cost, "for the same price")
	# Another porch in its place: only what is new costs digging.
	var wider := _session(_stands(plain))
	wider.select_attachment(int(wider.plan.attachments[0]["id"]))
	check_true(wider.request_action(&"set_attachment", {"key": "depth_m", "value": 3.5}), "deeper")
	check_eq(_build(wider.plan.compile(built.id), Vector2.ZERO, LiveLotQuote.KIND_REVISION, plain), plain, "applied")
	check_eq(_covered(plain), 0.0, "still free")
	# Taken away, moved away, bulldozed: the lawn is what it was.
	check_eq(_build(bare.compile(built.id), Vector2.ZERO, LiveLotQuote.KIND_REVISION, plain), plain, "without a porch")
	check_true(_heights() == pad_only, "the lawn is back")
	check_false(_registry.get_instance(plain).blueprint.blocks.has(Site.Grade.KEY), "nothing left to remember")
	check_true(CommandStack.undo(), "with it")
	check_eq(_build(null, Vector2(-40, -30), LiveLotQuote.KIND_RELOCATE, plain), plain, "moved")
	check_eq(_covered(plain), 0.0, "free at the new place")
	var moved := _heights()
	for i in wild.size():
		var spot := _canvas.pixel_to_world(i % _canvas.get_resolution(), i / _canvas.get_resolution())
		if spot.x > -15.0 and moved[i] != pad_only[i]:
			check_true(false, "the old place is as before the porch")
			break
	check_true(CommandStack.undo(), "back")
	var standing := _heights()
	check_true(CommandStack.commit(BuildingProperty.demolish(_registry, _registry.get_instance(plain))), "bulldozed")
	check_true(_heights() == pad_only, "the pad stays, the cut goes")
	check_true(CommandStack.undo() and _heights() == standing and _registry.has(plain), "undone")
	_end()


func test_levelling_is_in_the_quote_and_the_preview() -> void:
	_begin(func(_x: float, z: float) -> float: return 9.0 - z * 0.05)
	var id := _build(_plan().compile(&"home"), Vector2(10, 10))
	var before := _heights()
	var open := _open(id)
	check_true(open.plan.grade == null, "nothing to level yet")
	var made: Array[int] = []
	var trial := open.trial_attach(&"porch_open", {"kind": &"wall", "cell": Vector3i(0, 0, 0), "dir": 0, "point": Vector3(4, 1, 0)}, Rect2(), [], made)
	check_true(trial != null and trial.grade != null and not trial.grade.is_flat(), "the drag shows it")
	check_true(_heights() == before, "without touching the ground")
	_add(open, &"porch_open")
	var asked := BlockLotSite.request(open, open.blueprint(), _registry)
	var quote := LiveLotQuote.compute(asked)
	check_true(int(quote["platform_cents"]) > 0, "it has a price")
	check_eq(int(quote["grading_cents"]), int(quote["platform_cents"]), "the pad itself is level already")
	check_true((quote["items"] as Array).any(func(item: Dictionary) -> bool: return item["id"] == LiveLotQuote.ITEM_SITE_GRADING and int(item["cents"]) == int(quote["grading_cents"])), "as site grading")
	check_true((quote["settled_blueprint"] as BuildingBlueprint).blocks[AttachmentRules.KEY_GROUND] == open.plan.attachment_ground, "the builder stands on the same ground")
	var shown := open.plan.grade.heights.duplicate()
	var place := open.plan.grade.place as Site.Grade.Place
	check_true(CommandStack.commit(ApplyLotEditCommand.prepare(asked)), "applied")
	check_true(_canvas.get_height_region(place.rect) == shown, "the ground is what the builder showed")
	check_false(_open(id).dirty, "opened again it is unchanged")
	check_true(_open(id).plan.grade == null, "and asks for nothing")
	# Flat ground: nothing to level, nothing to pay.
	_end()
	_begin()
	var flat := _session(_plan())
	_add(flat, &"porch_open")
	var level := LiveLotQuote.compute({"kind": LiveLotQuote.KIND_NEW, "blueprint": flat.blueprint(), "anchor": Vector2.ZERO, "registry": _registry, "terrain": TerrainService})
	check_eq([int(level["platform_cents"]), int(level["grading_cents"])], [0, 0], "level ground costs nothing")
	_end()


func test_a_high_cut_gets_an_edge() -> void:
	_begin(func(_x: float, z: float) -> float: return 20.0 - z * 0.14)
	var session := _session(_plan())
	_put(session, &"deck_raised", 0)
	var id := _build(session.blueprint(), Vector2(0, 0))
	check_true(id != &"", "built")
	var plan := _stands(id)
	var edges := Site.Grade.bank_edges(plan)
	check_true(edges.size() > 4, "a stone edge holds the slope")
	var floor_rect: Rect2 = plan.platforms()[0]["rects"][0]
	for edge in edges:
		var a: Vector2 = edge["a"]
		check_true(maxf(edge["top_a"], edge["top_b"]) - float(edge["low"]) > 0.1 and float(edge["area"]) > 0.0, "a step in the ground at %s" % a)
	check_true(edges.any(func(edge: Dictionary) -> bool: return floor_rect.grow(1.0).has_point(edge["a"])), "right beside it")
	var strays := edges.filter(func(edge: Dictionary) -> bool: return not floor_rect.grow_individual(1.1, 5.5, 1.1, 0.1).has_point(edge["a"]))
	check_eq(strays, [], "none where the lawn goes on")
	var access: Dictionary = plan.platforms()[0]["access"]
	check_true(access.has("edge"), "it has a way out")
	var way := Layout.edge_point(access["edge"], access["at"], -1.2)
	check_false((plan.attachment_ground[Site.Grade.BANK] as Array).any(func(row: Array) -> bool: return Rect2(row[0], row[1], 0.5, 0.5).has_point(way)), "the way from the steps stays open")
	var gentle := _session(_plan())
	_add(gentle, &"deck_raised")
	_end()
	_begin(func(_x: float, z: float) -> float: return 20.0 - z * 0.02)
	var other := _build(gentle.blueprint(), Vector2(0, 0))
	check_eq(Site.Grade.bank_edges(_stands(other)), [] as Array[Dictionary], "a low one is only lawn")
	_end()


func test_levelling_stops_at_what_is_not_ours() -> void:
	var hill := func(_x: float, z: float) -> float: return 20.0 - z * 0.06
	var at := Transform3D(Basis.IDENTITY, Vector3(0, 20, 0))
	var session := _session(_plan())
	_put(session, &"deck_raised", 0)
	var blueprint := session.blueprint()
	var ask := func(more: Dictionary) -> Array:
		var around := {"terrain": TerrainService}
		around.merge(more)
		return Site.graded(blueprint, at, around)["issues"]
	# The house stands from z -3 to 3, the deck reaches to z -6.
	_begin(hill)
	check_eq(ask.call({}).size(), 0, "free all round")
	check_eq(ask.call({"lot": PackedVector2Array([Vector2(-15, -14), Vector2(15, -14), Vector2(15, 15), Vector2(-15, 15)])}).size(), 0, "a lot with room")
	var tight: Array = ask.call({"lot": PackedVector2Array([Vector2(-15, -6.3), Vector2(15, -6.3), Vector2(15, 15), Vector2(-15, 15)])})
	check_eq(tight.size(), 1, "the lot line is too near")
	if tight.size() == 1:
		check_eq([tight[0]["code"], tight[0]["severity"]], [&"ground_cut", &"blocking"], "refused")
		check_true(str(tight[0]["reason"]).contains("lot line"), "with the reason")
	var neighbour := _build(_plan().compile(&"next"), Vector2(0, -9.8))
	check_true(neighbour != &"", "a house behind it")
	var beside: Array = ask.call({})
	check_true(beside.size() == 1 and str(beside[0]["reason"]).contains("building"), "too near the neighbour")
	check_eq(ask.call({"ignore": [neighbour]}).size(), 0, "unless that one goes")
	_end()
	for surface: StringName in [&"", PathSurfaces.BRICK]:
		_begin(hill)
		if surface == &"":
			var a := _network.add_node(Vector3(-40, 22, -13.0))
			var b := _network.add_node(Vector3(40, 22, -13.0))
			_network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(&"street"))
		else:
			var stroke := PathPlan.stroke(_network, {"grips": PackedVector2Array([Vector2(-30, -7.2), Vector2(30, -7.2)]), "surface": surface, "width": 1.4, "curved": false})
			check_true(stroke["ok"] and CommandStack.commit(RoadCommand.new(_network, stroke)), "a path passes by")
		var stopped: Array = ask.call({})
		check_true(stopped.size() == 1 and str(stopped[0]["reason"]).contains("street" if surface == &"" else "path"), "stopped by %s: %s" % [surface, stopped])
		_end()


func test_standing_houses_keep_their_ground() -> void:
	_begin(func(_x: float, z: float) -> float: return 9.0 - z * 0.05)
	var session := _session(_plan())
	_add(session, &"porch_open")
	var id := _build(session.blueprint(), Vector2(10, 10))
	# As a save from before: the porch under the lawn, no record of any levelling.
	var home := _registry.get_instance(id)
	var record := Site.Grade.record_of(home.blueprint)
	check_false(record.is_empty(), "a new one remembers the ground")
	Site.Grade.write(TerrainService, record, {}, home.get_footprint_world())
	var old := home.blueprint.duplicate_blueprint()
	old.blocks.erase(Site.Grade.KEY)
	var plan := BlockPlan.from_dict(old.blocks)
	Site.sample(plan, _world_of(id))
	old = plan.compile(old.id)
	check_true(_registry.replace_blueprint(id, old, home.transform), "the older save")
	CommandStack.clear()
	var before := _heights()
	check_true(_covered(id) > 0.2, "its floor is buried")
	var open := _open(id)
	check_false(open.dirty, "looking changes nothing")
	check_true(open.plan.grade == null, "nor levels anything")
	check_true(LiveLotQuote.compute(BlockLotSite.request(open, open.blueprint(), _registry))["is_noop"], "nothing to pay")
	# Painting it is no reason to dig.
	open.plan.paint = &"paint_blue"
	var painted := open.plan.compile(old.id)
	check_eq(int(LiveLotQuote.compute({"kind": LiveLotQuote.KIND_REVISION, "blueprint": painted, "building_id": id, "registry": _registry, "terrain": TerrainService})["platform_cents"]), 0, "paint only")
	check_true(_heights() == before, "the same lawn")
	# Changed and changed back is no change.
	open = _open(id)
	open.select_attachment(int(open.plan.attachments[0]["id"]))
	var deep := float(open.plan.attachments[0]["depth_m"])
	check_true(open.request_action(&"set_attachment", {"key": "depth_m", "value": deep + 1.0}) and open.plan.grade != null, "deeper")
	check_true(open.request_action(&"set_attachment", {"key": "depth_m", "value": deep}) and open.plan.grade == null, "and back")
	check_false(open.dirty, "as it stands")
	# Changing the porch itself is.
	open.select_attachment(int(open.plan.attachments[0]["id"]))
	check_true(open.request_action(&"set_attachment", {"key": "depth_m", "value": 2.5}), "a deeper porch")
	check_eq(_build(open.plan.compile(old.id), Vector2.ZERO, LiveLotQuote.KIND_REVISION, id), id, "applied")
	check_eq(_covered(id), 0.0, "now it is free")
	check_true(CommandStack.undo() and _heights() == before, "undone")
	_end()


func test_the_stair_head_leaves_the_rooftop_deck_free() -> void:
	for family: StringName in [&"commercial", &"industrial", &"contemporary"]:
		var session := _session(_plan(2, Vector2(12, 9), family, &"parapet"))
		var cell := session.plan.cell_at(Vector2(6, 5))
		var made: Array[int] = []
		var trial := session.trial_attach(&"deck_roof", {"kind": &"block", "cell": Vector3i(cell.x, 1, cell.y), "dir": BlockPlan.DIR_UP, "point": Vector3(6, 6, 6.2)}, Rect2(), [], made)
		if trial == null or made.is_empty():
			check_true(false, "%s: a rooftop deck" % family)
			continue
		check_true(session.commit_attachment(trial, made[0]), "put down")
		var shape := session.plan.platform(made[0])
		var access: Dictionary = shape["access"]
		check_true(access.has("house") and access.has("beside"), "the stair head stands beside it")
		var deck: Rect2 = shape["rects"][0]
		check_false(deck.intersects(access["house"]), "not on the floor")
		check_true(Rect2(0, 0, 12, 9).encloses(access["house"]), "but on the roof")
		var middle := (float(access["from"]) + float(access["to"])) * 0.5
		check_false((shape["rails"] as Array).any(func(rail: Dictionary) -> bool:
			return rail["edge"] == access["beside"] and float(rail["from"]) < middle and float(rail["to"]) > middle), "its door is not behind the rail")
		# What the style puts on a roof made room.
		var roofs := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledRoofs.gd")
		var before := _Boxes.new()
		var after := _Boxes.new()
		var look := {"family": family, "wall": &"brick", "trim": &"trim", "frame": &"trim", "accent": &"trim"}
		roofs.add_plant(before, Vector3(6, 6, 4.5), Vector2(12, 9), look, [] as Array[Rect2])
		roofs.add_plant(after, Vector3(6, 6, 4.5), Vector2(12, 9), look, roofs.decked(session.plan, 1, Vector2(6, 4.5)))
		check_true(before.rects.any(func(rect: Rect2) -> bool: return rect.intersects(deck)), "%s: something stood there" % family)
		check_false(after.rects.any(func(rect: Rect2) -> bool: return rect.intersects(deck) or rect.intersects(access["house"])), "%s: now nothing does" % family)


class _Boxes:
	extends RefCounted
	var rects: Array[Rect2] = []

	func box(frame: Transform3D, at: Vector3, size: Vector3, _key: StringName, _whole := false) -> void:
		var middle := frame * at
		rects.append(Rect2(Vector2(middle.x - size.x * 0.5, middle.z - size.z * 0.5), Vector2(size.x, size.z)))


func test_boards_stand_on_posts() -> void:
	check_eq(Mesher.upright(&"bx_board_painted"), &"bx_board_painted:turn", "painted")
	check_eq(Mesher.upright(&"bx_board_cedar:turn:aa3322"), &"bx_board_cedar:turn:aa3322", "as it was")
	check_eq(Mesher.upright(&"bx_brick"), &"bx_brick", "brick stays level")
	var session := _session(_plan())
	var shape := _add(session, &"porch_covered")
	var sink := _Keys.new()
	Mesher.draw(shape, sink, Vector2.ZERO)
	check_true(sink.count > 4, "posts and newels")
	check_true(sink.tall.keys().all(func(key: StringName) -> bool: return not String(key).begins_with("bx_board") or String(key).contains(":turn")), "no joints across: %s" % [sink.tall.keys()])


class _Keys:
	extends RefCounted
	var tall: Dictionary = {}
	var count := 0

	func box(_frame: Transform3D, _at: Vector3, size: Vector3, key: StringName, _whole := false) -> void:
		if size.y > maxf(size.x, size.z) * 2.0:
			tall[key] = true
			count += 1

	func tri(_a: Vector3, _b: Vector3, _c: Vector3, _normal: Vector3, _key: StringName) -> void:
		pass

	func quad(_a: Vector3, _b: Vector3, _c: Vector3, _d: Vector3, _normal: Vector3, _key: StringName) -> void:
		pass


func test_an_automatic_door_opens_onto_the_porch() -> void:
	_begin()
	var session := _session(_plan())
	var garden := _add(session, &"deck_raised")
	var id := _build(session.blueprint(), Vector2(0, 0))
	check_true(id != &"", "built")
	var at := _world_of(id)
	var access: Dictionary = garden["access"]
	check_true(access.has("edge"), "the deck has steps")
	var way := Vector2(BlockPlan.DIRS[int(access["edge"]["dir"])])
	var foot := Layout.edge_point(access["edge"], access["at"]) + way * float(access.get("run_m", 0.0))
	var to := at * Vector3(foot.x, 0, foot.y)
	var from := at * Vector3(foot.x + way.x * 8.0, 0, foot.y + way.y * 8.0)
	var stroke := PathPlan.stroke(_network, {"grips": PackedVector2Array([Vector2(from.x, from.z), Vector2(to.x, to.z)]), "surface": PathSurfaces.BRICK, "width": 1.4, "curved": false})
	check_true(stroke["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(_network, stroke))), "a path to the steps")
	var plan := _stands(id)
	var linked := plan.links.filter(func(row: Dictionary) -> bool: return row["kind"] in ["door", "double", "arch"])
	check_eq(linked.size(), 1, "the path has its door")
	if linked.size() == 1:
		var shape := plan.platforms()[0]
		check_true((shape["doors"] as Array).any(func(door: Dictionary) -> bool: return door["linked"]), "behind the deck")
		check_true(shape["access"].has("edge"), "and the steps are still there")
		_check_open(shape, "with a path")
		check_eq(int(plan.links[0]["host"]["face"]) if plan.links[0].has("host") else int(shape["dir"]), int(shape["dir"]), "on that wall")
	_end()


func test_it_has_to_fit_the_lot() -> void:
	_begin()
	var session := _session(_plan())
	_add(session, &"porch_covered")
	var blueprint := session.blueprint()
	var at := Transform3D(Basis.IDENTITY, Vector3(0, 0, 0))
	var wide := PackedVector2Array([Vector2(-10, -12), Vector2(10, -12), Vector2(10, 10), Vector2(-10, 10)])
	check_eq(Site.lot_issues(blueprint, at, wide), [] as Array[Dictionary], "room for all")
	var tight := PackedVector2Array([Vector2(-10, -4), Vector2(10, -4), Vector2(10, 10), Vector2(-10, 10)])
	var issues := Site.lot_issues(blueprint, at, tight)
	check_eq(issues.size(), 1, "one issue for the porch")
	if issues.size() == 1:
		check_eq([issues[0]["code"], issues[0]["severity"]], [&"attachment_fit", &"blocking"], "past the lot line")
		check_true(float(issues[0]["past_m"]) > 0.5, "and by how much")
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var lot := ZoneParcel.new()
	lot.id = &"lot_bm71"
	lot.assign_polygon(tight)
	manager.insert_parcel_at(0, lot)
	var asked := {"kind": LiveLotQuote.KIND_NEW, "blueprint": blueprint, "anchor": Vector2.ZERO, "rotation": 0.0, "snap": false,
		"registry": _registry, "terrain": TerrainService, "parcel_id": lot.id}
	var quote := LiveLotQuote.compute(asked)
	check_true((quote["blocking"] as Array).any(func(issue: Dictionary) -> bool: return issue["code"] == &"attachment_fit"), "the quote says it")
	check_false(CommandStack.commit(ApplyLotEditCommand.prepare(asked)), "and it isn't built")
	asked["boundary"] = {"polygon": wide, "kind": &"reshape", "acknowledged": [] as Array[StringName]}
	manager.free()
	_end()


func test_a_studio_design_brings_its_porch_into_the_block_copy() -> void:
	var studio := _plan().compile(&"studio_bm71")
	studio.blocks = {}
	var record := func(kind: String, point: Array, width: float, depth: float, lift: float) -> Dictionary:
		return {"placement_id": "p_" + kind, "descriptor_id": kind, "anchor": {"kind": "wall", "point": point}, "size": {"width": width, "depth": depth},
			"elevation_offset": lift, "params": {"rail_infill": "glass"}, "slots": {"deck": "timber"}, "span": {}}
	studio.authoring = {"version": 1, "stories": [
		{"features": {"details": [record.call("porch", [4.0, 0.0], 3.0, 2.0, 0.4), record.call("cornice", [1.0, 0.0], 1.0, 0.3, 0.0)]}},
		{"features": {"details": [record.call("balcony", [4.0, 6.0], 2.4, 1.0, 0.0)]}}], "features": {}, "options": {}}
	var before := studio.to_dict()
	var session := BlockSession.new()
	check_true(session.load_blueprint(studio), "opens as blocks")
	check_eq(session.plan.attachments.map(func(row: Dictionary) -> String: return row["type"]), ["porch", "balcony"], "with its porch and balcony")
	for shape in session.plan.platforms():
		check_eq([shape["status"], str(Rules.param(shape["row"], "rail_infill"))], [&"ok", "glass"], "%s stands as chosen" % shape["label"])
	check_eq(session.plan.platforms().map(func(shape: Dictionary) -> Array: return [shape["dir"], shape["level"]]), [[0, 0], [2, 1]], "on their walls")
	check_true(session.build_status(session.site_blueprint())["ok"] or session.standalone, "and can be built")
	check_eq(studio.to_dict(), before, "the design itself is as it was")
