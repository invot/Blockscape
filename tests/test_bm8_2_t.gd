extends TestCase
## BM8.2: climbing growth (attached, clear of openings, pruned, same from the same seed) and
## the garden brush (patches, a cap, paths, one undo).

const Ribbons := preload("res://tests/test_bm5_2_t.gd").Ribbons
const G := ClimberGrowth.STRIDE
const GEN_1 := [240, 882, 768048]

var WALL := {"key": "wall:1:0", "kind": &"wall", "host": {"kind": "wall", "sid": 1, "face": 0}, "origin": Vector3(0, 0, 0),
	"along": Vector3.RIGHT, "up": Vector3.UP, "out": Vector3.BACK, "size": Vector2(8, 5.6), "supports": PackedVector2Array(),
	"cling": true, "thickness": 0.0, "next": [], "stamp": 1}


func _box(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])


func _wall(openings: Array, size := Vector2(8, 5.6)) -> Dictionary:
	var row := WALL.duplicate(true)
	row["size"] = size
	row["outline"] = _box(0, 0, size.x, size.y)
	row["foot"] = PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0)])
	row["clear"] = openings.map(func(points: PackedVector2Array) -> Dictionary: return {"kind": &"window", "points": points})
	row["stamp"] = hash([size, openings])
	return row


func _trellis(width := 1.8, height := 2.2) -> Dictionary:
	var row := WALL.duplicate(true)
	var bars := PackedVector2Array()
	for i in int(width / 0.3) + 1:
		bars.append_array([Vector2(i * 0.3, 0), Vector2(i * 0.3, height)])
	for i in int(height / 0.3) + 1:
		bars.append_array([Vector2(0, i * 0.3), Vector2(width, i * 0.3)])
	row.merge({"key": "trellis:7", "kind": &"trellis", "host": {"kind": "attachment", "sid": 7}, "size": Vector2(width, height),
		"outline": _box(0, 0, width, height), "foot": PackedVector2Array([Vector2.ZERO, Vector2(width, 0)]), "clear": [],
		"supports": bars, "cling": false, "thickness": 0.04, "stamp": hash([width, height])}, true)
	return row


func _grow(row: Dictionary, more := {}, rows: Array = []) -> Dictionary:
	var plant := {"species": "ivy", "seed": 11, "root_m": Vector2(2.0, 0), "coverage": 1.0, "maturity": 1.0, "density": 0.8, "pruned": []}
	plant.merge(more, true)
	var sheet := ClimberSurface.lay_out(row, rows)
	var bones := ClimberGrowth.skeleton(plant, sheet)
	var out := ClimberGrowth.dress(bones, plant)
	out["bones"] = bones
	out["sheet"] = sheet
	out["batches"] = ClimberMesher.pack(out, sheet, bones["kind"])
	return out


## Every place a plant touches: stems, clusters with their reach, hanging ends.
func _touches(out: Dictionary, outline: PackedVector2Array) -> int:
	var count := 0
	for stem: Dictionary in out["stems"]:
		var points: PackedVector3Array = stem["points"]
		for i in range(1, points.size()):
			for t: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
				var at := points[i - 1].lerp(points[i], t)
				count += int(Geometry2D.is_point_in_polygon(Vector2(at.x, at.y), outline))
	var reach: float = out["bones"]["kind"]["reach"]
	for part: String in ["leaves", "blooms"]:
		var rows: PackedFloat32Array = out[part]
		for i in range(0, rows.size(), G):
			var at := Vector2(rows[i], rows[i + 1])
			count += int(Geometry2D.is_point_in_polygon(at, outline) or ProtectionMap.edge_distance(outline, at, true) < rows[i + 4] * reach - 0.001)
	var tips: PackedFloat32Array = out["tips"]
	for i in range(0, tips.size(), G):
		for t: float in [0.0, 0.5, 1.0]:
			count += int(Geometry2D.is_point_in_polygon(Vector2(tips[i], tips[i + 1] - tips[i + 4] * t), outline))
	return count


func _leaf_places(out: Dictionary) -> Dictionary:
	var places := {}
	var rows: PackedFloat32Array = out["leaves"]
	for i in range(0, rows.size(), G):
		places[Vector2i(roundi(rows[i] * 500.0), roundi(rows[i + 1] * 500.0))] = true
	return places


func _share(of: Dictionary, within: Dictionary) -> float:
	var kept := 0
	for place: Vector2i in of:
		kept += int(within.has(place))
	return float(kept) / of.size() if not of.is_empty() else 1.0


# --- growth --------------------------------------------------------------------------


func test_the_same_seed_gives_the_same_plant() -> void:
	var a := _grow(_wall([]))
	check_eq(hash(a["batches"]), hash(_grow(_wall([]))["batches"]), "to the last leaf")
	check_ne(hash(a["batches"]), hash(_grow(_wall([]), {"seed": 12})["batches"]), "another seed another plant")
	check_true(a["places"] > 100 and a["leaves"].size() / G > 200, "it covers the wall")
	# Fixed numbers: saved plants must look the same in every later version (gen 1).
	check_eq([a["places"], a["leaves"].size() / G, roundi(ClimberGrowth._random(11, Vector2i(3, -2), 5) * 1e6)], GEN_1, "the rules of generation 1")


func test_every_stem_leads_to_the_root() -> void:
	var bones: Dictionary = _grow(_wall([_box(1, 1, 1.4, 1.4)]))["bones"]
	var parent: PackedInt32Array = bones["parent"]
	var birth: PackedFloat32Array = bones["birth"]
	var fine := true
	for i in range(1, parent.size()):
		fine = fine and parent[i] >= 0 and parent[i] < i and birth[parent[i]] <= birth[i] \
			and bones["spots"][parent[i]].distance_to(bones["spots"][i]) < 0.8
	check_true(fine, "each place hangs on an older one close by")


func test_a_moved_host_carries_the_same_plant() -> void:
	var row := _wall([_box(3, 1, 1.2, 1.4)])
	var before := _grow(row)
	var turn := Transform3D(Basis(Vector3.UP, 1.1), Vector3(40, 3, -7))
	for key: String in ["origin"]:
		row[key] = turn * (row[key] as Vector3)
	for key: String in ["along", "up", "out"]:
		row[key] = turn.basis * (row[key] as Vector3)
	var after := _grow(row)
	var moved := turn * ClimberMesher.home_of(before["sheet"])
	check_true(moved.is_equal_approx(ClimberMesher.home_of(after["sheet"])), "its node goes along")
	var worst := 0.0
	for slot: Array in before["batches"]:
		var a: PackedFloat32Array = before["batches"][slot]
		var b: PackedFloat32Array = after["batches"][slot]
		check_eq(a.size(), b.size(), "as many of %s" % [slot])
		for i in mini(a.size(), b.size()):
			worst = maxf(worst, absf(a[i] - b[i]))
	check_lt(worst, 0.001, "and every stem and leaf stays where it was on the wall")


func test_openings_stay_clear() -> void:
	var openings := [_box(1.2, 1.0, 1.1, 1.4), _box(3.4, -1, 1.0, 3.2), _box(1.0, 3.6, 1.4, 1.3), _box(4.9, 1.0, 1.1, 1.4)]
	for species: String in ["ivy", "wisteria", "clematis"]:
		var row := _wall(openings)
		row["cling"] = false
		var out := _grow(row, {"species": species, "root_m": Vector2(2.8, 0)})
		check_true(out["places"] > 40, "%s grows: %d" % [species, out["places"]])
		for opening: PackedVector2Array in openings:
			check_eq(_touches(out, opening), 0, "%s leaves an opening free" % species)


func test_a_window_that_moves_changes_only_its_surroundings() -> void:
	var here := _leaf_places(_grow(_wall([_box(1.0, 1.0, 1.1, 1.4)])))
	var there := _leaf_places(_grow(_wall([_box(2.6, 3.0, 1.1, 1.4)])))
	check_true(_share(here, there) > 0.5, "most of the plant stays: %.2f" % _share(here, there))
	check_eq(_leaf_places(_grow(_wall([_box(1.0, 1.0, 1.1, 1.4)]))), here, "and moving it back brings all of it back")


func test_pruning_is_kept() -> void:
	var whole := _grow(_wall([]))
	var cuts := {"pruned": [{"x": 0.2, "y": 2.0, "r": 0.6}]}
	var cut := _grow(_wall([]), cuts)
	var middle := Vector2(2.2, 2.0)
	var inside := func(out: Dictionary) -> int:
		var count := 0
		for place: Vector2i in _leaf_places(out):
			count += int((Vector2(place) / 500.0).distance_to(middle) < 0.5)
		return count
	check_true(inside.call(whole) > 5, "leaves grew there")
	for age: float in [0.4, 0.7, 1.0]:
		check_eq(inside.call(_grow(_wall([]), {"pruned": cuts["pruned"], "maturity": age})), 0, "nothing grows back at %.1f" % age)
	check_true(_share(_leaf_places(whole), _leaf_places(cut)) > 0.55, "the rest stays")
	check_eq(inside.call(_grow(_wall([], Vector2(10, 5.6)), cuts)), 0, "nor on a longer wall")
	check_eq(_leaf_places(_grow(_wall([]), {"pruned": []})), _leaf_places(whole), "regrown it is the old plant")
	var stump := _grow(_wall([]), {"pruned": [{"x": 0.0, "y": 0.0, "r": 0.6}]})
	check_true(stump["stems"].size() > 0, "the root itself can't be cut away")


func test_a_younger_plant_is_a_part_of_the_older() -> void:
	var last := {}
	var count := 0
	for age: float in [0.1, 0.35, 0.6, 1.0]:
		var out := _grow(_wall([]), {"maturity": age})
		var places := _leaf_places(out)
		check_eq(_share(last, places), 1.0, "nothing jumps at %.2f" % age)
		check_true(out["places"] > count, "and it has grown")
		last = places
		count = out["places"]
	var thin := _leaf_places(_grow(_wall([]), {"density": 0.3}))
	check_eq(_share(thin, _leaf_places(_grow(_wall([]), {"density": 1.0}))), 1.0, "denser only adds")


func test_direction_height_and_coverage() -> void:
	var to_end: Rect2 = _grow(_wall([]), {"direction": 1.0, "root_m": Vector2(4, 0)})["bounds"]
	check_true(to_end.end.x > 6.0 and to_end.position.x > 3.3, "to the end: %s" % to_end)
	var to_start: Rect2 = _grow(_wall([]), {"direction": -1.0, "root_m": Vector2(4, 0)})["bounds"]
	check_true(to_start.position.x < 2.0 and to_start.end.x < 4.7, "to the start: %s" % to_start)
	check_lt((_grow(_wall([]), {"height_m": 1.5})["bounds"] as Rect2).end.y, 1.75, "no higher than wished")
	check_lt((_grow(_wall([]), {"coverage": 0.3})["leaves"] as PackedFloat32Array).size(), (_grow(_wall([]))["leaves"] as PackedFloat32Array).size() / 2, "a third of the wall")


func test_supports() -> void:
	check_eq(_grow(_wall([]), {"species": "clematis"})["status"], "no_support", "a bare wall holds only ivy")
	var out := _grow(_trellis(), {"species": "clematis", "root_m": Vector2(0.9, 0)})
	check_eq(out["status"], "ok", "a trellis holds it")
	var off := 0
	var bones: Dictionary = out["bones"]
	for spot: Vector2 in (bones["spots"] as PackedVector2Array).slice(1):
		var near := INF
		for bar: PackedVector2Array in out["sheet"]["battens"]:
			near = minf(near, spot.distance_to(Geometry2D.get_closest_point_to_segment(spot, bar[0], bar[1])))
		off += int(near > 0.01)
	check_eq(off, 0, "its stems hold on to the bars")
	var small := _leaf_places(_grow(_trellis(1.2), {"species": "clematis", "root_m": Vector2(0.6, 0), "spread_m": 1.0}))
	var wide := _leaf_places(_grow(_trellis(2.4), {"species": "clematis", "root_m": Vector2(0.6, 0), "spread_m": 1.0}))
	check_true(_share(small, wide) > 0.6, "a wider trellis keeps the plant: %.2f" % _share(small, wide))
	var post := _trellis(0.1, 2.6)
	check_true(_grow(post, {"species": "rose", "root_m": Vector2(0.05, 0)})["places"] >= 7, "a post is wide enough")
	# The ground lies below the foot of the trellis.
	var low := _trellis()
	low["foot"] = PackedVector2Array([Vector2(0, -0.9), Vector2(1.8, -0.9)])
	var hung := _grow(low, {"species": "clematis", "root_m": Vector2(0.9, -0.9)})
	check_true(hung["places"] > 20 and hung["bones"]["spots"][0] == Vector2(0.9, -0.9), "a stem goes up to it from the ground")


func test_growth_goes_on_over_a_pergola() -> void:
	var side := _trellis()
	side["next"] = [{"key": "cover:4", "from": Vector2(0, 2.2), "to": Vector2(1.8, 2.2)}]
	var top := _trellis(1.8, 2.0)
	top.merge({"key": "cover:4", "origin": Vector3(1.8, 2.2, 0), "along": Vector3.LEFT, "up": Vector3.BACK, "out": Vector3.UP,
		"foot": PackedVector2Array()}, true)
	var out := _grow(side, {"species": "wisteria", "root_m": Vector2(0.9, 0), "maturity": 1.0}, [side, top])
	check_eq((out["sheet"]["panels"] as Array).size(), 2, "two surfaces in one")
	check_true((out["bounds"] as Rect2).end.y > 3.0, "it is on top: %s" % out["bounds"])
	var at := ClimberSurface.place_of(out["sheet"], "cover:4", Vector2(0.0, 0.0))
	check_true(at.is_equal_approx(Vector2(1.8, 2.2)), "their edges meet: %s" % at)
	check_true(ClimberSurface.point(out["sheet"], Vector2(0.4, 3.2)).is_equal_approx(Vector3(0.4, 2.2, 1.0)), "and unfold into the right place")
	check_eq((_grow(side, {"species": "wisteria"}, [side])["sheet"]["panels"] as Array).size(), 1, "without the pergola it stays below")


# --- in the district -------------------------------------------------------------------

var _canvas: TerrainCanvas
var _plants: LandscapePlants
var _fences: FenceField
var _ribbons: RefCounted
var _old := {}


func _begin() -> void:
	_old = {"district": GridManager.district_settings(), "network": RoadService.get_network(), "canvas": TerrainService.get_canvas(), "services": {}}
	for key: StringName in [&"fences", &"climbers", &"climber_view", &"ground_cover", &"path_surfaces", &"buildings", &"parcels"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	EconomyManager.reset()
	EconomyManager.set_balance_cents(1_000_000)
	RoadService.set_network(null)
	CommandStack.clear()
	_ribbons = Ribbons.new()
	ServiceLocator.register(&"path_surfaces", _ribbons)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	TerrainService.register_canvas(_canvas)
	_fences = FenceField.new()
	get_tree_root().add_child(_fences)
	_fences.setup()
	get_tree_root().add_child(_canvas)
	_plants = LandscapePlants.new()
	_canvas.add_child(_plants)
	_plants.set_process(false)
	_plants.cover.set_process(false)
	_canvas.relief.follow()


func _end() -> void:
	CommandStack.clear()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	_fences.free()
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	GridManager.configure_district(_old["district"])
	EconomyManager.reset()


func _wait() -> void:
	var view := _plants.climbers
	for i in 400:
		if not view.is_busy():
			break
		OS.delay_msec(2)
		view._process(0.0)


func _tile_plants() -> PackedVector2Array:
	var out := PackedVector2Array()
	for z in range(-1, 1):
		for x in range(-1, 1):
			var batches := _plants._scatter(Vector2i(x, z))
			for species: String in batches:
				for pose: Transform3D in batches[species]:
					out.append(Vector2(pose.origin.x, pose.origin.z))
	return out


func _stroke(at: Array[Vector2]) -> bool:
	var tool := TerrainTool.new()
	tool.set_canvas(_canvas)
	tool.set_option(&"mode", "Mixed planting")
	tool.set_option(&"strength", 1.0)
	tool.begin_stroke(at[0])
	for point in at.slice(1):
		tool._drag_to(point)
	var done := tool.commit()
	tool.free()
	return done


func test_a_click_is_a_patch_and_strokes_add_up_to_a_cap() -> void:
	_begin()
	var untouched := _canvas.cover.get_data()
	var last := PackedVector2Array()
	for i in 5:
		var fresh := _stroke([Vector2(4, 4)])
		check_eq(fresh, i < 3, "stroke %d" % i)
		var now := _tile_plants()
		var kept := 0
		for p in last:
			kept += int(now.has(p))
		check_eq(kept, last.size(), "no plant of stroke %d goes" % i)
		check_true(now.size() > last.size() if i < 3 else now == last, "denser up to the cap: %d" % now.size())
		last = now
	var far := 0
	for p in last:
		far += int(p.distance_to(Vector2(4, 4)) > 3.6)
	check_eq(far, 0, "a small patch")
	check_eq(CommandStack.get_undo_count(), 3, "one step for each stroke that did something")
	CommandStack.undo()
	CommandStack.undo()
	CommandStack.undo()
	check_true(_canvas.cover.get_data() == untouched, "and back to the old ground")
	check_eq(EconomyManager.get_balance_cents(), 1_000_000, "free of charge")
	_end()


func test_dense_strokes_stop_at_paths_and_one_undo_restores() -> void:
	_begin()
	_stroke([Vector2(-10, 6), Vector2(10, 6)])
	var before := _canvas.cover.get_data()
	_ribbons.put(&"path_1", PathSurfaces.BRICK, PackedVector2Array([Vector2(-20, 0), Vector2(20, 0)]), 0.9)
	for i in 3:
		_stroke([Vector2(-12, 3), Vector2(12, 3), Vector2(12, -3), Vector2(-12, -3)])
	var on_path := 0
	var beside := 0
	for p in _tile_plants():
		on_path += int(absf(p.y) < 0.9 and absf(p.x) < 20)
		beside += int(absf(p.y) >= 0.9 and absf(p.y) < 2.5)
	check_eq(on_path, 0, "no plant on the path")
	check_true(beside > 10, "but close beside it: %d" % beside)
	var painted := 0
	for x in range(-10, 11):
		painted += int(_plants._paint_at(Vector2(x, 0)) != 0)
	check_eq(painted, 0, "nor any paint under it")
	CommandStack.undo()
	CommandStack.undo()
	var twice := _canvas.cover.get_data()
	CommandStack.undo()
	check_true(_canvas.cover.get_data() == before, "a single undo for each stroke brings the old cover back")
	CommandStack.redo()
	CommandStack.redo()
	CommandStack.undo()
	check_true(_canvas.cover.get_data() == twice, "redo and undo replay it")
	_end()


func test_removing_takes_garden_planting_only() -> void:
	_begin()
	var tool := TerrainTool.new()
	tool.set_canvas(_canvas)
	tool.set_option(&"mode", "Woodland")
	tool.set_option(&"radius", 6)
	tool.begin_stroke(Vector2(12, 0))
	tool.commit()
	var wood := _canvas.cover.get_data()
	tool.set_option(&"mode", "Wildflowers")
	check_eq(TerrainBrush.MODE_LABELS[tool.brush.mode], "Mixed planting", "the old name still works")
	check_almost(tool.brush.radius, 3.0, 0.01, "a small brush to begin with")
	tool.begin_stroke(Vector2(0, 0))
	tool.commit()
	check_false(_canvas.cover.get_data() == wood, "planted")
	tool.set_option(&"stroke", "Remove")
	check_eq(tool.get_option_specs().size(), 3, "no density for removing")
	tool.set_option(&"radius", 14)
	tool.begin_stroke(Vector2(4, 0))
	tool.commit()
	check_true(_canvas.cover.get_data() == wood, "the flowers are gone and the wood stands")
	check_false(tool.begin_stroke(Vector2(4, 0)) and tool.commit(), "nothing left: no undo step")
	tool.free()
	_end()


func test_climbers_on_a_fence() -> void:
	_begin()
	var store := ServiceLocator.get_service(&"climbers") as ClimberStore
	var view := ServiceLocator.get_service(&"climber_view") as ClimberView
	check_true(store != null and view != null, "both services are up")
	CommandStack.commit(_fences.build_fence(&"picket", 1.6, PackedVector2Array([Vector2(-6, 0), Vector2(6, 0)])))
	var fence: StringName = _fences.get_climb_surfaces_near(Rect2(-1, -1, 2, 2))[0]["host"]["fence"]
	var tool: ClimberTool = _plants.get_node(^"ClimberTool")
	tool._on_action(&"prop_pick:climber_pick:rose", null)
	check_eq([ToolService.get_active_tool(), tool.species, tool.mode], [tool, &"rose", ClimberTool.PLANT], "the drawer's tile picks the tool")
	var click := func(at: Vector3, down := true) -> void:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		tool.handle_pointer(event, {"hit": true, "position": at})
	click.call(Vector3(1.0, 0, 0.1))
	_wait()
	check_eq(store.get_plants().size(), 1, "planted")
	check_eq(EconomyManager.get_balance_cents(), 1_000_000 - _fences_cost() - ClimberRules.ROOT_CENTS, "and paid")
	var id := StringName(str(store.get_plants()[0]["id"]))
	var drawn := func() -> int: return view.bed_of(id).find_children("*", "MultiMeshInstance3D", true, false).size() if view.bed_of(id) != null else 0
	check_true(drawn.call() > 3, "drawn")
	var grown := view.grown
	view._plants_changed([id])
	_wait()
	check_eq(view.grown, grown, "nothing changed, nothing grown again")
	# Change its colour: one step after the slider rests.
	tool.set_option(&"mode", "Change")
	click.call(Vector3(1.0, 0, 0.1))
	check_true(tool.get_option_specs().size() > 3, "its settings show")
	tool.set_option(&"bloom", "White")
	tool.set_option(&"maturity", 0.6)
	check_eq(store.get_plant(id)["look"].size(), 0, "not stored while it moves")
	tool._process(1.0)
	check_eq(store.get_plant(id)["look"].get("bloom"), "white", "stored as one step")
	check_almost(store.get_plant(id)["look"].get("maturity", 1.0), 0.6, 0.001, "with both settings")
	CommandStack.undo()
	check_eq(store.get_plant(id)["look"].size(), 0, "and undone as one")
	# Prune with a stroke.
	tool.set_option(&"mode", "Prune")
	click.call(Vector3(1.0, 0, 0.1))
	click.call(Vector3(1.0, 0, 0.1), false)
	check_eq((store.get_plant(id)["cuts"] as Array).size(), 1, "one cut")
	CommandStack.undo()
	check_eq((store.get_plant(id)["cuts"] as Array).size(), 0, "undone")
	# The fence goes: the plant waits, can be found and removed, and comes back.
	var told := [0]
	view.lost_changed.connect(func() -> void: told[0] += 1)
	CommandStack.commit(_fences.remove_fence(fence))
	_fences.draw_now()
	check_eq(drawn.call(), 0, "no plant in the air")
	var lost := view.lost_plants()
	check_eq([lost.size(), lost[0]["id"], lost[0]["label"]], [1, id, "Climbing rose"], "it is listed")
	check_almost((lost[0]["at"] as Vector3).x, 1.0, 0.1, "with its last place")
	check_true(told[0] > 0, "and announced")
	check_true(view.remove_lost(), "removed")
	check_eq([store.get_plants().size(), view.lost_plants().size()], [0, 0], "for good")
	check_false(view.remove_lost(), "nothing more to remove")
	CommandStack.undo()
	check_eq(view.lost_plants().size(), 1, "undo brings it back")
	CommandStack.undo()
	_fences.draw_now()
	_wait()
	check_eq([view.lost_plants().size(), store.spot_of(id)["status"]], [0, ClimberRules.OK], "and the fence too")
	check_true(drawn.call() > 3, "it grows again")
	ToolService.deactivate()
	_end()


func _fences_cost() -> int:
	return FenceCatalog.cost_cents(&"picket", 12.0, 1.6)


func test_dressing_a_building() -> void:
	_begin()
	var view := ServiceLocator.get_service(&"climber_view") as ClimberView
	var house := Node3D.new()
	get_tree_root().add_child(house)
	var wall := _wall([_box(3, 1, 1.2, 1.4)])
	var row := ClimberRules.make(4, "ivy", ClimberRules.host_on(wall, 1.5), 11)
	view.dress(house, [row], [wall])
	check_true(view.is_busy(), "it grows beside the frame")
	_wait()
	var node := house.get_node(^"Climbers").get_child(0) as Node3D
	var count := node.get_child_count()
	check_true(count > 3, "drawn")
	var grown := view.grown
	wall["origin"] = Vector3(0, 0, 5)
	view.dress(house, [row], [wall])
	_wait()
	check_eq([view.grown, house.get_node(^"Climbers").get_child(0), node.position.z], [grown, node, 5.0], "a wall that moves only carries it along")
	var on := view.plant_at(house, "wall:1:0", Vector2(1.5, 0.6))
	check_true(on.get("id") == 4 and (on["at"] as Vector2).is_equal_approx(Vector2(0, 0.6)), "found under the pointer: %s" % on)
	check_true(view.plant_at(house, "wall:1:0", Vector2(7.8, 5.5)).is_empty(), "but not beside it")
	check_true((view.plant_at(house, "wall:1:0", Vector2(7.8, 5.5), 0.0, 4)["at"] as Vector2).is_equal_approx(Vector2(6.3, 5.5)), "unless it is asked for")
	view.dress(house, [ClimberRules.with_values(row, {"species": "clematis"})], [wall])
	_wait()
	check_eq(node.get_child_count(), 0, "a plant that can't hold on is not drawn")
	view.dress(house, [row], [])
	check_true(house.get_node_or_null(^"Climbers") == null, "no wall, no plant")
	view.dress(house, [row], [wall])
	check_true(house.get_node(^"Climbers").get_child(0).get_child_count() == count, "and back in the same frame")
	view.dress(house, [], [wall])
	check_eq(house.get_child_count(), 0, "cleared")
	house.free()
	_end()
