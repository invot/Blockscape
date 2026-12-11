class_name CommunityRoadEdit
extends RefCounted
## CP5.1 - capture, trim and re-install the road graph for a revision or a delete.
##
## Lane R's batch planner can add streets and swap whole captured states, but it has no
## "remove these segments" call. A revision is still one command without a lane R change:
##
##   1. `capture()` builds the additions with `apply_deferred()` (silent) and returns the
##      before/after states. That call also takes the emission switch down, so every
##      write below it is invisible to listeners.
##   2. `trim()` drops the removed segments (and their now-orphaned nodes) from the
##      after-state. No service is touched; it is a pure edit of the captured dictionary.
##   3. `install()` hands the trimmed state back with `revert()`, which the batch allows
##      because the live graph is still exactly what step 1 left there. That is the same
##      stale-world guard an ordinary undo uses, so an unrelated road edit between the
##      quote and the accept is refused instead of clobbered.
##   4. The caller writes lots and the registry, charges, then `publish()`.
##
## Undo is `revert(road_before)` and redo `reapply(road_after)` on the same stored states,
## so segment and node ids are identical across both. A service without the deferred API
## still works, one signal earlier (documented fallback: no atomic publication).

const ROAD_BATCH_KEY := &"road_batch"


static func service() -> Object:
	return ServiceLocator.get_service(ROAD_BATCH_KEY)


## Build `additions` silently and return the captured states. `ok == false` means the
## batch refused and left the graph as it found it; nothing to roll back.
static func capture(roads: Object, additions: Array[Dictionary]) -> Dictionary:
	if roads == null or not roads.has_method("apply"):
		return {"ok": false, "reason": "The road batch service is unavailable.", "state": {}, "before_state": {}}
	var deferred := roads.has_method("apply_deferred")
	var result: Variant = roads.call("apply_deferred" if deferred else "apply", additions)
	if not (result is Dictionary) or not bool((result as Dictionary).get("ok", false)):
		var reason := "The streets could not be built."
		if result is Dictionary:
			reason = str((result as Dictionary).get("reason", reason))
		return {"ok": false, "reason": reason, "state": {}, "before_state": {}}
	var rows: Dictionary = result
	return {
		"ok": true,
		"reason": "",
		"state": rows.get("after_state", {}),
		"before_state": rows.get("before_state", {}),
		"key_to_segment_ids": rows.get("key_to_segment_ids", {}),
		"key_to_node_ids": rows.get("key_to_node_ids", {}),
		"deferred": deferred,
	}


## `state` minus every segment in `remove_ids`, plus the nodes no segment uses any
## more. Pure: the caller's dictionary is not touched.
static func trim(state: Dictionary, remove_ids: Array) -> Dictionary:
	var out := state.duplicate(true)
	if remove_ids.is_empty():
		return out
	var gone := {}
	for raw in remove_ids:
		var id := StringName(str(raw))
		if id != &"":
			gone[id] = true
	var segments: Array = []
	var segment_by_node := {}
	for raw in (out.get("segments", []) as Array):
		if not (raw is Dictionary):
			continue
		if gone.has(StringName(str((raw as Dictionary).get("id", &"")))):
			continue
		segments.append(raw)
	out["segments"] = segments
	var used := {}
	for raw in segments:
		if not (raw is Dictionary):
			continue
		var segment: Dictionary = raw
		for side in ["a", "b"]:
			var node_id := StringName(str(segment.get(side, &"")))
			if node_id == &"":
				continue
			used[node_id] = true
			if not segment_by_node.has(node_id):
				segment_by_node[node_id] = []
			# `RoadNetwork.capture_state()` writes **Strings**; the guard compares the
			# installed dictionary with a fresh capture, so this must match exactly.
			(segment_by_node[node_id] as Array).append(str(segment.get("id", "")))
	var nodes: Array = []
	for raw in (out.get("nodes", []) as Array):
		if not (raw is Dictionary):
			continue
		var node: Dictionary = (raw as Dictionary).duplicate(true)
		var node_id := StringName(str(node.get("id", &"")))
		if not used.has(node_id):
			continue
		# `RoadNetwork.capture_state()` derives this list from the segments. Leaving the
		# stale one here would make the installed state differ from the next capture and
		# the batch's undo guard would (rightly) refuse the revision's own undo.
		node["segments"] = segment_by_node.get(node_id, [])
		nodes.append(node)
	out["nodes"] = nodes
	return out


## Put a captured (or trimmed) state live. `revert()` also refreshes the batch's own
## live-state record, so the next undo/redo guard sees this state as its baseline.
static func install(roads: Object, state: Dictionary) -> bool:
	if roads == null or not roads.has_method("revert") or state.is_empty():
		return false
	return bool(roads.call("revert", state))


## Emit the one deferred `road_network_changed` this edit owes, if the batch deferred it.
static func publish(roads: Object) -> void:
	if roads != null and roads.has_method("publish"):
		roads.call("publish")


## Drop a deferred publication (the caller rolled back) and restore `before_state`.
static func cancel(roads: Object, before_state: Dictionary) -> void:
	if roads != null and not before_state.is_empty() and roads.has_method("revert"):
		roads.call("revert", before_state)
	if roads != null and roads.has_method("cancel_publish"):
		roads.call("cancel_publish")


## Every segment id a committed plan owns for `keys`, minus the adopted spans the caller
## wants kept. `keys == []` means "every id in the map".
static func owned_segment_ids(
	plan: CommunityPlan, keep_segment_ids: Array = [], keys: Array = []
) -> Array[StringName]:
	var out: Array[StringName] = []
	if plan == null:
		return out
	var keep := {}
	for raw in keep_segment_ids:
		keep[StringName(str(raw))] = true
	var wanted := {}
	for raw in keys:
		wanted[StringName(str(raw))] = true
	for key in plan.key_to_segment_ids.keys():
		if not wanted.is_empty() and not wanted.has(StringName(str(key))):
			continue
		for raw in (plan.key_to_segment_ids[key] as Array):
			var id := StringName(str(raw))
			if id == &"" or keep.has(id) or out.has(id):
				continue
			out.append(id)
	return out
