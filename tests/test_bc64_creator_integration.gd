extends "res://tests/TestCase.gd"
## BC6.4 — cross-system creator integration, QA lane.
##
## Every scenario uses the versioned fixtures in tests/fixtures/building_creator:
## a sloped terrain, four parcels (one already protected by a Wave 1 legacy shell),
## the real BuildingRegistry / ParcelManager / ApplyLotEditCommand /
## LiveLotQuote / BuildingLotPolicy / DistrictBuildingGrowthPolicy /
## TemplateLibrary / VariantResolver / RoadService and the real SaveService.
## Nothing is mocked except the terrain, which is a small Node the quote accepts
## as a grading facade (the same shape BC5.1 tests already use).
##
## The tests are cross-system on purpose: each one drives at least two waves'
## interfaces and asserts an outcome no single-wave suite can see. The targeted
## BC5.1 tests already cover touch-on-an-unrelated-lot and one-curb undo; this
## suite adds a protected parcel through growth + save/load, a legacy asset that
## stays legacy, a linked tower through a city command, a curb delta inside the
## composite, a full failed-apply city comparison, variant isolation across the
## template library, and a two-run replay.
##
## Money is always int cents. A refund is a positive credit; no quote line and no
## charge may be negative.

const TOWER_VARIANT_A := 0
const TOWER_VARIANT_B := 1
const TOWER_COLORWAY_A := 0


## A priced site seam with no geometry: it lets a test fail a substep before the
## building moves while satisfying the four methods LiveLotQuote requires.
class StubSitePlan extends RefCounted:
	func is_stale() -> bool:
		return false

	func get_reason() -> String:
		return ""

	func get_quote() -> Dictionary:
		return {"items": [], "total_cents": 0, "revision": 0}

	func apply() -> bool:
		return true

	func revert() -> bool:
		return true


# --- harness -----------------------------------------------------------------


var _ids_baseline: Dictionary = {}
var _serial := 0
var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _terrain: BC64Fixtures.FixtureTerrain = null
var _road_net: RoadNetwork = null
var _profile_library: RoadProfileLibrary = null
var _saved_blueprints: Array[StringName] = []
var _toasts: Array[Dictionary] = []
var _placed_events: Array[StringName] = []
var _removed_events: Array[StringName] = []
var _parcel_events: Array[StringName] = []
var _begun := false


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	_serial = 0
	var result: Dictionary = super()
	_end()
	Ids.restore(_ids_baseline)
	return result


func _begin(with_city := true) -> bool:
	if _begun:
		_end()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	_toasts.clear()
	_placed_events.clear()
	_removed_events.clear()
	_parcel_events.clear()
	if not EventBus.toast.is_connected(_on_toast):
		EventBus.toast.connect(_on_toast)
	if not EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.connect(_on_notice)
	if not EventBus.building_placed.is_connected(_on_building_placed):
		EventBus.building_placed.connect(_on_building_placed)
	if not EventBus.building_removed.is_connected(_on_building_removed):
		EventBus.building_removed.connect(_on_building_removed)
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_terrain = BC64Fixtures.make_terrain()
	get_tree_root().add_child(_terrain)
	_begun = true
	if not with_city:
		return true
	var report := BC64Fixtures.apply_city(_registry, _parcels)
	if not bool(report.get("ok", false)):
		push_error("BC64 fixture city refused: %s" % str(report.get("reason", "")))
		return false
	return true


func _end() -> void:
	if not _begun:
		return
	_begun = false
	CommandStack.clear()
	EconomyManager.reset()
	_clear_street()
	for id in _saved_blueprints:
		BlueprintLibrary.delete_user(id)
	_saved_blueprints.clear()
	if _terrain != null and is_instance_valid(_terrain):
		_dispose(_terrain)
	_terrain = null
	if _parcels != null and is_instance_valid(_parcels):
		_dispose(_parcels)
	_parcels = null
	if _registry != null and is_instance_valid(_registry):
		_registry.shutdown()
		_registry.free()
	_registry = null
	if EventBus.toast.is_connected(_on_toast):
		EventBus.toast.disconnect(_on_toast)
	if EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.disconnect(_on_notice)
	if EventBus.building_placed.is_connected(_on_building_placed):
		EventBus.building_placed.disconnect(_on_building_placed)
	if EventBus.building_removed.is_connected(_on_building_removed):
		EventBus.building_removed.disconnect(_on_building_removed)
	if EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.disconnect(_on_parcel_changed)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _on_toast(severity: int, message: String) -> void:
	_toasts.append({"severity": severity, "message": message})


func _on_notice(notice: Dictionary) -> void:
	_toasts.append({"severity": int(notice.get("severity", 1)), "message": str(notice.get("text", ""))})


func _on_building_placed(instance_id: StringName) -> void:
	_placed_events.append(instance_id)


func _on_building_removed(instance_id: StringName) -> void:
	_removed_events.append(instance_id)


func _on_parcel_changed(parcel_id: StringName) -> void:
	_parcel_events.append(parcel_id)


func _last_toast() -> String:
	if _toasts.is_empty():
		return "(no toast)"
	return str(_toasts[_toasts.size() - 1]["message"])


func _toast_contains(text: String) -> bool:
	for row in _toasts:
		if str(row["message"]).contains(text):
			return true
	return false


func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + depth),
		Vector2(x, z + depth),
	])


## Register one extra lot through the ordinary ParcelManager path, so the
## manager-wide revision moves past the new lot's own revision.
func _add_lot(
	lot_id: StringName,
	polygon: PackedVector2Array,
	zone: ZoneParcel.Zone
) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = lot_id
	parcel.zone = zone
	if not parcel.assign_polygon(polygon, 0.0):
		return null
	if not _parcels.add_parcel(parcel):
		return null
	return parcel


func _slot(tag: String) -> StringName:
	return session_slot("bc64_%s" % tag)


func _unique_blueprint_id(tag: String) -> StringName:
	_serial += 1
	return StringName("bp_bc64_%s_%d_%d" % [tag, OS.get_process_id(), _serial])


# --- requests ----------------------------------------------------------------


func _request(kind: StringName, extra: Dictionary = {}) -> Dictionary:
	var value := {
		"kind": kind,
		"registry": _registry,
		"parcels": _parcels,
		"terrain": _terrain,
		"snap": false,
	}
	for key in extra.keys():
		value[key] = extra[key]
	return value


func _new_request(
	blueprint: BuildingBlueprint,
	parcel_id: StringName,
	anchor: Vector2,
	extra: Dictionary = {}
) -> Dictionary:
	var value := _request(LiveLotQuote.KIND_NEW, extra)
	value["blueprint"] = blueprint
	value["anchor"] = anchor
	value["rotation"] = 0.0
	value["parcel_id"] = parcel_id
	return value


func _revision_request(
	blueprint: BuildingBlueprint,
	building_id: StringName,
	parcel_id: StringName,
	extra: Dictionary = {}
) -> Dictionary:
	var value := _request(LiveLotQuote.KIND_REVISION, extra)
	value["blueprint"] = blueprint
	value["building_id"] = building_id
	value["parcel_id"] = parcel_id
	return value


func _prepare(command_request: Dictionary) -> ApplyLotEditCommand:
	return ApplyLotEditCommand.prepare(command_request)


## Commit a staged new build; null when the city refused it.
func _build(blueprint: BuildingBlueprint, parcel_id: StringName, anchor: Vector2) -> ApplyLotEditCommand:
	if not _begin_guard():
		return null
	var command := _prepare(_new_request(blueprint, parcel_id, anchor))
	if not CommandStack.commit(command):
		push_warning("BC64 build refused: %s" % _last_toast())
		return null
	return command


func _begin_guard() -> bool:
	return _registry != null and _parcels != null and _terrain != null


# --- city observations -------------------------------------------------------


## Stable, sorted building rows: what a player and a save can observe, without
## the registry's monotonic revision counter.
func _building_rows() -> Array:
	var ids: Array[StringName] = []
	for instance in _registry.get_all():
		ids.append(instance.id)
	ids.sort()
	var rows: Array = []
	for id in ids:
		var instance := _registry.get_instance(id)
		rows.append({
			"id": String(id),
			"parcel_id": String(instance.parcel_id),
			"signature": instance.blueprint.get_signature(),
			"transform": instance.transform,
			"footprint": instance.get_footprint_world(),
			"has_authoring": instance.blueprint.has_authoring(),
			"save_version": instance.blueprint.save_version,
		})
	return rows


func _parcel_rows() -> Array:
	var parcels := _parcels.get_parcels()
	var ids: Array[StringName] = []
	for parcel in parcels:
		ids.append(parcel.id)
	ids.sort()
	var rows: Array = []
	for id in ids:
		var parcel := _parcels.get_parcel(id)
		var building_ids: Array = []
		for building_id in parcel.get_building_ids():
			building_ids.append(String(building_id))
		var protected_ids: Array = []
		for building_id in parcel.get_protected_building_ids():
			protected_ids.append(String(building_id))
		rows.append({
			"id": String(id),
			"polygon": parcel.get_polygon(),
			"locked": parcel.is_locked(),
			"ids": building_ids,
			"protected": protected_ids,
		})
	return rows


## The observable city content, with no counter that a cache or the history owns.
## A full undo must return exactly this, so the history is not part of it.
func _city_content() -> Dictionary:
	return {
		"balance": EconomyManager.get_balance_cents(),
		"buildings": _building_rows(),
		"parcels": _parcel_rows(),
		"terrain": _terrain.content_snapshot(),
		"curbs": RoadService.get_curb_plan_count(),
	}


## Content plus history, event counts and the saved design content. A failed
## apply must not announce anything or change a saved id, shell or association.
## Revision counters stay out of this walk because the failed-apply test compares
## them directly, and they must be exact after a rollback (BC6.4-G1).
func _city_state() -> Dictionary:
	var state := _city_content()
	state["undo"] = CommandStack.get_undo_count()
	state["redo"] = CommandStack.get_redo_count()
	state["placed"] = _placed_events.duplicate()
	state["removed"] = _removed_events.duplicate()
	state["parcel_events"] = _parcel_events.size()
	var buildings := _registry.save_state()
	buildings.erase("revision")
	for raw in buildings.get("instances", []) as Array:
		(raw as Dictionary).erase("revision")
	state["buildings_section"] = buildings
	state["parcels_section"] = _parcels.save_state()
	return state


func _parcel_state(parcel_id: StringName) -> Dictionary:
	for row in _parcel_rows():
		if str(row["id"]) == String(parcel_id):
			return row
	return {}


func _building_row(building_id: StringName) -> Dictionary:
	for row in _building_rows():
		if str(row["id"]) == String(building_id):
			return row
	return {}


func _assert_unchanged(before: Dictionary, what: String, context: String) -> void:
	var difference := first_difference(before, _city_state(), context)
	check_eq(difference, "", "%s changed no observable city state (%s)" % [what, context])
	check_eq(count_differences(before, _city_state(), context), 0,
		"%s changed exactly zero fields (%s)" % [what, context])


# --- street and curb fixtures ------------------------------------------------


func _setup_street() -> RoadSegment:
	var fixture := BC64Fixtures.curb_fixture()
	if int(fixture.get("fixture_version", 0)) != BC64Fixtures.FIXTURE_VERSION:
		return null
	_profile_library = RoadProfileLibrary.new(false)
	_road_net = RoadNetwork.new()
	_road_net.name = "BC64FixtureStreet"
	get_tree_root().add_child(_road_net)
	var start := _road_net.add_node(fixture["start"] as Vector3)
	var end := _road_net.add_node(fixture["end"] as Vector3)
	var segment := _road_net.add_segment(
		start.id, end.id, _profile_library.get_profile(StringName(fixture["profile"]))
	)
	RoadService.set_network(_road_net)
	return segment


func _clear_street() -> void:
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	if _road_net != null and is_instance_valid(_road_net):
		_dispose(_road_net)
	_road_net = null
	_profile_library = null


## The request shape BC5.1's curb tests proved: a point on the outer edge of
## side +1 at arc distance `s`.
func _curb_request(segment: RoadSegment, s: float, plan_id: StringName) -> Dictionary:
	var center := segment.sample_point(s)
	var tangent3 := segment.sample_tangent(s)
	var tangent := Vector2(tangent3.x, tangent3.z).normalized()
	var right := Vector2(-tangent.y, tangent.x)
	var outer := segment.profile.get_total_width() * 0.5
	var point := Vector2(center.x, center.z) + right * outer
	var fixture := BC64Fixtures.curb_fixture()
	return {
		"point": point,
		"approach": right,
		"width_m": float(fixture["width_m"]),
		"side": 1,
		"curb_plan_id": plan_id,
	}


func _curb_adapter(segment: RoadSegment, s: float, plan_id: StringName) -> CurbSitePlanAdapter:
	return CurbSitePlanAdapter.prepare(RoadService, _curb_request(segment, s, plan_id))


# --- template fixtures -------------------------------------------------------


## Save a template from the linked-tower fixture, add the fixture's extra variants
## and colorways, and return the ids. Every write goes through the real library.
func _save_template(blueprint_id: StringName) -> Dictionary:
	var source := BC64Fixtures.linked_tower()
	if source == null:
		return {"ok": false, "reason": "the linked tower fixture is missing"}
	source.id = blueprint_id
	source.name = "BC64 variant fixture"
	var captured := TemplateLibrary.capture(source, "BC64 variant fixture")
	if not bool(captured.get("ok", false)):
		return {"ok": false, "reason": str(captured.get("reason", ""))}
	# Template ids come from the process-local counter, so two suites sharing
	# user:// at once would mint the same id and resolve each other's file. Tie
	# the handle to the process-owned blueprint id, like the .tres name itself.
	var stored_record: Dictionary = captured["template"]
	stored_record["template_id"] = "tmpl_" + String(blueprint_id).trim_prefix("bp_")
	var saved := TemplateLibrary.save(source, stored_record)
	if not bool(saved.get("ok", false)):
		return {"ok": false, "reason": str(saved.get("reason", ""))}
	var saved_blueprint := StringName(str(saved.get("blueprint_id", "")))
	_saved_blueprints.append(saved_blueprint)
	var template_id := StringName(str(saved.get("template_id", "")))
	var variants := BC64Fixtures.template_variants()
	for index in range(1, variants.size()):
		var row: Dictionary = variants[index]
		var added := TemplateLibrary.add_variant(
			template_id,
			str(row["name"]),
			StringName(row["roof"]),
			StringName(row["facade"]),
			StringName(row["layout"])
		)
		if not bool(added.get("ok", false)):
			return {"ok": false, "reason": str(added.get("reason", ""))}
	for row in BC64Fixtures.template_colorways():
		var added := TemplateLibrary.add_colorway(
			template_id, str(row["name"]), row["slots"]
		)
		if not bool(added.get("ok", false)):
			return {"ok": false, "reason": str(added.get("reason", ""))}
	var summary := TemplateLibrary.summary(template_id)
	if summary.is_empty():
		return {"ok": false, "reason": "the template does not browse"}
	var variant_rows: Array = summary.get("variants", [])
	var colorway_rows: Array = summary.get("colorways", [])
	if variant_rows.size() < 3 or colorway_rows.size() < 2:
		return {"ok": false, "reason": "the fixture template lost a variant or colorway"}
	return {
		"ok": true,
		"reason": "",
		"template_id": template_id,
		"blueprint_id": saved_blueprint,
		"variant_a": StringName(str((variant_rows[TOWER_VARIANT_A] as Dictionary)["variant_id"])),
		"variant_b": StringName(str((variant_rows[TOWER_VARIANT_B] as Dictionary)["variant_id"])),
		"colorway_a": StringName(str((colorway_rows[TOWER_COLORWAY_A] as Dictionary)["colorway_id"])),
	}


# =============================================================================
# 1. Sloped terrain, integer cents, exact refund
# =============================================================================


func test_a_sloped_terrain_charges_exact_cents_and_undo_refunds_them_exactly() -> void:
	check_true(_begin(), "the fixture city starts")
	var blueprint := BC64Fixtures.legacy_shell()
	check_true(blueprint != null, "the legacy fixture asset loads")
	if blueprint == null:
		_end()
		return

	var start_balance := EconomyManager.get_balance_cents()
	var command := _prepare(_new_request(blueprint, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO))
	var quote := command.get_quote()
	check_true(bool(quote.get("ok", false)), "the sloped lot allows the shell: %s" % str(quote.get("reason", "")))
	check_true(bool(quote.get("can_apply", false)), "nothing needs acknowledging")
	check_eq(typeof(quote.get("charge_cents")), TYPE_INT, "the charge is an integer")
	check_eq(typeof(quote.get("grading_cents")), TYPE_INT, "grading is an integer")
	check_true(int(quote["grading_cents"]) > 0, "the slope bills real earthworks")
	check_eq(int(quote["construction_cents"]), blueprint.calculate_base_cost(),
		"construction is the blueprint price")
	check_eq(int(quote["charge_cents"]),
		int(quote["construction_cents"]) + int(quote["site_cents"]),
		"the charge is construction plus site work")
	check_eq(int(quote["site_cents"]),
		int(quote["grading_cents"]) + int(quote["demolition_cents"]) + int(quote["site_delta_cents"]),
		"site work is the sum of its parts")
	check_true(int(quote["charge_cents"]) > 0, "a new build always costs something")

	# Pure and deterministic: the same request quotes the same cents and writes
	# nothing, which is what makes the district preview safe per pointer move.
	var before_quote := _city_state()
	var again := LiveLotQuote.compute(_new_request(blueprint, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO))
	check_eq(int(again["charge_cents"]), int(quote["charge_cents"]), "the second quote is identical")
	check_eq(int(again["revision"]), int(quote["revision"]), "the proposal revision is identical")
	_assert_unchanged(before_quote, "quoting twice", "quote")

	var charge := int(quote["charge_cents"])
	check_true(CommandStack.commit(command), "the composite applies")
	check_eq(EconomyManager.get_balance_cents(), start_balance - charge,
		"exactly one charge, to the cent")
	check_eq(command.cost_cents, -charge, "the command records the signed charge")
	check_eq(CommandStack.get_undo_count(), 1, "one city undo entry")
	check_eq(CommandStack.get_redo_count(), 0, "nothing to redo")
	var building_id := command.get_building_id()
	var placed := _building_row(building_id)
	check_true(not placed.is_empty(), "the building exists")
	check_eq(str(placed.get("parcel_id", "")), String(BC64Fixtures.SLOPE_LOT_ID),
		"the building carries its lot")
	check_eq(_parcel_state(BC64Fixtures.SLOPE_LOT_ID)["protected"], [String(building_id)],
		"a manual placement protects its lot")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), start_balance,
		"undo refunds the exact cents, with no rounding")
	check_true(_registry.get_instance(building_id) == null, "undo removes the shell")
	check_eq(int(_parcel_state(BC64Fixtures.SLOPE_LOT_ID)["protected"].size()), 0,
		"undo releases the protection")
	check_eq(CommandStack.get_undo_count(), 0, "history moved back")
	check_eq(CommandStack.get_redo_count(), 1, "the redo entry stays")

	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(EconomyManager.get_balance_cents(), start_balance - charge,
		"redo charges the saved amount, not a recomputed one")
	check_true(_registry.get_instance(building_id) != null, "redo restores the same id")
	_end()


# =============================================================================
# 2. Negative refunds: a cheaper revision pays nothing back
# =============================================================================


func test_a_cheaper_revision_never_produces_a_negative_refund() -> void:
	check_true(_begin(), "the fixture city starts")
	var dear := BC64Fixtures.legacy_shell()
	dear.roof_type = BuildingBlueprint.RoofType.PARAPET
	check_true(dear.validate(), "the parapet variant is valid")
	var build := _build(dear, BC64Fixtures.FREE_LOT_ID, Vector2(57.0, 57.0))
	check_true(build != null, "the dear shell builds")
	if build == null:
		_end()
		return
	var building_id := build.get_building_id()
	var balance := EconomyManager.get_balance_cents()
	var old_signature: int = int(_building_row(building_id)["signature"])

	var cheap := BC64Fixtures.legacy_shell()
	var revision := _prepare(
		_revision_request(cheap, building_id, BC64Fixtures.FREE_LOT_ID)
	)
	var quote := revision.get_quote()
	check_true(bool(quote.get("ok", false)), "the cheaper revision is allowed")
	check_eq(int(quote["construction_cents"]), 0, "a lower shell charges no construction")
	check_eq(int(quote["charge_cents"]), 0, "and no refund is issued")
	check_true(int(quote["retained_cents"]) > 0, "the retained value is published")
	for item in quote["items"] as Array:
		check_true(int((item as Dictionary)["cents"]) >= 0, "no quote line is negative")
	check_true(int(quote["site_delta_cents"]) >= 0, "no site delta is negative")

	check_true(CommandStack.commit(revision), "a zero-charge revision still commits")
	check_eq(EconomyManager.get_balance_cents(), balance, "the treasury does not grow")
	check_eq(int(_building_row(building_id)["signature"]), cheap.get_signature(),
		"the cheaper shell is the placed one")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance, "a zero refund is exactly zero")
	check_eq(int(_building_row(building_id)["signature"]), int(old_signature),
		"undo restores the dear shell")
	_end()


# =============================================================================
# 3. Protected parcel: growth, save and load
# =============================================================================


func _growth_candidate(template_id: StringName, variant_id: StringName) -> Dictionary:
	return {
		"key": DistrictBuildingGrowthPolicy.design_key(template_id, variant_id, &""),
		"template_id": template_id,
		"variant_id": variant_id,
		"family": template_id,
		"use_tag": &"residential",
		"height_m": 8.0,
		"footprint": PackedVector2Array([
			Vector2(-3.0, -3.0), Vector2(3.0, -3.0), Vector2(3.0, 3.0), Vector2(-3.0, 3.0),
		]),
	}


func _growth_step(plan: Dictionary, parcel_id: StringName) -> Dictionary:
	for raw in plan.get("steps", []) as Array:
		var step: Dictionary = raw
		if StringName(str(step.get("parcel_id", ""))) == parcel_id:
			return step
	return {}


func test_a_protected_parcel_blocks_growth_and_survives_save_and_load() -> void:
	check_true(_begin(), "the fixture city starts")
	var legacy_lot := _parcels.get_parcel(BC64Fixtures.LEGACY_LOT_ID)
	check_true(legacy_lot != null, "the protected fixture parcel exists")
	check_true(legacy_lot.is_locked(), "the fixture parcel is locked by its manual building")
	check_true(legacy_lot.get_protected_building_ids().has(BC64Fixtures.LEGACY_BUILDING_ID),
		"the legacy shell is the protected id")
	check_true(_registry.get_instance(BC64Fixtures.LEGACY_BUILDING_ID) != null,
		"the protected shell is in the registry")

	var pool := DistrictBuildingPool.new()
	var added := pool.add_entry(&"fixture_bc64_growth")
	check_true(bool(added.get("ok", false)), "a growth pool entry is accepted")
	var candidate := _growth_candidate(&"fixture_bc64_growth", &"var_1")
	var plan := DistrictBuildingGrowthPolicy.plan(pool, _parcels.get_parcels(), {
		"seed": 4242,
		"candidates": [candidate],
		"rules": {"setback_m": 0.0},
	})
	var protected_step := _growth_step(plan, BC64Fixtures.LEGACY_LOT_ID)
	check_eq(str(protected_step.get("reason", "")),
		String(DistrictBuildingGrowthPolicy.REASON_PROTECTED),
		"strict growth refuses the protected parcel")
	check_eq(int(protected_step.get("ranked", -1)), 0, "it is refused before any candidate ranks")
	check_true(int(plan.get("chosen", 0)) > 0, "the free parcels still take a design")
	for raw in plan.get("steps", []) as Array:
		var step: Dictionary = raw
		if str(step.get("reason", "")) == String(DistrictBuildingGrowthPolicy.REASON_CHOSEN):
			check_ne(StringName(str(step.get("parcel_id", ""))), BC64Fixtures.LEGACY_LOT_ID,
				"no chosen step is the protected parcel")

	# Save the whole city through the real facade, then load it back over a
	# deliberately disturbed district.
	var slot := _slot("protected")
	check_eq(EconomyManager.get_balance_cents(), EconomyManager.STARTING_BALANCE_CENTS,
		"the saved treasury is the starting one")
	check_eq(SaveService.save_slot(slot), OK, "the protected city saves")
	var legacy_row := _registry.get_instance(BC64Fixtures.LEGACY_BUILDING_ID)
	check_true(legacy_row != null, "the legacy shell is still there before the load")
	var legacy_transform := legacy_row.transform
	check_true(_parcels.release_building(BC64Fixtures.LEGACY_LOT_ID, BC64Fixtures.LEGACY_BUILDING_ID),
		"the live district is disturbed before the load")
	check_false(_parcels.get_parcel(BC64Fixtures.LEGACY_LOT_ID).is_locked(),
		"the disturbance released the lock")

	check_eq(SaveService.load_slot(slot), OK, "the protected city loads")
	var restored := _parcels.get_parcel(BC64Fixtures.LEGACY_LOT_ID)
	check_true(restored != null, "the protected parcel is restored")
	check_true(restored.is_locked(), "the lock survives save/load")
	check_true(restored.get_protected_building_ids().has(BC64Fixtures.LEGACY_BUILDING_ID),
		"the protection survives save/load")
	check_true(restored.get_building_ids().has(BC64Fixtures.LEGACY_BUILDING_ID),
		"the association survives save/load")
	var restored_building := _registry.get_instance(BC64Fixtures.LEGACY_BUILDING_ID)
	check_true(restored_building != null, "the legacy shell is restored")
	if restored_building != null:
		check_eq(restored_building.transform, legacy_transform, "its transform is restored")
		check_false(restored_building.blueprint.has_authoring(),
			"the legacy shell is still legacy after a save/load")
	check_eq(int(_parcel_state(BC64Fixtures.LEGACY_LOT_ID)["protected"].size()), 1,
		"the restored lot protects exactly one shell")

	var after_load := DistrictBuildingGrowthPolicy.plan(pool, _parcels.get_parcels(), {
		"seed": 4242,
		"candidates": [candidate],
		"rules": {"setback_m": 0.0},
	})
	check_eq(str(_growth_step(after_load, BC64Fixtures.LEGACY_LOT_ID).get("reason", "")),
		String(DistrictBuildingGrowthPolicy.REASON_PROTECTED),
		"growth still refuses the parcel after a load")
	SaveSlots.delete_slot(slot)
	_end()


# =============================================================================
# 4. Legacy fixture asset: shape preserved, never upgraded in place
# =============================================================================


func test_the_legacy_fixture_asset_keeps_its_wave_one_shape() -> void:
	check_true(_begin(), "the fixture city starts")
	var asset := BC64Fixtures.legacy_shell()
	check_true(asset != null, "legacy_shell_v1.tres loads and is save_version 1")
	if asset == null:
		_end()
		return
	check_eq(asset.save_version, 1, "the asset is a Wave 1 save")
	check_false(asset.has_authoring(), "it has no authoring block")
	check_eq(asset.authoring.size(), 0, "the authoring dictionary stays empty")
	check_eq(asset.storeys(), 2, "two storeys are stored")
	check_eq(asset.floors[0].walls.size(), 4, "floor 0 is a four-wall box")
	check_eq(asset.floors[1].walls.size(), 4, "floor 1 is a four-wall box")
	check_almost(asset.total_height(), 6.4, 0.001, "the height is preserved")
	check_eq(asset.opening_count("door"), 1, "one door is preserved")
	check_eq(asset.opening_count("window"), 6, "six windows are preserved")
	check_almost(asset.footprint_area(), 80.0, 0.01, "the 10 x 8 footprint is preserved")

	# It still prices, places and reopens as a legacy shell.
	var twin := BC64Fixtures.legacy_shell()
	check_eq(asset.calculate_base_cost(), twin.calculate_base_cost(),
		"two loads of the asset price identically")
	var command := _build(asset, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO)
	check_true(command != null, "the legacy shell places without an upgrade")
	if command != null:
		var placed_id := command.get_building_id()
		var placed := _registry.get_instance(placed_id)
		check_false(placed.blueprint.has_authoring(), "placement invents no authoring")
		check_eq(placed.blueprint.save_version, 1,
			"placement does not rewrite the asset version")
		check_true(CommandStack.undo(), "the legacy build undoes")
	var reopened_blueprint := BuildingBlueprint.from_dict(asset.to_dict())
	check_true(reopened_blueprint != null, "the legacy blueprint reopens from primitives")
	if reopened_blueprint != null:
		check_eq(reopened_blueprint.save_version, 1, "the reopened blueprint is still version 1")
		check_false(reopened_blueprint.has_authoring(), "the reopened blueprint has no authoring")
		check_eq(reopened_blueprint.calculate_base_cost(), asset.calculate_base_cost(),
			"the reopened blueprint prices identically")
	var probe_instance := BuildingInstance.new()
	probe_instance.id = &"bld_bc64_legacy_round_trip"
	probe_instance.blueprint = asset
	probe_instance.blueprint_id = asset.id
	probe_instance.transform = Transform3D(Basis.IDENTITY, Vector3(4.0, 0.0, 4.0))
	var instance_row := probe_instance.to_dict()
	instance_row.erase("parcel_id")
	instance_row.erase("revision")
	var reopened_instance := BuildingInstance.from_dict(instance_row)
	check_true(reopened_instance != null, "an old instance row reopens")
	if reopened_instance != null:
		check_eq(reopened_instance.parcel_id, &"", "the missing lot defaults to empty")
		check_eq(reopened_instance.revision, 0, "the missing revision defaults to zero")
		check_false(reopened_instance.blueprint.has_authoring(),
			"the reopened instance is still a legacy shell")

	# A legacy shell is not a template: the library refuses rather than inventing
	# an authoring record it does not have.
	var captured := TemplateLibrary.capture(asset, "Legacy")
	check_false(bool(captured.get("ok", false)), "a legacy shell cannot become a template")
	check_eq(StringName(str(captured.get("reason_code", ""))), &"template_no_authoring",
		"the refusal names the missing authoring")
	var resolved := TemplateLibrary.resolve_blueprint(asset)
	check_false(bool(resolved.get("ok", false)), "a legacy shell does not resolve as a template")
	check_eq(StringName(str(resolved.get("reason_code", ""))), &"template_missing",
		"the resolver names the missing template")
	_end()


# =============================================================================
# 5. Linked tower fixture through a city command
# =============================================================================


func test_the_linked_tower_fixture_applies_as_one_shell_and_undoes() -> void:
	check_true(_begin(), "the fixture city starts")
	var tower := BC64Fixtures.linked_tower()
	check_true(tower != null, "linked_tower_v2.tres loads")
	if tower == null:
		_end()
		return
	check_eq(tower.save_version, 2, "the tower is a current save")
	check_true(tower.has_authoring(), "the tower has authored stories")
	check_eq(tower.storeys(), 4, "four storeys are stored")
	check_almost(tower.total_height(), 11.2, 0.01, "the stored height is 4 x 2.8 m")
	check_almost(tower.floor_base_y(3), 8.4, 0.001,
		"the top storey sits on the cumulative height")
	check_eq(tower.compute_footprint_polygon().size(), 4, "one 12 x 8 outline")
	check_almost(tower.footprint_area(), 96.0, 0.01, "the tower is a 96 m2 shell")

	var stories: Array = tower.authoring.get("stories", [])
	check_eq(stories.size(), 4, "the authoring block stores every storey")
	var stack_id := str((stories[0] as Dictionary).get("stack_id", ""))
	check_false(stack_id.is_empty(), "the lowest storey names its stack")
	for index in range(1, stories.size()):
		check_eq(str((stories[index] as Dictionary).get("stack_id", "")), stack_id,
			"storey %d is linked to the same stack" % index)

	var balance := EconomyManager.get_balance_cents()
	var command := _prepare(
		_new_request(tower, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO)
	)
	var quote := command.get_quote()
	check_true(bool(quote.get("ok", false)),
		"the linked tower is allowed on the sloped lot: %s" % str(quote.get("reason", "")))
	check_true(int(quote["charge_cents"]) > int(tower.calculate_base_cost()),
		"the charge adds the sloped site work to the shell")
	check_true(CommandStack.commit(command), "the tower commits as one command")
	var building_id := command.get_building_id()
	var placed := _registry.get_instance(building_id)
	check_true(placed != null, "one tower instance exists")
	if placed != null:
		check_eq(placed.blueprint.storeys(), 4, "the placed tower keeps every storey")
		check_true(placed.blueprint.has_authoring(), "the placed tower keeps its authoring")
		check_eq(str(placed.blueprint.authoring.get("stories", [])[3].get("stack_id", "")), stack_id,
			"the placed tower keeps its linked stack")
	check_eq(_parcel_state(BC64Fixtures.SLOPE_LOT_ID)["ids"], [String(building_id)],
		"the lot owns the tower")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds the tower charge")
	check_true(_registry.get_instance(building_id) == null, "undo removes the tower")
	check_true(_registry.get_instance(BC64Fixtures.LEGACY_BUILDING_ID) != null,
		"the unrelated protected shell is untouched")
	check_true(CommandStack.redo(), "redo succeeds")
	check_true(_registry.get_instance(building_id) != null, "redo restores the tower id")
	check_eq(_parcel_state(BC64Fixtures.SLOPE_LOT_ID)["protected"], [String(building_id)],
		"redo restores the protection")
	_end()


# =============================================================================
# 6. Curb connection inside the composite transaction
# =============================================================================


func test_a_curb_connection_is_priced_in_the_lot_transaction_and_undoes_as_a_delta() -> void:
	check_true(_begin(), "the fixture city starts")
	var segment := _setup_street()
	check_true(segment != null, "the fixture street builds")
	if segment == null:
		_end()
		return
	var fixture := BC64Fixtures.curb_fixture()
	var other := _curb_adapter(segment, float(fixture["other_s"]),
		StringName(fixture["other_plan_id"]))
	check_true(other.is_ready(), "the neighbour driveway stages")
	check_true(other.apply(), "the neighbour driveway is cut first")
	check_eq(RoadService.get_curb_plan_count(), 1, "one curb exists before the build")

	var curb := _curb_adapter(segment, float(fixture["s"]), StringName(fixture["plan_id"]))
	check_true(curb.is_ready(), "the new driveway stages: %s" % curb.get_reason())
	var curb_cents := int(curb.get_quote()["total_cents"])
	check_true(curb_cents > 0, "the curb cut costs integer cents")

	var blueprint := BC64Fixtures.legacy_shell()
	var request := _new_request(blueprint, BC64Fixtures.FREE_LOT_ID, Vector2(57.0, 57.0))
	request["site_plan"] = curb
	var command := _prepare(request)
	var quote := command.get_quote()
	check_true(bool(quote.get("ok", false)),
		"the lot edit with a driveway is allowed: %s" % str(quote.get("reason", "")))
	check_eq(int(quote["site_delta_cents"]), curb_cents, "the curb quote is the transaction delta")
	check_eq(int(quote["charge_cents"]),
		int(quote["construction_cents"]) + int(quote["grading_cents"]) + curb_cents,
		"the charge includes the curb cut exactly once")
	var balance := EconomyManager.get_balance_cents()

	check_true(CommandStack.commit(command),
		"the build and the curb commit together: %s" % _last_toast())
	check_eq(RoadService.get_curb_plan_count(), 2, "both driveways exist")
	check_true(RoadService.has_curb_plan(StringName(fixture["plan_id"])), "our curb exists")
	check_true(RoadService.has_curb_plan(StringName(fixture["other_plan_id"])),
		"the neighbour curb still exists")
	check_eq(EconomyManager.get_balance_cents(), balance - int(quote["charge_cents"]),
		"the treasury moved by the full quote")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds the shell and the curb")
	check_false(RoadService.has_curb_plan(StringName(fixture["plan_id"])), "our curb is removed")
	check_true(RoadService.has_curb_plan(StringName(fixture["other_plan_id"])),
		"the neighbour curb survives the undo")
	check_eq(RoadService.get_curb_plan_count(), 1, "one curb remains")

	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(RoadService.get_curb_plan_count(), 2, "redo restores only our curb")
	check_eq(EconomyManager.get_balance_cents(), balance - int(quote["charge_cents"]),
		"redo charges the saved amount")
	check_true(CommandStack.undo(), "the second undo succeeds")
	check_eq(RoadService.get_curb_plan_count(), 1, "the second undo is a clean delta")
	_end()


# =============================================================================
# 7. A failed apply leaves no observable city mutation
# =============================================================================


func test_a_failed_apply_changes_no_observable_city_state() -> void:
	check_true(_begin(), "the fixture city starts")
	var segment := _setup_street()
	check_true(segment != null, "the fixture street builds")
	if segment == null:
		_end()
		return
	var blueprint := BC64Fixtures.legacy_shell()
	var build := _build(blueprint, BC64Fixtures.FREE_LOT_ID, Vector2(57.0, 57.0))
	check_true(build != null, "the baseline shell builds")
	if build == null:
		_end()
		return
	var building_id := build.get_building_id()

	var fixture := BC64Fixtures.curb_fixture()
	var curb := _curb_adapter(segment, float(fixture["s"]), StringName(fixture["plan_id"]))
	check_true(curb.is_ready(), "the revision's driveway stages")
	var building_revision_before := int(_registry.get_instance(building_id).revision)
	var registry_revision_before := _registry.get_revision()
	var lot_revision_before := _parcels.get_parcel_revision(BC64Fixtures.FREE_LOT_ID)
	var request := _revision_request(
		BC64Fixtures.legacy_shell(), building_id, BC64Fixtures.FREE_LOT_ID,
		{
			"site_plan": curb,
			"boundary": {
				"polygon": _rect(38.0, 38.0, 38.0, 38.0),
				"kind": ParcelBoundaryEdit.KIND_SET,
			},
			"expected_building_revision": building_revision_before,
			"expected_parcel_revision": lot_revision_before,
		}
	)
	var command := _prepare(request)
	command.fault_injection = ApplyLotEditCommand.FAULT_PARCEL
	check_true(bool(command.get_quote().get("can_apply", false)),
		"the staged revision is legal before the injected failure: %s" % str(command.get_quote().get("reason", "")))

	var before := _city_state()
	var calls_before := _terrain.call_snapshot()
	check_false(CommandStack.commit(command), "the injected parcel failure refuses the edit")

	_assert_unchanged(before, "a failed apply", "after the rollback")
	check_eq(CommandStack.get_undo_count(), int(before["undo"]), "history is unchanged")
	check_eq(CommandStack.get_redo_count(), int(before["redo"]), "the redo side is unchanged")
	check_eq(_parcel_events.size(), int(before["parcel_events"]),
		"no parcel_changed escaped the failed apply")
	var calls_after := _terrain.call_snapshot()
	check_eq(int(calls_after["applied"]), int(calls_before["applied"]) + 1,
		"the pad was cut before the failure")
	check_eq(int(calls_after["undone"]), int(calls_before["undone"]) + 1,
		"and the rollback restored it")
	check_eq(RoadService.get_curb_plan_count(), 0, "the curb was reverted")
	check_true(_toast_contains("lot"), "the failure names the lot")
	# BC6.4-G1: a failed swap restores the shell and both edit counters exactly, so
	# the identical retry with its original expected revisions is not stale.
	check_eq(int(_registry.get_instance(building_id).revision), building_revision_before,
		"the rollback restores the building revision exactly")
	check_eq(_registry.get_revision(), registry_revision_before,
		"the rollback restores the registry revision exactly")
	check_eq(int(_registry.save_state().get("revision", -1)), registry_revision_before,
		"the saved registry revision is the pre-apply value")
	check_eq(_parcels.get_parcel_revision(BC64Fixtures.FREE_LOT_ID), lot_revision_before,
		"the rollback keeps the lot revision")

	var retry := _prepare(request.duplicate(true))
	check_false(bool(retry.get_quote().get("stale", false)),
		"a retry with the original expected revisions is not stale")
	check_true(bool(retry.get_quote().get("can_apply", false)),
		"the original quote can apply again: %s" % str(retry.get_quote().get("reason", "")))
	check_true(CommandStack.commit(retry), "the clean retry commits")
	check_eq(RoadService.get_curb_plan_count(), 1, "the retry cuts the curb")
	check_true(CommandStack.undo(), "the retry undoes")
	check_eq(EconomyManager.get_balance_cents(), int(before["balance"]), "the retry refund is whole")
	# Undo keeps its new counters on purpose: a quote stamped before the edit must
	# not apply over the edit the player just undid.
	var after_undo := _prepare(request.duplicate(true))
	check_true(bool(after_undo.get_quote().get("stale", false)),
		"a successful undo still invalidates the original quote")
	check_false(CommandStack.commit(after_undo), "and that quote is refused")
	# A true external lot edit stays stale, even with a fresh building stamp.
	_parcels.touch(BC64Fixtures.FREE_LOT_ID)
	var external := request.duplicate(true)
	external["expected_building_revision"] = int(_registry.get_instance(building_id).revision)
	var stale_external := _prepare(external)
	check_true(bool(stale_external.get_quote().get("stale", false)),
		"an external lot edit is still stale")
	check_false(CommandStack.commit(stale_external), "and the external-edit quote is refused")
	_end()


# =============================================================================
# 8. No-op and stale transactions
# =============================================================================


func test_a_noop_revision_is_refused_without_history_or_mutation() -> void:
	check_true(_begin(), "the fixture city starts")
	var blueprint := BC64Fixtures.legacy_shell()
	var build := _build(blueprint, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO)
	check_true(build != null, "the baseline shell builds")
	if build == null:
		_end()
		return
	var building_id := build.get_building_id()
	var placed_signature := int(_building_row(building_id)["signature"])
	var before := _city_state()

	var noop := _prepare(_revision_request(
		BC64Fixtures.legacy_shell(), building_id, BC64Fixtures.SLOPE_LOT_ID
	))
	check_true(noop.is_noop(), "the identical proposal is a no-op")
	check_eq(int(noop.get_quote()["charge_cents"]), 0, "and costs nothing")
	check_false(CommandStack.commit(noop), "the no-op is refused")
	_assert_unchanged(before, "a no-op", "noop")
	check_eq(int(_building_row(building_id)["signature"]), placed_signature,
		"the live shell is untouched")
	check_true(_toast_contains("Nothing changed"), "the refusal explains itself")
	_end()


func test_a_stale_quote_is_refused_before_any_mutation() -> void:
	check_true(_begin(), "the fixture city starts")
	var blueprint := BC64Fixtures.legacy_shell()
	var build := _build(blueprint, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO)
	check_true(build != null, "the baseline shell builds")
	if build == null:
		_end()
		return
	var building_id := build.get_building_id()
	var taller := BC64Fixtures.legacy_shell()
	taller.roof_type = BuildingBlueprint.RoofType.PARAPET
	var staged := _prepare(_revision_request(
		taller, building_id, BC64Fixtures.SLOPE_LOT_ID
	))
	check_false(staged.is_noop(), "the staged proposal is a real edit")

	check_true(_parcels.apply_boundary_polygon(
		BC64Fixtures.SLOPE_LOT_ID, _rect(-18.0, -18.0, 36.0, 36.0)
	), "the lot is redrawn after staging")
	var before := _city_state()
	check_false(CommandStack.commit(staged), "the stale quote is refused")
	_assert_unchanged(before, "a stale quote", "stale")
	check_true(_toast_contains("apply again"), "the refusal asks for a fresh quote")
	_end()


func test_a_legal_quote_uses_the_lots_own_revision_in_a_multi_lot_district() -> void:
	check_true(_begin(), "the multi-lot fixture city starts")
	var lot_revision := _parcels.get_parcel_revision(BC64Fixtures.SLOPE_LOT_ID)
	var manager_revision := _parcels.get_revision()
	check_true(int(manager_revision) > lot_revision,
		"the district counter is ahead of one lot counter")
	var request := _new_request(
		BC64Fixtures.legacy_shell(), BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO
	)
	request["expected_parcel_revision"] = lot_revision
	var command := _prepare(request)
	var quote := command.get_quote()
	check_true(bool(quote.get("ok", false)),
		"the two-lot quote is legal: %s" % str(quote.get("reason", "")))
	check_false(bool(quote.get("stale", false)),
		"the lot's own revision is not stale against the district counter")
	check_true(bool(quote.get("can_apply", false)), "the two-lot quote can apply")
	check_eq(int(quote.get("lot_revision", -1)), lot_revision,
		"the quote records the lot revision")
	var policy: Dictionary = quote.get("policy", {})
	check_eq(int(policy.get("parcel_revision", -1)), lot_revision,
		"the gate compares the lot revision, not the district counter")
	check_true(CommandStack.commit(command), "the two-lot quote commits: %s" % _last_toast())
	check_true(CommandStack.undo(), "and it undoes")
	# The fix must not accept an old stamp: a real lot edit stays stale.
	_parcels.touch(BC64Fixtures.SLOPE_LOT_ID)
	var stale := _prepare(request.duplicate(true))
	check_true(bool(stale.get_quote().get("stale", false)),
		"a real lot change is still stale")
	check_false(CommandStack.commit(stale), "and the stale quote is refused")
	_end()


func test_authored_hardscape_must_stay_inside_the_lot() -> void:
	check_true(_begin(), "the authored-hardscape city starts")
	EconomyManager.set_balance_cents(300_000_000)
	var tight := _add_lot(
		&"lot_bc64_tight_ui", _rect(120.0, 20.0, 24.0, 24.0), ZoneParcel.Zone.COMMERCIAL
	)
	var roomy := _add_lot(
		&"lot_bc64_roomy_ui", _rect(40.0, -60.0, 40.0, 40.0), ZoneParcel.Zone.COMMERCIAL
	)
	check_true(tight != null, "the 24 x 24 commercial lot is added")
	check_true(roomy != null, "the 40 x 40 commercial lot is added")
	if tight == null or roomy == null:
		_end()
		return
	var resolved := BlueprintLibrary.resolve_template(
		&"tmpl_corner_storefront", &"var_store_render", &"cw_store_brick"
	)
	var blueprint: BuildingBlueprint = resolved.get("blueprint", null)
	check_true(blueprint != null, "the stock corner storefront resolves")
	if blueprint == null:
		_end()
		return

	# The real stock driveway leaves the 24 x 24 lot on both sides: proof the case
	# under test is the authored hardscape, not the shell (which fits).
	var escaped := false
	var lot_polygon := tight.get_polygon()
	for site in BuildingPlacer.world_site_polygons(
		blueprint, Transform3D(Basis.IDENTITY, Vector3(132.0, 0.0, 32.0))
	):
		for point in site:
			if not Geom2D.point_in_polygon(point, lot_polygon):
				escaped = true
	check_true(escaped, "the real storefront hardscape leaves the 24 x 24 lot")

	var buildings_before := _registry.get_count()
	var balance := EconomyManager.get_balance_cents()
	var tight_command := _prepare(_new_request(blueprint, tight.id, tight.get_centroid()))
	var tight_quote := tight_command.get_quote()
	check_false(bool(tight_quote.get("ok", false)), "the tight-lot quote is refused")
	check_false(bool(tight_quote.get("can_apply", false)), "and cannot apply")
	check_eq(StringName(str(tight_quote.get("reason_id", &""))), LiveLotQuote.CODE_HARDSCAPE_FIT,
		"the refusal is the authored-hardscape rule")
	check_eq(str(tight_quote.get("reason", "")), "The hardscape does not fit inside the lot.",
		"the refusal uses the product rule's words")
	check_false(CommandStack.commit(tight_command), "the tight-lot command is refused")
	check_eq(EconomyManager.get_balance_cents(), balance, "the refusal spends nothing")
	check_eq(_registry.get_count(), buildings_before, "the refusal builds nothing")

	# The same shell on a lot that holds its hardscape stays a valid connection.
	var roomy_command := _prepare(_new_request(blueprint, roomy.id, roomy.get_centroid()))
	var roomy_quote := roomy_command.get_quote()
	check_true(bool(roomy_quote.get("ok", false)),
		"the same storefront fits a 40 x 40 lot: %s" % str(roomy_quote.get("reason", "")))
	check_true(bool(roomy_quote.get("can_apply", false)), "the 40 x 40 quote can apply")
	check_true(CommandStack.commit(roomy_command), "the 40 x 40 storefront builds")
	var live := _registry.get_instance(roomy_command.get_building_id())
	check_true(live != null, "the storefront is registered")
	if live != null:
		for site in BuildingPlacer.world_site_polygons(live.blueprint, live.transform):
			var inside := true
			for point in site:
				if not Geom2D.point_in_polygon(point, roomy.get_polygon()):
					inside = false
			check_true(inside, "every authored hardscape vertex is inside the built lot")

	# The ordinary placer without a lot gate keeps its old behaviour.
	var ordinary := BuildingPlacer.new(_registry, _terrain, null, _parcels).compute(
		blueprint, Vector2(132.0, 32.0), 0.0, false, false, &"", {}
	)
	check_true(bool(ordinary.get("valid", false)),
		"the ordinary placer without a lot gate keeps its behaviour")

	# Independent hand-computed lane points: (centroid.x - 13, centroid.y - 2) is
	# the authored lane corner, outside the 24 m lot and inside the 40 m one.
	check_true(Geom2D.point_in_polygon(Vector2(47.0, -42.0), roomy.get_polygon()),
		"a hand-computed stock lane corner is inside the 40 x 40 lot")
	check_false(Geom2D.point_in_polygon(Vector2(119.0, 30.0), tight.get_polygon()),
		"a hand-computed stock lane corner is outside the 24 x 24 lot")

	# A boundary shrink is the site the edit will leave: the same hardscape must fit
	# the final outline, not only the live 40 x 40 lot.
	var shrink := _add_lot(
		&"lot_bc64_shrink_ui", _rect(0.0, 30.0, 40.0, 40.0), ZoneParcel.Zone.COMMERCIAL
	)
	check_true(shrink != null, "the shrink lot is added")
	if shrink != null:
		var shrink_request := _new_request(blueprint, shrink.id, shrink.get_centroid())
		shrink_request["boundary"] = {
			"polygon": _rect(8.0, 38.0, 24.0, 24.0),
			"kind": ParcelBoundaryEdit.KIND_SET,
		}
		var shrink_quote := _prepare(shrink_request).get_quote()
		check_false((shrink_quote.get("boundary", {}) as Dictionary).is_empty(),
			"the shrink stages a boundary")
		check_false(bool(shrink_quote.get("ok", false)),
			"the authored hardscape cannot escape the shrunk lot")
		check_eq(StringName(str(shrink_quote.get("reason_id", &""))),
			LiveLotQuote.CODE_HARDSCAPE_FIT,
			"the shrink refusal is the authored-hardscape rule")
	_end()


func test_an_early_substep_failure_restores_the_staged_transform() -> void:
	check_true(_begin(), "the early-failure city starts")
	var build := _build(
		BC64Fixtures.legacy_shell(), BC64Fixtures.FREE_LOT_ID, Vector2(57.0, 57.0)
	)
	check_true(build != null, "the baseline shell builds")
	if build == null:
		_end()
		return
	var building_id := build.get_building_id()
	var live := _registry.get_instance(building_id)
	var transform_before := live.transform
	var revision_before := live.revision
	var registry_revision_before := _registry.get_revision()
	var lot_revision_before := _parcels.get_parcel_revision(BC64Fixtures.FREE_LOT_ID)
	var move := _prepare(_request(LiveLotQuote.KIND_RELOCATE, {
		"building_id": building_id,
		"parcel_id": BC64Fixtures.FREE_LOT_ID,
		"from_parcel_id": BC64Fixtures.FREE_LOT_ID,
		"transform": Transform3D(Basis.IDENTITY, Vector3(62.0, 0.0, 62.0)),
		"expected_building_revision": revision_before,
		"expected_parcel_revision": lot_revision_before,
		"site_plan": StubSitePlan.new(),
	}))
	check_true(bool(move.get_quote().get("can_apply", false)),
		"the move stages before the injected site failure: %s" % str(move.get_quote().get("reason", "")))
	move.fault_injection = ApplyLotEditCommand.FAULT_SITE
	check_false(CommandStack.commit(move), "the early site failure refuses the move")
	check_eq(_registry.get_instance(building_id).transform, transform_before,
		"the live record is back at its old place")
	check_eq(_registry.get_instance(building_id).revision, revision_before,
		"the building revision is exact")
	check_eq(_registry.get_revision(), registry_revision_before,
		"the registry revision is exact")
	check_eq(_parcels.get_parcel_revision(BC64Fixtures.FREE_LOT_ID), lot_revision_before,
		"the lot revision is exact")
	_end()


# =============================================================================
# 9. Disjoint building and parcel moves
# =============================================================================


func test_a_building_move_and_a_parcel_edit_stay_independent() -> void:
	check_true(_begin(), "the fixture city starts")
	# Two shells on one lot edit each: the starting treasury is meant for one.
	EconomyManager.set_balance_cents(300_000_000)
	var legacy := BC64Fixtures.legacy_shell()
	var tower := BC64Fixtures.linked_tower()
	var first := _build(legacy, BC64Fixtures.FREE_LOT_ID, Vector2(57.0, 57.0))
	var second := _build(tower, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO)
	check_true(first != null, "the shell on the free lot builds")
	check_true(second != null, "the tower on the slope lot builds")
	if first == null or second == null:
		_end()
		return
	var shell_id := first.get_building_id()
	var tower_id := second.get_building_id()

	var move_request := _request(LiveLotQuote.KIND_RELOCATE, {
		"building_id": tower_id,
		"parcel_id": BC64Fixtures.EAST_LOT_ID,
		"from_parcel_id": BC64Fixtures.SLOPE_LOT_ID,
		"transform": Transform3D(Basis.IDENTITY, Vector3(107.0, 0.0, 0.0)),
	})
	var move := _prepare(move_request)
	check_true(bool(move.get_quote().get("ok", false)),
		"the tower can move east: %s" % str(move.get_quote().get("reason", "")))
	check_true(CommandStack.commit(move), "the tower moves")
	var tower_row := _building_row(tower_id)
	check_almost(float((tower_row["transform"] as Transform3D).origin.x), 107.0, 0.01,
		"the tower moved")
	check_eq(str(tower_row["parcel_id"]), String(BC64Fixtures.EAST_LOT_ID),
		"the tower belongs to the east lot")
	check_eq(int(_parcel_state(BC64Fixtures.SLOPE_LOT_ID)["ids"].size()), 0,
		"the old lot released it")
	check_eq(_parcel_state(BC64Fixtures.EAST_LOT_ID)["protected"], [String(tower_id)],
		"the east lot protects it")
	var shell_before := _building_row(shell_id)
	var east_before := _parcel_state(BC64Fixtures.EAST_LOT_ID)
	var tower_transform: Transform3D = tower_row["transform"] as Transform3D

	# A parcel edit on the other lot, staged as a boundary-only revision.
	var boundary := _prepare(_revision_request(
		BC64Fixtures.legacy_shell(), shell_id, BC64Fixtures.FREE_LOT_ID,
		{
			"boundary": {
				"polygon": _rect(36.0, 36.0, 38.0, 38.0),
				"kind": ParcelBoundaryEdit.KIND_SET,
			},
		}
	))
	check_true(bool(boundary.get_quote().get("can_apply", false)),
		"the other lot's expansion is legal: %s" % str(boundary.get_quote().get("reason", "")))
	check_eq(int(boundary.get_quote()["charge_cents"]), 0,
		"an unchanged shell with a boundary change carries no construction")
	check_true(CommandStack.commit(boundary), "the other lot's boundary change commits")

	check_eq(_parcel_state(BC64Fixtures.FREE_LOT_ID)["polygon"], _rect(36.0, 36.0, 38.0, 38.0),
		"the edited lot has the new outline")
	var shell_after := _building_row(shell_id)
	check_eq(str(shell_after["signature"]), str(shell_before["signature"]),
		"the shell on the edited lot keeps its design")
	check_eq(shell_after["transform"], shell_before["transform"],
		"the shell on the edited lot keeps its transform")
	check_eq(str(shell_after["parcel_id"]), str(shell_before["parcel_id"]),
		"the shell on the edited lot keeps its association")
	check_eq(_building_row(tower_id)["transform"], tower_transform,
		"the building on the other lot did not move")
	check_eq(_parcel_state(BC64Fixtures.EAST_LOT_ID), east_before,
		"the other lot and its protection are untouched")

	check_true(CommandStack.undo(), "the boundary edit undoes")
	check_eq(_parcel_state(BC64Fixtures.FREE_LOT_ID)["polygon"], _rect(40.0, 40.0, 34.0, 34.0),
		"the outline is back")
	check_eq(_building_row(tower_id)["transform"], tower_transform,
		"undoing the parcel edit did not move the tower")
	check_eq(_parcel_state(BC64Fixtures.EAST_LOT_ID), east_before,
		"undoing the parcel edit did not change the tower's lot")
	_end()


# =============================================================================
# 10. Corrupt authoring payloads
# =============================================================================


func test_corrupt_authoring_payloads_are_refused_whole() -> void:
	check_true(_begin(false), "the harness starts without a city")
	var tower := BC64Fixtures.linked_tower()
	check_true(tower != null, "the linked tower loads")
	if tower == null:
		_end()
		return
	var row := tower.to_dict()

	var bad_version := row.duplicate(true)
	(bad_version["authoring"] as Dictionary)["version"] = 99
	check_true(BuildingBlueprint.from_dict(bad_version) == null,
		"an unknown authoring version refuses the whole blueprint")

	var bad_stories := row.duplicate(true)
	(bad_stories["authoring"] as Dictionary)["stories"] = "not-a-list"
	check_true(BuildingBlueprint.from_dict(bad_stories) == null,
		"a non-list story block refuses the whole blueprint")

	var empty_stories := row.duplicate(true)
	(empty_stories["authoring"] as Dictionary)["stories"] = []
	check_true(BuildingBlueprint.from_dict(empty_stories) == null,
		"an empty story block refuses the whole blueprint")

	var bad_instance := BuildingInstance.from_dict(bad_version)
	check_true(bad_instance == null, "a corrupt instance row refuses the whole instance")
	var probe := BuildingRegistry.new()
	check_eq(probe.load_state({"save_version": 1, "revision": 4, "instances": [bad_version]}), OK,
		"the registry survives a corrupt row")
	check_eq(probe.get_count(), 0, "and loads no half-built shell")
	probe.free()

	# A blueprint whose authoring is structurally fine but whose template record
	# is corrupt still loads as geometry; every template endpoint refuses it.
	var loaded_row := row.duplicate(true)
	(loaded_row["authoring"] as Dictionary)["template"] = {"version": 99, "template_id": "tmpl_bad"}
	var loaded := BuildingBlueprint.from_dict(loaded_row)
	check_true(loaded != null, "a broken template record does not destroy the shell")
	if loaded != null:
		check_true(loaded.has_authoring(), "the stories survive")
		check_true(TemplateLibrary.row_for(loaded).is_empty(), "browse refuses the corrupt record")
		var resolved := VariantResolver.resolve(loaded)
		check_false(bool(resolved.get("ok", false)), "resolve refuses the corrupt record")
		check_eq(StringName(str(resolved.get("reason_code", ""))), &"template_malformed",
			"with the malformed code")
		var saved := TemplateLibrary.save(loaded, loaded.authoring.get("template", {}))
		check_false(bool(saved.get("ok", false)), "save refuses the corrupt record")
		var summary := TemplateLibrary.summary(&"tmpl_bad")
		check_true(summary.is_empty(), "a corrupt record is not browsable by id")
	_end()


# =============================================================================
# 11. Variant isolation and the resolved selection through save/load
# =============================================================================


func test_variants_are_isolated_and_the_resolved_selection_survives_save_load() -> void:
	check_true(_begin(), "the fixture city starts")
	var doc := _save_template(_unique_blueprint_id("variants"))
	check_true(bool(doc.get("ok", false)),
		"the template saves through the library: %s" % str(doc.get("reason", "")))
	if not bool(doc.get("ok", false)):
		_end()
		return
	var template_id := StringName(str(doc["template_id"]))
	var variant_a := StringName(str(doc["variant_a"]))
	var variant_b := StringName(str(doc["variant_b"]))
	var colorway_a := StringName(str(doc["colorway_a"]))

	var resolved_a := TemplateLibrary.resolve(template_id, variant_a)
	var resolved_b := TemplateLibrary.resolve(template_id, variant_b, colorway_a)
	check_true(bool(resolved_a.get("ok", false)), "variant A resolves")
	check_true(bool(resolved_b.get("ok", false)), "variant B resolves with a colorway")
	if not bool(resolved_a.get("ok", false)) or not bool(resolved_b.get("ok", false)):
		_end()
		return
	check_eq(StringName(str(resolved_a["variant_id"])), variant_a, "A keeps its variant id")
	check_eq(StringName(str(resolved_b["variant_id"])), variant_b, "B keeps its variant id")
	check_eq(StringName(str(resolved_b["colorway_id"])), colorway_a, "B keeps its colorway id")
	check_ne(int(resolved_a["signature"]), int(resolved_b["signature"]),
		"two variants are different designs")
	check_ne(int(resolved_a["geometry_signature"]), int(resolved_b["geometry_signature"]),
		"their resolved roofs make different geometry")

	# Isolation: editing one resolved copy changes neither the library nor the
	# other variant's next resolve.
	var a_signature := int(resolved_a["signature"])
	var b_signature := int(resolved_b["signature"])
	var a_blueprint: BuildingBlueprint = resolved_a["blueprint"]
	a_blueprint.roof_type = BuildingBlueprint.RoofType.MANSARD
	var fresh_a := TemplateLibrary.resolve(template_id, variant_a)
	var fresh_b := TemplateLibrary.resolve(template_id, variant_b, colorway_a)
	check_eq(int(fresh_a["signature"]), a_signature, "editing a resolved copy does not change the library")
	check_eq(int(fresh_b["signature"]), b_signature, "editing A does not change B")
	check_ne(fresh_a["blueprint"], a_blueprint, "each resolve returns an independent copy")
	check_eq(int((TemplateLibrary.summary(template_id)["variants"] as Array).size()), 3,
		"three variants stay stored")

	# Persist the selected variant and colorway, then read it back from the file.
	var selected := TemplateLibrary.select(template_id, variant_b, colorway_a)
	check_true(bool(selected.get("ok", false)), "the selection is persisted")
	var summary := TemplateLibrary.summary(template_id)
	check_eq(StringName(str((summary["selected"] as Dictionary)["variant_id"])), variant_b,
		"the stored variant survives the write")
	check_eq(StringName(str((summary["selected"] as Dictionary)["colorway_id"])), colorway_a,
		"the stored colorway survives the write")
	var selection_only := TemplateLibrary.resolve(template_id)
	check_eq(StringName(str(selection_only["variant_id"])), variant_b,
		"an empty resolve uses the stored selection")
	check_eq(StringName(str(selection_only["colorway_id"])), colorway_a,
		"including its colorway")

	# Place the resolved B, then save and load the whole city.
	var build := _build(fresh_b["blueprint"] as BuildingBlueprint,
		BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO)
	check_true(build != null, "the resolved variant B builds")
	if build == null:
		_end()
		return
	var building_id := build.get_building_id()
	var placed := _registry.get_instance(building_id)
	check_eq(StringName(str((placed.blueprint.authoring["template"] as Dictionary)["selected"]["variant_id"])),
		variant_b, "the placed shell stamps its variant")
	var slot := _slot("selection")
	check_eq(SaveService.save_slot(slot), OK, "the city with a resolved selection saves")
	check_eq(SaveService.load_slot(slot), OK, "and loads")

	var restored := _registry.get_instance(building_id)
	check_true(restored != null, "the resolved shell is restored")
	if restored != null:
		var reopened := TemplateLibrary.resolve_blueprint(restored.blueprint)
		check_true(bool(reopened.get("ok", false)), "the restored shell resolves")
		check_eq(StringName(str(reopened["variant_id"])), variant_b,
			"the restored shell remembers its variant")
		check_eq(StringName(str(reopened["colorway_id"])), colorway_a,
			"the restored shell remembers its colorway")
		check_eq(int(reopened["signature"]), int(fresh_b["signature"]),
			"the restored shell is the same design")
		check_eq(int(reopened["geometry_signature"]), int(fresh_b["geometry_signature"]),
			"the restored shell is the same shape")
	SaveSlots.delete_slot(slot)
	_end()


# =============================================================================
# 12. Replay: the same inputs from the same baseline
# =============================================================================


## One complete scripted session: stage, apply, undo, redo, undo again, recording
## the observable city after each step.
func _replay_once() -> Dictionary:
	_begin()
	var tower := BC64Fixtures.linked_tower()
	var command := _prepare(_new_request(tower, BC64Fixtures.SLOPE_LOT_ID, Vector2.ZERO))
	var quote := command.get_quote()
	var baseline := _city_content()
	var applied := CommandStack.commit(command)
	var after_apply := _city_state()
	var building_id := command.get_building_id()
	var undone := CommandStack.undo()
	var after_undo := _city_state()
	var redone := CommandStack.redo()
	var after_redo := _city_state()
	var undone_again := CommandStack.undo()
	var after_final := _city_content()
	var result := {
		"quote": {
			"charge": int(quote.get("charge_cents", -1)),
			"construction": int(quote.get("construction_cents", -1)),
			"grading": int(quote.get("grading_cents", -1)),
			"site": int(quote.get("site_cents", -1)),
			"revision": int(quote.get("revision", -1)),
			"issue_revision": int(quote.get("issue_revision", -1)),
			"codes": canonical_value(quote.get("codes", [])),
		},
		"applied": applied,
		"undone": undone,
		"redone": redone,
		"undone_again": undone_again,
		"building_id": String(building_id),
		"baseline": canonical_value(baseline),
		"after_apply": canonical_value(after_apply),
		"after_undo": canonical_value(after_undo),
		"after_redo": canonical_value(after_redo),
		"after_final": canonical_value(after_final),
	}
	_end()
	return result


func test_the_same_inputs_replay_identically_through_a_full_undo_redo_round_trip() -> void:
	var ids := Ids.snapshot()
	var first := _replay_once()
	Ids.restore(ids)
	var second := _replay_once()

	check_true(bool(first["applied"]), "the first replay applies")
	check_true(bool(first["undone"]), "the first replay undoes")
	check_true(bool(first["redone"]), "the first replay redoes")
	check_true(bool(first["undone_again"]), "the first replay undoes the redo")
	check_eq(first["building_id"], second["building_id"], "both replays mint the same building id")
	check_eq(int((first["quote"] as Dictionary)["charge"]), int((second["quote"] as Dictionary)["charge"]),
		"both replays quote the same cents")
	check_eq(int((first["quote"] as Dictionary)["revision"]), int((second["quote"] as Dictionary)["revision"]),
		"both replays quote the same proposal revision")

	var difference := first_difference(first, second, "replay")
	check_eq(difference, "", "the two replays are byte-identical at every step")
	check_eq(count_differences(first, second, "replay"), 0,
		"the two replays differ in zero fields")

	# A full undo returns every observable content field to the baseline. The
	# save sections carry one monotonic revision counter owned by the registry;
	# that counter is deliberately compared through the replay instead.
	check_eq(count_differences(first["baseline"], first["after_final"], "baseline"),
		0, "a full undo/redo/undo round trip returns to the baseline content")
	check_eq(first_difference(first["baseline"], first["after_final"], "baseline"),
		"", "and the first differing field is none")

	# The apply and its undo are exact opposites on money and on the registry.
	var baseline: Dictionary = first["baseline"]
	var after_apply: Dictionary = first["after_apply"]
	var after_undo: Dictionary = first["after_undo"]
	check_ne(int((after_apply as Dictionary)["balance"]), int(baseline["balance"]),
		"the apply moved the treasury")
	check_eq(int((after_undo as Dictionary)["balance"]), int(baseline["balance"]),
		"the undo restored the treasury to the cent")
	check_eq((first["after_redo"] as Dictionary)["buildings"],
		(first["after_apply"] as Dictionary)["buildings"],
		"the redo restored the applied building list")
	check_eq((after_undo as Dictionary)["buildings"], (baseline as Dictionary)["buildings"],
		"the undo restored the building list")
	check_eq((after_undo as Dictionary)["terrain"], (baseline as Dictionary)["terrain"],
		"the undo restored the ground")
