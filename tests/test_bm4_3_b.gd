extends TestCase
## BM4.3: what a building covers on the lawn, the clearances of an open draft, and that
## cancel, close and undo give the ground back without touching the terrain.

const GroundPlan := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const LOT := &"lot_bm43"


## Records what a ground cover would be told.
class Cover extends Node:
	var shapes: Dictionary = {}
	var paths: Dictionary = {}
	var lifted: Dictionary = {}
	var sends := 0

	func set_clearance(owner_id: StringName, sent: Array) -> int:
		shapes[owner_id] = sent.duplicate(true)
		sends += 1
		return 1

	func clear_clearance(owner_id: StringName) -> int:
		return int(shapes.erase(owner_id))

	func set_paths(owner_id: StringName, ribbons: Array[Dictionary]) -> int:
		paths[owner_id] = ribbons
		return 1

	func clear_paths(owner_id: StringName) -> int:
		return int(paths.erase(owner_id))

	func set_lifted(owner_id: StringName, ids: Array[StringName]) -> void:
		lifted[owner_id] = ids.duplicate()

	func clear_lifted(owner_id: StringName) -> void:
		lifted.erase(owner_id)

	func covers(at: Vector2) -> bool:
		for owner_id: StringName in shapes:
			for shape: Dictionary in shapes[owner_id]:
				if Geometry2D.is_point_in_polygon(at, shape["polygon"]):
					return true
		return false


func _session(family: StringName = &"cottage") -> BlockSession:
	var session := BlockSession.new()
	session.new_building()
	session.plan.seed_value = 7
	session.request_action(&"set_family", {"value": family, "scope": &"building"})
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 12.0, "d": 10.0, "floors": 2})
	return session


static func _inside(shapes: Array[PackedVector2Array], at: Vector2) -> bool:
	return shapes.any(func(shape: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(at, shape))


# --- outlines -----------------------------------------------------------------


func test_outlines_follow_the_walls() -> void:
	var session := _session()
	var shapes := GroundPlan.outlines(session.plan)
	check_true(_inside(shapes, Vector2(6, 5)), "the middle")
	check_true(_inside(shapes, Vector2(0.05, 9.95)), "right up to a corner")
	check_false(_inside(shapes, Vector2(-0.15, 9.0)), "small plants may stand at the wall")
	check_false(_inside(shapes, Vector2(6, 12)), "the garden behind")
	session.carve(Rect2(4, 0, 4, 1.5), 0, 2)
	check_false(_inside(GroundPlan.walls(session.plan), Vector2(6, 0.7)), "a recess is open ground")


func test_a_room_on_the_upper_floor_leaves_the_grass_below() -> void:
	var plan := BlockPlan.new()
	plan.massed = true
	for row: Array in [[Rect2(0, 0, 6, 6), 0, 2], [Rect2(6, 0, 4, 6), 1, 1]]:
		var mass := BlockMass.make(row[0], row[1], row[2])
		mass["id"] = plan.masses.size() + 1
		plan.masses.append(mass)
	plan.rebuild_cells()
	check_true(_inside(GroundPlan.walls(plan), Vector2(3, 3)), "on the ground")
	check_false(_inside(GroundPlan.walls(plan), Vector2(8, 3)), "under the overhang")


func test_steps_and_porches_of_every_family_clear_the_lawn() -> void:
	for family: StringName in Styles.FORMS:
		var session := _session(family)
		var plan := session.plan
		var way := GroundPlan.walk(plan, ZoneGeom.rect_polygon(Rect2(-20, -20, 50, 50)))
		check_eq(way.size(), 2, "%s: a way to the lot line" % family)
		if way.size() != 2:
			continue
		var out := way[0].direction_to(way[1])
		check_true(_inside(GroundPlan.outlines(plan), way[0] + out * 0.4), "%s: the step is clear" % family)
		# The short way and the drawn building must agree piece by piece.
		var drawn: Array[PackedVector2Array] = []
		var mesh := BlockMeshBuilder.build_on_ground(plan, drawn)
		check_eq(_sorted(GroundPlan.outlines(plan)), _sorted(GroundPlan.outlines(plan, drawn)), "%s: same pieces" % family)
		check_eq(mesh.get_faces(), BlockMeshBuilder.build(plan, Vector2.ZERO).get_faces(), "%s: drawn the same" % family)


static func _sorted(shapes: Array[PackedVector2Array]) -> Array:
	var rows: Array = shapes.map(func(shape: PackedVector2Array) -> String: return str(shape))
	rows.sort()
	return rows


func test_stock_porches_are_found() -> void:
	var shell := BlueprintLibrary.load_blueprint(&"stock_craftsman")
	check_true(shell != null, "the design loads")
	if shell == null:
		return
	var foot := Transform2D(0.0, -shell.footprint_centroid()) * shell.compute_footprint_polygon()
	var pieces := GroundPlan.of_blueprint(shell)
	check_true(pieces.size() > 0, "its porch is noted")
	for piece in pieces:
		check_false(Array(piece).all(func(p: Vector2) -> bool: return Geometry2D.is_point_in_polygon(p, foot)), "outside the footprint")


# --- a draft on a real lot -----------------------------------------------------

var _lane: BuildingRoot = null
var _host: Node3D = null
var _parcels: ParcelManager = null
var _cover: Cover = null
var _uid := ""
var _ids: Variant
var _refs: WorldRefs = null
var _real_cover: Object = null


func _open_lane() -> void:
	_ids = Ids.snapshot()
	_uid = GameState.district_uid
	GameState.district_uid = "%032x" % Time.get_ticks_usec()
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.reset()
	var root := get_tree_root()
	_parcels = ParcelManager.new()
	root.add_child(_parcels)
	var lot := ZoneParcel.new()
	lot.id = LOT
	lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(-20, -20, 40, 40)))
	_parcels.insert_parcel_at(0, lot)
	_host = Node3D.new()
	root.add_child(_host)
	var viewport := SubViewport.new()
	_host.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.make_current()
	_refs = WorldRefs.current
	var refs := WorldRefs.new()
	refs.world_viewport = viewport
	WorldRefs.current = refs
	_real_cover = ServiceLocator.get_service(&"ground_cover") as Object
	_cover = Cover.new()
	root.add_child(_cover)
	ServiceLocator.register(&"ground_cover", _cover)
	_lane = BuildingRoot.new()
	_host.add_child(_lane)


func _close_lane() -> void:
	if _lane.get_builder() != null:
		_lane.get_builder().get_parent().free()
	_lane.free()
	_host.free()
	_parcels.free()
	ServiceLocator.unregister(&"ground_cover", _cover)
	if _real_cover != null:
		ServiceLocator.register(&"ground_cover", _real_cover)
	_cover.free()
	WorldRefs.current.free()
	WorldRefs.current = _refs
	CommandStack.clear()
	EconomyManager.reset()
	Ids.restore(_ids)
	GameState.district_uid = _uid


func _apply(session: BlockSession) -> bool:
	return _lane._commit_on_site(session, session.blueprint(), "Built") or _lane._commit_on_site(session, session.blueprint(), "Built")


func _house() -> BuildingInstance:
	var session: BlockSession = _lane.open_builder(null, LOT).session
	session.site_provider = BlockLotSite.for_lot.bind(LOT, _lane.registry)
	session.site = session.site_provider.call(session.blueprint())
	session.set_mass(1, {"w": 9.0, "d": 8.0, "floors": 2})
	check_true(_apply(session), "the house is built")
	_lane.get_builder().close()
	_lane._standing.update(1_000_000)
	return _lane.registry.get_all()[0]


func test_a_draft_clears_its_ground_and_gives_it_back() -> void:
	_open_lane()
	var house := _house()
	var own := StringName("building:%s" % house.id)
	check_eq(_cover.shapes.keys(), [own], "only the standing house is left")
	var before := _cover.shapes.duplicate(true)
	var heights := TerrainService.get_revision()
	var steps := CommandStack.get_undo_count()
	var money := EconomyManager.get_balance_cents()

	var builder := _lane.open_builder(house)
	check_true(builder.is_in_district(), "in the district")
	builder._rebuild()
	check_false(_cover.shapes.has(own), "the draft speaks for the house now")
	check_eq(_cover.lifted.get(&"builder"), [house.id], "its old footprint is lifted")
	var session := builder.session
	var side := BlockMass.area(session.plan.masses[0])
	var spot3 := builder._world(Vector3(side.end.x + 1.0, 0, side.get_center().y))
	var spot := Vector2(spot3.x, spot3.z)
	check_false(_cover.covers(spot), "grass beside the house")
	var resting := _cover.shapes.duplicate(true)
	var why: Array = []
	builder._show_trial(session.trial_mass(1, {"w": side.size.x + 3.0}, why))
	check_true(_cover.covers(spot), "the extension being drawn is clear")
	builder._show_trial(null)
	check_eq(_cover.shapes, resting, "cancel brings back the same outlines")
	builder.close()
	_lane._standing.update(1_000_000)
	check_eq(_cover.shapes, before, "closing leaves nothing behind")
	check_true(_cover.paths.is_empty() and _cover.lifted.is_empty(), "no worn way, nothing lifted")
	check_eq([TerrainService.get_revision(), CommandStack.get_undo_count(), EconomyManager.get_balance_cents()],
		[heights, steps, money], "no terrain edit, no step, no charge")
	_close_lane()


func test_apply_undo_and_redo_keep_the_steps_clear() -> void:
	_open_lane()
	var house := _house()
	var own := StringName("building:%s" % house.id)
	var before: Array = _cover.shapes[own]
	var session := _lane.open_builder(house).session
	var area := BlockMass.area(session.plan.masses[0])
	session.set_mass(1, {"z": area.position.y - 1.0, "d": area.size.y + 1.0})
	check_true(_apply(session), "the extension is built")
	_lane.get_builder().close()
	_lane._standing.update(1_000_000)
	var after: Array = _cover.shapes[own]
	check_true(after != before, "the steps moved with the wall")
	CommandStack.undo()
	_lane._standing.update(1_000_000)
	check_eq(_cover.shapes[own], before, "undo is exact")
	CommandStack.redo()
	_lane._standing.update(1_000_000)
	check_eq(_cover.shapes[own], after, "redo is exact")
	CommandStack.undo()
	CommandStack.redo()
	_lane._standing.update(1_000_000)
	check_eq(_cover.shapes[own], after, "and after a second round")
	var sends := _cover.sends
	_lane._standing.update(1_000_000)
	check_eq(_cover.sends, sends, "nothing is sent twice")
	CommandStack.clear()
	_lane.registry.remove(house.id)
	_lane._standing.update(1_000_000)
	check_true(_cover.shapes.is_empty(), "a demolished house leaves nothing")
	_close_lane()


func _standing_now() -> Array:
	return _lane.registry.get_all().map(func(one: BuildingInstance) -> Array:
		return [one.id, one.transform, one.blueprint.get_signature(), one.primary_id, one.parcel_id])


## Undo and redo twice, exact both ways (a Wave 3 defect: a redo forgot where it stood).
func _check_rounds(before: Array, label: String) -> void:
	var after := _standing_now()
	check_true(after != before, "%s: something changed" % label)
	for i in 2:
		check_true(CommandStack.undo(), "%s: undo %d" % [label, i + 1])
		check_eq(_standing_now(), before, "%s: undo %d is exact" % [label, i + 1])
		check_true(CommandStack.redo(), "%s: redo %d" % [label, i + 1])
		check_eq(_standing_now(), after, "%s: redo %d is exact" % [label, i + 1])


func test_redo_puts_a_reshaped_house_where_it_stood() -> void:
	_open_lane()
	var house := _house()
	var before := _standing_now()
	var session := _lane.open_builder(house).session
	session.request_action(&"set_family", {"value": &"brick", "scope": &"building"})
	check_true(_apply(session), "another look")
	check_eq(_standing_now()[0][1], before[0][1], "it moves nothing")
	_check_rounds(before, "look")

	before = _standing_now()
	session = _lane.open_builder(house).session
	var area := BlockMass.area(session.plan.masses[0])
	session.set_mass(1, {"w": area.size.x + 2.0})
	check_true(_apply(session), "wider on one side")
	_check_rounds(before, "one side")

	before = _standing_now()
	session = _lane.open_builder(house).session
	check_true(session.request_action(&"add_accessory", {}), "a garage")
	check_true(_apply(session), "built")
	_check_rounds(before, "garage")

	# House and garage change in one step.
	before = _standing_now()
	session = _lane.open_builder(_lane.registry.get_accessories(house.id)[0]).session
	session.set_mass(1, {"w": BlockMass.area(session.plan.masses[0]).size.x + 1.0})
	session.request_action(&"select_structure", {"value": 1})
	area = BlockMass.area(session.plan.masses[0])
	session.set_mass(1, {"z": area.position.y - 1.0, "d": area.size.y + 1.0})
	check_true(_apply(session), "both reshaped")
	check_true(_standing_now()[0] != before[0] and _standing_now()[1] != before[1], "both changed")
	_check_rounds(before, "property")
	_close_lane()


func test_the_builder_works_without_a_cover() -> void:
	_open_lane()
	ServiceLocator.unregister(&"ground_cover", _cover)
	var builder := _lane.open_builder(null, LOT)
	builder._rebuild()
	builder.close()
	check_true(_cover.shapes.is_empty(), "nobody to tell")
	_close_lane()


# --- the separate stage -----------------------------------------------------------


func test_the_stage_grows_the_same_plants_again_after_cancel() -> void:
	var session := _session()
	var builder := BlockBuilder.new()
	get_tree_root().add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(session)
	var lawn: GroundCover = builder._living.cover()
	check_true(lawn != null and lawn.visible, "a lawn of its own")
	check_true(ServiceLocator.get_service(&"ground_cover") != lawn, "not the district's")
	lawn.flush(Vector3(6, 3, -6))
	var before := _plants(lawn)
	check_true(before.size() > 0, "plants grow")
	var why: Array = []
	builder._show_trial(session.trial_mass(1, {"w": 16.0}, why))
	lawn.flush(Vector3(6, 3, -6))
	check_true(_plants(lawn) != before, "the extension takes its ground")
	builder._show_trial(null)
	lawn.flush(Vector3(6, 3, -6))
	check_eq(_plants(lawn), before, "cancel: the same plants, to the bit")
	var at_walls := 0
	var within := 0
	for tile: Dictionary in before.values():
		for row: PackedFloat32Array in tile.values():
			for i in range(0, row.size(), 16):
				var spot := Vector2(row[i + 3], row[i + 11])
				within += 1 if Rect2(0, 0, 12, 10).has_point(spot) else 0
				at_walls += 1 if Rect2(0, 0, 12, 10).grow(0.4).has_point(spot) else 0
	check_eq(within, 0, "nothing grows indoors")
	check_true(at_walls > 20, "small plants stand along the walls (%d)" % at_walls)
	builder.close()
	check_false(lawn.visible, "a closed stage does no work")
	builder.free()


static func _plants(lawn: GroundCover) -> Dictionary:
	var out: Dictionary = {}
	for z in range(-3, 3):
		for x in range(-3, 3):
			out[Vector2i(x, z)] = lawn.get_tile_plants(Vector2i(x, z)).duplicate(true)
	return out
