extends "res://tests/TestCase.gd"
## P2.2 — the persistence contract (skills/01 §5b) end to end.
##
## These tests drive the real providers (ParcelManager, RoadNetwork through
## RoadService, BuildingRegistry, the core autoloads), not hand-made fakes, because
## the failure that matters is a section that saves and silently does not come back.
## The one fake provider is deliberate: it proves SaveService itself observes ids and
## skips absent sections, even when a provider forgets.

const SLOT := &"test_save_slot"
## A saved entity id with its own prefix, so the observe-after-load assertion does
## not depend on another prefix's counter.
const PROBE_ID := &"saveprobe_2a"

## The Ids counters as the previous test file left them. Captured on the first
## _begin() so every test in this file starts from the same table. The bool is the
## sentinel, not `is_empty()`: an empty table is a real state, not "not captured".
var _ids_baseline: Dictionary = {}
var _ids_captured := false


## Ids counters are static and process-wide, and this file generates parcels,
## buildings, roads and probe ids. Snapshot around the whole run so the next test
## file starts exactly where this one found the counters (check §5.6), and fail the
## run if the restore ever stops putting them back.
func run_all() -> Dictionary:
	var before := Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(before)
	if Ids.snapshot() != before:
		(result["failures"] as Array).append("run_all :: Ids counters were not restored")
		result["assertions"] = int(result.get("assertions", 0)) + 1
	return result


# --- fakes ------------------------------------------------------------------


class FakeProvider extends Node:
	var state: Dictionary = {}
	var loaded: Array = []
	var version := 1

	func get_save_version() -> int:
		return version

	func save_state() -> Dictionary:
		return state

	func load_state(p_state: Dictionary) -> Error:
		loaded.append(p_state)
		return OK


class FailingProvider extends Node:
	func get_save_version() -> int:
		return 1

	func save_state() -> Dictionary:
		return {"value": 1}

	func load_state(_state: Dictionary) -> Error:
		return ERR_INVALID_DATA


## A provider that owns its own upgrade step: the seam's real shape, so the facade
## never has to read a section's keys.
class MigratingProvider extends FakeProvider:
	func migrate_state(from_version: int, state: Dictionary) -> Dictionary:
		return {"parcels": state.get("parcels", []), "migrated_from": from_version}


class CountingCommand extends EditorCommand:
	var executions := 0

	func execute() -> bool:
		executions += 1
		return true

	func undo() -> bool:
		executions -= 1
		return true


# --- resource and path basics ------------------------------------------------


func test_save_file_version_agrees_with_the_facade() -> void:
	check_eq(SaveService.SAVE_VERSION, SaveGame.CURRENT_SAVE_VERSION, "one version constant")
	check_eq(SaveGame.CURRENT_SAVE_VERSION, 2, "v2 is the shape this build writes")
	var game := SaveGame.new()
	check_eq(game.save_version, SaveGame.CURRENT_SAVE_VERSION, "a new save starts current")
	check_false(game.has_section(&"parcels"), "no sections by default")
	check_false(game.was_absent(&"parcels"), "nothing absent by default")
	check_eq(game.get_section(&"parcels"), {}, "a missing section reads as empty")


func test_slots_cannot_escape_the_save_directory() -> void:
	check_eq(SaveSlots.path_for(&"autosave"), "user://saves/autosave.res", "the slot path")
	check_true(SaveSlots.is_valid_slot(&"autosave"), "a plain slot is valid")
	check_true(SaveSlots.is_valid_slot(&"slot-2_2026"), "letters, digits, dash and underscore")
	check_false(SaveSlots.is_valid_slot(&""), "empty is refused")
	check_false(SaveSlots.is_valid_slot(&"../autosave"), "a traversal is refused")
	check_false(SaveSlots.is_valid_slot(&"Auto Save"), "uppercase and spaces are refused")
	check_false(SaveSlots.is_valid_slot(&"slot.tres"), "a dot is refused")
	check_false(SaveSlots.is_valid_slot(StringName("a".repeat(SaveSlots.MAX_SLOT_LENGTH + 1))), "too long is refused")
	check_eq(SaveService.save_slot(&""), ERR_INVALID_PARAMETER, "an invalid slot is not written")
	check_eq(SaveService.load_slot(&""), ERR_INVALID_PARAMETER, "an invalid slot is not loaded")
	check_eq(SaveSlots.size_bytes(SaveSlots.path_for(&"never_written")), -1, "a missing file has no size")


# --- the round trip that matters --------------------------------------------


func test_round_trip_of_a_synthetic_city() -> void:
	_begin()
	EconomyManager.set_balance_cents(12_345_678)
	GameClock.reset(1)
	GameClock.advance(3.0) ## 60 real-time steps at 20 Hz
	var saved_tick := GameClock.get_tick()
	var saved_hours := GameClock.get_total_hours()
	check_eq(saved_tick, 60, "the clock advanced 60 real-time steps")

	var city := _build_city()
	var parcels := city["parcels"] as ParcelManager
	var registry := city["buildings"] as BuildingRegistry
	var network := city["network"] as RoadNetwork
	check_eq(parcels.get_count(), 2, "two parcels before the save")
	check_eq(network.get_segment_count(), 3, "three segments before the save")
	check_eq(registry.get_count(), 1, "one building before the save")
	check_eq(CommandStack.get_undo_count(), 0, "the test starts with no history")

	# A command in the history proves the load clears it; a committed command also
	# proves the dirty flag tracks the stack, not a timer.
	check_true(CommandStack.commit(CountingCommand.new()), "a command commits")
	check_eq(CommandStack.get_undo_count(), 1, "one undo entry")
	check_true(SaveService.is_dirty(), "a committed command marks the session dirty")

	var events: Array = []
	var record := func(ok: bool) -> void:
		events.append(ok)
	EventBus.save_completed.connect(record)
	var save_error := SaveService.save_slot(SLOT)
	EventBus.save_completed.disconnect(record)
	check_eq(save_error, OK, "save_slot writes the city")
	check_eq(events.size(), 1, "save_completed fires once")
	if events.size() == 1:
		check_true(bool(events[0]), "save_completed(true)")
	check_false(SaveService.is_dirty(), "a save clears the dirty flag")

	var path := SaveSlots.path_for(SLOT)
	check_true(FileAccess.file_exists(path), "the .res exists on disk")
	check_eq(_magic(path), "RSRC", "binary Resource, not JSON (ADR-009)")
	var size := SaveSlots.size_bytes(path)
	check_true(size > 512, "the save has content (%d bytes)" % size)
	# Measured: a full district with its 256x256 heightmap is 2.1 MB, so a city with
	# no terrain section must stay in the low kilobytes, not megabytes.
	check_true(size < 100_000, "a city without terrain stays small (%d bytes)" % size)
	check_false(FileAccess.file_exists(path.get_basename() + ".tmp.res"), "no temporary file is left behind")

	# Throw the whole live city away, then rebuild empty providers. A section that
	# was not really restored cannot survive this.
	_dispose_city(city)
	GameClock.advance(30.0)
	EconomyManager.set_balance_cents(1)
	var reborn := _build_city(false)
	var reborn_parcels := reborn["parcels"] as ParcelManager
	var reborn_registry := reborn["buildings"] as BuildingRegistry
	var reborn_network := reborn["network"] as RoadNetwork
	check_eq(reborn_parcels.get_count(), 0, "the reload starts from an empty district")
	check_eq(reborn_network.get_segment_count(), 0, "and no roads")

	check_eq(SaveService.load_from(path), OK, "load_from restores the city")
	check_eq(reborn_parcels.get_count(), 2, "two parcels restored")
	check_eq(reborn_network.get_segment_count(), 3, "three segments restored")
	check_eq(reborn_registry.get_count(), 1, "one building restored")
	var lot_a := reborn_parcels.get_parcel(&"parcel_s1")
	check_true(lot_a != null, "the parcel id survives")
	if lot_a != null:
		check_eq(lot_a.zone, ZoneParcel.Zone.RESIDENTIAL, "the zone survives")
		check_eq(lot_a.get_polygon().size(), 4, "the polygon survives")
		check_almost(lot_a.get_area(), 1600.0, 0.01, "the area survives")
	var shell := reborn_registry.get_instance(&"bld_s1")
	check_true(shell != null, "the building id survives")
	if shell != null:
		check_eq(shell.transform.origin, Vector3(5.0, 0.0, 5.0), "the building transform survives")
	var street := reborn_network.get_segment(&"seg_s1")
	check_true(street != null, "the first segment id survives")
	if street != null:
		check_almost(street.get_length(), 40.0, 0.01, "the segment length survives")

	check_eq(CommandStack.get_undo_count(), 0, "a load leaves the command stack empty")
	check_false(CommandStack.can_undo(), "and nothing to undo")
	check_eq(EconomyManager.get_balance_cents(), 12_345_678, "the treasury is restored to the cent")
	check_eq(GameClock.get_tick(), saved_tick, "the real-time tick is restored")
	check_eq(GameClock.get_total_hours(), saved_hours, "the in-game hour is restored")
	check_false(SaveService.is_dirty(), "a load clears the dirty flag")

	_dispose_city(reborn)
	_cleanup_slot()


func test_save_version_newer_than_the_build_is_refused() -> void:
	_begin()
	var path := SaveSlots.path_for(SLOT)
	var game := SaveGame.new()
	game.save_version = SaveGame.CURRENT_SAVE_VERSION + 1
	game.sections[&"clock"] = {
		"sim_ticks": 9_999,
		"game_ticks": 9_999,
		"speed_index": 3,
		"last_nonzero_speed": 3,
	}
	check_eq(ResourceSaver.save(game, path), OK, "the newer file writes")
	GameClock.reset(1)
	GameClock.advance(1.0)
	var before := GameClock.get_tick()

	var events: Array = []
	var record := func(ok: bool) -> void:
		events.append(ok)
	EventBus.save_completed.connect(record)
	var error := SaveService.load_from(path)
	EventBus.save_completed.disconnect(record)
	check_eq(error, ERR_FILE_UNRECOGNIZED, "a newer save is refused")
	check_eq(GameClock.get_tick(), before, "nothing from it is applied")
	check_eq(events.size(), 1, "the refusal reports once")
	if events.size() == 1:
		check_false(bool(events[0]), "save_completed(false)")

	_cleanup_slot()


func test_migration_chain_upgrades_a_v1_save() -> void:
	_begin()
	var game := SaveGame.new()
	game.save_version = 1
	game.sections = {
		&"clock": {
			"sim_ticks": 400,
			"game_ticks": 380,
			"speed_index": 2,
			"last_nonzero_speed": 2,
		},
		&"state": {"district_name": "Old Town", "population": 321},
	}
	check_eq(SaveMigration.upgrade(game), OK, "v1 upgrades to the current version")
	check_eq(game.save_version, SaveGame.CURRENT_SAVE_VERSION, "the version is bumped")
	check_eq(game.get_provider_version(&"clock"), 1, "v1 providers are recorded as version 1")
	check_eq(game.get_section(&"clock").get("sim_ticks", 0), 400, "sections survive untouched")
	check_eq(game.get_section(&"state").get("population", 0), 321, "every section is upgraded")

	var path := SaveSlots.path_for(SLOT)
	var on_disk := SaveGame.new()
	on_disk.save_version = 1
	on_disk.sections = {&"clock": game.sections[&"clock"]}
	check_eq(ResourceSaver.save(on_disk, path), OK, "a v1 file writes")
	check_eq(SaveService.load_from(path), OK, "a v1 file loads through the chain")
	check_eq(GameClock.get_tick(), 400, "the migrated clock section is applied")
	check_eq(GameClock.get_speed_index(), 2, "its speed is applied")

	check_eq(SaveService.save_to(path), OK, "re-saving writes the current format")
	var reread := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(reread != null, "the rewritten file reads")
	if reread != null:
		check_eq(reread.save_version, SaveGame.CURRENT_SAVE_VERSION, "the file is now v2")

	var gap := SaveGame.new()
	gap.save_version = 0
	check_eq(SaveMigration.upgrade(gap), ERR_INVALID_DATA, "a version with no step is refused, not guessed")
	check_eq(SaveMigration.upgrade(null), ERR_INVALID_PARAMETER, "no file is not a migration")

	_cleanup_slot()


func test_absent_provider_is_recorded_not_faked() -> void:
	_begin()
	# This session has no ParcelManager and no BuildingRegistry at all.
	var game := SaveService.collect_save()
	check_true(game.absent.has(&"parcels"), "a missing parcel provider is recorded absent")
	check_false(game.sections.has(&"parcels"), "and no empty section is invented")
	check_true(game.absent.has(&"buildings"), "a missing building registry is recorded absent")
	check_true(game.absent.has(&"roads"), "a road facade with no network is absent, not empty")
	check_false(game.sections.has(&"roads"), "so no empty road section is written")
	check_true(game.sections.has(&"clock"), "the core spine registers itself")
	check_eq(game.get_provider_version(&"clock"), 1, "and reports its provider version")

	# A network with no segments is the other half of the pair: a real, empty section.
	var network := _empty_network()
	RoadService.set_network(network)
	var with_roads := SaveService.collect_save()
	check_true(with_roads.sections.has(&"roads"), "a ready road facade is present")
	check_eq(
		(with_roads.get_section(&"roads").get("segments", []) as Array).size(),
		0,
		"with a real, empty section"
	)
	check_false(with_roads.absent.has(&"roads"), "present-but-empty is not the same as absent")
	RoadService.set_network(null)
	_dispose(network)

	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the save with gaps writes")

	# A provider that exists at load time but has no section in the file must be left
	# alone: handing it {} would wipe live state the save never owned.
	var watcher := FakeProvider.new()
	get_tree_root().add_child(watcher)
	SaveService.register_provider(&"buildings", watcher)
	check_eq(SaveService.load_from(path), OK, "a save with absent sections loads")
	check_eq(watcher.loaded.size(), 1, "the absent section is cleared, not merged or skipped")
	if watcher.loaded.size() == 1:
		check_eq(watcher.loaded[0], {}, "with the empty contract state")
	SaveService.unregister_provider(&"buildings")
	_dispose(watcher)

	var reread := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	check_true(reread != null, "the file reads back")
	if reread != null:
		check_true(reread.absent.has(&"parcels"), "the absent list survives the file")
		check_true(reread.absent.has(&"buildings"), "every gap is recorded")
		check_true(reread.absent.has(&"roads"), "the road gap survives the file too")
		check_eq(reread.get_provider_version(&"clock"), 1, "provider versions survive the file")

	var empty := SaveService.collect_save()
	check_false(empty.sections.has(&"buildings"), "the watcher did not become a fake section")

	_cleanup_slot()


func test_load_observes_every_restored_entity_id() -> void:
	_begin()
	# A provider that restores ids but (deliberately) never calls Ids.observe().
	var source := FakeProvider.new()
	source.state = {"parcels": [{"id": String(PROBE_ID)}]}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var game := SaveService.collect_save()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the provider's section writes")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)

	var restorer := FakeProvider.new()
	get_tree_root().add_child(restorer)
	SaveService.register_provider(&"parcels", restorer)
	check_eq(SaveService.load_from(path), OK, "the section loads")
	check_eq(restorer.loaded.size(), 1, "the provider was given its section")
	SaveService.unregister_provider(&"parcels")
	_dispose(restorer)

	check_eq(
		Ids.next(&"saveprobe"),
		&"saveprobe_2b",
		"the next id steps past a restored one, even without the provider's help"
	)
	_cleanup_slot()


## The guard's two primitives: save the table, generate, put it back. Without this,
## a file that generates ids moves every later file's counters (check §5.6).
func test_ids_snapshot_and_restore_put_the_counters_back() -> void:
	_begin()
	Ids.reset()
	Ids.observe(&"restoreprobe_1f")
	var snapshot := Ids.snapshot()
	check_eq(String(Ids.next(&"restoreprobe")), "restoreprobe_1g", "the counter advanced past the observed id")
	Ids.restore(snapshot)
	check_eq(Ids.snapshot(), snapshot, "the table is exactly the snapshot again")
	check_eq(String(Ids.next(&"restoreprobe")), "restoreprobe_1g", "so the same id is handed out again")


func test_load_leaves_the_command_stack_empty() -> void:
	_begin()
	check_true(CommandStack.commit(CountingCommand.new()), "a command commits")
	check_true(CommandStack.commit(CountingCommand.new()), "a second command commits")
	check_eq(CommandStack.get_undo_count(), 2, "two undo entries")

	var provider := FakeProvider.new()
	provider.state = {"parcels": []}
	get_tree_root().add_child(provider)
	SaveService.register_provider(&"parcels", provider)
	var game := SaveService.collect_save()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the save writes")
	check_eq(SaveService.load_from(path), OK, "the save loads")
	check_eq(CommandStack.get_undo_count(), 0, "a load leaves nothing to undo")
	check_false(CommandStack.can_redo(), "and nothing to redo")
	SaveService.unregister_provider(&"parcels")
	_dispose(provider)
	_cleanup_slot()


func test_a_partial_load_is_not_a_clean_session() -> void:
	_begin()
	var source := FakeProvider.new()
	source.state = {"value": 1}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var game := SaveService.collect_save()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the save writes")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)

	var failing := FailingProvider.new()
	get_tree_root().add_child(failing)
	SaveService.register_provider(&"parcels", failing)
	check_eq(SaveService.load_from(path), ERR_INVALID_DATA, "a provider failure fails the load")
	check_true(SaveService.is_dirty(), "a partial restore is not marked clean")
	check_eq(CommandStack.get_undo_count(), 0, "the failed load still clears the undo history")
	SaveService.unregister_provider(&"parcels")
	_dispose(failing)
	_cleanup_slot()


func test_load_replaces_a_section_the_save_does_not_have() -> void:
	_begin()
	var live := _build_city(false)
	var parcels := live["parcels"] as ParcelManager
	var lot := ZoneParcel.new()
	lot.id = &"parcel_live"
	check_true(lot.assign_polygon(_square(Vector2.ZERO, 20.0), 0.0), "the live lot outline is valid")
	check_true(parcels.add_parcel(lot), "a live parcel exists")
	check_eq(parcels.get_count(), 1, "one live parcel before the load")

	# A tiny save from a build that had no parcels section at all.
	var older := SaveGame.new()
	older.sections[&"clock"] = {
		"sim_ticks": 10,
		"game_ticks": 10,
		"speed_index": 1,
		"last_nonzero_speed": 1,
	}
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(older, path), OK, "the older save writes")
	check_eq(SaveService.load_from(path), OK, "the older save loads")
	check_eq(parcels.get_count(), 0, "the live parcel is cleared, not merged with the save")
	check_eq(GameClock.get_tick(), 10, "the sections it does have are applied")

	_dispose_city(live)
	_cleanup_slot()


## CR-030: an exiting provider must not erase a newer provider registered under the
## same id. `owner` mirrors ServiceLocator.unregister(); the one-argument form stays.
func test_unregister_provider_only_removes_its_own_registration() -> void:
	_begin()
	var stale := FakeProvider.new()
	var fresh := FakeProvider.new()
	get_tree_root().add_child(stale)
	get_tree_root().add_child(fresh)
	SaveService.register_provider(&"ownership_probe", stale)
	SaveService.register_provider(&"ownership_probe", fresh)
	check_true(
		SaveService.has_provider(&"ownership_probe"),
		"the probe is registered before the stale owner exits"
	)
	SaveService.unregister_provider(&"ownership_probe", stale)
	check_eq(
		SaveService.get_provider(&"ownership_probe"),
		fresh,
		"a stale owner's unregister leaves the newer provider in place"
	)
	SaveService.unregister_provider(&"ownership_probe", fresh)
	check_false(SaveService.has_provider(&"ownership_probe"), "the current owner unregisters its own id")
	SaveService.unregister_provider(&"ownership_probe", stale)
	check_false(SaveService.has_provider(&"ownership_probe"), "a late unregister for a missing id is a no-op")

	SaveService.register_provider(&"ownership_probe", fresh)
	SaveService.unregister_provider(&"ownership_probe")
	check_false(SaveService.has_provider(&"ownership_probe"), "the one-argument form still unregisters")
	_dispose(stale)
	_dispose(fresh)


func test_load_clears_a_provider_added_after_the_save() -> void:
	_begin()
	var source := FakeProvider.new()
	source.state = {"parcels": []}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var game := SaveService.collect_save()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the save writes without the extra lane")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)

	# A provider that did not exist when the save was written still has live state now.
	var restorer := FakeProvider.new()
	get_tree_root().add_child(restorer)
	SaveService.register_provider(&"parcels", restorer)
	var extra := FakeProvider.new()
	extra.state = {"value": 7}
	get_tree_root().add_child(extra)
	SaveService.register_provider(&"extra_lane", extra)
	check_eq(SaveService.load_from(path), OK, "the save loads")
	check_eq(restorer.loaded.size(), 1, "the saved parcel section is applied")
	check_eq(extra.loaded.size(), 1, "a provider the save never knew is still cleared")
	if extra.loaded.size() == 1:
		check_eq(extra.loaded[0], {}, "with the empty contract state")
	SaveService.unregister_provider(&"extra_lane")
	SaveService.unregister_provider(&"parcels")
	_dispose(extra)
	_dispose(restorer)
	_cleanup_slot()


func test_a_section_with_data_and_no_provider_fails_the_load() -> void:
	_begin()
	var source := FakeProvider.new()
	source.state = {"parcels": [{"id": "saveprobe_3a"}]}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var game := SaveService.collect_save()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the save writes")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)

	check_eq(SaveService.load_from(path), ERR_INVALID_DATA, "data without a provider fails the load")
	check_true(SaveService.is_dirty(), "and the session is not called clean")
	_cleanup_slot()


## The check report's §5.3: a newer section must not load unmigrated, and an older
## one must go through the migration seam instead of being applied as if it matched.
## A fake provider sets the version so both paths are reachable with one provider.
func test_a_section_newer_than_its_provider_refuses_the_whole_load() -> void:
	_begin()
	GameClock.advance(2.0) ## 40 steps at 20 Hz
	check_eq(GameClock.get_tick(), 40, "the clock has the value the file will carry")

	var source := FakeProvider.new()
	source.state = {"parcels": [{"id": "saveprobe_4a"}]}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var game := SaveService.collect_save()
	# Pretend a newer build wrote this section: its provider was version 2 there.
	game.provider_versions[&"parcels"] = 2
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "the newer section writes")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)
	# Move the live clock away from the file's 40: a partial apply would jump back.
	GameClock.reset(7)
	GameClock.advance(1.0) ## 20 steps, not 40
	var tick_before := GameClock.get_tick()
	check_eq(tick_before, 20, "the live clock differs from the saved one")

	var live := FakeProvider.new() ## version 1
	get_tree_root().add_child(live)
	SaveService.register_provider(&"parcels", live)
	check_eq(
		SaveService.load_from(path),
		ERR_FILE_UNRECOGNIZED,
		"a section newer than the live provider refuses the load"
	)
	check_eq(live.loaded.size(), 0, "the newer section is never handed to the provider")
	check_eq(GameClock.get_tick(), tick_before, "no section is applied: the refusal is all or nothing")
	check_true(SaveService.get_last_migrations().is_empty(), "a refused load ran no migration")
	SaveService.unregister_provider(&"parcels")
	_dispose(live)
	_cleanup_slot()


func test_an_older_section_passes_through_the_migration_hook() -> void:
	_begin()
	var source := FakeProvider.new() ## writes provider version 1
	source.state = {"parcels": [{"id": "saveprobe_5a"}]}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var game := SaveService.collect_save()
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(game, path), OK, "a v1 section writes")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)

	var newer := FakeProvider.new()
	newer.version = 2 ## this build's provider has moved on
	get_tree_root().add_child(newer)
	SaveService.register_provider(&"parcels", newer)
	check_eq(SaveService.load_from(path), OK, "an older section does not refuse the load")
	check_eq(newer.loaded.size(), 1, "the section reaches the provider")
	if newer.loaded.size() == 1:
		check_eq(
			newer.loaded[0],
			{"parcels": [{"id": "saveprobe_5a"}]},
			"the identity hook passes the section through unchanged"
		)
	var migrations := SaveService.get_last_migrations()
	check_eq(migrations.size(), 1, "the upgrade is recorded, not silent")
	if migrations.size() == 1:
		check_eq(StringName(str(migrations[0].get("id", ""))), &"parcels", "it names the section")
		check_eq(int(migrations[0].get("from", -1)), 1, "from the version the file recorded")
		check_eq(int(migrations[0].get("to", -1)), 2, "to the live provider's version")
	SaveService.unregister_provider(&"parcels")
	_dispose(newer)
	_cleanup_slot()


## The check report's §5.4: a Load pressed from Settings must not rebuild the
## flyout when the file restores the mode it was saved in, because that frees the
## card whose own signal is still running. A real change must still emit.
func test_a_provider_can_migrate_its_own_older_section() -> void:
	_begin()
	var source := FakeProvider.new()
	source.state = {"parcels": [{"id": "saveprobe_6a"}]}
	get_tree_root().add_child(source)
	SaveService.register_provider(&"parcels", source)
	var path := SaveSlots.path_for(SLOT)
	check_eq(ResourceSaver.save(SaveService.collect_save(), path), OK, "a v1 section writes")
	SaveService.unregister_provider(&"parcels")
	_dispose(source)

	var newer := MigratingProvider.new()
	newer.version = 2
	get_tree_root().add_child(newer)
	SaveService.register_provider(&"parcels", newer)
	check_eq(SaveService.load_from(path), OK, "the older section loads through its provider")
	check_eq(newer.loaded.size(), 1, "the provider was handed a section")
	if newer.loaded.size() == 1:
		check_eq(
			newer.loaded[0],
			{"parcels": [{"id": "saveprobe_6a"}], "migrated_from": 1},
			"the provider's own step produced the section"
		)
	check_eq(SaveService.get_last_migrations().size(), 1, "the hop is still recorded")
	SaveService.unregister_provider(&"parcels")
	_dispose(newer)
	_cleanup_slot()


func test_state_load_emits_ui_mode_changed_only_on_a_real_change() -> void:
	_begin()
	GameState.set_mode(GameState.Mode.SETTINGS)
	var saved := GameState.save_state()
	GameState.set_mode(GameState.Mode.BUILD)
	var modes: Array = []
	var record := func(mode_name: StringName) -> void:
		modes.append(mode_name)

	EventBus.ui_mode_changed.connect(record)
	check_eq(GameState.load_state(saved), OK, "the state section loads")
	EventBus.ui_mode_changed.disconnect(record)
	check_eq(modes.size(), 1, "a real mode change still emits so the HUD can follow it")
	if modes.size() == 1:
		check_eq(StringName(str(modes[0])), &"settings", "with the restored mode")

	modes.clear()
	EventBus.ui_mode_changed.connect(record)
	check_eq(GameState.load_state(saved), OK, "loading the same mode again")
	EventBus.ui_mode_changed.disconnect(record)
	check_eq(modes.size(), 0, "loading the mode already live emits nothing, so the card survives")

	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_the_game_cards_reach_the_service_on_the_bus() -> void:
	_begin()
	# The bus handler uses the frozen default slot, so protect any save the player
	# already has on this machine and put it back afterwards.
	var autosave := SaveService.DEFAULT_PATH
	var had_autosave := FileAccess.file_exists(autosave)
	var backup := FileAccess.get_file_as_bytes(autosave) if had_autosave else PackedByteArray()
	var events: Array = []
	var record := func(ok: bool) -> void:
		events.append(ok)
	EventBus.save_completed.connect(record)
	EventBus.action_requested.emit(SaveService.GAME_ACTION_SAVE, null)
	EventBus.save_completed.disconnect(record)
	check_eq(events.size(), 1, "the card id reached the service on the bus")
	if events.size() == 1:
		check_true(bool(events[0]), "and the save succeeded")
	check_true(FileAccess.file_exists(autosave), "the default slot was written")

	if had_autosave:
		var file := FileAccess.open(autosave, FileAccess.WRITE)
		if file != null:
			file.store_buffer(backup)
			file.close()
	else:
		SaveSlots.delete_slot(SaveSlots.DEFAULT_SLOT)


func test_settings_game_actions_use_the_service_side() -> void:
	_begin()
	check_true(SaveService.request_game_action(SaveService.GAME_ACTION_SAVE, SaveSlots.path_for(SLOT)), "Save goes through the service")
	check_true(FileAccess.file_exists(SaveSlots.path_for(SLOT)), "and wrote a real file")
	check_true(SaveService.request_game_action(SaveService.GAME_ACTION_LOAD, SaveSlots.path_for(SLOT)), "Load goes through the service")
	check_false(
		SaveService.request_game_action(SaveService.GAME_ACTION_QUIT_DESKTOP, SaveSlots.path_for(SLOT)),
		"Quit is refused here: the menu scene and process exit are P5.x, not core"
	)
	check_false(SaveService.request_game_action(&"not_a_game_action", SaveSlots.path_for(SLOT)), "an unknown id is ignored")
	_cleanup_slot()


# --- helpers ----------------------------------------------------------------


func _begin() -> void:
	if not _ids_captured:
		_ids_baseline = Ids.snapshot()
		_ids_captured = true
	Ids.restore(_ids_baseline)
	CommandStack.clear()
	EconomyManager.reset()
	GameClock.reset(1)
	GameClock.set_speed(1)
	GridManager.reset()
	RoadService.set_network(null)
	SaveService.unregister_provider(&"parcels")
	SaveService.unregister_provider(&"buildings")
	SaveService.mark_clean()
	SaveSlots.ensure_parent(SaveSlots.path_for(SLOT))
	_cleanup_slot()


func _cleanup_slot() -> void:
	SaveSlots.delete_slot(SLOT)


## 2 parcels, 3 segments, 1 building. With `with_content = false` the same three
## providers exist but are empty — the "reload into a fresh district" state.
func _build_city(with_content: bool = true) -> Dictionary:
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)

	var network := RoadNetwork.new()
	get_tree_root().add_child(network)
	RoadService.set_network(network)

	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)

	if not with_content:
		return {"parcels": parcels, "network": network, "buildings": registry}

	var lot_a := ZoneParcel.new()
	lot_a.id = &"parcel_s1"
	lot_a.zone = ZoneParcel.Zone.RESIDENTIAL
	check_true(lot_a.assign_polygon(_square(Vector2(-120.0, -40.0), 40.0), 0.0), "lot A outline is valid")
	check_true(parcels.add_parcel(lot_a), "lot A registers")

	var lot_b := ZoneParcel.new()
	lot_b.id = &"parcel_s2"
	lot_b.zone = ZoneParcel.Zone.COMMERCIAL
	check_true(lot_b.assign_polygon(_square(Vector2(40.0, 40.0), 30.0), 0.0), "lot B outline is valid")
	check_true(parcels.add_parcel(lot_b), "lot B registers")

	var library := RoadProfileLibrary.new(false)
	var street := library.get_profile(&"street")
	check_true(street != null, "the stock street profile loads")
	var n0 := network.add_node(Vector3(-60.0, 0.0, 0.0), &"node_s0")
	var n1 := network.add_node(Vector3(-20.0, 0.0, 0.0), &"node_s1")
	var n2 := network.add_node(Vector3(20.0, 0.0, 0.0), &"node_s2")
	var n3 := network.add_node(Vector3(20.0, 0.0, 40.0), &"node_s3")
	network.add_segment(n0.id, n1.id, street, PackedVector3Array(), &"seg_s1")
	network.add_segment(n1.id, n2.id, street, PackedVector3Array(), &"seg_s2")
	network.add_segment(n2.id, n3.id, street, PackedVector3Array(), &"seg_s3")

	var instance := BuildingInstance.new()
	instance.id = &"bld_s1"
	instance.blueprint = _box_blueprint()
	instance.blueprint_id = instance.blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(5.0, 0.0, 5.0))
	check_true(registry.add(instance), "the shell is placed")
	return {"parcels": parcels, "network": network, "buildings": registry}


func _dispose_city(city: Dictionary) -> void:
	var network := city.get("network") as RoadNetwork
	if network != null and RoadService.get_network() == network:
		RoadService.set_network(null)
	var registry := city.get("buildings") as BuildingRegistry
	if registry != null:
		registry.shutdown()
	_dispose(city.get("parcels") as Node)
	_dispose(network)
	_dispose(registry)


func _empty_network() -> RoadNetwork:
	var network := RoadNetwork.new()
	get_tree_root().add_child(network)
	return network


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _square(origin: Vector2, size: float) -> PackedVector2Array:
	return PackedVector2Array([
		origin,
		origin + Vector2(size, 0.0),
		origin + Vector2(size, size),
		origin + Vector2(0.0, size),
	])


## One 15 x 10 m flat-roof shell: the smallest blueprint whose instance is valid.
func _box_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"save_box"
	blueprint.name = "Save Box"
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


func _magic(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var magic := file.get_buffer(4)
	file.close()
	return magic.get_string_from_ascii()
