extends "res://tests/TestCase.gd"
## P6.1 — systems sweep: the public functions in core and the systems that no wave
## called directly. Clock/state/grid state machines, seeded traits, the metric field,
## terrain presets and the brush, the utility network's component maths, the prop
## registry, and the save contract's "no Object in a section" rule over a real city.
##
## Geometry and money have their own files; this one covers what is left of the
## risky surface (determinism, service maths, persistence primitives).

var _ids_baseline: Dictionary = {}
var _ids_captured := false


func run_all() -> Dictionary:
	if not _ids_captured:
		_ids_baseline = Ids.snapshot()
		_ids_captured = true
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	GameClock.reset(1)
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.set_district_name("Blockscape")
	GridManager.reset()
	EconomyManager.reset()
	RoadService.set_network(null)
	return result


# --- core state machines ----------------------------------------------------


func test_game_clock_ticks_minutes_and_calendar() -> void:
	GameClock.reset(1)
	check_eq(GameClock.get_tick(), 0, "reset clears the real-time tick")
	GameClock.advance(1.0)
	check_eq(GameClock.get_tick(), 20, "one real second is twenty ticks")
	check_eq(GameClock.get_total_hours(), 0, "twenty ticks are six game minutes")
	check_eq(GameClock.get_minute(), 6, "6 minutes per 20 ticks at 1x")
	check_eq(GameClock.get_hour(), 0, "still the first hour")
	GameClock.advance(9.0)
	check_eq(GameClock.get_total_hours(), 1, "ten real seconds is one game hour")
	check_eq(GameClock.get_hour(), 1, "the hour is 01:00")
	GameClock.set_speed(2)
	check_eq(GameClock.get_speed_index(), 2, "speed 2 is set")
	GameClock.advance(10.0)
	check_eq(GameClock.get_total_hours(), 3, "speed 2 advances two game hours per 200 ticks")
	check_false(GameClock.is_paused(), "speed 2 is not paused")

	GameClock.load_state({"sim_ticks": 500, "game_ticks": 720 * 200, "speed_index": 1, "last_nonzero_speed": 1})
	check_eq(GameClock.get_total_hours(), 720, "720 game hours restored")
	check_eq(GameClock.get_day(), 1, "which is day 1")
	check_eq(GameClock.get_month(), 2, "of February")
	check_eq(GameClock.get_year(), 1, "in year 1")
	check_eq(GameClock.get_tick(), 500, "the real-time tick is restored separately")
	GameClock.load_state({"game_ticks": 2 * 360 * 24 * 200, "speed_index": 1})
	check_eq(GameClock.get_year(), 3, "two years of days is year 3")
	check_eq(GameClock.get_hour(), 0, "at hour 0")


func test_game_clock_pause_and_cycle() -> void:
	GameClock.reset(1)
	GameClock.cycle_speed()
	check_eq(GameClock.get_speed_index(), 2, "1 cycles to 2")
	GameClock.cycle_speed()
	check_eq(GameClock.get_speed_index(), 3, "2 cycles to 3")
	GameClock.cycle_speed()
	check_eq(GameClock.get_speed_index(), 1, "3 cycles back to 1")
	GameClock.toggle_pause()
	check_true(GameClock.is_paused(), "toggle pauses")
	check_eq(GameClock.get_speed_index(), 0, "paused is speed 0")
	GameClock.cycle_speed()
	check_eq(GameClock.get_speed_index(), 1, "cycling out of pause resumes at 1")
	GameClock.set_speed(3)
	GameClock.toggle_pause()
	GameClock.toggle_pause()
	check_eq(GameClock.get_speed_index(), 3, "unpause restores the last speed")
	GameClock.set_speed(9)
	check_eq(GameClock.get_speed_index(), 3, "an illegal speed clamps to 3")
	GameClock.set_speed(-2)
	check_eq(GameClock.get_speed_index(), 0, "a negative speed clamps to paused")
	GameClock.reset(1)


func test_game_state_cycles_modes_and_clamps_population() -> void:
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_eq(GameState.get_mode_name(), &"community", "community is the first mode")
	# Tab follows the bar: Community, Landscape, Build, Data, Settings.
	GameState.cycle_mode()
	check_eq(GameState.mode, GameState.Mode.LANDSCAPE, "community cycles to landscape")
	GameState.cycle_mode()
	check_eq(GameState.mode, GameState.Mode.BUILD, "landscape cycles to build")
	GameState.cycle_mode()
	check_eq(GameState.mode, GameState.Mode.DATA, "build cycles to data")
	GameState.cycle_mode()
	check_eq(GameState.mode, GameState.Mode.SETTINGS, "data cycles to settings")
	GameState.cycle_mode()
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "settings cycles back to community")
	check_eq(GameState.get_mode_name(GameState.Mode.SETTINGS), &"settings", "the name for an explicit mode")
	check_eq(GameState.get_mode_name(99), &"community", "an unknown mode names community")
	GameState.set_mode(99)
	check_eq(GameState.mode, GameState.Mode.LANDSCAPE, "an out-of-range mode clamps to the top mode")
	GameState.set_population(-50)
	check_eq(GameState.population, 0, "population never goes negative")
	GameState.set_population(812)
	check_eq(GameState.population, 812, "population takes a positive value")
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_grid_manager_snaps_and_guards_its_increments() -> void:
	GridManager.reset()
	check_eq(GridManager.get_bounds(), Rect2(-200.0, -200.0, 400.0, 400.0), "the district is 400 m square")
	check_true(GridManager.is_in_bounds(Vector2(200.0, -200.0)), "the far corner is inside (inclusive)")
	check_false(GridManager.is_in_bounds(Vector2(200.1, 0.0)), "a point past the edge is outside")
	check_eq(GridManager.clamp_to_bounds(Vector2(500.0, -500.0)), Vector2(200.0, -200.0), "clamping pulls a point to the corner")
	check_eq(GridManager.snap_xz(Vector2(1.2, 2.7)), Vector2(1.0, 3.0), "snap_xz rounds to the 1 m grid")
	check_eq(GridManager.snap_position(Vector2(1.2, 2.7)), GridManager.snap_xz(Vector2(1.2, 2.7)), "snap_position is the same function")
	GridManager.set_snap_increment(0.25)
	check_eq(GridManager.snap_xz(Vector2(1.2, 2.7)), Vector2(1.25, 2.75), "a 0.25 m increment is honoured")
	GridManager.set_snap_increment(0.3)
	check_almost(GridManager.snap_increment, 0.25, 0.0001, "an illegal increment is ignored")
	check_almost(GridManager.grid_snap_increment, 0.25, 0.0001, "the skills alias reads the same value")
	GridManager.reset()
	check_almost(GridManager.snap_angle(PI * 0.24), PI * 0.25, 0.0001, "45 degrees snaps the angle")
	GridManager.set_angle_snap(90.0)
	check_almost(GridManager.snap_angle(PI * 0.24), 0.0, 0.0001, "90 degrees rounds down to zero at 43 degrees")
	GridManager.set_angle_snap(0.0)
	check_almost(GridManager.snap_angle(0.5), 0.5, 0.0001, "free snapping leaves the angle alone")
	var signals: Array = []
	var record := func(enabled: bool, increment: float, angle: float) -> void:
		signals.append([enabled, increment, angle])
	GridManager.grid_changed.connect(record)
	GridManager.toggle_grid()
	check_false(GridManager.grid_enabled, "toggle turns the grid off")
	check_eq(GridManager.snap_xz(Vector2(1.2, 2.7)), Vector2(1.2, 2.7), "with the grid off, points are not snapped")
	check_eq(signals.size(), 1, "one grid_changed")
	GridManager.toggle_grid()
	check_eq(signals.size(), 2, "and one more when it comes back")
	GridManager.grid_changed.disconnect(record)
	GridManager.reset()


# --- data: seeded traits and households -------------------------------------


func test_agent_traits_are_a_function_of_the_seed() -> void:
	var first := AgentProfile.traits_for_seed(12345)
	var second := AgentProfile.traits_for_seed(12345)
	check_eq(first, second, "the same seed draws the same four traits")
	check_eq(first.size(), 4, "four traits")
	var other := AgentProfile.traits_for_seed(12346)
	check_ne(first, other, "a different seed draws different traits")
	check_true(float(first["noise_tolerance"]) >= 0.0 and float(first["noise_tolerance"]) <= 1.0, "traits are in 0..1")
	var profile := AgentProfile.make(777, 99, 99, 3, 4)
	check_eq(profile.get_age_group(), ScheduleTable.AgeGroup.ELDER, "an age group above the range clamps to elder")
	check_eq(profile.get_income_tier(), 4, "an income tier above the range clamps to 4")
	check_true(profile.has_workplace(), "a work parcel means the agent has a workplace")
	check_eq(profile.seed, 777, "the seed is kept on the profile")
	check_almost(profile.noise_tolerance, float(AgentProfile.traits_for_seed(777)["noise_tolerance"]), 0.000001, "make() rolled the seed's traits")
	var jobless := AgentProfile.make(1, ScheduleTable.AgeGroup.CHILD, 0, 2, -1)
	check_eq(jobless.get_age_group(), ScheduleTable.AgeGroup.CHILD, "the child age group is kept")
	check_false(jobless.has_workplace(), "no work parcel means no workplace")


func test_household_members_and_row_round_trip() -> void:
	var household := Household.make(&"house_1", 7, 2)
	check_eq(household.income_tier, 2, "the income tier is kept")
	check_eq(household.monthly_income_cents, Household.monthly_income(2), "the monthly income follows the tier")
	check_eq(household.vehicle_count, 1, "tier 2 households own a vehicle")
	check_eq(Household.make(&"house_2", 1, 0).vehicle_count, 0, "tier 0 households do not")
	check_eq(Household.monthly_income(-5), Household.MONTHLY_INCOME_CENTS[0], "a negative tier clamps to 0")
	check_eq(Household.monthly_income(99), Household.MONTHLY_INCOME_CENTS[4], "a large tier clamps to 4")
	check_true(household.add_member(4), "a new member is added")
	check_false(household.add_member(4), "the same member is not added twice")
	check_false(household.add_member(-1), "a negative index is refused")
	check_eq(household.get_member_count(), 1, "one member")
	household.add_member(9)
	check_eq(household.get_member_count(), 2, "two members")
	check_true(household.remove_member(4), "an existing member is removed")
	check_false(household.remove_member(4), "and cannot be removed again")
	household.bad_days = 3
	var row := household.to_row()
	check_eq(int(row["home_parcel"]), 7, "the home parcel is saved")
	check_eq(int(row["bad_days"]), 3, "the bad-day counter is saved")
	var restored := Household.from_row(row)
	check_eq(restored.id, household.id, "the id round-trips")
	check_eq(restored.home_parcel_index, 7, "the home parcel round-trips")
	check_eq(restored.members, household.members, "the member indices round-trip")
	check_eq(restored.monthly_income_cents, household.monthly_income_cents, "the income round-trips")
	check_eq(restored.to_row(), row, "the whole row round-trips")
	var broken := Household.from_row({"income_tier": 99, "vehicle_count": -4, "bad_days": -2})
	check_eq(broken.income_tier, 4, "an out-of-range tier clamps")
	check_eq(broken.vehicle_count, 0, "a negative vehicle count clamps")
	check_eq(broken.bad_days, 0, "a negative bad-day count clamps")


# --- metric field -----------------------------------------------------------


func test_metric_field_samples_bilinearly_and_writes_regions() -> void:
	var field := MetricField.new()
	field.setup(&"noise", 8, 8, 4.0, Vector2(-16.0, -16.0), 0.0)
	check_true(field.is_ready(), "an 8 x 8 field is ready")
	check_false(MetricField.new().is_ready(), "an unset field is not ready")
	var values := PackedFloat32Array()
	values.resize(64)
	for z in 8:
		for x in 8:
			values[z * 8 + x] = float(x) + 10.0 * float(z)
	field.write_region(Rect2i(0, 0, 8, 8), values)
	var exact := 0
	for z in 8:
		for x in 8:
			var world := Vector2(-16.0 + (float(x) + 0.5) * 4.0, -16.0 + (float(z) + 0.5) * 4.0)
			if is_equal_approx(field.sample(world), values[z * 8 + x]):
				exact += 1
	check_eq(exact, 64, "every cell centre samples its own value")
	check_almost(field.sample(Vector2(-12.0, -12.0)), 5.5, 0.0001, "a halfway point is the four-cell average")
	check_almost(field.sample(Vector2(-1000.0, -1000.0)), values[0], 0.0001, "outside the field clamps to the edge cell")
	check_almost(field.sample(Vector2(1000.0, 1000.0)), values[63], 0.0001, "and so does the far corner")

	field.write_region(Rect2i(2, 2, 2, 2), PackedFloat32Array([100.0, 101.0, 102.0, 103.0]))
	check_almost(field.sample(Vector2(-16.0 + 2.5 * 4.0, -16.0 + 2.5 * 4.0)), 100.0, 0.0001, "the written region lands at its cell")
	check_almost(field.sample(Vector2(-16.0 + 3.5 * 4.0, -16.0 + 2.5 * 4.0)), 101.0, 0.0001, "and its right neighbour")
	check_almost(field.sample(Vector2(-16.0 + 2.5 * 4.0, -16.0 + 3.5 * 4.0)), 102.0, 0.0001, "and its lower neighbour")
	check_almost(field.sample(Vector2(-16.0 + 3.5 * 4.0, -16.0 + 3.5 * 4.0)), 103.0, 0.0001, "and the diagonal cell")
	check_almost(field.sample(Vector2(-16.0 + 1.5 * 4.0, -16.0 + 2.5 * 4.0)), 21.0, 0.0001, "a cell outside the write is untouched")
	var before := field.values.duplicate()
	field.write_region(Rect2i(0, 0, 2, 2), PackedFloat32Array([1.0]))
	check_eq(field.values, before, "a short region is refused, not partially written")
	check_eq(field.values.size(), 64, "the field keeps its shape")


## FU1 item 2: a stale dirty rect can outlive the field it was built for. write_region()
## must refuse it instead of indexing past values[] and aborting the caller.
func test_metric_field_refuses_rects_outside_the_field() -> void:
	var field := MetricField.new()
	field.setup(&"stale", 8, 8, 4.0, Vector2(-16.0, -16.0), 5.0)
	var before := field.values.duplicate()

	# Out of range: the write starts past the right or bottom edge.
	field.write_region(Rect2i(8, 0, 2, 2), PackedFloat32Array([1.0, 2.0, 3.0, 4.0]))
	check_eq(field.values, before, "a rect that starts past the right edge is refused")
	field.write_region(Rect2i(0, 8, 2, 2), PackedFloat32Array([1.0, 2.0, 3.0, 4.0]))
	check_eq(field.values, before, "a rect that starts past the bottom edge is refused")
	field.write_region(Rect2i(-1, 0, 2, 2), PackedFloat32Array([1.0, 2.0, 3.0, 4.0]))
	check_eq(field.values, before, "a negative position is refused")

	# Partly outside: refuse the whole rect, never write a partial row.
	field.write_region(Rect2i(7, 7, 2, 2), PackedFloat32Array([1.0, 2.0, 3.0, 4.0]))
	check_eq(field.values, before, "a rect that hangs over the corner is refused whole")
	field.write_region(Rect2i(6, 0, 3, 2), PackedFloat32Array([1.0, 2.0, 3.0, 4.0, 5.0, 6.0]))
	check_eq(field.values, before, "a rect that hangs over the right edge is refused whole")
	field.write_region(Rect2i(0, 6, 2, 3), PackedFloat32Array([1.0, 2.0, 3.0, 4.0, 5.0, 6.0]))
	check_eq(field.values, before, "a rect that hangs over the bottom edge is refused whole")

	# A valid rect still writes, including one flush with the far edge.
	field.write_region(Rect2i(6, 6, 2, 2), PackedFloat32Array([100.0, 101.0, 102.0, 103.0]))
	check_true(field.values != before, "the valid rect writes")
	check_almost(field.sample(Vector2(10.0, 10.0)), 100.0, 0.0001, "its first cell lands")
	check_almost(field.sample(Vector2(14.0, 14.0)), 103.0, 0.0001, "and its last cell")
	check_almost(field.sample(Vector2(6.0, 6.0)), 5.0, 0.0001, "a cell outside the valid rect keeps its value")

	# Degenerate rects stay a no-op, empty regions included.
	var after := field.values.duplicate()
	field.write_region(Rect2i(3, 3, 0, 2), PackedFloat32Array())
	field.write_region(Rect2i(3, 3, 2, 0), PackedFloat32Array())
	check_eq(field.values, after, "an empty rect writes nothing")
	check_eq(field.values.size(), 64, "the field keeps its shape through every refusal")


func test_metric_field_sixteen_by_sixteen_cell_centres() -> void:
	var field := MetricField.new()
	field.setup(&"noise16", 16, 16, 2.0, Vector2(-16.0, -16.0), 0.0)
	var values := PackedFloat32Array()
	values.resize(256)
	for z in 16:
		for x in 16:
			values[z * 16 + x] = float(x) * 0.5 + float(z) * 3.0
	field.write_region(Rect2i(0, 0, 16, 16), values)
	for z in 16:
		for x in 16:
			var world := Vector2(-16.0 + (float(x) + 0.5) * 2.0, -16.0 + (float(z) + 0.5) * 2.0)
			check_almost(
				field.sample(world), values[z * 16 + x], 0.0001,
				"cell %d,%d samples its own value" % [x, z]
			)
	check_almost(
		field.sample(Vector2(-14.0, -14.0)),
		(values[0] + values[1] + values[16] + values[17]) * 0.25, 0.0001,
		"the point between four centres is their average"
	)
	check_eq(field.values.size(), 256, "the field holds 256 cells")


func test_data_edges_that_no_lane_covered() -> void:
	var parcel := ZoneParcel.new()
	parcel.id = &"edge_p"
	parcel.zone = ZoneParcel.Zone.INDUSTRIAL
	parcel.density = 2
	parcel.subdivision_id = &"sub"
	check_true(parcel.assign_polygon(PackedVector2Array([
		Vector2.ZERO, Vector2(10.0, 0.0), Vector2(10.0, 10.0), Vector2(0.0, 10.0),
	]), 0.0), "the edge parcel takes a square")
	var copy := parcel.duplicate_parcel()
	check_eq(copy.id, parcel.id, "the copy keeps the id")
	check_eq(copy.zone, parcel.zone, "the copy keeps the zone")
	check_eq(copy.density, parcel.density, "the copy keeps the density")
	check_eq(copy.subdivision_id, parcel.subdivision_id, "the copy keeps the subdivision")
	check_almost(copy.area_m2, parcel.area_m2, 0.0001, "the copy keeps the area")
	check_eq(copy.polygon, parcel.polygon, "the copy keeps the outline")
	copy.polygon[0] = Vector2(99.0, 99.0)
	check_ne(parcel.polygon[0], Vector2(99.0, 99.0), "the copy owns its own polygon")

	var wall := WallSegment.new()
	wall.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	check_eq(wall.kind, WallSegment.Kind.STRAIGHT, "an axis-aligned wall is straight")
	wall.set_endpoints(Vector2.ZERO, Vector2(4.0, 3.0))
	check_eq(wall.kind, WallSegment.Kind.DIAGONAL, "a slanted wall is diagonal")
	wall.arc_bulge = 0.2
	wall.refresh_kind()
	check_eq(wall.kind, WallSegment.Kind.ARC, "a bulged wall is an arc")
	wall.arc_bulge = 0.0
	wall.refresh_kind()
	check_eq(wall.kind, WallSegment.Kind.DIAGONAL, "clearing the bulge makes it diagonal again")

	var floor := FloorData.new()
	floor.rect_walls(Rect2(0.0, 0.0, 6.0, 4.0), &"brick", 0.2)
	floor.set_ceiling_height(999.0)
	check_almost(floor.ceiling_height, FloorData.MAX_CEILING, 0.0001, "a huge ceiling clamps to the maximum")
	check_almost(floor.walls[0].height, FloorData.MAX_CEILING, 0.0001, "and the walls follow it")
	floor.set_ceiling_height(-5.0)
	check_almost(floor.ceiling_height, FloorData.MIN_CEILING, 0.0001, "a negative ceiling clamps to the minimum")

	var config := TerrainConfig.new()
	check_almost(config.get_chunk_size() * float(config.chunk_count), TerrainConfig.DISTRICT_SIZE, 0.001, "the chunks tile the district exactly")

	var scenario := ScenarioDef.new()
	check_eq(scenario.invalid_reason(), "empty id", "an id-less scenario names its first fault")
	scenario.id = &"edge_scenario"
	check_eq(scenario.invalid_reason(), "empty name", "then its empty name")
	scenario.name = "Edge"
	check_eq(scenario.invalid_reason(), "empty brief", "then its empty brief")

	var ids := SaveService.get_provider_ids()
	check_true(ids.has(&"clock"), "the clock provider is registered")
	check_true(ids.has(&"economy"), "the economy provider is registered")
	check_eq(ids.size(), _unique_count(ids), "the provider list has no duplicates")
	check_eq(SaveService.apply_save(null), ERR_INVALID_PARAMETER, "a null save is refused")


func _unique_count(ids: Array[StringName]) -> int:
	var seen: Dictionary = {}
	for id in ids:
		seen[id] = true
	return seen.size()


# --- terrain presets and the brush -----------------------------------------


func test_terrain_config_validates_its_invariants() -> void:
	var config := TerrainConfig.new()
	check_eq(config.resolution, 513, "the shipping heightmap is 513 pixels")
	check_almost(config.get_pixel_spacing(), 400.0 / 512.0, 0.0001, "513 pixels span 400 m in 512 cells")
	check_almost(config.get_quad_spacing(), 400.0 / 256.0, 0.0001, "256 quads")
	config.resolution = 2
	config.chunk_count = 0
	config.mesh_grid = 1
	config.max_height = -100.0
	config.water_level = 500.0
	var fixed := config.validated()
	check_eq(fixed.resolution, 8, "a tiny map clamps to 8 pixels")
	check_eq(fixed.chunk_count, 1, "a zero chunk count clamps to 1")
	check_true(fixed.mesh_grid % fixed.chunk_count == 0, "the mesh grid divides evenly by the chunk count")
	check_true(fixed.max_height > fixed.min_height, "max height is above min height")
	check_almost(fixed.water_level, fixed.max_height, 0.0001, "water clamps into the height range")
	check_eq(config.resolution, 2, "validated() returns a copy, not the original")


func test_terrain_presets_are_deterministic_per_seed() -> void:
	for preset in [&"flat", &"rolling", &"hills"]:
		var first := TerrainPresetGenerator.build(preset, 20261, 65)
		var second := TerrainPresetGenerator.build(preset, 20261, 65)
		check_eq(first.size(), 65 * 65, "%s: a 65 x 65 array" % preset)
		check_eq(first, second, "%s: the same seed builds the same map twice" % preset)
		var sampled := 0
		var in_range := 0
		for z in range(0, 65, 8):
			for x in range(0, 65, 8):
				sampled += 1
				var height := first[z * 65 + x]
				if first == second and height <= TerrainConfig.MAX_HEIGHT and height >= TerrainConfig.MIN_HEIGHT:
					in_range += 1
		check_eq(in_range, sampled, "%s: every sampled cell is inside the height range" % preset)
		var changed := TerrainPresetGenerator.build(preset, 20262, 65)
		if preset == &"flat":
			check_eq(changed, first, "flat ignores the seed")
		else:
			check_ne(changed, first, "%s: a different seed builds a different map" % preset)
	check_true(TerrainPresetGenerator.is_preset(&"hills"), "hills is a preset")
	check_false(TerrainPresetGenerator.is_preset(&"volcano"), "volcano is unknown")
	var unknown := TerrainPresetGenerator.build(&"volcano", 1, 33)
	check_eq(unknown.size(), 33 * 33, "an unknown preset returns a map, never an error")
	var flat_values := 0
	for value in unknown:
		if value == 0.0:
			flat_values += 1
	check_eq(flat_values, 33 * 33, "and that map is flat")
	check_eq(TerrainPresetGenerator.build(&"flat", 7, 1).size(), 4, "a resolution below 2 becomes 2 x 2")


func test_terrain_brush_is_deterministic_and_priced() -> void:
	var config := TerrainConfig.new()
	config.resolution = 65
	config.mesh_grid = 32
	config.chunk_count = 8
	for mode in [
		TerrainBrush.Mode.RAISE, TerrainBrush.Mode.LOWER, TerrainBrush.Mode.FLATTEN,
		TerrainBrush.Mode.SMOOTH, TerrainBrush.Mode.WATER,
	]:
		var first := TerrainCanvas.new()
		first.configure(config, false)
		var second := TerrainCanvas.new()
		second.configure(config, false)
		_paint(first, mode, Vector2(10.0, 10.0), 3)
		_paint(second, mode, Vector2(10.0, 10.0), 3)
		check_eq(first.get_height_bytes(), second.get_height_bytes(), "mode %d paints the same bytes twice" % mode)
		var identical := 0
		for index in 12:
			var x := -20.0 + float(index) * 4.0
			if first.get_height_at(x, 5.0) == second.get_height_at(x, 5.0):
				identical += 1
		check_eq(identical, 12, "mode %d samples identically" % mode)
		first.free()
		second.free()

	var canvas := TerrainCanvas.new()
	canvas.configure(config, false)
	var brush := TerrainBrush.new()
	brush.radius = -5.0
	brush.strength = 4.0
	brush.water_depth = 99.0
	brush.clamp_settings()
	check_almost(brush.radius, TerrainConfig.MIN_BRUSH_RADIUS, 0.0001, "a tiny radius clamps up")
	check_almost(brush.strength, 1.0, 0.0001, "strength clamps to 1")
	check_almost(brush.water_depth, 12.0, 0.0001, "water depth clamps to 12 m")
	brush.radius = 10.0
	brush.strength = 0.5
	brush.mode = TerrainBrush.Mode.RAISE
	brush.begin(canvas, Vector2(0.0, 0.0))
	var rect := brush.get_pixel_rect(canvas)
	check_true(rect.position.x >= 0 and rect.position.y >= 0, "the brush rect starts inside the map")
	check_true(rect.end.x <= canvas.get_resolution() - 1, "and ends inside the map")
	check_true(rect.end.y <= canvas.get_resolution() - 1, "on both axes")
	var result := brush.tick(canvas, 0.05)
	check_true(int(result["pixels_changed"]) > 0, "one raise tick changes pixels")
	check_true(float(result["fill_m3"]) > 0.0, "and fills volume")
	check_almost(float(result["cut_m3"]), 0.0, 0.0001, "raising cuts nothing")
	var world_rect: Rect2 = result["rect"]
	check_true(world_rect.size.x > 0.0 and world_rect.size.y > 0.0, "the result carries the world rect")
	var zero := brush.tick(canvas, 0.0)
	check_eq(int(zero["pixels_changed"]), 0, "a zero-second tick does nothing")
	brush.mode = TerrainBrush.Mode.LOWER
	brush.begin(canvas, Vector2(0.0, 0.0))
	var lowered := brush.tick(canvas, 0.05)
	check_true(float(lowered["cut_m3"]) > 0.0, "lowering cuts volume")
	brush.mode = TerrainBrush.Mode.WATER
	brush.begin(canvas, Vector2(0.0, 0.0))
	brush.tick(canvas, 0.5)
	check_lt(canvas.get_height_at(0.0, 0.0), 0.0, "the water brush digs below the waterline")
	check_true(canvas.get_revision() > 0, "the canvas revision moved")
	canvas.free()


func _paint(canvas: TerrainCanvas, mode: int, at: Vector2, ticks: int) -> void:
	var brush := TerrainBrush.new()
	brush.mode = mode
	brush.radius = 12.0
	brush.strength = 0.7
	brush.begin(canvas, at)
	for index in ticks:
		brush.tick(canvas, 0.05)


# --- utility network --------------------------------------------------------


func _node(id: StringName, kind: int, at: Vector2, capacity: float = 0.0, demand: float = 0.0, parcel_id: StringName = &"") -> UtilityNode:
	var node := UtilityNode.new()
	node.id = id
	node.service = &"power"
	node.kind = kind
	node.position = at
	node.capacity = capacity
	node.demand = demand
	node.parcel_id = parcel_id
	return node


func _edge(id: StringName, a: StringName, b: StringName) -> UtilityEdge:
	var edge := UtilityEdge.new()
	edge.id = id
	edge.service = &"power"
	edge.node_a = a
	edge.node_b = b
	return edge


func test_utility_network_serves_each_component_from_its_own_source() -> void:
	var network := UtilityNetwork.new(&"power")
	var source_one := _node(&"s1", UtilityNode.Kind.SOURCE, Vector2(0.0, 0.0), 100.0)
	var junction := _node(&"j1", UtilityNode.Kind.JUNCTION, Vector2(10.0, 0.0))
	var lot_a := _node(&"a", UtilityNode.Kind.PARCEL, Vector2(20.0, 0.0), 0.0, 40.0, &"pa")
	var lot_b := _node(&"b", UtilityNode.Kind.PARCEL, Vector2(20.0, 10.0), 0.0, 70.0, &"pb")
	var lot_c := _node(&"c", UtilityNode.Kind.PARCEL, Vector2(100.0, 100.0), 0.0, 40.0, &"pc")
	var source_two := _node(&"s2", UtilityNode.Kind.SOURCE, Vector2(90.0, 100.0), 50.0)
	for node in [source_one, junction, lot_a, lot_b, lot_c, source_two]:
		check_true(network.add_node(node), "node '%s' is added" % node.id)
	check_false(network.add_node(source_one), "a duplicate node id is refused")
	var wrong_service := _node(&"x", UtilityNode.Kind.JUNCTION, Vector2.ZERO)
	wrong_service.service = &"water"
	check_false(network.add_node(wrong_service), "a node of another service is refused")
	check_true(network.add_edge(_edge(&"e1", &"s1", &"j1")), "the source feeds the junction")
	check_true(network.add_edge(_edge(&"e2", &"j1", &"a")), "the junction feeds lot A")
	check_true(network.add_edge(_edge(&"e3", &"j1", &"b")), "and lot B")
	check_true(network.add_edge(_edge(&"e4", &"s2", &"c")), "the second source feeds lot C")
	check_false(network.add_edge(_edge(&"e5", &"s1", &"missing")), "an edge to a missing node is refused")
	check_false(network.add_edge(_edge(&"e6", &"s1", &"s1")), "a self edge is refused")
	check_true(network.edge_connected(&"s1", &"j1"), "the edge connects its ends")
	check_false(network.edge_connected(&"a", &"b"), "siblings on the same street are not directly connected")
	var state := network.evaluate()
	check_almost(float(state["capacity"]), 150.0, 0.0001, "both sources add their capacity")
	check_almost(float(state["demand"]), 150.0, 0.0001, "every lot's draw is counted")
	check_almost(float(state["load"]), 80.0, 0.0001, "only the met draw is load")
	check_eq(int(state["status"]), UtilityNetwork.GridStatus.OVERLOADED, "the first component is overloaded")
	check_eq(int(state["unserved"]), 1, "one lot is unserved")
	check_almost(float(state["ratio"]), 1.1, 0.0001, "the worst component's ratio wins")
	check_true(bool((state["served"] as Dictionary).get(&"a", false)), "lot A is served first")
	check_false(bool((state["served"] as Dictionary).get(&"b", false)), "lot B does not fit in the remaining 60")
	check_true(bool((state["served"] as Dictionary).get(&"c", false)), "lot C is served by its own source")
	check_eq(int((state["node_status"] as Dictionary).get(&"a", -1)), UtilityNetwork.GridStatus.OVERLOADED, "lot A's grid is overloaded")
	check_eq(int((state["node_status"] as Dictionary).get(&"c", -1)), UtilityNetwork.GridStatus.OK, "lot C's grid is fine")
	var parcels: Dictionary = state["parcels"]
	check_eq((parcels[&"pa"] as Dictionary)["served"], true, "the parcel map says A is served")
	check_eq((parcels[&"pb"] as Dictionary)["served"], false, "and B is not")
	check_eq((parcels[&"pc"] as Dictionary)["node_id"], &"c", "and names C's node")

	var self_path := network.find_path(&"a", &"a")
	check_eq(self_path.size(), 1, "a node reaches itself")
	check_true(self_path.size() == 1 and self_path[0] == &"a", "and the path is the node")
	var path := network.find_path(&"a", &"b")
	check_eq(path.size(), 3, "A reaches B through the junction")
	check_true(path.size() == 3 and path[0] == &"a" and path[2] == &"b", "in order")
	check_true(network.find_path(&"a", &"c").is_empty(), "the two components are not connected")
	check_true(network.is_reachable(&"s1", &"b"), "a source reaches its lots")
	check_false(network.find_path(&"a", &"missing").size() > 0, "a missing end has no path")

	check_true(network.remove_node(&"s2"), "the second source is removed")
	check_eq(network.get_edge_count(), 3, "its edge goes with it")
	var after := network.evaluate()
	check_false(bool((after["served"] as Dictionary).get(&"c", false)), "lot C loses its supply")
	check_eq(int((after["node_status"] as Dictionary).get(&"c", -1)), UtilityNetwork.GridStatus.EMPTY, "and its component is EMPTY")
	check_eq(int(after["status"]), UtilityNetwork.GridStatus.OVERLOADED, "the other component is still overloaded")
	check_true(network.remove_node(&"j1"), "the junction is removed")
	check_eq(network.get_edge_count(), 0, "removing a node removes every edge that touched it")
	check_eq(network.get_node_count(), 4, "four nodes remain")


func test_utility_nodes_and_edges_round_trip_their_rows() -> void:
	var node := _node(&"n1", UtilityNode.Kind.SOURCE, Vector2(3.5, -2.5), 80.0)
	node.source_kind = &"substation"
	node.active = false
	node.tariff_cents_per_hour = 1500
	check_true(node.is_source(), "a source with capacity is a source")
	check_eq(node.get_display_name(), UtilityConfig.source_label(&"substation"), "the display name comes from the config")
	var row := node.to_row()
	check_eq(int(row["kind"]), UtilityNode.Kind.SOURCE, "the row keeps the kind as an int")
	var restored := UtilityNode.from_row(row)
	check_true(restored != null, "the row loads")
	if restored != null:
		check_eq(restored.id, node.id, "the id round-trips")
		check_eq(restored.position, node.position, "the position round-trips")
		check_eq(restored.capacity, node.capacity, "the capacity round-trips")
		check_eq(restored.active, false, "the active flag round-trips")
		check_eq(restored.tariff_cents_per_hour, 1500, "the tariff round-trips")
	check_eq(UtilityNode.from_row({"id": ""}), null, "a row with no id is refused")
	var broken := UtilityNode.from_row({"id": "bad", "capacity": -50.0, "demand": -10.0, "kind": 99})
	check_true(broken != null, "a broken field does not refuse the row")
	if broken != null:
		check_eq(broken.capacity, 0.0, "a negative capacity clamps to 0")
		check_eq(broken.demand, 0.0, "a negative demand clamps to 0")
		check_eq(broken.kind, UtilityNode.Kind.JUNCTION, "an unknown kind clamps to JUNCTION")
	var copy := node.duplicate_node()
	copy.capacity = 1.0
	check_eq(node.capacity, 80.0, "a duplicated node is independent")
	check_eq(copy.id, node.id, "but keeps the id")

	var edge := _edge(&"e1", &"a", &"b")
	check_eq(edge.other(&"a"), &"b", "the other end of a")
	check_eq(edge.other(&"b"), &"a", "the other end of b")
	check_eq(edge.other(&"z"), &"", "an unrelated node has no other end")
	check_true(edge.touches(&"b"), "the edge touches b")
	check_false(edge.touches(&"z"), "and not z")
	var edge_copy := edge.duplicate_edge()
	edge_copy.node_b = &"c"
	check_eq(edge.node_b, &"b", "a duplicated edge is independent")
	check_eq(UtilityEdge.from_row(edge.to_row()).to_row(), edge.to_row(), "an edge row round-trips")
	check_eq(UtilityEdge.from_row({"id": "x"}), null, "an edge without both ends is refused")


# --- props ------------------------------------------------------------------


func test_prop_field_counts_picks_and_round_trips() -> void:
	var field := PropField.new()
	check_true(field.add_prop({
		"id": &"prop_a", "entry_id": &"bench", "position": Vector3(0.0, 0.0, 0.0),
		"rotation_deg": 0.0, "parcel_id": &"p1",
	}), "a bench is added")
	check_true(field.add_prop({
		"id": &"prop_b", "entry_id": &"bin", "position": Vector3(5.0, 0.0, 0.0),
		"rotation_deg": 90.0, "parcel_id": &"p1",
	}), "a bin is added")
	check_true(field.add_prop({
		"id": &"prop_c", "entry_id": &"tree", "position": Vector3(100.0, 0.0, 100.0),
		"rotation_deg": 0.0, "parcel_id": &"",
	}), "a loose tree is added")
	check_false(field.add_prop({
		"id": &"prop_a", "entry_id": &"bench", "position": Vector3.ZERO,
		"rotation_deg": 0.0, "parcel_id": &"p1",
	}), "a duplicate prop id is refused")
	check_false(field.add_prop({
		"id": &"prop_d", "entry_id": &"castle", "position": Vector3.ZERO,
		"rotation_deg": 0.0, "parcel_id": &"",
	}), "an unknown catalogue entry is refused")
	check_eq(field.get_count(), 3, "three props")
	check_eq(field.count_in_parcel(&"p1"), 2, "two props in lot p1")
	check_eq(field.count_without_parcel(), 1, "one loose prop")
	check_eq(field.count_of_type(&"bench"), 1, "one bench")
	check_eq(field.count_type_in_parcel(&"bench", &"p1"), 1, "one bench in p1")
	check_eq(field.count_type_in_parcel(&"bench", &"p2"), 0, "none in p2")
	check_true(field.overlaps_footprint(Vector2(0.6, 0.0), 0.7), "a footprint at the bench overlaps it")
	check_false(field.overlaps_footprint(Vector2(30.0, 0.0), 1.0), "a footprint far away overlaps nothing")
	check_true(field.query_at(Vector2(0.2, 0.0)) != null, "a click on the bench finds a prop")
	check_true(field.query_at(Vector2(60.0, 60.0)) == null, "a click on bare ground finds nothing")
	var square := PackedVector2Array([
		Vector2(-4.0, -4.0), Vector2(8.0, -4.0), Vector2(8.0, 4.0), Vector2(-4.0, 4.0),
	])
	check_eq(field.handles_in_polygon(square).size(), 2, "the marquee picks the two props inside it")
	check_eq(field.handles_in_polygon(PackedVector2Array([Vector2.ZERO, Vector2.ONE])).size(), 0, "a degenerate marquee picks nothing")
	var record := field.remove_prop(&"prop_b")
	check_eq(StringName(record.get("id", &"")), &"prop_b", "remove returns the record so undo can restore it")
	check_eq(field.get_count(), 2, "two props remain")
	check_false(field.remove_prop(&"prop_b").size() > 0, "removing a missing prop returns nothing")
	check_true(field.restore_prop(record), "the record is restored without a charge")
	check_eq(field.get_count(), 3, "three props again")
	var section := field.save_state()
	check_eq((section["props"] as Array).size(), 3, "three rows in the section")
	var fresh := PropField.new()
	check_eq(fresh.load_state(section), OK, "the section loads")
	check_eq(fresh.get_count(), 3, "three props restored")
	check_eq(fresh.save_state(), section, "and re-saves identically")
	check_eq(fresh.load_state({"props": "nope"}), OK, "a malformed section is tolerated")
	check_eq(fresh.get_count(), 0, "and clears the field")
	field.free()
	fresh.free()


# --- the save contract over a real city -------------------------------------


func test_every_save_leaf_is_a_value_not_an_object() -> void:
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	var network := RoadNetwork.new()
	get_tree_root().add_child(network)
	RoadService.set_network(network)
	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)
	var props := PropField.new()

	for index in 6:
		_scan_add_parcel(parcels, StringName("scan_p%d" % index), Vector2(-40.0 + index * 18.0, -40.0), 16.0)
	var profile := RoadProfile.new()
	profile.sanitise()
	profile.recompute_cost()
	var previous: RoadNode = null
	for index in 7:
		var node := network.add_node(Vector3(-60.0 + index * 20.0, 0.0, 30.0), StringName("scan_n%d" % index))
		if previous != null:
			network.add_segment(previous.id, node.id, profile, PackedVector3Array(), StringName("scan_s%d" % index))
		previous = node
	for index in 6:
		props.add_prop({
			"id": StringName("scan_prop%d" % index), "entry_id": &"bench",
			"position": Vector3(2.0 + index * 3.0, 0.0, 2.0), "rotation_deg": 0.0,
			"parcel_id": &"scan_p1",
		})

	var terrain := TerrainCanvas.new()
	var config := TerrainConfig.new()
	config.resolution = 33
	config.mesh_grid = 16
	config.chunk_count = 4
	terrain.configure(config, false)
	terrain.generate_landscape(99, false)

	var sections := {
		&"terrain": terrain.save_state(),
		&"roads": network.save_state(),
		&"parcels": parcels.save_state(),
		&"buildings": registry.save_state(),
		&"props": props.save_state(),
		&"state": GameState.save_state(),
		&"economy": EconomyManager.save_state(),
		&"clock": GameClock.save_state(),
	}
	var leaves := 0
	var objects := 0
	for section_id in sections.keys():
		var counts := _scan_leaves(sections[section_id], String(section_id))
		leaves += int(counts["leaves"])
		objects += int(counts["objects"])
	check_eq(objects, 0, "no save section holds an Object or Resource reference")
	check_true(leaves > 40, "the city saved %d leaf values" % leaves)
	for index in 4:
		check_true(registry.add(_make_scan_building(StringName("scan_b%d" % index))), "building %d joins the scan" % index)
	var with_building := registry.save_state()
	var counts := _scan_leaves(with_building, "buildings")
	check_eq(int(counts["objects"]), 0, "a building section holds no Object either")
	check_true(int(counts["leaves"]) > 200, "and carries four blueprints as nested dictionaries (%d leaves)" % int(counts["leaves"]))
	check_eq((with_building["instances"] as Array).size(), 4, "four instances in the section")
	check_true(with_building.has("instances"), "the section has its instances list")
	check_eq(registry.query_aabb(Rect2(-10.0, -10.0, 40.0, 40.0)).size(), 4, "an AABB over the shells finds all four")
	check_eq(registry.query_aabb(Rect2(200.0, 200.0, 5.0, 5.0)).size(), 0, "an AABB far away finds none")
	check_eq(registry.query_aabb(Rect2(0.0, 0.0, 1.0, 1.0)).size(), 0, "a box beside the shells misses them")

	props.clear()
	SaveService.unregister_provider(&"props", props)
	props.free()
	terrain.free()
	registry.shutdown()
	if RoadService.get_network() == network:
		RoadService.set_network(null)
	_dispose(parcels)
	_dispose(network)
	_dispose(registry)


func _scan_add_parcel(parcels: ParcelManager, id: StringName, origin: Vector2, size: float) -> void:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.assign_polygon(PackedVector2Array([
		origin, origin + Vector2(size, 0.0), origin + Vector2(size, size), origin + Vector2(0.0, size),
	]), 0.0)
	parcels.add_parcel(parcel)


func _make_scan_building(id: StringName) -> BuildingInstance:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("bp_%s" % String(id))
	blueprint.name = "Scan Shell"
	blueprint.facade_material_id = &"brick"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0), &"brick", 0.2)
	floor.walls[0].openings = [{"kind": "door", "t": 0.5, "width": 1.0, "height": 2.0, "sill": 0.0}]
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(5.0, 0.0, 5.0))
	return instance


## Walk every leaf and count the ones that are Objects (a Resource reference in a
## section is the contract §5b failure). Dictionaries and Arrays are containers;
## every other Variant, including Vector2/Transform3D/Packed arrays, is a value.
func _scan_leaves(value: Variant, path: String) -> Dictionary:
	if value is Dictionary:
		var leaves := 0
		var objects := 0
		for key in (value as Dictionary).keys():
			var nested := _scan_leaves((value as Dictionary)[key], path + "." + str(key))
			leaves += int(nested["leaves"])
			objects += int(nested["objects"])
		return {"leaves": leaves, "objects": objects}
	if value is Array:
		var leaves := 0
		var objects := 0
		var rows: Array = value
		for index in rows.size():
			var nested := _scan_leaves(rows[index], path + "[%d]" % index)
			leaves += int(nested["leaves"])
			objects += int(nested["objects"])
		return {"leaves": leaves, "objects": objects}
	var is_object := typeof(value) == TYPE_OBJECT
	check_false(is_object, "leaf '%s' is a value, not an Object" % path)
	return {"leaves": 1, "objects": 1 if is_object else 0}


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()
