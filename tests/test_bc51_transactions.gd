extends "res://tests/TestCase.gd"
## BC5.1 — atomic district apply and exact quote (lane B).
##
## Every assertion fails if the shared quote, the composite transaction, the
## rollback, the stable ids, the lot association/protection or the override rule is
## removed. Fixtures are literal polygons, a fake piece of terrain that levels a pad
## and records the grading token, and the real registry, parcel manager, placer,
## policy and command stack. No UI is touched.

const LOT_ID := &"lot_bc51"
const OTHER_LOT_ID := &"lot_bc51_b"


## A piece of ground with a gentle east-west slope. apply_grading() levels the
## sampled pad, so a second quote over the same footprint bills no earthworks —
## which is exactly the "unchanged site fees" rule.
class FakePadTerrain extends Node:
	var gradient := 0.002
	var pad_rect := Rect2()
	var pad_y := 0.0
	var leveled := false
	var applied: Array = []
	var undone: Array = []

	func get_height_at(x: float, z: float) -> float:
		if leveled and pad_rect.has_point(Vector2(x, z)):
			return pad_y
		return x * gradient

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		applied.append({"footprint": footprint.duplicate(), "target_y": target_y})
		var token := {"rect": pad_rect, "y": pad_y, "leveled": leveled}
		pad_rect = _bounds(footprint)
		pad_y = target_y
		leveled = true
		return token

	func undo_grading(token: Variant) -> void:
		undone.append(token)
		if token is Dictionary:
			var value: Dictionary = token
			pad_rect = value.get("rect", Rect2())
			pad_y = float(value.get("y", 0.0))
			leveled = bool(value.get("leveled", false))

	static func _bounds(points: PackedVector2Array) -> Rect2:
		if points.is_empty():
			return Rect2()
		var low := points[0]
		var high := points[0]
		for point in points:
			low.x = minf(low.x, point.x)
			low.y = minf(low.y, point.y)
			high.x = maxf(high.x, point.x)
			high.y = maxf(high.y, point.y)
		return Rect2(low, high - low)


## The optional caller-supplied road/site delta seam (BC5.2 wires the real one).
class FakeSitePlan extends RefCounted:
	var cents := 0
	var label := "Curb cut"
	var plan_revision := 41
	var stale := false
	var applied := 0
	var reverted := 0
	var revert_ok := true
	var reason := ""
	var plan_code: StringName = &""

	func is_stale() -> bool:
		return stale

	func get_reason() -> String:
		return reason

	func get_code() -> StringName:
		return plan_code

	func get_quote() -> Dictionary:
		return {
			"items": [{"id": &"curb_cut", "label": label, "cents": cents}],
			"total_cents": cents,
			"revision": plan_revision,
		}

	func apply() -> bool:
		applied += 1
		return true

	func revert() -> bool:
		reverted += 1
		return revert_ok


## A pricing-only object: the shape BC5.2's RoadService actually has. It must be
## refused, not silently skipped (BC5 review D1).
class StubSitePlan extends RefCounted:
	func is_stale() -> bool:
		return false

	func get_quote() -> Dictionary:
		return {"items": [], "total_cents": 0, "revision": 1}


## The BC5.2 curb API as RoadService exposes it, without a road network: the real
## CurbSitePlanAdapter is the code under test.
class FakeRoadService extends Node:
	signal curb_plans_changed()
	signal curb_mesh_dirty(segment_id: StringName)

	var segment: RoadSegment = null
	var plans: Dictionary = {}
	var revision := 1
	var refuse: StringName = &""
	var refuse_reason := ""
	var applied := 0
	var restored := 0
	var mesh_events := 0

	func _init() -> void:
		curb_mesh_dirty.connect(func(_id: StringName) -> void: mesh_events += 1)

	func capture_curb_state() -> Dictionary:
		var rows: Array = []
		for id in plans.keys():
			rows.append((plans[id] as Dictionary).duplicate(true))
		return {"version": 1, "plans": rows}

	func restore_curb_state(state: Dictionary) -> Error:
		plans.clear()
		var rows: Variant = state.get("plans", [])
		if rows is Array:
			for raw in rows as Array:
				if raw is Dictionary:
					var row: Dictionary = raw
					plans[StringName(str(row.get("id", "")))] = row.duplicate(true)
		restored += 1
		curb_plans_changed.emit()
		return OK

	func get_curb_plans() -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for id in plans.keys():
			out.append((plans[id] as Dictionary).duplicate(true))
		return out

	func get_curb_plan_count() -> int:
		return plans.size()

	func has_curb_plan(id: StringName) -> bool:
		return plans.has(id)

	func get_curb_plan(id: StringName) -> Dictionary:
		if not plans.has(id):
			return {}
		return (plans[id] as Dictionary).duplicate(true)

	func remove_curb_plan(id: StringName) -> bool:
		if not plans.has(id):
			return false
		var segment_id := StringName(str((plans[id] as Dictionary).get("segment_id", "")))
		plans.erase(id)
		curb_plans_changed.emit()
		curb_mesh_dirty.emit(segment_id)
		return true

	func get_segment(id: StringName) -> RoadSegment:
		if segment != null and StringName(str(segment.id)) == id:
			return segment
		return null

	func prepare_driveway_connection(request: Dictionary) -> Dictionary:
		if refuse != &"":
			return {"ok": false, "code": refuse, "reason": refuse_reason, "plan": {}, "geometry_key": ""}
		var plan := _plan_for(request)
		return {
			"ok": true,
			"code": &"",
			"reason": "",
			"plan": plan,
			"geometry_key": DrivewayCurbPlan.geometry_key(plan),
			"revision": revision,
		}

	func apply_curb_plan(plan: Dictionary) -> Dictionary:
		if refuse != &"":
			return {"ok": false, "code": refuse, "reason": refuse_reason}
		plans[StringName(str(plan.get("id", "")))] = plan.duplicate(true)
		applied += 1
		curb_plans_changed.emit()
		curb_mesh_dirty.emit(StringName(str(plan.get("segment_id", ""))))
		return {"ok": true, "code": &"", "reason": ""}

	func _plan_for(request: Dictionary) -> Dictionary:
		return {
			"version": 1,
			"id": String(request.get("curb_plan_id", "curb_test")),
			"segment_id": String(request.get("segment_id", "seg_1")),
			"side": 1,
			"s": 10.0,
			"cut_start_m": 8.0,
			"cut_end_m": 12.0,
			"curb_start_m": 8.0,
			"curb_end_m": 12.0,
			"lot_start_m": 8.0,
			"lot_end_m": 12.0,
			"width_m": float(request.get("width_m", 3.5)),
			"angle_deg": 0.0,
			"approach": [0.0, -1.0],
			"point": [10.0, 0.0],
			"curb_offset_m": 3.5,
			"outer_offset_m": 5.5,
			"sidewalk_width_m": 2.0,
			"road_key": DrivewayCurbPlan.road_key(segment),
			"prepared_revision": revision,
			"terrain_revision": 0,
			"bounds": [8.0, 0.0, 4.0, 5.5],
		}


var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _terrain: FakePadTerrain = null
var _toasts: Array = []
var _parcel_events: Array = []
var _ids: Dictionary = {}


# --- harness ----------------------------------------------------------------


func _begin() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	_toasts.clear()
	_parcel_events.clear()
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)
	if not EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.connect(_record_notice)
	if not EventBus.parcel_changed.is_connected(_record_parcel):
		EventBus.parcel_changed.connect(_record_parcel)
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_terrain = FakePadTerrain.new()
	get_tree_root().add_child(_terrain)


func _end() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	if _terrain != null:
		_dispose(_terrain)
		_terrain = null
	if _parcels != null:
		_dispose(_parcels)
		_parcels = null
	if _registry != null:
		_registry.shutdown()
		_registry.free()
		_registry = null
	Ids.restore(_ids)
	if EventBus.toast.is_connected(_record_toast):
		EventBus.toast.disconnect(_record_toast)
	if EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.disconnect(_record_notice)
	if EventBus.parcel_changed.is_connected(_record_parcel):
		EventBus.parcel_changed.disconnect(_record_parcel)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _record_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _record_notice(notice: Dictionary) -> void:
	_toasts.append([int(notice.get("severity", 0)), str(notice.get("text", ""))])


func _record_parcel(parcel_id: StringName) -> void:
	_parcel_events.append(parcel_id)


func _toast_contains(text: String) -> bool:
	for entry in _toasts:
		if String(entry[1]).contains(text):
			return true
	return false


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + depth),
		Vector2(x, z + depth),
	])


func _box(width := 10.0, depth := 8.0, roof := BuildingBlueprint.RoofType.FLAT) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bc51_box"
	blueprint.name = "BC51 Box"
	blueprint.roof_type = roof
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _lot(points: PackedVector2Array, lot_id: StringName = LOT_ID, zone_value: int = 0) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = lot_id
	parcel.zone = zone_value as ZoneParcel.Zone
	if not parcel.assign_polygon(points, 0.0):
		return null
	if not _parcels.add_parcel(parcel):
		return null
	return parcel


func _request(kind: StringName, extra: Dictionary = {}) -> Dictionary:
	var value := {
		"kind": kind,
		"registry": _registry,
		"parcels": _parcels,
		"terrain": _terrain,
		"parcel_id": LOT_ID,
		"snap": false,
	}
	for key in extra.keys():
		value[key] = extra[key]
	return value


func _new_request(blueprint: BuildingBlueprint, anchor := Vector2.ZERO, extra: Dictionary = {}) -> Dictionary:
	var value := _request(LiveLotQuote.KIND_NEW, extra)
	value["blueprint"] = blueprint
	value["anchor"] = anchor
	value["rotation"] = 0.0
	return value


func _revision_request(blueprint: BuildingBlueprint, building_id: StringName, extra: Dictionary = {}) -> Dictionary:
	var value := _request(LiveLotQuote.KIND_REVISION, extra)
	value["blueprint"] = blueprint
	value["building_id"] = building_id
	return value


func _commit_new(blueprint: BuildingBlueprint, extra: Dictionary = {}) -> ApplyLotEditCommand:
	var command := ApplyLotEditCommand.prepare(_new_request(blueprint, Vector2.ZERO, extra))
	if not CommandStack.commit(command):
		return null
	return command


func _width_of(points: PackedVector2Array) -> float:
	if points.is_empty():
		return 0.0
	var low := points[0].x
	var high := points[0].x
	for point in points:
		low = minf(low, point.x)
		high = maxf(high, point.x)
	return high - low


func _parcel_state(lot_id: StringName = LOT_ID) -> Dictionary:
	var parcel := _parcels.get_parcel(lot_id)
	if parcel == null:
		return {}
	return {
		"ids": parcel.get_building_ids(),
		"protected": parcel.get_protected_building_ids(),
		"locked": parcel.is_locked(),
		"area": parcel.get_area(),
		"polygon": parcel.get_polygon(),
	}


# --- exact charge and one undo/redo -----------------------------------------


func test_new_build_charges_the_quote_exactly_and_undo_redo_once() -> void:
	_begin()
	check_true(_lot(_rect(-15.0, -15.0, 30.0, 30.0)) != null, "the lot is registered")
	var blueprint := _box()
	var command := ApplyLotEditCommand.prepare(_new_request(blueprint))
	var quote := command.get_quote()

	check_true(bool(quote["ok"]), "the lot allows the shell")
	check_true(bool(quote["can_apply"]), "nothing is unacknowledged")
	check_eq(int(quote["construction_cents"]), blueprint.calculate_base_cost(), "construction is the blueprint price")
	check_true(int(quote["grading_cents"]) > 0, "a sloped site bills grading")
	check_eq(int(quote["charge_cents"]), int(quote["construction_cents"]) + int(quote["site_cents"]), "the charge is construction plus site work")
	check_eq(int(quote["estimated_cents"]), blueprint.calculate_base_cost() + int(quote["site_cents"]), "the full estimate includes the retained shell value")

	var before := EconomyManager.get_balance_cents()
	check_true(CommandStack.commit(command), "the composite commits")
	var charged := int(quote["charge_cents"])
	check_eq(EconomyManager.get_balance_cents(), before - charged, "exactly one charge, to the cent")
	check_eq(_registry.get_count(), 1, "one building exists")
	check_eq(CommandStack.get_undo_count(), 1, "one city undo entry")
	check_eq(CommandStack.get_redo_count(), 0, "and nothing to redo")

	var placed := _registry.get_all()[0]
	var placed_id := placed.id
	check_true(String(placed_id).begins_with("bld_"), "a stable building id was assigned")
	check_eq(placed.parcel_id, LOT_ID, "the building carries its lot id")
	var state := _parcel_state()
	check_true((state["ids"] as Array).has(placed_id), "the lot lists the building")
	check_true((state["protected"] as Array).has(placed_id), "a manual placement is protected")
	check_true(bool(state["locked"]), "and the lot is locked")
	check_eq(_terrain.applied.size(), 1, "the pad is levelled once")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), before, "undo refunds the exact charge")
	check_eq(_registry.get_count(), 0, "undo removes the building")
	check_eq(_terrain.undone.size(), 1, "undo restores the terrain")
	check_false(bool(_parcel_state()["locked"]), "undo releases the lot lock")
	check_false((_parcel_state()["ids"] as Array).has(placed_id), "undo removes the association")

	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(EconomyManager.get_balance_cents(), before - charged, "redo charges the saved amount, not a recomputed one")
	check_true(_registry.has(placed_id), "redo restores the same building id")
	check_eq(int(_terrain.applied.size()), 2, "redo levels the pad again")
	check_true(bool(_parcel_state()["locked"]), "redo restores the protection")

	check_true(CommandStack.undo(), "the second undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), before, "and the treasury is whole")
	_end()


## A zero-delta apply is refused: history and the world stay untouched.
func test_noop_apply_is_refused_and_costs_nothing() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var blueprint := _box()
	check_true(_commit_new(blueprint) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	var signature := placed.blueprint.get_signature()

	var command := ApplyLotEditCommand.prepare(_revision_request(blueprint, placed.id))
	check_true(command.is_noop(), "the identical proposal is a no-op")
	check_eq(int(command.get_quote()["charge_cents"]), 0, "and it costs nothing")
	check_false(CommandStack.commit(command), "a no-op apply is refused")
	check_eq(EconomyManager.get_balance_cents(), balance, "the treasury is untouched")
	check_eq(CommandStack.get_undo_count(), undo_count, "no empty undo entry was pushed")
	check_eq(_registry.get_instance(placed.id).blueprint.get_signature(), signature, "the shell is untouched")
	check_true(_toast_contains("Nothing changed"), "the refusal explains itself")
	_end()


# --- revision pricing -------------------------------------------------------


func test_a_changed_shell_pays_only_the_positive_difference_and_new_site_work() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var blueprint := _box()
	check_true(_commit_new(blueprint) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var old_price := blueprint.calculate_base_cost()
	var balance := EconomyManager.get_balance_cents()

	var taller := _box(10.0, 8.0, BuildingBlueprint.RoofType.PARAPET)
	var quote := LiveLotQuote.compute(_revision_request(taller, placed.id))
	check_true(bool(quote["ok"]), "the revision is allowed")
	check_true(bool(quote["can_apply"]), "and needs no acknowledgement")
	var difference := taller.calculate_base_cost() - old_price
	check_true(difference > 0, "the parapet is dearer than the flat roof")
	check_eq(int(quote["construction_cents"]), difference, "revisions pay the positive difference only")
	check_eq(int(quote["grading_cents"]), 0, "the pad is already level: no new earthworks")
	check_eq(int(quote["demolition_cents"]), 0, "a revision demolishes nothing")
	check_eq(int(quote["charge_cents"]), difference, "the charge is the difference plus no site work")

	var command := ApplyLotEditCommand.prepare(_revision_request(taller, placed.id))
	check_true(CommandStack.commit(command), "the revision commits")
	check_eq(EconomyManager.get_balance_cents(), balance - difference, "the treasury moves by the difference")
	check_eq(_registry.get_instance(placed.id).id, placed.id, "the building keeps its id")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.PARAPET, "the saved shell is the new one")
	check_eq(_parcel_state()["ids"], [placed.id], "the association is unchanged")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds the difference")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.FLAT, "undo restores the old shell")
	_end()


## Trimming the design refunds nothing: the charge floors at zero and the site fee
## stays zero when the pad is unchanged.
func test_a_cheaper_revision_carries_no_payout() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var dear := _box(10.0, 8.0, BuildingBlueprint.RoofType.PARAPET)
	check_true(_commit_new(dear) != null, "the parapet build commits")
	var placed := _registry.get_all()[0]
	var balance := EconomyManager.get_balance_cents()

	var cheap := _box()
	var quote := LiveLotQuote.compute(_revision_request(cheap, placed.id))
	check_eq(int(quote["construction_cents"]), 0, "no construction charge when the shell shrinks")
	check_eq(int(quote["charge_cents"]), 0, "and no refund is issued")
	check_true(int(quote["retained_cents"]) > 0, "the retained value is published for display")
	check_eq(EconomyManager.get_balance_cents(), balance, "quoting writes nothing")

	var command := ApplyLotEditCommand.prepare(_revision_request(cheap, placed.id))
	check_true(CommandStack.commit(command), "the free revision still commits")
	check_eq(EconomyManager.get_balance_cents(), balance, "the treasury does not grow")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.FLAT, "the cheaper shell is applied")
	_end()


# --- advisory override ------------------------------------------------------


func test_an_advisory_override_clears_when_the_proposal_changes() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0), LOT_ID, ZoneParcel.Zone.INDUSTRIAL)
	var blueprint := _box()
	var first := LiveLotQuote.compute(_new_request(blueprint))
	check_true(bool(first["ok"]), "a zone mismatch is an advisory, not a blocker")
	check_false(bool(first["can_apply"]), "and it must be acknowledged first")
	check_true((first["codes"] as Array).has(&"zone_mismatch"), "the issue names the zone")
	check_true((first["unacknowledged"] as Array).size() > 0, "the advisory is unacknowledged")

	var stamped := _new_request(blueprint, Vector2.ZERO, {
		"acknowledged": [&"zone_mismatch"],
		"acknowledged_revision": int(first["issue_revision"]),
	})
	var acknowledged := LiveLotQuote.compute(stamped)
	check_true(bool(acknowledged["can_apply"]), "the stamped override clears the gate")

	# Same override, different proposal: the acknowledgement no longer applies.
	var changed := _box(12.0, 8.0)
	var invalidated := LiveLotQuote.compute(_new_request(changed, Vector2.ZERO, {
		"acknowledged": [&"zone_mismatch"],
		"acknowledged_revision": int(first["issue_revision"]),
	}))
	check_false(bool(invalidated["can_apply"]), "changing the geometry invalidates the override")
	check_true((invalidated["unacknowledged"] as Array).size() > 0, "the warning is raised again")
	check_ne(int(invalidated["issue_revision"]), int(first["issue_revision"]), "the issue revision moved")

	var growth := BuildingLotPolicy.evaluate_for_growth(
		[first["footprint"] as PackedVector2Array],
		PackedVector2Array(),
		_parcels.get_parcel(LOT_ID),
		{"use_tag": &"residential", "acknowledged": [&"zone_mismatch"]}
	)
	check_false(bool(growth["eligible"]), "strict growth never reuses the manual override")
	_end()


# --- staleness --------------------------------------------------------------


func test_a_stale_quote_is_refused_before_any_mutation() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var blueprint := _box()
	var command := ApplyLotEditCommand.prepare(_new_request(blueprint))
	var balance := EconomyManager.get_balance_cents()

	check_true(_parcels.apply_boundary_polygon(LOT_ID, _rect(-14.0, -14.0, 28.0, 28.0)), "the lot is redrawn after staging")
	check_false(CommandStack.commit(command), "the stale quote refuses")
	check_eq(EconomyManager.get_balance_cents(), balance, "no cents were spent")
	check_eq(_registry.get_count(), 0, "no building was added")
	check_eq(_terrain.applied.size(), 0, "no terrain was written")
	check_eq(CommandStack.get_undo_count(), 0, "history stays unchanged")
	check_true(_toast_contains("apply again"), "the refusal asks for a fresh quote")
	_end()


## A building that moved after staging makes the quote stale even when the lot is
## untouched, because the proposal no longer describes the same shell.
func test_a_stale_building_revision_is_refused() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	check_true(_commit_new(_box()) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var balance := EconomyManager.get_balance_cents()
	var command := ApplyLotEditCommand.prepare(
		_revision_request(_box(10.0, 8.0, BuildingBlueprint.RoofType.PARAPET), placed.id)
	)
	check_true(_registry.move(placed.id, Transform3D(Basis.IDENTITY, Vector3(2.0, 0.0, 0.0))), "the shell moves after staging")
	check_false(CommandStack.commit(command), "the stale revision refuses")
	check_eq(EconomyManager.get_balance_cents(), balance, "no cents were spent")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.FLAT, "the shell is untouched")
	_end()


# --- rollback ---------------------------------------------------------------


func test_a_failed_registry_substep_restores_the_treasury_and_the_pad() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var blueprint := _box()
	var command := ApplyLotEditCommand.prepare(_new_request(blueprint))
	command.fault_injection = ApplyLotEditCommand.FAULT_REGISTRY
	var balance := EconomyManager.get_balance_cents()

	check_false(CommandStack.commit(command), "the failing substep refuses the whole edit")
	check_eq(EconomyManager.get_balance_cents(), balance, "the deduction was refunded")
	check_eq(_registry.get_count(), 0, "nothing was placed")
	check_eq(_terrain.applied.size(), 1, "terrain was graded before the failure")
	check_eq(_terrain.undone.size(), 1, "and restored by the rollback")
	check_eq(CommandStack.get_undo_count(), 0, "the stack is unchanged")
	check_false(bool(_parcel_state()["locked"]), "the lot was not locked")
	_end()


## The injected failure lands after the treasury and the terrain changed; every
## piece of state must come back, including the building's shell and the lot.
func test_an_injected_failure_after_the_treasury_and_terrain_change_rolls_back_everything() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	check_true(_commit_new(_box()) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var signature := placed.blueprint.get_signature()
	var transform := placed.transform
	var state := _parcel_state()
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	var applied := int(_terrain.applied.size())

	var command := ApplyLotEditCommand.prepare(
		_revision_request(_box(10.0, 8.0, BuildingBlueprint.RoofType.MANSARD), placed.id)
	)
	command.fault_injection = ApplyLotEditCommand.FAULT_PARCEL
	check_false(CommandStack.commit(command), "the injected parcel failure refuses")

	check_eq(EconomyManager.get_balance_cents(), balance, "the charge was refunded")
	check_eq(_registry.get_instance(placed.id).blueprint.get_signature(), signature, "the shell is back")
	check_eq(_registry.get_instance(placed.id).transform, transform, "the transform is back")
	check_eq(_parcel_state(), state, "the lot association and protection are back")
	check_eq(int(_terrain.applied.size()), applied + 1, "terrain was graded")
	check_eq(_terrain.undone.size(), 1, "and restored")
	check_eq(CommandStack.get_undo_count(), undo_count, "history is unchanged")
	_end()


## An optional road/site delta and a boundary change are part of the same
## transaction: a late failure restores both.
func test_a_failed_boundary_substep_reverts_the_shell_the_lot_and_the_delta() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	check_true(_commit_new(_box()) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var signature := placed.blueprint.get_signature()
	var polygon: PackedVector2Array = _parcel_state()["polygon"]
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	var site := FakeSitePlan.new()
	site.cents = 12_500

	var request := _revision_request(_box(10.0, 8.0, BuildingBlueprint.RoofType.PARAPET), placed.id)
	request["site_plan"] = site
	request["boundary"] = {
		"polygon": _rect(-18.0, -18.0, 36.0, 36.0),
		"kind": ParcelBoundaryEdit.KIND_SET,
	}
	var command := ApplyLotEditCommand.prepare(request)
	check_eq(int(command.get_quote()["site_delta_cents"]), 12_500, "the site delta is quoted")
	check_true(bool(command.get_quote()["can_apply"]), "the expansion is legal")
	command.fault_injection = ApplyLotEditCommand.FAULT_BOUNDARY

	check_false(CommandStack.commit(command), "the boundary failure refuses the edit")
	check_eq(EconomyManager.get_balance_cents(), balance, "the charge and the delta were refunded")
	check_eq(_registry.get_instance(placed.id).blueprint.get_signature(), signature, "the shell is back")
	check_eq(_parcel_state()["polygon"], polygon, "the lot outline is back")
	check_eq(site.applied, 1, "the site delta was applied")
	check_eq(site.reverted, 1, "and reverted")
	check_eq(CommandStack.get_undo_count(), undo_count, "history is unchanged")
	_end()


# --- boundary, relocation and ids -------------------------------------------


func test_a_boundary_change_and_a_revision_are_one_undo_entry() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	check_true(_commit_new(_box()) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var placed_id := placed.id
	var old_polygon: PackedVector2Array = _parcel_state()["polygon"]
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()

	var request := _revision_request(_box(10.0, 8.0, BuildingBlueprint.RoofType.PARAPET), placed_id)
	request["boundary"] = {
		"polygon": _rect(-18.0, -18.0, 36.0, 36.0),
		"kind": ParcelBoundaryEdit.KIND_SET,
	}
	var command := ApplyLotEditCommand.prepare(request)
	check_true(CommandStack.commit(command), "the combined edit commits")
	check_eq(CommandStack.get_undo_count(), undo_count + 1, "exactly one new undo entry")
	check_true(ZoneGeom.area(_parcel_state()["polygon"]) > ZoneGeom.area(old_polygon), "the lot grew")
	check_eq(_registry.get_instance(placed_id).id, placed_id, "the building keeps its id")
	check_true((_parcel_state()["ids"] as Array).has(placed_id), "and stays associated")

	check_true(CommandStack.undo(), "one undo reverses both")
	check_eq(_parcel_state()["polygon"], old_polygon, "the lot outline is restored exactly")
	check_eq(int(_registry.get_instance(placed_id).blueprint.roof_type), BuildingBlueprint.RoofType.FLAT, "the shell is restored")
	check_eq(EconomyManager.get_balance_cents(), balance, "the cents are restored")
	_end()


func test_relocation_keeps_the_id_and_moves_the_protection() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0), LOT_ID)
	_lot(_rect(50.0, 50.0, 30.0, 30.0), OTHER_LOT_ID)
	check_true(_commit_new(_box()) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var placed_id := placed.id
	var balance := EconomyManager.get_balance_cents()

	var request := _request(LiveLotQuote.KIND_RELOCATE, {
		"building_id": placed_id,
		"parcel_id": OTHER_LOT_ID,
		"from_parcel_id": LOT_ID,
		"transform": Transform3D(Basis.IDENTITY, Vector3(65.0, 0.0, 65.0)),
	})
	var quote := LiveLotQuote.compute(request)
	check_true(bool(quote["ok"]), "the destination is legal")
	check_eq(int(quote["construction_cents"]), 0, "a move never rebuys the shell")
	check_eq(int(quote["charge_cents"]), int(quote["site_cents"]), "only destination site work is charged")

	var command := ApplyLotEditCommand.prepare(request)
	check_true(CommandStack.commit(command), "the move commits")
	check_eq(_registry.get_instance(placed_id).id, placed_id, "the id survives the move")
	check_true(is_equal_approx(_registry.get_instance(placed_id).transform.origin.x, 65.0), "the shell moved")
	check_false((_parcel_state(LOT_ID)["ids"] as Array).has(placed_id), "the old lot released it")
	check_true((_parcel_state(OTHER_LOT_ID)["protected"] as Array).has(placed_id), "the new lot protects it")

	check_true(CommandStack.undo(), "undo succeeds")
	check_true((_parcel_state(LOT_ID)["protected"] as Array).has(placed_id), "undo restores the old association")
	check_false((_parcel_state(OTHER_LOT_ID)["ids"] as Array).has(placed_id), "and releases the new one")
	check_eq(EconomyManager.get_balance_cents(), balance, "and refunds the destination fee")
	_end()


# --- old saves --------------------------------------------------------------


func test_an_old_building_save_loads_without_the_new_keys() -> void:
	_begin()
	var blueprint := _box()
	var instance := BuildingInstance.new()
	instance.id = &"bld_legacy"
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(4.0, 0.0, 4.0))

	var row := instance.to_dict()
	row.erase("parcel_id")
	row.erase("revision")
	var loaded := BuildingInstance.from_dict(row)
	check_true(loaded != null, "a Wave 4 row loads")
	if loaded != null:
		check_eq(loaded.parcel_id, &"", "the missing lot defaults to empty")
		check_eq(loaded.revision, 0, "the missing revision defaults to zero")

	var state := {"save_version": 1, "revision": 3, "instances": [row]}
	check_eq(_registry.load_state(state), OK, "the registry loads an old section")
	check_eq(_registry.get_count(), 1, "one building restored")
	check_eq(_registry.get_instance(&"bld_legacy").parcel_id, &"", "with no lot association")

	var placed := BuildingInstance.new()
	placed.id = &"bld_with_lot"
	placed.blueprint = blueprint
	placed.blueprint_id = blueprint.id
	placed.parcel_id = LOT_ID
	placed.revision = 2
	var restored := BuildingInstance.from_dict(placed.to_dict())
	check_true(restored != null, "a new row round-trips")
	if restored != null:
		check_eq(restored.parcel_id, LOT_ID, "the lot id survives save/load")
		check_eq(restored.revision, 2, "the revision survives save/load")
	_end()


# --- ordinary placement with an override ------------------------------------


func test_an_overridden_placement_commits_while_strict_growth_refuses_it() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0), LOT_ID, ZoneParcel.Zone.INDUSTRIAL)
	var blueprint := _box()
	var placer := BuildingPlacer.new(_registry, _terrain, null, _parcels)

	var refused := placer.compute(blueprint, Vector2.ZERO, 0.0, false, false, &"", {"parcel_id": LOT_ID})
	check_false(bool(refused["valid"]), "an unacknowledged warning blocks the placement")
	check_eq(refused["reason_id"], &"advisory", "the refusal names the advisory")

	var allowed := placer.compute(blueprint, Vector2.ZERO, 0.0, false, false, &"", {
		"parcel_id": LOT_ID,
		"acknowledged": [&"zone_mismatch"],
	})
	check_true(bool(allowed["valid"]), "the acknowledged placement is valid")
	check_true(bool(allowed["can_apply"]), "and can apply")

	var instance := BuildingInstance.new()
	instance.id = &"bld_override"
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = allowed["transform"]
	var command := PlaceBuildingCommand.new(_registry, instance, allowed, allowed["policy"])
	check_true(CommandStack.commit(command), "the ordinary placement path commits the override")
	check_true(_registry.has(&"bld_override"), "the shell is placed")
	check_true((_parcel_state()["protected"] as Array).has(&"bld_override"), "and protected")

	var growth := BuildingLotPolicy.evaluate_for_growth(
		[instance.get_footprint_world()],
		PackedVector2Array(),
		_parcels.get_parcel(LOT_ID),
		{"use_tag": &"residential", "acknowledged": [&"zone_mismatch"]}
	)
	check_false(bool(growth["eligible"]), "strict growth refuses the same proposal")
	_end()


## A resize is a real outline change: the quote, the policy and the grading all
## follow the NEW footprint, not the old one.
func test_a_resize_is_priced_gated_and_graded_on_the_new_footprint() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	check_true(_commit_new(_box(10.0, 8.0)) != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var balance := EconomyManager.get_balance_cents()
	var old_price := _box(10.0, 8.0).calculate_base_cost()

	var wider := _box(14.0, 8.0)
	var quote := LiveLotQuote.compute(_revision_request(wider, placed.id))
	check_true(bool(quote["ok"]), "the resized shell is allowed")
	check_true(bool(quote["can_apply"]), "and needs no acknowledgement")
	check_almost(_width_of(quote["footprint"]), 14.0, 0.01, "the quote describes the new outline")
	check_true(int(quote["grading_cents"]) > 0, "the new ground is billed as new site work")
	check_eq(
		int(quote["charge_cents"]),
		(wider.calculate_base_cost() - old_price) + int(quote["grading_cents"]),
		"the charge is the new value difference plus the new site work"
	)

	var command := ApplyLotEditCommand.prepare(_revision_request(wider, placed.id))
	check_true(CommandStack.commit(command), "the resize commits")
	check_almost(_width_of(_registry.get_instance(placed.id).get_footprint_world()), 14.0, 0.01, "the placed shell is the new outline")
	check_almost(_width_of(_terrain.applied[_terrain.applied.size() - 1]["footprint"]), 14.0, 0.01, "the pad is levelled on the new outline")
	check_eq(EconomyManager.get_balance_cents(), balance - int(quote["charge_cents"]), "the resize charged the quote")

	check_true(CommandStack.undo(), "undo succeeds")
	check_almost(_width_of(_registry.get_instance(placed.id).get_footprint_world()), 10.0, 0.01, "undo restores the old outline")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds the resize")
	_end()


# --- overlap and replacement -----------------------------------------------


## The exploded shells leave their lot with them: an applied replacement must not
## leave a phantom id in the lot's list or its protection (BC5.1 fix audit).
func test_a_replacement_leaves_only_the_new_shell_on_the_lot() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0))
	check_true(_commit_new(_box()) != null, "the first build commits")
	var blocker := _registry.get_all()[0]
	var request := _new_request(_box(), Vector2.ZERO, {"replace_existing": true})
	var command := ApplyLotEditCommand.prepare(request)
	check_true(CommandStack.commit(command), "the replacement commits")
	var replacement := _registry.get_all()[0]
	check_false(_registry.has(blocker.id), "the old shell is gone")
	check_eq(_parcel_state()["ids"], [replacement.id], "only the new shell is listed")
	check_eq(_parcel_state()["protected"], [replacement.id], "and only it is protected")
	check_true(bool(_parcel_state()["locked"]), "the lot stays locked")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(_parcel_state()["ids"], [blocker.id], "undo restores the replaced shell")
	check_eq(_parcel_state()["protected"], [blocker.id], "with its protection")
	check_false(_registry.has(replacement.id), "and removes the replacement")
	_end()


func test_a_plain_overlap_blocks_and_a_replacement_is_quoted_and_applied() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0))
	check_true(_commit_new(_box()) != null, "the first build commits")
	var blocker := _registry.get_all()[0]
	var balance := EconomyManager.get_balance_cents()

	var overlap := LiveLotQuote.compute(_new_request(_box(), Vector2.ZERO))
	check_false(bool(overlap["ok"]), "an unacknowledged overlap blocks")
	check_true((overlap["codes"] as Array).has(&"overlaps_neighbor_building"), "the code names the building")

	var request := _new_request(_box(), Vector2.ZERO, {"replace_existing": true})
	var replacing := LiveLotQuote.compute(request)
	check_true(bool(replacing["ok"]), "a replacement is allowed")
	check_eq((replacing["replaced"] as Array).size(), 1, "the replaced shell is listed")
	check_true(int(replacing["demolition_cents"]) > 0, "and demolition is billed")

	var command := ApplyLotEditCommand.prepare(request)
	check_true(CommandStack.commit(command), "the replacement commits")
	check_false(_registry.has(blocker.id), "the old shell is gone")
	check_eq(_registry.get_count(), 1, "one shell remains")
	var replacement := _registry.get_all()[0]
	check_true((_parcel_state()["ids"] as Array).has(replacement.id), "the lot owns the replacement")
	check_eq(EconomyManager.get_balance_cents(), balance - command.charge_cents, "the replacement charged its quote")

	check_true(CommandStack.undo(), "undo succeeds")
	check_true(_registry.has(blocker.id), "undo restores the replaced shell")
	check_false(_registry.has(replacement.id), "and removes the replacement")
	check_eq(EconomyManager.get_balance_cents(), balance, "and refunds everything")
	_end()


func test_insufficient_funds_are_detected_before_any_mutation() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var command := ApplyLotEditCommand.prepare(_new_request(_box()))
	check_true(int(command.get_quote()["charge_cents"]) > 0, "the build costs something")
	EconomyManager.set_balance_cents(1_000)
	check_false(CommandStack.commit(command), "a short treasury refuses")
	check_eq(EconomyManager.get_balance_cents(), 1_000, "the balance is untouched")
	check_eq(_registry.get_count(), 0, "no building was added")
	check_eq(_terrain.applied.size(), 0, "no terrain was written")
	check_eq(CommandStack.get_undo_count(), 0, "no history entry was pushed")
	check_true(_toast_contains("Not enough money"), "the refusal names the funds")
	_end()


# --- transaction visibility and diagnostics (BC5 review D4-D10) -------------


## A late failure must be invisible: no transient lot, no revision bump, no
## invalidated issue stamp, no charge, no history (BC5 review D4).
func test_a_failed_boundary_publishes_nothing_and_keeps_the_lot_revision() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var site := FakeSitePlan.new()
	site.cents = 9_000
	var request := _new_request(_box())
	request["site_plan"] = site
	request["boundary"] = {
		"polygon": _rect(-18.0, -18.0, 36.0, 36.0),
		"kind": ParcelBoundaryEdit.KIND_SET,
	}
	var command := ApplyLotEditCommand.prepare(request)
	command.fault_injection = ApplyLotEditCommand.FAULT_BOUNDARY
	var staged_issue := int(command.get_quote()["issue_revision"])
	var lot_revision := _parcels.get_parcel_revision(LOT_ID)
	var registry_revision := _parcels.get_revision()
	var balance := EconomyManager.get_balance_cents()
	var events := _parcel_events.size()

	check_false(CommandStack.commit(command), "the boundary failure refuses the edit")
	check_eq(_parcel_events.size(), events, "no parcel_changed escaped the failed apply")
	check_eq(_parcels.get_revision(), registry_revision, "the lot registry revision is unchanged")
	check_eq(_parcels.get_parcel_revision(LOT_ID), lot_revision, "the lot's own revision is unchanged")
	check_eq(int(ApplyLotEditCommand.prepare(request).get_quote()["issue_revision"]), staged_issue, "the issue stamp still matches, so an acknowledgement survives")
	check_false(bool(_parcel_state()["locked"]), "the lot was never left locked")
	check_true((_parcel_state()["ids"] as Array).is_empty(), "and never listed the shell")
	check_eq(EconomyManager.get_balance_cents(), balance, "no cents were spent")
	check_eq(site.reverted, 1, "the curb was reverted")
	check_eq(CommandStack.get_undo_count(), 0, "history stays clean")
	_end()


## Every late substep returns false with a message, not a silent no-op (D5).
func test_every_late_substep_failure_names_its_cause() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var cases := [
		[ApplyLotEditCommand.FAULT_SITE, "driveway"],
		[ApplyLotEditCommand.FAULT_REGISTRY, "building"],
		[ApplyLotEditCommand.FAULT_PARCEL, "lot"],
		[ApplyLotEditCommand.FAULT_BOUNDARY, "outline"],
	]
	for entry in cases:
		var row: Array = entry
		var site := FakeSitePlan.new()
		site.cents = 5_000
		var request := _new_request(_box())
		request["site_plan"] = site
		request["boundary"] = {
			"polygon": _rect(-16.0, -16.0, 32.0, 32.0),
			"kind": ParcelBoundaryEdit.KIND_SET,
		}
		var command := ApplyLotEditCommand.prepare(request)
		command.fault_injection = StringName(str(row[0]))
		_toasts.clear()
		var balance := EconomyManager.get_balance_cents()
		check_false(CommandStack.commit(command), "%s fails" % String(row[0]))
		check_true(_toasts.size() > 0, "%s names a cause" % String(row[0]))
		check_true(_toast_contains(str(row[1])), "%s names the %s" % [String(row[0]), str(row[1])])
		check_eq(EconomyManager.get_balance_cents(), balance, "%s charges nothing" % String(row[0]))
		check_eq(_registry.get_count(), 0, "%s places nothing" % String(row[0]))
		check_eq(_parcel_state()["ids"], [] as Array[StringName], "%s leaves the lot empty" % String(row[0]))
		check_eq(CommandStack.get_undo_count(), 0, "%s pushes no history" % String(row[0]))
	_end()


## An undo whose curb revert fails must not refund, must not report success and
## must keep the undo entry (BC5 review D6).
func test_an_undo_whose_curb_revert_fails_keeps_the_charge_and_the_history() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var site := FakeSitePlan.new()
	site.cents = 12_500
	var request := _new_request(_box())
	request["site_plan"] = site
	var command := ApplyLotEditCommand.prepare(request)
	var before_build := EconomyManager.get_balance_cents()
	check_true(CommandStack.commit(command), "the build commits")
	var paid := EconomyManager.get_balance_cents()
	var placed := _registry.get_all()[0]

	site.revert_ok = false
	_toasts.clear()
	check_false(CommandStack.undo(), "a failed curb revert fails the undo")
	check_eq(EconomyManager.get_balance_cents(), paid, "no refund was issued")
	check_true(_registry.has(placed.id), "the shell is still there")
	check_eq(site.reverted, 1, "the revert was attempted")
	check_eq(CommandStack.get_undo_count(), 1, "the undo entry stays")
	check_true(_toast_contains("driveway"), "the failure explains itself")

	site.revert_ok = true
	check_true(CommandStack.undo(), "a retry succeeds")
	check_eq(EconomyManager.get_balance_cents(), before_build, "the retry refunds the charge")
	check_eq(_registry.get_count(), 0, "the shell is gone")
	check_eq(site.reverted, 2, "the curb was reverted")
	check_eq(CommandStack.get_undo_count(), 0, "history moved")
	_end()


## A road edit refuses both a fresh apply and a redo, and the message names the
## road, not the lot (BC5 review D5/D7).
func test_a_road_change_refuses_apply_and_redo_with_a_road_message() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var site := FakeSitePlan.new()
	var request := _new_request(_box())
	request["site_plan"] = site
	var command := ApplyLotEditCommand.prepare(request)
	var balance := EconomyManager.get_balance_cents()

	site.stale = true
	_toasts.clear()
	check_false(CommandStack.commit(command), "a moved road refuses the apply")
	check_true(_toast_contains("road changed"), "the refusal names the road")
	check_false(_toast_contains("lot or building changed"), "and not the lot")
	check_eq(EconomyManager.get_balance_cents(), balance, "no cents were spent")
	check_eq(_registry.get_count(), 0, "nothing was built")

	site.stale = false
	var live := ApplyLotEditCommand.prepare(request)
	check_true(CommandStack.commit(live), "the fresh plan commits")
	check_true(CommandStack.undo(), "undo succeeds")
	var after_undo := EconomyManager.get_balance_cents()
	site.stale = true
	_toasts.clear()
	check_false(CommandStack.redo(), "a road change after undo refuses the redo")
	check_true(_toast_contains("road"), "the redo message names the road")
	check_eq(EconomyManager.get_balance_cents(), after_undo, "the redo moved no cents")
	check_eq(_registry.get_count(), 0, "and built nothing")
	check_eq(CommandStack.get_redo_count(), 1, "the redo entry is kept")
	site.stale = false
	check_true(CommandStack.redo(), "a clean road redoes")
	check_eq(EconomyManager.get_balance_cents(), after_undo - live.charge_cents, "the redo charges the saved amount")
	_end()


## The 25 % slope rule the ordinary placer enforces applies to a live lot too
## (BC5 review D8).
func test_a_steep_site_is_refused_like_the_ordinary_placer() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	_terrain.gradient = 0.33
	var quote := LiveLotQuote.compute(_new_request(_box()))
	check_false(bool(quote["ok"]), "a 33 % ramp is refused")
	check_true((quote["codes"] as Array).has(&"steep"), "the code names the slope")
	check_eq(str(quote["reason"]), "Site too steep to build on.", "with the placer's words")
	var balance := EconomyManager.get_balance_cents()
	var command := ApplyLotEditCommand.prepare(_new_request(_box()))
	check_false(CommandStack.commit(command), "the commit is refused")
	check_eq(EconomyManager.get_balance_cents(), balance, "no cents were spent")
	check_eq(_terrain.applied.size(), 0, "no pad was cut")
	check_eq(CommandStack.get_undo_count(), 0, "no history was pushed")
	_end()


## A touch on an unrelated lot must not block a redo; a change to this
## transaction's own lot must (BC5 review D9).
func test_a_touch_on_an_unrelated_lot_does_not_block_a_redo() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0), LOT_ID)
	_lot(_rect(50.0, 50.0, 30.0, 30.0), OTHER_LOT_ID)
	check_true(_commit_new(_box()) != null, "the first build commits")
	check_true(CommandStack.undo(), "undo succeeds")
	_parcels.touch(OTHER_LOT_ID)
	check_true(CommandStack.redo(), "another lot's touch does not block the redo")
	check_eq(_registry.get_count(), 1, "the shell is back")

	check_true(CommandStack.undo(), "the second undo succeeds")
	_parcels.touch(LOT_ID)
	check_true(CommandStack.redo(), "a touch that changed nothing on our own lot does not either")
	check_true(CommandStack.undo(), "the third undo succeeds")
	_parcels.assign_building(LOT_ID, &"bld_other", true)
	_toasts.clear()
	check_false(CommandStack.redo(), "a change to our own lot blocks the redo")
	check_true(_toast_contains("changed"), "the refusal explains itself")
	check_eq(_registry.get_count(), 0, "nothing was built")
	_end()


## A canvas is not a grading facade: the quote refuses it instead of billing a pad
## it cannot level (BC5 review D10).
func test_a_terrain_without_grading_capability_is_refused() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var canvas := Node.new()
	get_tree_root().add_child(canvas)
	var request := _new_request(_box())
	request["terrain"] = canvas
	var quote := LiveLotQuote.compute(request)
	check_false(bool(quote["ok"]), "the quote refuses the canvas")
	check_true(str(quote["reason"]).contains("terrain"), "and names the terrain")
	var command := ApplyLotEditCommand.prepare(request)
	check_false(CommandStack.commit(command), "the commit is refused")
	check_eq(_registry.get_count(), 0, "nothing was built")
	check_eq(EconomyManager.get_balance_cents(), 25_000_000, "nothing was charged")
	_dispose(canvas)
	_end()


## A site plan that only prices cannot be applied; it is refused, not skipped
## (BC5 review D1).
func test_a_site_plan_without_apply_is_refused() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var request := _new_request(_box())
	request["site_plan"] = StubSitePlan.new()
	var quote := LiveLotQuote.compute(request)
	check_false(bool(quote["ok"]), "the pricing-only plan is refused")
	check_true(str(quote["reason"]).contains("driveway"), "and names the driveway")
	var command := ApplyLotEditCommand.prepare(request)
	check_false(CommandStack.commit(command), "the commit is refused")
	check_eq(_registry.get_count(), 0, "nothing was built")
	check_eq(CommandStack.get_undo_count(), 0, "no history was pushed")
	_end()


# --- the curb adapter over the CR-057 road API (BC5 review D1/D2) ----------


func _road_service() -> FakeRoadService:
	var service := FakeRoadService.new()
	var segment := RoadSegment.new()
	segment.id = &"seg_1"
	segment.start_node_id = &"node_a"
	segment.end_node_id = &"node_b"
	segment.control_points = PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(40.0, 0.0, 0.0),
	])
	service.segment = segment
	get_tree_root().add_child(service)
	return service


func _driveway_adapter(service: FakeRoadService, plan_id: StringName = &"curb_bc51") -> CurbSitePlanAdapter:
	return CurbSitePlanAdapter.prepare(service, {
		"segment_id": &"seg_1",
		"width_m": 3.5,
		"driveway": _rect(9.0, 1.0, 4.0, 6.0),
		"curb_plan_id": plan_id,
	})


## A redo must not delete a driveway that another lot cut in the meantime.
func test_a_second_driveway_survives_the_redo_and_undo_of_the_first() -> void:
	var service := _road_service()
	var first := _driveway_adapter(service)
	check_true(first.apply(), "the first cut applies")
	check_true(first.revert(), "and reverts")
	var second := _driveway_adapter(service, &"curb_b")
	check_true(second.apply(), "another lot cuts its driveway")
	check_true(first.apply(), "the first cut is redone")
	check_true(first.revert(), "and undone again")
	check_eq(service.get_curb_plan_count(), 1, "the other driveway survives")
	check_true(service.plans.has(&"curb_b"), "and it is the other one")
	_dispose(service)


func test_the_curb_adapter_prices_the_cut_and_the_paving() -> void:
	var service := _road_service()
	var adapter := _driveway_adapter(service)
	check_true(adapter.is_ready(), "the connection is planned")
	check_false(adapter.is_stale(), "and fresh")
	var quote := adapter.get_quote()
	var paving := roundi(24.0 * float(SiteCost.PAVING_PER_M2))
	check_eq(int(quote["total_cents"]), SiteCost.CURB_CUT_EACH + paving, "the cut plus 24 m² of paving")
	check_eq((quote["items"] as Array).size(), 2, "two SiteCost lines")
	check_eq(int(quote["revision"]), int(adapter.get_quote()["revision"]), "the revision is stable across previews")
	check_eq(int(adapter.get_quote()["total_cents"]), int(quote["total_cents"]), "and so is the total")
	check_eq(service.get_curb_plan_count(), 0, "pricing writes nothing")
	_dispose(service)


func test_the_curb_adapter_applies_and_removes_only_its_own_plan() -> void:
	var service := _road_service()
	var adapter := _driveway_adapter(service)
	check_true(adapter.apply(), "the cut applies")
	check_eq(service.get_curb_plan_count(), 1, "one plan is stored")
	check_true(service.has_curb_plan(&"curb_bc51"), "under this adapter's id")
	check_true(adapter.revert(), "the cut reverts")
	check_eq(service.get_curb_plan_count(), 0, "no plan remains")
	check_false(service.has_curb_plan(&"curb_bc51"), "the owned plan is gone")
	check_eq(service.mesh_events, 2, "apply and remove both ask for a rebuild")
	check_true(adapter.is_ready(), "the adapter can be re-applied (redo)")
	_dispose(service)


func test_a_moved_road_makes_the_adapter_stale_and_a_refusal_keeps_its_words() -> void:
	var service := _road_service()
	var adapter := _driveway_adapter(service)
	check_false(adapter.is_stale(), "the fresh plan is not stale")
	service.segment.control_points = PackedVector3Array([
		Vector3(0.0, 0.0, 2.0),
		Vector3(40.0, 0.0, 2.0),
	])
	check_true(adapter.is_stale(), "a moved road makes the plan stale")
	service.refuse = &"curb_overlap"
	service.refuse_reason = "Another driveway already uses this curb."
	var refused := _driveway_adapter(service)
	check_false(refused.is_ready(), "a refused connection is not ready")
	check_eq(refused.get_reason(), "Another driveway already uses this curb.", "the refusal keeps its reason")
	check_eq(refused.get_code(), &"curb_overlap", "and its code")
	_dispose(service)


## The whole proof for D1/D2: the real adapter, the real quote and the real
## composite price one curb plus paving, charge it once and undo it exactly.
func test_a_curb_plan_is_priced_and_undone_in_the_same_transaction() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var service := _road_service()
	var adapter := _driveway_adapter(service)
	var request := _new_request(_box())
	request["site_plan"] = adapter
	var command := ApplyLotEditCommand.prepare(request)
	var quote := command.get_quote()
	var paving := roundi(24.0 * float(SiteCost.PAVING_PER_M2))
	check_true(bool(quote["ok"]), "the driveway lot is allowed")
	check_true(bool(quote["can_apply"]), "and needs no acknowledgement")
	check_eq(int(quote["site_delta_cents"]), SiteCost.CURB_CUT_EACH + paving, "the cut and the paving are quoted")
	check_eq(
		int(quote["charge_cents"]),
		int(quote["construction_cents"]) + int(quote["grading_cents"]) + SiteCost.CURB_CUT_EACH + paving,
		"one exact charge"
	)
	var before := EconomyManager.get_balance_cents()
	check_true(CommandStack.commit(command), "the transaction commits")
	check_eq(service.get_curb_plan_count(), 1, "the cut is in the road service")
	check_eq(EconomyManager.get_balance_cents(), before - int(quote["charge_cents"]), "the treasury moved once")

	check_true(CommandStack.undo(), "one undo")
	check_eq(service.get_curb_plan_count(), 0, "the cut is gone")
	check_eq(EconomyManager.get_balance_cents(), before, "and the cents are whole")
	check_true(CommandStack.redo(), "redo")
	check_eq(service.get_curb_plan_count(), 1, "the cut returns")
	check_eq(EconomyManager.get_balance_cents(), before - int(quote["charge_cents"]), "at the saved price")
	check_true(CommandStack.undo(), "the second undo")
	check_eq(service.get_curb_plan_count(), 0, "leaves the road clean")
	_dispose(service)
	_end()


# --- the quote is pure ------------------------------------------------------


func test_quoting_the_same_proposal_three_times_writes_nothing() -> void:
	_begin()
	_lot(_rect(-15.0, -15.0, 30.0, 30.0))
	var blueprint := _box()
	var revision := int(_parcels.get_revision())
	var balance := EconomyManager.get_balance_cents()
	var first := LiveLotQuote.compute(_new_request(blueprint))
	var second := LiveLotQuote.compute(_new_request(blueprint))
	var third := LiveLotQuote.compute(_new_request(blueprint))

	check_eq(int(second["revision"]), int(first["revision"]), "the same proposal quotes the same revision")
	check_eq(int(third["charge_cents"]), int(first["charge_cents"]), "and the same charge")
	check_eq(_parcels.get_revision(), revision, "quoting does not touch the lots")
	check_eq(_registry.get_count(), 0, "quoting does not place")
	check_eq(_terrain.applied.size(), 0, "quoting does not grade")
	check_eq(EconomyManager.get_balance_cents(), balance, "quoting does not spend")
	check_eq(CommandStack.get_undo_count(), 0, "quoting does not commit")
	_end()
