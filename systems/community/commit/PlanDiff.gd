class_name PlanDiff
extends RefCounted
## CP5.1 - the diff between a committed community and its revision (DESIGN.md §8).
##
## `diff(previous, next, committed, context)` compares two `PlanEvaluator` results by
## **plan key** and resolves every existing entity through the committed plan's
## `key_to_segment_ids` / `key_to_parcel_ids` maps, so a revision touches only what
## actually moved:
##
##   streets  added / removed / changed   (a changed street is removed and rebuilt)
##   lots     added / removed / reshaped / attribute-only changes
##
## Adopted existing roads (`source == "existing"` or an `existing_segment_id`) are never
## in the mutation sets: they are not this community's to remove or rebuild (CP4.2).
##
## Pure: no service, no Resource write, no id allocation. The caller passes the building
## data it read on the main thread (`context.buildings` / `context.built_lots`), so the
## same call runs in a test, in the command and in a re-prepare.
##
## Two rules from DESIGN.md §8 are enforced here as **blocking** issues, each naming the
## building and carrying the Focus fix (`select_item` on the plan key):
##
##   lot_holds_building      a built lot may change attributes, never shape, and may not
##                           be removed
##   street_holds_building   a street with a building on it may not be moved or removed
##
## The charge is new streets, paths and lots only: removed infrastructure refunds
## nothing, and a reshaped/attribute-only lot is not new work. `QuoteEstimator.quote()`
## is called once on a filtered graph - the added/changed edges stay priced, every
## retained edge is marked `existing` so it neither costs nor hides a junction - which
## keeps the quote on the same function the HUD and the commit use.

const KIND_LOT := &"lot"
const SEVERITY_BLOCKING := &"blocking"
const CODE_LOT_BUILT := &"lot_holds_building"
const CODE_STREET_BUILT := &"street_holds_building"
const GATE := &"revision"

## A vertex that moved less than this is the same vertex (a float round-trip).
const SHAPE_TOLERANCE_M := 0.05
## Street-under-building probe spacing.
const STREET_SAMPLE_M := 2.0


## `previous` / `next` are `PlanEvaluator.evaluate()` results. `committed` is
## `{key_to_segment_ids, key_to_node_ids, key_to_parcel_ids}` (String keys, id arrays;
## plain data or a plan's own maps). `context` keys, all optional:
##   snapshot      the session's preview snapshot (profile_table -> quote rates)
##   buildings     [{id, name, parcel_id, footprint: PackedVector2Array}]
##   built_lots    {parcel_id: [{id, name}]}   (from the zoning parcels' building links)
## Returns the diff described above; `ok` is false only for a blocking issue or an
## unusable pair of evaluations.
static func diff(
	previous: Dictionary, next: Dictionary, committed: Dictionary = {}, context: Dictionary = {}
) -> Dictionary:
	var out := {
		"ok": false,
		"reason": "",
		"streets": {
			"added": [] as Array[Dictionary],
			"removed": [] as Array[Dictionary],
			"changed": [] as Array[Dictionary],
			"remove_segment_ids": [] as Array[StringName],
			"retained": [] as Array[Dictionary],
		},
		"lots": {
			"added": [] as Array[Dictionary],
			"removed": [] as Array[Dictionary],
			"reshaped": [] as Array[Dictionary],
			"attributes": [] as Array[Dictionary],
		},
		"issues": [] as Array[Dictionary],
		"quote": {"items": [] as Array[Dictionary], "total_cents": 0},
		"charge_cents": 0,
		"counts": {},
	}
	if previous.is_empty() or next.is_empty():
		out["reason"] = "The plan has no evaluation to compare."
		return out
	var previous_streets := _edge_map(previous)
	var next_streets := _edge_map(next)
	var previous_lots := _lot_map(previous)
	var next_lots := _lot_map(next)
	var segment_map := _map_of(committed, "key_to_segment_ids", "segments")
	var parcel_map := _map_of(committed, "key_to_parcel_ids", "parcels")

	var streets: Dictionary = out["streets"]
	var added: Array[Dictionary] = streets["added"]
	var removed: Array[Dictionary] = streets["removed"]
	var changed: Array[Dictionary] = streets["changed"]
	var retained: Array[Dictionary] = streets["retained"]
	var remove_segment_ids: Array[StringName] = streets["remove_segment_ids"]
	var previous_keys: Array = previous_streets.keys()
	previous_keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	var next_keys: Array = next_streets.keys()
	next_keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for key in previous_keys:
		var old_edge: Dictionary = previous_streets[key]
		if _is_adopted(old_edge):
			# An adopted span stays exactly as it is, under every rule.
			continue
		if not next_streets.has(key):
			var ids := _ids_for(segment_map, StringName(str(key)))
			removed.append({"key": StringName(str(key)), "segment_ids": ids})
			for id in ids:
				if not remove_segment_ids.has(id):
					remove_segment_ids.append(id)
			continue
		var new_edge: Dictionary = next_streets[key]
		if _same_edge(old_edge, new_edge):
			if not _is_adopted(new_edge):
				retained.append(new_edge)
			continue
		var old_ids := _ids_for(segment_map, StringName(str(key)))
		changed.append({"key": StringName(str(key)), "edge": new_edge, "segment_ids": old_ids})
		for id in old_ids:
			if not remove_segment_ids.has(id):
				remove_segment_ids.append(id)
	for key in next_keys:
		if previous_streets.has(key):
			continue
		var edge: Dictionary = next_streets[key]
		if _is_adopted(edge):
			continue
		added.append(edge)
	# Retained rows are needed for junction/grade context only; pricing must not charge
	# them, so the caller marks them `existing` when it builds the quote graph.

	var lots: Dictionary = out["lots"]
	var previous_lot_keys: Array = previous_lots.keys()
	previous_lot_keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	var next_lot_keys: Array = next_lots.keys()
	next_lot_keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for key in previous_lot_keys:
		var old_lot: Dictionary = previous_lots[key]
		var parcel_id := _first_id(parcel_map, StringName(str(key)))
		if not next_lots.has(key):
			# The outline is kept so the built-lot guard can still find the building when
			# a generator revision moved every plan key (see `_names_in_polygon`).
			lots["removed"].append({
				"key": StringName(str(key)),
				"parcel_id": parcel_id,
				"polygon": _polygon(old_lot.get("polygon", PackedVector2Array())),
			})
			continue
		var new_lot: Dictionary = next_lots[key]
		if _same_polygon(old_lot, new_lot):
			if _lot_attributes(old_lot) != _lot_attributes(new_lot):
				lots["attributes"].append({"key": StringName(str(key)), "parcel_id": parcel_id, "edge": new_lot})
			continue
		lots["reshaped"].append({"key": StringName(str(key)), "parcel_id": parcel_id, "edge": new_lot})
	for key in next_lot_keys:
		if previous_lots.has(key):
			continue
		var added_lot: Dictionary = next_lots[key]
		# The commit builds only lots with a usable outline (`parcel_row()` returns `{}`
		# for a degenerate one, e.g. a remnant the tiler clipped to nothing). A revision
		# must count and build the same set, or it refuses on a lot the commit ignores.
		if ZoneParcel.canonical_outline(_polygon(added_lot.get("polygon", PackedVector2Array())), 0.0).is_empty():
			continue
		lots["added"].append(added_lot)

	_guard_built_lots(out, committed, context, parcel_map, previous_lots)
	_guard_lost_buildings(out, context, previous_lots, next_lots)
	_guard_built_streets(out, previous_streets, previous_streets.keys(), context)

	var quote := _quote(previous, next, out, context)
	out["quote"] = quote
	out["charge_cents"] = int(quote.get("total_cents", 0))
	out["counts"] = {
		"streets_added": added.size(),
		"streets_removed": removed.size(),
		"streets_changed": changed.size(),
		"lots_added": (lots["added"] as Array).size(),
		"lots_removed": (lots["removed"] as Array).size(),
		"lots_reshaped": (lots["reshaped"] as Array).size(),
		"lots_changed": (lots["attributes"] as Array).size(),
		"charge_cents": out["charge_cents"],
	}
	var blocking := blocking_issues(out["issues"])
	if not blocking.is_empty():
		out["reason"] = str((blocking[0] as Dictionary).get("reason", "The revision is blocked."))
		return out
	out["ok"] = true
	return out


## Every blocking issue, in stable order.
static func blocking_issues(issues: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("severity", &""))) == SEVERITY_BLOCKING:
			out.append((raw as Dictionary).duplicate(true))
	return out


## The stable signature of a diff: the set of mutated plan keys. A re-prepare that
## changes it is a different revision and must be reviewed again.
static func signature(diff: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var streets: Dictionary = diff.get("streets", {})
	for key in ["added", "removed", "changed"]:
		for raw in (streets.get(key, []) as Array):
			if raw is Dictionary:
				out.append("s:%s:%s" % [key, str((raw as Dictionary).get("key", &""))])
	var lots: Dictionary = diff.get("lots", {})
	for key in ["added", "removed", "reshaped", "attributes"]:
		for raw in (lots.get(key, []) as Array):
			if raw is Dictionary:
				out.append("l:%s:%s" % [key, str((raw as Dictionary).get("key", &""))])
	out.sort()
	return out


# --- quote ------------------------------------------------------------------

## Price the added streets/paths and the added lots only, through `QuoteEstimator`.
## Retained edges ride along as `existing` so a junction with an untouched street is
## still counted (and still free), and so grading ignores them.
static func _quote(
	_previous: Dictionary, next: Dictionary, out: Dictionary, context: Dictionary
) -> Dictionary:
	var streets: Dictionary = out["streets"]
	var graph: Dictionary = next.get("street_graph", {}) if next.get("street_graph", {}) is Dictionary else {}
	var edges: Array[Dictionary] = []
	for raw in streets.get("added", []) as Array:
		if raw is Dictionary:
			edges.append((raw as Dictionary).duplicate(true))
	for raw in streets.get("changed", []) as Array:
		if raw is Dictionary:
			var row: Dictionary = raw
			var edge: Variant = row.get("edge", {})
			if edge is Dictionary:
				edges.append((edge as Dictionary).duplicate(true))
	for raw in streets.get("retained", []) as Array:
		if not (raw is Dictionary):
			continue
		var retained: Dictionary = (raw as Dictionary).duplicate(true)
		retained["source"] = &"existing"
		retained["existing"] = true
		retained["existing_segment_id"] = &""
		edges.append(retained)
	var filtered_graph := {
		"nodes": graph.get("nodes", []),
		"edges": edges,
	}
	var lots: Array[Dictionary] = []
	for raw in (out["lots"] as Dictionary).get("added", []) as Array:
		if raw is Dictionary:
			lots.append((raw as Dictionary).duplicate(true))
	var snapshot: Dictionary = context.get("snapshot", {})
	return QuoteEstimator.quote({
		"street_graph": filtered_graph,
		"lots": lots,
		"revision": int(next.get("revision", 0)),
	}, snapshot)


# --- building guards --------------------------------------------------------

static func _guard_built_lots(
	out: Dictionary, committed: Dictionary, context: Dictionary, parcel_map: Dictionary,
	previous_lots: Dictionary
) -> void:
	var built := _built_lots(context)
	if built.is_empty():
		return
	var lots: Dictionary = out["lots"]
	for group in ["reshaped", "removed"]:
		for raw in (lots.get(group, []) as Array):
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var key := StringName(str(row.get("key", &"")))
			var parcel_id := StringName(str(row.get("parcel_id", _first_id(parcel_map, key))))
			var names := _names_for(built, parcel_id)
			if names.is_empty():
				# A revision may re-key every lot (the generator re-runs), so the stored
				# map can miss an old key. A building whose footprint sits inside the old
				# outline names the lot anyway: protection must not depend on key stability.
				names = _names_in_polygon(_buildings(context), _polygon(row.get("polygon", PackedVector2Array())))
			if names.is_empty():
				continue
			_add_blocking(
				out["issues"], CODE_LOT_BUILT,
				"Lot '%s' holds %s; move or demolish it before %s the lot." % [
					str(key), _join_names(names),
					"reshaping" if group == "reshaped" else "removing",
				],
				key
			)


static func _guard_built_streets(
	out: Dictionary, previous_streets: Dictionary, keys: Array, context: Dictionary
) -> void:
	var buildings := _buildings(context)
	if buildings.is_empty():
		return
	var streets: Dictionary = out["streets"]
	var touched: Dictionary = {}
	for group in ["removed", "changed"]:
		for raw in (streets.get(group, []) as Array):
			if raw is Dictionary:
				touched[StringName(str((raw as Dictionary).get("key", &"")))] = group
	var ordered: Array = touched.keys()
	ordered.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for raw_key in ordered:
		var key := StringName(str(raw_key))
		if not previous_streets.has(key) or not keys.has(key):
			continue
		var edge: Dictionary = previous_streets[key]
		var hit := _building_on_edge(edge, buildings)
		if hit.is_empty():
			continue
		_add_blocking(
			out["issues"], CODE_STREET_BUILT,
			"Street '%s' passes %s; move the building before %s the street." % [
				str(key), str(hit.get("name", hit.get("id", "a building"))),
				"removing" if StringName(str(touched[raw_key])) == &"removed" else "moving",
			],
			key
		)


## The first building whose footprint contains a point on the street centreline.
static func _building_on_edge(edge: Dictionary, buildings: Array[Dictionary]) -> Dictionary:
	var points := _polygon(edge.get("points", PackedVector2Array()))
	if points.size() < 2:
		return {}
	for raw in buildings:
		var building: Dictionary = raw
		var footprint := _polygon(building.get("footprint", PackedVector2Array()))
		if footprint.size() < 3:
			continue
		if _polyline_hits(points, footprint):
			return building
	return {}


static func _polyline_hits(points: PackedVector2Array, footprint: PackedVector2Array) -> bool:
	for index in points.size() - 1:
		var a := points[index]
		var b := points[index + 1]
		var span := a.distance_to(b)
		var steps := maxi(1, int(ceil(span / STREET_SAMPLE_M)))
		for step in steps + 1:
			if Geom2D.point_in_polygon(a.lerp(b, float(step) / float(steps)), footprint):
				return true
	return false


static func _add_blocking(
	issues: Array, code: StringName, reason: String, target_key: StringName
) -> void:
	issues.append({
		"code": code,
		"gate": GATE,
		"severity": SEVERITY_BLOCKING,
		"reason": reason,
		"target_key": target_key,
		"fix": {
			"action": &"select_item",
			"step": &"lots" if code == CODE_LOT_BUILT else &"streets",
			"key": target_key,
		},
	})


# --- context ----------------------------------------------------------------

## `{String(parcel_id): [name]}` from the caller's `built_lots` and building rows.
static func _built_lots(context: Dictionary) -> Dictionary:
	var out := {}
	var rows: Variant = context.get("built_lots", {})
	if rows is Dictionary:
		for key in (rows as Dictionary).keys():
			var names: Array[String] = []
			var values: Variant = (rows as Dictionary)[key]
			if values is Array:
				for raw in values as Array:
					if raw is Dictionary:
						names.append(str((raw as Dictionary).get("name", (raw as Dictionary).get("id", "a building"))))
					else:
						names.append(str(raw))
			if not names.is_empty():
				out[str(key)] = names
	for raw in _buildings(context):
		var building: Dictionary = raw
		var parcel_id := str(building.get("parcel_id", ""))
		if parcel_id.is_empty():
			continue
		var name := str(building.get("name", building.get("id", "a building")))
		if not out.has(parcel_id):
			out[parcel_id] = [] as Array[String]
		var names: Array = out[parcel_id]
		if not names.has(name):
			names.append(name)
			out[parcel_id] = names
	return out


static func _buildings(context: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Variant = context.get("buildings", [])
	if not (rows is Array):
		return out
	for raw in rows as Array:
		if raw is Dictionary and not (raw as Dictionary).is_empty():
			out.append(raw as Dictionary)
	return out


## A building whose footprint no next lot contains would lose its lot. This catches a
## revision that re-keys (or re-lays) every lot, where the key-based guard above cannot
## tie the old lot to its parcel: the house must still be named and the revision refused.
static func _guard_lost_buildings(
	out: Dictionary, context: Dictionary, previous_lots: Dictionary, next_lots: Dictionary
) -> void:
	for building in _buildings(context):
		var footprint := _polygon(building.get("footprint", PackedVector2Array()))
		if footprint.size() < 3:
			continue
		var centre := Vector2.ZERO
		for point in footprint:
			centre += point
		centre /= float(footprint.size())
		# The lot the building sits on now, by geometry (the key may have moved).
		var old_key := &""
		for key in previous_lots.keys():
			var old_lot: Dictionary = previous_lots[key]
			if Geom2D.point_in_polygon(centre, _polygon(old_lot.get("polygon", PackedVector2Array()))):
				old_key = StringName(str(key))
				break
		if old_key == &"":
			continue
		var covered := false
		for key in next_lots.keys():
			var lot: Dictionary = next_lots[key]
			if Geom2D.point_in_polygon(centre, _polygon(lot.get("polygon", PackedVector2Array()))):
				covered = true
				break
		if covered:
			continue
		var name := str(building.get("name", building.get("id", "a building")))
		_add_blocking(
			out["issues"], CODE_LOT_BUILT,
			"Lot '%s' holds %s; move or demolish it before removing the lot." % [str(old_key), name],
			old_key
		)
		return


## Buildings whose footprint lies inside `polygon`, by name.
static func _names_in_polygon(buildings: Array[Dictionary], polygon: PackedVector2Array) -> Array[String]:
	var names: Array[String] = []
	if polygon.size() < 3:
		return names
	for building in buildings:
		var footprint := _polygon(building.get("footprint", PackedVector2Array()))
		if footprint.size() < 3:
			continue
		var inside := true
		for point in footprint:
			if not Geom2D.point_in_polygon(point, polygon):
				inside = false
				break
		if not inside:
			continue
		var name := str(building.get("name", building.get("id", "a building")))
		if not names.has(name):
			names.append(name)
	return names


static func _names_for(built: Dictionary, parcel_id: StringName) -> Array[String]:
	var out: Array[String] = []
	if parcel_id == &"":
		return out
	var values: Variant = built.get(String(parcel_id), [])
	if values is Array:
		for raw in values as Array:
			out.append(str(raw))
	return out


static func _join_names(names: Array[String]) -> String:
	if names.size() == 1:
		return str(names[0])
	return "%s and %d more" % [str(names[0]), names.size() - 1]


# --- evaluation rows --------------------------------------------------------

static func _edge_map(evaluation: Dictionary) -> Dictionary:
	var graph: Dictionary = evaluation.get("street_graph", {}) if evaluation.get("street_graph", {}) is Dictionary else {}
	var out := {}
	for raw in (graph.get("edges", []) as Array):
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", &"")))
		if key == &"":
			continue
		out[key] = edge
	return out


static func _lot_map(evaluation: Dictionary) -> Dictionary:
	var out := {}
	for raw in (evaluation.get("lots", []) as Array):
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != KIND_LOT:
			continue
		var key := StringName(str(lot.get("key", &"")))
		if key == &"":
			continue
		out[key] = lot
	return out


static func _is_adopted(edge: Dictionary) -> bool:
	if StringName(str(edge.get("source", &"generated"))) == &"existing":
		return true
	return StringName(str(edge.get("existing_segment_id", &""))) != &""


static func _same_edge(a: Dictionary, b: Dictionary) -> bool:
	if StringName(str(a.get("class", &""))) != StringName(str(b.get("class", &""))):
		return false
	if StringName(str(a.get("profile_id", &""))) != StringName(str(b.get("profile_id", &""))):
		return false
	if bool(a.get("is_curve", false)) != bool(b.get("is_curve", false)):
		return false
	if absf(float(a.get("bulge", 0.0)) - float(b.get("bulge", 0.0))) > SHAPE_TOLERANCE_M:
		return false
	return _same_points(
		_polygon(a.get("points", PackedVector2Array())),
		_polygon(b.get("points", PackedVector2Array()))
	)


static func _same_polygon(a: Dictionary, b: Dictionary) -> bool:
	return _same_points(
		_polygon(a.get("polygon", PackedVector2Array())),
		_polygon(b.get("polygon", PackedVector2Array()))
	)


static func _same_points(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	for index in a.size():
		if a[index].distance_to(b[index]) > SHAPE_TOLERANCE_M:
			return false
	return true


static func _lot_attributes(lot: Dictionary) -> String:
	return "%d|%s|%s|%s|%s" % [
		int(lot.get("zone", 0)),
		str(lot.get("garage", &"")),
		str(bool(lot.get("pinned", false))),
		str(lot.get("setbacks_m", Vector3.ZERO)),
		str(lot.get("frontage_edge", &"")) + "|" + str(lot.get("access_edge", &"")),
	]


## A plan's maps arrive either under the plan's own names (`key_to_segment_ids`) or
## under `CommunityTransaction.plan_key_maps()`'s shorter ones (`segments`).
static func _map_of(committed: Dictionary, primary: String, alias: String) -> Dictionary:
	var value: Variant = committed.get(primary)
	if value == null:
		value = committed.get(alias)
	return value if value is Dictionary else {}


static func _ids_for(source: Dictionary, key: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var values: Variant = source.get(key)
	if values == null:
		values = source.get(String(key))
	if values is Array:
		for raw in values as Array:
			var id := StringName(str(raw))
			if id != &"":
				out.append(id)
	elif values != null:
		var id := StringName(str(values))
		if id != &"":
			out.append(id)
	return out


static func _first_id(source: Dictionary, key: StringName) -> StringName:
	var ids := _ids_for(source, key)
	return ids[0] if not ids.is_empty() else &""


static func _polygon(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw as Vector2)
	return out
