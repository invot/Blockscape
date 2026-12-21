class_name CommunityReviseCommand
extends EditorCommand
## CP5.1 - one committed community revised by one command (DESIGN.md §8).
##
## `execute()` re-checks the world the diff was prepared against, refuses a stale or
## blocked revision, charges **new streets, paths and lots only**, and applies the diff
## through lane R's road batch and lane Z's parcel batches. Removed infrastructure refunds
## nothing. `undo()` restores the previous plan, the previous road graph (same segment and
## node ids) and the previous parcels at their original indices; `redo()` puts the revision
## back with the same ids.
##
## Protection rules (DESIGN.md §8, CP5.1 prompt): a lot that holds a building may change
## attributes but never shape and may not be removed; a street with a building on it may
## not be moved or removed; adopted existing roads are never touched. `PlanDiff` raises
## those as blocking issues naming the building, each with a Focus fix.
##
## Atomicity follows CP4.1: roads and lots are written silently, the registry is written
## silently, the charge is the last write, and only then does one parcel batch and one
## road publication tell listeners. A rollback therefore never shows a half revision.

const COMMAND_NAME := &"community_revise"
const REFUSAL_STALE := "The plan or the world changed. Review the new quote and confirm again."
const REFUSAL_FUNDS := "Not enough funds: %s is needed."
const CHARGE_REASON := "Community revised: %s"
const REFUND_REASON := "Community revision undone: %s"

## The plan being revised: the session's live draft, carrying the committed id and maps.
var plan: CommunityPlan = null
## A copy of the committed plan the diff is measured against.
var previous_plan: CommunityPlan = null
## A `PlanDiff.diff()` result.
var diff: Dictionary = {}
## The next evaluation's street graph (lot rows are converted against it).
var graph: Dictionary = {}
## Revisions captured when the diff was prepared.
var expected: Dictionary = {}
## `func() -> Dictionary`, the session's revision prepare seam.
var prepare_callable: Callable = Callable()
var registry: CommunityRegistry = null

var _state: Dictionary = {}
var _refusal: String = ""
## True once `execute()` has written the revision. Kept true across `undo()`: the stack
## re-runs `execute()` for a redo, which must re-apply the stored states, not re-diff.
var _has_committed := false
var _is_reverted := false


func _init() -> void:
	super(COMMAND_NAME, 0)


func execute() -> bool:
	_refusal = ""
	if _has_committed:
		return _redo()
	if plan == null or plan.id == &"":
		return _refuse("There is no community to revise.")
	if diff.is_empty():
		return _refuse("The revision has not been prepared.")
	var current := CommunityTransaction.current_revisions()
	if _world_changed(current):
		if not prepare_callable.is_valid():
			return _refuse(REFUSAL_STALE)
		var again: Variant = prepare_callable.call()
		if not (again is Dictionary) or not bool((again as Dictionary).get("ok", false)):
			var reason := "The revision can no longer be committed."
			if again is Dictionary:
				reason = str((again as Dictionary).get("reason", reason))
			return _refuse(reason)
		var fresh: Dictionary = again
		var fresh_diff: Dictionary = fresh.get("diff", {}) if fresh.get("diff", {}) is Dictionary else {}
		if (
			int(fresh_diff.get("charge_cents", 0)) != int(diff.get("charge_cents", 0))
			or PlanDiff.signature(fresh_diff) != PlanDiff.signature(diff)
			or ValidationGates.signature(fresh.get("issues", [])) != ValidationGates.signature(diff.get("issues", []))
		):
			diff = fresh_diff
			graph = fresh.get("graph", {}) if fresh.get("graph", {}) is Dictionary else {}
			expected = fresh.get("revisions", {}) if fresh.get("revisions", {}) is Dictionary else {}
			return _refuse(REFUSAL_STALE)
		diff = fresh_diff
		graph = fresh.get("graph", {}) if fresh.get("graph", {}) is Dictionary else {}
		expected = fresh.get("revisions", {}) if fresh.get("revisions", {}) is Dictionary else {}
	var blocking := PlanDiff.blocking_issues(diff.get("issues", []))
	if not blocking.is_empty():
		return _refuse(str((blocking[0] as Dictionary).get("reason", "The revision is blocked.")))
	var total := maxi(int(diff.get("charge_cents", 0)), 0)
	cost_cents = -total
	if not EconomyManager.can_afford(total):
		return _refuse(REFUSAL_FUNDS % _money(total))
	var roads: Object = ServiceLocator.get_service(CommunityRoadEdit.ROAD_BATCH_KEY)
	var lots: Object = ServiceLocator.get_service(&"parcels")
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(&"communities") as CommunityRegistry
	if roads == null or lots == null or book == null:
		return _refuse("This community can't be changed right now. Save, reload and try again.")
	if not book.has_community(plan.id):
		return _refuse("This community no longer exists. Pick another one.")

	# Roads first: additions built silently, removed spans trimmed out of the captured
	# state, then installed through `revert()` (which refreshes the batch's own guard).
	var ids_before := Ids.snapshot()
	var captured := CommunityRoadEdit.capture(roads, _added_edges())
	if not bool(captured.get("ok", false)):
		Ids.restore(ids_before)
		return _refuse(str(captured.get("reason", "The streets could not be built.")))
	var road_state: Dictionary = captured.get("state", {})
	var remove_segment_ids := _remove_segment_ids()
	if not remove_segment_ids.is_empty():
		var trimmed := CommunityRoadEdit.trim(road_state, remove_segment_ids)
		if not CommunityRoadEdit.install(roads, trimmed):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse(REFUSAL_STALE)
		road_state = trimmed

	# Lots: the removed/reshaped/attribute-changed rows come back under their existing
	# ids; added lots get `Ids.next(&"parcel")` ids inside this accepted execution.
	var removed_ids := _parcel_ids_to_remove()
	var old_parcels: Array[ZoneParcel] = []
	var old_indices: Array[int] = []
	for id in removed_ids:
		var existing: Variant = lots.call("get_parcel", id)
		if not (existing is ZoneParcel):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("A lot in this revision no longer exists.")
		old_parcels.append((existing as ZoneParcel).duplicate_parcel())
		old_indices.append(int(lots.call("get_parcel_index", id)))
	# Attribute-only changes are written onto the existing parcel, never removed and
	# re-registered: a lot that holds a building keeps its parcel id (the building's
	# link), its registration index and its undo entry.
	var attributes_before: Array[Dictionary] = []
	var attributes_after: Array[Dictionary] = []
	for raw in _attribute_rows():
		var row: Dictionary = raw
		var attribute_id := StringName(str(row.get("parcel_id", &"")))
		var live: Variant = lots.call("get_parcel", attribute_id) if attribute_id != &"" else null
		if not (live is ZoneParcel):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("A built lot in this revision no longer exists.")
		var attribute_edge: Variant = row.get("edge", {})
		var values: Dictionary = (
			CommunityTransaction.parcel_row(attribute_edge as Dictionary, graph)
			if attribute_edge is Dictionary else {}
		)
		if values.is_empty() or not _same_outline(
			(live as ZoneParcel).get_polygon(), values.get("polygon", PackedVector2Array())
		):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("A revised lot has no usable outline.")
		attributes_before.append({"id": attribute_id, "values": _attributes_of(live as ZoneParcel)})
		attributes_after.append({"id": attribute_id, "values": _attributes_from_row(values)})
	var rebuilt: Array[ZoneParcel] = []
	for raw in _rebuild_rows():
		var row: Dictionary = raw
		var parcel_id := StringName(str(row.get("parcel_id", &"")))
		var current_parcel: Variant = lots.call("get_parcel", parcel_id)
		if not (current_parcel is ZoneParcel):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("A built lot in this revision no longer exists.")
		var rebuilt_parcel: ZoneParcel = (current_parcel as ZoneParcel).duplicate_parcel()
		var lot: Variant = row.get("edge", {})
		if not (lot is Dictionary) or not CommunityTransaction.fill_parcel(
			rebuilt_parcel, CommunityTransaction.parcel_row(lot as Dictionary, graph), plan.id
		):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("A revised lot has no usable outline.")
		rebuilt.append(rebuilt_parcel)
	var added: Array[ZoneParcel] = []
	for raw in (diff.get("lots", {}) as Dictionary).get("added", []) as Array:
		if not (raw is Dictionary):
			continue
		var added_row := CommunityTransaction.parcel_row(raw as Dictionary, graph)
		var parcel := CommunityTransaction.parcel_from_row(added_row, plan.id)
		if parcel == null:
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("A new lot '%s' could not be given an id (%d outline points)." % [
				str((raw as Dictionary).get("key", &"")),
				(added_row.get("polygon", PackedVector2Array()) as PackedVector2Array).size(),
			])
		added.append(parcel)
	var registered: Array[ZoneParcel] = []
	registered.append_array(rebuilt)
	registered.append_array(added)

	if not removed_ids.is_empty():
		var removed_now: Variant = lots.call("remove_batch_deferred", removed_ids)
		if not (removed_now is Array) or (removed_now as Array).size() != removed_ids.size():
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			Ids.restore(ids_before)
			return _refuse("The old lots could not be taken back.")
	var community := CommunityTransaction.upsert_zoning_community(lots, plan)
	if not bool(community.get("ok", false)):
		_restore_lots(lots, old_parcels, old_indices)
		CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
		Ids.restore(ids_before)
		return _refuse("The community's zoning area could not be updated.")
	if not registered.is_empty() and not bool(lots.call("register_batch_deferred", registered)):
		CommunityTransaction.restore_zoning_community(lots, community)
		_restore_lots(lots, old_parcels, old_indices)
		CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
		Ids.restore(ids_before)
		return _refuse("The revised lots could not be registered.")

	var maps := _maps_after(captured, registered)
	var stored := _stored_plan(maps)
	var previous := book.get_community(plan.id)
	if previous == null or not book.replace(stored):
		CommunityTransaction.restore_zoning_community(lots, community)
		_restore_lots(lots, old_parcels, old_indices)
		CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
		Ids.restore(ids_before)
		return _refuse("The community could not be stored.")

	if total > 0 and not EconomyManager.deduct(total, CHARGE_REASON % stored.name):
		book.replace(previous)
		CommunityTransaction.restore_zoning_community(lots, community)
		_restore_lots(lots, old_parcels, old_indices)
		CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
		Ids.restore(ids_before)
		return _refuse("The treasury cannot cover the revision.")

	# Nothing can refuse past this point, so the ground can be graded for what is new.
	var grading: Variant = SiteGrading.apply_to_terrain(_grading_site(captured, added, rebuilt))

	_state = {
		"grading": grading,
		"road_before": captured.get("before_state", {}),
		"road_after": road_state,
		"removed_parcels": old_parcels,
		"removed_indices": old_indices,
		"registered_parcels": registered,
		"attributes_before": attributes_before,
		"attributes_after": attributes_after,
		"registry_previous": previous.duplicate_plan().to_save_dict(),
		"community": community,
		"charge_cents": total,
		"maps_before": CommunityTransaction.plan_key_maps(plan),
		"maps_after": maps.duplicate(true),
		"plan": plan,
		"deferred": bool(captured.get("deferred", false)),
	}
	_apply_plan_maps(plan, maps)
	plan.is_committed = true
	plan.is_draft = false
	_apply_attribute_rows(lots, attributes_after)
	# One publication point: staged lot removals and additions, then the road graph.
	if not removed_ids.is_empty():
		lots.call("announce_removed_batch", removed_ids)
	lots.call("announce_batch", _parcel_ids(registered))
	if bool(captured.get("deferred", false)):
		CommunityRoadEdit.publish(roads)
	_has_committed = true
	return true


## Reverse of `execute()`: roads, then registry, then lots, then the refund. Every check
## that can refuse runs before the first write.
func undo() -> bool:
	if not _has_committed or _is_reverted:
		return false
	var plan_ref: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(&"parcels")
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(&"communities") as CommunityRegistry
	var roads: Object = ServiceLocator.get_service(CommunityRoadEdit.ROAD_BATCH_KEY)
	if plan_ref == null or lots == null or book == null or roads == null:
		return _fail_undo("This change can't be undone right now. Save, reload and try again.")
	if not book.has_community(plan_ref.id):
		return _fail_undo("This community no longer exists, so there is nothing to undo.")
	var registered: Array = _state.get("registered_parcels", [])
	for raw in registered:
		if raw is ZoneParcel and lots.call("get_parcel", (raw as ZoneParcel).id) == null:
			return _fail_undo("A revised lot no longer exists.")
		if lots is ParcelManager and lots.enforce_communities and raw is ZoneParcel:
			if not lots.get_parcel(raw.id).building_ids.is_empty():
				return _fail_undo("Remove the buildings on revised lots first.")
	if not bool(roads.call("revert", _state.get("road_before", {}))):
		EventBus.toast.emit(1, "The revision cannot be undone here; the roads changed.")
		return _fail_undo("Roads changed after this edit, so it can't be undone.")
	var charged := int(_state.get("charge_cents", 0))
	var previous: Variant = _state.get("registry_previous", {})
	if previous is Dictionary and not (previous as Dictionary).is_empty():
		book.replace(CommunityPlan.from_save_dict(previous as Dictionary))
	var returned: Variant = lots.call("remove_batch", _parcel_ids(registered))
	if returned is Array:
		_state["registered_parcels"] = returned
	SiteGrading.undo(_state.get("grading"))
	CommunityTransaction.restore_zoning_community(lots, _state.get("community", {}))
	_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
	_apply_attribute_rows(lots, _state.get("attributes_before", []))
	if charged > 0:
		EconomyManager.credit(charged, REFUND_REASON % plan_ref.name)
	var maps: Variant = _state.get("maps_before", {})
	_apply_plan_maps(plan_ref, maps if maps is Dictionary else {})
	plan_ref.is_committed = true
	plan_ref.is_draft = false
	cost_cents = 0
	_is_reverted = true
	return true


## Redo: the stored revision, with the same segment, node and parcel ids.
func redo() -> bool:
	var plan_ref: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(&"parcels")
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(&"communities") as CommunityRegistry
	var roads: Object = ServiceLocator.get_service(CommunityRoadEdit.ROAD_BATCH_KEY)
	if plan_ref == null or lots == null or book == null or roads == null:
		return false
	var registered: Array = _state.get("registered_parcels", [])
	var deferred := roads.has_method("reapply_deferred") and bool(_state.get("deferred", false))
	if not bool(roads.call("reapply_deferred" if deferred else "reapply", _state.get("road_after", {}))):
		return false
	var removed_ids := _ids_of(_state.get("removed_parcels", []))
	if not removed_ids.is_empty():
		var removed_now: Variant = lots.call("remove_batch_deferred", removed_ids)
		if not (removed_now is Array) or (removed_now as Array).size() != removed_ids.size():
			roads.call("revert", _state.get("road_before", {}))
			CommunityRoadEdit.publish(roads)
			return false
	var community := CommunityTransaction.upsert_zoning_community(lots, plan_ref)
	if not bool(community.get("ok", false)):
		_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
		roads.call("revert", _state.get("road_before", {}))
		CommunityRoadEdit.publish(roads)
		return false
	if not registered.is_empty() and not bool(lots.call("register_batch_deferred", registered)):
		CommunityTransaction.restore_zoning_community(lots, community)
		_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
		roads.call("revert", _state.get("road_before", {}))
		CommunityRoadEdit.publish(roads)
		return false
	var stored := _stored_plan(_state.get("maps_after", {}) as Dictionary)
	if not book.replace(stored):
		CommunityTransaction.restore_zoning_community(lots, community)
		_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
		roads.call("revert", _state.get("road_before", {}))
		CommunityRoadEdit.publish(roads)
		return false
	var charged := int(_state.get("charge_cents", 0))
	if charged > 0 and not EconomyManager.deduct(charged, CHARGE_REASON % stored.name):
		book.replace(CommunityPlan.from_save_dict(_state.get("registry_previous", {})))
		CommunityTransaction.restore_zoning_community(lots, community)
		_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
		roads.call("revert", _state.get("road_before", {}))
		CommunityRoadEdit.publish(roads)
		return false
	SiteGrading.redo(_state.get("grading"))
	_apply_plan_maps(plan_ref, _state.get("maps_after", {}) as Dictionary)
	plan_ref.is_committed = true
	plan_ref.is_draft = false
	_apply_attribute_rows(lots, _state.get("attributes_after", []))
	if not removed_ids.is_empty():
		lots.call("announce_removed_batch", removed_ids)
	lots.call("announce_batch", _parcel_ids(registered))
	if deferred:
		CommunityRoadEdit.publish(roads)
	cost_cents = -charged
	_has_committed = true
	_is_reverted = false
	return true


func get_description() -> String:
	var name := plan.name if plan != null else ""
	return "Community revised: %s" % name


## Plain data only (skills/01 §4.7).
func to_dict() -> Dictionary:
	return {
		"command": String(COMMAND_NAME),
		"name": get_description(),
		"plan_id": String(plan.id) if plan != null else "",
		"charge_cents": maxi(int(diff.get("charge_cents", 0)), 0),
		"streets_added": int((diff.get("counts", {}) as Dictionary).get("streets_added", 0)),
		"lots_added": int((diff.get("counts", {}) as Dictionary).get("lots_added", 0)),
		"plan": plan.to_save_dict() if plan != null else {},
	}


func get_last_refusal() -> String:
	return _refusal


# --- internals --------------------------------------------------------------

func _added_edges() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var streets: Dictionary = diff.get("streets", {}) if diff.get("streets", {}) is Dictionary else {}
	for raw in (streets.get("added", []) as Array):
		if raw is Dictionary:
			out.append(_road_row(raw as Dictionary))
	for raw in (streets.get("changed", []) as Array):
		if not (raw is Dictionary):
			continue
		var edge: Variant = (raw as Dictionary).get("edge", {})
		if edge is Dictionary:
			out.append(_road_row(edge as Dictionary))
	return out


## Earthworks for what this revision adds: its new streets and lots. Streets it keeps,
## and lots that already hold a building, stay at the height they are.
func _grading_site(
	captured: Dictionary, added: Array[ZoneParcel], rebuilt: Array[ZoneParcel]
) -> Dictionary:
	var keys := {}
	var own_segments: Array = []
	var segment_ids: Dictionary = captured.get("key_to_segment_ids", {})
	for row in _added_edges():
		var key := StringName(str(row.get("key", &"")))
		keys[key] = true
		var ids: Variant = segment_ids.get(key, segment_ids.get(String(key), []))
		for id in (ids if ids is Array else [ids]):
			own_segments.append(StringName(str(id)))
	var rows: Array = ((diff.get("lots", {}) as Dictionary).get("added", []) as Array).duplicate()
	var own_parcels: Array = _parcel_ids(added)
	var reshaped := _rebuild_rows()
	for index in mini(reshaped.size(), rebuilt.size()):
		if rebuilt[index].building_ids.is_empty():
			rows.append(reshaped[index].get("edge", {}))
			own_parcels.append(rebuilt[index].id)
	if keys.is_empty() and rows.is_empty():
		return {}
	var kept_nodes := {}
	var edges: Array = []
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = (raw as Dictionary).duplicate()
		if not keys.has(StringName(str(edge.get("key", &"")))):
			edge["existing_segment_id"] = &"kept"
			kept_nodes[edge.get("a", &"")] = true
			kept_nodes[edge.get("b", &"")] = true
		edges.append(edge)
	var nodes: Array = []
	for raw in graph.get("nodes", []) as Array:
		var node: Dictionary = (raw as Dictionary).duplicate()
		if kept_nodes.has(node.get("key", &"")):
			node["external_node_id"] = &"kept"
		nodes.append(node)
	var site := SiteGrading.community_site({
		"street_graph": {"nodes": nodes, "edges": edges},
		"lots": rows,
		"boundary": WorldSnapshot.plan_polygon(plan),
	})
	site["own_segments"] = own_segments
	site["own_parcels"] = own_parcels
	return site


## The batch row shape CP4.1 sends: the graph's node table plus the edge payload.
func _road_row(edge: Dictionary) -> Dictionary:
	var nodes: Array = []
	var source: Variant = graph.get("nodes", [])
	if source is Array:
		nodes = (source as Array).duplicate(true)
	var row := edge.duplicate(true)
	row["nodes"] = nodes
	return row


func _remove_segment_ids() -> Array[StringName]:
	var streets: Dictionary = diff.get("streets", {}) if diff.get("streets", {}) is Dictionary else {}
	var out: Array[StringName] = []
	for raw in (streets.get("remove_segment_ids", []) as Array):
		var id := StringName(str(raw))
		if id != &"" and not out.has(id):
			out.append(id)
	return out


func _parcel_ids_to_remove() -> Array[StringName]:
	var out: Array[StringName] = []
	var lots: Dictionary = diff.get("lots", {}) if diff.get("lots", {}) is Dictionary else {}
	# Attribute-only rows keep their parcel (and its id), so they are not taken back.
	for group in ["removed", "reshaped"]:
		for raw in (lots.get(group, []) as Array):
			if not (raw is Dictionary):
				continue
			var id := StringName(str((raw as Dictionary).get("parcel_id", &"")))
			if id != &"" and not out.has(id):
				out.append(id)
	return out


## Shape changes only: these are re-registered under their existing id.
func _rebuild_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lots: Dictionary = diff.get("lots", {}) if diff.get("lots", {}) is Dictionary else {}
	for raw in (lots.get("reshaped", []) as Array):
		if raw is Dictionary:
			out.append(raw as Dictionary)
	return out


## Attribute-only rows: same outline, different zone/garage/setbacks/frontage.
func _attribute_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lots: Dictionary = diff.get("lots", {}) if diff.get("lots", {}) is Dictionary else {}
	for raw in (lots.get("attributes", []) as Array):
		if raw is Dictionary:
			out.append(raw as Dictionary)
	return out


func _maps_after(captured: Dictionary, registered: Array[ZoneParcel]) -> Dictionary:
	var segments := _copy_map(plan.key_to_segment_ids if plan != null else {})
	var nodes := _copy_map(plan.key_to_node_ids if plan != null else {})
	var parcels := _copy_map(plan.key_to_parcel_ids if plan != null else {})
	var streets: Dictionary = diff.get("streets", {}) if diff.get("streets", {}) is Dictionary else {}
	for group in ["removed", "changed"]:
		for raw in (streets.get(group, []) as Array):
			if raw is Dictionary:
				var key := StringName(str((raw as Dictionary).get("key", &"")))
				segments.erase(key)
				nodes.erase(key)
	var lots: Dictionary = diff.get("lots", {}) if diff.get("lots", {}) is Dictionary else {}
	# A reshape gets a fresh map entry from the re-registered parcel; an attribute change
	# keeps the same parcel and therefore its existing mapping.
	for group in ["removed", "reshaped"]:
		for raw in (lots.get(group, []) as Array):
			if raw is Dictionary:
				parcels.erase(StringName(str((raw as Dictionary).get("key", &""))))
	var new_segments: Dictionary = captured.get("key_to_segment_ids", {})
	for key in new_segments.keys():
		segments[StringName(str(key))] = _id_array(new_segments[key])
	var new_nodes: Dictionary = captured.get("key_to_node_ids", {})
	for key in new_nodes.keys():
		nodes[StringName(str(key))] = _id_array(new_nodes[key])
	var parcel_map := CommunityTransaction.parcel_key_map(registered)
	for key in parcel_map.keys():
		parcels[StringName(str(key))] = _id_array(parcel_map[key])
	return {"segments": segments, "nodes": nodes, "parcels": parcels}


func _stored_plan(maps: Dictionary) -> CommunityPlan:
	var stored := plan.duplicate_plan()
	stored.is_committed = true
	stored.is_draft = false
	_apply_plan_maps(stored, maps)
	return stored


static func _apply_plan_maps(target: CommunityPlan, maps: Dictionary) -> void:
	if target == null:
		return
	target.key_to_segment_ids = _copy_map(maps.get("segments", {}))
	target.key_to_node_ids = _copy_map(maps.get("nodes", {}))
	target.key_to_parcel_ids = _copy_map(maps.get("parcels", {}))


static func _maps_from_stored(stored: CommunityPlan) -> Dictionary:
	return {
		"segments": _copy_map(stored.key_to_segment_ids),
		"nodes": _copy_map(stored.key_to_node_ids),
		"parcels": _copy_map(stored.key_to_parcel_ids),
	}


## Remove every parcel in `parcels` and put each one back at its recorded index.
func _restore_lots(lots: Object, parcels: Variant, indices: Variant) -> void:
	if lots == null or not (parcels is Array) or not (indices is Array):
		return
	var rows: Array = parcels as Array
	var slots: Array = indices as Array
	var order: Array[int] = []
	for index in mini(rows.size(), slots.size()):
		order.append(index)
	order.sort_custom(func(a: int, b: int) -> bool:
		return int(slots[a]) < int(slots[b])
	)
	for index in order:
		if rows[index] is ZoneParcel:
			lots.call("insert_parcel_at", int(slots[index]), rows[index])


## The values an attribute-only revision may change. The outline and the id are not in
## here on purpose: a built lot's shape is protected and its id is the building's link.
static func _attributes_of(parcel: ZoneParcel) -> Dictionary:
	return {
		"zone": int(parcel.zone),
		"lot_key": parcel.lot_key,
		"garage": parcel.garage,
		"pinned": parcel.pinned,
		"setbacks_m": parcel.setbacks_m,
		"frontage_dir": parcel.frontage_dir,
		"access_dir": parcel.access_dir,
		"provenance": parcel.provenance,
	}


static func _attributes_from_row(row: Dictionary) -> Dictionary:
	var setbacks: Variant = row.get("setbacks_m", Vector3.ZERO)
	var frontage: Variant = row.get("frontage_dir", Vector2.ZERO)
	var access: Variant = row.get("access_dir", Vector2.ZERO)
	return {
		"zone": int(row.get("zone", 0)),
		"lot_key": StringName(str(row.get("lot_key", &""))),
		"garage": StringName(str(row.get("garage", &""))),
		"pinned": bool(row.get("pinned", false)),
		"setbacks_m": setbacks if setbacks is Vector3 else Vector3.ZERO,
		"frontage_dir": frontage if frontage is Vector2 else Vector2.ZERO,
		"access_dir": access if access is Vector2 else Vector2.ZERO,
		"provenance": ZoneParcel.PROVENANCE_FRONTAGE,
	}


## Write stored attribute values onto the live parcels (execute, undo and redo all go
## through here) and announce each one once. Never touches the polygon.
static func _apply_attribute_rows(lots: Object, rows: Variant) -> void:
	if lots == null or not (rows is Array):
		return
	for raw in rows as Array:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var id := StringName(str(entry.get("id", &"")))
		var parcel: Variant = lots.call("get_parcel", id) if id != &"" else null
		if not (parcel is ZoneParcel):
			continue
		var values: Variant = entry.get("values", {})
		if not (values is Dictionary):
			continue
		var row: Dictionary = values
		var target := parcel as ZoneParcel
		target.zone = clampi(int(row.get("zone", 0)), 0, ZoneParcel.Zone.size() - 1) as ZoneParcel.Zone
		target.lot_key = StringName(str(row.get("lot_key", &"")))
		target.garage = StringName(str(row.get("garage", &"")))
		target.pinned = bool(row.get("pinned", false))
		var setbacks: Variant = row.get("setbacks_m", Vector3.ZERO)
		target.setbacks_m = setbacks if setbacks is Vector3 else Vector3.ZERO
		var frontage: Variant = row.get("frontage_dir", Vector2.ZERO)
		target.frontage_dir = frontage if frontage is Vector2 else Vector2.ZERO
		var access: Variant = row.get("access_dir", Vector2.ZERO)
		target.access_dir = access if access is Vector2 else Vector2.ZERO
		target.provenance = StringName(str(row.get("provenance", ZoneParcel.PROVENANCE_FRONTAGE)))
		lots.call("touch", id)


## Same outline within the canonicalisation tolerance.
static func _same_outline(a: PackedVector2Array, b: Variant) -> bool:
	if not (b is PackedVector2Array):
		return false
	var other := b as PackedVector2Array
	if a.size() != other.size() or a.size() < 3:
		return false
	for index in a.size():
		if a[index].distance_to(other[index]) > PlanDiff.SHAPE_TOLERANCE_M:
			return false
	return true


static func _ids_of(parcels: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if parcels is Array:
		for raw in parcels as Array:
			if raw is ZoneParcel:
				out.append((raw as ZoneParcel).id)
	return out


static func _parcel_ids(parcels: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in parcels:
		if raw is ZoneParcel:
			out.append((raw as ZoneParcel).id)
	return out


static func _id_array(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		for raw in value as Array:
			out.append(StringName(str(raw)))
	else:
		var id := StringName(str(value))
		if id != &"":
			out.append(id)
	return out


static func _copy_map(source: Variant) -> Dictionary:
	var out := {}
	if not (source is Dictionary):
		return out
	for key in (source as Dictionary).keys():
		out[StringName(str(key))] = _id_array((source as Dictionary)[key])
	return out


func _world_changed(current: Dictionary) -> bool:
	if expected.is_empty():
		return true
	for key in expected.keys():
		if int(current.get(key, -1)) != int(expected[key]):
			return true
	return false


func _money(cents: int) -> String:
	return "$%d.%02d" % [absi(cents) / 100, absi(cents) % 100]


func _fail_undo(reason: String) -> bool:
	_refusal = reason
	return false


func _refuse(reason: String) -> bool:
	_refusal = reason
	EventBus.toast.emit(1, "Community not revised: %s" % reason)
	return false


func _redo() -> bool:
	var charged := int(_state.get("charge_cents", 0))
	if charged > 0 and not EconomyManager.can_afford(charged):
		return _refuse(REFUSAL_FUNDS % _money(charged))
	if not redo():
		return _refuse(REFUSAL_STALE)
	return true
