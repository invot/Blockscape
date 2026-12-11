extends Node
## BC5 review probe — independent read-only evidence run for the Wave 5 district
## transaction (BC5.1) and the curb/driveway planner (BC5.2).
##
## Run in a scratch copy of the project, never in the shared worktree:
##   APPDATA=<scratch>/appdata godot --headless --path <scratch>/project \
##       -s res://review_probe/bc5_launcher.gd
##
## The launcher waits one frame so autoload globals exist, then loads and runs
## this script (a direct -s script compiles before the autoloads are registered).
##
## It builds a real TerrainCanvas with the shipped landscape, a real RoadNetwork
## with a street, real ParcelManager/BuildingRegistry/CommandStack/EconomyManager,
## and drives ApplyLotEditCommand through success, undo, redo and injected faults.
## Curb work goes through a small adapter written here because no production
## adapter exists (that mismatch is one of the findings).
##
## Output: BC5R lines. Exit 0 when the probe itself ran to the end; behaviour that
## differs from the BC5.1/BC5.2 contract prints DEFECT and does not abort the run.

const LOT_A := &"lot_review_a"
const LOT_B := &"lot_review_b"
const TMP_LOT := &"lot_review_slope"
const CURB_CENTS := SiteCost.CURB_CUT_EACH
const STREET_HALF := 70.0
const LOT_W := 24.0
const LOT_D := 22.0

var canvas: TerrainCanvas = null
var parcels: ParcelManager = null
var registry: BuildingRegistry = null
var net: RoadNetwork = null
var street: RoadSegment = null
var library: RoadProfileLibrary = null
var blueprint_a: BuildingBlueprint = null
var blueprint_small: BuildingBlueprint = null
var site_a := Vector2.ZERO
var site_b := Vector2.ZERO
var street_z := 0.0
var driveway_a := PackedVector2Array()
var driveway_b := PackedVector2Array()
var curb_point_a := Vector2.ZERO
var curb_point_b := Vector2.ZERO
var approach_b := Vector2.ZERO

var tree: SceneTree = null
var events: Array[String] = []
var parcel_events: Array[String] = []
var toasts: Array[String] = []
var checks := 0
var defects := 0
var angled_applied := false
var errors := 0
var phase := ""


## A BC5.1 site-plan adapter over the real BC5.2 RoadService API, written for this
## probe. It is the only code in either lane that connects the two protocols, and
## it prices the cut from BC3.4's SiteCost.CURB_CUT_EACH because BC5.2 adds none.
class CurbSitePlan extends RefCounted:
	var road: Node
	var request: Dictionary
	var cents: int
	var plan: Dictionary = {}
	var captured: Dictionary = {}
	var prepared := false
	var code: StringName = &""
	var reason := ""
	var revision := 0
	var geometry := ""
	var apply_calls := 0
	var revert_calls := 0

	func _init(p_road: Node, p_request: Dictionary, p_cents: int) -> void:
		road = p_road
		request = p_request.duplicate(true)
		cents = p_cents
		_prepare()

	func _prepare() -> void:
		var result: Dictionary = road.call("prepare_driveway_connection", request)
		prepared = bool(result.get("ok", false))
		code = StringName(str(result.get("code", "")))
		reason = str(result.get("reason", ""))
		if prepared:
			plan = (result["plan"] as Dictionary).duplicate(true)
			captured = road.call("capture_curb_state") as Dictionary
			geometry = str(result.get("geometry_key", ""))
			revision = int(hash(geometry))
		else:
			plan = {}
			captured = {}

	func is_stale() -> bool:
		if not prepared:
			return true
		var live: Dictionary = road.call("prepare_driveway_connection", request)
		if not bool(live.get("ok", false)):
			return true
		return str(live.get("geometry_key", "")) != geometry

	func get_quote() -> Dictionary:
		if not prepared:
			return {"items": [], "total_cents": 0, "revision": revision}
		return {
			"items": [{"id": &"curb_cut", "label": "Curb transition", "cents": cents}],
			"total_cents": cents,
			"revision": revision,
		}

	func apply() -> bool:
		apply_calls += 1
		if not prepared:
			return false
		var result: Dictionary = road.call("apply_curb_plan", plan)
		code = StringName(str(result.get("code", "")))
		reason = str(result.get("reason", ""))
		return bool(result.get("ok", false))

	func revert() -> bool:
		revert_calls += 1
		return int(road.call("restore_curb_state", captured)) == OK


## A site plan that promises a revert and then refuses it.
class FailingRevertPlan extends RefCounted:
	var inner: CurbSitePlan

	func _init(p_inner: CurbSitePlan) -> void:
		inner = p_inner

	func is_stale() -> bool:
		return inner.is_stale()

	func get_quote() -> Dictionary:
		return inner.get_quote()

	func apply() -> bool:
		return inner.apply()

	func revert() -> bool:
		inner.revert_calls += 1
		return false


func setup(p_tree: SceneTree) -> void:
	tree = p_tree


func run() -> int:
	await tree.process_frame
	_build_world()
	if errors > 0:
		_out("RESULT", "HARNESS-FAIL errors=%d" % errors)
		return 2
	await tree.process_frame
	await tree.process_frame
	_case_slope_divergence()
	_case_protocol_noop()
	_case_terrain_facade()
	_case_success_perpendicular()
	_case_failures()
	_case_stale()
	_case_angled_and_save()
	_case_undo_conflict()
	_case_redo_road()
	_case_revert_failure()
	_case_roadroot()
	_out("SUMMARY", "checks=%d defects=%d errors=%d" % [checks, defects, errors])
	_out("RESULT", "RUN-COMPLETE" if errors == 0 else "HARNESS-FAIL")
	return 0 if errors == 0 else 2


# --- setup -------------------------------------------------------------------


func _build_world() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	RoadService.set_network(null)
	RoadService.clear_curb_plans()
	_connect_signals()

	canvas = TerrainCanvas.new()
	canvas.configure(TerrainConfig.new(), false)
	canvas.generate_landscape(TerrainCanvas.LANDSCAPE_SEED, false)
	tree.root.add_child(canvas)
	TerrainService.register_canvas(canvas)

	parcels = ParcelManager.new()
	tree.root.add_child(parcels)
	registry = BuildingRegistry.new()
	registry.setup(null)
	library = RoadProfileLibrary.new(false)

	var found := _find_lot_site()
	if not found:
		errors += 1
		return
	site_b = site_a + Vector2(50.0, 0.0)
	street_z = site_a.y + LOT_D * 0.5 + 11.8
	blueprint_a = _box(&"bc5r_box", 10.0, 8.0)
	blueprint_small = _box(&"bc5r_small", 4.0, 4.0)

	if _add_lot(_lot_polygon(site_a), LOT_A) == null:
		errors += 1
		return
	if _add_lot(_lot_polygon(site_b), LOT_B) == null:
		errors += 1
		return

	net = RoadNetwork.new()
	tree.root.add_child(net)
	var profile := library.get_profile(&"street")
	var start := net.add_node(Vector3(site_a.x - STREET_HALF, 0.0, street_z))
	var end := net.add_node(Vector3(site_a.x + STREET_HALF, 0.0, street_z))
	street = net.add_segment(start.id, end.id, profile)
	RoadService.set_network(net)

	var curb_z := street_z - profile.get_total_width() * 0.5
	curb_point_a = Vector2(site_a.x, curb_z)
	driveway_a = _corridor_to_curb(Vector2(site_a.x, site_a.y + 2.0), curb_point_a, 3.5, curb_z)

	approach_b = Vector2(sin(deg_to_rad(35.0)), -cos(deg_to_rad(35.0))).normalized()
	var b_start := Vector2(site_b.x, site_b.y + 3.0)
	var to_curb := -approach_b
	var b_len := (curb_z - b_start.y) / to_curb.y
	curb_point_b = b_start + to_curb * b_len
	driveway_b = _corridor_to_curb(b_start, curb_point_b, 4.0, curb_z)

	var relief := _relief(_lot_polygon(site_a))
	_out("SITE", "lot_a=(%.1f,%.1f) relief=%.2fm height=%.2f..%.2f street_z=%.1f curb=(%.1f,%.1f) angled_curb=(%.1f,%.1f) driveways=%d/%d" % [
		site_a.x, site_a.y, relief,
		_min_height(_lot_polygon(site_a)), _max_height(_lot_polygon(site_a)),
		street_z, curb_point_a.x, curb_point_a.y, curb_point_b.x, curb_point_b.y,
		driveway_a.size(), driveway_b.size(),
	])
	if relief < 0.6:
		errors += 1
		_out("HARNESS", "the chosen lot is too flat for the sloped-lot case (relief %.2f m)" % relief)
	if street == null:
		errors += 1


func _connect_signals() -> void:
	EventBus.building_placed.connect(func(id: StringName) -> void: events.append("placed:%s" % String(id)))
	EventBus.building_removed.connect(func(id: StringName) -> void: events.append("removed:%s" % String(id)))
	EventBus.parcel_changed.connect(_on_parcel_changed)
	EventBus.funds_changed.connect(func(balance: int, delta: int) -> void: events.append("funds:%d:%d" % [balance, delta]))
	EventBus.transaction_posted.connect(func(amount: int, reason: String) -> void: events.append("tx:%d:%s" % [amount, reason]))
	EventBus.toast.connect(func(severity: int, message: String) -> void:
		toasts.append(message)
		events.append("toast:%d:%s" % [severity, message])
	)
	EventBus.terrain_edited.connect(func(rect: Rect2) -> void: events.append("terrain_edited"))
	EventBus.command_committed.connect(func(cmd: EditorCommand) -> void: events.append("committed:%s" % cmd.get_description()))
	EventBus.command_undone.connect(func(cmd: EditorCommand) -> void: events.append("undone:%s" % cmd.get_description()))
	EventBus.command_redone.connect(func(cmd: EditorCommand) -> void: events.append("redone:%s" % cmd.get_description()))
	RoadService.curb_plans_changed.connect(func() -> void: events.append("curb_plans_changed"))
	RoadService.curb_mesh_dirty.connect(func(id: StringName) -> void: events.append("curb_mesh_dirty:%s" % String(id)))


func _on_parcel_changed(id: StringName) -> void:
	var state := "missing"
	if parcels != null and parcels.get_parcel(id) != null:
		var parcel := parcels.get_parcel(id)
		state = "ids=%s prot=%s locked=%s" % [
			str(parcel.get_building_ids()), str(parcel.get_protected_building_ids()), str(parcel.is_locked())
		]
	parcel_events.append("%s(%s)%s" % [phase, String(id), state])
	events.append("parcel:%s" % String(id))


func _find_lot_site() -> bool:
	var best := Vector2.ZERO
	var best_relief := 0.0
	for gx in range(-90, 91, 8):
		for gz in range(-90, 91, 8):
			var center := Vector2(float(gx), float(gz))
			var points := _lot_polygon(center)
			var relief := _relief(points)
			if relief < 0.9 or relief > 2.6:
				continue
			if _min_height(points) < canvas.get_water_level() + 1.0:
				continue
			if relief > best_relief:
				best_relief = relief
				best = center
	if best_relief <= 0.0:
		return false
	site_a = best
	return true


# --- case 1: the slope rule differs between the two placement paths -----------


func _case_slope_divergence() -> void:
	_case("slope-divergence")
	# Deliberately stamp a 33% ramp on a small patch, then ask both the ordinary
	# placer and the live-lot quote about a 4 x 4 shell on it.
	var center := Vector2(site_a.x - 55.0, site_a.y - 45.0)
	var before := parcels.get_revision()
	_stamp_ramp(center, 12.0, 4.0)
	var lot_points := _rect(center.x - 6.0, center.y - 6.0, 12.0, 12.0)
	var parcel := _add_lot(lot_points, TMP_LOT)
	if parcel == null:
		_out("DEFECT", "slope: the temporary lot could not be created")
		defects += 1
		return
	var anchor := center
	var quote := LiveLotQuote.compute({
		"kind": LiveLotQuote.KIND_NEW,
		"blueprint": blueprint_small,
		"anchor": anchor,
		"rotation": 0.0,
		"snap": false,
		"parcel_id": TMP_LOT,
		"registry": registry,
		"parcels": parcels,
		"terrain": canvas,
		"road_service": RoadService,
	})
	var placer := BuildingPlacer.new(registry, canvas, RoadService, parcels)
	var ordinary := placer.compute(blueprint_small, anchor, 0.0, false, false, &"", {"parcel_id": TMP_LOT})
	var acked := LiveLotQuote.compute({
		"kind": LiveLotQuote.KIND_NEW, "blueprint": blueprint_small, "anchor": anchor,
		"rotation": 0.0, "snap": false, "parcel_id": TMP_LOT,
		"registry": registry, "parcels": parcels, "terrain": canvas, "road_service": RoadService,
		"acknowledged": quote.get("codes", []), "acknowledged_revision": int(quote.get("issue_revision", 0)),
	})
	_out("OBS", "slope: quote ok=%s can_apply=%s codes=%s charge=%d | acknowledged can_apply=%s | ordinary valid=%s reason=%s" % [
		str(quote.get("ok")), str(quote.get("can_apply")), str(quote.get("codes")), int(quote.get("charge_cents", 0)),
		str(acked.get("can_apply")), str(ordinary.get("valid")), str(ordinary.get("reason")),
	])
	_verify("the live quote refuses the site the ordinary placer calls too steep", not bool(acked.get("can_apply", false)))
	parcels.remove_parcel(TMP_LOT)
	_out("SNAP", "slope: parcel_revision %d -> %d" % [before, parcels.get_revision()])


# --- case 2: passing the real BC5.2 service as BC5.1's site_plan -------------


func _case_protocol_noop() -> void:
	_case("protocol-mismatch")
	_var_has("RoadService.is_stale", RoadService.has_method("is_stale"))
	_var_has("RoadService.get_quote", RoadService.has_method("get_quote"))
	_var_has("RoadService.apply", RoadService.has_method("apply"))
	_var_has("RoadService.revert", RoadService.has_method("revert"))
	_var_has("RoadService.prepare_driveway_connection", RoadService.has_method("prepare_driveway_connection"))
	_var_has("RoadService.apply_curb_plan", RoadService.has_method("apply_curb_plan"))
	_var_has("RoadService.capture_curb_state", RoadService.has_method("capture_curb_state"))
	_var_has("RoadService.restore_curb_state", RoadService.has_method("restore_curb_state"))

	# The natural reading of "pass it as site_plan": hand the service itself over.
	var request := _new_request(site_a, 0.0, {
		"driveway": driveway_a,
		"site_plan": RoadService,
		"parcel_id": LOT_A,
	})
	var command := ApplyLotEditCommand.prepare(request)
	var quote := command.get_quote()
	_out("OBS", "protocol: RoadService as site_plan -> site_delta=%d charge=%d can_apply=%s" % [
		int(quote.get("site_delta_cents", 0)), int(quote.get("charge_cents", 0)), str(quote.get("can_apply")),
	])
	var before := _snapshot("protocol.before")
	toasts.clear()
	parcel_events.clear()
	var committed := CommandStack.commit(command)
	var after := _snapshot("protocol.after")
	_out("OBS", "protocol: commit=%s curb_plans=%d toasts=%s" % [str(committed), RoadService.get_curb_plan_count(), str(toasts)])
	_verify("a site_plan the seam cannot drive is refused, not silently ignored", not committed)
	_verify("the silent site_plan writes no curb", RoadService.get_curb_plan_count() == 0)
	_verify("the silent site_plan charges the curb work", int(quote.get("site_delta_cents", 0)) == CURB_CENTS)
	if committed:
		CommandStack.undo()
	_compare("protocol: state after undo", before, _snapshot("protocol.undone"), ["money", "terrain", "parcel", "curb", "registry"])


# --- case 3: successful perpendicular apply, undo, redo ----------------------


## A request that names the canvas (get_height_at but no apply_grading) is billed for
## grading by the quote and silently skipped by the command: no error, no token.
func _case_terrain_facade() -> void:
	_case("terrain-facade")
	var request := _new_request(site_a, 0.0, {"parcel_id": LOT_A, "terrain": canvas})
	var command := ApplyLotEditCommand.prepare(request)
	var quote := command.get_quote()
	var pad_before := _pad_key(site_a)
	var committed := CommandStack.commit(command)
	var graded := command._grading_token != null
	_out("OBS", "canvas terrain: grading_cents=%d committed=%s token=%s pad_moved=%s" % [
		int(quote.get("grading_cents", 0)), str(committed), str(graded), str(_pad_key(site_a) != pad_before),
	])
	_verify("grading is never billed when the terrain cannot apply it", int(quote.get("grading_cents", 0)) == 0 or graded)
	_verify("a billed pad is actually graded", int(quote.get("grading_cents", 0)) == 0 or _pad_key(site_a) != pad_before)
	if committed:
		CommandStack.undo()


func _case_success_perpendicular() -> void:
	_case("success-perpendicular")
	var adapter := CurbSitePlan.new(RoadService, _curb_request(curb_point_a, Vector2(0.0, -1.0), 3.5, &"curb_review_perp"), CURB_CENTS)
	_out("OBS", "plan: prepared=%s code=%s reason=%s cut=%.2f..%.2f angle=%.1f" % [
		str(adapter.prepared), String(adapter.code), adapter.reason,
		float(adapter.plan.get("cut_start_m", -1.0)), float(adapter.plan.get("cut_end_m", -1.0)),
		float(adapter.plan.get("angle_deg", -1.0)),
	])
	if not adapter.prepared:
		defects += 1
		return
	var request := _new_request(site_a, 0.0, {
		"driveway": driveway_a,
		"site_plan": adapter,
		"parcel_id": LOT_A,
	})
	var command := ApplyLotEditCommand.prepare(request)
	var quote := command.get_quote()
	_out("OBS", "quote: charge=%d construction=%d grading=%d delta=%d items=%s" % [
		int(quote.get("charge_cents", 0)), int(quote.get("construction_cents", 0)),
		int(quote.get("grading_cents", 0)), int(quote.get("site_delta_cents", 0)),
		str(quote.get("items", [])),
	])
	_verify("the quote bills the curb cut", int(quote.get("site_delta_cents", 0)) == CURB_CENTS)
	_verify("the quote can apply", bool(quote.get("can_apply", false)))
	var before := _snapshot("success.before")
	toasts.clear()
	parcel_events.clear()
	events.clear()
	phase = "apply"
	var committed := CommandStack.commit(command)
	phase = ""
	var after := _snapshot("success.applied")
	var placed_id := _first_building_id()
	_out("OBS", "terrain: canvas_rev=%d pad=%s footprint=%d token=%s" % [
		canvas.get_revision(), _pad_key(site_a), command._target_footprint.size(), str(command._grading_token != null),
	])
	_verify("apply commits", committed)
	_verify("apply charges exactly the quote", after["money"] == int(before["money"]) - int(quote.get("charge_cents", 0)))
	_verify("apply writes one curb plan", RoadService.get_curb_plan_count() == 1)
	_verify("apply puts the building in the registry", registry.get_count() == 1)
	_verify("apply grades the pad", String(after["terrain"]) != String(before["terrain"]))
	_verify("apply pushes one undo entry", String(after["history"]) == "undo=1 redo=0")
	_verify("apply protects the lot", _parcel_has(LOT_A, true))
	_out("EVENTS", "apply: %s" % str(events))
	_out("PARCEL", "apply: %s" % str(parcel_events))
	_out("BUILDING", "apply: id=%s lot=%s" % [
		String(_first_building_id()), String(registry.get_all()[0].parcel_id if registry.get_count() > 0 else &""),
	])

	toasts.clear()
	events.clear()
	phase = "undo"
	var undone := CommandStack.undo()
	phase = ""
	var undone_snap := _snapshot("success.undone")
	_verify("undo succeeds", undone)
	_verify("undo refunds the exact charge", undone_snap["money"] == before["money"])
	_verify("undo removes the curb plan", RoadService.get_curb_plan_count() == 0)
	_verify("undo clears the registry", registry.get_count() == 0)
	_verify("undo restores the terrain bytes", undone_snap["terrain"] == before["terrain"])
	_verify("undo restores the lot exactly", undone_snap["parcel"] == before["parcel"])
	_verify("undo leaves one redo entry", String(undone_snap["history"]) == "undo=0 redo=1")
	_verify("undo emits no building event for a lot that never committed", not _has_event("placed:"))
	_out("EVENTS", "undo: %s" % str(events))
	_out("PARCEL", "undo: %s" % str(parcel_events))

	toasts.clear()
	events.clear()
	var redone := CommandStack.redo()
	var redone_snap := _snapshot("success.redone")
	_verify("redo succeeds", redone)
	_verify("redo charges the saved amount", redone_snap["money"] == after["money"])
	_verify("redo restores the same building id", _first_building_id() == placed_id)
	_verify("redo restores the same curb state", redone_snap["curb"] == after["curb"])
	_verify("redo restores the same registry", redone_snap["registry"] == after["registry"])
	_verify("redo restores the same terrain", redone_snap["terrain"] == after["terrain"])
	_out("EVENTS", "redo: %s" % str(events))

	toasts.clear()
	events.clear()
	var undone_again := CommandStack.undo()
	var final := _snapshot("success.undone-again")
	_verify("the second undo succeeds", undone_again)
	_verify("the second undo is whole", final["money"] == before["money"] and final["parcel"] == before["parcel"] and final["terrain"] == before["terrain"] and final["curb"] == before["curb"])
	_verify("the second undo clears the registry", registry.get_count() == 0)


# --- case 4: injected failures after money and terrain -----------------------


func _case_failures() -> void:
	_case("faults")
	var boundary_polygon := _rect(site_a.x - 12.0, site_a.y - 12.5, LOT_W, LOT_D + 1.5)
	var cases: Array[Dictionary] = [
		{"fault": ApplyLotEditCommand.FAULT_SITE, "name": "site", "boundary": false},
		{"fault": ApplyLotEditCommand.FAULT_REGISTRY, "name": "registry", "boundary": false},
		{"fault": ApplyLotEditCommand.FAULT_PARCEL, "name": "parcel", "boundary": false},
		{"fault": ApplyLotEditCommand.FAULT_BOUNDARY, "name": "boundary", "boundary": true},
	]
	for raw in cases:
		var row: Dictionary = raw
		var adapter := CurbSitePlan.new(RoadService, _curb_request(curb_point_a, Vector2(0.0, -1.0), 3.5, &"curb_review_perp"), CURB_CENTS)
		var extra := {
			"driveway": driveway_a,
			"site_plan": adapter,
			"parcel_id": LOT_A,
		}
		if bool(row["boundary"]):
			extra["boundary"] = {"polygon": boundary_polygon, "kind": ParcelBoundaryEdit.KIND_SET}
		var command := ApplyLotEditCommand.prepare(_new_request(site_a, 0.0, extra))
		var quote := command.get_quote()
		_out("OBS", "fault %s: quote ok=%s can_apply=%s reason=%s charge=%d" % [
			String(row["name"]), str(quote.get("ok")), str(quote.get("can_apply")),
			str(quote.get("reason")), int(quote.get("charge_cents", 0)),
		])
		if not bool(quote.get("can_apply", false)):
			defects += 1
			continue
		command.fault_injection = row["fault"]
		var before := _snapshot("fault.%s.before" % String(row["name"]))
		var parcel_rev_before := parcels.get_revision()
		events.clear()
		toasts.clear()
		parcel_events.clear()
		phase = "fault-%s" % String(row["name"])
		var committed := CommandStack.commit(command)
		phase = ""
		var after := _snapshot("fault.%s.after" % String(row["name"]))
		_verify("fault %s is refused" % String(row["name"]), not committed)
		var keys := ["money", "terrain", "parcel", "curb", "registry", "history"]
		_compare("fault %s: city state is unchanged" % String(row["name"]), before, after, keys)
		_verify("fault %s refunds the charge" % String(row["name"]), after["money"] == before["money"])
		_verify("fault %s leaves no curb plan" % String(row["name"]), RoadService.get_curb_plan_count() == 0)
		_verify("fault %s restores the terrain bytes" % String(row["name"]), after["terrain"] == before["terrain"])
		_verify("fault %s leaves history unchanged" % String(row["name"]), after["history"] == before["history"])
		_verify("fault %s leaves the parcel revision unchanged" % String(row["name"]), parcels.get_revision() == parcel_rev_before)
		if String(row["name"]) == "site":
			_verify("the site-fault refund is visible as one charge and one refund", _count_prefix(events, "tx:") == 2)
		_out("PARCEL", "fault %s: %s" % [String(row["name"]), str(parcel_events)])
		_out("OBS", "fault %s: parcel_revision %d -> %d (%+d) toasts=%s" % [
			String(row["name"]), parcel_rev_before, parcels.get_revision(), parcels.get_revision() - parcel_rev_before, str(toasts),
		])
		if String(row["name"]) == "site":
			_verify("a failed site apply tells the player why", not toasts.is_empty())
		if String(row["name"]) == "boundary":
			_verify("a failed transaction announces the corrected lot", _last_parcel_state_is_clean())
		_out("EVENTS", "fault %s: %s" % [String(row["name"]), str(events)])
		events.clear()


func _last_parcel_state_is_clean() -> bool:
	if parcel_events.is_empty():
		return false
	var last: String = parcel_events[parcel_events.size() - 1]
	return last.contains("ids=[]") and last.contains("locked=false")


# --- case 5: stale targets, a changed quote, a stale road --------------------


func _case_stale() -> void:
	_case("stale")

	# 5a: the lot outline changes after staging, with the revision stamped.
	var command := ApplyLotEditCommand.prepare(_new_request(site_a, 0.0, {
		"parcel_id": LOT_A, "expected_parcel_revision": parcels.get_revision(),
	}))
	var before := _snapshot("stale.lot.before")
	toasts.clear()
	parcels.apply_boundary_polygon(LOT_A, _rect(site_a.x - 11.5, site_a.y - 11.5, LOT_W - 1.0, LOT_D - 1.0))
	parcels.apply_boundary_polygon(LOT_A, _lot_polygon(site_a))
	var refused := CommandStack.commit(command)
	var after := _snapshot("stale.lot.after")
	_verify("a lot redrawn after staging is refused", not refused)
	_verify("the stale lot refusal costs nothing", after["money"] == before["money"])
	_verify("the stale lot refusal writes no terrain", after["terrain"] == before["terrain"])
	_verify("the stale lot refusal names the stale target", _toast_contains("apply again"))
	_out("OBS", "stale lot: toasts=%s" % str(toasts))

	# 5b: a term of the proposal changes after staging (same blueprint object).
	var first := ApplyLotEditCommand.prepare(_new_request(site_a, 0.0, {"parcel_id": LOT_A}))
	blueprint_a.roof_type = BuildingBlueprint.RoofType.PARAPET
	toasts.clear()
	var changed := CommandStack.commit(first)
	blueprint_a.roof_type = BuildingBlueprint.RoofType.FLAT
	_verify("a changed proposal is refused", not changed)
	_verify("the changed quote says the quote changed", _toast_contains("quote changed"))
	_verify("the changed quote writes no building", registry.get_count() == 0)
	_out("OBS", "changed quote: toasts=%s" % str(toasts))

	# 5c: the road moves after the quote and before Apply.
	var adapter := CurbSitePlan.new(RoadService, _curb_request(curb_point_a, Vector2(0.0, -1.0), 3.5, &"curb_review_stale"), CURB_CENTS)
	var request := _new_request(site_a, 0.0, {
		"driveway": driveway_a, "site_plan": adapter, "parcel_id": LOT_A,
	})
	var stale_command := ApplyLotEditCommand.prepare(request)
	var stale_quote := stale_command.get_quote()
	var curb_before := _snapshot("stale.road.before")
	var baseline := net.save_state()
	var points := street.control_points.duplicate()
	points[1] = points[1] + Vector3(0.0, 0.0, 0.5)
	street.control_points = points
	street.invalidate()
	toasts.clear()
	parcel_events.clear()
	var stale_commit := CommandStack.commit(stale_command)
	_verify("a road moved after quote is refused", not stale_commit)
	_verify("the stale road leaves the treasury whole", EconomyManager.get_balance_cents() == int(curb_before["money"]))
	_verify("the stale road stores no curb", RoadService.get_curb_plan_count() == 0)
	_out("OBS", "stale road: quote stale=%s can_apply=%s reason=%s toasts=%s" % [
		str(stale_quote.get("stale")), str(stale_quote.get("can_apply")), str(stale_quote.get("reason")), str(toasts),
	])
	_verify("the stale road refusal names the road, not the lot", _toast_contains("road") or _toast_contains("driveway"))
	net.apply_state(baseline)
	street = net.get_segment(street.id)

	# 5d: apply the same curb plan after the road moved, with staleness ignored.
	var direct := _curb_request(curb_point_a, Vector2(0.0, -1.0), 3.5, &"curb_review_stale2")
	var prepared := RoadService.prepare_driveway_connection(direct)
	if bool(prepared.get("ok", false)):
		var street_points := street.control_points.duplicate()
		street_points[1] = street_points[1] + Vector3(0.0, 0.0, 0.5)
		street.control_points = street_points
		street.invalidate()
		var applied := RoadService.apply_curb_plan(prepared["plan"])
		_out("OBS", "stale plan direct: ok=%s code=%s reason=%s" % [
			str(applied.get("ok")), String(applied.get("code", "")), String(applied.get("reason", "")),
		])
		_verify("a direct stale curb apply is refused with stale_target", String(applied.get("code", "")) == "stale_target")
		_verify("a refused direct apply stores no plan", RoadService.get_curb_plan_count() == 0)
	net.apply_state(baseline)
	street = net.get_segment(street.id)


# --- case 6: angled driveway, road save/reload, SaveService section ----------


func _case_angled_and_save() -> void:
	_case("angled-save")
	var adapter := CurbSitePlan.new(RoadService, _curb_request(curb_point_b, approach_b, 4.0, &"curb_review_angle"), CURB_CENTS)
	_out("OBS", "angled plan: prepared=%s code=%s reason=%s" % [str(adapter.prepared), String(adapter.code), adapter.reason])
	if not adapter.prepared:
		var fallback := RoadService.prepare_driveway_connection({
			"point": curb_point_b, "approach": approach_b, "width_m": 4.0, "side": -1,
			"segment_id": street.id, "curb_plan_id": &"curb_review_angle",
		})
		_out("OBS", "angled fallback: ok=%s code=%s reason=%s" % [
			str(fallback.get("ok")), String(fallback.get("code", "")), String(fallback.get("reason", "")),
		])
		defects += 1
		return
	var plan: Dictionary = adapter.plan
	var cut_width := float(plan["cut_end_m"]) - float(plan["cut_start_m"])
	var expected := 4.0 / cos(deg_to_rad(35.0)) + 2.0 * tan(deg_to_rad(35.0))
	_verify("the angled cut widens for the approach", absf(cut_width - expected) < 0.05)
	var command := ApplyLotEditCommand.prepare(_new_request(site_b, 0.0, {
		"driveway": driveway_b, "site_plan": adapter, "parcel_id": LOT_B,
	}))
	var quote := command.get_quote()
	_out("OBS", "angled quote: ok=%s can_apply=%s stale=%s codes=%s reason=%s charge=%d delta=%d" % [
		str(quote.get("ok")), str(quote.get("can_apply")), str(quote.get("stale")),
		str(quote.get("codes")), str(quote.get("reason")), int(quote.get("charge_cents", 0)),
		int(quote.get("site_delta_cents", 0)),
	])
	var before := _snapshot("angled.before")
	toasts.clear()
	var committed := CommandStack.commit(command)
	_out("OBS", "angled commit=%s toasts=%s adapter_code=%s adapter_reason=%s" % [
		str(committed), str(toasts), String(adapter.code), adapter.reason,
	])
	var after := _snapshot("angled.applied")
	_verify("the angled transaction commits", committed)
	if not committed:
		defects += 1
		_out("DEFECT", "the angled case cannot continue past a refused commit; save/undo checks skipped")
		return
	angled_applied = true
	_verify("the angled transaction stores one curb", RoadService.get_curb_plan_count() == 1)
	_verify("the angled transaction bills the curb", int(quote.get("site_delta_cents", 0)) == CURB_CENTS)
	_verify("the angled transaction charges the quote", after["money"] == int(before["money"]) - int(quote.get("charge_cents", 0)))
	var plan_now := RoadService.get_curb_plan(&"curb_review_angle")
	_verify("the stored plan is the prepared one", not plan_now.is_empty() and absf(float(plan_now["cut_start_m"]) - float(plan["cut_start_m"])) < 0.001)
	var cuts := RoadService.get_curb_cuts_for_segment(street.id)
	var cut_mesh := RoadMeshBuilder.build_with_curb_cuts(street, cuts)
	var in_cut := _in_cut_count(cut_mesh, float(plan["cut_start_m"]), float(plan["cut_end_m"]), int(plan["side"]))
	_verify("the angled cut leaves no sidewalk top or riser", in_cut == 0)
	var combined := RoadService.build_segment_mesh(street.id)
	_out("OBS", "angled mesh: cut_surfaces=%d combined_surfaces=%d sidewalk_in_cut=%d" % [
		cut_mesh.get_surface_count(), combined.get_surface_count(), in_cut,
	])

	var state := RoadService.save_state()
	var state_json := JSON.stringify(state.get("curbs", {}))
	_out("OBS", "save: has_curbs=%s plans=%d bytes=%d" % [
		str(state.has("curbs")), RoadService.get_curb_plan_count(), state_json.length(),
	])
	var fresh_net := RoadNetwork.new()
	tree.root.add_child(fresh_net)
	var fresh: Node = load("res://systems/roads/RoadService.gd").new()
	fresh.set_network(fresh_net)
	var load_error: int = int(fresh.call("load_state", state))
	_verify("the road section loads into a fresh service", load_error == OK)
	_verify("both saves carry the same plans", JSON.stringify(fresh.call("save_state")) == JSON.stringify(state))
	_verify("the loaded plan rebuilds the same mesh", _mesh_hash(fresh.call("build_segment_mesh", street.id)) == _mesh_hash(RoadService.build_segment_mesh(street.id)))
	_verify("the loaded plan keeps its count", int(fresh.call("get_curb_plan_count")) == 1)
	fresh.free()
	tree.root.remove_child(fresh_net)
	fresh_net.free()

	var game := SaveService.collect_save()
	var roads: Dictionary = {}
	if game.sections.has(&"roads"):
		roads = game.sections[&"roads"]
	elif game.sections.has("roads"):
		roads = game.sections["roads"]
	_out("OBS", "SaveService: roads_section=%s curbs=%s" % [str(not roads.is_empty()), str(roads.has("curbs"))])
	_verify("the SaveService road section carries the curb plan", roads.has("curbs"))


# --- case 7: undo conflict ---------------------------------------------------


func _case_undo_conflict() -> void:
	_case("undo-conflict")
	if not angled_applied:
		_out("OBS", "undo-conflict: skipped, the angled transaction did not commit")
		return
	# The angled transaction is applied. Undo it, then touch an unrelated lot.
	var undone := CommandStack.undo()
	_verify("the angled transaction undoes", undone)
	_verify("undo removes the angled curb", RoadService.get_curb_plan_count() == 0)
	var before := _snapshot("conflict.before")
	toasts.clear()
	parcels.touch(LOT_A)
	var redone := CommandStack.redo()
	var after := _snapshot("conflict.after")
	_verify("a touch on an unrelated lot does not block the redo", redone)
	_verify("the refused redo restores nothing", after["registry"] == before["registry"] and after["curb"] == before["curb"] and after["money"] == before["money"])
	_verify("the refused redo explains itself", _toast_contains("city changed"))
	_verify("the refused redo keeps its entry", String(after["history"]).contains("redo=1"))
	_out("OBS", "undo conflict: toasts=%s history=%s" % [str(toasts), str(after["history"])])


## A redo after the road under the cut changed: the saved transaction is replayed,
## the curb revalidation refuses, and nothing tells the player why.
func _case_redo_road() -> void:
	_case("redo-road")
	var adapter := CurbSitePlan.new(RoadService, _curb_request(curb_point_a, Vector2(0.0, -1.0), 3.5, &"curb_review_redo"), CURB_CENTS)
	var command := ApplyLotEditCommand.prepare(_new_request(site_a, 0.0, {
		"driveway": driveway_a, "site_plan": adapter, "parcel_id": LOT_A,
	}))
	var committed := CommandStack.commit(command)
	_verify("the redo-road transaction commits", committed)
	if not committed:
		return
	var undone := CommandStack.undo()
	_verify("the redo-road transaction undoes", undone)
	var before := _snapshot("redo.before")
	var baseline := net.save_state()
	var points := street.control_points.duplicate()
	points[1] = points[1] + Vector3(0.0, 0.0, 0.5)
	street.control_points = points
	street.invalidate()
	toasts.clear()
	var redone := CommandStack.redo()
	var after := _snapshot("redo.after")
	_out("OBS", "redo-road: redo=%s money=%d curb=%d toasts=%s" % [
		str(redone), int(after["money"]), RoadService.get_curb_plan_count(), str(toasts),
	])
	_verify("a redo whose road went stale is refused", not redone)
	_verify("the failed redo leaves the treasury whole", after["money"] == before["money"])
	_verify("the failed redo explains itself", not toasts.is_empty())
	net.apply_state(baseline)
	street = net.get_segment(street.id)
	CommandStack.clear()


## An undo whose curb revert fails: the command still reports success and refunds,
## leaving the player the cut for free.
func _case_revert_failure() -> void:
	_case("revert-failure")
	var inner := CurbSitePlan.new(RoadService, _curb_request(curb_point_a, Vector2(0.0, -1.0), 3.5, &"curb_review_revert"), CURB_CENTS)
	var plan := FailingRevertPlan.new(inner)
	var command := ApplyLotEditCommand.prepare(_new_request(site_a, 0.0, {
		"driveway": driveway_a, "site_plan": plan, "parcel_id": LOT_A,
	}))
	var before := _snapshot("revert.before")
	toasts.clear()
	var committed := CommandStack.commit(command)
	var applied := _snapshot("revert.applied")
	_verify("the revert-failure transaction commits", committed)
	if not committed:
		return
	toasts.clear()
	var undone := CommandStack.undo()
	var after := _snapshot("revert.undone")
	_out("OBS", "revert-failure: undo=%s money=%d curb=%d toasts=%s" % [
		str(undone), int(after["money"]), RoadService.get_curb_plan_count(), str(toasts),
	])
	_verify("undo does not claim success when the curb revert fails", not undone)
	_verify("a failed curb revert leaves the cut paid for", after["money"] == applied["money"])
	_verify("a failed curb revert keeps the curb with the restored city", after["curb"] == before["curb"])
	RoadService.clear_curb_plans()
	CommandStack.clear()


# --- case 8: the unchanged RoadRoot regrade and render path ------------------


func _case_roadroot() -> void:
	_case("roadroot")
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	if packed == null:
		errors += 1
		return
	var road_root := packed.instantiate()
	tree.root.add_child(road_root)
	var network: RoadNetwork = road_root.get_node_or_null("%RoadNetwork")
	var meshes: Node3D = road_root.get_node_or_null("%RoadMeshes")
	if network == null or meshes == null:
		errors += 1
		return
	var profile := library.get_profile(&"street")
	var a := network.add_node(Vector3(0.0, 0.0, 0.0))
	var b := network.add_node(Vector3(60.0, 0.0, 0.0))
	var segment := network.add_segment(a.id, b.id, profile)
	var count_before := meshes.get_child_count()
	_verify("RoadRoot builds the segment", count_before > 0)
	var rendered := _child_mesh(meshes, segment.id)
	var rendered_in_cut := -1
	var service_in_cut := -1
	var plan_result := RoadService.prepare_driveway_connection({
		"point": Vector2(30.0, -profile.get_total_width() * 0.5),
		"approach": Vector2(0.0, -1.0),
		"width_m": 3.5,
		"side": -1,
		"segment_id": segment.id,
		"curb_plan_id": &"curb_review_root",
	})
	if bool(plan_result.get("ok", false)):
		var applied := RoadService.apply_curb_plan(plan_result["plan"])
		var plan: Dictionary = plan_result["plan"]
		var side := int(plan["side"])
		_out("OBS", "RoadRoot plan: side=%d cut=%.2f..%.2f applied=%s code=%s cuts=%d children=%s" % [
			side, float(plan["cut_start_m"]), float(plan["cut_end_m"]), str(applied.get("ok")),
			String(applied.get("code", "")), RoadService.get_curb_cuts_for_segment(segment.id).size(),
			str(_child_names(meshes)),
		])
		rendered_in_cut = _in_cut_count(rendered, float(plan["cut_start_m"]), float(plan["cut_end_m"]), side)
		var cuts := RoadService.get_curb_cuts_for_segment(segment.id)
		var cut_only := RoadMeshBuilder.build_with_curb_cuts(segment, cuts)
		service_in_cut = _in_cut_count(cut_only, float(plan["cut_start_m"]), float(plan["cut_end_m"]), side)
	else:
		defects += 1
		_out("DEFECT", "RoadRoot: the curb plan did not prepare: %s" % String(plan_result.get("reason", "")))
	var sidewalk_before := _surface_triangles(rendered, "sidewalk")
	road_root._on_terrain_edited(Rect2(0.0, -20.0, 4.0, 40.0))
	road_root._rebuild_deferred()
	var count_after := meshes.get_child_count()
	var rendered_after := _child_mesh(meshes, segment.id)
	var sidewalk_after := _surface_triangles(rendered_after, "sidewalk")
	_out("OBS", "RoadRoot: meshes %d -> %d sidewalk_tris=%d rendered_in_cut=%d cut_mesh_in_cut=%d" % [
		count_before, count_after, sidewalk_before, rendered_in_cut, service_in_cut,
	])
	_verify("the existing regrade rebuild keeps one mesh per segment", count_after == count_before)
	_verify("the regrade rebuild changes no sidewalk geometry", sidewalk_after == sidewalk_before)
	_verify("the applied cut is visible in the RoadRoot render", rendered_in_cut == 0)
	_verify("the cut mesh itself has no sidewalk in the cut", service_in_cut == 0)
	var root_parent := road_root.get_parent()
	if root_parent != null:
		root_parent.remove_child(road_root)
	road_root.free()


# --- fixtures ----------------------------------------------------------------


func _lot_polygon(center: Vector2) -> PackedVector2Array:
	return _rect(center.x - LOT_W * 0.5, center.y - LOT_D * 0.5, LOT_W, LOT_D)


func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z), Vector2(x + width, z), Vector2(x + width, z + depth), Vector2(x, z + depth),
	])


## A driveway quad from the site to the curb line. The far edge lies ON the curb,
## so the polygon touches the road and never crosses into its body (the lot policy
## blocks a positive-area overlap). An angled approach therefore widens at the road.
func _corridor_to_curb(start: Vector2, end: Vector2, width: float, curb_z: float) -> PackedVector2Array:
	var direction := (end - start).normalized()
	var right := Vector2(-direction.y, direction.x) * (width * 0.5)
	var near_left := start + right
	var near_right := start - right
	return PackedVector2Array([
		near_left, _until_z(near_left, direction, curb_z), _until_z(near_right, direction, curb_z), near_right,
	])


func _until_z(point: Vector2, direction: Vector2, z: float) -> Vector2:
	if absf(direction.y) < 0.0001:
		return Vector2(point.x, z)
	return point + direction * ((z - point.y) / direction.y)


func _add_lot(points: PackedVector2Array, id: StringName) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	if not parcel.assign_polygon(points, 0.0):
		return null
	if not parcels.add_parcel(parcel):
		return null
	return parcel


func _box(id: StringName, width: float, depth: float) -> BuildingBlueprint:
	var value := BuildingBlueprint.new()
	value.id = id
	value.name = String(id)
	value.roof_type = BuildingBlueprint.RoofType.FLAT
	value.facade_material_id = &"brick"
	value.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	value.floors.append(floor)
	value.rebuild_slabs()
	return value


func _new_request(center: Vector2, rotation: float, extra: Dictionary) -> Dictionary:
	var request := {
		"kind": LiveLotQuote.KIND_NEW,
		"blueprint": blueprint_a,
		"anchor": center + Vector2(0.0, -2.0),
		"rotation": rotation,
		"snap": false,
		"parcel_id": LOT_A,
		"registry": registry,
		"parcels": parcels,
		"terrain": TerrainService,
		"road_service": RoadService,
	}
	for key in extra.keys():
		request[key] = extra[key]
	return request


func _curb_request(point: Vector2, approach: Vector2, width: float, plan_id: StringName) -> Dictionary:
	return {
		"point": point,
		"approach": approach,
		"width_m": width,
		"side": -1,
		"segment_id": street.id,
		"curb_plan_id": plan_id,
	}


func _stamp_ramp(center: Vector2, size: float, rise: float) -> void:
	var left := canvas.world_to_pixel(center.x - size * 0.5, center.y - size * 0.5)
	var right := canvas.world_to_pixel(center.x + size * 0.5, center.y + size * 0.5)
	var last := canvas.get_resolution() - 1
	var x0 := clampi(int(floor(minf(left.x, right.x))), 0, last)
	var x1 := clampi(int(ceil(maxf(left.x, right.x))), 0, last)
	var z0 := clampi(int(floor(minf(left.y, right.y))), 0, last)
	var z1 := clampi(int(ceil(maxf(left.y, right.y))), 0, last)
	if x1 <= x0 or z1 <= z0:
		return
	var rect := Rect2i(x0, z0, x1 - x0 + 1, z1 - z0 + 1)
	var values := canvas.get_height_region(rect)
	if values.is_empty():
		return
	for row in rect.size.y:
		for column in rect.size.x:
			var index := row * rect.size.x + column
			var t := float(column) / float(maxi(1, rect.size.x - 1))
			values[index] = 6.0 + rise * t
	canvas.set_height_region(rect, values)


# --- snapshot helpers --------------------------------------------------------


func _snapshot(label: String) -> Dictionary:
	var snap := {
		"money": EconomyManager.get_balance_cents(),
		"terrain": _terrain_key(),
		"parcel": _parcel_key(),
		"curb": _curb_key(),
		"registry": _registry_key(),
		"history": _history_key(),
	}
	_out("SNAP", "%s money=%d terrain=%s parcel=%s curb=%s registry=%s history=%s" % [
		label, int(snap["money"]), str(snap["terrain"]), str(snap["parcel"]), str(snap["curb"]),
		str(snap["registry"]), str(snap["history"]),
	])
	return snap


func _compare(label: String, before: Dictionary, after: Dictionary, keys: Array = []) -> void:
	var names: Array = keys if not keys.is_empty() else ["money", "terrain", "parcel", "curb", "registry", "history"]
	var bad: Array[String] = []
	for key in names:
		if before.get(key) != after.get(key):
			bad.append("%s %s -> %s" % [String(key), str(before.get(key)), str(after.get(key))])
	if bad.is_empty():
		_pass(label)
	else:
		_fail("%s | %s" % [label, "; ".join(bad)])


func _terrain_key() -> String:
	return "%s/%s/%s/%s" % [
		_bytes_key(canvas.get_region_bytes(_pad_region(site_a))), _pad_key(site_a),
		_bytes_key(canvas.get_region_bytes(_pad_region(site_b))), _pad_key(site_b),
	]


## Nine heights across the 10 x 8 pad a lot's building occupies.
func _pad_key(center: Vector2) -> String:
	var anchor := center + Vector2(0.0, -2.0)
	var probes := PackedStringArray()
	for dx in [-4.0, 0.0, 4.0]:
		for dz in [-3.0, 0.0, 3.0]:
			probes.append("%.4f" % canvas.get_height_at(anchor.x + dx, anchor.y + dz))
	return ";".join(probes)


func _count_prefix(items: Array[String], prefix: String) -> int:
	var count := 0
	for item in items:
		if item.begins_with(prefix):
			count += 1
	return count


func _pad_region(center: Vector2) -> Rect2i:
	var points := _lot_polygon(center)
	var low := points[0]
	var high := points[0]
	for point in points:
		low = Vector2(minf(low.x, point.x), minf(low.y, point.y))
		high = Vector2(maxf(high.x, point.x), maxf(high.y, point.y))
	var a := canvas.world_to_pixel(low.x, low.y)
	var b := canvas.world_to_pixel(high.x, high.y)
	var last := canvas.get_resolution() - 1
	var x0 := clampi(int(floor(minf(a.x, b.x))) - 1, 0, last)
	var z0 := clampi(int(floor(minf(a.y, b.y))) - 1, 0, last)
	var x1 := clampi(int(ceil(maxf(a.x, b.x))) + 1, 0, last)
	var z1 := clampi(int(ceil(maxf(a.y, b.y))) + 1, 0, last)
	return Rect2i(x0, z0, maxi(1, x1 - x0 + 1), maxi(1, z1 - z0 + 1))


func _parcel_key() -> String:
	return "a=%s b=%s" % [_one_parcel(LOT_A), _one_parcel(LOT_B)]


func _one_parcel(id: StringName) -> String:
	var parcel := parcels.get_parcel(id)
	if parcel == null:
		return "missing"
	return "ids=%s prot=%s lock=%s area=%.2f" % [
		str(parcel.get_building_ids()), str(parcel.get_protected_building_ids()),
		str(parcel.is_locked()), parcel.get_area(),
	]


func _curb_key() -> String:
	return "n=%d state=%d mesh=%d" % [
		RoadService.get_curb_plan_count(), JSON.stringify(RoadService.capture_curb_state()).hash(),
		_mesh_hash(RoadService.build_segment_mesh(street.id)),
	]


func _registry_key() -> String:
	var rows: Array[String] = []
	for instance in registry.get_all():
		rows.append("%s@%s lot=%s rev=%d sig=%d" % [
			String(instance.id), _vec(instance.transform.origin), String(instance.parcel_id),
			instance.revision, _signature(instance),
		])
	rows.sort()
	return "n=%d %s" % [registry.get_count(), "|".join(rows)]


func _signature(instance: BuildingInstance) -> int:
	return instance.blueprint.get_signature() if instance.blueprint != null else 0


func _history_key() -> String:
	return "undo=%d redo=%d" % [CommandStack.get_undo_count(), CommandStack.get_redo_count()]


func _mesh_hash(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var value := 0
	for index in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(index)
		var blob := var_to_bytes([
			mesh.surface_get_name(index), arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX],
		])
		value = hash([value, _bytes_key(blob)])
	return value


func _bytes_key(blob: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(blob).sha256_text()


func _surface_triangles(mesh: ArrayMesh, surface_name: String) -> int:
	if mesh == null:
		return 0
	var count := 0
	for index in mesh.get_surface_count():
		if mesh.surface_get_name(index) != surface_name:
			continue
		var arrays := mesh.surface_get_arrays(index)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		count += int(indices.size() / 3)
	return count


func _child_names(parent: Node3D) -> Array:
	var names: Array = []
	for child in parent.get_children():
		names.append(String(child.name))
	return names


func _child_mesh(parent: Node3D, child_name: String) -> ArrayMesh:
	var child := parent.get_node_or_null(NodePath(child_name))
	if child is MeshInstance3D:
		return (child as MeshInstance3D).mesh
	return null


## [tops, risers] of the road sidewalk inside the cut interval, same criterion as
## tests/test_bc52_curb.gd. 0/0 means the cut is present.
func _in_cut_count(mesh: ArrayMesh, cut_start: float, cut_end: float, side: int) -> int:
	if mesh == null:
		return -1
	var tops := 0
	var risers := 0
	for index in mesh.get_surface_count():
		if mesh.surface_get_name(index) != "sidewalk":
			continue
		var arrays := mesh.surface_get_arrays(index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var centroid := (a + b + c) / 3.0
			if centroid.x <= cut_start + 0.02 or centroid.x >= cut_end - 0.02:
				continue
			if centroid.z * float(side) <= 0.0:
				continue
			var lateral := absf(centroid.z)
			var highest := maxf(a.y, maxf(b.y, c.y))
			var lowest := minf(a.y, minf(b.y, c.y))
			if absf(lateral - 5.8) < 0.02 and highest - lowest > 0.05:
				risers += 1
			elif lateral > 5.8 + 0.02 and lateral < 7.8 - 0.02 and lowest > 0.1:
				tops += 1
	return tops + risers


func _relief(points: PackedVector2Array) -> float:
	return _max_height(points) - _min_height(points)


func _min_height(points: PackedVector2Array) -> float:
	var value := INF
	for point in points:
		value = minf(value, canvas.get_height_at(point.x, point.y))
	for index in points.size():
		var middle := (points[index] + points[(index + 1) % points.size()]) * 0.5
		value = minf(value, canvas.get_height_at(middle.x, middle.y))
	return value


func _max_height(points: PackedVector2Array) -> float:
	var value := -INF
	for point in points:
		value = maxf(value, canvas.get_height_at(point.x, point.y))
	for index in points.size():
		var middle := (points[index] + points[(index + 1) % points.size()]) * 0.5
		value = maxf(value, canvas.get_height_at(middle.x, middle.y))
	return value


func _vec(value: Vector3) -> String:
	return "%.2f,%.2f" % [value.x, value.z]


func _first_building_id() -> StringName:
	var all := registry.get_all()
	if all.is_empty():
		return &""
	return all[0].id


func _parcel_has(id: StringName, protected_only: bool) -> bool:
	var parcel := parcels.get_parcel(id)
	if parcel == null:
		return false
	var ids := parcel.get_building_ids()
	var protected := parcel.get_protected_building_ids()
	return not ids.is_empty() and (not protected_only or not protected.is_empty())


func _toast_contains(text: String) -> bool:
	for message in toasts:
		if message.to_lower().contains(text.to_lower()):
			return true
	return false


func _has_event(prefix: String) -> bool:
	for event in events:
		if event.begins_with(prefix):
			return true
	return false


func _var_has(label: String, value: bool) -> void:
	_out("PROTO", "%s=%s" % [label, str(value)])


# --- output ------------------------------------------------------------------


func _case(name: String) -> void:
	_out("CASE", name)


func _verify(label: String, ok: bool) -> void:
	checks += 1
	if ok:
		_pass(label)
	else:
		_fail(label)


func _pass(label: String) -> void:
	print("BC5R PASS   %s" % label)


func _fail(label: String) -> void:
	defects += 1
	print("BC5R DEFECT %s" % label)


func _out(kind: String, text: String) -> void:
	print("BC5R %-6s %s" % [kind, text])
