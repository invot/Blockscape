extends "res://tests/TestCase.gd"
## CP2.4 (lane Z): community plan fields on ZoneParcel, the atomic parcel batch on
## ParcelManager and the community styling in ZoneOverlayMesh.
##
## The contract under test is CR-067 / DESIGN.md §12: zoning gains the planner's
## fields without learning anything about the planner. Every assertion fails if the
## feature is removed; nothing here reads a pixel or relies on `test_cp*` fixtures.


## Counts rebuild_now() calls so "one rebuild per batch" is observable without a
## frame loop: the overlay's debounce is driven manually, exactly like test_zoning.
class CountingOverlay extends ZoneOverlayMesh:
	var rebuilds := 0

	func rebuild_now() -> void:
		rebuilds += 1
		super()


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	SelectionService.clear_selection()
	SelectionService.clear_hover()


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _parcel(
	points: PackedVector2Array,
	parcel_id: String,
	zone_value: int = 0
) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = zone_value as ZoneParcel.Zone
	parcel.assign_polygon(points, 0.0)
	return parcel


## 50 lots in a 10 x 5 grid, 10 m apart so nothing overlaps and every centre is
## unambiguously inside one lot.
func _batch(count: int, prefix: String = "lot") -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	for index in count:
		var column := index % 10
		var row := floori(float(index) / 10.0)
		out.append(_parcel(
			_rect(float(column) * 12.0, float(row) * 12.0, 10.0, 10.0),
			"%s_%02d" % [prefix, index]
		))
	return out


func _ids_of(manager: ParcelManager) -> Array[StringName]:
	var out: Array[StringName] = []
	for parcel in manager.get_parcels():
		out.append(parcel.id)
	return out


func _row_labels(rows: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for row in rows:
		out.append(String(row.get("label", "")))
	return out


# --- ZoneParcel fields ------------------------------------------------------

func test_new_fields_default_to_not_a_community_lot() -> void:
	_begin()
	var parcel := _parcel(_rect(0, 0, 20, 20), "lot_a")

	check_eq(parcel.community_id, &"", "community_id defaults to unset")
	check_eq(parcel.lot_key, &"", "lot_key defaults to unset")
	check_eq(parcel.frontage_dir, Vector2.ZERO, "frontage_dir defaults to zero")
	check_eq(parcel.access_dir, Vector2.ZERO, "access_dir defaults to zero")
	check_eq(parcel.garage, &"", "garage defaults to unspecified")
	check_eq(parcel.setbacks_m, Vector3.ZERO, "setbacks_m defaults to zero")
	check_false(parcel.pinned, "pinned defaults to false")
	check_false(parcel.is_community_lot(), "an ordinary lot is not a community lot")

	var rows := parcel.get_inspect_rows()
	check_eq(rows.size(), 3, "an ordinary parcel keeps its three frozen rows")
	check_false(_row_labels(rows).has("Community"), "no Community row when unset")
	check_false(_row_labels(rows).has("Garage"), "no Garage row when unset")


func test_community_fields_set_and_copy_and_inspect() -> void:
	_begin()
	var parcel := _parcel(_rect(0, 0, 20, 20), "lot_a")
	parcel.community_id = &"community_1f"
	parcel.lot_key = &"block_3/lot_2"
	parcel.frontage_dir = Vector2(0, -1)
	parcel.access_dir = Vector2(0, 1)
	parcel.garage = &"rear_alley"
	parcel.setbacks_m = Vector3(7.6, 1.5, 6.1)
	parcel.pinned = true

	check_true(parcel.is_community_lot(), "a community id makes it a community lot")

	var copy := parcel.duplicate_parcel()
	check_eq(copy.community_id, parcel.community_id, "duplicate keeps community_id")
	check_eq(copy.lot_key, parcel.lot_key, "duplicate keeps lot_key")
	check_eq(copy.frontage_dir, parcel.frontage_dir, "duplicate keeps frontage_dir")
	check_eq(copy.access_dir, parcel.access_dir, "duplicate keeps access_dir")
	check_eq(copy.garage, parcel.garage, "duplicate keeps garage")
	check_eq(copy.setbacks_m, parcel.setbacks_m, "duplicate keeps setbacks_m")
	check_eq(copy.pinned, parcel.pinned, "duplicate keeps pinned")
	check_ne(copy, parcel, "the copy is a distinct resource")

	copy.community_id = &"community_2a"
	check_eq(parcel.community_id, &"community_1f", "the copy does not alias the original")

	parcel.garage = &""
	var rows := parcel.get_inspect_rows()
	var labels := _row_labels(rows)
	check_true(labels.has("Community"), "a set community_id adds a Community row")
	check_false(labels.has("Garage"), "an unset garage adds no Garage row")
	var community_value := ""
	for row in rows:
		if String(row.get("label", "")) == "Community":
			community_value = String(row.get("value", ""))
	check_eq(community_value, "community_1f", "the Community row names the community")

	parcel.garage = &"rear_alley"
	check_true(_row_labels(parcel.get_inspect_rows()).has("Garage"), "a set garage adds its row")


# --- persistence ------------------------------------------------------------

func test_plan_fields_round_trip_through_save_and_load() -> void:
	_begin()
	var manager := _make_manager()
	var planned := _parcel(_rect(0, 0, 20, 20), "lot_planned")
	planned.community_id = &"community_1f"
	planned.lot_key = &"block_3/lot_2"
	planned.frontage_dir = Vector2(0, -1)
	planned.access_dir = Vector2(0.5, 0.25)
	planned.garage = &"rear_alley"
	planned.setbacks_m = Vector3(7.6, 1.5, 6.1)
	planned.pinned = true
	check_true(manager.add_parcel(planned), "the planned lot registers")
	var plain := _parcel(_rect(30, 0, 10, 10), "lot_plain")
	check_true(manager.add_parcel(plain), "the ordinary lot registers")

	var state := manager.save_state()
	check_eq(int(state.get("save_version", 0)), 2, "the parcel section stays v2 (additive keys)")
	var rows: Array = state.get("parcels", [])
	check_eq(rows.size(), 2, "both rows are saved")
	if rows.size() == 2:
		for key in [
			"community_id", "lot_key", "frontage_dir", "access_dir",
			"garage", "setbacks_m", "pinned",
		]:
			check_true((rows[0] as Dictionary).has(key), "the row writes '%s'" % key)
	_dispose(manager)

	var loaded := _make_manager()
	check_eq(loaded.load_state(state), OK, "load accepts its own save")
	check_eq(loaded.get_count(), 2, "both lots load")
	var reborn := loaded.get_parcel(&"lot_planned")
	check_true(reborn != null, "the planned lot is back")
	if reborn != null:
		check_eq(reborn.community_id, &"community_1f", "community_id round-trips")
		check_eq(reborn.lot_key, &"block_3/lot_2", "lot_key round-trips")
		check_eq(reborn.frontage_dir, Vector2(0, -1), "frontage_dir round-trips")
		check_eq(reborn.access_dir, Vector2(0.5, 0.25), "access_dir round-trips")
		check_eq(reborn.garage, &"rear_alley", "garage round-trips")
		check_eq(reborn.setbacks_m, Vector3(7.6, 1.5, 6.1), "setbacks_m round-trips")
		check_true(reborn.pinned, "pinned round-trips")
		check_eq(reborn.get_inspect_rows().size(), 5, "the loaded lot keeps its zone rows and planner rows")
	var plain_again := loaded.get_parcel(&"lot_plain")
	check_true(plain_again != null, "the ordinary lot is back too")
	if plain_again != null:
		check_eq(plain_again.community_id, &"", "an ordinary lot loads with no community")
		check_false(plain_again.pinned, "and is not pinned")

	var resaved := loaded.save_state()
	check_eq(hash_of(resaved), hash_of(state), "save -> load -> save is byte-identical")
	_dispose(loaded)


func test_an_older_save_loads_the_fields_as_defaults() -> void:
	_begin()
	# A BC4.4-era v2 row: the association keys exist, the CP2.4 keys do not.
	var manager := _make_manager()
	var v2_state := {
		"save_version": 2,
		"parcels": [{
			"id": "lot_v2",
			"polygon": _rect(0, 0, 20, 20),
			"zone": int(ZoneParcel.Zone.COMMERCIAL),
			"subdivision_id": "",
			"density": 1,
			"locked": false,
			"provenance": "drawn",
			"building_ids": [],
			"protected_building_ids": [],
		}],
	}
	check_eq(manager.load_state(v2_state), OK, "a v2 row without the new keys loads")
	check_eq(manager.get_count(), 1, "the lot is restored")
	var parcel := manager.get_parcel(&"lot_v2")
	check_true(parcel != null, "the id survives")
	if parcel != null:
		check_eq(parcel.community_id, &"", "missing community_id loads as unset")
		check_eq(parcel.lot_key, &"", "missing lot_key loads as unset")
		check_eq(parcel.frontage_dir, Vector2.ZERO, "missing frontage_dir loads as zero")
		check_eq(parcel.access_dir, Vector2.ZERO, "missing access_dir loads as zero")
		check_eq(parcel.garage, &"", "missing garage loads as unspecified")
		check_eq(parcel.setbacks_m, Vector3.ZERO, "missing setbacks_m loads as zero")
		check_false(parcel.pinned, "missing pinned loads as false")
		check_false(parcel.is_community_lot(), "an old lot is never a community lot")
	_dispose(manager)

	# A v1 row (no version, no association keys at all) must load the same way.
	var v1_manager := _make_manager()
	var v1_state := {
		"parcels": [{"id": "lot_v1", "polygon": _rect(40, 0, 10, 10), "zone": 0}],
	}
	check_eq(v1_manager.load_state(v1_state), OK, "a v1 row loads")
	var old := v1_manager.get_parcel(&"lot_v1")
	check_true(old != null, "the v1 lot is restored")
	if old != null:
		check_eq(old.community_id, &"", "v1 has no community")
		check_eq(old.setbacks_m, Vector3.ZERO, "v1 has no setbacks")
		check_false(old.pinned, "v1 is not pinned")
		check_false(_row_labels(old.get_inspect_rows()).has("Community"), "no planner row on an old lot")
	_dispose(v1_manager)


# --- register_batch ---------------------------------------------------------

func test_register_batch_registers_fifty_in_order() -> void:
	_begin()
	var manager := _make_manager()
	var changes: Array[StringName] = []
	var on_changed := func(id: StringName) -> void: changes.append(id)
	EventBus.parcel_changed.connect(on_changed)

	var batch := _batch(50)
	check_true(manager.register_batch(batch), "50 valid lots register")
	check_eq(manager.get_count(), 50, "all fifty are in the registry")
	check_eq(_ids_of(manager), _batch_ids(batch), "registration order follows the argument order")
	check_eq(changes.size(), 50, "each lot still announces itself once")
	check_eq(manager.get_parcel(&"lot_00").get_polygon(), batch[0].get_polygon(), "ids are kept verbatim")
	check_eq(manager.get_parcel_index(&"lot_49"), 49, "the last lot holds the last slot")

	var sample := manager.parcel_at(Vector2(5.0, 5.0))
	check_true(sample != null and sample.id == &"lot_00", "the index answers after one lazy rebuild")
	var far := manager.parcel_at(Vector2(12.0 * 4.0 + 5.0, 12.0 * 4.0 + 5.0))
	check_true(far != null and far.id == &"lot_44", "and finds a lot deep in the batch")

	EventBus.parcel_changed.disconnect(on_changed)
	_dispose(manager)


## Ids of the input batch, in argument order.
func _batch_ids(batch: Array[ZoneParcel]) -> Array[StringName]:
	var out: Array[StringName] = []
	for parcel in batch:
		out.append(parcel.id)
	return out


func test_register_batch_is_atomic_on_a_duplicate_id() -> void:
	_begin()
	var manager := _make_manager()
	check_true(manager.add_parcel(_parcel(_rect(0, 0, 10, 10), "lot_existing")), "a live lot exists")
	var before_count := manager.get_count()
	var before_revision := manager.get_revision()
	var changes: Array[StringName] = []
	var on_changed := func(id: StringName) -> void: changes.append(id)
	EventBus.parcel_changed.connect(on_changed)

	# The duplicate is the 49th lot: no partial insert may survive the refusal.
	var batch := _batch(50)
	batch[49] = _parcel(_rect(200, 200, 10, 10), "lot_03")

	check_false(manager.register_batch(batch), "one duplicate id refuses the whole batch")
	check_eq(manager.get_count(), before_count, "no lot was added")
	check_eq(manager.get_revision(), before_revision, "no revision changed")
	check_eq(changes.size(), 0, "nothing was announced")
	check_true(manager.get_parcel(&"lot_03") == null, "the colliding id is absent")
	check_true(manager.get_parcel(&"lot_00") == null, "an earlier lot is absent too")

	# A duplicate against an already-registered id is refused the same way.
	var collision := _batch(2)
	collision[1] = _parcel(_rect(300, 300, 10, 10), "lot_existing")
	check_false(manager.register_batch(collision), "an id already in the registry refuses the batch")
	check_eq(manager.get_count(), before_count, "still nothing added")

	# An invalid outline refuses it too, and leaves the arguments untouched.
	var broken := _batch(2)
	broken[0].polygon = PackedVector2Array([Vector2.ZERO, Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)])
	check_false(manager.register_batch(broken), "a bow-tie refuses the batch")
	check_eq(manager.get_count(), before_count, "the registry is unchanged by a bad outline")

	# A null entry and an empty id are refusals, not crashes.
	var nulled: Array[ZoneParcel] = [_parcel(_rect(400, 400, 10, 10), "lot_x"), null]
	check_false(manager.register_batch(nulled), "a null parcel refuses the batch")
	check_eq(manager.get_count(), before_count, "no partial row from the null batch")

	EventBus.parcel_changed.disconnect(on_changed)
	_dispose(manager)


# --- remove_batch -----------------------------------------------------------

func test_remove_batch_returns_order_and_reinsert_restores_everything() -> void:
	_begin()
	var manager := _make_manager()
	check_true(manager.register_batch(_batch(20)), "twenty lots register")
	var before_ids := _ids_of(manager)
	var probes: Array[Vector2] = [
		Vector2(5.0, 5.0), Vector2(17.0, 5.0), Vector2(5.0, 17.0),
		Vector2(12.0 * 7.0 + 5.0, 12.0 + 5.0), Vector2(12.0 * 9.0 + 5.0, 12.0 * 1.0 + 5.0),
	]

	# Shuffled input: the result must still follow registration order.
	var doomed: Array[StringName] = [&"lot_17", &"lot_02", &"lot_05"]
	var removed := manager.remove_batch(doomed)

	check_eq(removed.size(), 3, "all three lots come back")
	if removed.size() == 3:
		check_eq(removed[0].id, &"lot_02", "returned in registration order (first)")
		check_eq(removed[1].id, &"lot_05", "returned in registration order (second)")
		check_eq(removed[2].id, &"lot_17", "returned in registration order (third)")
	var expected_indices: Array[int] = [2, 5, 17]
	check_eq(manager.get_last_removed_indices(), expected_indices, "the original indices are recorded")
	check_eq(manager.get_count(), 17, "the registry shrank by three")
	check_true(manager.parcel_at(Vector2(12.0 * 2.0 + 5.0, 5.0)) == null, "a removed lot is out of the index")
	check_eq(manager.get_parcel_index(&"lot_02"), -1, "and out of the order")

	# Atomic refusal: one unknown id means nothing is removed.
	var revision := manager.get_revision()
	var refused := manager.remove_batch([&"lot_01", &"lot_missing"])
	check_true(refused.is_empty(), "a batch with a missing id returns nothing")
	check_eq(manager.get_count(), 17, "and removes nothing")
	check_eq(manager.get_revision(), revision, "no revision changed")
	check_true(manager.get_parcel(&"lot_01") != null, "the valid id in the refused batch survives")
	check_true(manager.get_last_removed_indices().is_empty(), "the index record was cleared")

	# Undo restores ids, order and the index exactly.
	var indices: Array[int] = [2, 5, 17]
	for i in removed.size():
		check_true(manager.insert_parcel_at(indices[i], removed[i]), "re-insert restored lot %d" % indices[i])
	check_eq(manager.get_count(), 20, "all twenty lots are back")
	check_eq(_ids_of(manager), before_ids, "ids and order match the original registry")
	check_eq(manager.get_parcel_index(&"lot_17"), 17, "the last removed lot keeps slot 17")
	var hits := 0
	for probe in probes:
		if manager.parcel_at(probe) != null:
			hits += 1
	check_eq(hits, probes.size(), "parcel_at finds a lot at every probe after the restore")

	_dispose(manager)


# --- community_parcels ------------------------------------------------------

func test_community_parcels_filters_by_community() -> void:
	_begin()
	var manager := _make_manager()
	var batch := _batch(6)
	batch[1].community_id = &"community_1f"
	batch[3].community_id = &"community_1f"
	batch[4].community_id = &"community_2a"
	check_true(manager.register_batch(batch), "the mixed batch registers")

	var first := manager.community_parcels(&"community_1f")
	check_eq(first.size(), 2, "two lots belong to community_1f")
	if first.size() == 2:
		check_eq(first[0].id, &"lot_01", "in registration order (first)")
		check_eq(first[1].id, &"lot_03", "in registration order (second)")
	var second := manager.community_parcels(&"community_2a")
	check_eq(second.size(), 1, "one lot belongs to community_2a")
	check_true(manager.community_parcels(&"community_missing").is_empty(), "an unknown id matches nothing")
	check_true(manager.community_parcels(&"").is_empty(), "an empty id is never a community")
	_dispose(manager)


# --- overlay ----------------------------------------------------------------

func test_the_overlay_rebuilds_once_per_batch() -> void:
	_begin()
	var manager := _make_manager()
	check_true(manager.register_batch(_batch(2)), "two lots exist before the overlay")
	var overlay := CountingOverlay.new()
	overlay.manager = manager
	get_tree_root().add_child(overlay)
	var initial := overlay.rebuilds
	check_eq(initial, 1, "the initial build happened once")

	var more := _batch(50, "bulk")
	for index in more.size():
		var column := index % 10
		var row := floori(float(index) / 10.0)
		more[index].assign_polygon(_rect(float(column) * 12.0, 40.0 + float(row) * 12.0, 10.0, 10.0), 0.0)
	check_true(manager.register_batch(more), "fifty lots register in one batch")
	check_eq(overlay.rebuilds, initial, "no rebuild inside the batch (the 150 ms window holds)")

	overlay._process(0.05)
	check_eq(overlay.rebuilds, initial, "still waiting at 50 ms")
	overlay._process(0.2)
	check_eq(overlay.rebuilds, initial + 1, "one debounce fires for the whole batch, not fifty")
	overlay._process(0.2)
	check_eq(overlay.rebuilds, initial + 1, "and it does not fire again")

	var doomed: Array[StringName] = [&"lot_00", &"lot_01"]
	check_eq(manager.remove_batch(doomed).size(), 2, "two lots are removed in one batch")
	overlay._process(0.2)
	check_eq(overlay.rebuilds, initial + 2, "the removal batch rebuilds once too")

	_dispose(overlay)
	_dispose(manager)


func test_community_lots_read_as_a_blueprint_layer() -> void:
	_begin()
	var ordinary_manager := _make_manager()
	check_true(ordinary_manager.register_batch(_batch(1)), "one ordinary lot")
	var ordinary := ZoneOverlayMesh.new()
	ordinary.manager = ordinary_manager
	get_tree_root().add_child(ordinary)
	check_eq(ordinary.mesh.get_surface_count(), 1, "an ordinary lot draws fill only: no idle outline")
	var ordinary_colors: PackedColorArray = ordinary.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	check_almost(ordinary_colors[0].a, 0.16, 0.01, "ordinary zoning keeps the base fill alpha")
	_dispose(ordinary)
	_dispose(ordinary_manager)

	var planned_manager := _make_manager()
	var planned := _batch(1)
	planned[0].community_id = &"community_1f"
	check_true(planned_manager.register_batch(planned), "one community lot")
	var overlay := ZoneOverlayMesh.new()
	overlay.manager = planned_manager
	get_tree_root().add_child(overlay)

	check_eq(overlay.mesh.get_surface_count(), 2, "the community lot adds its fine outline")
	var colors: PackedColorArray = overlay.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	check_almost(colors[0].a, 0.09, 0.01, "a community lot fills at the lower alpha")
	var lines: PackedColorArray = overlay.mesh.surface_get_arrays(1)[Mesh.ARRAY_COLOR]
	check_true(lines.size() > 0, "the fine outline has vertices")
	if lines.size() > 0:
		check_almost(lines[0].a, ZoneOverlayMesh.COMMUNITY_OUTLINE.a, 0.01, "the outline is the dim blueprint hairline")
		check_true(lines[0].a < ZoneOverlayMesh.OUTLINE_HOVER.a, "and finer than the hover highlight")

	# Selecting it still wins: the UI feedback is not hidden under the blueprint line.
	overlay.set_selected(&"lot_00")
	var selected_lines: PackedColorArray = overlay.mesh.surface_get_arrays(1)[Mesh.ARRAY_COLOR]
	check_almost(selected_lines[0].a, 1.0, 0.01, "the selected outline is the opaque gold, not the fine line")

	_dispose(overlay)
	_dispose(planned_manager)


# --- CR-062 separation ------------------------------------------------------

func test_planner_fields_do_not_touch_zoning_communities() -> void:
	_begin()
	var manager := _make_manager()
	var community_id := manager.add_community(_rect(0, 0, 100, 100), "Riverside")
	check_ne(community_id, &"", "the zoning community is zoned")
	check_eq(manager.get_community_count(), 1, "one zoning community")

	var batch := _batch(2)
	batch[0].community_id = community_id
	check_true(manager.register_batch(batch), "a lot references it through community_id")
	check_eq(manager.get_community_count(), 1, "registering a lot zones no new community")
	check_eq(manager.community_at(Vector2(5.0, 5.0)).get("id", &""), community_id, "community_at still answers")

	var state := manager.save_state()
	var rows: Array = state.get("communities", [])
	check_eq(rows.size(), 1, "the zoning community stays in the &\"parcels\" section")
	check_eq(str((rows[0] as Dictionary).get("id", "")), String(community_id), "under its own id")

	_dispose(manager)
	var loaded := _make_manager()
	check_eq(loaded.load_state(state), OK, "the section reloads")
	check_eq(loaded.get_community_count(), 1, "the zoning community is back")
	check_eq(loaded.community_parcels(community_id).size(), 1, "and its lot still links to it")
	_dispose(loaded)


# --- notification staging (review fix) --------------------------------------

## Everything a listener could read: registry size, revision, spatial index, the last
## lot's id and slot, and a pre-existing lot. Taken inside the first callback of a
## fifty-lot batch; a half-applied batch shows up here, not in a later assertion.
func _batch_view(manager: ParcelManager, batch: Array[ZoneParcel]) -> Dictionary:
	var hits := 0
	for parcel in batch:
		var found := manager.parcel_at(parcel.get_centroid())
		if found != null and found.id == parcel.id:
			hits += 1
	var last := batch[batch.size() - 1].id
	return {
		"count": manager.get_count(),
		"revision": manager.get_revision(),
		"hits": hits,
		"last": manager.get_parcel(last) != null,
		"last_index": manager.get_parcel_index(last),
		"old": manager.get_parcel(&"old_00") != null,
	}


func test_the_first_batch_callback_sees_the_complete_batch() -> void:
	_begin()
	var manager := _make_manager()
	check_true(manager.register_batch(_batch(5, "old")), "five pre-existing lots")
	var batch := _batch(50, "bulk")
	for index in batch.size():
		var column := index % 10
		var row := floori(float(index) / 10.0)
		batch[index].assign_polygon(
			_rect(float(column) * 12.0, 200.0 + float(row) * 12.0, 10.0, 10.0), 0.0
		)

	# Dictionaries are reference types, so the lambdas can fill them in place.
	var added_view := {}
	var changed_view := {}
	var on_added := func(_id: StringName) -> void:
		if added_view.is_empty():
			added_view.merge(_batch_view(manager, batch))
	var on_changed := func(_id: StringName) -> void:
		if changed_view.is_empty():
			changed_view.merge(_batch_view(manager, batch))
	manager.parcel_added.connect(on_added)
	EventBus.parcel_changed.connect(on_changed)
	var revision_before := manager.get_revision()

	check_true(manager.register_batch(batch), "fifty lots register in one batch")

	manager.parcel_added.disconnect(on_added)
	EventBus.parcel_changed.disconnect(on_changed)
	check_eq(int(added_view.get("count", -1)), 55, "parcel_added's first callback sees every lot (5 old + 50 new)")
	check_eq(
		int(added_view.get("revision", -1)),
		revision_before + 50,
		"and the revision of the whole batch, not one row of it"
	)
	check_eq(int(added_view.get("hits", -1)), 50, "and a spatial index that already covers all fifty new lots")
	check_true(bool(added_view.get("last", false)), "the last lot in the argument already has its id")
	check_eq(int(added_view.get("last_index", -1)), 54, "in argument order, after the five old lots")
	check_true(bool(added_view.get("old", false)), "and a pre-existing lot is still queryable")
	check_eq(int(changed_view.get("count", -1)), 55, "parcel_changed's first callback sees the same complete batch")
	check_eq(int(changed_view.get("revision", -1)), revision_before + 50, "with the staged revision")
	check_eq(int(changed_view.get("hits", -1)), 50, "and the same complete index")
	_dispose(manager)


func test_batch_and_single_signals_keep_the_old_order() -> void:
	_begin()
	var manager := _make_manager()
	var sequence: Array[String] = []
	var on_added := func(id: StringName) -> void: sequence.append("added:" + String(id))
	var on_changed := func(id: StringName) -> void: sequence.append("changed:" + String(id))
	manager.parcel_added.connect(on_added)
	EventBus.parcel_changed.connect(on_changed)

	check_true(manager.register_batch(_batch(3)), "three lots register in one batch")
	var batch_expected: Array[String] = [
		"added:lot_00", "changed:lot_00",
		"added:lot_01", "changed:lot_01",
		"added:lot_02", "changed:lot_02",
	]
	check_eq(sequence, batch_expected, "each lot still announces added then changed, in argument order")

	sequence.clear()
	var revision := manager.get_revision()
	var single := _parcel(_rect(0, 60, 10, 10), "lot_single")
	check_true(manager.add_parcel(single), "a single add still registers")
	var single_expected: Array[String] = ["added:lot_single", "changed:lot_single"]
	check_eq(sequence, single_expected, "a single add emits added then changed, as before")
	check_eq(manager.get_revision(), revision + 1, "and bumps the revision once")

	check_true(manager.remove_parcel(&"lot_single"), "the single lot is removed for the restore case")
	sequence.clear()
	check_true(manager.insert_parcel_at(0, single), "insert_parcel_at still restores it")
	check_eq(sequence, single_expected, "an undo restore announces the same two signals in the same order")
	check_eq(manager.get_parcel_index(&"lot_single"), 0, "and puts it back at the recorded slot")

	manager.parcel_added.disconnect(on_added)
	EventBus.parcel_changed.disconnect(on_changed)
	_dispose(manager)
