class_name StreetOverrides
extends RefCounted
## CP2.2 - apply the street-group edit records of DESIGN.md §6.6 to a generated street graph.
##
## `apply(graph, overrides)` takes the §6.3 dictionary `StreetSynth.generate()` returned and
## applies, in order, only the five street kinds:
##   move_node, delete_edge, add_edge, set_edge_profile, set_edge_curve.
## Station / lot / plan records are not this module's job; `PlanEvaluator` leaves them to
## `LotTiler` and the session.
##
## A record whose target key is gone is **orphaned, never dropped**: it comes back in
## `graph["orphaned_overrides"]` and as an `override_orphaned` advisory, which is what Review's
## Re-attach / Drop list shows. After the edits every edge must still reach a road entry; an
## edge that reaches none raises a blocking `streets_disconnected` issue (Gate 3/4 input).
##
## The graph stays plain data: no StreetGraph instance is built here, so the caller may reuse
## the same dictionary across threads.

const HANDLED_KINDS: Array[StringName] = [
	&"move_node", &"delete_edge", &"add_edge", &"set_edge_profile", &"set_edge_curve",
]
const EPSILON := 0.0001


## Returns the same graph dictionary, edited. `orphaned_overrides` and appended `issues` are
## additive keys; no key that `StreetSynth` produced is removed.
static func apply(graph: Dictionary, overrides: Array) -> Dictionary:
	var out := graph.duplicate(true)
	var nodes := _node_map(out)
	var edges := _edge_map(out)
	var issues: Array = out.get("issues", []) as Array
	var orphaned: Array[Dictionary] = []
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		var kind := StringName(str(record.get("kind", &"")))
		if not HANDLED_KINDS.has(kind):
			continue
		var reason := PlanRecords.validate(record)
		if not reason.is_empty():
			issues.append(_issue(&"override_invalid", &"advisory", reason, _target_key(record)))
			continue
		var key := StringName(str(record.get("key", &"")))
		match kind:
			&"move_node":
				if not nodes.has(key):
					_orphan(orphaned, issues, record, kind, key)
					continue
				_move_node(nodes[key], record, nodes, edges)
			&"delete_edge":
				if not edges.has(key):
					_orphan(orphaned, issues, record, kind, key)
					continue
				edges.erase(key)
			&"add_edge":
				_add_edge(edges, nodes, record, issues, orphaned)
			&"set_edge_profile":
				if not edges.has(key):
					_orphan(orphaned, issues, record, kind, key)
					continue
				_set_profile(edges[key], record)
			&"set_edge_curve":
				if not edges.has(key):
					_orphan(orphaned, issues, record, kind, key)
					continue
				_set_curve(edges[key], record, nodes)

	out["nodes"] = _sorted_values(nodes)
	out["edges"] = _sorted_values(edges)
	out["orphaned_overrides"] = orphaned
	_check_connectivity(out["nodes"] as Array, out["edges"] as Array, issues)
	out["issues"] = issues
	return out


# --- operations ----------------------------------------------------------------------------

static func _move_node(
	node: Dictionary, record: Dictionary, nodes: Dictionary, edges: Dictionary
) -> void:
	var new_pos: Variant = record.get("pos", node.get("pos", Vector2.ZERO))
	if not (new_pos is Vector2):
		return
	node["pos"] = new_pos
	var node_key := StringName(str(node.get("key", &"")))
	for edge_key in edges.keys():
		var edge: Dictionary = edges[edge_key]
		if _edge_end(edge, "a") != node_key and _edge_end(edge, "b") != node_key:
			continue
		_refresh_points(edge, nodes)


static func _add_edge(
	edges: Dictionary,
	nodes: Dictionary,
	record: Dictionary,
	issues: Array,
	orphaned: Array[Dictionary]
) -> void:
	var key := StringName(str(record.get("key", &"")))
	var a_key := StringName(str(record.get("a", &"")))
	var b_key := StringName(str(record.get("b", &"")))
	if not nodes.has(a_key) or not nodes.has(b_key):
		_orphan(orphaned, issues, record, &"add_edge", key)
		return
	var edge_class := StringName(str(record.get("class", &"local")))
	var profile_id := StringName(str(record.get("profile_id", &"street")))
	var bulge := RoadDraftMath.clamp_bulge(
		nodes[a_key]["pos"] as Vector2, nodes[b_key]["pos"] as Vector2, float(record.get("bulge", 0.0))
	)
	var is_curve := bool(record.get("is_curve", false)) and absf(bulge) > 0.01
	var points := _sample(nodes[a_key]["pos"] as Vector2, nodes[b_key]["pos"] as Vector2, is_curve, bulge)
	edges[key] = {
		"key": key,
		"a": a_key,
		"b": b_key,
		"class": edge_class,
		"profile_id": profile_id,
		"is_curve": is_curve,
		"bulge": bulge,
		"points": points,
		"half_width": _half_width_for(edges, profile_id),
		"source": &"manual",
		"existing_segment_id": &"",
	}


static func _set_profile(edge: Dictionary, record: Dictionary) -> void:
	edge["class"] = StringName(str(record.get("class", edge.get("class", &"local"))))
	edge["profile_id"] = StringName(str(record.get("profile_id", edge.get("profile_id", &"street"))))
	edge["half_width"] = _half_width_for({}, StringName(str(edge["profile_id"])))


static func _set_curve(edge: Dictionary, record: Dictionary, nodes: Dictionary) -> void:
	var a_pos: Vector2 = _node_pos(edge, "a", nodes)
	var b_pos: Vector2 = _node_pos(edge, "b", nodes)
	var bulge := RoadDraftMath.clamp_bulge(a_pos, b_pos, float(record.get("bulge", 0.0)))
	edge["bulge"] = bulge
	edge["is_curve"] = absf(bulge) > 0.01
	edge["points"] = _sample(a_pos, b_pos, bool(edge["is_curve"]), bulge)


static func _refresh_points(edge: Dictionary, nodes: Dictionary) -> void:
	var a_pos: Vector2 = _node_pos(edge, "a", nodes)
	var b_pos: Vector2 = _node_pos(edge, "b", nodes)
	var bulge := RoadDraftMath.clamp_bulge(a_pos, b_pos, float(edge.get("bulge", 0.0)))
	edge["bulge"] = bulge
	edge["is_curve"] = bool(edge.get("is_curve", false)) and absf(bulge) > 0.01
	edge["points"] = _sample(a_pos, b_pos, bool(edge["is_curve"]), bulge)


# --- connectivity --------------------------------------------------------------------------

## Every edge must share a component with a node of kind `entry`. With no entry at all the
## check is skipped: Gate 2 owns "no road entry" (advisory), not this one.
static func _check_connectivity(nodes: Array, edges: Array, issues: Array) -> void:
	var entry_keys: Array = []
	var adjacency: Dictionary = {}
	for raw in nodes:
		if not (raw is Dictionary):
			continue
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) == &"entry":
			entry_keys.append(StringName(str(node.get("key", &""))))
	if entry_keys.is_empty():
		return
	for raw in edges:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var a := StringName(str(edge.get("a", &"")))
		var b := StringName(str(edge.get("b", &"")))
		if a == &"" or b == &"":
			continue
		if not adjacency.has(a):
			adjacency[a] = []
		if not adjacency.has(b):
			adjacency[b] = []
		(adjacency[a] as Array).append(b)
		(adjacency[b] as Array).append(a)
	var seen := {}
	var queue: Array = entry_keys.duplicate()
	while not queue.is_empty():
		var key: Variant = queue.pop_front()
		if seen.has(key):
			continue
		seen[key] = true
		var neighbours: Variant = adjacency.get(key, [])
		if neighbours is Array:
			for other in neighbours as Array:
				if not seen.has(other):
					queue.append(other)
	for raw in edges:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		if seen.has(StringName(str(edge.get("a", &"")))) or seen.has(StringName(str(edge.get("b", &"")))):
			continue
		issues.append(_issue(
			&"streets_disconnected", &"blocking",
			"This street is not connected to any road entry.",
			StringName(str(edge.get("key", &"")))
		))


# --- helpers -------------------------------------------------------------------------------

static func _edges_incident(edge: Dictionary, node_key: StringName) -> bool:
	return _edge_end(edge, "a") == node_key or _edge_end(edge, "b") == node_key


static func _edge_end(edge: Dictionary, side: String) -> StringName:
	return StringName(str(edge.get(side, &"")))


static func _node_pos(edge: Dictionary, side: String, nodes: Dictionary) -> Vector2:
	var key := _edge_end(edge, side)
	if nodes.has(key):
		var node: Dictionary = nodes[key]
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if pos is Vector2:
			return pos
	return Vector2.ZERO


static func _sample(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array:
	if is_curve and absf(bulge) > 0.01:
		return RoadDraftMath.sample_draft_2d(a, b, true, bulge)
	return PackedVector2Array([a, b])


static func _half_width_for(edges: Dictionary, profile_id: StringName) -> float:
	for key in edges.keys():
		var edge: Dictionary = edges[key]
		if StringName(str(edge.get("profile_id", &""))) == profile_id:
			return float(edge.get("half_width", 6.0))
	if StreetSynth.DEFAULT_PROFILE_HALF_WIDTHS.has(profile_id):
		return float(StreetSynth.DEFAULT_PROFILE_HALF_WIDTHS[profile_id])
	return 6.0


static func _node_map(graph: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var raw: Variant = graph.get("nodes", [])
	if raw is Array:
		for entry in raw as Array:
			if entry is Dictionary:
				var node: Dictionary = entry
				out[StringName(str(node.get("key", &"")))] = node
	return out


static func _edge_map(graph: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var raw: Variant = graph.get("edges", [])
	if raw is Array:
		for entry in raw as Array:
			if entry is Dictionary:
				var edge: Dictionary = entry
				out[StringName(str(edge.get("key", &"")))] = edge
	return out


static func _sorted_values(source: Dictionary) -> Array:
	var rows: Array = []
	for key in source.keys():
		rows.append(source[key])
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("key", &"")) < String(b.get("key", &""))
	)
	return rows


static func _target_key(record: Dictionary) -> StringName:
	if record.has("key"):
		return StringName(str(record["key"]))
	if record.has("block_key"):
		return StringName(str(record["block_key"]))
	return &""


static func _orphan(
	orphaned: Array[Dictionary],
	issues: Array,
	record: Dictionary,
	kind: StringName,
	key: StringName
) -> void:
	orphaned.append({
		"kind": kind,
		"key": key,
		"record": record.duplicate(true),
		"reason": "The target no longer exists. Re-attach or drop it.",
	})
	issues.append(_issue(
		&"override_orphaned", &"advisory",
		"%s target '%s' no longer exists; the edit is kept but not applied." % [kind, key],
		key
	))


static func _issue(code: StringName, severity: StringName, reason: String, target_key: StringName) -> Dictionary:
	return {"code": code, "severity": severity, "reason": reason, "target_key": target_key}
