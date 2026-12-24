extends "res://tests/TestCase.gd"
## BM8.1: trellises, the surfaces plants grow on, and plants as part of a building.

const Trellises := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")
const Handles := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformHandles.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Site := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const Service := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinkService.gd")
const LAWN := {"kind": &"ground", "point": Vector3(4, 0, -5)}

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


func _add(session: BlockSession, preset: StringName, near: Dictionary = {}) -> Dictionary:
	var payload := {"preset": preset}
	payload.merge(near)
	check_true(session.request_action(&"add_attachment", payload), "add %s" % preset)
	return session.plan.platform(session.selected_attachment)



# --- trellises -----------------------------------------------------------------


func _codes(shape: Dictionary) -> Array:
	return (shape["issues"] as Array).map(func(issue: Dictionary) -> String: return String(issue["code"]))


## Put one where a click on `hit` puts it.
func _click(session: BlockSession, preset: StringName, hit: Dictionary) -> Dictionary:
	var made: Array[int] = []
	var why: Array = []
	var trial := session.trial_attach(preset, hit, Rect2(), why, made)
	check_true(trial != null and session.commit_attachment(trial, made[0], why), "click %s: %s" % [preset, why])
	return session.plan.platform(session.selected_attachment)


func _drag(session: BlockSession, id: int, edit: String, metres: float) -> Dictionary:
	var why: Array = []
	var trial := session.trial_platform(Handles.settled(session.plan.platform(id), {"id": id, "edit": edit, "step": 0.5, "metres": metres}), why)
	check_true(trial != null and session.commit_attachment(trial, id), "%s: %s" % [edit, why])
	return session.plan.platform(id)


func _surface(session: BlockSession, key: String) -> Dictionary:
	return GrowthSurfaces.find(session.plan.surfaces(), key)


## The wall as clicked in the middle of a face: its hit in plan metres.
func _wall_hit(session: BlockSession, dir: int, s: float, y: float = 1.0) -> Dictionary:
	var frame := session.plan.frame_of(1)
	var line := Trellises.Platforms.wall_line(frame, dir)
	var spot := Vector2(s, line) if dir % 2 == 0 else Vector2(line, s)
	var cell := session.plan.cell_at(spot - Vector2(BlockPlan.DIRS[dir]) * 0.2)
	return {"kind": &"block", "cell": Vector3i(cell.x, 0 if y < 3.0 else 1, cell.y), "dir": dir, "point": Vector3(spot.x, y, spot.y)}


func test_every_preset_stands_and_costs() -> void:
	for preset in Trellises.PRESETS:
		var session := _session(_plan())
		var bare := session.plan.compile(&"draft").calculate_base_cost()
		var drawn := BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_faces().size()
		var shape := _add(session, preset["id"])
		check_eq(shape["type"], "trellis", "%s is one" % preset["id"])
		check_true(shape["status"] in [AttachmentRules.OK, AttachmentRules.MOVED], "%s stands" % preset["id"])
		check_true((shape["laths"] as PackedVector2Array).size() > 8, "with laths")
		for at in shape["laths"] as PackedVector2Array:
			check_true(Rect2(Vector2.ZERO, shape["size"]).grow(0.001).has_point(at), "inside its frame")
		check_true(session.site_blueprint().validate(), "it can be built")
		check_eq(session.plan.compile(&"draft").calculate_base_cost() - bare, int(shape["cents"]), "and costs what the card says")
		check_true(int(shape["cents"]) > 0, "which is something")
		check_true(BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_faces().size() > drawn, "it is drawn")
		var info: Dictionary = session.get_snapshot()["attachment"]
		check_eq([info["type"], info["preset"]], ["trellis", preset["id"]], "the HUD knows it")
		check_eq((info["slots"] as Array).size(), 2, "two finishes")
		check_true(session.undo() and session.plan.attachments.is_empty(), "one undo takes it away")


func test_every_property_and_finish() -> void:
	var session := _session(_plan())
	var id: int = _click(session, &"trellis_free", LAWN)["id"]
	var before := session.plan.to_dict()
	var changes: Array = [["width_m", 3.0], ["height_m", 1.5], ["lift_m", 0.4], ["turn_deg", 60.0], ["pattern", "diagonal"], ["spacing_m", 0.3], ["top", "arch"]]
	for change: Array in changes:
		check_true(session.request_action(&"set_attachment", {"key": change[0], "value": change[1]}), "set %s" % change[0])
		var found := (session.get_snapshot()["attachment"]["properties"] as Array).filter(func(row: Dictionary) -> bool: return row["id"] == change[0])
		check_eq(found.size(), 1, "one row for %s" % change[0])
		check_true(found[0]["value"] == change[1] or absf(float(found[0]["value"]) - float(change[1])) < 0.01, "%s reads back" % change[0])
	var shape := session.plan.platform(id)
	check_almost(shape["size"].x, 3.0, 0.001, "wide")
	check_almost(shape["size"].y, 1.5, 0.001, "high")
	check_almost(rad_to_deg((shape["out"] as Vector3).signed_angle_to(Vector3.FORWARD, Vector3.UP)), 60.0, 0.01, "turned")
	for i in changes.size():
		session.undo()
	check_eq(session.plan.to_dict(), before, "undone")
	for key: StringName in Trellises.Lattice.ids():
		check_true(session.request_action(&"set_attachment_finish", {"slot": "infill", "value": key}), "finish %s" % key)
	check_false(session.request_action(&"set_attachment_finish", {"slot": "infill", "value": "bx_glass"}), "no glass laths")


func test_openings_are_left_out_and_follow_the_window() -> void:
	var session := _session(_plan(2, Vector2(8, 6), &""))
	var dir := session.plan.auto_door().w
	var door := {}
	var wall := _surface(session, "wall:1:%d" % dir)
	for gap: Dictionary in wall["clear"]:
		if gap["kind"] == &"door":
			door = gap
	check_false(door.is_empty(), "the front wall knows its door")
	check_true((wall["clear"] as Array).any(func(gap: Dictionary) -> bool: return gap["kind"] == &"window"), "and its windows")
	var middle := (door["points"][0] + door["points"][2]) * 0.5 as Vector2
	check_false(GrowthSurfaces.is_clear(wall, middle), "nothing grows on the door")
	# A trellis over the whole wall has the same places left out.
	var free := (session.plan.trellises() as Array).size()
	var why: Array = []
	var over: Vector3 = GrowthSurfaces.at(wall, middle)
	check_eq(session.trial_attach(&"trellis_wall", _wall_hit(session, dir, over.x if dir % 2 == 0 else over.z), Rect2(), why), null, "none over the door")
	check_eq([why.size(), free], [1, 0], "and it says why")
	var id: int = _click(session, &"trellis_wall", _wall_hit(session, dir, 0.1))["id"]
	var slim: float = session.plan.platform(id)["size"].x
	check_true(session.request_action(&"set_attachment", {"id": id, "values": {"width_m": 8.0, "height_m": 4.0}}), "as wide as the wall")
	var shape := session.plan.platform(id)
	check_true(slim < 1.8 and slim > 0.39, "between the corner and the first window")
	check_eq([shape["dir"], shape["size"]], [dir, Vector2(8, 4)], "over the whole wall")
	var row := _surface(session, "trellis:%d" % id)
	var there := GrowthSurfaces.uv_of(row, GrowthSurfaces.at(wall, middle))
	check_false(GrowthSurfaces.is_clear(row, there), "nor before it")
	var laths: PackedVector2Array = shape["laths"]
	for i in range(0, laths.size(), 2):
		check_false(Geometry2D.is_point_in_polygon((laths[i] + laths[i + 1]) * 0.5, PackedVector2Array(row["holes"][0])), "no lath crosses an opening")
	# Without windows there is more to grow on, and the stamp says so.
	var stamp: int = row["stamp"]
	var bay := Vector3i(-1, 0, 0)
	for cell: Vector3i in session.plan.cells.keys():
		if cell.y == 0 and session.plan.shows_wall(cell, dir) and cell.x != session.plan.auto_door().x:
			bay = cell
	check_true(session._choose_at(bay, dir, &"detail", &"blank"), "a window less")
	check_true(_surface(session, "trellis:%d" % id)["stamp"] != stamp, "changes the lattice")
	session.undo()
	check_eq(_surface(session, "trellis:%d" % id)["stamp"], stamp, "and undo gives the same back")
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	var after := _surface(session, "wall:1:%d" % dir)
	check_true(after["stamp"] != wall["stamp"], "a porch changes the wall behind it")


func test_on_a_porch() -> void:
	var session := _session(_plan())
	var porch := _add(session, &"porch_covered")
	var front: Rect2 = porch["rects"][0]
	var out := Vector2(BlockPlan.DIRS[porch["dir"]])
	var at := front.get_center() + out * front.size * 0.5 + out.orthogonal() * 1.6
	var shape := _click(session, &"trellis_wall", {"kind": &"ground", "point": Vector3(at.x, 0, at.y), "platform": porch["id"]})
	check_eq([shape["row"]["host"]["kind"], int(shape["row"]["host"]["sid"])], [AttachmentRules.ATTACHMENT, porch["id"]], "it belongs to the porch")
	check_true(absf(float(shape["y"]) + (shape["size"] as Vector2).y - float(porch["eaves"])) < 0.02, "up to the roof")
	var id: int = shape["id"]
	var steps: Dictionary = porch["access"]
	if steps.has("area"):
		check_false((steps["area"] as Rect2).grow(-0.05).has_point(Vector2((shape["frame"] as Transform3D).origin.x, (shape["frame"] as Transform3D).origin.z)), "not across the steps")
	# Extend the porch: it keeps its place on the front edge.
	check_true(session.request_action(&"set_attachment", {"id": porch["id"], "key": "depth_m", "value": float(porch["depth"]) + 1.0}), "a deeper porch")
	var moved := session.plan.platform(id)
	check_almost(((moved["frame"] as Transform3D).origin - (shape["frame"] as Transform3D).origin).length(), 1.0, 0.02, "the trellis goes with it")
	check_eq(moved["row"]["host"]["sid"], porch["id"], "same host")
	# Without the porch it waits, and undo brings it back as it was.
	var before := session.plan.to_dict()
	check_true(session.request_action(&"remove_attachment", {"id": porch["id"]}), "the porch goes")
	var lost := session.plan.platform(id)
	check_eq([lost["status"], _codes(lost)], [AttachmentRules.LOST, ["attachment_lost"]], "the trellis is lost")
	check_true(_surface(session, "trellis:%d" % id).is_empty(), "nothing grows on it")
	check_true(session.plan.compile(&"draft").validate(), "the plan still opens")
	check_true(session.undo(), "undo")
	check_eq(session.plan.to_dict(), before, "all of it is back")
	check_eq(session.plan.platform(id)["frame"], moved["frame"], "in its place")
	session.redo()
	session.request_action(&"select_attachment", {"value": id})
	session.request_action(&"select_mass", {"value": 1})
	check_true(session.request_action(&"move_attachment", {"id": id, "rehost": true}), "or it goes somewhere else")
	check_true(session.plan.platform(id)["status"] != AttachmentRules.LOST, "and stands again")


func test_handles_in_the_garden() -> void:
	var session := _session(_plan())
	var shape := _click(session, &"trellis_free", LAWN)
	var id: int = shape["id"]
	var kinds := Handles.of_shape(session.plan, shape).map(func(handle: Dictionary) -> String: return handle["edit"])
	for edit: String in ["start", "end", "height", "turn"]:
		check_true(edit in kinds, "a grip for %s" % edit)
	var wide: float = shape["size"].x
	var other_end: Vector3 = (shape["frame"] as Transform3D) * Vector3(0, 0, 0)
	shape = _drag(session, id, "end", 1.0)
	check_almost(shape["size"].x, wide + 1.0, 0.01, "wider")
	check_almost(other_end.distance_to((shape["frame"] as Transform3D) * Vector3.ZERO), 0.0, 0.02, "the other end stays")
	var tall: float = shape["size"].y
	check_almost(_drag(session, id, "height", 0.5)["size"].y, tall + 0.5, 0.01, "higher")
	var out: Vector3 = session.plan.platform(id)["out"]
	check_true(_drag(session, id, "turn", 1.0)["out"].distance_to(out) > 0.1, "turned")
	check_true(session.request_action(&"remove_attachment"), "removed")
	check_true(session.plan.attachments.is_empty(), "gone")
	for i in 5:
		session.undo()
	check_true(session.plan.attachments.is_empty(), "five undos")
	check_false(session.undo(), "and no more")


func test_beside_a_fence_and_in_the_way() -> void:
	var session := _session(_plan())
	var hit := {"kind": &"ground", "point": Vector3(3, 0, -7.6), "fences": [[Vector2(-2, -9), Vector2(8, -7)]]}
	var shape := _click(session, &"trellis_free", hit)
	check_almost(absf((shape["along"] as Vector3).dot(Vector3(10, 0, 2).normalized())), 1.0, 0.001, "along the fence")
	var middle: Vector3 = (shape["frame"] as Transform3D) * Vector3((shape["size"] as Vector2).x * 0.5, 0, 0)
	var on := Geometry2D.get_closest_point_to_segment(Vector2(middle.x, middle.z), Vector2(-2, -9), Vector2(8, -7))
	check_almost(on.distance_to(Vector2(middle.x, middle.z)), 0.15, 0.02, "right beside it")
	session = _session(_plan())
	var way: Vector4i = session.plan.auto_door()
	var door := session.plan.rect_of(way.x, way.z).get_center() + Vector2(BlockPlan.DIRS[way.w]) * (session.plan.rect_of(way.x, way.z).size * 0.5 + Vector2(0.6, 0.6))
	var blocked := _click(session, &"trellis_free", {"kind": &"ground", "point": Vector3(door.x, 0, door.y)})
	check_true("blocked_access" in _codes(blocked), "it says that it closes the door")
	check_false(Trellises.Platforms.is_mine(blocked["row"]), "and is no platform")


func test_copy_and_mirror() -> void:
	var session := _session(_plan())
	var shape := _click(session, &"trellis_wall", _wall_hit(session, 2, 4.0))
	var id: int = shape["id"]
	var why: Array = []
	check_true(session.trial_climber(&"add_climber", {"species": "clematis"}, why) != null, "why not: %s" % [why])
	check_true(session.request_action(&"add_climber", {"species": "clematis"}), "a plant on it")
	check_true(session.request_action(&"move_climber", {"id": session.plan.climbers[0]["id"], "along": -0.5}), "to one side")
	var root := _plant_spot(session, 0)
	session.request_action(&"select_mass", {"value": 1})
	check_true(session.request_action(&"mirror", {"axis": "x"}), "mirrored")
	var other := session.plan.platform(id)
	var there := _plant_spot(session, 0)
	check_eq(other["size"], shape["size"], "the same trellis")
	check_almost(root.x + there.x, 8.0, 0.02, "the plant on the other side")
	check_almost(root.z, there.z, 0.02, "of the same wall")
	session.undo()
	session.request_action(&"select_mass", {"value": 1})
	check_true(session.request_action(&"duplicate_mass"), "a copy of the part")
	check_eq([session.plan.attachments.size(), session.plan.climbers.size()], [2, 2], "takes both along")
	check_eq(int(session.plan.climbers[1]["host"]["sid"]), int(session.plan.attachments[1]["id"]), "the new plant is on the new trellis")
	var ids := {}
	for row: Dictionary in session.plan.attachments + session.plan.climbers + session.plan.masses:
		ids[int(row["id"])] = true
	check_eq(ids.size(), 6, "all with their own number")


func _plant_spot(session: BlockSession, index: int) -> Vector3:
	var plant := session.plan.plants()[index]
	check_true(plant["spot"]["status"] != ClimberRules.LOST, "the plant has a place")
	return GrowthSurfaces.at(plant["spot"]["surface"], plant["spot"]["root_m"])


# --- growth surfaces -----------------------------------------------------------


func test_surfaces_are_true() -> void:
	var session := _session(_plan())
	var porch := _add(session, &"porch_covered")
	session.request_action(&"set_attachment", {"key": "cover", "value": "pergola"})
	porch = session.plan.platform(porch["id"])
	_click(session, &"trellis_free", {"kind": &"ground", "point": Vector3(-4, 0, 3)})
	var kinds := {}
	for row in session.plan.surfaces():
		kinds[row["kind"]] = true
		var basis := Basis(row["along"], row["up"], row["out"])
		check_true(basis.is_equal_approx(basis.orthonormalized()) and basis.determinant() > 0.99, "%s is right-handed" % row["key"])
		for panel: Dictionary in row["panels"]:
			check_true((panel["frame"] as Transform3D).basis.determinant() > 0.99, "%s: so is each side" % row["key"])
		var uv: Vector2 = (row["size"] as Vector2) * Vector2(0.3, 0.7)
		check_true(GrowthSurfaces.uv_of(row, GrowthSurfaces.at(row, uv)).distance_to(uv) < 0.01, "%s: there and back" % row["key"])
		check_eq((row["supports"] as PackedVector2Array).size() % 2, 0, "supports in pairs")
		check_eq(row["cling"], row["kind"] == &"wall", "only walls are bare")
		check_true((row["foot"] as PackedVector2Array).size() >= 2, "a foot")
	for kind: StringName in [&"wall", &"trellis", &"post", &"cover"]:
		check_true(kinds.has(kind), "there is a %s" % kind)
	var cover := _surface(session, "cover:%d" % porch["id"])
	check_eq(ClimberRules.host_on(cover, 1.0), {}, "nothing roots on a pergola")
	for row in session.plan.surfaces():
		for next: Dictionary in row["next"]:
			check_false(_surface(session, next["key"]).is_empty(), "%s leads somewhere" % row["key"])
	# Every wall lies on its house and looks away from it.
	for dir in 4:
		var wall := _surface(session, "wall:1:%d" % dir)
		var middle := GrowthSurfaces.at(wall, (wall["size"] as Vector2) * 0.5, 0.5)
		check_false(Rect2(0, 0, 8, 6).has_point(Vector2(middle.x, middle.z)), "wall %d looks out" % dir)
		check_true(Rect2(0, 0, 8, 6).grow(0.3).has_point(Vector2(middle.x, middle.z) - Vector2(BlockPlan.DIRS[dir]) * 0.5), "and lies on the house")


func test_same_surfaces_in_preview_and_standing() -> void:
	_begin()
	var session := _session(_plan())
	_add(session, &"porch_covered")
	_click(session, &"trellis_free", {"kind": &"ground", "point": Vector3(-4, 0, 3)})
	var shown := session.plan.surfaces()
	var id := _build(session.site_blueprint(), Vector2(100, 100))
	check_true(id != &"", "built")
	var home := _registry.get_instance(id)
	var standing := GrowthSurfaces.rows(home.blueprint, home.transform)
	check_eq(standing.size(), shown.size(), "as many")
	var at := _world_of(id)
	for i in shown.size():
		check_eq(standing[i]["key"], shown[i]["key"], "the same names")
		check_eq(standing[i]["stamp"], shown[i]["stamp"], "%s: the same stamp" % shown[i]["key"])
		check_true((standing[i]["origin"] as Vector3).distance_to(at * (shown[i]["origin"] as Vector3)) < 0.02, "%s: in its place" % shown[i]["key"])
	# The mesh of the city is what they lie on.
	var box := _registry.get_mesh_for(home.blueprint).get_aabb().grow(0.1)
	for row in GrowthSurfaces.rows(home.blueprint, Transform3D.IDENTITY):
		check_true(box.has_point(GrowthSurfaces.at(row, (row["size"] as Vector2) * 0.5)), "%s is on the mesh" % row["key"])
	_end()


# --- plants --------------------------------------------------------------------


func test_plants_on_walls_and_trellises() -> void:
	var session := _session(_plan())
	var said: Array = []
	session.message_posted.connect(func(text: String) -> void: said.append(text))
	var why: Array = []
	check_eq(session.trial_plant(&"clematis", "wall:1:2", 2.0, why), null, "no clematis on a bare wall")
	check_eq(why, ["Clematis needs a trellis to climb."], "and why")
	var made: Array[int] = []
	var trial := session.trial_plant(&"ivy", "wall:1:2", 2.0, [], made)
	check_true(trial != null and session.commit_climber(trial, made[0]), "ivy")
	check_eq([session.selected, session.selected_climber], [0, made[0]], "it is selected")
	var info: Dictionary = session.get_snapshot()["climber"]
	check_eq([info["species"], info["host_label"], info["cost_cents"]], ["ivy", "Back wall", ClimberRules.ROOT_CENTS], "the HUD knows it")
	check_true(session.request_action(&"set_climber", {"key": "coverage", "value": 0.5}), "less of it")
	check_almost(float(ClimberRules.value_of(session.plan.climbers[0], "coverage")), 0.5, 0.001, "kept")
	check_true(session.preview_action(&"set_climber", {"key": "maturity", "value": 0.2}), "a preview")
	session.clear_preview()
	var stroke := session.begin_prune()
	check_true(session.prune(stroke, made[0], Vector2(0.5, 1.0)) and session.prune(stroke, made[0], Vector2(0.9, 1.4)), "two dabs")
	check_true(session.commit_prune(stroke, made[0]), "one stroke")
	check_eq((session.plan.climbers[0]["cuts"] as Array).size(), 2, "both marks")
	session.undo()
	check_true((session.plan.climbers[0].get("cuts", []) as Array).is_empty(), "one undo")
	session.redo()
	check_true(session.request_action(&"unprune_climber"), "all back")
	check_true(session.request_action(&"remove_mass"), "Delete takes the plant")
	check_true(session.plan.climbers.is_empty() and session.plan.masses.size() == 1, "and only that")
	check_true(session.undo(), "undo")
	check_true(session.request_action(&"set_climber_tool", {"species": "wisteria"}) and session.tool == &"climber", "the tool is armed")
	check_true(session.request_action(&"set_prune_tool", {"mode": "grow", "radius_m": 0.4}) and session.tool == &"prune", "and the shears")
	check_eq(session.get_snapshot()["prune"], {"mode": &"grow", "radius_m": 0.4}, "as asked")
	check_false(session.request_action(&"set_climber_tool", {"species": "beanstalk"}), "no such plant")


func test_a_plant_waits_for_its_host() -> void:
	var session := _session(_plan())
	var trellis := _click(session, &"trellis_free", LAWN)
	check_true(session.request_action(&"add_climber", {"species": "clematis"}), "a plant on it")
	var id := session.plan.climbers[0]["id"] as int
	var price := session.plan.compile(&"draft").calculate_base_cost()
	var before := session.plan.to_dict()
	check_true(session.request_action(&"remove_attachment", {"id": trellis["id"]}), "the trellis goes")
	var row: Dictionary = session.get_snapshot()["climbers"][0]
	check_eq([row["status"], (row["issues"] as Array).size()], [ClimberRules.LOST, 1], "the plant is kept and says so")
	check_eq(session.plan.compile(&"draft").blocks["climber_cents"], 0, "and is not paid for")
	check_true(BlockPlan.from_dict(session.plan.to_dict()).climbers == session.plan.climbers, "saved with the design")
	session.undo()
	check_eq(session.plan.to_dict(), before, "undo brings both back")
	check_eq(session.plan.compile(&"draft").calculate_base_cost(), price, "at the same price")
	check_eq(session.plan.plants()[0]["spot"]["status"], ClimberRules.OK, "in its place")
	check_true(id > int(trellis["id"]), "with a number of its own")


func test_quote_apply_and_undo_agree() -> void:
	_begin()
	var bare := _session(_plan())
	var plain := bare.site_blueprint()
	var id := _build(plain, Vector2(100, 100))
	check_true(id != &"", "a house")
	var sign_before: Variant = _registry.get_instance(id).blueprint.blocks.duplicate(true)
	var money := EconomyManager.get_balance_cents()
	var session := _session(_stands(id))
	var trellis := _click(session, &"trellis_free", LAWN)
	check_true(session.request_action(&"add_climber", {"species": "clematis"}), "one on the trellis")
	var made: Array[int] = []
	check_true(session.commit_climber(session.trial_plant(&"ivy", "wall:1:2", 2.0, [], made), made[0]), "one on the wall")
	var planted := session.site_blueprint()
	check_eq(int(planted.blocks["climber_cents"]), 2 * ClimberRules.ROOT_CENTS, "two roots")
	check_eq(planted.calculate_base_cost() - plain.calculate_base_cost(), 2 * ClimberRules.ROOT_CENTS + int(trellis["cents"]), "price of the design")
	var asked := {"kind": LiveLotQuote.KIND_REVISION, "building_id": id, "blueprint": planted, "anchor_transform": _registry.get_instance(id).transform,
		"snap": false, "registry": _registry, "terrain": TerrainService}
	var quote := LiveLotQuote.compute(asked)
	check_true(int(quote["charge_cents"]) > 0, "the quote counts them")
	check_eq(_build(planted, Vector2(100, 100), LiveLotQuote.KIND_REVISION, id), id, "applied") # Charged what was quoted.
	check_eq(money - EconomyManager.get_balance_cents(), int(quote["charge_cents"]), "to the cent")
	check_true(CommandStack.undo(), "undo")
	check_eq(EconomyManager.get_balance_cents(), money, "and all of it back")
	check_eq(_registry.get_instance(id).blueprint.blocks, sign_before, "the house as it was")
	_end()


func test_designs_without_plants_stay_as_they_are() -> void:
	var plan := _plan()
	var blueprint := plan.compile(&"draft")
	check_false(blueprint.blocks.has("climbers") or blueprint.blocks.has("climber_cents"), "no new keys")
	check_false(plan.to_dict().has("climbers"), "none in the draft")
	var porch := _session(_plan())
	_add(porch, &"porch_covered")
	var once := porch.plan.compile(&"draft")
	var again := BlockPlan.from_dict(porch.plan.to_dict()).compile(&"draft")
	check_eq(again.get_signature(), once.get_signature(), "the same signature")
	check_eq(again.calculate_base_cost(), once.calculate_base_cost(), "the same price")
	check_false(once.blocks.has("climber_cents"), "a porch brings no plants")
	# Planted and taken back, it is the design it was.
	var session := _session(BlockPlan.from_dict(porch.plan.to_dict()))
	var made: Array[int] = []
	check_true(session.commit_climber(session.trial_plant(&"ivy", "wall:1:2", 2.0, [], made), made[0]), "planted")
	check_true(session.plan.compile(&"draft").get_signature() != once.get_signature(), "another design")
	session.undo()
	check_eq(session.plan.compile(&"draft").get_signature(), once.get_signature(), "undo gives the old signature")


func test_blocks_and_back() -> void:
	var session := _session(_plan())
	_click(session, &"trellis_wall", _wall_hit(session, 2, 3.0))
	var made: Array[int] = []
	check_true(session.commit_climber(session.trial_plant(&"ivy", "wall:1:2", 1.0, [], made), made[0]), "ivy")
	var root := _plant_spot(session, 0)
	var origin: Vector3 = (session.plan.trellises()[0]["frame"] as Transform3D).origin
	session.plan.drop_masses()
	session.plan.rebuild_cells()
	check_eq(session.plan.trellises().size(), 1, "the trellis is there without parts")
	session.plan.to_masses()
	check_true(_plant_spot(session, 0).distance_to(root) < 0.1, "the plant finds its wall again")
	check_true((session.plan.trellises()[0]["frame"] as Transform3D).origin.distance_to(origin) < 0.1, "and the trellis")


# --- the grass bank and the hint of the manager's notes ---------------------------


func test_no_hint_that_the_door_forbids() -> void:
	var session := _session(_plan())
	var porch := _add(session, &"porch_covered")
	check_false(Layout.can_rise(porch, 1.0), "a floor a metre up would close the door")
	var free := _session(_plan())
	var deck := _click(free, &"deck_raised", {"kind": &"ground", "point": Vector3(-6, 0, 3)})
	check_true(Layout.can_rise(deck, 0.3), "a deck in the garden can")


func test_a_saved_design_opens_inside_the_lot() -> void:
	_begin()
	var session := _session(_plan())
	_add(session, &"porch_covered")
	check_true(session.request_action(&"set_attachment", {"key": "depth_m", "value": 4.0}), "a deep porch")
	var design := session.blueprint()
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	for size: Vector2 in [Vector2(20, 13), Vector2(20, 9), Vector2(40, 40)]:
		var lot := ZoneParcel.new()
		lot.id = StringName("lot_bm81_%d" % int(size.y))
		lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(Vector2(-100, size.y * 3.0 - 60.0), size)))
		manager.insert_parcel_at(0, lot)
		var site := BlockLotSite.for_lot(design, lot.id, _registry)
		var past := Site.lot_issues(design, site["transform"], lot.polygon).filter(func(issue: Dictionary) -> bool: return issue["code"] == &"attachment_fit")
		if size.y > 10.0:
			check_true(past.is_empty(), "%s: inside, %s" % [size, past])
		else:
			check_false(past.is_empty(), "there is no room for it, and it says so")
		if size.y > 30.0:
			check_eq(site["transform"], BlockLotSite.for_lot(session.blueprint(), lot.id, _registry)["transform"], "the usual place")
	manager.free()
	_end()
