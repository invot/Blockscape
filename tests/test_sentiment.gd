extends "res://tests/TestCase.gd"
## P4.3 — the subjective layer (lane S3), headless.
##
## Covers the prompt's acceptance list: exact curve values at every breakpoint, a
## hand-computed noise+delay cause pair, a deterministic replay, a rollup mean equal
## to a brute-force mean over the same agents, and a card that renders a neutral
## citizen with zero causes without collapsing. Extras: the 1/10-per-tick sweep,
## change-only rescoring, recycled slots, the follow-cam beat, save round-trip, the
## degraded path with no services, and P4.1's optional-root seam.
##
## Services are faked under their real keys and unregistered again in the same test
## (contract §9). No window is opened: every assertion is logic.

const CARD_SCENE := "res://ui/CitizenCard.tscn"
const ROOT_SCENE := "res://systems/sim/sentiment/SentimentRoot.tscn"
const AGENT_ROOT_SCENE := "res://systems/sim/AgentRoot.tscn"
const ADULT := ScheduleTable.AgeGroup.ADULT
const CAUSE_IDS := SentimentCurves.CAUSE_IDS
## Weight 1 on every curve, so a breakpoint delta reaches the score unchanged.
const OPEN_TRAITS := {
	"noise_tolerance": 0.0,
	"green_affinity": 1.0,
	"errand_patience": 0.0,
	"commute_patience": 0.0,
}

var _seen_actions: Array[StringName] = []
var _seen_targets: Array[Object] = []


# --- fakes ------------------------------------------------------------------

class FakeMetrics:
	extends RefCounted
	var base_noise := 45.0
	var x_slope := 0.0
	var pollution := 40.0
	var published: Dictionary = {}
	## Every point the service sampled, noise and pollution alike (A5: the sample
	## must be the home parcel, never the walking position).
	var sampled: Array[Vector2] = []
	## Every set_sentiment() call, in order (A3: the clear is exactly one write).
	var writes: Array[Dictionary] = []

	func sample_noise(xz: Vector2) -> float:
		sampled.append(xz)
		return base_noise + x_slope * xz.x

	func sample_pollution(xz: Vector2) -> float:
		sampled.append(xz)
		return pollution

	func set_sentiment(parcel_index: int, mean: float, count: int) -> void:
		published[parcel_index] = {"mean": mean, "count": count}
		writes.append({"parcel": parcel_index, "mean": mean, "count": count})

	func get_sentiment(parcel_index: int) -> Dictionary:
		var entry: Variant = published.get(parcel_index)
		if entry == null:
			return {"mean": 0.0, "count": 0}
		return entry


class FakeParcels:
	extends RefCounted
	var parcels: Array = []

	func get_parcels() -> Array:
		return parcels


class FakeMobility:
	extends RefCounted
	var length_m := 400.0

	func get_route_length(_from_xz: Vector2, _to_xz: Vector2) -> float:
		return length_m


class FakeUtilities:
	extends RefCounted
	var served := true

	func is_served(_parcel_id: StringName, _service: StringName) -> bool:
		return served


class FakeCamera:
	extends RefCounted
	var frames: Array[Vector3] = []

	func frame_position(point: Vector3, _radius: float = 20.0) -> void:
		frames.append(point)


class FakeCitizen:
	extends RefCounted
	var kind := &"citizen"
	var id := &"cit_77"
	var title := "Citizen cit_77"
	var rows: Array = []

	func get_inspect_kind() -> StringName:
		return kind

	func get_inspect_title() -> String:
		return title

	func get_inspect_rows() -> Array:
		return rows

	func get_inspect_actions() -> Array:
		return []

	func get_agent_id() -> StringName:
		return id


class FakeSentiment:
	extends RefCounted
	var causes: Array = []
	var name_text := "Ada Chen"

	func get_causes_for_agent(_agent_id: StringName) -> Array:
		return causes

	func get_citizen_name(_agent_id: StringName) -> String:
		return name_text


# --- curves -----------------------------------------------------------------

func test_curves_are_exact_at_every_breakpoint() -> void:
	for raw_id in CAUSE_IDS:
		var curve_id: StringName = raw_id
		var points: Array = SentimentCurves.points_for(curve_id)
		check_true(points.size() >= 3, "%s has a breakpoint table" % curve_id)
		if points.is_empty():
			continue
		var first: Array = points[0]
		var first_x := float(first[0])
		var first_y := float(first[1])
		check_eq(
			SentimentCurves.evaluate(curve_id, first_x), first_y,
			"%s is exact at its first breakpoint" % curve_id
		)
		var previous_x := first_x
		var previous_y := first_y
		for index in range(1, points.size()):
			var point: Array = points[index]
			var point_x := float(point[0])
			var point_y := float(point[1])
			check_true(
				point_x > previous_x, "%s breakpoints ascend at %f" % [curve_id, point_x]
			)
			check_eq(
				SentimentCurves.evaluate(curve_id, point_x), point_y,
				"%s is exact at breakpoint %f" % [curve_id, point_x]
			)
			var midpoint := (previous_x + point_x) * 0.5
			check_almost(
				SentimentCurves.evaluate(curve_id, midpoint),
				(previous_y + point_y) * 0.5,
				0.0001,
				"%s is linear between breakpoints" % curve_id
			)
			previous_x = point_x
			previous_y = point_y
		check_eq(
			SentimentCurves.evaluate(curve_id, first_x - 500.0), first_y,
			"%s clamps below the first breakpoint" % curve_id
		)
		check_eq(
			SentimentCurves.evaluate(curve_id, previous_x + 500.0), previous_y,
			"%s clamps above the last breakpoint" % curve_id
		)
	check_eq(SentimentCurves.evaluate(&"nonsense", 5.0), 0.0, "an unknown curve is neutral")


func test_neutral_inputs_are_the_zero_points() -> void:
	for raw_id in CAUSE_IDS:
		var curve_id: StringName = raw_id
		check_eq(
			SentimentCurves.evaluate(curve_id, SentimentCurves.neutral_input(curve_id)),
			0.0,
			"%s: the neutral input sits on the zero point" % curve_id
		)
		check_true(
			SentimentCurves.has_curve(curve_id), "%s has a curve" % curve_id
		)
		check_false(
			SentimentCurves.cause_label(curve_id).is_empty(),
			"%s has chip copy" % curve_id
		)


func test_traits_are_drawn_from_the_seed() -> void:
	var first := AgentProfile.traits_for_seed(424242)
	var second := AgentProfile.traits_for_seed(424242)
	check_eq(first, second, "the same seed draws the same four traits")
	for key in ["noise_tolerance", "green_affinity", "errand_patience", "commute_patience"]:
		var value := float(first.get(key, -1.0))
		check_true(value >= 0.0 and value <= 1.0, "%s stays in [0,1]" % key)
	check_ne(first, AgentProfile.traits_for_seed(424243), "a different seed draws different traits")

	# The live path: SimService derives the traits from the saved seed column.
	var city := _build_city(1, null)
	var sim: SimService = city["sim"]
	_add_agents(sim, 1, 1, 424242)
	check_eq(sim.get_agent_traits(0), first, "SimService reads the same traits from the table")
	_free_city(city)


# --- scoring ----------------------------------------------------------------

func test_score_is_exact_at_every_curve_breakpoint() -> void:
	for raw_id in CAUSE_IDS:
		var curve_id: StringName = raw_id
		for raw_point in SentimentCurves.points_for(curve_id):
			var point: Array = raw_point
			var point_x := float(point[0])
			var point_y := float(point[1])
			var inputs := SentimentCurves.NEUTRAL_INPUTS.duplicate()
			inputs[curve_id] = point_x
			var result := SentimentScorer.score(
				float(inputs[SentimentCurves.NOISE_DB]),
				float(inputs[SentimentCurves.GROCERY_M]),
				float(inputs[SentimentCurves.CANOPY_PCT]),
				float(inputs[SentimentCurves.COMMUTE_DELAY_MIN]),
				float(inputs[SentimentCurves.UTILITY_RELIABILITY]),
				float(inputs[SentimentCurves.POLLUTION_AQI]),
				OPEN_TRAITS
			)
			var expected := clampi(50 + roundi(point_y), 0, 100)
			check_eq(
				int(result["score"]), expected,
				"%s at %f scores %d" % [curve_id, point_x, expected]
			)


func test_top_two_causes_match_a_hand_computed_case() -> void:
	# 75 dB(A) is -22 and a 20-minute commute is -9; every other curve is neutral
	# and every weight is 1, so the score is 50 - 31 = 19.
	var inputs := SentimentCurves.NEUTRAL_INPUTS.duplicate()
	inputs[SentimentCurves.NOISE_DB] = 75.0
	inputs[SentimentCurves.COMMUTE_DELAY_MIN] = 20.0
	var result := SentimentScorer.score(
		float(inputs[SentimentCurves.NOISE_DB]),
		float(inputs[SentimentCurves.GROCERY_M]),
		float(inputs[SentimentCurves.CANOPY_PCT]),
		float(inputs[SentimentCurves.COMMUTE_DELAY_MIN]),
		float(inputs[SentimentCurves.UTILITY_RELIABILITY]),
		float(inputs[SentimentCurves.POLLUTION_AQI]),
		OPEN_TRAITS
	)
	check_eq(int(result["score"]), 19, "the hand-computed score")
	var causes: Array = result["causes"]
	check_eq(causes.size(), 2, "two causes, not six terms")
	check_eq(StringName(str(causes[0]["cause"])), SentimentCurves.NOISE_DB, "noise is the top cause")
	check_eq(int(causes[0]["delta"]), -22, "noise contributes -22")
	check_eq(String(causes[0]["label"]), "Noisy at home", "the chip copy for noise, scoped to the home")
	check_eq(int(causes[0]["tone"]), SentimentScorer.TONE_BAD, "a negative delta is bad")
	check_eq(
		StringName(str(causes[1]["cause"])), SentimentCurves.COMMUTE_DELAY_MIN,
		"the commute is second"
	)
	check_eq(int(causes[1]["delta"]), -9, "the commute contributes -9")

	# A third, weaker complaint never displaces either of the top two.
	inputs[SentimentCurves.CANOPY_PCT] = 0.0
	var with_canopy := SentimentScorer.score(
		float(inputs[SentimentCurves.NOISE_DB]),
		float(inputs[SentimentCurves.GROCERY_M]),
		float(inputs[SentimentCurves.CANOPY_PCT]),
		float(inputs[SentimentCurves.COMMUTE_DELAY_MIN]),
		float(inputs[SentimentCurves.UTILITY_RELIABILITY]),
		float(inputs[SentimentCurves.POLLUTION_AQI]),
		OPEN_TRAITS
	)
	var still: Array = with_canopy["causes"]
	check_eq(still.size(), 2, "still two chips")
	check_eq(StringName(str(still[1]["cause"])), SentimentCurves.COMMUTE_DELAY_MIN, "the second cause stays")


func test_every_non_neutral_score_ships_a_cause() -> void:
	# The score is the sum of the rounded terms, so a non-neutral score always has
	# a term a chip can show. A matrix of near-neutral samples is where the old
	# "51 with no cause" failure lived: six sub-half-point terms that cancel.
	var checked := 0
	for noise_step in range(-3, 4):
		for canopy_step in range(-3, 4):
			var inputs := SentimentCurves.NEUTRAL_INPUTS.duplicate()
			inputs[SentimentCurves.NOISE_DB] = 44.75 + float(noise_step) * 0.1
			inputs[SentimentCurves.CANOPY_PCT] = 26.0 + float(canopy_step) * 0.1
			var result := SentimentScorer.score(
				float(inputs[SentimentCurves.NOISE_DB]),
				float(inputs[SentimentCurves.GROCERY_M]),
				float(inputs[SentimentCurves.CANOPY_PCT]),
				float(inputs[SentimentCurves.COMMUTE_DELAY_MIN]),
				float(inputs[SentimentCurves.UTILITY_RELIABILITY]),
				float(inputs[SentimentCurves.POLLUTION_AQI]),
				OPEN_TRAITS
			)
			var score := int(result["score"])
			var causes: Array = result["causes"]
			checked += 1
			check_true(score == 50 or causes.size() >= 1, "score %d ships a cause" % score)
	check_eq(checked, 49, "the near-neutral matrix ran")
	var audit_sample := SentimentScorer.score(44.75, 297.0, 26.0, 5.85, 0.96, 39.0, {})
	check_true(
		int(audit_sample["score"]) == 50 or (audit_sample["causes"] as Array).size() > 0,
		"the 51-with-no-cause case cannot exist"
	)


func test_positive_causes_wear_praise_copy() -> void:
	# A leafy, fully served street: +7 greenery and +2 reliability. The chips must
	# read as praise, not "Little greenery +7" / "Power cuts +2" in green (A1).
	var inputs := SentimentCurves.NEUTRAL_INPUTS.duplicate()
	inputs[SentimentCurves.CANOPY_PCT] = 75.0
	inputs[SentimentCurves.UTILITY_RELIABILITY] = 1.0
	var result := SentimentScorer.score(
		float(inputs[SentimentCurves.NOISE_DB]),
		float(inputs[SentimentCurves.GROCERY_M]),
		float(inputs[SentimentCurves.CANOPY_PCT]),
		float(inputs[SentimentCurves.COMMUTE_DELAY_MIN]),
		float(inputs[SentimentCurves.UTILITY_RELIABILITY]),
		float(inputs[SentimentCurves.POLLUTION_AQI]),
		OPEN_TRAITS
	)
	check_eq(int(result["score"]), 59, "+7 greenery and +2 reliability")
	var causes: Array = result["causes"]
	check_eq(causes.size(), 2, "two praise chips")
	check_eq(
		StringName(str(causes[0]["cause"])), SentimentCurves.CANOPY_PCT, "greenery leads"
	)
	check_eq(int(causes[0]["delta"]), 7, "greenery is +7")
	check_eq(String(causes[0]["label"]), "Lots of greenery", "praise copy for greenery")
	check_eq(int(causes[0]["tone"]), SentimentScorer.TONE_GOOD, "and a good tone")
	check_eq(
		StringName(str(causes[1]["cause"])), SentimentCurves.UTILITY_RELIABILITY,
		"reliability is second"
	)
	check_eq(int(causes[1]["delta"]), 2, "reliability is +2")
	check_eq(
		String(causes[1]["label"]), "Reliable power", "praise copy, not 'Power cuts'"
	)
	check_eq(int(causes[1]["tone"]), SentimentScorer.TONE_GOOD, "and a good tone")

	# The same curves keep complaint copy for a negative delta; zero is neutral.
	check_eq(
		SentimentCurves.cause_label(SentimentCurves.CANOPY_PCT, -3),
		"Little greenery", "complaint copy stays"
	)
	check_eq(
		SentimentCurves.cause_label(SentimentCurves.UTILITY_RELIABILITY, -9),
		"Power cuts", "a cut is a complaint"
	)
	check_eq(
		SentimentCurves.cause_label(SentimentCurves.CANOPY_PCT, 0),
		"Little greenery", "a zero delta is not praise"
	)
	for raw_id in CAUSE_IDS:
		var curve_id: StringName = raw_id
		check_true(
			SentimentCurves.PRAISE_LABELS.has(curve_id),
			"%s has real praise copy, not a capitalised id" % curve_id
		)
		check_ne(
			SentimentCurves.cause_label(curve_id, 4),
			SentimentCurves.cause_label(curve_id, -4),
			"%s has both a praise and a complaint label" % curve_id
		)


func test_neutral_citizen_has_no_causes() -> void:
	var result := SentimentScorer.score(
		SentimentCurves.neutral_input(SentimentCurves.NOISE_DB),
		SentimentCurves.neutral_input(SentimentCurves.GROCERY_M),
		SentimentCurves.neutral_input(SentimentCurves.CANOPY_PCT),
		SentimentCurves.neutral_input(SentimentCurves.COMMUTE_DELAY_MIN),
		SentimentCurves.neutral_input(SentimentCurves.UTILITY_RELIABILITY),
		SentimentCurves.neutral_input(SentimentCurves.POLLUTION_AQI),
		OPEN_TRAITS
	)
	check_eq(int(result["score"]), 50, "neutral is 50")
	var causes: Array = result["causes"]
	check_eq(causes.size(), 0, "a neutral score ships no cause chip")
	check_eq(SentimentScorer.neutral_score({}), 50, "the degraded helper agrees")

	# The clamp holds at both ends of a hostile and a perfect sample.
	var worst := SentimentScorer.score(120.0, 0.0, 100.0, 90.0, 0.0, 100.0, OPEN_TRAITS)
	check_true(int(worst["score"]) >= 0, "the score never goes below 0")
	var best := SentimentScorer.score(0.0, 0.0, 100.0, 0.0, 1.0, 0.0, OPEN_TRAITS)
	check_true(int(best["score"]) <= 100, "the score never goes above 100")


# --- the sweep --------------------------------------------------------------

func test_sweep_scores_a_tenth_per_tick_and_only_on_change() -> void:
	var city := _build_city(4, _make_metrics(45.0), _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 40, 4, 1000)

	sentiment.advance_tick()
	check_eq(sentiment.get_last_sweep_visits(), 4, "one tenth of 40 agents per tick")
	for step in 9:
		sentiment.advance_tick()
	check_eq(sentiment.get_recompute_count(), 40, "ten ticks scored every citizen once")

	for step in 10:
		sentiment.advance_tick()
	check_eq(sentiment.get_recompute_count(), 40, "an unchanged city is never rescored")

	# P4.1 publishes a birth at the next swap, so the first step after add_agent()
	# only settles the pending rows; the second one moves and reschedules.
	sim.step_now(0)
	sim.step_now(480) ## 08:00: every adult leaves for work
	for step in 10:
		sentiment.advance_tick()
	check_eq(sentiment.get_recompute_count(), 80, "the state change rescored each citizen once")

	# mark_all_dirty() is the hook a metric or utility change uses.
	sentiment.mark_all_dirty()
	for step in 10:
		sentiment.advance_tick()
	check_eq(sentiment.get_recompute_count(), 120, "a forced rescore goes through the sweep")
	check_eq(sentiment.get_last_sweep_visits(), 4, "the cadence never changes")
	_free_city(city)


func test_recycled_slot_is_rescored() -> void:
	var city := _build_city(2, _make_metrics(60.0), _make_parcels(2))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 2, 3000)
	for step in 10:
		sentiment.advance_tick()
	check_eq(sentiment.get_recompute_count(), 4, "four citizens scored")

	sim.remove_agent(1)
	var household := sim.add_household(1, 1)
	var replacement := sim.add_agent(household, 1, 0, ADULT, 1, 999999)
	check_eq(replacement, 1, "the free list reused the tombstoned slot")

	for step in 10:
		sentiment.advance_tick()
	check_eq(sentiment.get_recompute_count(), 5, "a new id in a reused slot is rescored")
	_free_city(city)


func test_recycled_slot_serves_no_causes_before_its_first_score() -> void:
	var city := _build_city(2, _make_metrics(70.0), _make_parcels(2))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 2, 15000)
	for step in 10:
		sentiment.advance_tick()
	var victim := _first_with_causes(sentiment, 4)
	check_true(victim >= 0, "a citizen has a chip to recycle")
	if victim < 0:
		_free_city(city)
		return
	var table := sim.get_table()
	var home := int(table.home_parcel[victim])
	var old_id := StringName(sim.get_agent_row(victim)["id"])

	sim.remove_agent(victim)
	check_eq(sentiment.get_causes(victim).size(), 0, "a tombstone serves no chips")
	var household := sim.add_household(home, 1)
	var replacement := sim.add_agent(household, home, 0, ADULT, 1, 999999)
	check_eq(replacement, victim, "the free list reused the slot")
	var new_id := StringName(sim.get_agent_row(victim)["id"])
	check_ne(new_id, old_id, "the slot holds a new citizen")
	check_true(sim.has_agent(victim), "the new citizen is alive")
	check_eq(
		sentiment.get_causes(victim).size(), 0,
		"the recycled slot serves no chips before its first score (A2)"
	)
	check_eq(
		sentiment.get_causes_for_agent(new_id).size(), 0, "and none by the new id"
	)
	check_eq(sentiment.index_of_agent(old_id), -1, "the old id no longer resolves")

	for step in 10:
		sentiment.advance_tick()
	check_eq(sentiment.index_of_agent(new_id), victim, "the new id resolves after a score")
	_free_city(city)


func test_scores_reach_the_agent_table() -> void:
	var city := _build_city(4, _make_metrics(75.0), _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 20, 4, 4000)
	for step in 10:
		sentiment.advance_tick()
	for index in 20:
		var row := sim.get_agent_row(index)
		var score := sentiment.get_score(index)
		check_eq(int(row["sentiment"]), score, "agent %d: the table carries the score" % index)
		check_true(score >= 0 and score <= 100, "agent %d: %d is in 0..100" % [index, score])
		check_true(sentiment.get_causes(index).size() > 0, "agent %d ships a cause" % index)
	_free_city(city)


func test_a_noisy_street_lowers_every_score() -> void:
	var quiet := _scored_district(45.0)
	var noisy := _scored_district(75.0)
	check_eq(quiet["scores"].size(), 20, "twenty citizens in the quiet run")
	check_eq(noisy["scores"].size(), 20, "twenty citizens in the noisy run")
	for index in 20:
		var before := int((quiet["scores"] as Array)[index])
		var after := int((noisy["scores"] as Array)[index])
		check_true(after < before, "agent %d: %d dB is worse than 45 dB (%d < %d)" % [index, 75, after, before])
	for parcel in 4:
		var before: Dictionary = (quiet["rollups"] as Array)[parcel]
		var after: Dictionary = (noisy["rollups"] as Array)[parcel]
		check_true(
			float(after["mean"]) < float(before["mean"]),
			"parcel %d: the happiness meter moves down" % parcel
		)


func test_rollup_mean_equals_a_brute_force_mean() -> void:
	var parcels := _make_parcels(4)
	var metrics := _make_metrics(60.0, 0.05)
	var city := _build_city(4, metrics, parcels)
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 24, 4, 5000)
	for step in 20:
		sentiment.advance_tick() ## tick 20 publishes the 1 Hz rollup

	var table := sim.get_table()
	for parcel in 4:
		var total := 0
		var count := 0
		for index in 24:
			if int(table.home_parcel[index]) != parcel:
				continue
			total += int(table.sentiment[index])
			count += 1
		check_true(count > 0, "parcel %d has residents" % parcel)
		var want := float(total) / float(count)
		var published := metrics.get_sentiment(parcel)
		check_almost(float(published["mean"]), want, 0.0001, "parcel %d: MetricsService mean" % parcel)
		check_eq(int(published["count"]), count, "parcel %d: MetricsService count" % parcel)
		var rollup := sentiment.get_parcel_rollup(parcel)
		check_almost(float(rollup["mean"]), want, 0.0001, "parcel %d: the service rollup" % parcel)
		check_eq(int(rollup["count"]), count, "parcel %d: the service count" % parcel)
	_free_city(city)


func test_mark_all_dirty_keeps_the_chips_readable() -> void:
	# A parcel edit marks every score dirty. The chips stay readable until the sweep
	# replaces them: with the clock paused no tick comes, and the card must not blank
	# a citizen it already knows. A2's guard is identity-only for this reason.
	var city := _build_city(2, _make_metrics(70.0), _make_parcels(2))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 2, 16000)
	for step in 10:
		sentiment.advance_tick()
	var citizen := _first_with_causes(sentiment, 4)
	check_true(citizen >= 0, "a scored citizen has chips")
	if citizen < 0:
		_free_city(city)
		return
	var before := sentiment.get_causes(citizen)
	sentiment.mark_all_dirty()
	var after := sentiment.get_causes(citizen)
	check_eq(after.size(), before.size(), "the chips survive the dirty mark")
	check_eq(
		StringName(str(after[0]["cause"])), StringName(str(before[0]["cause"])),
		"the top chip is still the same opinion"
	)
	check_eq(int(after[0]["delta"]), int(before[0]["delta"]), "with the same delta")
	_free_city(city)


func test_emptied_parcel_clears_its_published_rollup() -> void:
	var metrics := _make_metrics(45.0)
	var city := _build_city(2, metrics, _make_parcels(2))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 2, 2, 13000) ## agent 0 lives in parcel 0, agent 1 in parcel 1
	for step in 20:
		sentiment.advance_tick()
	check_eq(int(metrics.get_sentiment(0)["count"]), 1, "parcel 0 starts inhabited")

	sim.remove_agent(0)
	sentiment.publish_rollups()
	var cleared := metrics.get_sentiment(0)
	check_eq(int(cleared["count"]), 0, "the emptied parcel publishes count 0")
	check_eq(float(cleared["mean"]), 0.0, "and a zero mean, not the last one")
	check_eq(_clear_writes(metrics), 1, "the clear is exactly one write")
	check_eq(int(metrics.get_sentiment(1)["count"]), 1, "the neighbour is untouched")

	sentiment.publish_rollups()
	check_eq(_clear_writes(metrics), 1, "a still-empty parcel is not rewritten")
	check_eq(int(sentiment.get_parcel_rollup(0)["count"]), 0, "the service rollup is zero too")

	# A new household moves in: the lot publishes residents again.
	var household := sim.add_household(0, 1)
	check_true(sim.add_agent(household, 0, 1, ADULT, 1, 13001) >= 0, "a newcomer arrives")
	sentiment.mark_all_dirty()
	for step in 10:
		sentiment.advance_tick()
	sentiment.publish_rollups()
	check_true(int(metrics.get_sentiment(0)["count"]) > 0, "the lot publishes residents again")
	_free_city(city)


func test_noise_and_pollution_are_sampled_at_home() -> void:
	# Noise rises 0.5 dB(A) per metre east. The opinion describes where the citizen
	# lives, so neither the sample point nor the score follows a walk (A5).
	var metrics := _make_metrics(45.0, 0.5)
	var city := _build_city(4, metrics, _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 4, 14000)
	for step in 10:
		sentiment.advance_tick()
	var table := sim.get_table()
	var homes: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(40.0, 0.0),
		Vector2(80.0, 0.0),
		Vector2(120.0, 0.0),
	]

	metrics.sampled.clear()
	for step in 10:
		sentiment.advance_tick()
	check_eq(metrics.sampled.size(), 0, "an unchanged city is not resampled")

	sentiment.mark_all_dirty()
	metrics.sampled.clear()
	for step in 10:
		sentiment.advance_tick()
	for home in homes:
		check_true(metrics.sampled.has(home), "the home parcel at %s was sampled" % home)
	var before: Array[int] = []
	for index in 4:
		before.append(sentiment.get_score(index))

	# Walk everyone 200 m east, where the metrics read 145 dB(A).
	for index in 4:
		table.plan_x[index] = 200.0
		table.plan_z[index] = 200.0
	sentiment.mark_all_dirty()
	metrics.sampled.clear()
	for step in 10:
		sentiment.advance_tick()
	for index in 4:
		check_eq(
			sentiment.get_score(index), before[index],
			"agent %d: the walk changes no score" % index
		)
	check_eq(metrics.sampled.size(), 4 * 2, "four citizens, noise and pollution, no more")
	for point in metrics.sampled:
		check_true(point.x < 200.0, "no sample follows the citizen to x=200")
		check_true(homes.has(point), "every sample is a home parcel")

	# A citizen with no home parcel falls back to its own position.
	var household := sim.add_household(0, 1)
	var homeless := sim.add_agent(
		household, AgentTable.NO_PARCEL, AgentTable.NO_PARCEL, ADULT, 1, 15001
	)
	check_true(homeless >= 0, "a citizen without a home lot exists")
	table.plan_x[homeless] = 100.0
	table.plan_z[homeless] = 0.0
	sentiment.mark_all_dirty()
	metrics.sampled.clear()
	for step in 10:
		sentiment.advance_tick()
	check_true(
		metrics.sampled.has(Vector2(100.0, 0.0)), "a homeless citizen samples where it stands"
	)
	_free_city(city)


func test_determinism_replay() -> void:
	var first := _fingerprint()
	var second := _fingerprint()
	check_true(first.size() > 20, "the fingerprint has content")
	check_eq(first, second, "two identical 20-tick runs produce identical sentiment")


# --- follow cam -------------------------------------------------------------

func test_follow_cam_frames_the_citizen_and_stops() -> void:
	var city := _build_city(4, _make_metrics(45.0), _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 4, 6000)
	var camera := FakeCamera.new()
	sentiment.set_camera_override(camera)

	var citizen := sim.get_inspectable(0)
	var agent_id := StringName(sim.get_agent_row(0)["id"])
	EventBus.action_requested.emit(&"follow", citizen)
	check_eq(sentiment.get_followed_id(), agent_id, "the follow action names the citizen")
	check_eq(camera.frames.size(), 1, "the camera framed the citizen at once")
	check_almost(camera.frames[0].x, sim.get_table().plan_x[0], 0.001, "the frame uses the plan position")

	for step in 5:
		sentiment.advance_tick()
	check_eq(camera.frames.size(), 2, "the follow re-frames on its own beat")
	var first_point := camera.frames[1]
	sim.step_now(0)
	sim.step_now(480)
	for step in 5:
		sentiment.advance_tick()
	check_eq(camera.frames.size(), 3, "the camera keeps following")
	check_ne(camera.frames[2], first_point, "the new position moved the camera")

	sim.remove_agent(0)
	for step in 5:
		sentiment.advance_tick()
	check_false(sentiment.is_following(), "a removed citizen ends the follow")
	check_eq(sentiment.get_followed_id(), &"", "the followed id is cleared")
	_free_city(city)


# --- the card ---------------------------------------------------------------

func test_card_renders_rows_chips_and_follow() -> void:
	var fake := FakeSentiment.new()
	fake.name_text = "Ada Chen"
	fake.causes = [
		{"cause": &"canopy", "delta": 7, "label": "Lots of greenery", "tone": 1},
		{"cause": &"commute_delay", "delta": -9, "label": "Long commute", "tone": 3},
	]
	_register_sentiment(fake)
	var card := _make_card()
	if card == null:
		ServiceLocator.unregister(&"sentiment", fake)
		return
	var citizen := FakeCitizen.new()
	citizen.rows = _citizen_rows()
	check_true(card.show_target(citizen), "a citizen opens the card")
	check_eq(card.get_title_text(), "Ada Chen", "the service supplies the display name")
	check_eq(card.get_badge_text(), "CITIZEN", "the kind badge")
	check_eq(card.get_row_count(), 6, "all six rows render")
	check_eq(card.get_chip_count(), 2, "two opinion chips")
	var texts := card.get_chip_texts()
	check_eq(texts[0], "Lots of greenery +7", "a positive chip keeps its praise copy and plus sign")
	check_eq(texts[1], "Long commute -9", "the second chip")
	check_eq(card.get_row_text(0), "Age", "get_row_text reads the row label")
	check_eq(card.get_row_value(0), "Adult", "the value label renders")
	check_eq(card.get_row_value(5), "24 / 100", "the mood value renders")
	check_false(card.is_opinion_note_visible(), "chips replace the neutral note")
	check_true(card.visible, "the card is on screen")
	check_true(card.get_combined_minimum_size().y > 0.0, "the card has a real height")

	_seen_actions.clear()
	_seen_targets.clear()
	EventBus.action_requested.connect(_record_action)
	card.get_follow_button().pressed.emit()
	EventBus.action_requested.disconnect(_record_action)
	var wanted: Array[StringName] = [&"follow"]
	check_eq(_seen_actions, wanted, "Follow emits the follow action")
	check_true(_seen_targets[0] == citizen, "the citizen travels with the action")

	card.free()
	ServiceLocator.unregister(&"sentiment", fake)


func test_card_with_zero_causes_keeps_its_layout() -> void:
	var fake := FakeSentiment.new()
	fake.causes = []
	_register_sentiment(fake)
	var card := _make_card()
	if card == null:
		ServiceLocator.unregister(&"sentiment", fake)
		return
	var citizen := FakeCitizen.new()
	citizen.rows = _citizen_rows()
	check_true(card.show_target(citizen), "a neutral citizen still opens")
	check_eq(card.get_chip_count(), 0, "no chips without causes")
	check_true(card.is_opinion_note_visible(), "the neutral line replaces the chips")
	check_eq(card.get_row_count(), 6, "the rows are untouched")
	check_true(card.visible, "the card stays on screen")
	check_true(card.get_combined_minimum_size().y > 0.0, "zero causes never collapse the card")
	check_eq(card.get_title_text(), "Ada Chen", "the name is still shown")

	# No service at all: fall back to the inspectable title, still with a layout.
	ServiceLocator.unregister(&"sentiment", fake)
	check_true(card.show_target(citizen), "a citizen opens without the service")
	check_eq(card.get_title_text(), "Citizen cit_77", "the target title is the fallback")
	check_eq(card.get_chip_count(), 0, "no invented chips")
	check_true(card.get_combined_minimum_size().y > 0.0, "the card still has height")
	card.layout_near(Vector2(1280, 720), Vector2(5000, 5000))
	check_true(
		card.position.x + card.size.x <= 1280.0 - CitizenCard.SCREEN_MARGIN + 0.01,
		"the card clamps inside the viewport"
	)
	card.layout_near(Vector2(1280, 720), Vector2.INF)
	check_true(card.position.x >= CitizenCard.SCREEN_MARGIN, "no anchor centres the card")
	card.free()


func test_card_rejects_a_non_citizen() -> void:
	var card := _make_card()
	if card == null:
		return
	var target := FakeCitizen.new()
	target.kind = &"parcel"
	check_false(card.show_target(target), "a parcel is not a citizen card target")
	check_false(card.visible, "the card stays hidden")
	check_false(CitizenCard.is_citizen(target), "the static check agrees")
	card.free()


func test_card_reads_the_real_agent_inspector() -> void:
	var city := _build_city(2, _make_metrics(45.0), _make_parcels(2))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 1, 2, 7000)
	for step in 10:
		sentiment.advance_tick()
	var card := _make_card()
	if card == null:
		_free_city(city)
		return
	var inspector := sim.get_inspectable(0)
	check_true(card.show_target(inspector), "the live inspector opens the card")
	var labels: Array[String] = []
	var values: Dictionary = {}
	for index in card.get_row_count():
		var row_label := card.get_row_text(index)
		var row_value := card.get_row_value(index)
		labels.append(row_label)
		values[row_label] = row_value
		check_false(row_value.is_empty(), "row %d renders a value, not just a label" % index)
		check_ne(row_value, row_label, "row %d: the value is not the label" % index)
	for wanted in ["Age", "Household", "Home", "Workplace", "Activity", "Mood"]:
		check_true(labels.has(wanted), "the card carries the %s row" % wanted)
	# Real values, read from the live table: age, home parcel, activity and mood
	# (A4 — the old test proved only that the labels existed).
	var table := sim.get_table()
	check_eq(
		String(values.get("Age", "")),
		ScheduleTable.age_group_name(int(table.age_group[0])),
		"the Age row shows the citizen's age group"
	)
	check_eq(
		String(values.get("Home", "")),
		"Parcel #%d" % int(table.home_parcel[0]),
		"the Home row shows the home parcel index"
	)
	check_eq(
		String(values.get("Activity", "")),
		ScheduleTable.state_name(int(table.state[0])),
		"the Activity row shows the schedule state"
	)
	check_eq(
		String(values.get("Mood", "")),
		"%d / 100" % int(table.sentiment[0]),
		"the Mood row shows the score the service wrote"
	)
	check_true(card.get_title_text().contains(" "), "the id title became a display name")
	check_eq(card.get_badge_text(), "CITIZEN", "the badge names the kind")
	card.free()
	ServiceLocator.unregister(&"sentiment", sentiment)
	_free_city(city)


# --- save, degraded path, roots --------------------------------------------

func test_mobility_utilities_and_canopy_reach_the_score() -> void:
	# The three source paths with no per-agent signal: a long sidewalk route, an
	# unserved grid and a treeless street against a short, served, green one.
	var bad := _service_district(false, 0.0, 4000.0)
	var good := _service_district(true, 60.0, 40.0)
	check_eq(bad["scores"].size(), good["scores"].size(), "the same citizens in both runs")
	var praise_seen := 0
	for index in (bad["scores"] as Array).size():
		check_true(
			int((bad["scores"] as Array)[index]) < int((good["scores"] as Array)[index]),
			"agent %d: worse services and a longer commute score lower" % index
		)
		var ids: Array[StringName] = []
		for cause in (bad["causes"] as Array)[index]:
			ids.append(StringName(str(cause["cause"])))
		check_true(
			ids.has(SentimentCurves.UTILITY_RELIABILITY),
			"agent %d: a power cut is a cause" % index
		)
		# The service's chips choose copy by the sign of their delta (A1).
		for cause in (good["causes"] as Array)[index]:
			var cause_id := StringName(str(cause["cause"]))
			var delta := int(cause["delta"])
			check_eq(
				String(str(cause["label"])),
				SentimentCurves.cause_label(cause_id, delta),
				"agent %d: the chip copy follows its sign" % index
			)
			if delta > 0:
				praise_seen += 1
				check_ne(
					String(str(cause["label"])),
					SentimentCurves.cause_label(cause_id),
					"agent %d: a positive chip never wears complaint copy" % index
				)


func test_save_round_trip_keeps_causes() -> void:
	var city := _build_city(2, _make_metrics(60.0), _make_parcels(2))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 2, 8000)
	for step in 10:
		sentiment.advance_tick()
	var original := sentiment.get_causes(0)
	check_true(original.size() > 0, "the citizen has a cause to save")
	var state := sentiment.save_state()

	var restored := SentimentService.new()
	check_eq(restored.load_state(state), OK, "the section loads")
	var loaded := restored.get_causes(0)
	check_eq(loaded.size(), original.size(), "the cause count round-trips")
	if loaded.size() > 0:
		check_eq(
			StringName(str(loaded[0]["cause"])), StringName(str(original[0]["cause"])),
			"the top cause round-trips"
		)
		check_eq(int(loaded[0]["delta"]), int(original[0]["delta"]), "its delta round-trips")
	# The section carries the id its causes were scored on (A2); an older section
	# without that binding cannot serve a chip it cannot prove is still valid.
	check_true(state.has("last_id"), "the save binds the causes to their agent ids")
	var stripped := state.duplicate()
	stripped.erase("last_id")
	var legacy := SentimentService.new()
	check_eq(legacy.load_state(stripped), OK, "a section without last_id still loads")
	check_eq(legacy.get_causes(0).size(), 0, "an unbound cache serves no chips")
	legacy.free()

	check_eq(restored.load_state({}), OK, "an absent section is not an error")
	check_eq(restored.get_causes(0).size(), 0, "an absent section clears the cached causes")
	restored.free()

	ServiceLocator.unregister(&"sentiment", sentiment)
	_free_city(city)


func test_degraded_path_without_services() -> void:
	var city := _build_city(0, null, null)
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 4, 1, 9000)
	for step in 10:
		sentiment.advance_tick()
	for index in 4:
		check_eq(sentiment.get_score(index), 50, "no sources means the neutral score")
		check_eq(sentiment.get_causes(index).size(), 0, "and no invented complaint")
	sentiment.publish_rollups()
	check_eq(int(sentiment.get_parcel_rollup(0)["count"]), 0, "no parcels, no rollup")
	_free_city(city)


func test_sentiment_root_installs_the_service() -> void:
	ServiceLocator.unregister(&"sentiment")
	var root := get_tree_root()
	var packed := load(ROOT_SCENE) as PackedScene
	check_true(packed != null, "SentimentRoot.tscn loads")
	if packed == null:
		return
	var instance := packed.instantiate() as SentimentRoot
	check_true(instance != null, "the scene root has the SentimentRoot script")
	if instance == null:
		return
	root.add_child(instance)
	check_true(instance.get_service() != null, "the scene owns the service")
	check_true(
		ServiceLocator.get_service(&"sentiment") == instance.get_service(),
		"the service registers under its key"
	)
	instance.free()
	check_true(ServiceLocator.get_service(&"sentiment") == null, "freeing unregisters")


func test_live_scene_camera_receives_the_follow() -> void:
	# The real Main scene, the real AgentRoot seam and the real camera: no import of
	# lane I's class, just the world viewport's active camera (contract §10).
	var root := get_tree_root()
	var packed := load("res://scenes/Main.tscn") as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		return
	var main := packed.instantiate() as Control
	root.add_child(main)
	# Main.tscn keeps an empty AgentRoot placeholder under LayerRoots for the frozen
	# topology; the installed lane root is the typed one under World (P4.1's seam).
	var agent_root: AgentRoot = null
	var world := main.get_node_or_null("%World") as Node3D
	if world != null:
		for child in world.get_children():
			var candidate := child as AgentRoot
			if candidate != null:
				agent_root = candidate
				break
	check_true(agent_root != null, "the world has the installed AgentRoot")
	if agent_root == null:
		main.free()
		return
	var installed := agent_root.get_optional_child(ROOT_SCENE) as SentimentRoot
	check_true(installed != null, "AgentRoot installed the sentiment root")
	if installed == null:
		main.free()
		return
	var sentiment := installed.get_service()
	var sim := agent_root.get_sim()
	var camera := main.get_node_or_null("%RTSCamera3D") as RTSCamera3D
	check_true(camera != null, "the scene has its camera")
	if camera == null or sentiment == null or sim == null:
		main.free()
		return
	check_true(sentiment.get_camera() == camera, "the service resolves the world camera")

	sim.configure(8, 2)
	var household := sim.add_household(0, 2)
	var index := sim.add_agent(household, 0, 0, ADULT, 2, 12345)
	check_true(index >= 0, "a citizen exists in the live scene")
	if index >= 0:
		camera.set_view(Vector3(100.0, 0.0, 100.0), 0.0, 60.0, 200.0)
		var agent_id := StringName(sim.get_agent_row(index)["id"])
		check_true(sentiment.start_follow(agent_id), "the follow starts on the live camera")
		camera.snap_to_target()
		check_almost(camera.get_focus().x, 0.0, 0.01, "the camera orbits to the citizen's parcel")
		check_almost(camera.get_focus().z, 0.0, 0.01, "the camera orbits on Z too")
		sentiment.stop_follow()
	main.free()
	ServiceLocator.unregister(&"sentiment")


func test_agent_root_installs_the_sentiment_root() -> void:
	ServiceLocator.unregister(&"sentiment")
	var root := get_tree_root()
	var packed := load(AGENT_ROOT_SCENE) as PackedScene
	check_true(packed != null, "AgentRoot.tscn loads")
	if packed == null:
		return
	var agent_root := packed.instantiate() as AgentRoot
	check_true(agent_root != null, "the scene root has the AgentRoot script")
	if agent_root == null:
		return
	root.add_child(agent_root)
	var installed := agent_root.get_optional_child(ROOT_SCENE) as SentimentRoot
	check_true(installed != null, "AgentRoot finds systems/sim/sentiment/SentimentRoot.tscn")
	if installed != null:
		check_true(installed.get_service() != null, "the installed root owns a service")
		check_true(
			ServiceLocator.get_service(&"sentiment") == installed.get_service(),
			"the installed service is registered"
		)
	check_true(agent_root.get_installed_count() >= 1, "the optional-root seam counted it")
	agent_root.free()
	ServiceLocator.unregister(&"sentiment")


# --- helpers ----------------------------------------------------------------

func _build_city(parcel_count: int, metrics: Object, parcels: Object = null) -> Dictionary:
	ServiceLocator.unregister(&"sentiment")
	ServiceLocator.unregister(&"metrics")
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.unregister(&"utilities")
	ServiceLocator.unregister(&"mobility")
	var root := get_tree_root()
	if root == null:
		return {}
	var holder := Node.new()
	root.add_child(holder)
	var sim := SimService.new()
	holder.add_child(sim)
	var sentiment := SentimentService.new()
	holder.add_child(sentiment)
	var anchors := ParcelAnchors.new()
	for index in parcel_count:
		anchors.add_parcel(Vector2(index * 40.0, 0.0), 40, 50.0, 1.0)
	sim.use_parcel_anchors(anchors)
	if metrics != null:
		ServiceLocator.register(&"metrics", metrics)
	if parcels != null:
		ServiceLocator.register(&"parcels", parcels)
	return {
		"holder": holder,
		"sim": sim,
		"sentiment": sentiment,
		"metrics": metrics,
		"parcels": parcels,
	}


func _free_city(city: Dictionary) -> void:
	var metrics: Variant = city.get("metrics")
	if metrics is Object and is_instance_valid(metrics):
		ServiceLocator.unregister(&"metrics", metrics)
	var parcels: Variant = city.get("parcels")
	if parcels is Object and is_instance_valid(parcels):
		ServiceLocator.unregister(&"parcels", parcels)
	var holder: Variant = city.get("holder")
	if holder is Node and is_instance_valid(holder):
		(holder as Node).free()


func _add_agents(sim: SimService, count: int, parcel_count: int, seed_base: int) -> void:
	for index in count:
		var home := index % parcel_count
		var work := (index + 1) % parcel_count
		var household := sim.add_household(home, 2)
		sim.add_agent(household, home, work, ADULT, 2, seed_base + index)


## One fixed district with the three optional sources installed. Returns the
## scores and the causes per agent index, then frees everything it registered.
func _service_district(served: bool, canopy: float, route_m: float) -> Dictionary:
	var city := _build_city(4, _make_metrics(45.0), _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	var mobility := FakeMobility.new()
	mobility.length_m = route_m
	ServiceLocator.register(&"mobility", mobility)
	var utilities := FakeUtilities.new()
	utilities.served = served
	ServiceLocator.register(&"utilities", utilities)
	sentiment.set_canopy_provider(func(_point: Vector2) -> float: return canopy)
	_add_agents(sim, 8, 4, 12000)
	for step in 10:
		sentiment.advance_tick()
	var scores: Array = []
	var causes: Array = []
	for index in 8:
		scores.append(sentiment.get_score(index))
		causes.append(sentiment.get_causes(index))
	_free_city(city)
	ServiceLocator.unregister(&"mobility", mobility)
	ServiceLocator.unregister(&"utilities", utilities)
	return {"scores": scores, "causes": causes}


## Index of the first citizen with at least one chip, or -1.
func _first_with_causes(sentiment: SentimentService, count: int) -> int:
	for index in count:
		if sentiment.get_causes(index).size() > 0:
			return index
	return -1


## How many rollup writes carried count 0 (A3's clear-once check).
func _clear_writes(metrics: FakeMetrics) -> int:
	var count := 0
	for write in metrics.writes:
		if int(write["count"]) == 0:
			count += 1
	return count


func _make_metrics(base_noise: float, x_slope: float = 0.0) -> FakeMetrics:
	var metrics := FakeMetrics.new()
	metrics.base_noise = base_noise
	metrics.x_slope = x_slope
	return metrics


func _make_parcels(count: int) -> FakeParcels:
	var service := FakeParcels.new()
	for index in count:
		var parcel := ZoneParcel.new()
		parcel.id = StringName("lot_sent_%d" % index)
		parcel.zone = (
			ZoneParcel.Zone.COMMERCIAL if index == 1 else ZoneParcel.Zone.RESIDENTIAL
		)
		var origin := Vector2(index * 40.0 - 20.0, -20.0)
		parcel.assign_polygon(PackedVector2Array([
			origin,
			origin + Vector2(40.0, 0.0),
			origin + Vector2(40.0, 40.0),
			origin + Vector2(0.0, 40.0),
		]))
		service.parcels.append(parcel)
	return service


## One fixed district, scored and rolled up, then freed. Used to compare two
## metrics states with identical citizens.
func _scored_district(base_noise: float) -> Dictionary:
	var city := _build_city(4, _make_metrics(base_noise), _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 20, 4, 2000)
	for step in 20:
		sentiment.advance_tick()
	var scores: Array = []
	for index in 20:
		scores.append(sentiment.get_score(index))
	var rollups: Array = []
	for parcel in 4:
		rollups.append(sentiment.get_parcel_rollup(parcel))
	_free_city(city)
	return {"scores": scores, "rollups": rollups}


## Score + cause + rollup fingerprint for the replay test.
func _fingerprint() -> Array:
	var city := _build_city(4, _make_metrics(55.0, 0.05), _make_parcels(4))
	var sim: SimService = city["sim"]
	var sentiment: SentimentService = city["sentiment"]
	_add_agents(sim, 12, 4, 5000)
	sim.step_now(0)
	sim.step_now(480)
	for step in 20:
		sentiment.advance_tick()
	var out: Array = []
	for index in 12:
		out.append(sentiment.get_score(index))
		for cause in sentiment.get_causes(index):
			out.append("%s:%d" % [cause["cause"], int(cause["delta"])])
	for parcel in 4:
		var rollup := sentiment.get_parcel_rollup(parcel)
		out.append("%.3f/%d" % [float(rollup["mean"]), int(rollup["count"])])
	_free_city(city)
	return out


func _make_card() -> CitizenCard:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load(CARD_SCENE) as PackedScene
	check_true(packed != null, "CitizenCard.tscn loads")
	if packed == null:
		return null
	var card := packed.instantiate() as CitizenCard
	check_true(card != null, "the scene root has the CitizenCard script")
	if card == null:
		return null
	root.add_child(card)
	return card


func _register_sentiment(service: Object) -> void:
	ServiceLocator.unregister(&"sentiment")
	ServiceLocator.register(&"sentiment", service)


func _citizen_rows() -> Array:
	return [
		{"label": "Age", "value": "Adult", "tone": 0},
		{"label": "Household", "value": "hh_12", "tone": 0},
		{"label": "Home", "value": "Parcel #0", "tone": 0},
		{"label": "Workplace", "value": "Parcel #1", "tone": 0},
		{"label": "Activity", "value": "Commuting", "tone": 0},
		{"label": "Mood", "value": "24 / 100", "tone": 3},
	]


func _record_action(action_id: StringName, target: Object) -> void:
	_seen_actions.append(action_id)
	_seen_targets.append(target)
