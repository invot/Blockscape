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
## CP3.2 additions (additive: every existing record keeps working unchanged):
##   * `reset: true` on any handled record restores that key's automatic geometry from the
##     generated baseline (or removes a manual edge and the nodes it created). The session's
##     override list is append-only, so "Reset to automatic" is one cancelling record and one
##     history entry rather than an in-place deletion.
##   * `add_edge` may create nodes that do not exist yet (`a_pos`, `b_pos`, `via_pos` plus
##     `a_kind`, `b_kind`, `via_kind`), so a drawn street can end on open ground.
##   * `add_edge.split_edges: [{key, point, node}]` splits the anchored edges at the new nodes.
##     A start or end anchor becomes a T junction, `via` becomes a 4-way crossing, and the
##     parent edge keeps its key (its second half becomes `<key>:b`), which preserves street
##     ids across a split exactly like `StreetGraph.split_edge()`.
##   * `add_edge.bulb` / `bulb_radius` adds the turning head a dead end over 60 m needs.
##
## The graph stays plain data: no StreetGraph instance is built here, so the caller may reuse
## the same dictionary across threads.

const HANDLED_KINDS: Array[StringName] = [
	&"move_node", &"delete_edge", &"add_edge", &"set_edge_profile", &"set_edge_curve",
]
const EPSILON := 0.0001
const BULB_SEGMENTS := 8
const BULB_RADIUS_M := 12.5
const MIN_EDGE_M := 2.0


## Returns the same graph dictionary, edited. `orphaned_overrides` and appended `issues` are
## additive keys; no key that `StreetSynth` produced is removed.
static func apply(graph: Dictionary, overrides: Array) -> Dictionary:
	var out := graph.duplicate(true)
	var nodes := _node_map(out)
	var edges := _edge_map(out)
	var baseline_nodes := _node_map(graph)
	var baseline_edges := _edge_map(graph)
	var created: Dictionary = {}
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
		if bool(record.get("reset", false)):
			_reset_key(key, nodes, edges, baseline_nodes, baseline_edges, created)
			continue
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
				_add_edge(edges, nodes, record, issues, orphaned, created)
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

	_prune_orphaned_manual_nodes(nodes, edges, baseline_nodes)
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
	if record.has("pinned") and record["pinned"] is bool:
		node["pinned"] = bool(record["pinned"])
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
	orphaned: Array[Dictionary],
	created: Dictionary
) -> void:
	var key := StringName(str(record.get("key", &"")))
	var a_key := StringName(str(record.get("a", &"")))
	var b_key := StringName(str(record.get("b", &"")))
	var via_key := StringName(str(record.get("via", &"")))
	if not _ensure_node(nodes, record, a_key, "a_pos", "a_kind", &"end", created, key):
		_orphan(orphaned, issues, record, &"add_edge", key)
		return
	if not _ensure_node(nodes, record, b_key, "b_pos", "b_kind", &"end", created, key):
		_orphan(orphaned, issues, record, &"add_edge", key)
		_forget_created(created, nodes, edges, key)
		return
	if via_key != &"" and not nodes.has(via_key):
		if not _ensure_node(nodes, record, via_key, "via_pos", "via_kind", &"junction", created, key):
			_orphan(orphaned, issues, record, &"add_edge", key)
			_forget_created(created, nodes, edges, key)
			return
	if not _split_listed(edges, nodes, record, created, key):
		_orphan(orphaned, issues, record, &"add_edge", key)
		_forget_created(created, nodes, edges, key)
		return
	var edge_class := StringName(str(record.get("class", &"local")))
	var profile_id := StringName(str(record.get("profile_id", &"street")))
	var half_width := _half_width_for(edges, profile_id)
	var a_pos := _node_position(nodes, a_key)
	var b_pos := _node_position(nodes, b_key)
	var bulge := RoadDraftMath.clamp_bulge(a_pos, b_pos, float(record.get("bulge", 0.0)))
	var is_curve := bool(record.get("is_curve", false)) and absf(bulge) > 0.01
	if via_key != &"" and via_key != a_key and via_key != b_key:
		var via_pos := _node_position(nodes, via_key)
		var first_bulge := RoadDraftMath.clamp_bulge(a_pos, via_pos, bulge)
		var first_curve := is_curve and absf(first_bulge) > 0.01
		edges[key] = _edge_row(
			key, a_key, via_key, edge_class, profile_id, half_width, &"manual",
			first_curve, first_bulge, &"", nodes
		)
		var second_key := _unique_edge_key(edges, StringName("%s:b" % String(key)))
		var second_bulge := RoadDraftMath.clamp_bulge(via_pos, b_pos, bulge)
		var second_curve := is_curve and absf(second_bulge) > 0.01
		edges[second_key] = _edge_row(
			second_key, via_key, b_key, edge_class, profile_id, half_width, &"manual",
			second_curve, second_bulge, &"", nodes
		)
	else:
		edges[key] = _edge_row(
			key, a_key, b_key, edge_class, profile_id, half_width, &"manual",
			is_curve, bulge, &"", nodes
		)
	if bool(record.get("bulb", false)) and via_key == &"":
		_add_bulb(
			edges, nodes, key, b_key, edge_class, profile_id, half_width,
			float(record.get("bulb_radius", BULB_RADIUS_M))
		)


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


# --- splits, created nodes and resets --------------------------------------------------------


## Create `key` at `pos_field`/`kind_field` when the graph does not have it yet. A record
## without a position for a missing node is an orphan (the node it named is gone).
static func _ensure_node(
	nodes: Dictionary,
	record: Dictionary,
	key: StringName,
	pos_field: String,
	kind_field: String,
	default_kind: StringName,
	created: Dictionary,
	owner_key: StringName
) -> bool:
	if key == &"":
		return false
	if nodes.has(key):
		return true
	var position: Variant = record.get(pos_field)
	if not (position is Vector2):
		return false
	var kind := StringName(str(record.get(kind_field, default_kind)))
	if kind == &"":
		kind = default_kind
	nodes[key] = _node_row(key, position, kind)
	if owner_key != &"":
		created[key] = owner_key
	return true


## Split every edge the record anchors to. Each entry is `{key, point, node}`; the node is
## created (as a junction) or reused, and the parent edge keeps its key.
static func _split_listed(
	edges: Dictionary, nodes: Dictionary, record: Dictionary, created: Dictionary, edge_key: StringName
) -> bool:
	var raw: Variant = record.get("split_edges", [])
	if not (raw is Array):
		return true
	for entry in raw as Array:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var parent := StringName(str(row.get("key", &"")))
		var node_key := StringName(str(row.get("node", &"")))
		var point: Variant = row.get("point")
		if not (point is Vector2):
			return false
		if not _split_edge(edges, nodes, parent, point, node_key, created, edge_key):
			return false
	return true


static func _split_edge(
	edges: Dictionary,
	nodes: Dictionary,
	parent: StringName,
	point: Vector2,
	node_key: StringName,
	created: Dictionary,
	owner_key: StringName
) -> bool:
	if not edges.has(parent) or node_key == &"":
		return false
	var edge: Dictionary = edges[parent]
	var a_key := StringName(str(edge.get("a", &"")))
	var b_key := StringName(str(edge.get("b", &"")))
	if node_key == a_key or node_key == b_key:
		return false
	if not nodes.has(node_key):
		nodes[node_key] = _node_row(node_key, point, &"junction")
		created[node_key] = owner_key
	var edge_class := StringName(str(edge.get("class", &"local")))
	var profile_id := StringName(str(edge.get("profile_id", &"street")))
	var half_width := float(edge.get("half_width", 6.0))
	var source := StringName(str(edge.get("source", &"generated")))
	var segment_id := StringName(str(edge.get("existing_segment_id", &"")))
	var is_curve := bool(edge.get("is_curve", false))
	var bulge := float(edge.get("bulge", 0.0))
	var parent_name := String(parent)
	var second_key := _unique_edge_key(edges, StringName("%s:b" % parent_name))
	edges.erase(parent)
	edges[parent] = _edge_row(
		parent, a_key, node_key, edge_class, profile_id, half_width, source,
		is_curve, bulge, segment_id, nodes
	)
	edges[second_key] = _edge_row(
		second_key, node_key, b_key, edge_class, profile_id, half_width, source,
		is_curve, bulge, segment_id, nodes
	)
	return true


## Turning head for a dead end. The end node sits on the ring; the ring is real edges so the
## road lane builds it and the block extractor sees the void it encloses.
static func _add_bulb(
	edges: Dictionary,
	nodes: Dictionary,
	edge_key: StringName,
	centre_key: StringName,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	radius: float
) -> void:
	if not nodes.has(centre_key):
		return
	var centre := _node_position(nodes, centre_key)
	var r := maxf(radius, BULB_RADIUS_M)
	var ring: Array[StringName] = []
	for i in BULB_SEGMENTS:
		var angle := TAU * float(i) / float(BULB_SEGMENTS)
		if i == 0:
			var centre_node: Dictionary = nodes[centre_key]
			centre_node["kind"] = &"bulb"
			ring.append(centre_key)
			continue
		var node_key := StringName("%s:ring:%d" % [String(edge_key), i])
		nodes[node_key] = _node_row(
			node_key, centre + Vector2(cos(angle), sin(angle)) * r, &"bulb"
		)
		ring.append(node_key)
	for i in ring.size():
		var ring_key := StringName("%s:ring:%d" % [String(edge_key), i])
		edges[ring_key] = _edge_row(
			ring_key, ring[i], ring[(i + 1) % ring.size()], edge_class, profile_id,
			half_width, &"manual", false, 0.0, &"", nodes
		)


## Restore `key` from the generated baseline. A manual key has no baseline: it and the nodes
## its record created are removed.
static func _reset_key(
	key: StringName,
	nodes: Dictionary,
	edges: Dictionary,
	baseline_nodes: Dictionary,
	baseline_edges: Dictionary,
	created: Dictionary
) -> void:
	if baseline_nodes.has(key):
		nodes[key] = (baseline_nodes[key] as Dictionary).duplicate(true)
		for edge_key in baseline_edges.keys():
			var row: Dictionary = baseline_edges[edge_key]
			if _edge_end(row, "a") == key or _edge_end(row, "b") == key:
				edges[edge_key] = row.duplicate(true)
		_drop_created(key, nodes, edges, created)
		return
	if baseline_edges.has(key):
		edges[key] = (baseline_edges[key] as Dictionary).duplicate(true)
		return
	edges.erase(key)
	if nodes.has(key):
		nodes.erase(key)
	_drop_created(key, nodes, edges, created)


## A node this override pass created that no surviving edge touches is dead weight: it would
## reach the road lane and the block extractor as a phantom junction. Remove it, but never a
## generated node (baseline), an entry, or a node the player pinned as an anchor for a later
## re-attach. Split nodes and drawn endpoints keep their edges and therefore survive.
static func _prune_orphaned_manual_nodes(
	nodes: Dictionary, edges: Dictionary, baseline_nodes: Dictionary
) -> void:
	for node_key in nodes.keys().duplicate():
		if baseline_nodes.has(node_key):
			continue
		var node: Dictionary = nodes[node_key]
		if StringName(str(node.get("kind", &""))) == &"entry":
			continue
		if bool(node.get("pinned", false)):
			continue
		if _has_incident(edges, node_key):
			continue
		nodes.erase(node_key)


static func _forget_created(
	created: Dictionary, nodes: Dictionary, edges: Dictionary, owner_key: StringName
) -> void:
	for node_key in created.keys().duplicate():
		if created[node_key] != owner_key:
			continue
		created.erase(node_key)
		if nodes.has(node_key) and not _has_incident(edges, node_key):
			nodes.erase(node_key)


static func _drop_created(
	owner_key: StringName, nodes: Dictionary, edges: Dictionary, created: Dictionary
) -> void:
	_forget_created(created, nodes, edges, owner_key)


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
		# An adopted through road already connects outside this plan. Only
		# streets the player is creating need to reach the new entry.
		if FrontageLoop.external_street(edge):
			continue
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


static func _node_position(nodes: Dictionary, key: StringName) -> Vector2:
	if not nodes.has(key):
		return Vector2.ZERO
	var node: Dictionary = nodes[key]
	var pos: Variant = node.get("pos", Vector2.ZERO)
	return pos if pos is Vector2 else Vector2.ZERO


static func _node_row(key: StringName, position: Vector2, kind: StringName) -> Dictionary:
	return {
		"key": key,
		"pos": position,
		"kind": kind,
		"entry_id": &"",
		"external_node_id": &"",
		"pinned": false,
	}


static func _edge_row(
	key: StringName,
	a_key: StringName,
	b_key: StringName,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	source: StringName,
	is_curve: bool,
	bulge: float,
	segment_id: StringName,
	nodes: Dictionary
) -> Dictionary:
	var a_pos := _node_position(nodes, a_key)
	var b_pos := _node_position(nodes, b_key)
	var clamped := RoadDraftMath.clamp_bulge(a_pos, b_pos, bulge)
	var curved := is_curve and absf(clamped) > 0.01
	return {
		"key": key,
		"a": a_key,
		"b": b_key,
		"class": edge_class,
		"profile_id": profile_id,
		"is_curve": curved,
		"bulge": clamped,
		"points": _sample(a_pos, b_pos, curved, clamped),
		"half_width": half_width,
		"source": source,
		"existing_segment_id": segment_id,
	}


static func _sample(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array:
	if is_curve and absf(bulge) > 0.01:
		return RoadDraftMath.sample_draft_2d(a, b, true, bulge)
	return PackedVector2Array([a, b])


static func _unique_edge_key(edges: Dictionary, base: StringName) -> StringName:
	if not edges.has(base):
		return base
	var index := 1
	while edges.has(StringName("%s%d" % [base, index])):
		index += 1
	return StringName("%s%d" % [base, index])


static func _has_incident(edges: Dictionary, node_key: StringName) -> bool:
	for key in edges.keys():
		if _edges_incident(edges[key], node_key):
			return true
	return false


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
		"An edit's target no longer exists; the edit is kept but not applied.",
		key
	))


static func _issue(code: StringName, severity: StringName, reason: String, target_key: StringName) -> Dictionary:
	return {"code": code, "severity": severity, "reason": reason, "target_key": target_key}
