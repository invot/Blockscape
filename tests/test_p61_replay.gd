extends "res://tests/TestCase.gd"
## P6.1 — replay determinism across systems.
##
## One 30-minute scripted session (36,000 real-time ticks at 20 Hz = 180 game hours)
## touches terrain, roads, parcels, buildings, props, the treasury and the clock.
## It runs twice from identical inputs, and every save section is hashed. A
## difference names the system that drifted: a non-deterministic noise seed, an id
## generated from insertion order, a cached value that was not invalidated.
##
## Then every section is loaded into a fresh provider and re-saved; the hash must not
## move. That is the contract skills/08 §4 asks for: save -> load -> save equality.

const TICKS := 36_000
const STEP := 0.05
const SECTION_IDS := [
	&"terrain", &"roads", &"parcels", &"buildings", &"props", &"state", &"economy", &"clock",
]

var _ids_baseline: Dictionary = {}
var _ids_captured := false


func run_all() -> Dictionary:
	if not _ids_captured:
		_ids_baseline = Ids.snapshot()
		_ids_captured = true
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.set_district_name("Blockscape")
	EconomyManager.reset()
	GameClock.reset(1)
	RoadService.set_network(null)
	return result


func test_two_runs_of_the_same_session_hash_identically() -> void:
	var first := _run_session()
	var second := _run_session()
	for section_id in SECTION_IDS:
		var a: Dictionary = first["sections"][section_id]
		var b: Dictionary = second["sections"][section_id]
		check_eq(_hash(a), _hash(b), "section '%s' hashes the same on both runs" % section_id)
		check_eq(_diff_count(a, b, String(section_id)), 0, "section '%s' has no differing field" % section_id)
	check_eq(_hash(first["sections"]), _hash(second["sections"]), "the whole save hashes the same")
	check_eq(int(first["tick"]), TICKS, "the session ran 36,000 ticks")
	check_eq(int(second["tick"]), TICKS, "the replay ran 36,000 ticks too")
	check_eq(int(first["balance"]), int(second["balance"]), "the treasury ends at the same cent")
	check_eq(int(first["revision"]), int(second["revision"]), "the terrain revision matches")
	check_eq((first["sections"] as Dictionary).size(), SECTION_IDS.size(), "every section is present")
	var leaves := 0
	for section_id in SECTION_IDS:
		var count := _leaf_count(first["sections"][section_id])
		check_true(count > 0, "section '%s' has payload" % section_id)
		leaves += count
	check_true(leaves > 50, "the session saved %d leaf values" % leaves)


## FU1 item 1: BuildingRegistry.save_state() writes `revision`, so load_state() must
## restore it. Without the restore, every load-then-save wrote the counter the inserts
## produced (1 + instance count) and a revision-keyed cache kept the pre-load world.
func test_building_registry_restores_its_saved_revision() -> void:
	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)
	_add_building(registry, &"rev_b1", Vector3(0.0, 0.0, 0.0))
	_add_building(registry, &"rev_b2", Vector3(30.0, 0.0, 30.0))
	var section := registry.save_state()
	var saved_revision := int(section.get("revision", -1))
	check_eq(saved_revision, 2, "two adds leave the revision at 2")

	var fresh := BuildingRegistry.new()
	check_eq(fresh.load_state(section), OK, "the section loads into a fresh registry")
	var resaved := fresh.save_state()
	check_eq(int(resaved["revision"]), saved_revision, "load restores the saved revision")
	check_eq(_hash(resaved), _hash(section), "save -> load -> save is byte-identical")
	check_eq(_first_difference(resaved, section, "buildings"), "", "and every field matches")

	_add_building(fresh, &"rev_b3", Vector3(60.0, 0.0, 0.0))
	check_eq(int(fresh.save_state()["revision"]), saved_revision + 1, "the next add bumps from the restored value")
	fresh.free()

	# A newer save with a damaged instances list still carries its revision.
	var empty := BuildingRegistry.new()
	check_eq(empty.load_state({"instances": "nope", "revision": 7}), OK, "a malformed instances list is tolerated")
	check_eq(int(empty.save_state()["revision"]), 7, "an empty city keeps its saved revision")
	empty.free()
	registry.shutdown()
	_dispose(registry)


func test_every_section_survives_a_save_load_save_round_trip() -> void:
	var session := _run_session()
	var sections: Dictionary = session["sections"]
	for section_id in SECTION_IDS:
		# Deep-copy: a loader that mutated its input must not make the round trip compare
		# a mutated tree with itself.
		var original: Dictionary = (sections[section_id] as Dictionary).duplicate(true)
		var restored: Dictionary = _load_section(section_id, sections[section_id])
		check_true(restored.size() > 0, "section '%s' loads" % section_id)
		check_eq(_hash(restored), _hash(original), "section '%s' re-saves to the same bytes" % section_id)
		check_eq(
			_first_difference(restored, original, String(section_id)), "",
			"section '%s' round-trips field by field" % section_id
		)
		check_eq(_leaf_count(restored), _leaf_count(original), "section '%s' keeps its leaf count" % section_id)


# --- the scripted session ---------------------------------------------------


func _run_session() -> Dictionary:
	Ids.reset()
	CommandStack.clear()
	GameClock.reset(1)
	GameState.set_mode(GameState.Mode.BUILD)
	GameState.set_district_name("Replay")
	EconomyManager.reset()
	EconomyManager.set_balance_cents(10_000_000)
	GridManager.reset()

	var config := TerrainConfig.new()
	config.resolution = 129
	config.mesh_grid = 64
	config.chunk_count = 8
	var terrain := TerrainCanvas.new()
	terrain.configure(config, false)

	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	var network := RoadNetwork.new()
	get_tree_root().add_child(network)
	RoadService.set_network(network)
	var registry := BuildingRegistry.new()
	get_tree_root().add_child(registry)
	registry.setup(null)
	var props := PropField.new()
	props.setup(null)

	_add_road(network, &"replay_n1", Vector3(-60.0, 0.0, -20.0), &"replay_n2", Vector3(-20.0, 0.0, -20.0), &"replay_s1")
	_add_road(network, &"replay_n2", Vector3(-20.0, 0.0, -20.0), &"replay_n3", Vector3(-20.0, 0.0, 20.0), &"replay_s2")
	_add_parcel(parcels, &"replay_p1", Vector2(-80.0, -50.0), 30.0, ZoneParcel.Zone.RESIDENTIAL)
	_add_parcel(parcels, &"replay_p2", Vector2(20.0, 20.0), 24.0, ZoneParcel.Zone.COMMERCIAL)
	_add_building(registry, &"replay_b1", Vector3(-70.0, 0.0, -40.0))

	var brush := TerrainBrush.new()
	brush.mode = TerrainBrush.Mode.RAISE
	brush.radius = 14.0
	brush.strength = 0.8

	for tick in TICKS:
		GameClock.advance(STEP)
		if tick == 1_200:
			_paint(terrain, brush, Vector2(-40.0, 0.0), 3)
		elif tick == 2_400:
			brush.mode = TerrainBrush.Mode.LOWER
			_paint(terrain, brush, Vector2(40.0, 20.0), 3)
		elif tick == 3_600:
			_add_road(network, &"replay_n3", Vector3(-20.0, 0.0, 20.0), &"replay_n4", Vector3(40.0, 0.0, 20.0), &"replay_s3")
		elif tick == 4_800:
			_add_parcel(parcels, &"replay_p3", Vector2(40.0, -60.0), 18.0, ZoneParcel.Zone.PARK)
		elif tick == 6_000:
			_add_building(registry, &"replay_b2", Vector3(30.0, 0.0, 30.0))
		elif tick == 7_200:
			props.add_prop({
				"id": &"replay_prop1", "entry_id": &"bench",
				"position": Vector3(-10.0, 0.0, -10.0), "rotation_deg": 45.0, "parcel_id": &"replay_p1",
			})
		elif tick == 8_400:
			brush.mode = TerrainBrush.Mode.SMOOTH
			_paint(terrain, brush, Vector2(-40.0, 0.0), 2)
		elif tick == 9_000:
			var lot := parcels.get_parcel(&"replay_p1")
			if lot != null:
				lot.zone = ZoneParcel.Zone.COMMERCIAL
		elif tick == 10_800:
			props.add_prop({
				"id": &"replay_prop2", "entry_id": &"tree",
				"position": Vector3(50.0, 0.0, 50.0), "rotation_deg": 0.0, "parcel_id": &"replay_p3",
			})
		elif tick % 600 == 0:
			EconomyManager.credit(1_000 + tick, "replay")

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
	var result := {
		"sections": sections,
		"tick": GameClock.get_tick(),
		"balance": EconomyManager.get_balance_cents(),
		"revision": terrain.get_revision(),
	}
	_dispose_session(terrain, parcels, network, registry, props)
	return result


func _paint(terrain: TerrainCanvas, brush: TerrainBrush, at: Vector2, ticks: int) -> void:
	brush.begin(terrain, at)
	for index in ticks:
		brush.tick(terrain, STEP)


func _add_road(
	network: RoadNetwork, start_id: StringName, start: Vector3, end_id: StringName, end: Vector3, segment_id: StringName
) -> void:
	var a := network.find_node_within(Vector2(start.x, start.z))
	if a == null:
		a = network.add_node(start, start_id)
	var b := network.find_node_within(Vector2(end.x, end.z))
	if b == null:
		b = network.add_node(end, end_id)
	var profile := RoadProfile.new()
	profile.sanitise()
	profile.recompute_cost()
	network.add_segment(a.id, b.id, profile, PackedVector3Array(), segment_id)


func _add_parcel(parcels: ParcelManager, id: StringName, origin: Vector2, size: float, zone: ZoneParcel.Zone) -> void:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.zone = zone
	parcel.assign_polygon(PackedVector2Array([
		origin,
		origin + Vector2(size, 0.0),
		origin + Vector2(size, size),
		origin + Vector2(0.0, size),
	]), 0.0)
	parcels.add_parcel(parcel)


func _add_building(registry: BuildingRegistry, id: StringName, at: Vector3) -> void:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("bp_%s" % String(id))
	blueprint.name = "Replay Shell"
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
	registry.add(instance)


func _dispose_session(
	terrain: TerrainCanvas, parcels: ParcelManager, network: RoadNetwork,
	registry: BuildingRegistry, props: PropField
) -> void:
	props.clear()
	SaveService.unregister_provider(&"props", props)
	props.free()
	registry.shutdown()
	if RoadService.get_network() == network:
		RoadService.set_network(null)
	_dispose(parcels)
	_dispose(network)
	_dispose(registry)
	terrain.free()


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


# --- load back one section --------------------------------------------------


func _load_section(section_id: StringName, section: Dictionary) -> Dictionary:
	match section_id:
		&"terrain":
			var config := TerrainConfig.new()
			config.resolution = int(section.get("resolution", 8))
			config.mesh_grid = int(section.get("mesh_grid", 8))
			config.chunk_count = int(section.get("chunk_count", 1))
			var canvas := TerrainCanvas.new()
			canvas.configure(config, false)
			var error := canvas.load_state(section)
			var saved := canvas.save_state() if error == OK else {}
			canvas.free()
			return saved
		&"roads":
			var network := RoadNetwork.new()
			network.load_state(section)
			var saved := network.save_state()
			network.free()
			return saved
		&"parcels":
			var parcels := ParcelManager.new()
			parcels.load_state(section)
			var saved := parcels.save_state()
			parcels.free()
			return saved
		&"buildings":
			var registry := BuildingRegistry.new()
			registry.load_state(section)
			var saved := registry.save_state()
			registry.free()
			return saved
		&"props":
			var props := PropField.new()
			props.load_state(section)
			var saved := props.save_state()
			props.free()
			return saved
		&"state":
			var before := GameState.save_state()
			GameState.load_state(section)
			var saved := GameState.save_state()
			GameState.load_state(before)
			return saved
		&"economy":
			var before := EconomyManager.save_state()
			EconomyManager.load_state(section)
			var saved := EconomyManager.save_state()
			EconomyManager.load_state(before)
			return saved
		&"clock":
			var before := GameClock.save_state()
			GameClock.load_state(section)
			var saved := GameClock.save_state()
			GameClock.load_state(before)
			return saved
	return {}


# --- comparison helpers -----------------------------------------------------


func _hash(value: Variant) -> int:
	return hash(var_to_bytes(value))


## 0 when the two trees are equal. Counts differing leaves so a failure says how
## many fields moved, without printing a 2 MB heightmap.
func _diff_count(a: Variant, b: Variant, path: String) -> int:
	if typeof(a) != typeof(b):
		return 1
	if a is Dictionary:
		var left: Dictionary = a
		var right: Dictionary = b
		var differences := 0
		var keys: Array = left.keys()
		for key in right.keys():
			if not left.has(key):
				differences += 1
		for key in keys:
			if not right.has(key):
				differences += 1
				continue
			differences += _diff_count(left[key], right[key], path + "." + str(key))
		return differences
	if a is Array:
		var left_rows: Array = a
		var right_rows: Array = b
		if left_rows.size() != right_rows.size():
			return 1
		var differences := 0
		for index in left_rows.size():
			differences += _diff_count(left_rows[index], right_rows[index], path + "[%d]" % index)
		return differences
	return 0 if a == b else 1


## The path of the first differing leaf, or "" when the trees match. A failure
## names the exact field that moved, which a bare hash cannot.
func _first_difference(a: Variant, b: Variant, path: String) -> String:
	if typeof(a) != typeof(b):
		return "%s (type %d vs %d)" % [path, typeof(a), typeof(b)]
	if a is Dictionary:
		var left: Dictionary = a
		var right: Dictionary = b
		for key in left.keys():
			if not right.has(key):
				return "%s.%s (missing after load)" % [path, str(key)]
			var difference := _first_difference(left[key], right[key], path + "." + str(key))
			if not difference.is_empty():
				return difference
		for key in right.keys():
			if not left.has(key):
				return "%s.%s (invented by load)" % [path, str(key)]
		return ""
	if a is Array:
		var left_rows: Array = a
		var right_rows: Array = b
		if left_rows.size() != right_rows.size():
			return "%s (size %d vs %d)" % [path, left_rows.size(), right_rows.size()]
		for index in left_rows.size():
			var difference := _first_difference(left_rows[index], right_rows[index], path + "[%d]" % index)
			if not difference.is_empty():
				return difference
		return ""
	return "" if a == b else path


func _leaf_count(value: Variant) -> int:
	if value is Dictionary:
		var total := 0
		for key in (value as Dictionary).keys():
			total += _leaf_count((value as Dictionary)[key])
		return total
	if value is Array:
		var total := 0
		for row in value as Array:
			total += _leaf_count(row)
		return total
	return 1
