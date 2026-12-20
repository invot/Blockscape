class_name RoadBatchPlanner
extends RefCounted
## Lane R's batch road builder for the Community Planner (CP2.3, contract §14.3).
##
## One safe way to quote and build many streets as part of a single city command:
## `plan()` is a dry run on a scratch copy of the graph, `apply()` mutates the live
## network once, and `revert()`/`reapply()` restore a captured state exactly.
## RoadRoot registers this under ServiceLocator `&"road_batch"`, so lane P never
## imports `systems/roads`.
##
## Edge rows are StreetGraph edges (DESIGN §6.3) plus the node payload the planner
## needs to resolve `a`/`b`:
##
##   {key, a, b,                          # node keys
##    a_pos, b_pos,                       # Vector2 (x, z) or Vector3, fallback
##    a_node, b_node,                     # optional {key, pos, external_node_id}
##    nodes: [{key, pos, external_node_id}],   # optional node rows
##    class, profile_id, is_curve, bulge,
##    points, source, existing_segment_id}
##
## A node key created earlier in the batch joins that node; otherwise an
## `external_node_id` (an entry's road node) is used; otherwise the position is handed
## to `plan_placement`, whose T/crossing handling splits the host and reuses its node.
## Rows with `source == &"existing"` (or an `existing_segment_id`) are already on the
## network: they are neither rebuilt nor charged, and map back to their segments.
##
## Atomicity. A refused batch restores the graph AND `core/ids.gd` counters and emits no
## `road_network_changed` at all: nothing observable happened, so no allocator id is burnt
## and no listener rebuilds. Undo is the opposite: `revert()`/`reapply()` never rewind the
## allocator (other systems may have issued ids since) and refuse to touch a graph that no
## longer holds what this planner left there, so an unrelated road edit is never clobbered.
##
## No command, no CommandStack, no money: the planner's command owns the transaction.

const SERVICE_KEY := &"road_batch"
## How close a node must be to a planned end point to be taken as that end.
const NODE_MATCH_M := 0.25
## A segment whose midpoint is this close to an edge's draft belongs to that edge.
const ALONG_TOLERANCE_M := 0.75
const NO_REASON := ""
## `class` -> profile id for a row that names no profile.
const CLASS_PROFILES := {
	&"alley": &"alley",
	&"walk": &"walkway",
	&"bike": &"bike",
	&"collector": &"street",
	&"local": &"street",
}

var _network: RoadNetwork = null
var _library: RoadProfileLibrary = null
## The graph this planner last left live, so revert/reapply can refuse a stale snapshot.
## Empty until the first successful apply(); a state restored from a save is trusted.
var _live_state: Dictionary = {}
## Revisions around the last successful apply, for the commit record (CP4.1).
var before_revision: int = -1
var after_revision: int = -1
## Set by `apply_deferred()` / `reapply_deferred()`: the graph is live but
## `road_network_changed` has not been emitted yet. `publish()` emits it,
## `cancel_publish()` drops it and puts the emission switch back.
var _publish_pending := false
var _publish_was_enabled := true


func _init(network: RoadNetwork = null, library: RoadProfileLibrary = null) -> void:
	_network = network
	_library = library


func setup(network: RoadNetwork, library: RoadProfileLibrary = null) -> void:
	_network = network
	if library != null:
		_library = library


func get_network() -> RoadNetwork:
	return _network


# --- profiles ---------------------------------------------------------------

## {id: {label, kind, half_width, cost_cents_per_100m}} for every built-in and user
## profile. The planner HUD reads this; it never imports `RoadProfile`.
func profile_table() -> Dictionary:
	var out: Dictionary = {}
	for profile in _profiles().get_profiles():
		out[profile.profile_id] = {
			"label": profile.display_name,
			"kind": kind_name(int(profile.kind)),
			"half_width": profile.get_total_width() * 0.5,
			"cost_cents_per_100m": profile.cost_per_meter_cents * 100,
		}
	return out


static func kind_name(kind: int) -> StringName:
	match kind:
		RoadProfile.Kind.WALKWAY:
			return &"walkway"
		RoadProfile.Kind.BIKE:
			return &"bike"
		RoadProfile.Kind.ALLEY:
			return &"alley"
	return &"street"


## The one draft formula, exposed through the service so lane P never imports roads.
func sample_draft_2d(
	a: Vector2, b: Vector2, is_curve: bool, bulge: float
) -> PackedVector2Array:
	return RoadNetwork.sample_draft_2d(a, b, is_curve, bulge)


# --- dry run ----------------------------------------------------------------

## Quote a whole batch without touching the live graph, the mesh layer or the id
## counters. {ok, reason, failed_key, charge_cents, per_edge_cents}.
##
## The counters are snapshotted and restored: plan_placement itself is pure, but the
## scratch copy has to *build* each edge so a later edge can join it, and building
## consumes `Ids.next()`. Restoring is the only way to keep the dry run free of ids
## (the graph it builds is thrown away before the counters are put back).
func plan(edges: Array[Dictionary]) -> Dictionary:
	var prepared := _prepare(edges)
	if not bool(prepared["ok"]):
		return _plan_result(false, str(prepared["reason"]), StringName(prepared["failed_key"]), 0, {})
	var network := _network
	if network == null:
		return _plan_result(false, "No road network is registered.", &"", 0, {})
	var scratch := network.duplicate_for_dry_run()
	var counters := Ids.snapshot()
	var charge := 0
	var per_edge: Dictionary = {}
	var ok := true
	var reason := NO_REASON
	var failed_key := &""
	var batch_nodes: Dictionary = {}
	for raw in prepared["rows"]:
		var row: Dictionary = raw
		var step := _place(scratch, row, batch_nodes)
		if not bool(step["ok"]):
			ok = false
			reason = str(step["reason"])
			failed_key = StringName(row["key"])
			break
		var edge_charge := int(step["charge_cents"])
		per_edge[StringName(row["key"])] = edge_charge
		charge += edge_charge
	scratch.free()
	Ids.restore(counters)
	return _plan_result(ok, reason, failed_key, charge, per_edge)


# --- apply / revert ---------------------------------------------------------

## Build every edge on the live network inside the caller's command. Captures
## before/after state and emits one coalesced road_network_changed. On any failure
## the graph is restored to before_state and the result names failed_key.
func apply(edges: Array[Dictionary]) -> Dictionary:
	return _apply(edges, false)


## `apply()` with publication deferred: the roads are live, but no
## `road_network_changed` is emitted and the emission switch stays off until the caller
## calls `publish()` (success) or `cancel_publish()` (after a rollback). CP4.1 uses this
## so a listener's first signal arrives once the lots, registry and treasury are written.
## A refused batch still restores the graph and the counters and emits nothing.
func apply_deferred(edges: Array[Dictionary]) -> Dictionary:
	return _apply(edges, true)


func _apply(edges: Array[Dictionary], defer_publish: bool) -> Dictionary:
	var network := _network
	if network == null:
		return _apply_failure("No road network is registered.", &"")
	var prepared := _prepare(edges)
	if not bool(prepared["ok"]):
		return _apply_failure(str(prepared["reason"]), StringName(prepared["failed_key"]))

	var counters := Ids.snapshot()
	var before_state := network.capture_state()
	var before_rev := network.get_revision()
	var was_enabled := network.set_emissions_enabled(false)
	var batch_nodes: Dictionary = {}
	var drafts: Dictionary = {}
	var anchors: Dictionary = {}
	var ok := true
	var reason := NO_REASON
	var failed_key := &""
	for raw in prepared["rows"]:
		var row: Dictionary = raw
		var key := StringName(row["key"])
		if bool(row["existing"]):
			drafts[key] = (row["points"] as PackedVector2Array).duplicate()
			anchors[key] = {
				"a": _position_3d(row["a_pos"]), "b": _position_3d(row["b_pos"]),
			}
			continue
		var step := _place(network, row, batch_nodes)
		if not bool(step["ok"]):
			ok = false
			reason = str(step["reason"])
			failed_key = key
			break
		var placement: Dictionary = step["plan"]
		drafts[key] = _draft_2d(placement)
		anchors[key] = {
			"a": placement["start_position"], "b": placement["end_position"],
		}

	if not ok:
		# Put the allocator back exactly as well: the ids this attempt issued never left the
		# planner, so reusing them is safe. No road_network_changed either — a refused batch
		# changed nothing observable, and no mesh or facade has to react to it. The revision
		# advances anyway (it is monotonic); `_live_state` is left alone on purpose.
		network.apply_state(before_state)
		Ids.restore(counters)
		network.set_emissions_enabled(was_enabled)
		return _apply_failure(reason, failed_key)

	var after_state := network.capture_state()
	var key_to_segment_ids: Dictionary = {}
	var key_to_node_ids: Dictionary = {}
	for raw in prepared["rows"]:
		var row: Dictionary = raw
		var key := StringName(row["key"])
		var mapped := _segments_along(
			network, drafts.get(key, PackedVector2Array()) as PackedVector2Array
		)
		# A clipped existing road keeps its own segment: map the span back to it even when
		# the span covers less than the segment's midpoint (CP1.3 puts several spans of one
		# segment in the batch, each under its own key).
		var existing_id := StringName(row["existing_segment_id"])
		if (
			not existing_id.is_empty()
			and network.get_segment(existing_id) != null
			and not mapped.has(existing_id)
		):
			mapped.insert(0, existing_id)
		key_to_segment_ids[key] = mapped
		key_to_node_ids[key] = _nodes_at(
			network, anchors.get(key, {}) as Dictionary
		)
	if defer_publish:
		_publish_pending = true
		_publish_was_enabled = was_enabled
	else:
		network.set_emissions_enabled(was_enabled)
		network.notify_network_changed()
	before_revision = before_rev
	after_revision = network.get_revision()
	_live_state = after_state.duplicate(true)
	return {
		"ok": true,
		"reason": NO_REASON,
		"before_state": before_state,
		"after_state": after_state,
		"key_to_segment_ids": key_to_segment_ids,
		"key_to_node_ids": key_to_node_ids,
		"before_revision": before_revision,
		"after_revision": after_revision,
	}


## Restore a captured graph exactly, segment and node ids included. This is ordinary
## undo, so the global allocator is deliberately NOT rewound: other systems may have
## issued ids since, and moving the counters back would hand theirs out twice. The
## whole snapshot is refused when the live graph is no longer what this planner left
## there, so an unrelated road edit survives an undo of an earlier community command.
func revert(before_state: Dictionary) -> bool:
	var network := _network
	if network == null or before_state.is_empty():
		return false
	if not _matches_live_state(network):
		return false
	network.apply_state(before_state)
	_live_state = before_state.duplicate(true)
	return true


## Re-apply a captured after-state exactly, ids included. This is the redo path:
## nothing important is re-derived, so the segment and node ids are the same ones.
## Same allocator and stale-snapshot rules as revert().
func reapply(after_state: Dictionary) -> bool:
	return _reapply(after_state, false)


## `reapply()` with publication deferred, the redo half of `apply_deferred()`.
func reapply_deferred(after_state: Dictionary) -> bool:
	return _reapply(after_state, true)


func _reapply(after_state: Dictionary, defer_publish: bool) -> bool:
	var network := _network
	if network == null or after_state.is_empty():
		return false
	if not _matches_live_state(network):
		return false
	if defer_publish:
		_publish_pending = true
		_publish_was_enabled = network.set_emissions_enabled(false)
	network.apply_state(after_state)
	_live_state = after_state.duplicate(true)
	return true


## Emit the one coalesced `road_network_changed` a deferred apply owes its listeners
## and put the emission switch back where the caller left it. A no-op when nothing is
## pending, so a caller can publish unconditionally.
func publish() -> void:
	if not _publish_pending:
		return
	_publish_pending = false
	if _network == null:
		return
	_network.set_emissions_enabled(_publish_was_enabled)
	_network.notify_network_changed()


## Drop a deferred publication after a rollback: the graph is already back to its
## before-state, so no listener may be told anything happened. Restores the switch.
func cancel_publish() -> void:
	if not _publish_pending:
		return
	_publish_pending = false
	if _network != null:
		_network.set_emissions_enabled(_publish_was_enabled)



## True while the graph still holds what this planner (or the caller) last left live.
## No record yet means a state loaded from elsewhere; trust it, as before.
func _matches_live_state(network: RoadNetwork) -> bool:
	if _live_state.is_empty():
		return true
	return _states_equal(network.capture_state(), _live_state)


## Order-independent for dictionaries, order-sensitive for arrays and Packed*Arrays;
## a full capture is small (≤ ~500 segments), so an exact comparison is cheap enough
## for an undo and far safer than trusting a revision number alone.
static func _states_equal(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	if a is Dictionary:
		var left: Dictionary = a
		var right: Dictionary = b
		if left.size() != right.size():
			return false
		for key in left.keys():
			if not right.has(key):
				return false
			if not _states_equal(left[key], right[key]):
				return false
		return true
	if a is Array:
		var left_rows: Array = a
		var right_rows: Array = b
		if left_rows.size() != right_rows.size():
			return false
		for i in left_rows.size():
			if not _states_equal(left_rows[i], right_rows[i]):
				return false
		return true
	return a == b


# --- one edge ---------------------------------------------------------------

## Resolve, plan and build one edge on `network`. Returns
## {ok, reason, charge_cents, plan} and records the node ids the edge landed on in
## `batch_nodes`, so later edges in the same batch join them instead of splitting.
func _place(network: RoadNetwork, row: Dictionary, batch_nodes: Dictionary) -> Dictionary:
	if bool(row["existing"]):
		# The road is already on the network: nothing to build, nothing to charge.
		return {"ok": true, "reason": NO_REASON, "charge_cents": 0, "plan": {}}
	var profile: Variant = row["profile"]
	if not (profile is RoadProfile):
		return {"ok": false, "reason": "No road profile for %s." % row["key"], "charge_cents": 0}
	var start_id := _resolve_node(network, row, batch_nodes, true)
	var end_id := _resolve_node(network, row, batch_nodes, false)
	if not start_id.is_empty() and start_id == end_id:
		return {"ok": false, "reason": "An edge cannot loop back to its own node.", "charge_cents": 0}
	var start_position := _position_3d(row["a_pos"])
	var end_position := _position_3d(row["b_pos"])
	var start_node := network.get_road_node(start_id)
	if start_node != null:
		start_position = start_node.position
	var end_node := network.get_road_node(end_id)
	if end_node != null:
		end_position = end_node.position
	var placement := network.plan_placement(
		start_id,
		start_position,
		end_position,
		profile as RoadProfile,
		bool(row["is_curve"]),
		float(row["bulge"]),
		end_id
	)
	if not bool(placement.get("ok", false)):
		return {
			"ok": false,
			"reason": String(placement.get("reason", "Road placement refused.")),
			"charge_cents": 0,
		}
	if not network.apply_plan(placement):
		return {"ok": false, "reason": "Road placement failed.", "charge_cents": 0}
	# A T/crossing moves the edge's end onto the host, so record the nodes that exist now.
	_record_node(network, batch_nodes, row["a_key"], placement["start_position"])
	_record_node(network, batch_nodes, row["b_key"], placement["end_position"])
	for side in ["a", "b"]:
		var radius := float(row[side + "_turnaround"])
		var made := network.get_road_node(StringName(batch_nodes.get(row[side + "_key"], &"")))
		if radius > 0.0 and made != null:
			made.turnaround_m = radius
	return {
		"ok": true,
		"reason": NO_REASON,
		"charge_cents": int(placement.get("charge_cents", 0)),
		"plan": placement,
	}


func _resolve_node(
	network: RoadNetwork, row: Dictionary, batch_nodes: Dictionary, is_start: bool
) -> StringName:
	var node_key := StringName(row["a_key" if is_start else "b_key"])
	if not node_key.is_empty() and batch_nodes.has(node_key):
		var made := StringName(batch_nodes[node_key])
		if network.get_road_node(made) != null:
			return made
	var external := StringName(row["a_external" if is_start else "b_external"])
	if not external.is_empty() and network.get_road_node(external) != null:
		return external
	return &""


func _record_node(
	network: RoadNetwork, batch_nodes: Dictionary, node_key: StringName, position: Variant
) -> void:
	if node_key.is_empty() or not (position is Vector3):
		return
	var node := network.find_node_within(
		Vector2((position as Vector3).x, (position as Vector3).z), NODE_MATCH_M
	)
	if node != null:
		batch_nodes[node_key] = node.id


# --- edge rows --------------------------------------------------------------

## Normalise every row once. Failure names the first bad edge so a caller can ring
## the exact street in the HUD.
func _prepare(edges: Array[Dictionary]) -> Dictionary:
	var node_rows: Dictionary = {}
	for raw in edges:
		_collect_nodes(raw, node_rows)
	var rows: Array[Dictionary] = []
	var index := 0
	for raw in edges:
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", "")))
		if key.is_empty():
			return {
				"ok": false,
				"reason": "Road batch edge %d has no key." % index,
				"failed_key": &"",
				"rows": [],
			}
		var profile := _profile_for(edge)
		if profile == null:
			return {
				"ok": false,
				"reason": "Unknown road profile for %s." % key,
				"failed_key": key,
				"rows": [],
			}
		var is_curve := bool(edge.get("is_curve", false))
		var bulge := float(edge.get("bulge", 0.0))
		var a_key := StringName(str(edge.get("a", "")))
		var b_key := StringName(str(edge.get("b", "")))
		var a_point: Variant = _edge_point(edge, node_rows, a_key, "a")
		var b_point: Variant = _edge_point(edge, node_rows, b_key, "b")
		if a_point == null:
			return {
				"ok": false,
				"reason": "Road batch edge %s has no position for %s." % [key, a_key],
				"failed_key": key,
				"rows": [],
			}
		if b_point == null:
			return {
				"ok": false,
				"reason": "Road batch edge %s has no position for %s." % [key, b_key],
				"failed_key": key,
				"rows": [],
			}
		var a_pos: Vector2 = a_point
		var b_pos: Vector2 = b_point
		var existing_segment_id := StringName(str(edge.get("existing_segment_id", "")))
		var existing := (
			StringName(str(edge.get("source", ""))) == &"existing"
			or not existing_segment_id.is_empty()
		)
		var points := _edge_points(edge, a_pos, b_pos, is_curve, bulge)
		rows.append({
			"key": key,
			"a_key": a_key,
			"b_key": b_key,
			"a_pos": a_pos,
			"b_pos": b_pos,
			"a_external": _edge_external(edge, node_rows, a_key, "a"),
			"b_external": _edge_external(edge, node_rows, b_key, "b"),
			"a_turnaround": float((node_rows.get(a_key, {}) as Dictionary).get("turnaround_m", 0.0)),
			"b_turnaround": float((node_rows.get(b_key, {}) as Dictionary).get("turnaround_m", 0.0)),
			"profile": profile,
			"is_curve": is_curve,
			"bulge": bulge,
			"points": points,
			"existing": existing,
			"existing_segment_id": existing_segment_id,
		})
		index += 1
	return {"ok": true, "reason": NO_REASON, "failed_key": &"", "rows": rows}


## Node rows may arrive attached to an edge (`a_node`, `b_node`) or as the shared
## `nodes` array. First definition wins, so one node entry serves every edge.
func _collect_nodes(raw: Variant, table: Dictionary) -> void:
	if not (raw is Dictionary):
		return
	var edge: Dictionary = raw
	for side in ["a", "b"]:
		var value: Variant = edge.get(side + "_node", null)
		if value is Dictionary:
			_add_node_row(value as Dictionary, edge.get(side, ""), table)
	var nodes: Variant = edge.get("nodes", null)
	if nodes is Array:
		for node_raw in nodes as Array:
			if node_raw is Dictionary:
				_add_node_row(node_raw as Dictionary, "", table)


func _add_node_row(data: Dictionary, fallback_key: Variant, table: Dictionary) -> void:
	var node_key := StringName(str(data.get("key", fallback_key)))
	if node_key.is_empty() or table.has(node_key):
		return
	table[node_key] = data


func _edge_point(
	edge: Dictionary, node_rows: Dictionary, node_key: StringName, side: String
) -> Variant:
	if not node_key.is_empty() and node_rows.has(node_key):
		var row: Dictionary = node_rows[node_key]
		var from_row: Variant = _plan_point(row.get("pos", row.get("position", null)))
		if from_row != null:
			return from_row
	for field in [side + "_pos", side + "_point", side + "_xz"]:
		var value: Variant = _plan_point(edge.get(field, null))
		if value != null:
			return value
	return null


func _edge_external(
	edge: Dictionary, node_rows: Dictionary, node_key: StringName, side: String
) -> StringName:
	if not node_key.is_empty() and node_rows.has(node_key):
		var row: Dictionary = node_rows[node_key]
		var from_row := StringName(str(row.get("external_node_id", "")))
		if not from_row.is_empty():
			return from_row
	return StringName(str(edge.get(side + "_external_node_id", "")))


func _plan_point(value: Variant) -> Variant:
	if value is Vector2:
		return value
	if value is Vector3:
		return Vector2((value as Vector3).x, (value as Vector3).z)
	if value is Array:
		var row: Array = value
		if row.size() >= 2:
			return Vector2(float(row[0]), float(row[1]))
	return null


func _edge_points(
	edge: Dictionary, a: Vector2, b: Vector2, is_curve: bool, bulge: float
) -> PackedVector2Array:
	var raw: Variant = edge.get("points", null)
	var out := PackedVector2Array()
	if raw is PackedVector2Array:
		out = raw
	elif raw is Array:
		for point in raw as Array:
			var converted: Variant = _plan_point(point)
			if converted != null:
				out.append(converted)
	if out.size() < 2:
		out = RoadNetwork.sample_draft_2d(a, b, is_curve, bulge)
	return out


func _profile_for(edge: Dictionary) -> RoadProfile:
	var direct: Variant = edge.get("profile", null)
	if direct is RoadProfile:
		return direct as RoadProfile
	var wanted := StringName(str(edge.get("profile_id", "")))
	if wanted.is_empty():
		wanted = StringName(
			CLASS_PROFILES.get(StringName(str(edge.get("class", ""))), &"street")
		)
	if wanted.is_empty():
		wanted = &"street"
	return _profiles().get_profile(wanted)


func _profiles() -> RoadProfileLibrary:
	if _library == null:
		_library = RoadProfileLibrary.new()
	return _library


# --- maps for the committed plan -------------------------------------------

## The segments an edge ended up as, ordered along its draft. One key maps to several
## ids after a split: a crossing edge, a later batch edge, or an existing road clipped
## into several spans all come back as more than one segment.
func _segments_along(network: RoadNetwork, polyline: PackedVector2Array) -> Array[StringName]:
	var out: Array[StringName] = []
	if polyline.size() < 2:
		return out
	var found: Array[Dictionary] = []
	for segment in network.get_segments():
		var midpoint := segment.sample_point(segment.get_length() * 0.5)
		var point := Vector2(midpoint.x, midpoint.z)
		var closest := _closest_along(polyline, point)
		if float(closest["distance"]) > ALONG_TOLERANCE_M:
			continue
		found.append({"id": segment.id, "along": float(closest["along"])})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["along"]) - float(b["along"])) > 0.001:
			return float(a["along"]) < float(b["along"])
		return String(a["id"]) < String(b["id"])
	)
	for row in found:
		out.append(StringName(row["id"]))
	return out


## {key: [a_node_id, b_node_id]} for the nodes an edge landed on.
func _nodes_at(network: RoadNetwork, anchor: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for side in ["a", "b"]:
		var value: Variant = anchor.get(side, null)
		if not (value is Vector3):
			continue
		var node := network.find_node_within(
			Vector2((value as Vector3).x, (value as Vector3).z), NODE_MATCH_M
		)
		if node != null and not out.has(node.id):
			out.append(node.id)
	return out


## {"along": arc distance of the closest point, "distance": metres to the polyline}.
func _closest_along(polyline: PackedVector2Array, point: Vector2) -> Dictionary:
	var best := {"along": 0.0, "distance": INF}
	var travelled := 0.0
	for i in polyline.size() - 1:
		var span := polyline[i + 1] - polyline[i]
		var span_length := span.length()
		if span_length <= 0.000001:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(point, polyline[i], polyline[i + 1])
		var distance := point.distance_to(closest)
		if distance < float(best["distance"]):
			best = {"along": travelled + polyline[i].distance_to(closest), "distance": distance}
		travelled += span_length
	return best


# --- helpers ----------------------------------------------------------------

func _draft_2d(placement: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var draft: Variant = placement.get("draft", PackedVector3Array())
	if not (draft is PackedVector3Array):
		return out
	for point in draft as PackedVector3Array:
		out.append(Vector2(point.x, point.z))
	return out


func _position_3d(point: Variant) -> Vector3:
	if point is Vector3:
		return point
	var flat: Vector2 = point
	return Vector3(flat.x, 0.0, flat.y)


func _plan_result(
	ok: bool, reason: String, failed_key: StringName, charge: int, per_edge: Dictionary
) -> Dictionary:
	return {
		"ok": ok,
		"reason": reason,
		"failed_key": failed_key,
		"charge_cents": charge,
		"per_edge_cents": per_edge,
	}


func _apply_failure(reason: String, failed_key: StringName) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"failed_key": failed_key,
		"before_state": {},
		"after_state": {},
		"key_to_segment_ids": {},
		"key_to_node_ids": {},
		"before_revision": -1,
		"after_revision": -1,
	}
