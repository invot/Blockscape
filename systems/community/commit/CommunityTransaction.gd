class_name CommunityTransaction
extends RefCounted
## CP4.1 - one community commit as one rollback-safe transaction (DESIGN.md §8, §9).
##
## `prepare(plan, evaluation, world)` is the read-only half: it runs the four gates,
## takes the evaluator's quote (int cents, the same function the HUD shows), and stages
## the two payloads commit will write - road batch rows and **id-free** parcel rows
## (DESIGN §12 fields, no `ZoneParcel` yet). Nothing is allocated and the plan is not
## mutated: opening the confirm, re-quoting after a stale revision, or refusing a quote
## must not advance `Ids` or stamp an id on a draft the player may never commit.
##
## `apply()` writes them in the DESIGN §8 order - roads, parcels, registry, treasury -
## and undoes every earlier write when a later one fails, so a refused commit leaves the
## world exactly as it found it and no listener ever sees half a community. `revert()`
## and `reapply()` are the undo/redo halves: they restore the captured states instead of
## re-deriving them, so the segment ids, node ids and parcel ids are identical.
##
## Seams are late-bound: `&"road_batch"` (lane R) and `&"parcels"` (lane Z) are read from
## the ServiceLocator at apply time, and every call tolerates a missing service with a
## refusal rather than a crash. No command is committed here (contract §4.4): the command
## owns the CommandStack entry and the money record; this object owns the writes.

const ROAD_BATCH_KEY := &"road_batch"
const PARCELS_KEY := &"parcels"
const COMMUNITIES_KEY := &"communities"
const CHARGE_REASON := "Community built: %s"
const REFUND_REASON := "Community undone: %s"

## Result keys of `prepare()`, frozen for the commit command and the HUD (CP4.4).
const PREPARED_KEYS: Array[StringName] = [
	&"ok", &"reason", &"quote", &"issues", &"road_edges", &"parcels", &"entry",
	&"revisions", &"lot_keys", &"counts", &"site",
]

var _prepared: Dictionary = {}
var _state: Dictionary = {}
var _applied := false


# --- quote ------------------------------------------------------------------

## The revision pair a commit is only valid against. A caller that sees any of these
## move re-prepares (and refuses when the quote or the issue set moved with it).
static func current_revisions() -> Dictionary:
	var parcels_revision := 0
	var parcels: Object = ServiceLocator.get_service(PARCELS_KEY)
	if parcels != null and parcels.has_method("get_revision"):
		parcels_revision = int(parcels.call("get_revision"))
	var buildings_revision := 0
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method("get_revision"):
		buildings_revision = int(buildings.call("get_revision"))
	return {
		"roads": RoadService.get_revision(),
		"parcels": parcels_revision,
		"terrain": TerrainService.get_revision(),
		# CP5.1: a building placed after the quote changes what a revision may touch.
		"buildings": buildings_revision,
	}


## The read-only half. No ids, no plan mutation: the accepted `apply()` allocates the
## community and parcel ids once, inside the execution that charges the treasury.
static func prepare(
	plan: CommunityPlan, evaluation: Dictionary, world: Dictionary = {}
) -> Dictionary:
	var out := {
		"ok": false,
		"reason": "",
		"quote": {"items": [], "total_cents": 0, "revision": 0},
		"issues": [] as Array[Dictionary],
		"road_edges": [] as Array[Dictionary],
		"parcels": [] as Array[ZoneParcel],
		"entry": {},
		"revisions": current_revisions(),
		"lot_keys": [] as Array[StringName],
		"counts": {"lots": 0, "roads": 0},
	}
	if plan == null:
		out["reason"] = "There is no plan to commit."
		return out
	if not plan.is_closed():
		out["reason"] = "Close the area before committing."
		return out
	var quote := _quote_of(evaluation.get("quote", {}))
	var graph := _dict(evaluation.get("street_graph", {}))
	var road_edges := _road_edges(graph)
	var parcel_rows := _parcel_rows(evaluation, graph)
	var issues := ValidationGates.run(evaluation, _gate_world(plan, world))
	out["plan"] = plan
	out["quote"] = quote
	out["issues"] = issues
	out["road_edges"] = road_edges
	out["parcels"] = parcel_rows
	out["entry"] = _road_entry(evaluation)
	out["site"] = SiteGrading.community_site(evaluation)
	out["counts"] = {
		"lots": parcel_rows.size(),
		"roads": road_edges.size(),
		"street_m": float(quote.get("new_street_m", 0.0)),
	}
	if road_edges.is_empty() and parcel_rows.is_empty():
		out["reason"] = "This plan builds no roads and no lots."
		return out
	if ValidationGates.has_blocking(issues):
		var first := ValidationGates.blocking(issues)[0]
		out["reason"] = str(first.get("reason", "The plan has a blocking issue."))
		return out
	out["ok"] = true
	return out


# --- writes -----------------------------------------------------------------

## Build the community. Returns `{ok, reason}`; on failure nothing it wrote survives,
## the id counters are put back exactly, and no listener saw anything (publication is
## deferred until every write, including the charge, has landed).
func apply(prepared: Dictionary, registry: CommunityRegistry = null) -> Dictionary:
	if _applied:
		return {"ok": true, "reason": ""}
	_prepared = prepared if not prepared.is_empty() else _prepared
	if _prepared.is_empty() or not bool(_prepared.get("ok", false)):
		return _refuse(str(_prepared.get("reason", "There is nothing to commit.")))
	var plan: CommunityPlan = _prepared.get("plan") as CommunityPlan
	var total := int(_quote_of(_prepared.get("quote", {})).get("total_cents", 0))
	var road_edges: Array = _prepared.get("road_edges", [])
	var rows: Array = _prepared.get("parcels", [])

	var roads: Object = ServiceLocator.get_service(ROAD_BATCH_KEY)
	if roads == null or not roads.has_method("apply"):
		return _refuse("Something went wrong, so nothing was built. Save, reload and try again.")
	var lots: Object = ServiceLocator.get_service(PARCELS_KEY)
	if lots == null or not lots.has_method("register_batch"):
		return _refuse("Something went wrong, so nothing was built. Save, reload and try again.")
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(COMMUNITIES_KEY) as CommunityRegistry
	if book == null:
		return _refuse("Something went wrong, so nothing was built. Save, reload and try again.")

	# Allocation happens here, inside the accepted execution, never in `prepare()`: a
	# quoted-but-cancelled confirm and a refused quote move neither the counters nor the
	# draft. Both go back exactly when a later write fails.
	var ids_before := Ids.snapshot()
	var plan_id_before := plan.id if plan != null else &""
	if plan != null and plan.id == &"":
		plan.id = Ids.next(&"community")
		if plan.id == &"":
			_restore_ids(ids_before, plan, plan_id_before)
			return _refuse("Something went wrong, so nothing was built. Save, reload and try again.")
	var parcels: Array[ZoneParcel] = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var parcel := _parcel_from_row(raw as Dictionary, plan.id if plan != null else &"")
		if parcel == null:
			_restore_ids(ids_before, plan, plan_id_before)
			return _refuse("Something went wrong, so nothing was built. Save, reload and try again.")
		parcels.append(parcel)

	# Deferred publication: the graph and the lots are written silently, the charge is the
	# last write, and only then does anything announce. The first listener to run already
	# sees roads, lots, registry and treasury finished.
	var deferred := roads.has_method("apply_deferred") and lots.has_method("register_batch_deferred")
	# Earthworks first, so the streets and lots are laid on the graded ground.
	var grading: Variant = SiteGrading.apply_to_terrain(_prepared.get("site", {}))
	var road_result: Variant = roads.call("apply_deferred" if deferred else "apply", road_edges)
	if not (road_result is Dictionary) or not bool((road_result as Dictionary).get("ok", false)):
		var reason := "The streets could not be built."
		if road_result is Dictionary:
			reason = str((road_result as Dictionary).get("reason", reason))
		SiteGrading.undo(grading)
		_restore_ids(ids_before, plan, plan_id_before)
		return _refuse(reason)
	var road_state: Dictionary = road_result
	_state = {
		"road_before": road_state.get("before_state", {}),
		"road_after": road_state.get("after_state", {}),
		"key_to_segment_ids": _copy_map(road_state.get("key_to_segment_ids", {})),
		"key_to_node_ids": _copy_map(road_state.get("key_to_node_ids", {})),
		"before_revision": int(road_state.get("before_revision", -1)),
		"after_revision": int(road_state.get("after_revision", -1)),
		"parcel_ids": [],
		"parcels": parcels,
		"registry_previous": {},
		"replacing": false,
		"charged_cents": total,
		"plan_was_committed": plan != null and plan.is_committed,
		"plan_key_maps": _plan_key_maps(plan),
		"plan_id_before": plan_id_before,
		"ids_before": ids_before,
		"deferred": deferred,
		"plan": plan,
		"grading": grading,
	}
	# CP6.1: the zoning lane's optional `communities` section is a second provider. A
	# community row with the plan's id makes the committed lots one zoning community and
	# is what ParcelManager saves under `&"parcels"`; without it the second provider stays
	# empty. Written before the lots so an enforcing manager already sees the area.
	var community := upsert_zoning_community(lots, plan)
	_state["community"] = community
	if not bool(community.get("ok", false)):
		return _rollback_roads("The community could not be zoned.")
	if not bool(lots.call("register_batch_deferred" if deferred else "register_batch", parcels)):
		return _rollback_roads("The lots could not be registered.")
	var parcel_ids: Array[StringName] = []
	for parcel in parcels:
		if parcel is ZoneParcel:
			parcel_ids.append((parcel as ZoneParcel).id)
	_state["parcel_ids"] = parcel_ids
	_state["registry"] = book
	var stored := plan.duplicate_plan()
	stored.is_committed = true
	stored.is_draft = false
	stored.key_to_segment_ids = _copy_map(road_state.get("key_to_segment_ids", {}))
	stored.key_to_node_ids = _copy_map(road_state.get("key_to_node_ids", {}))
	stored.key_to_parcel_ids = _parcel_key_map(parcels)
	var replacing := book.has_community(stored.id)
	var registered := false
	if replacing:
		var previous := book.get_community(stored.id)
		_state["registry_previous"] = previous.duplicate_plan().to_save_dict() if previous != null else {}
		_state["replacing"] = true
		registered = book.replace(stored)
	else:
		registered = book.add(stored)
	if not registered:
		return _rollback_all("The community could not be stored.")

	var reason := CHARGE_REASON % stored.name
	if total > 0 and not EconomyManager.deduct(total, reason):
		return _rollback_all("The treasury cannot cover the quote.")
	if plan != null:
		plan.is_committed = true
		plan.is_draft = false
		plan.key_to_segment_ids = _copy_map(road_state.get("key_to_segment_ids", {}))
		plan.key_to_node_ids = _copy_map(road_state.get("key_to_node_ids", {}))
		plan.key_to_parcel_ids = _parcel_key_map(parcels)
	if deferred:
		lots.call("announce_batch", parcel_ids)
		_publish_roads(roads)
	_applied = true
	return {"ok": true, "reason": ""}


## Exactly the reverse of `apply()`, in reverse order: treasury, registry, parcels,
## roads. The one fallible write (the road state guard) runs last, after every check
## that can refuse, so a stale road graph leaves the other three untouched.
func revert() -> bool:
	if not _applied:
		return false
	var plan: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(PARCELS_KEY)
	var book: CommunityRegistry = _state.get("registry") as CommunityRegistry
	var ids := _state.get("parcel_ids", []) as Array
	# Validate everything first: a half-removed community is worse than a refused undo.
	if lots != null:
		for id in ids:
			var parcel := lots.call("get_parcel", id) as ZoneParcel
			if parcel == null:
				return false
			if lots is ParcelManager and lots.enforce_communities and not parcel.building_ids.is_empty():
				EventBus.toast.emit(1, "Remove the buildings before undoing this community.")
				return false
	if book == null or plan == null:
		return false
	if not bool(_state.get("replacing", false)) and not book.has_community(plan.id):
		return false
	var roads: Object = ServiceLocator.get_service(ROAD_BATCH_KEY)
	if roads == null or not roads.has_method("revert"):
		return false
	var charged := int(_state.get("charged_cents", 0))
	if not bool(roads.call("revert", _state.get("road_before", {}))):
		return false
	SiteGrading.undo(_state.get("grading"))
	if bool(_state.get("replacing", false)):
		var previous: Variant = _state.get("registry_previous", {})
		if previous is Dictionary and not (previous as Dictionary).is_empty():
			book.replace(CommunityPlan.from_save_dict(previous as Dictionary))
	else:
		book.remove(plan.id)
	if lots != null and not ids.is_empty():
		lots.call("remove_batch", ids)
	restore_zoning_community(lots, _state.get("community", {}))
	if charged > 0:
		EconomyManager.credit(charged, REFUND_REASON % plan.name)
	plan.is_committed = bool(_state.get("plan_was_committed", false))
	_restore_plan_key_maps(plan)
	_applied = false
	return true


## Redo: the stored after-states, not a re-derivation, so every id is the same one.
func reapply() -> bool:
	if _applied:
		return true
	if _state.is_empty():
		return false
	var plan: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(PARCELS_KEY)
	var book: CommunityRegistry = _state.get("registry") as CommunityRegistry
	var parcels: Array = _state.get("parcels", [])
	if plan == null or lots == null or book == null:
		return false
	var ids := _state.get("parcel_ids", []) as Array
	for id in ids:
		if lots.call("get_parcel", id) != null:
			return false
	var roads: Object = ServiceLocator.get_service(ROAD_BATCH_KEY)
	if roads == null or not roads.has_method("reapply"):
		return false
	# Same deferred publication as `apply()`: a redo rebuilds the whole world silently
	# and announces once, so the first listener of a redo sees the finished community.
	var deferred := roads.has_method("reapply_deferred") and lots.has_method("register_batch_deferred")
	SiteGrading.redo(_state.get("grading"))
	if not bool(roads.call("reapply_deferred" if deferred else "reapply", _state.get("road_after", {}))):
		SiteGrading.undo(_state.get("grading"))
		return false
	var community := upsert_zoning_community(lots, plan)
	if not bool(community.get("ok", false)):
		roads.call("revert", _state.get("road_before", {}))
		_cancel_road_publish(roads)
		SiteGrading.undo(_state.get("grading"))
		return false
	if not bool(lots.call("register_batch_deferred" if deferred else "register_batch", parcels)):
		roads.call("revert", _state.get("road_before", {}))
		_cancel_road_publish(roads)
		SiteGrading.undo(_state.get("grading"))
		restore_zoning_community(lots, _state.get("community", {}))
		return false
	var stored := plan.duplicate_plan()
	stored.is_committed = true
	stored.is_draft = false
	stored.key_to_segment_ids = _copy_map(_state.get("key_to_segment_ids", {}))
	stored.key_to_node_ids = _copy_map(_state.get("key_to_node_ids", {}))
	stored.key_to_parcel_ids = _parcel_key_map(parcels)
	var registered := false
	if bool(_state.get("replacing", false)):
		registered = book.replace(stored)
	else:
		registered = book.add(stored)
	if not registered:
		_unstage_parcels(lots, ids, deferred)
		roads.call("revert", _state.get("road_before", {}))
		_cancel_road_publish(roads)
		SiteGrading.undo(_state.get("grading"))
		restore_zoning_community(lots, _state.get("community", {}))
		return false
	var charged := int(_state.get("charged_cents", 0))
	if charged > 0 and not EconomyManager.deduct(charged, CHARGE_REASON % stored.name):
		book.remove(stored.id)
		_unstage_parcels(lots, ids, deferred)
		roads.call("revert", _state.get("road_before", {}))
		_cancel_road_publish(roads)
		SiteGrading.undo(_state.get("grading"))
		restore_zoning_community(lots, _state.get("community", {}))
		return false
	plan.is_committed = true
	plan.is_draft = false
	plan.key_to_segment_ids = _copy_map(_state.get("key_to_segment_ids", {}))
	plan.key_to_node_ids = _copy_map(_state.get("key_to_node_ids", {}))
	plan.key_to_parcel_ids = _parcel_key_map(parcels)
	if deferred:
		lots.call("announce_batch", ids)
		_publish_roads(roads)
	_applied = true
	return true


func has_applied() -> bool:
	return _applied


func charged_cents() -> int:
	return int(_state.get("charged_cents", 0))


## The ids this transaction actually committed. Empty before an accepted `apply()`,
## because `prepare()` allocates nothing.
func parcel_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _state.get("parcel_ids", []) as Array:
		out.append(StringName(str(id)))
	return out


func get_prepared() -> Dictionary:
	return _prepared.duplicate(true)


# --- rollback ---------------------------------------------------------------

## Put a refused attempt's ids and draft back. The counters only move inside an
## accepted `apply()`, so rewinding them here cannot take an id from anyone else.
func _restore_ids(table: Dictionary, plan: CommunityPlan, plan_id_before: StringName) -> void:
	# Called only from a live attempt (the local snapshot, or `_state` while it is set),
	# so an empty table really does mean "no counters yet".
	Ids.restore(table)
	if plan != null and plan_id_before == &"":
		plan.id = &""


## Publish a deferred road batch. A service without the deferred API already published
## inside `apply()`, so the call is skipped rather than emitted twice.
func _publish_roads(roads: Object) -> void:
	if roads != null and roads.has_method("publish"):
		roads.call("publish")


func _cancel_road_publish(roads: Object) -> void:
	if roads != null and roads.has_method("cancel_publish"):
		roads.call("cancel_publish")


## Take staged lots back without announcing them when the commit rolled back before it
## published; a non-deferred service was already announced, so it gets the normal undo.
func _unstage_parcels(lots: Object, ids: Array, deferred: bool) -> void:
	if lots == null:
		return
	if deferred and lots.has_method("remove_batch_deferred"):
		lots.call("remove_batch_deferred", ids)
	elif not deferred and lots.has_method("remove_batch"):
		lots.call("remove_batch", ids)


func _rollback_roads(reason: String) -> Dictionary:
	var roads: Object = ServiceLocator.get_service(ROAD_BATCH_KEY)
	if roads != null and roads.has_method("revert"):
		roads.call("revert", _state.get("road_before", {}))
	_cancel_road_publish(roads)
	SiteGrading.undo(_state.get("grading"))
	var plan: CommunityPlan = _state.get("plan") as CommunityPlan
	restore_zoning_community(ServiceLocator.get_service(PARCELS_KEY), _state.get("community", {}))
	_restore_ids(
		_state.get("ids_before", {}) as Dictionary, plan,
		StringName(_state.get("plan_id_before", &""))
	)
	if plan != null:
		_restore_plan_key_maps(plan)
		plan.is_committed = bool(_state.get("plan_was_committed", false))
	_state = {}
	return _refuse(reason)


func _rollback_all(reason: String) -> Dictionary:
	var plan: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(PARCELS_KEY)
	var book: CommunityRegistry = _state.get("registry") as CommunityRegistry
	var roads: Object = ServiceLocator.get_service(ROAD_BATCH_KEY)
	if book != null and plan != null and book.has_community(plan.id):
		if bool(_state.get("replacing", false)):
			var previous: Variant = _state.get("registry_previous", {})
			if previous is Dictionary and not (previous as Dictionary).is_empty():
				book.replace(CommunityPlan.from_save_dict(previous as Dictionary))
		else:
			book.remove(plan.id)
	var ids := _state.get("parcel_ids", []) as Array
	if lots != null and not ids.is_empty():
		_unstage_parcels(lots, ids, bool(_state.get("deferred", false)))
	if roads != null and roads.has_method("revert"):
		roads.call("revert", _state.get("road_before", {}))
	_cancel_road_publish(roads)
	SiteGrading.undo(_state.get("grading"))
	restore_zoning_community(lots, _state.get("community", {}))
	if plan != null:
		_restore_plan_key_maps(plan)
		plan.is_committed = bool(_state.get("plan_was_committed", false))
	_restore_ids(_state.get("ids_before", {}) as Dictionary, plan, StringName(_state.get("plan_id_before", &"")))
	_state = {}
	return _refuse(reason)


func _refuse(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


# --- payloads ---------------------------------------------------------------

static func _quote_of(source: Variant) -> Dictionary:
	var rows := _dict(source)
	var total := int(rows.get("total_cents", 0))
	var items: Variant = rows.get("items", [])
	return {
		"items": (items as Array).duplicate(true) if items is Array else [],
		"total_cents": maxi(total, 0),
		"revision": int(rows.get("revision", 0)),
		"new_street_m": float(rows.get("new_street_m", 0.0)),
		"new_path_m": float(rows.get("new_path_m", 0.0)),
		"lots": int(rows.get("lots", 0)),
		"junctions": int(rows.get("junctions", 0)),
	}


## Street graph edges as lane R's batch rows. The whole graph's node table rides on
## every row, so the batch resolves `a`/`b` (and an entry's external node) without the
## planner importing `systems/roads`.
##
## Adopted roads (`source == &"existing"`, or a row that names `existing_segment_id`)
## are sent too, marked `existing`: the batch neither rebuilds nor charges them and maps
## the key back to the segment that is already on the network. That is the CP4.2
## handoff: a committed plan's `key_to_segment_ids` names the adopted span, and the
## treasury never pays twice for it.
static func _road_edges(graph: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var arms := {}
	for raw in _rows(graph.get("edges", [])):
		for end in ["a", "b"]:
			var node_key := StringName(str(raw.get(end, &"")))
			arms[node_key] = int(arms.get(node_key, 0)) + 1
	var nodes: Array[Dictionary] = []
	for raw in _rows(graph.get("nodes", [])):
		var node: Dictionary = raw.duplicate()
		# A dead end is built as the turning head the lots around it were cut for.
		if StringName(str(node.get("kind", &""))) == &"bulb" \
				and int(arms.get(StringName(str(node.get("key", &""))), 0)) == 1:
			node["turnaround_m"] = BlockExtractor.TURNING_HEAD_RADIUS_M
		nodes.append(node)
	for raw in _rows(graph.get("edges", [])):
		var edge: Dictionary = raw
		var source := StringName(str(edge.get("source", &"generated")))
		var existing_id := StringName(str(edge.get("existing_segment_id", &"")))
		var existing := source == &"existing" or not existing_id.is_empty()
		var key := StringName(str(edge.get("key", &"")))
		if key == &"":
			continue
		var points := _polygon(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			continue
		var row := {
			"key": key,
			"a": StringName(str(edge.get("a", &""))),
			"b": StringName(str(edge.get("b", &""))),
			"a_pos": points[0],
			"b_pos": points[points.size() - 1],
			"class": StringName(str(edge.get("class", &"local"))),
			"profile_id": StringName(str(edge.get("profile_id", &"street"))),
			"is_curve": bool(edge.get("is_curve", false)),
			"bulge": float(edge.get("bulge", 0.0)),
			"points": points,
			"source": source,
			"existing_segment_id": existing_id,
			"existing": existing,
			"nodes": nodes.duplicate(true),
		}
		out.append(row)
	return out


static func _road_entry(evaluation: Dictionary) -> Dictionary:
	for raw in _rows(evaluation.get("entries", [])):
		var entry: Dictionary = raw
		if StringName(str(entry.get("mode", &""))) != &"road":
			continue
		return {
			"id": StringName(str(entry.get("id", &""))),
			"pos": entry.get("pos", Vector2.ZERO),
			"linked": bool(entry.get("linked", false)),
			"external_node_id": StringName(str(entry.get("external_node_id", &""))),
		}
	return {}


## Every buildable lot as an **id-free** row carrying the DESIGN §12 fields. Non-lot
## items (gaps, paths, zone commons) are not parcels. `apply()` turns each row into a
## `ZoneParcel` with a fresh `Ids.next(&"parcel")` id, so quoting allocates nothing.
static func _parcel_rows(evaluation: Dictionary, graph: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in _rows(evaluation.get("lots", [])):
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		var row := parcel_row(lot, graph)
		if not row.is_empty():
			out.append(row)
	return out


## One evaluation lot as the id-free parcel row `apply()` and the revision command
## consume: the canonical outline plus every DESIGN §12 field. `{}` when the lot has no
## usable outline. Public so CP5.1 builds new and rebuilt lots from the same conversion
## the commit uses (one source for frontage/access normals).
static func parcel_row(lot: Dictionary, graph: Dictionary) -> Dictionary:
	var polygon := _polygon(lot.get("polygon", PackedVector2Array()))
	var clean := ZoneParcel.canonical_outline(polygon, 0.0)
	if clean.is_empty():
		return {}
	var frontage_dir := _edge_dir(graph, lot.get("frontage_edge", &""), clean)
	# A street that bends has no single direction; the lot's own front does.
	var front: Variant = lot.get("front_dir", null)
	if frontage_dir != Vector2.ZERO and front is Vector2 and not (front as Vector2).is_zero_approx():
		frontage_dir = (front as Vector2).normalized()
	var access_edge := StringName(str(lot.get("access_edge", &"")))
	var frontage_edge := StringName(str(lot.get("frontage_edge", &"")))
	var setbacks: Variant = lot.get("setbacks_m", null)
	return {
		"polygon": clean,
		"zone": clampi(int(lot.get("zone", 0)), 0, ZoneParcel.Zone.size() - 1),
		"lot_key": StringName(str(lot.get("key", &""))),
		"garage": StringName(str(lot.get("garage", &""))),
		"pinned": bool(lot.get("pinned", false)),
		"setbacks_m": setbacks if setbacks is Vector3 else Vector3.ZERO,
		"frontage_dir": frontage_dir,
		"access_dir": (
			frontage_dir if access_edge == frontage_edge
			else _edge_dir(graph, access_edge, clean)
		),
	}


## The evaluator's street graph rows as lane R's batch rows (CP4.1 payload), public so a
## revision re-uses the exact same conversion.
static func road_edges(evaluation: Dictionary) -> Array[Dictionary]:
	return _road_edges(_dict(evaluation.get("street_graph", {})))


## Every buildable lot of an evaluation as id-free rows, in evaluation order.
static func parcel_rows(evaluation: Dictionary) -> Array[Dictionary]:
	return _parcel_rows(evaluation, _dict(evaluation.get("street_graph", {})))


## An id-free row as a `ZoneParcel`. The id is allocated here, at the only moment a
## community is actually being built.
static func parcel_from_row(row: Dictionary, community_id: StringName) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = Ids.next(&"parcel")
	if parcel.id == &"":
		return null
	if not fill_parcel(parcel, row, community_id):
		return null
	return parcel


## Write an id-free row into `parcel` (existing or new) without allocating an id. A
## revision reuses this so a reshaped lot keeps the id it was committed with.
static func fill_parcel(parcel: ZoneParcel, row: Dictionary, community_id: StringName) -> bool:
	if parcel == null:
		return false
	var polygon: Variant = row.get("polygon", PackedVector2Array())
	if not (polygon is PackedVector2Array) or (polygon as PackedVector2Array).size() < 3:
		return false
	if not parcel.assign_polygon(polygon as PackedVector2Array, 0.0):
		return false
	parcel.zone = int(row.get("zone", 0)) as ZoneParcel.Zone
	parcel.provenance = ZoneParcel.PROVENANCE_FRONTAGE
	parcel.community_id = community_id
	parcel.lot_key = StringName(str(row.get("lot_key", &"")))
	parcel.garage = StringName(str(row.get("garage", &"")))
	parcel.pinned = bool(row.get("pinned", false))
	var setbacks: Variant = row.get("setbacks_m", null)
	parcel.setbacks_m = setbacks if setbacks is Vector3 else Vector3.ZERO
	var frontage: Variant = row.get("frontage_dir", Vector2.ZERO)
	parcel.frontage_dir = frontage if frontage is Vector2 else Vector2.ZERO
	var access: Variant = row.get("access_dir", Vector2.ZERO)
	parcel.access_dir = access if access is Vector2 else Vector2.ZERO
	return true


## One row from `parcel_rows()` as the `ZoneParcel` the commit takes.
static func _parcel_from_row(row: Dictionary, community_id: StringName) -> ZoneParcel:
	return parcel_from_row(row, community_id)


## CP6.1: add or replace the zoning community row for a committed plan. Returns
## `{ok, previous, index, id}`; `previous` is the row that was there (a revision of an
## existing community), so a rollback or undo can restore it exactly. A lane-Z service
## without the community methods is tolerated: the planner still commits, only the second
## provider stays empty (an early checkout/test double).
static func upsert_zoning_community(lots: Object, plan: CommunityPlan) -> Dictionary:
	var out := {"ok": true, "previous": {}, "index": -1, "id": &""}
	if lots == null or plan == null or plan.id == &"":
		return out
	if not lots.has_method("add_community") or not lots.has_method("remove_community"):
		return out
	out["id"] = plan.id
	if lots.has_method("get_community"):
		var previous: Variant = lots.call("get_community", plan.id)
		if previous is Dictionary:
			out["previous"] = (previous as Dictionary).duplicate(true)
	if lots.has_method("get_community_index"):
		out["index"] = int(lots.call("get_community_index", plan.id))
	var polygon := _clean_ring(WorldSnapshot.plan_polygon(plan))
	if not (out["previous"] as Dictionary).is_empty():
		if lots is ParcelManager and lots.enforce_communities:
			for site in lots.community_parcels(plan.id):
				if not ParcelManager.contains_outline(polygon, site.get_polygon()):
					out["ok"] = false
					return out
		lots.call("remove_community", plan.id)
	var made := StringName(str(lots.call("add_community", polygon, plan.name, plan.id)))
	if made == &"":
		# `add_community()` clips through Godot's polygon boolean, which can return nothing for a
		# long arc-sampled ring that already lies wholly inside the district. Then there is
		# nothing to clip: append the exact ring instead of losing the community row.
		if _inside_rect(polygon, GridManager.get_bounds()) and absf(Geom2D.signed_area(polygon)) >= 25.0:
			var index := int(out["index"])
			if index < 0:
				index = int(lots.call("get_community_count"))
			var label := plan.name if not plan.name.is_empty() else "Community"
			var row := {"id": plan.id, "name": label, "polygon": Geom2D.to_ccw(polygon)}
			if bool(lots.call("insert_community", index, row)):
				made = plan.id
	if made == &"":
		_restore_community_row(lots, out)
		out["ok"] = false
	return out


## Arc-sampled boundary rings repeat a vertex at a station, and Godot's polygon clip
## returns nothing for a ring with a zero-length edge. Drop those repeats (and a closing
## duplicate) before the row is clipped to the district.
static func _inside_rect(points: PackedVector2Array, rect: Rect2) -> bool:
	if points.size() < 3:
		return false
	for point in points:
		if not rect.has_point(point):
			return false
	return true


static func _clean_ring(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in points:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(point) > 0.000001:
			out.append(point)
	while out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= 0.000001:
		out.remove_at(out.size() - 1)
	# Never decimate a corner. The tiler uses the full sampled boundary.
	return out


## Undo `upsert_zoning_community()`: remove the current row and put the captured one
## back at its original index, or leave the list empty when there was none.
static func restore_zoning_community(lots: Object, snapshot: Variant) -> void:
	if lots == null or not (snapshot is Dictionary):
		return
	var state: Dictionary = snapshot
	var id := StringName(str(state.get("id", &"")))
	if id != &"" and lots.has_method("remove_community"):
		lots.call("remove_community", id)
	_restore_community_row(lots, state)


static func _restore_community_row(lots: Object, state: Dictionary) -> void:
	var previous: Variant = state.get("previous", {})
	if not (previous is Dictionary) or (previous as Dictionary).is_empty():
		return
	if lots.has_method("insert_community"):
		lots.call("insert_community", int(state.get("index", 0)), previous)


## The outward normal of a lot's reference edge: perpendicular to the edge, pointing
## away from the lot centroid. Zero when the edge is not in the graph.
static func _edge_dir(graph: Dictionary, key: Variant, polygon: PackedVector2Array) -> Vector2:
	var edge_key := StringName(str(key))
	if edge_key == &"":
		return Vector2.ZERO
	for raw in _rows(graph.get("edges", [])):
		var edge: Dictionary = raw
		if StringName(str(edge.get("key", &""))) != edge_key:
			continue
		var points := _polygon(edge.get("points", PackedVector2Array()))
		if points.size() < 2 or polygon.size() < 3:
			return Vector2.ZERO
		var tangent := (points[points.size() - 1] - points[0]).normalized()
		if tangent.length_squared() <= 0.000001:
			return Vector2.ZERO
		var normal := Vector2(tangent.y, -tangent.x)
		var centroid := Vector2.ZERO
		for point in polygon:
			centroid += point
		centroid /= float(polygon.size())
		var outward := points[points.size() / 2] - centroid
		if normal.dot(outward) < 0.0:
			normal = -normal
		return normal.normalized()
	return Vector2.ZERO


## `{String(lot_key): String(id)}` for the parcels a commit/revision registered.
static func parcel_key_map(parcels: Array) -> Dictionary:
	return _parcel_key_map(parcels)


## A plan's three key-to-id maps as plain copies, for a command's undo record.
static func plan_key_maps(plan: CommunityPlan) -> Dictionary:
	return _plan_key_maps(plan)


## The gates' world dictionary with this plan's own ids excluded (a revision must not
## report an overlap with itself).
static func gate_world(plan: CommunityPlan, world: Dictionary) -> Dictionary:
	return _gate_world(plan, world)


## `{String(lot_key): [String(id)]}`. An id **array** per key, like the segment and node
## maps: `CommunityPlan._plain_key_map()` only saves ids for array values, so a scalar
## here would be dropped on the next save/load (and a revision would lose the parcel it
## must protect).
static func _parcel_key_map(parcels: Array) -> Dictionary:
	var out := {}
	for raw in parcels:
		var parcel := raw as ZoneParcel
		if parcel == null or parcel.lot_key == &"":
			continue
		out[String(parcel.lot_key)] = [String(parcel.id)]
	return out


static func _gate_world(plan: CommunityPlan, world: Dictionary) -> Dictionary:
	var out := world.duplicate(true)
	out["plan_id"] = plan.id
	if plan.is_committed:
		# A revision of a committed community is inside its own boundary. Gate 1 skips
		# the row by id, but the polygon list it also scans has no ids, so the plan's own
		# outline must come out of it or every revision reports "overlaps another
		# community" (found by the CP5.1 windowed scenario).
		_exclude_own_community(out, plan)
	if plan.params != null:
		out["lot_width_m"] = plan.params.lot_width_m
		out["lot_depth_m"] = plan.params.lot_depth_m
	if plan.is_committed:
		var ids: Array = []
		for value in plan.key_to_parcel_ids.values():
			# The map stores an id array per plan key (CP5.1); a scalar is still accepted
			# for a hand-built plan.
			if value is Array:
				for raw in value as Array:
					ids.append(StringName(str(raw)))
			else:
				ids.append(StringName(str(value)))
		out["exclude_parcel_ids"] = ids
	return out


static func _exclude_own_community(world: Dictionary, plan: CommunityPlan) -> void:
	var own := WorldSnapshot.plan_polygon(plan)
	if own.size() < 3:
		return
	var rows: Array = world.get("communities", []) if world.get("communities") is Array else []
	var polygons: Array = (
		world.get("community_polygons", []) if world.get("community_polygons") is Array else []
	)
	var kept_rows: Array = []
	var kept_polygons: Array = []
	for index in rows.size():
		var row: Variant = rows[index]
		var polygon: Variant = polygons[index] if index < polygons.size() else null
		var is_own := row is Dictionary and StringName(str((row as Dictionary).get("id", &""))) == plan.id
		if not is_own and polygon is PackedVector2Array and _same_polygon(
			polygon as PackedVector2Array, own
		):
			is_own = true
		if is_own:
			continue
		if row != null:
			kept_rows.append(row)
		if polygon != null:
			kept_polygons.append(polygon)
	world["communities"] = kept_rows
	world["community_polygons"] = kept_polygons


static func _same_polygon(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size() or a.size() < 3:
		return false
	for index in a.size():
		if a[index].distance_to(b[index]) > 0.01:
			return false
	return true


static func _plan_key_maps(plan: CommunityPlan) -> Dictionary:
	if plan == null:
		return {}
	return {
		"segments": _copy_map(plan.key_to_segment_ids),
		"nodes": _copy_map(plan.key_to_node_ids),
		"parcels": _copy_map(plan.key_to_parcel_ids),
	}


func _restore_plan_key_maps(plan: CommunityPlan) -> void:
	var maps: Dictionary = _state.get("plan_key_maps", {})
	plan.key_to_segment_ids = _copy_map(maps.get("segments", {}))
	plan.key_to_node_ids = _copy_map(maps.get("nodes", {}))
	plan.key_to_parcel_ids = _copy_map(maps.get("parcels", {}))


static func _copy_map(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {}
	var out := {}
	for key in (value as Dictionary).keys():
		var entry: Variant = (value as Dictionary)[key]
		out[str(key)] = entry.duplicate(true) if entry is Array else str(entry)
	return out


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _polygon(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw as Vector2)
	return out
