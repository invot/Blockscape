extends "res://tests/TestCase.gd"
## FU2 (P6.1 follow-up) — command replay determinism.
##
## P6.1's replay test mutated the systems through their public APIs, so undo/redo was
## never exercised (P6.1.check §5.5). This file drives one scripted session through
## CommandStack with the real command classes — zone create, building place, road
## place, prop place, road demolish, building demolish, zone erase — and hashes every
## save section after each commit.
##
## It proves three things:
##   1. undo k returns the exact hash the session had before commit k, for every k;
##   2. redo k returns the exact hash it had after commit k;
##   3. two runs of the same script produce the same hash at every step.
##
## The buildings `revision` cache counter is masked (see _masked()). It is a known
## lane-B bug, not a command defect: save_state() writes it, load_state() never
## restores it, and every insert/remove bumps it, so no undo can put it back. The
## test still proves that it is the ONLY field that moves.

const SECTION_IDS := [
	&"terrain", &"roads", &"parcels", &"buildings", &"props", &"state", &"economy", &"clock",
]
const SCRIPT_LENGTH := 7
const OPENING_BALANCE := 10_000_000

var _session: Dictionary = {}
var _steps: Array = [] ## One sections Dictionary per state; index 0 is before commit 1.
var _labels: Array[String] = [] ## One label per commit; index 0 is unused ("start").
var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	_teardown_session()
	Ids.restore(_ids_baseline)
	CommandStack.clear()
	EconomyManager.reset()
	GameClock.reset(1)
	result["assertions"] = _assertions
	result["failures"] = _failures
	return result


## 7 commits, then 7 undos back to the empty district, then 7 redos forward again.
func test_undo_returns_the_exact_earlier_hash_and_redo_the_later_one() -> void:
	_start_session()
	_commit_script()
	check_eq(_steps.size(), SCRIPT_LENGTH + 1, "the script records eight states (start + seven commits)")
	check_eq(CommandStack.get_undo_count(), SCRIPT_LENGTH, "seven entries on the undo stack")
	check_eq(int(_steps[0][&"economy"]["balance_cents"]), OPENING_BALANCE, "the district opens at the seeded balance")
	var final_balance := EconomyManager.get_balance_cents()
	check_ne(final_balance, OPENING_BALANCE, "the scripted commands moved the treasury")
	check_true(hash_of(_steps[0]) != hash_of(_steps[SCRIPT_LENGTH]), "the last state differs from the first")

	for index in range(SCRIPT_LENGTH, 0, -1):
		var label := _labels[index]
		check_true(CommandStack.undo(), "undo '%s'" % label)
		_assert_sections_match(_steps[index - 1], "undo of '%s' (back to state %d)" % [label, index - 1])
	check_false(CommandStack.can_undo(), "the undo stack is empty after seven undos")
	check_eq(EconomyManager.get_balance_cents(), OPENING_BALANCE, "undo returns every cent the script spent")

	for index in range(1, SCRIPT_LENGTH + 1):
		var label := _labels[index]
		check_true(CommandStack.redo(), "redo '%s'" % label)
		_assert_sections_match(_steps[index], "redo of '%s' (forward to state %d)" % [label, index])
	check_false(CommandStack.can_redo(), "the redo stack is empty after seven redos")
	check_eq(EconomyManager.get_balance_cents(), final_balance, "redo returns to the final cent")
	_teardown_session()


## Two runs from the same starting state must agree at every step, not only at the end.
func test_two_runs_of_the_same_command_script_hash_identically() -> void:
	var first := _run_script()
	var second := _run_script()
	var first_steps: Array = first["steps"]
	var second_steps: Array = second["steps"]
	check_eq(first_steps.size(), SCRIPT_LENGTH + 1, "the first run records eight states")
	check_eq(second_steps.size(), first_steps.size(), "the second run records the same count")
	check_eq(int(first["balance"]), int(second["balance"]), "both runs end at the same cent")
	for index in mini(first_steps.size(), second_steps.size()):
		var a: Dictionary = first_steps[index]
		var b: Dictionary = second_steps[index]
		check_eq(hash_of(a), hash_of(b), "step %d hashes the same on both runs" % index)
		for section_id in SECTION_IDS:
			check_eq(
				hash_of(_masked(section_id, a[section_id])),
				hash_of(_masked(section_id, b[section_id])),
				"step %d: section '%s' hashes the same on both runs" % [index, section_id]
			)


# --- the scripted session ----------------------------------------------------


func _run_script() -> Dictionary:
	_start_session()
	_commit_script()
	var steps := _steps
	var labels := _labels
	var balance := EconomyManager.get_balance_cents()
	_teardown_session()
	return {"steps": steps, "labels": labels, "balance": balance}


func _start_session() -> void:
	_teardown_session()
	Ids.reset()
	CommandStack.clear()
	GameClock.reset(1)
	GameState.set_mode(GameState.Mode.BUILD)
	GameState.set_district_name("Command replay")
	GameState.set_population(0)
	EconomyManager.reset()
	EconomyManager.set_balance_cents(OPENING_BALANCE)
	GridManager.reset()
	_steps = []
	_labels = []

	var terrain := TerrainCanvas.new()
	var config := TerrainConfig.new()
	config.resolution = 33
	config.mesh_grid = 16
	config.chunk_count = 4
	terrain.configure(config, false)
	terrain.generate_landscape(99, false)

	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	var network := RoadNetwork.new()
	get_tree_root().add_child(network)
	RoadService.set_network(network)
	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)
	var props := PropField.new()
	get_tree_root().add_child(props)
	props.setup(null)

	_session = {
		"terrain": terrain,
		"parcels": parcels,
		"network": network,
		"registry": registry,
		"props": props,
	}


func _commit_script() -> void:
	_steps.append(_sections())
	_labels.append("start")
	var parcels := _session["parcels"] as ParcelManager
	var network := _session["network"] as RoadNetwork
	var registry := _session["registry"] as BuildingRegistry
	var props := _session["props"] as PropField

	var lot := ZoneParcel.new()
	lot.id = &"cmd_p1"
	lot.zone = ZoneParcel.Zone.RESIDENTIAL
	lot.assign_polygon(_square(Vector2(-40.0, -40.0), 30.0), 0.0)
	_commit(ZoneCommand.create(parcels, lot), "zone create")

	_commit(
		PlaceBuildingCommand.new(registry, _building(&"cmd_b1", Vector3(10.0, 0.0, 10.0)), {
			"cost": {"total_cents": 250_000},
		}),
		"building place"
	)

	_commit(
		# Clear of the lot above: a road is refused across one.
		RoadCommand.new(network, _road_plan(Vector3(-60.0, 0.0, -52.0), Vector3(-10.0, 0.0, -52.0))),
		"road place"
	)

	_commit(
		PlacePropCommand.new(props, {
			"id": &"cmd_prop1",
			"entry_id": &"bench",
			"position": Vector3(-5.0, 0.0, -5.0),
			"rotation_deg": 0.0,
			"parcel_id": &"cmd_p1",
		}),
		"prop place"
	)

	var segments := network.get_segments()
	check_eq(segments.size(), 1, "the road command built one segment before it is demolished")
	var segment_id: StringName = segments[0].id if segments.size() == 1 else &""
	_commit(RemoveRoadCommand.new(network, segment_id), "road demolish")

	_commit(DemolishBuildingCommand.new(registry, registry.get_instance(&"cmd_b1")), "building demolish")

	var doomed: Array[ZoneParcel] = []
	var stored := parcels.get_parcel(&"cmd_p1")
	if stored != null:
		doomed.append(stored)
	_commit(ZoneCommand.erase(parcels, doomed), "zone erase")


func _commit(command: EditorCommand, label: String) -> void:
	check_true(CommandStack.commit(command), "command '%s' commits" % label)
	_steps.append(_sections())
	_labels.append(label)


# --- sections, hashes, comparison --------------------------------------------


func _sections() -> Dictionary:
	var terrain := _session["terrain"] as TerrainCanvas
	var network := _session["network"] as RoadNetwork
	var parcels := _session["parcels"] as ParcelManager
	var registry := _session["registry"] as BuildingRegistry
	var props := _session["props"] as PropField
	return {
		&"terrain": terrain.save_state(),
		&"roads": network.save_state(),
		&"parcels": parcels.save_state(),
		&"buildings": registry.save_state(),
		&"props": props.save_state(),
		&"state": GameState.save_state(),
		&"economy": EconomyManager.save_state(),
		&"clock": GameClock.save_state(),
	}


## Why this one field is masked: BuildingRegistry.revision is a monotonic cache
## counter, bumped by every insert and remove by design. load_state() now restores it
## (lane B fixed that), but no undo can un-bump it: place then undo leaves it two
## higher. Mask it here and `_assert_sections_match()` proves below that it is the ONLY
## field that moved.
func _masked(section_id: StringName, section: Dictionary) -> Dictionary:
	var copy := (section as Dictionary).duplicate(true)
	if section_id == &"buildings":
		copy.erase("revision")
	return copy


func _assert_sections_match(want: Dictionary, label: String) -> void:
	var got := _sections()
	for section_id in SECTION_IDS:
		var left := _masked(section_id, got[section_id])
		var right := _masked(section_id, want[section_id])
		check_eq(hash_of(left), hash_of(right), "section '%s' hashes back after %s" % [section_id, label])
		check_eq(count_differences(left, right, String(section_id)), 0, "section '%s' has no differing field after %s" % [section_id, label])
		if section_id == &"buildings":
			var differences := count_differences(got[section_id], want[section_id], "buildings")
			check_lt(float(differences), 2.0, "buildings: at most the revision counter moved after %s" % label)
			if differences == 1:
				var path := first_difference(got[section_id], want[section_id], "buildings")
				check_true(path.ends_with("revision"), "buildings: the one moved field is '%s', not a real value (%s)" % [path, label])


# --- fixtures and teardown ---------------------------------------------------


func _square(origin: Vector2, size: float) -> PackedVector2Array:
	return PackedVector2Array([
		origin,
		origin + Vector2(size, 0.0),
		origin + Vector2(size, size),
		origin + Vector2(0.0, size),
	])


func _building(id: StringName, at: Vector3) -> BuildingInstance:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("bp_%s" % String(id))
	blueprint.name = "Command Replay Shell"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 12.0, 9.0), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, at)
	return instance


## The plan RoadTool hands to RoadCommand, minus the pointer: two nodes, no crossing.
func _road_plan(start: Vector3, end: Vector3) -> Dictionary:
	var profile := RoadProfile.new()
	profile.sanitise()
	profile.recompute_cost()
	var length := start.distance_to(end)
	return {
		"ok": true,
		"profile": profile,
		"draft": PackedVector3Array([start, end]),
		"break_distances": PackedFloat32Array([0.0, length]),
		"crossings": [],
		"start_position": start,
		"end_position": end,
		"length_m": length,
		"charge_cents": profile.cost_per_meter_cents * int(ceil(length)),
		"is_curve": false,
	}


func _teardown_session() -> void:
	if _session.is_empty():
		return
	var network := _session.get("network") as RoadNetwork
	if network != null and RoadService.get_network() == network:
		RoadService.set_network(null)
	var registry := _session.get("registry") as BuildingRegistry
	if registry != null:
		registry.shutdown()
	var props := _session.get("props") as PropField
	if props != null:
		SaveService.unregister_provider(&"props", props)
		props.clear()
	var terrain := _session.get("terrain") as TerrainCanvas
	_dispose(_session.get("parcels") as Node)
	_dispose(network)
	_dispose(registry)
	_dispose(props)
	if terrain != null and is_instance_valid(terrain):
		terrain.free()
	_session = {}
	CommandStack.clear()


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()
