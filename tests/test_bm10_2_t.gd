extends TestCase
## BM10.2: one breeze for grass, flowers and hanging ends; fresh planting grows in and nothing
## else does; ground events and dust; no feedback touches the clock, money or a save.

const Library := preload("res://assets/build-mode/climbers/climber_library.gd")
const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
const PLANT_SHADERS := ["plant", "leaf", "bark"]

var _canvas: TerrainCanvas
var _plants: LandscapePlants
var _tool: TerrainTool
var _wind: EnvironmentService
var _heard: Array[Dictionary] = []
var _old := {}


## What the path lane announces, with one ribbon per path.
class Paths:
	extends RefCounted
	signal surfaces_changed(area: Rect2)
	var rows: Array[Dictionary] = []

	func get_ribbons(area: Rect2) -> Array[Dictionary]:
		return rows.filter(func(row: Dictionary) -> bool: return area.intersects(row["area"], true))

	func lay(id: StringName, surface: StringName, line: PackedVector2Array) -> void:
		var widths := PackedFloat32Array()
		widths.resize(line.size())
		widths.fill(0.7)
		rows.append({"path_id": id, "surface": surface, "points": line, "half_widths": widths, "area": Rect2(line[0], Vector2.ZERO).expand(line[-1]).grow(1.0)})
		surfaces_changed.emit(rows[-1]["area"])


class Fences:
	extends RefCounted
	signal fences_changed(area: Rect2, ids: Array)
	var records := {}

	func get_fences(_area := Rect2()) -> Array:
		return records.values()

	func get_fence(id: StringName) -> Dictionary:
		return records.get(id, {})


func _begin() -> void:
	# The plants are shared by every test and join the wind on first use: that has to be the
	# game's own service, not the one made here.
	for id: StringName in Plants.CATALOG:
		for level in Plants.lods(id):
			Plants.mesh(id, 0, level)
	_old = {"canvas": TerrainService.get_canvas(), "district": GridManager.district_settings(), "services": {}}
	for key: StringName in [&"environment", &"ground_cover", &"climbers", &"climber_view", &"path_surfaces", &"fences", &"buildings", &"parcels"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	EconomyManager.reset()
	EconomyManager.set_balance_cents(1_000_000)
	CommandStack.clear()
	_wind = EnvironmentService.new()
	_wind.settings_path = "user://test_bm10_2_t.cfg"
	ServiceLocator.register(&"environment", _wind)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	TerrainService.register_canvas(_canvas)
	get_tree_root().add_child(_canvas)
	_plants = LandscapePlants.new()
	_canvas.add_child(_plants)
	_plants.set_process(false)
	_plants.cover.set_process(false)
	_tool = TerrainTool.new()
	_tool.set_canvas(_canvas)
	_tool.planted.connect(_plants.sow)
	_heard = []
	(ServiceLocator.get_service(&"presentation") as PresentationService).feedback_posted.connect(_hear)


func _end() -> void:
	(ServiceLocator.get_service(&"presentation") as PresentationService).feedback_posted.disconnect(_hear)
	CommandStack.clear()
	_tool.free()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	ServiceLocator.unregister(&"environment", _wind)
	_wind.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_bm10_2_t.cfg"))
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	GridManager.configure_district(_old["district"])
	EconomyManager.reset()


func _hear(event: Dictionary) -> void:
	_heard.append(event)


func _stroke(mode: int, at: Vector2, radius := 6.0) -> void:
	_tool.set_option(&"mode", TerrainBrush.MODE_LABELS[mode])
	_tool.set_option(&"radius", radius)
	_tool.set_option(&"strength", 1.0)
	_tool.begin_stroke(at)


## Everything waiting is drawn.
func _draw(delta := 0.0) -> void:
	for i in 40:
		_plants._process(delta if i == 0 else 0.0)
		if _plants._dirty.is_empty():
			return


## How many drawn plants carry a moment that is still ahead.
func _growing() -> int:
	var count := 0
	for tile: Vector2i in _plants._growth._ripe:
		for species: String in _plants._growth._ripe[tile]:
			count += (_plants._growth._ripe[tile][species] as Dictionary).size()
	return count if _plants.is_growing() else 0


func _with_moments() -> int:
	var count := 0
	for tile: Variant in _plants._tiles.values():
		if tile is Node3D and is_instance_valid(tile) and not (tile as Node3D).is_queued_for_deletion():
			for node: MultiMeshInstance3D in (tile as Node3D).find_children("*", "MultiMeshInstance3D", true, false):
				count += int(node.multimesh.use_custom_data)
	return count


# --- growing in -------------------------------------------------------------------


func test_only_fresh_planting_grows() -> void:
	_begin()
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(20, 20))
	_draw()
	check_true(_growing() > 5, "the brush plants something that grows")
	check_true(_with_moments() > 0, "the drawn plants know when they are grown")
	check_true(_tool.commit(), "one stroke")
	_draw()
	var first := _growing()
	check_true(first > 5, "the commit does not cut the growth short")
	for i in 40:
		_plants._growth.advance(0.05)
	check_eq(_growing(), 0, "grown after two seconds")
	CommandStack.undo()
	_draw()
	check_eq(_growing(), 0, "undo grows nothing")
	CommandStack.redo()
	_draw()
	check_eq([_growing(), _with_moments()], [0, 0], "redo puts them back at full size")
	# More of the same: only what is added grows.
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(27, 20))
	_draw()
	var all := 0
	for poses: Array in _plants._scatter(Vector2i.ZERO).values():
		all += poses.size()
	check_true(_growing() > 0 and _growing() < all, "those that stood there stay as they are: %d of %d grow" % [_growing(), all])
	_tool.cancel()
	_draw()
	check_eq([_growing(), _with_moments()], [0, 0], "cancelling leaves nothing growing")
	check_false(_plants.is_growing(), "and no clock running")
	_end()


func test_loading_and_demolition_do_not_grow() -> void:
	_begin()
	_stroke(TerrainBrush.Mode.WOODLAND, Vector2(-20, 10), 16.0)
	_tool.commit()
	_draw()
	check_true(_growing() > 0, "a wood grows")
	_plants._growth.finish()
	var saved := _canvas.save_state()
	check_eq(_canvas.load_state(saved), OK, "loaded")
	_draw()
	check_eq(_growing(), 0, "a loaded wood stands there")
	_plants._construction_changed([Rect2(-40, -10, 40, 40)] as Array[Rect2])
	_draw()
	check_eq(_growing(), 0, "trees uncovered by a demolition stand there")
	# A tile that waits for a load and is painted in the same frame counts as loaded.
	_canvas.cover_changed.emit(GridManager.get_bounds())
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(20, 20))
	_draw()
	check_eq(_growing(), 0, "a load is never taken for planting")
	_tool.cancel()
	_end()


func test_calm_and_low_quality_plant_at_full_size() -> void:
	_begin()
	_wind.set_reduced_motion(true)
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(20, 20))
	_tool.commit()
	_draw()
	check_eq([_growing(), _with_moments()], [0, 0], "reduced motion: there at once")
	_wind.set_reduced_motion(false)
	_wind.set_quality(&"low")
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(-20, 20))
	_tool.commit()
	_draw()
	check_eq(_growing(), 0, "low quality: there at once")
	_wind.set_quality(&"medium")
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(-20, -20))
	_tool.commit()
	_draw()
	check_true(_plants.is_growing(), "growing again")
	_wind.set_reduced_motion(true)
	check_false(_plants.is_growing(), "choosing calm ends a growth under way")
	_end()


func test_the_shaders_default_to_a_grown_plant() -> void:
	for name: String in PLANT_SHADERS:
		var text := FileAccess.get_file_as_string("res://assets/build-mode/vegetation/%s.gdshader" % name)
		check_true(text.contains("uniform float grow_clock = 0.0;"), "%s: the clock starts at 0" % name)
		check_true(text.contains("max(INSTANCE_CUSTOM.x - grow_clock, 0.0)"), "%s: no moment means grown" % name)
		check_true(text.contains("GROW_RATE = 1.0 / %.2f" % PlantGrowth.SECONDS), "%s: as long as PlantGrowth says" % name)
		check_false(text.contains("instance uniform"), "%s: no instance uniform, the engine has room for 4096" % name)
		check_true(text.find("VERTEX *= smoothstep") > text.find("wind_vertex(VERTEX"), "%s: scaled about the root, after the wind" % name)


# --- wind -------------------------------------------------------------------------


func test_roots_never_move() -> void:
	for species: StringName in [&"turf", &"grass", &"tall", &"seed", &"daisy", &"bloom_red", &"fern", &"shrub", &"weed"]:
		var arrays := CoverMeshes.mesh(species).surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var weights := _weights(arrays[Mesh.ARRAY_CUSTOM0])
		var at_root := 0.0
		var nod := 0.0
		for i in points.size():
			if points[i].y <= 0.0:
				at_root = maxf(at_root, maxf(absf(weights[i].r), absf(weights[i].g)))
			nod = maxf(nod, weights[i].g)
		check_almost(at_root, 0.0, 0.0001, "%s: the root stands" % species)
		check_eq(nod > 0.005, species not in [&"turf", &"grass", &"weed"], "%s: nods only if it is tall or flowers (%.3f m)" % [species, nod])


## CUSTOM0 as four half floats, packed in bytes or in floats.
func _weights(raw: Variant) -> Array[Color]:
	var bytes: PackedByteArray = raw if raw is PackedByteArray else (raw as PackedFloat32Array).to_byte_array()
	var out: Array[Color] = []
	for at in range(0, bytes.size(), 8):
		out.append(Color(bytes.decode_half(at), bytes.decode_half(at + 2), bytes.decode_half(at + 4), bytes.decode_half(at + 6)))
	return out


func test_hanging_ends_share_the_wind() -> void:
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var plain: ShaderMaterial = Library.material(&"ivy")
	var loose := ClimberMesher.loose_material(plain)
	check_eq(loose, ClimberMesher.loose_material(plain), "one twin per material")
	check_ne(loose, plain, "a twin, so the leaves on the wall keep theirs")
	check_eq(loose.get_shader_parameter(&"hanging"), 1.0, "the twin hangs")
	check_true(plain.get_shader_parameter(&"hanging") in [null, 0.0], "the leaves do not")
	wind.advance(0.05)
	check_eq(loose.get_shader_parameter(&"wind_phase"), plain.get_shader_parameter(&"wind_phase"), "both feel the same breeze")
	var text := FileAccess.get_file_as_string("res://assets/build-mode/climbers/climber.gdshader")
	check_false(text.contains("instance uniform"), "no instance uniform")


func test_no_shader_asks_the_clock_for_wind() -> void:
	for path: String in ["res://systems/terrain/shaders/terrain_surface.gdshader", "res://systems/terrain/shaders/ground_cover.gdshader", "res://assets/build-mode/climbers/climber.gdshader"]:
		var words := RegEx.create_from_string("\\bTIME\\b")
		check_eq(words.search(FileAccess.get_file_as_string(path)), null, "%s has no wind of its own" % path.get_file())


func test_climber_gestures_are_told() -> void:
	_begin()
	var tool := ClimberTool.new()
	var on := {"surface": {"origin": Vector3(2, 0, 3), "along": Vector3.RIGHT, "up": Vector3.UP}, "uv": Vector2(1.5, 0.8)}
	check_eq(ClimberTool._spot(on, 0.0), Vector3(3.5, 0, 3), "a plant's root is at the foot of the wall")
	tool._report(&"prune", {"position": ClimberTool._spot(on, 0.8)}, 0.3)
	tool._report(&"prune", {}, 0.3)
	check_eq(_heard.map(_short), [[&"terrain", &"prune", &"accepted", &"climber"]], "one event, none without a place")
	check_eq(_heard[0]["at"], Vector3(3.5, 0.8, 3), "where it was cut")
	tool.free()
	_end()


# --- events and dust ----------------------------------------------------------------


func test_a_stroke_tells_and_changes_nothing_else() -> void:
	_begin()
	var clock := [GameClock.get_hour(), GameClock.get_day(), GameClock.get_month(), GameClock.get_year(), GameClock.speed_index]
	var money := EconomyManager.get_balance_cents()
	var cover := _canvas.cover.get_data()
	_tool._reported_ms = -100000
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(20, 20))
	check_eq(_heard.map(_short), [[&"terrain", &"plant", &"stroke", &"flower"]], "the first touch is told")
	_tool.tick_stroke(1.0 / 30.0)
	check_eq(_heard.size(), 1, "a held brush that changes nothing is silent")
	_tool.cancel()
	check_eq(_short(_heard[-1])[2], &"cancelled", "a cancel is told")
	check_eq(_canvas.cover.get_data(), cover, "and the paint is as before")
	_stroke(TerrainBrush.Mode.FLOWERS, Vector2(20, 20))
	_tool.commit()
	check_eq(_heard.filter(func(e: Dictionary) -> bool: return e["phase"] == &"accepted").size(), 1, "one accepted event for one step")
	check_eq(CommandStack.get_undo_count(), 1, "one step")
	var heard := _heard.size()
	CommandStack.undo()
	CommandStack.redo()
	check_eq(_heard.size(), heard, "undo and redo are the stack's to tell")
	_stroke(TerrainBrush.Mode.CLEARING, Vector2(20, 20))
	_tool.commit()
	check_eq(_short(_heard[-1]), [&"terrain", &"remove", &"accepted", &"vegetation"], "clearing takes plants away")
	check_eq(EconomyManager.get_balance_cents(), money, "planting is free and so is its dust")
	check_eq([GameClock.get_hour(), GameClock.get_day(), GameClock.get_month(), GameClock.get_year(), GameClock.speed_index], clock, "the clock stands")
	_end()


func _short(event: Dictionary) -> Array:
	return [event["source"], event["verb"], event["phase"], event["material"]]


func test_paths_and_fences_are_told_by_their_services() -> void:
	_begin()
	var paths := Paths.new()
	var fences := Fences.new()
	paths.lay(&"old", &"dirt", PackedVector2Array([Vector2(0, 0), Vector2(10, 0)]))
	ServiceLocator.register(&"path_surfaces", paths)
	ServiceLocator.register(&"fences", fences)
	var teller := GroundEvents.new()
	get_tree_root().add_child(teller)
	teller._bind()
	# Without a command: a load, or a house that cut a path.
	paths.lay(&"loaded", &"gravel", PackedVector2Array([Vector2(0, 5), Vector2(10, 5)]))
	teller._flush()
	check_eq(_heard.size(), 0, "loading is silent")
	paths.lay(&"new", &"gravel", PackedVector2Array([Vector2(0, 9), Vector2(30, 9)]))
	teller._on_committed(EditorCommand.new(&"road"))
	teller._flush()
	check_eq(_heard.map(_short), [[&"path", &"path", &"accepted", &"gravel"]], "a gravel path")
	var spots: PackedVector3Array = _heard[0]["points"]
	check_true(spots.size() > 10 and spots.size() <= GroundEvents.MAX_SPOTS + 1, "%d places along it" % spots.size())
	for spot in spots:
		check_almost(spot.z, 9.0, 0.001, "only along the new one")
	paths.surfaces_changed.emit(Rect2(0, 0, 30, 10))
	teller._on_committed(EditorCommand.new(&"place_building"))
	teller._flush()
	check_eq(_heard.size(), 1, "a house beside a path is no path")
	fences.records[&"f1"] = {"id": &"f1", "kind": &"stone", "points": PackedVector2Array([Vector2(0, 20), Vector2(6, 20)])}
	fences.fences_changed.emit(Rect2(0, 19, 6, 2), [&"f1"])
	teller._on_committed(EditorCommand.new(&"fence"))
	teller._flush()
	check_eq(_short(_heard[-1]), [&"fence", &"fence", &"accepted", &"stone"], "a stone wall")
	fences.records.clear()
	fences.fences_changed.emit(Rect2(0, 19, 6, 2), [&"f1"])
	teller._on_committed(EditorCommand.new(&"fence"))
	teller._flush()
	check_eq(_short(_heard[-1]), [&"fence", &"remove", &"accepted", &"stone"], "and its removal")
	check_true(_heard[-1]["nowhere"], "which raises no dust")
	teller.free()
	ServiceLocator.unregister(&"path_surfaces", paths)
	ServiceLocator.unregister(&"fences", fences)
	_end()


func test_dust_scales_and_stops() -> void:
	_begin()
	var puffs := GroundPuffs.new()
	get_tree_root().add_child(puffs)
	var full := puffs.budget(Vector3.ZERO, 1.0)
	check_true(full > puffs.budget(Vector3.ZERO, 0.0) and puffs.budget(Vector3.ZERO, 0.0) > 0, "more for more")
	_wind.set_quality(&"low")
	check_true(puffs.budget(Vector3.ZERO, 1.0) < full, "less at low quality")
	_wind.set_quality(&"medium")
	GroundEvents.post(&"path", &"accepted", &"gravel", Vector3.ZERO, 0.8, &"path")
	var after := puffs.emitted
	check_true(after > 0, "gravel dust")
	GroundEvents.post(&"raise", &"accepted", &"brick", Vector3.ZERO, 0.8, &"builder")
	GroundEvents.post(&"path", &"undone", &"gravel", Vector3.ZERO, 0.8, &"path")
	GroundEvents.post(&"path", &"cancelled", &"gravel", Vector3.ZERO, 0.8, &"path")
	GroundEvents.post(&"remove", &"accepted", &"gravel", Vector3.ZERO, 0.8, &"path", {"nowhere": true})
	check_eq(puffs.emitted, after, "none for the builder's own world, an undo, a cancel or a place that is gone")
	_wind.set_reduced_motion(true)
	GroundEvents.post(&"path", &"accepted", &"gravel", Vector3.ZERO, 0.8, &"path")
	check_eq(puffs.emitted, after, "none with reduced motion")
	puffs.free()
	_end()
