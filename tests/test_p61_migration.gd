extends "res://tests/TestCase.gd"
## P6.1 — save migration coverage.
##
## The build writes SaveGame.CURRENT_SAVE_VERSION == 2, so:
##   v1 file  -> migrates to v2 -> loads every section;
##   v2 file  -> loads as written;
##   v3 file  -> refused whole (ERR_FILE_UNRECOGNIZED) with nothing applied.
## v2 is the current format (data/SaveGame.gd: CURRENT_SAVE_VERSION = 2), so a v3
## file was written by a build this one cannot know. Refusing it whole is correct
## behaviour, not a missing migration step: a v3 file cannot "load" on a v2 build
## without inventing a step that does not exist (skills/01 §5b: a rename/format
## change is a version bump plus a step). The test name says so on purpose.
##
## Fixtures are real .res files written under a per-process folder, built from the
## shapes the earlier builds wrote (v1: sections only; v2: + absent and
## provider_versions), then loaded through SaveService, not through the builder.

const SECTION_IDS := [
	&"terrain", &"roads", &"parcels", &"buildings", &"props", &"state", &"economy", &"clock",
]

## Set in run_all() to paths this process owns: two suites on one checkout share
## user://, so a fixed slot or folder lets one run delete the other's fixtures.
var FIXTURE_DIR := ""
var SLOT := &""

var _ids_baseline: Dictionary = {}
var _ids_captured := false


func run_all() -> Dictionary:
	if not _ids_captured:
		_ids_baseline = Ids.snapshot()
		_ids_captured = true
	SLOT = session_slot("p61_migration")
	FIXTURE_DIR = session_dir("p61_fixtures")
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	_dispose_everything()
	_clean_fixtures()
	# The cleanup assertions ran after super() took its snapshot; publish the live totals.
	result["assertions"] = _assertions
	result["failures"] = _failures
	return result


func _begin() -> void:
	SaveSlots.ensure_parent(SaveSlots.path_for(SLOT))
	SaveSlots.delete_slot(SLOT)
	CommandStack.clear()
	EconomyManager.reset()
	GameClock.reset(1)
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.set_district_name("Blockscape")
	GameState.set_population(0)
	RoadService.set_network(null)
	SaveService.unregister_provider(&"parcels")
	SaveService.unregister_provider(&"buildings")
	SaveService.mark_clean()
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)


func _fixture_path(name: String) -> String:
	return FIXTURE_DIR.path_join(name + ".res")


## Remove every fixture and prove the folder is empty afterwards. The old helper
## ignored remove_absolute()'s error, so a failed removal was silent.
func _clean_fixtures() -> void:
	var directory := DirAccess.open(FIXTURE_DIR)
	if directory != null:
		for file_name in directory.get_files():
			var path := FIXTURE_DIR.path_join(file_name)
			check_eq(DirAccess.remove_absolute(path), OK, "fixture '%s' is removed" % file_name)
			check_false(FileAccess.file_exists(path), "fixture '%s' is gone from disk" % file_name)
	check_eq(_fixture_file_count(), 0, "the fixture directory is empty afterwards")
	if DirAccess.dir_exists_absolute(FIXTURE_DIR):
		check_eq(DirAccess.remove_absolute(FIXTURE_DIR), OK, "the fixture directory is removed")
	check_false(DirAccess.dir_exists_absolute(FIXTURE_DIR), "the fixture directory is absent afterwards")
	if SLOT != &"":
		SaveSlots.delete_slot(SLOT)


func _fixture_file_count() -> int:
	var directory := DirAccess.open(FIXTURE_DIR)
	if directory == null:
		return 0
	return directory.get_files().size()


func _write_fixture(name: String, game: SaveGame) -> Error:
	return ResourceSaver.save(game, _fixture_path(name))


## A v1 file: sections only, no district header, no absent list, no provider versions.
func _v1_file() -> SaveGame:
	var game := SaveGame.new()
	game.save_version = 1
	game.sections = {
		&"clock": {
			"sim_ticks": 400,
			"game_ticks": 380,
			"speed_index": 2,
			"last_nonzero_speed": 2,
		},
		&"state": {
			"mode": GameState.Mode.BUILD,
			"play_state": GameState.PlayState.PLAYING,
			"scenario_id": "quiet_residential_haven",
			"district_name": "Old Town",
			"founded_year": 1999,
			"population": 321,
		},
		&"economy": {
			"balance_cents": 7_000_000,
			"hourly_cashflow_cents": 0,
			"is_infinite_funds": false,
		},
	}
	return game


func test_v1_fixture_file_loads_and_is_rewritten_as_v2() -> void:
	_begin()
	var game := _v1_file()
	check_eq(_write_fixture("v1", game), OK, "the v1 fixture writes")
	var path := _fixture_path("v1")
	check_true(FileAccess.file_exists(path), "the v1 file exists on disk")
	check_eq(_magic(path), "RSRC", "fixtures are binary Resources, not JSON")
	var reread := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(reread != null, "the v1 file is a SaveGame")
	if reread != null:
		check_eq(reread.save_version, 1, "and carries version 1")
		check_eq(reread.provider_versions.size(), 0, "a v1 file has no provider version table")

	GameClock.reset(1)
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_eq(SaveService.load_from(path), OK, "the v1 file loads")
	check_eq(GameClock.get_tick(), 400, "the clock section is applied")
	check_eq(GameClock.get_speed_index(), 2, "including its speed")
	check_eq(EconomyManager.get_balance_cents(), 7_000_000, "the economy section is applied")
	check_eq(GameState.mode, GameState.Mode.BUILD, "the state section is applied")
	check_eq(GameState.district_name, "Old Town", "the district name survives")
	check_eq(GameState.population, 321, "the population survives")
	check_eq(String(GameState.scenario_id), "quiet_residential_haven", "the scenario id survives")
	check_eq(SaveService.get_last_migrations().size(), 0, "v1 provider versions become 1, so no per-section hop runs")

	check_eq(SaveService.save_to(path), OK, "re-saving rewrites the file")
	var rewritten := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(rewritten != null, "the rewritten file reads")
	if rewritten != null:
		check_eq(rewritten.save_version, SaveGame.CURRENT_SAVE_VERSION, "rewritten at the current version")
		check_eq(rewritten.get_provider_version(&"clock"), 1, "with a provider version for clock")
		check_eq(rewritten.get_provider_version(&"state"), 1, "for state")
		check_eq(rewritten.get_provider_version(&"economy"), 1, "and for economy")


func test_v2_fixture_file_loads_as_written() -> void:
	_begin()
	var game := SaveGame.new()
	game.district_name = "New Town"
	game.scenario_id = &"career"
	game.founded_year = 2026
	game.sections = {
		&"clock": {"sim_ticks": 60, "game_ticks": 60, "speed_index": 1, "last_nonzero_speed": 1},
		&"state": {"mode": GameState.Mode.DATA, "district_name": "New Town", "population": 42},
		&"economy": {"balance_cents": 1_234_567, "is_infinite_funds": false},
	}
	game.absent = [&"terrain", &"roads"]
	game.provider_versions = {&"clock": 1, &"state": 1, &"economy": 1}
	check_eq(game.save_version, SaveGame.CURRENT_SAVE_VERSION, "a new fixture is v2")
	check_eq(_write_fixture("v2", game), OK, "the v2 fixture writes")
	var path := _fixture_path("v2")
	check_eq(SaveService.load_from(path), OK, "the v2 file loads")
	check_eq(GameClock.get_tick(), 60, "the clock is applied")
	check_eq(EconomyManager.get_balance_cents(), 1_234_567, "the balance is applied")
	# HUD v2 (PROPOSAL.md §8.1): a save that stored DATA opens in Community.
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "a saved DATA mode opens in Community")
	check_eq(GameState.district_name, "New Town", "the name is applied")
	check_eq(GameState.population, 42, "the population is applied")
	var on_disk := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(on_disk != null, "the file still reads")
	if on_disk != null:
		check_true(on_disk.was_absent(&"terrain"), "the absent list survives the file")
		check_eq(on_disk.district_name, "New Town", "the district header survives")


## v2 is the current format. A v3 file is refused whole and nothing is applied;
## that is the correct behaviour, not a gap in the migration chain.
func test_a_v3_fixture_is_refused_whole_because_v2_is_current() -> void:
	_begin()
	var game := _v1_file()
	game.save_version = 3
	game.sections[&"clock"]["sim_ticks"] = 9_999
	check_eq(_write_fixture("v3", game), OK, "the v3 fixture writes")
	var path := _fixture_path("v3")
	GameClock.reset(1)
	GameClock.advance(1.0)
	var before := GameClock.get_tick()
	check_eq(before, 20, "the live clock is at 20 ticks")

	var events: Array = []
	var record := func(ok: bool) -> void:
		events.append(ok)
	EventBus.save_completed.connect(record)
	var error := SaveService.load_from(path)
	EventBus.save_completed.disconnect(record)
	check_eq(error, ERR_FILE_UNRECOGNIZED, "a newer file is refused, not guessed")
	check_eq(GameClock.get_tick(), before, "no section of it is applied")
	check_eq(events.size(), 1, "the refusal reports once")
	if events.size() == 1:
		check_false(bool(events[0]), "save_completed(false)")

	var newer := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(newer != null, "the file is still a valid Resource")
	if newer != null:
		check_eq(newer.save_version, 3, "and still says version 3")
		check_eq(SaveMigration.upgrade(newer, 4), ERR_INVALID_DATA, "there is no 3 -> 4 step to run")
		check_eq(SaveMigration.upgrade(newer, 2), ERR_FILE_UNRECOGNIZED, "and a v3 file cannot go down a version")


func test_upgrade_chain_edge_cases() -> void:
	_begin()
	var game := _v1_file()
	check_eq(SaveMigration.upgrade(game, 1), OK, "upgrading to the version it already is does nothing")
	check_eq(game.save_version, 1, "the version is untouched")
	check_eq(SaveMigration.upgrade(game, 2), OK, "v1 -> v2")
	check_eq(game.save_version, 2, "the version is 2")
	check_eq(game.get_provider_version(&"clock"), 1, "every v1 section is recorded as provider version 1")
	check_eq(SaveMigration.upgrade(game, 2), OK, "a second upgrade is a no-op")
	check_eq(SaveMigration.upgrade(null), ERR_INVALID_PARAMETER, "no file is not a migration")
	var gap := SaveGame.new()
	gap.save_version = 2
	check_eq(SaveMigration.upgrade(gap, 5), ERR_INVALID_DATA, "a missing 2 -> 5 step is an error")
	check_eq(gap.save_version, 2, "and leaves the file where it was")
	var fresh := SaveGame.new()
	fresh.save_version = 2
	fresh.sections = {&"clock": {"sim_ticks": 1}}
	check_eq(SaveMigration.upgrade(fresh, 2), OK, "a current file needs no step")
	check_eq(fresh.get_provider_version(&"clock"), 0, "and gains no invented version entry")


func test_a_v1_city_loads_every_section() -> void:
	_begin()
	var city := _build_city()
	var parcels := city["parcels"] as ParcelManager
	var network := city["network"] as RoadNetwork
	var registry := city["buildings"] as BuildingRegistry
	check_eq(parcels.get_count(), 2, "two parcels in the city")
	check_eq(network.get_segment_count(), 3, "three segments in the city")
	check_eq(registry.get_count(), 1, "one building in the city")
	EconomyManager.set_balance_cents(4_321_000)
	GameClock.reset(1)
	GameClock.advance(2.0) ## 40 ticks
	GameState.set_district_name("Migrated")

	var collect := SaveService.collect_save()
	# Turn the current file into the shape a v1 build wrote: no header table, no absent.
	collect.save_version = 1
	collect.provider_versions.clear()
	collect.absent.clear()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(collect, path), OK, "the v1-shaped city writes")

	# The load replaces the district, so every provider it must clear or fill has to
	# exist first (SaveService refuses data with no owner, and cannot fill a null one).
	_dispose_city(city)
	var reborn := _build_city(false)
	check_eq(SaveService.load_from(path), OK, "the v1-shaped city loads")
	var reborn_parcels := reborn["parcels"] as ParcelManager
	var reborn_network := reborn["network"] as RoadNetwork
	var reborn_registry := reborn["buildings"] as BuildingRegistry
	check_eq(reborn_parcels.get_count(), 2, "both parcels restored")
	check_eq(reborn_network.get_segment_count(), 3, "all three segments restored")
	check_eq(reborn_registry.get_count(), 1, "the building restored")
	check_eq(EconomyManager.get_balance_cents(), 4_321_000, "the treasury restored to the cent")
	check_eq(GameClock.get_tick(), 40, "the clock restored")
	check_eq(GameState.district_name, "Migrated", "the district name restored")
	check_true(reborn_parcels.get_parcel(&"parcel_m1") != null, "the first parcel id restored")
	check_true(reborn_network.get_segment(&"seg_m1") != null, "the first segment id restored")
	check_true(reborn_registry.get_instance(&"bld_m1") != null, "the building id restored")
	check_true(SaveService.get_last_migrations().is_empty(), "v1 provider versions matched, so nothing needed a hook")

	# All eight expected sections round-trip, not six. The P6.1 version of this test
	# built only parcels, roads and buildings, so a terrain or prop regression could
	# not be caught here (P6.1.check §5.8).
	var reloaded := SaveService.collect_save()
	for section_id in SECTION_IDS:
		check_true(reloaded.sections.has(section_id), "section '%s' is in the reloaded save" % section_id)
		check_false(reloaded.was_absent(section_id), "section '%s' is not recorded absent" % section_id)
		var want: Dictionary = collect.sections[section_id]
		var got: Dictionary = reloaded.sections[section_id]
		# Every field is compared, including the buildings revision counter: lane B
		# restored it in BuildingRegistry.load_state(), so this test catches a regression
		# there instead of masking it.
		check_eq(hash_of(got), hash_of(want), "section '%s' round-trips byte for byte" % section_id)
		check_eq(count_differences(got, want, String(section_id)), 0, "section '%s' has no differing field" % section_id)
	check_eq(int(reloaded.get_section(&"terrain")["resolution"]), 33, "the terrain section keeps its resolution")
	check_eq((reloaded.get_section(&"terrain")["heightmap"] as PackedByteArray).size(), 33 * 33 * 4, "and its full heightmap")
	check_eq((reloaded.get_section(&"props")["props"] as Array).size(), 1, "the prop section keeps its row")
	_dispose_city(reborn)
	SaveSlots.delete_slot(SLOT)


func test_a_v1_terrain_section_round_trips() -> void:
	_begin()
	var config := TerrainConfig.new()
	config.resolution = 65
	config.mesh_grid = 32
	config.chunk_count = 8
	var canvas := TerrainCanvas.new()
	canvas.configure(config, false)
	var region := canvas.get_height_region(Rect2i(10, 10, 8, 8))
	for index in region.size():
		region[index] = 1.5 + float(index) * 0.01
	canvas.set_height_region(Rect2i(10, 10, 8, 8), region)
	var section := canvas.save_state()
	check_eq(int(section["resolution"]), 65, "the section records the small map")
	check_eq((section["heightmap"] as PackedByteArray).size(), 65 * 65 * 4, "the heightmap is resolution squared x 4 bytes")
	check_true(int(section["revision"]) >= 1, "the edit bumped the revision")

	var game := SaveGame.new()
	game.save_version = 1
	game.sections = {&"terrain": section}
	var path := _fixture_path("v1_terrain")
	check_eq(ResourceSaver.save(game, path), OK, "a v1 file with terrain writes")
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(loaded != null, "the terrain fixture reads")
	if loaded != null:
		check_eq(SaveMigration.upgrade(loaded), OK, "it migrates to the current version")
		check_eq(loaded.get_provider_version(&"terrain"), 1, "terrain is recorded as provider version 1")
		var restored := TerrainCanvas.new()
		restored.configure(config, false)
		check_eq(restored.load_state(loaded.get_section(&"terrain")), OK, "the terrain section loads")
		check_eq(restored.get_resolution(), 65, "the resolution is restored")
		check_eq(restored.get_height_bytes(), canvas.get_height_bytes(), "the heightmap is byte-identical")
		check_almost(restored.get_height_at(0.0, 0.0), canvas.get_height_at(0.0, 0.0), 0.0001, "a sampled height matches")
		check_eq(restored.get_revision(), int(section["revision"]), "the revision is restored")
		restored.free()
	canvas.free()


func test_a_malformed_section_is_skipped_not_fatal() -> void:
	_begin()
	var game := _v1_file()
	game.sections[&"parcels"] = {"parcels": "not an array"}
	game.sections[&"buildings"] = "not a dictionary"
	var path := _fixture_path("malformed")
	check_eq(_write_fixture("malformed", game), OK, "the malformed fixture writes")
	# No parcel/building provider is registered here, so both sections are extra data
	# without an owner: the load must fail cleanly, never crash.
	var error := SaveService.load_from(path)
	check_eq(error, ERR_INVALID_DATA, "data without a provider fails the load cleanly")
	check_true(SaveService.is_dirty(), "and the session is not called clean")
	check_eq(GameClock.get_tick(), 400, "the sections that do have providers are still applied")


# --- helpers ----------------------------------------------------------------


func _build_city(with_content: bool = true) -> Dictionary:
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	var network := RoadNetwork.new()
	get_tree_root().add_child(network)
	RoadService.set_network(network)
	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)
	# Props register themselves under &"props" in setup(); the terrain canvas registers
	# &"terrain" in _ready(), so it must be configured before it enters the tree.
	var props := PropField.new()
	get_tree_root().add_child(props)
	props.setup(null)
	var terrain := TerrainCanvas.new()
	var config := TerrainConfig.new()
	config.resolution = 33
	config.mesh_grid = 16
	config.chunk_count = 4
	terrain.configure(config, false)
	get_tree_root().add_child(terrain)
	var city := {
		"parcels": parcels, "network": network, "buildings": registry,
		"terrain": terrain, "props": props,
	}
	if not with_content:
		return city

	var first := ZoneParcel.new()
	first.id = &"parcel_m1"
	first.assign_polygon(_square(Vector2(-60.0, -30.0), 30.0), 0.0)
	parcels.add_parcel(first)
	var second := ZoneParcel.new()
	second.id = &"parcel_m2"
	second.zone = ZoneParcel.Zone.COMMERCIAL
	second.assign_polygon(_square(Vector2(30.0, 30.0), 20.0), 0.0)
	parcels.add_parcel(second)

	var profile := RoadProfile.new()
	profile.sanitise()
	profile.recompute_cost()
	var a := network.add_node(Vector3(-40.0, 0.0, 0.0), &"node_m1")
	var b := network.add_node(Vector3(0.0, 0.0, 0.0), &"node_m2")
	var c := network.add_node(Vector3(40.0, 0.0, 0.0), &"node_m3")
	network.add_segment(a.id, b.id, profile, PackedVector3Array(), &"seg_m1")
	network.add_segment(b.id, c.id, profile, PackedVector3Array(), &"seg_m2")
	network.add_segment(c.id, a.id, profile, PackedVector3Array(), &"seg_m3")

	var instance := BuildingInstance.new()
	instance.id = &"bld_m1"
	instance.blueprint = _box_blueprint()
	instance.blueprint_id = instance.blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(10.0, 0.0, 10.0))
	registry.add(instance)

	# A raised patch and one prop, so the two sections the old test skipped carry real
	# data instead of an empty {}.
	terrain.generate_landscape(99, false)
	var region := terrain.get_height_region(Rect2i(8, 8, 6, 6))
	for index in region.size():
		region[index] = 1.0 + float(index) * 0.02
	terrain.set_height_region(Rect2i(8, 8, 6, 6), region)
	props.add_prop({
		"id": &"prop_m1", "entry_id": &"bench", "position": Vector3(4.0, 0.0, 4.0),
		"rotation_deg": 0.0, "parcel_id": &"parcel_m1",
	})
	return city


func _dispose_city(city: Dictionary) -> void:
	var network := city.get("network") as RoadNetwork
	if network != null and RoadService.get_network() == network:
		RoadService.set_network(null)
	var registry := city.get("buildings") as BuildingRegistry
	if registry != null:
		registry.shutdown()
	var props := city.get("props") as PropField
	if props != null:
		SaveService.unregister_provider(&"props", props)
		_dispose(props)
	_dispose(city.get("terrain") as Node)
	_dispose(city.get("parcels") as Node)
	_dispose(network)
	_dispose(registry)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _dispose_everything() -> void:
	RoadService.set_network(null)
	SaveService.unregister_provider(&"parcels")
	SaveService.unregister_provider(&"buildings")


func _box_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"migration_box"
	blueprint.name = "Migration Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 15.0, 10.0), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _square(origin: Vector2, size: float) -> PackedVector2Array:
	return PackedVector2Array([
		origin,
		origin + Vector2(size, 0.0),
		origin + Vector2(size, size),
		origin + Vector2(0.0, size),
	])


func _magic(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var magic := file.get_buffer(4)
	file.close()
	return magic.get_string_from_ascii()



