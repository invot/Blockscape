extends "res://tests/TestCase.gd"
## Lane S1 (P4.1) — the statistical citizen tier, headless.
##
## Covers the P4.1 acceptance list: index stability over 1 000 add/remove cycles,
## schedule resolution at 08:00 / 12:00 / 23:00, jitter stability across two runs,
## a deterministic 30-game-minute replay (histogram + total distance), demand capped
## by parcel capacity, plus the save round-trip, the 2 Hz cadence on the worker
## thread, the agent inspector, and AgentRoot's missing-child path.
##
## No visible output exists yet: every assertion here is logic, not pixels.

const AGENT_ROOT_SCENE := "res://systems/sim/AgentRoot.tscn"
const ADULT := ScheduleTable.AgeGroup.ADULT


# --- table ------------------------------------------------------------------

func test_agent_table_is_index_stable_over_1000_cycles() -> void:
	var saved_ids := Ids.snapshot()
	var table := _table(24)
	var live: Array[int] = []
	for i in 12:
		var index := table.add(i % 3, i % 4, 1 + i % 3, ADULT, 2, 500 + i)
		check_true(index >= 0, "agent %d is admitted" % i)
		live.append(index)
	var expected: Dictionary = {}
	for index in live:
		expected[index] = table.id[index]
	check_eq(table.live_count, live.size(), "live count matches the first twelve slots")
	check_eq(table.high_water, 12, "high water is the twelfth slot")

	var rng_state := 987654321
	var reused_a_freed_slot := false
	var ids_stable := true
	for cycle in 1000:
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var pick := int(rng_state % live.size())
		var doomed: int = live[pick]
		check_true(table.remove(doomed), "cycle %d: removal succeeds" % cycle)
		live.remove_at(pick)
		expected.erase(doomed)
		check_false(table.is_alive(doomed), "cycle %d: the slot is a tombstone" % cycle)

		var replacement := table.add(cycle % 3, 1, 2, ADULT, 1, cycle)
		check_true(replacement >= 0, "cycle %d: the freed slot is reused" % cycle)
		live.append(replacement)
		expected[replacement] = table.id[replacement]
		if replacement == doomed:
			reused_a_freed_slot = true

		check_eq(table.live_count, live.size(), "cycle %d: live count" % cycle)
		for index in live:
			if table.id[index] != expected[index]:
				ids_stable = false
				break

	# One countable assertion for the sweep: a passing loop used to record nothing.
	check_true(ids_stable, "all 1 000 cycles keep every live index on its id")
	check_true(reused_a_freed_slot, "removal feeds the free list")
	check_eq(table.get_free_count(), 24 - live.size(), "free slots account for the tombstones")
	check_true(table.add(0, 0, 1, ADULT, 2, 1) >= 0, "the table is still usable after 1 000 cycles")
	Ids.restore(saved_ids)


func test_a_load_restores_a_tight_high_water_and_the_free_list() -> void:
	var table := _table(16)
	for i in 6:
		check_true(table.add(0, 0, 1, ADULT, 1, 100 + i) >= 0, "agent %d is admitted" % i)
	check_true(table.remove(1), "slot 1 is a tombstone")
	check_true(table.remove(4), "slot 4 is a tombstone")
	var columns := table.save_columns()

	var restored := AgentTable.new()
	check_eq(restored.load_columns(columns), OK, "the columns load")
	check_eq(restored.high_water, 6, "high water is the highest live index + 1, not the capacity")
	check_eq(restored.live_count, 4, "the live count is rebuilt")
	check_eq(restored.get_free_count(), 12, "the free count covers both tombstones and the tail")
	check_eq(restored.add(0, 0, 1, ADULT, 1, 200), 4, "the last tombstone below high water comes first")
	check_eq(restored.add(0, 0, 1, ADULT, 1, 201), 1, "the other tombstone follows")
	check_eq(restored.add(0, 0, 1, ADULT, 1, 202), 6, "then allocation continues at high water")
	check_eq(restored.high_water, 7, "high water grows with the new slot")
	check_eq(restored.count_at_parcel(0), 7, "every add is visible to the parcel scan")


## A hand-edited save must not grow the table to a hostile index, and a row from an
## older save carries no index at all: both fall back to append (contract §5b).
func test_household_load_appends_rows_it_cannot_place() -> void:
	var saved_ids := Ids.snapshot()
	var table := HouseholdTable.new()
	table.load_rows([
		{"id": "hh_1", "index": 999999, "home_parcel": 0},
		{"id": "hh_2", "home_parcel": 1},
		{"id": "hh_3", "index": 0, "home_parcel": 2},
		{"id": "hh_4", "index": 0, "home_parcel": 3},
	])
	check_eq(table.count, 4, "every usable row is restored")
	check_eq(table.high_water, 4, "a hostile index does not grow the table")
	check_eq(table.get_household(0).id, &"hh_1", "a hostile index falls back to append")
	check_eq(table.get_household(1).id, &"hh_2", "a row without an index appends")
	check_eq(table.get_household(2).id, &"hh_3", "a free index is honoured")
	check_eq(table.get_household(3).id, &"hh_4", "a colliding index appends instead of replacing")
	Ids.restore(saved_ids)


func test_schedule_resolution_at_08_12_23() -> void:
	var table := _table(8)
	var adult := table.add(0, 0, 1, ADULT, 2, 777)
	check_eq(table.resolve_at_hour(adult, 8), ScheduleTable.State.COMMUTING, "08:00 is commuting")
	check_eq(table.resolve_at_hour(adult, 12), ScheduleTable.State.WORKING, "12:00 is working")
	check_eq(table.resolve_at_hour(adult, 23), ScheduleTable.State.HOME, "23:00 is home")
	check_eq(table.resolve_at_hour(adult, 3), ScheduleTable.State.HOME, "03:00 is home (sleep)")
	check_eq(table.resolve_at_hour(adult, 6), ScheduleTable.State.HOME, "06:00 is the gap after sleep")
	check_eq(table.resolve_at_hour(adult, 18), ScheduleTable.State.ERRAND, "18:00 is errand")
	check_eq(table.resolve_at_hour(adult, 20), ScheduleTable.State.LEISURE, "20:00 is leisure")

	# The whole allowed jitter range must not move the three anchor hours out of
	# their block: otherwise a city would resolve differently for no visible reason.
	for jitter in range(-ScheduleTable.JITTER_MINUTES, ScheduleTable.JITTER_MINUTES + 1, 5):
		check_eq(
			ScheduleTable.resolve_state(ADULT, 8 * 60, jitter),
			ScheduleTable.State.COMMUTING,
			"jitter %d keeps 08:00 commuting" % jitter
		)
		check_eq(
			ScheduleTable.resolve_state(ADULT, 12 * 60, jitter),
			ScheduleTable.State.WORKING,
			"jitter %d keeps 12:00 working" % jitter
		)
		check_eq(
			ScheduleTable.resolve_state(ADULT, 23 * 60, jitter),
			ScheduleTable.State.HOME,
			"jitter %d keeps 23:00 home" % jitter
		)

	var child := table.add(0, 0, 1, ScheduleTable.AgeGroup.CHILD, 1, 88)
	check_eq(
		table.resolve_at_hour(child, 12), ScheduleTable.State.WORKING,
		"a child's school block keeps the work state"
	)
	var elder := table.add(0, 0, AgentTable.NO_PARCEL, ScheduleTable.AgeGroup.ELDER, 1, 99)
	check_eq(table.resolve_at_hour(elder, 8), ScheduleTable.State.ERRAND, "an elder commutes to no job")
	check_eq(table.resolve_at_hour(elder, 12), ScheduleTable.State.LEISURE, "an elder has leisure at noon")
	check_eq(table.resolve_at_hour(999, 12), ScheduleTable.State.HOME, "a dead index answers home")


func test_jitter_is_stable_across_two_runs() -> void:
	var first := ScheduleResolver.jitter_from_seed(4242)
	var second := ScheduleResolver.jitter_from_seed(4242)
	check_eq(first, second, "the same seed draws the same jitter")
	check_true(absi(first) <= ScheduleTable.JITTER_MINUTES, "the jitter stays within ±40 min")

	var table_a := _table(4)
	var table_b := _table(4)
	var agent_a := table_a.add(0, 0, 1, ADULT, 2, 4242)
	var agent_b := table_b.add(0, 0, 1, ADULT, 2, 4242)
	check_eq(table_a.jitter_minutes[agent_a], table_b.jitter_minutes[agent_b], "two builds share the jitter")
	check_eq(
		table_a.resolve_at_minute(agent_a, 510), table_b.resolve_at_minute(agent_b, 510),
		"two builds share the resolved state"
	)

	var different := 0
	for agent_seed in range(1, 41):
		if ScheduleResolver.jitter_from_seed(agent_seed) != ScheduleResolver.jitter_from_seed(agent_seed + 1000):
			different += 1
	check_true(different > 30, "the jitter depends on the seed, not only on the range")


# --- replay -----------------------------------------------------------------

func test_deterministic_30_minute_replay() -> void:
	var first := _replay_fingerprint()
	var second := _replay_fingerprint()
	check_eq(
		first["histogram"], second["histogram"],
		"the state histogram is identical after 30 game minutes"
	)
	check_almost(
		float(first["distance"]), float(second["distance"]), 0.0001,
		"the total distance walked is identical"
	)
	check_eq(
		float(first["agents"]), float(second["agents"]),
		"the same agents took part in both replays"
	)
	check_true(float(first["distance"]) > 1.0, "the replay actually moved somebody")


func test_threaded_step_matches_the_inline_step() -> void:
	var inline := _stepped_fingerprint(false)
	var threaded := _stepped_fingerprint(true)
	check_eq(inline["histogram"], threaded["histogram"], "the worker and the main thread agree on states")
	check_almost(
		float(inline["distance"]), float(threaded["distance"]), 0.0001,
		"the worker and the main thread agree on distance"
	)
	check_true(float(threaded["distance"]) > 1.0, "the worker step moved somebody")
	GameClock.reset(1)


# --- cadence ----------------------------------------------------------------

func test_tier_a_runs_on_every_tenth_sim_tick() -> void:
	GameClock.reset(1)
	var service := _spawn_service(32)
	service.use_parcel_anchors(_anchors_fixture())
	_add_commuters(service, 4, 3000)
	for tick in SimService.TICKS_PER_STEP - 1:
		EventBus.sim_tick.emit(tick)
	check_eq(service.get_tick_count(), 0, "Tier A does not step before ten ticks")
	check_false(service.is_step_pending(), "nothing is queued yet")

	EventBus.sim_tick.emit(SimService.TICKS_PER_STEP)
	check_true(service.is_step_pending(), "the tenth tick queues one worker step")
	var published := _wait_for_publish(service, 4000)
	check_true(published, "the worker result publishes")
	check_eq(service.get_tick_count(), 1, "exactly one step ran")
	check_eq(SimService.TICKS_PER_STEP, 10, "2 Hz on a 20 Hz clock is every tenth tick")
	_free_service(service)
	GameClock.reset(1)


func test_free_list_survives_a_buffer_swap() -> void:
	var service := _spawn_service(8)
	service.use_parcel_anchors(_anchors_fixture())
	var household := service.add_household(0, 1)
	var first := -1
	for i in 8:
		var index := service.add_agent(household, 0, 1, ADULT, 1, 700 + i)
		check_true(index >= 0, "agent %d is admitted" % i)
		if i == 0:
			first = index
	check_eq(service.get_agent_count(), 8, "the table is full")
	check_true(service.remove_agent(first), "an agent is removed between two steps")
	check_false(service.has_agent(first), "its slot is a tombstone")

	service.step_now(7 * 60 + 30, SimService.TICK_GAME_SECONDS)
	check_eq(service.get_agent_count(), 7, "the step keeps the tombstone")
	var reused := service.add_agent(household, 0, 1, ADULT, 1, 9999)
	check_eq(reused, first, "the swapped-in table reuses the dead slot instead of answering -1")
	check_eq(service.get_agent_count(), 8, "the table is full again")
	_free_service(service)


# --- demand -----------------------------------------------------------------

func test_demand_respects_parcel_capacity() -> void:
	var service := _spawn_service(64)
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2(-40, 0), 5, 90.0, 1.0)
	anchors.add_parcel(Vector2(40, 0), 3, 80.0, 1.0)
	anchors.add_parcel(Vector2(0, 60), 0, 100.0, 1.0)
	service.use_parcel_anchors(anchors)

	for pass_index in 40:
		service.run_demand_pass()

	check_true(service.get_parcel_population(0) > 0, "an attractive parcel fills")
	check_true(service.get_parcel_population(0) <= 5, "parcel 0 never exceeds its capacity")
	check_true(service.get_parcel_population(1) <= 3, "parcel 1 never exceeds its capacity")
	check_eq(service.get_parcel_population(2), 0, "a zero-capacity parcel stays empty")
	check_true(service.get_agent_count() <= 8, "the district total is capped by parcel capacity")
	check_eq(service.get_state_histogram().size(), AgentTable.STATE_COUNT, "the histogram has one bucket per state")

	check_eq(DemandModel.move_in_quota(1.0, 4), 2, "the base rate is two households per pass")
	check_eq(DemandModel.move_in_quota(1.0, 1), 1, "a quota never exceeds the free slots")
	check_eq(DemandModel.move_in_quota(1.0, 0), 0, "a full parcel takes nobody")
	check_eq(DemandModel.move_in_quota(0.0, 4), 0, "no pressure means no move-in")
	check_false(DemandModel.should_move_out(6), "six bad days is not yet a game-week")
	check_true(DemandModel.should_move_out(7), "seven bad days evicts the household")
	check_eq(
		DemandModel.parcel_capacity_for_zone(ZoneParcel.Zone.PARK, 5000.0, 2), 0,
		"a park houses nobody"
	)
	_free_service(service)


func test_configure_from_scenario_stub_and_override() -> void:
	var service := _spawn_service(8)
	check_eq(service.get_statistical_target(), 8, "the direct setter wins")
	check_false(service.configure_from_scenario(null), "no scenario is not an error")
	check_false(service.configure_from_scenario(RefCounted.new()), "an object without target_agents is skipped")

	var dictionary_scenario := FakeScenario.new()
	dictionary_scenario.target_agents = {"visible": 300, "statistical": 1500}
	check_true(service.configure_from_scenario(dictionary_scenario), "a dictionary budget is read")
	check_eq(service.get_statistical_target(), 1500, "the statistical budget applies")
	check_eq(service.get_visible_target(), 300, "the visible budget applies")
	check_eq(service.get_capacity(), 1500, "capacity follows the statistical budget when empty")

	var integer_scenario := FakeScenario.new()
	integer_scenario.target_agents = 2000
	check_true(service.configure_from_scenario(integer_scenario), "an integer budget is read")
	check_eq(service.get_statistical_target(), 2000, "an integer sets the statistical budget")
	check_eq(service.get_visible_target(), 500, "a quarter of it stays visible")
	_free_service(service)


# --- persistence ------------------------------------------------------------

func test_save_round_trip_and_absent_section() -> void:
	var service := _spawn_service(16)
	service.use_parcel_anchors(_anchors_fixture())
	var household := service.add_household(0, 2)
	var agent := service.add_agent(household, 0, 1, ADULT, 2, 1234)
	service.set_agent_sentiment(agent, 82)
	service.step_now(7 * 60 + 30)
	var agent_id := String(service.get_table().id[agent])

	var saved := service.save_state()
	check_eq(service.load_state({}), OK, "an absent section clears the tier")
	check_eq(service.get_agent_count(), 0, "clearing leaves no agent")
	check_eq(service.get_household_count(), 0, "clearing leaves no household")

	check_eq(service.load_state(saved), OK, "the saved section loads")
	check_eq(service.get_agent_count(), 1, "the agent is back")
	check_eq(service.get_household_count(), 1, "the household is back")
	var table := service.get_table()
	check_eq(table.id[0], agent_id, "the agent id is stable")
	check_eq(int(table.sentiment[0]), 82, "sentiment survives the round-trip")
	check_eq(
		table.jitter_minutes[0], ScheduleTable.jitter_for_seed(1234),
		"the schedule jitter survives the round-trip"
	)
	check_eq(int(table.home_parcel[0]), 0, "the home parcel survives")
	check_eq(int(table.work_parcel[0]), 1, "the workplace survives")
	check_eq(service.get_save_version(), 1, "save version 1")

	# Traits are the seeded four, so a reload keeps the same person without columns.
	var traits := service.get_agent_traits(0)
	check_eq(traits.size(), 4, "four traits per agent")
	var expected_traits := AgentProfile.traits_for_seed(1234)
	check_almost(
		float(traits.get("noise_tolerance", -1.0)),
		float(expected_traits.get("noise_tolerance", -2.0)),
		0.000001,
		"the trait comes from the saved seed"
	)
	var in_range := true
	for key in traits.keys():
		var value := float(traits[key])
		if value < 0.0 or value > 1.0:
			in_range = false
	check_true(in_range, "every trait is in [0, 1]")
	_free_service(service)


## A1: an agent's household column is a household-table index, so a save must put
## every family back in its own slot. A move-out leaves a gap; renumbering on load
## pointed the surviving residents at the wrong family or none.
func test_household_slots_survive_a_save_after_an_eviction() -> void:
	GameClock.reset(1)
	var service := _spawn_service(16)
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2(-40, 0), 1, 60.0, 1.0)
	anchors.add_parcel(Vector2(40, 0), 1, 60.0, 1.0)
	anchors.add_parcel(Vector2(0, 60), 1, 60.0, 1.0)
	service.use_parcel_anchors(anchors)
	service.run_demand_pass()
	check_eq(service.get_household_count(), 3, "a demand pass fills the three lots")
	check_eq(service.get_agent_count(), 3, "one resident per household")

	var doomed_agent := _first_member(service.get_household_row(0))
	check_true(doomed_agent >= 0, "household 0 has a member")
	for household_index in 3:
		var row := service.get_household_row(household_index)
		for member in _members_of(row):
			service.set_agent_sentiment(member, 0 if household_index == 0 else 90)

	# Zero capacity on purpose: no move-in may refill slot 0, because this test is
	# about a gap surviving the round trip, not about demand.
	var frozen := ParcelAnchors.new()
	frozen.add_parcel(Vector2(-40, 0), 0, 60.0, 1.0)
	frozen.add_parcel(Vector2(40, 0), 0, 60.0, 1.0)
	frozen.add_parcel(Vector2(0, 60), 0, 60.0, 1.0)
	service.use_parcel_anchors(frozen)
	for pass_index in DemandModel.BAD_DAYS_PER_WEEK:
		service.run_demand_pass()
	check_eq(service.get_household_count(), 2, "the unhappy household is evicted")
	check_false(service.has_agent(doomed_agent), "the evicted resident left the table")
	check_true(service.get_household_row(0).is_empty(), "slot 0 is a gap")

	var second_id := str(service.get_household_row(1).get("id", ""))
	var third_id := str(service.get_household_row(2).get("id", ""))
	check_true(second_id != "" and third_id != "" and second_id != third_id, "two families remain")
	var saved := service.save_state()
	check_eq(service.load_state(saved), OK, "the saved section loads")
	check_true(service.get_household_row(0).is_empty(), "the gap stays a gap after the load")
	check_eq(str(service.get_household_row(1).get("id", "")), second_id, "household 1 keeps its slot")
	check_eq(str(service.get_household_row(2).get("id", "")), third_id, "household 2 keeps its slot")

	var table := service.get_table()
	var live := 0
	for index in table.high_water:
		if table.alive[index] == 0:
			continue
		live += 1
		var row := service.get_household_row(int(table.household[index]))
		check_false(row.is_empty(), "agent %d still names a live family" % index)
		check_eq(
			int(row.get("home_parcel", -1)),
			int(table.home_parcel[index]),
			"agent %d lives in its family's parcel" % index
		)
		check_true(_members_of(row).has(index), "agent %d is listed by its family" % index)
	check_eq(live, 2, "both remaining residents survive the round-trip")
	for household_index in 3:
		var family_row := service.get_household_row(household_index)
		if family_row.is_empty():
			continue
		for member in _members_of(family_row):
			check_true(
				service.has_agent(member),
				"household %d lists only live agents" % household_index
			)
			check_eq(
				int(service.get_table().household[member]),
				household_index,
				"agent %d points back at household %d" % [member, household_index]
			)
	_free_service(service)
	GameClock.reset(1)


func test_demand_rng_stream_survives_a_reload() -> void:
	GameClock.reset(1)
	var service := _spawn_service(64)
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2(-40, 0), 40, 70.0, 1.0)
	service.use_parcel_anchors(anchors)
	service.set_demand_seed(4242)
	for pass_index in 3:
		service.run_demand_pass()
	var saved := service.save_state()
	check_eq(int(saved.get("demand_pass_count", -1)), 3, "the pass counter is in the save")
	service.run_demand_pass()
	var expected := _demand_signature(service)
	var expected_agents := service.get_agent_count()
	check_true(expected_agents > 3, "the fourth pass drew residents")
	_free_service(service)

	var restored := _spawn_service(64)
	restored.use_parcel_anchors(anchors)
	check_eq(restored.load_state(saved), OK, "the saved section loads")
	# load_state() asks for a parcel refresh; with no ParcelManager in the tree that
	# would wipe the explicit snapshot, so re-install it before the next pass.
	restored.use_parcel_anchors(anchors)
	check_eq(
		int(restored.save_state().get("demand_pass_count", -1)),
		3,
		"the pass counter survives the round-trip"
	)
	restored.run_demand_pass()
	check_eq(_demand_signature(restored), expected, "the demand RNG stream continues after a reload")
	check_eq(restored.get_agent_count(), expected_agents, "the same number of residents moves in")
	_free_service(restored)
	GameClock.reset(1)


# --- inspectable ------------------------------------------------------------

func test_inspector_degrades_when_the_slot_is_recycled() -> void:
	var table := _table(4)
	var households := HouseholdTable.new()
	var index := table.add(0, 0, 1, ADULT, 2, 7)
	var inspector := AgentInspector.new()
	inspector.setup(table, households, index)
	check_eq(inspector.get_inspect_kind(), &"citizen", "the proxy reports a citizen")
	check_true(inspector.is_valid(), "the proxy is valid while the agent lives")
	check_eq(inspector.get_inspect_rows().size(), 6, "six rows for a live citizen")
	check_eq(inspector.get_inspect_actions().size(), 3, "three actions for a live citizen")
	check_true(inspector.get_inspect_title().begins_with("Citizen "), "the title carries the id")

	table.remove(index)
	check_false(inspector.is_valid(), "a tombstone invalidates the proxy")
	check_eq(inspector.get_inspect_rows().size(), 1, "the card degrades to one row")
	check_true(inspector.get_inspect_actions().is_empty(), "a gone citizen offers no actions")

	var recycled := table.add(0, 0, 1, ADULT, 2, 8)
	check_eq(recycled, index, "the slot is reused")
	check_false(inspector.is_valid(), "a recycled slot does not pass for the old citizen")


## The Tier A step swaps buffers after every publish. A card made by
## SimService.get_inspectable() must read the new front table, not the buffer it
## was built on (which is the worker's table after the swap).
func test_inspector_reads_the_front_table_after_a_swap() -> void:
	var service := _spawn_service(8)
	service.use_parcel_anchors(_anchors_fixture())
	var household := service.add_household(0, 1)
	var agent := service.add_agent(household, 0, 1, ADULT, 1, 4321)
	# One step at 03:00 flushes the pending birth row: until then a publish copies
	# the front's HOME row over the worker's result for this agent.
	service.step_now(3 * 60)
	var inspector := service.get_inspectable(agent)
	check_true(inspector.is_valid(), "the live proxy is valid")
	check_eq(_row_value(inspector, "Activity"), "Home", "the card reads the front state")

	# One step at 12:00 swaps the buffers once, so the table the card was built on
	# becomes the back buffer. A proxy that kept it would keep answering Home.
	var stale := service.get_table()
	service.step_now(12 * 60)
	check_true(service.get_table() != stale, "the step swapped the buffers")
	check_true(inspector.is_valid(), "the card survives the swap")
	check_eq(_row_value(inspector, "Activity"), "Working", "the card reads the new front buffer")

	# The buffer the card was built on is now the back buffer. A proxy that kept it
	# would show this write; the live proxy must not.
	stale.state[agent] = ScheduleTable.State.ERRAND
	check_eq(_row_value(inspector, "Activity"), "Working", "a stale buffer write is invisible")
	check_eq(
		_row_value(inspector, "Household"),
		str(service.get_household_row(household).get("id", "")),
		"the household row still resolves through the service"
	)
	_free_service(service)


# --- the live path ----------------------------------------------------------

## The only path the game actually takes: a real ParcelManager and MetricsService in
## the tree, refresh_parcels() reading them, and demand triggered by hour_changed at
## 03:00. The other tests install anchors directly, so this one exists to keep the
## wiring honest. The rollup itself now belongs to lane S3 (CR-038), so this test
## only pins that SimService does not write it a second time.
func test_live_parcel_path_feeds_demand_and_metrics() -> void:
	var root := get_tree_root()
	check_true(root != null, "the SceneTree root exists")
	if root == null:
		return
	GameClock.reset(1)

	var parcels := ParcelManager.new()
	parcels.name = "TestParcelManager"
	root.add_child(parcels)
	var parcel := ZoneParcel.new()
	parcel.id = &"sim_lot"
	check_true(
		parcel.assign_polygon(PackedVector2Array([
			Vector2(0, 0), Vector2(14, 0), Vector2(14, 14), Vector2(0, 14)
		]), 0.0),
		"the test lot has a valid polygon"
	)
	parcel.density = 2
	check_true(parcels.add_parcel(parcel), "the test lot is registered")

	var metrics := MetricsService.new()
	metrics.name = "TestMetricsService"
	root.add_child(metrics)

	var service := SimService.new()
	service.name = "TestLiveSimService"
	service.configure(16, 4)
	root.add_child(service)
	check_eq(service.get_parcel_count(), 1, "refresh_parcels() sees the live lot")

	EventBus.hour_changed.emit(SimService.DEMAND_HOUR, 1, 1, 1)
	check_true(service.get_agent_count() > 0, "the 03:00 demand pass moves a household in")

	for pass_index in 30:
		service.run_demand_pass()
	var capacity := DemandModel.parcel_capacity_for_zone(
		int(parcel.zone), parcel.get_area(), parcel.density
	)
	check_eq(capacity, 9, "a 196 m2 high-density lot holds nine residents")
	check_true(service.get_parcel_population(0) > 0, "the live lot is inhabited")
	check_true(
		service.get_parcel_population(0) <= capacity,
		"the live lot never exceeds its capacity"
	)

	# One writer only: lane S3's SentimentService publishes the rollup (CR-038), and
	# tests/test_sentiment.gd pins the mean and the count. SimService must not write
	# it a second time, so two rollup intervals leave the metric service untouched.
	for tick in SimService.TICKS_PER_STEP * 2:
		EventBus.sim_tick.emit(tick)
	check_eq(
		int(metrics.get_sentiment(0).get("count", 0)),
		0,
		"SimService does not publish the parcel rollup any more"
	)

	_free_service(service)
	metrics.free()
	parcels.free()
	GameClock.reset(1)


# --- lane root --------------------------------------------------------------

func test_agent_root_registers_and_skips_missing_children() -> void:
	var root := get_tree_root()
	check_true(root != null, "the SceneTree root exists")
	if root == null:
		return
	var packed := load(AGENT_ROOT_SCENE) as PackedScene
	check_true(packed != null, "AgentRoot.tscn loads")
	if packed == null:
		return
	var agent_root := packed.instantiate() as AgentRoot
	check_true(agent_root != null, "the scene root is an AgentRoot")
	if agent_root == null:
		return
	root.add_child(agent_root)

	check_true(ServiceLocator.get_service(&"sim") is SimService, "AgentRoot registers SimService as &\"sim\"")
	check_eq(AgentRoot.OPTIONAL_ROOTS.size(), 2, "two optional sub-roots are named")

	var before := agent_root.get_installed_count()
	check_eq(
		agent_root.install_optional_root("res://systems/sim/tier_b/__absent_root.tscn"),
		null,
		"a missing optional child is skipped, not an error"
	)
	check_eq(agent_root.get_installed_count(), before, "the missing child adds nothing")

	var tier_b_first := agent_root.get_optional_child(AgentRoot.TIER_B_PATH)
	var tier_b_second := agent_root.install_optional_root(AgentRoot.TIER_B_PATH)
	check_eq(tier_b_second, tier_b_first, "installing the same child twice does not duplicate it")
	if not ResourceLoader.exists(AgentRoot.TIER_B_PATH):
		check_true(tier_b_first == null, "Tier B is absent in Wave 4a")

	var existing := 0
	for path in AgentRoot.OPTIONAL_ROOTS:
		if ResourceLoader.exists(String(path)):
			existing += 1
	check_eq(agent_root.get_installed_count(), existing, "exactly the existing optional children are installed")

	agent_root.free()
	check_eq(ServiceLocator.get_service(&"sim"), null, "freeing the root unregisters the service")


# --- fixtures ---------------------------------------------------------------

class FakeScenario extends RefCounted:
	var target_agents: Variant = null


## The value of one inspector row, "" when the row is absent.
func _row_value(inspector: AgentInspector, label: String) -> String:
	for row in inspector.get_inspect_rows():
		if str(row.get("label", "")) == label:
			return str(row.get("value", ""))
	return ""


func _members_of(row: Dictionary) -> PackedInt32Array:
	var raw: Variant = row.get("members", PackedInt32Array())
	if raw is PackedInt32Array:
		return raw
	var out := PackedInt32Array()
	if raw is Array:
		for value in raw as Array:
			out.append(int(value))
	return out


func _first_member(row: Dictionary) -> int:
	var members := _members_of(row)
	return int(members[0]) if members.size() > 0 else -1


## What the demand RNG controls, in slot order: household slots and the agent seeds
## it draws. Ids are excluded, because a fresh run allocates different id strings.
func _demand_signature(service: SimService) -> Dictionary:
	var households: Array = []
	var rows: Variant = service.save_state().get("households", [])
	if rows is Array:
		var row_list: Array = rows
		for raw in row_list:
			var row: Dictionary = raw
			households.append({
				"index": int(row.get("index", -1)),
				"home": int(row.get("home_parcel", -1)),
				"tier": int(row.get("income_tier", -1)),
				"members": _members_of(row).size(),
			})
	var seeds := PackedInt64Array()
	var table := service.get_table()
	if table != null:
		for index in table.high_water:
			if table.alive[index] != 0:
				seeds.append(table.rng_state[index])
	return {"households": households, "agent_seeds": seeds}


func _table(capacity: int) -> AgentTable:
	var table := AgentTable.new()
	table.setup(capacity)
	return table


func _spawn_service(capacity: int) -> SimService:
	var service := SimService.new()
	service.name = "TestSimService"
	service.configure(capacity, maxi(capacity / 4, 1))
	var root := get_tree_root()
	if root != null:
		root.add_child(service)
	return service


func _free_service(service: SimService) -> void:
	if service == null or not is_instance_valid(service):
		return
	service.free()


func _anchors_fixture() -> ParcelAnchors:
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2(-60.0, -20.0), 12, 60.0, 1.0)
	anchors.add_parcel(Vector2(60.0, 20.0), 12, 55.0, 1.0)
	anchors.add_parcel(Vector2(0.0, 80.0), 6, 40.0, 0.5)
	return anchors


## Three households' worth of adults on three parcels, each commuting to the next
## parcel: a fixed city for the replay tests.
func _add_commuters(service: SimService, count: int, seed_base: int) -> void:
	var saved_ids := Ids.snapshot()
	for i in count:
		var home := i % 3
		var work := (home + 1) % 3
		var household := service.add_household(home, 1 + i % 3)
		service.add_agent(household, home, work, ADULT, 1 + i % 3, seed_base + i)
	Ids.restore(saved_ids)


## 10 Tier A steps at 07:30 = 30 game minutes. Returns what the replay test
## compares: the state histogram and the total distance walked.
func _replay_fingerprint() -> Dictionary:
	var service := _spawn_service(32)
	service.use_parcel_anchors(_anchors_fixture())
	_add_commuters(service, 8, 6000)
	for step in 10:
		service.step_now(7 * 60 + 30, SimService.TICK_GAME_SECONDS)
	var fingerprint := {
		"histogram": service.get_state_histogram(),
		"distance": service.get_total_distance_m(),
		"agents": service.get_agent_count(),
	}
	_free_service(service)
	return fingerprint


## The same city stepped five times either inline or through WorkerThreadPool. The
## clock is moved to 07:30 before the service exists, because dispatch_step() reads
## GameClock while nothing is listening.
func _stepped_fingerprint(use_thread: bool) -> Dictionary:
	GameClock.reset(1)
	GameClock.advance(75.0)
	var service := _spawn_service(32)
	service.use_parcel_anchors(_anchors_fixture())
	_add_commuters(service, 8, 6000)
	for step in 5:
		if use_thread:
			service.dispatch_step()
			_wait_for_publish(service, 4000)
		else:
			service.step_now(7 * 60 + 30, SimService.TICK_GAME_SECONDS)
	var fingerprint := {
		"histogram": service.get_state_histogram(),
		"distance": service.get_total_distance_m(),
	}
	_free_service(service)
	return fingerprint


## Poll publish_if_done() (never blocks the tree; the test just waits). True when
## the step was applied within `limit_msec`.
func _wait_for_publish(service: SimService, limit_msec: int) -> bool:
	var waited := 0
	while waited < limit_msec:
		if service.publish_if_done():
			return true
		OS.delay_msec(1)
		waited += 1
	return service.publish_if_done()
