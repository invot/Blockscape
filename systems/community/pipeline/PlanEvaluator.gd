class_name PlanEvaluator
extends RefCounted
## CP2.2 - pure plan evaluation for the live preview (DESIGN.md §7, §10).
##
## One static entry point, `evaluate(snapshot, previous)`, turns the session's plain-data
## snapshot into the preview result. No scene, no autoload, no Resource: the same call runs on
## a WorkerThreadPool thread, synchronously in a test, and from a `-s` probe. Order is the
## DESIGN §7 order:
##   boundary -> entries -> StreetSynth -> StreetOverrides -> BlockExtractor -> AlleyCarver
##   -> LotTiler/LotReflow (with overrides) -> paths -> counts -> issues -> quote.
##
## ZoneCarver / ZoneLayouts (CP2.5) are loaded BY PATH and skipped when the files are not in
## the checkout yet, so this task does not wait for its parallel neighbour. Loading happens
## once, on the thread that first asks; `PreviewPipeline` prewarms it on the main thread.
##
## Reuse: a block whose geometry hash and the override list are unchanged reuses the previous
## result's lots (`previous["_block_cache"]`), which is what makes a lot-only edit cheap.
##
## Everything here is plain data: Dictionaries, Arrays, Packed*Array and Vector2/Vector3.

const RESULT_VERSION := 1
const ZONE_CARVER_PATH := "res://systems/community/generation/ZoneCarver.gd"
const ZONE_LAYOUTS_PATH := "res://systems/community/generation/ZoneLayouts.gd"
const MODE_NAMES: Array[StringName] = [&"road", &"bike", &"walk"]
const LOT_KINDS: Array[StringName] = [&"lot", &"gap", &"path", &"commons"]
## Pending records that replace whole plan sections. They are applied to a scratch copy of
## the snapshot before evaluation (CP3.6) instead of being appended to the override list,
## because they are not override rows at all.
const PENDING_STRUCTURE_KINDS: Array[StringName] = [
	&"set_edges", &"set_entries", &"set_zone", &"remove_zone",
]
## Override kinds that move the street graph. A plan whose records are all lot or block
## records keeps its generated graph (CP5.3): a lot edit costs no generation at all.
const GRAPH_OVERRIDE_KINDS: Array[StringName] = [
	&"move_node", &"delete_edge", &"add_edge", &"set_edge_profile", &"set_edge_curve",
]

## Loaded once per process. `null` means "CP2.5 is not in this checkout yet"; zones are then
## subtracted by BlockExtractor (which already understands zone polygons) and their interior
## layouts are skipped.
static var _zone_scripts_loaded := false
static var _zone_carver: GDScript = null
static var _zone_layouts: GDScript = null


## The seam frozen in DESIGN §10. Pure and deterministic for equal input.
##
## CP5.3 adds one OPTIONAL third argument, the cooperative cancellation token (see
## `PlanJob`). Every existing caller keeps its 2-argument meaning and result; a job that
## is superseded mid-pass returns a `cancelled` result instead of finishing work nobody
## will paint. Recorded as CR-CP5.3-a in the wave report (skills/01 §11).
static func evaluate(
	snapshot: Dictionary, previous: Dictionary = {}, job: RefCounted = null
) -> Dictionary:
	var started := Time.get_ticks_usec()
	# A live drag of the boundary, of the entries or of a zone is previewed on a scratch
	# copy: the caller's snapshot is never mutated, no history is recorded, and the
	# revision/quote stay the plan's.
	snapshot = pending_snapshot(snapshot)
	var edges := _rows(snapshot.get("edges", []))
	var params := worker_params(snapshot)
	var boundary := ArcEdgeMath.boundary_polygon(edges)
	var issues: Array[Dictionary] = []
	var entries := _resolve_entries(edges, _rows(snapshot.get("entries", [])), boundary)
	if snapshot.get("outline_only", false):
		return {
			"revision": int(snapshot.get("revision", 0)), "outline_only": true,
			"boundary": boundary, "edge_rows": edges, "entries": entries,
			"street_graph": {}, "blocks": [], "lots": [], "zones": [], "paths": [],
			"counts": _counts(boundary, {}, [], [], []), "issues": [],
		}
	var overrides := effective_overrides(snapshot)
	var zones := _resolve_zones(_rows(snapshot.get("zones", [])))
	if not zones.is_empty():
		var zone_rows: Array[Dictionary] = []
		for zone in zones:
			zone_rows.append({
				"key": zone["key"],
				"category": StringName(str(zone["category_name"])),
				"zone": int(zone["zone"]),
				"polygon": zone["polygon"],
			})
		params["zone_polygons"] = zone_rows

	var timings: Dictionary = {}
	var revision := int(snapshot.get("revision", 0))
	var mark := Time.get_ticks_usec()
	# Incremental evaluation (CP5.3): the street graph is a pure function of the boundary,
	# the entries, the generation params and the street records, so a lot-only edit, a
	# params-free warm pass and an unchanged plan all reuse it. A street drag changes the
	# key and regenerates, which is exactly the DESIGN §7 split.
	var existing := _existing_rows(snapshot)
	var graph_key := _graph_key(boundary, entries, params, overrides, existing)
	var graph := _reused_graph(previous, graph_key)
	var graph_reused := not graph.is_empty()
	if not graph_reused:
		graph = StreetSynth.generate(boundary, entries, params, existing)
		timings["generate"] = Time.get_ticks_usec() - mark
		mark = Time.get_ticks_usec()
		graph = StreetOverrides.apply(graph, overrides)
		timings["overrides"] = Time.get_ticks_usec() - mark
		mark = Time.get_ticks_usec()
	timings["generate"] = int(timings.get("generate", 0))
	timings["overrides"] = int(timings.get("overrides", 0))
	# The pristine street graph, before `_carve_alleys()` and `_append_walk_gaps()` add
	# derived edges to the working copy. A warm pass must start from THIS one: a walk-gap
	# edge participates in `FrontageLoop._classify()`, so reusing the finished graph would
	# retag stretches and move every lot key.
	var graph_base := graph.duplicate(true)
	if _stale(job, revision):
		return _cancelled_result(revision, started, mark)
	_append_issues(issues, graph.get("issues", []))

	var blocks_stage := _build_blocks(boundary, graph, graph_key, zones, params, edges, previous, overrides)
	var blocks: Array[Dictionary] = blocks_stage["blocks"]
	# Diagnostic only, and only a street gesture can have one: a plan with no street
	# records pays nothing for it (the cold-plan path must not get slower for a report).
	var affected_blocks: Array[StringName] = []
	for row in overrides:
		if GRAPH_OVERRIDE_KINDS.has(StringName(str(row.get("kind", &"")))):
			affected_blocks = _affected_block_keys(blocks, graph, overrides)
			break
	if _stale(job, revision):
		return _cancelled_result(revision, started, mark)
	_append_issues(issues, blocks_stage["boundary_issues"])
	_append_issues(issues, blocks_stage["issues"])
	var zone_lots: Array[Dictionary] = blocks_stage["zone_lots"]
	var zone_paths: Array[Dictionary] = blocks_stage["paths"]
	var reused_block_stage := bool(blocks_stage["reused"])
	timings["blocks"] = Time.get_ticks_usec() - mark
	mark = Time.get_ticks_usec()

	var previous_cache := _dict(previous.get("_block_cache", {}))
	var block_cache: Dictionary = {}
	var lots: Array[Dictionary] = []
	var reused_blocks := 0
	## CP5.3 instrumentation: how many blocks actually re-tiled this pass, and which. A
	## test asserts on these numbers, the report quotes them, and PlanGolden strips them
	## from the golden hash because they are a property of the path taken, not the plan.
	var tile_calls := 0
	var retiled: Array[StringName] = []
	for block in blocks:
		var block_key := StringName(str(block.get("key", &"block")))
		var block_params := _block_params(params, block_key, overrides)
		# A carved half also replays the garage pins that were written against its
		# parent block key (CP3.4): the garage flip must not lose a player's pin.
		var block_overrides := _block_override_rows(overrides, block)
		# `hash()` (not `var_to_str` + FNV): this is an in-process cache key for one plan,
		# not an identity that outlives the process, and `var_to_str` on 53 block polygons
		# was ~20 ms of a lot-only edit. Collisions would mean a reused tiling for a block
		# whose polygon, holes, params and lot records all hash equal - 64-bit space, and
		# the golden test would catch a wrong reuse immediately.
		var block_hash := str(hash([
			String(block_key),
			block.get("polygon", PackedVector2Array()), block.get("holes", []),
			block_params, _lot_overrides(block_overrides, block_key),
			bool(block.get("alley", false)), _loop_signature(block),
		]))
		var block_lots: Array = []
		if previous_cache.has(block_hash):
			var cached: Variant = previous_cache[block_hash]
			if cached is Array and not (cached as Array).is_empty():
				block_lots = cached
				reused_blocks += 1
		if block_lots.is_empty():
			var tile_params := block_params
			if job != null:
				# Added after the block hash: cancellation is not part of the plan.
				tile_params = block_params.duplicate()
				tile_params["cancelled"] = _stale.bind(job, revision)
			block_lots = LotTiler.tile(block, tile_params, block_overrides)
			if _stale(job, revision):
				return _cancelled_result(revision, started, mark)
			tile_calls += 1
			retiled.append(block_key)
		for raw in block_lots:
			if raw is Dictionary:
				lots.append(raw as Dictionary)
		block_cache[block_hash] = block_lots
		# Coverage is Gate 4's job at commit (`LotTiler.check_coverage`); it is O(lots²)
		# polygon intersections, which would blow the 33 ms preview budget for a 120-lot
		# plan. The preview reports the tiler's own per-lot advisories instead.
		for raw in block_lots:
			if not (raw is Dictionary):
				continue
			var lot: Dictionary = raw
			for raw_issue in _rows(lot.get("issues", [])):
				issues.append(raw_issue.duplicate(true))

	timings["lots"] = Time.get_ticks_usec() - mark
	mark = Time.get_ticks_usec()
	if _stale(job, revision):
		return _cancelled_result(revision, started, mark)
	# Keep the cache geometry-only. Changing the community use must also retag
	# reused lots, while explicit custom zones keep their own use.
	var use := StringName(str(params.get("land_use", "")))
	if use != &"":
		for index in lots.size():
			var lot: Dictionary = lots[index].duplicate()
			match use:
				&"commercial", &"office": lot["zone"] = ZoneParcel.Zone.COMMERCIAL
				&"industrial": lot["zone"] = ZoneParcel.Zone.INDUSTRIAL
				&"public": lot["zone"] = ZoneParcel.Zone.PARK if index % 3 == 2 else ZoneParcel.Zone.CIVIC
				&"mixed": lot["zone"] = ZoneParcel.Zone.COMMERCIAL if index % 3 == 0 else ZoneParcel.Zone.RESIDENTIAL
				_: lot["zone"] = ZoneParcel.Zone.RESIDENTIAL
			lots[index] = lot
	for raw in zone_lots:
		lots.append(raw)
	# A walk gap is a real walkway, not only a hover guide. This runs AFTER block
	# extraction and lot tiling, so the walk band is never carved out of the block a second
	# time: the tiler's `path` item stays the corridor's only footprint in the lots, and the
	# edge added here is what `paths`, `path_m` and the quote read.
	_append_walk_gaps(graph, blocks, params, overrides)
	_append_entry_links(graph, snapshot, params)
	var paths := _collect_paths(graph)
	paths.append_array(zone_paths)
	var counts := _counts(boundary, graph, blocks, lots, paths)
	var block_rows: Array[Dictionary] = []
	for block in blocks:
		block_rows.append({
			"key": block.get("key", &""),
			"polygon": block.get("polygon", PackedVector2Array()),
			"holes": block.get("holes", []),
			"alley": bool(block.get("alley", false)),
		})

	var result := {
		"ok": boundary.size() >= 3,
		"version": RESULT_VERSION,
		"revision": int(snapshot.get("revision", 0)),
		"boundary": boundary,
		"edge_rows": edges,
		"entries": entries,
		"street_graph": graph,
		"blocks": block_rows,
		"lots": lots,
		"zones": zones,
		"paths": paths,
		"counts": counts,
		"issues": issues,
		"orphaned_overrides": _rows(graph.get("orphaned_overrides", [])),
		"reused_blocks": reused_blocks,
		"reused_block_stage": reused_block_stage,
		"_block_cache": block_cache,
		"_blocks_cache": {
			"hash": blocks_stage["hash"],
			"edges_hash": blocks_stage["edges_hash"],
			"blocks": blocks,
			"alley_edges": blocks_stage["alley_edges"],
			"zone_lots": zone_lots,
			"paths": zone_paths,
			"issues": blocks_stage["issues"],
			"boundary_issues": blocks_stage["boundary_issues"],
			# CP5.3: the street-graph reuse state lives in this private stage cache, for
			# two reasons - a result outside the cache bags IS the plan and must compare
			# byte-identical between a cold and a warm pass, and the pristine graph is
			# exactly what the next pass starts from.
			"graph_key": graph_key,
			"graph_base": graph_base,
		},
		"timings_usec": timings,
	}
	result["quote"] = QuoteEstimator.quote(result, snapshot)
	timings["quote"] = Time.get_ticks_usec() - mark
	timings["total"] = Time.get_ticks_usec() - started
	timings["evaluate"] = timings["total"]
	# CP5.3 instrumentation travels in the timing bag: it is a property of the path the
	# pass took, never of the plan, and `timings_usec` is the one bag every comparer
	# already ignores (`PlanGolden`, `test_cp22_preview`). `incremental_report()` is the
	# public reader.
	timings["tile_calls"] = tile_calls
	timings["reused_blocks"] = reused_blocks
	timings["block_count"] = blocks.size()
	timings["graph_reused"] = graph_reused
	timings["retiled_block_keys"] = retiled
	timings["dirty_block_keys"] = affected_blocks
	result["timings_usec"] = timings
	return result


## The CP5.3 counters for one result: how many blocks re-tiled, how many were reused,
## whether the street graph was reused, and which block keys were re-tiled / affected by a
## street gesture. Empty-safe, so a cached or cancelled result answers.
static func incremental_report(result: Dictionary) -> Dictionary:
	var timings: Dictionary = _dict(result.get("timings_usec", {}))
	return {
		"tile_calls": int(timings.get("tile_calls", 0)),
		"reused_blocks": int(timings.get("reused_blocks", int(result.get("reused_blocks", 0)))),
		"blocks": int(timings.get("block_count", 0)),
		"graph_reused": bool(timings.get("graph_reused", false)),
		"retiled_block_keys": timings.get("retiled_block_keys", []),
		"dirty_block_keys": timings.get("dirty_block_keys", []),
		"total_usec": int(timings.get("total", 0)),
		"stages_usec": timings,
	}


## The stored overrides plus the pending override record the session attaches as
## `preview_edit` (CP3.2). Built on a copy, so `evaluate()` never appends to the caller's
## array and a live preview stays ephemeral: nothing is persisted and no session history is
## recorded. A pending record that `PlanRecords` rejects is ignored rather than failing the
## whole preview. A pending section replacement (edges/entries/zones) is NOT an override:
## `pending_snapshot()` has already applied it to the scratch copy, so it is skipped here.
static func effective_overrides(snapshot: Dictionary) -> Array:
	var overrides: Array = _rows(snapshot.get("overrides", [])).duplicate()
	var pending: Variant = snapshot.get("preview_edit", {})
	if not (pending is Dictionary):
		return overrides
	var record: Dictionary = pending
	if record.is_empty() or not PlanRecords.validate(record).is_empty():
		return overrides
	if PENDING_STRUCTURE_KINDS.has(StringName(str(record.get("kind", &"")))):
		return overrides
	overrides.append(record.duplicate(true))
	return overrides


## The snapshot with the pending section replacement applied to a COPY (CP3.6).
## `set_edges` (with its optional `entries`), `set_entries`, `set_zone` and `remove_zone`
## replace plan sections, so appending them to the override list would be wrong; applying
## them here is what makes a boundary/entry/zone drag move the preview while the pointer
## moves. Returns the caller's snapshot untouched when there is nothing to do.
static func pending_snapshot(snapshot: Dictionary) -> Dictionary:
	var pending: Variant = snapshot.get("preview_edit", {})
	if not (pending is Dictionary):
		return snapshot
	var record: Dictionary = pending
	if record.is_empty() or not PlanRecords.validate(record).is_empty():
		return snapshot
	var kind := StringName(str(record.get("kind", &"")))
	if not PENDING_STRUCTURE_KINDS.has(kind):
		return snapshot
	var out := snapshot.duplicate(true)
	match kind:
		&"set_edges":
			out["edges"] = _rows(record.get("edges", [])).duplicate(true)
			if record.has("entries") or record.has(&"entries"):
				var rows: Variant = record["entries"] if record.has("entries") else record[&"entries"]
				out["entries"] = _rows(rows).duplicate(true)
		&"set_entries":
			out["entries"] = _rows(record.get("entries", [])).duplicate(true)
		&"set_zone":
			var key := StringName(str(record.get("key", &"")))
			var zones: Array = _rows(out.get("zones", [])).duplicate(true)
			var replaced := false
			for index in zones.size():
				var zone: Dictionary = zones[index]
				if StringName(str(zone.get("key", &""))) != key:
					continue
				zones[index] = _zone_with(zone, record)
				replaced = true
				break
			if not replaced:
				zones.append(_zone_with({}, record))
			out["zones"] = zones
		&"remove_zone":
			var gone := StringName(str(record.get("key", &"")))
			var kept: Array = []
			for row in _rows(out.get("zones", [])):
				if row is Dictionary and StringName(str((row as Dictionary).get("key", &""))) != gone:
					kept.append((row as Dictionary).duplicate(true))
			out["zones"] = kept
	# Only the section the record owns is replaced; everything else is the plan's.
	out.erase("preview_edit")
	return out


static func _zone_with(base: Dictionary, record: Dictionary) -> Dictionary:
	var zone: Dictionary = base.duplicate(true)
	zone["key"] = StringName(str(record.get("key", zone.get("key", &""))))
	zone["category"] = int(record.get("category", zone.get("category", 0)))
	if record.has("edges") or record.has(&"edges"):
		zone["edges"] = _rows(record.get("edges", zone.get("edges", []))).duplicate(true)
	if record.has("params") or record.has(&"params"):
		zone["params"] = _dict(record.get("params", {})).duplicate(true)
	elif not zone.has("params"):
		zone["params"] = {}
	return zone


## Parameters with the snapshot's profile table applied. `profile_half_widths` is derived
## from `profile_table` only when the plan itself did not supply it, so the generator and the
## quote agree on one set of widths on the main thread and on the worker.
static func worker_params(snapshot: Dictionary) -> Dictionary:
	var params := _dict(snapshot.get("params", {})).duplicate(true)
	if params.has("profile_half_widths"):
		return params
	var table := QuoteEstimator.profile_table(snapshot)
	var widths: Dictionary = {}
	for key in table.keys():
		var row := _dict(table[key])
		widths[StringName(str(key))] = float(row.get("half_width", 6.0))
	params["profile_half_widths"] = widths
	return params


## CP2.5's modules, or `null` when the files are not in this checkout. Public so a probe or
## the session can ask without running an evaluation.
static func zone_modules() -> Dictionary:
	if not _zone_scripts_loaded:
		_zone_scripts_loaded = true
		_zone_carver = _load_script(ZONE_CARVER_PATH)
		_zone_layouts = _load_script(ZONE_LAYOUTS_PATH)
	return {"carver": _zone_carver, "layouts": _zone_layouts}


# --- snapshot rows -------------------------------------------------------------------------

static func _resolve_entries(
	edges: Array, entry_rows: Array[Dictionary], boundary: PackedVector2Array
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var centroid := _centroid(boundary)
	for row in entry_rows:
		var mode_index := clampi(int(row.get("mode", 0)), 0, MODE_NAMES.size() - 1)
		var edge_index := int(row.get("edge_index", 0))
		var pos := ArcEdgeMath.param_to_point(edges, edge_index, float(row.get("t_along_edge", 0.5)))
		var inward := centroid - pos
		if inward.length_squared() < 0.01:
			inward = Vector2.ZERO
		out.append({
			"id": StringName(str(row.get("id", ""))),
			"mode": MODE_NAMES[mode_index],
			"pos": pos,
			"inward": inward.normalized(),
			"external_node_id": StringName(str(row.get("external_id", ""))),
			"linked": StringName(str(row.get("external_kind", &""))) != &"",
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["id"]) < String(b["id"])
	)
	return out


static func _resolve_zones(zone_rows: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in zone_rows:
		var edges := _rows(row.get("edges", []))
		var category := int(row.get("category", 0))
		var polygon := ArcEdgeMath.boundary_polygon(edges)
		if polygon.size() < 3:
			continue
		out.append({
			"key": StringName(str(row.get("key", ""))),
			"category": category,
			"category_name": CustomZonePlan.category_name(category).to_lower(),
			"zone": CustomZonePlan.zone_value(category),
			"polygon": polygon,
			"params": _dict(row.get("params", {})).duplicate(true),
			"edges": edges,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"])
	)
	return out


## Existing roads to adopt. The session may publish them directly as `existing`, or inside
## the main-thread `world` snapshot as `existing_roads` / `roads` / `road_edges`; the first
## non-empty list wins, so CP2.1 can choose either spelling without a contract change.
## `road_edges` is `WorldSnapshot`'s RoadService rows (`a`/`b` curb endpoints); they are
## converted to the `{segment_id, points, half_width, profile_id}` shape StreetSynth adopts.
static func _existing_rows(snapshot: Dictionary) -> Array:
	var rows := _rows(snapshot.get("existing", []))
	if rows.is_empty():
		var world := _dict(snapshot.get("world", {}))
		rows = _rows(world.get("existing_roads", []))
		if rows.is_empty():
			rows = _rows(world.get("roads", []))
		if rows.is_empty():
			rows = _road_edge_rows(_rows(world.get("road_edges", [])))
	var out: Array = []
	for row in rows:
		if row.is_empty():
			continue
		out.append(row)
	return out


## `WorldSnapshot.build()` publishes RoadService rows, whose `a`/`b` are the curb
## polyline's endpoints. A row that already carries `points` is used as-is; otherwise the
## chord between `a` and `b` is adopted (approximate by half a width, documented in the
## CP2.2 follow-up report).
static func _road_edge_rows(rows: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in rows:
		var segment_id := StringName(str(row.get("segment_id", row.get("id", &""))))
		if segment_id == &"":
			continue
		var points := _polyline(row.get("points", PackedVector2Array()))
		if points.size() < 2:
			var a: Variant = row.get("a", null)
			var b: Variant = row.get("b", null)
			if a is Vector2 and b is Vector2:
				points = PackedVector2Array([a as Vector2, b as Vector2])
		if points.size() < 2:
			continue
		out.append({
			"segment_id": segment_id,
			"points": points,
			"half_width": float(row.get("half_width", 6.0)),
			"profile_id": StringName(str(row.get("profile_id", &"street"))),
		})
	return out


## The block stage (extract, carve alleys, carve zones) is pure for a given boundary,
## street graph, zone set and the four params it reads. Reusing it makes a warm evaluation
## and a lot-only edit skip ~37 ms of extraction; the alley edges and zone lots/paths are
## cached with it so the reused result stays complete.
static func _build_blocks(
	boundary: PackedVector2Array,
	graph: Dictionary,
	graph_key: String,
	zones: Array[Dictionary],
	params: Dictionary,
	edges: Array,
	previous: Dictionary,
	overrides: Array[Dictionary] = []
) -> Dictionary:
	var key := _blocks_hash(boundary, graph_key, zones, params, overrides)
	var edges_key := str(hash(edges))
	var cached := _dict(previous.get("_blocks_cache", {}))
	if String(cached.get("hash", "")) == key and String(cached.get("edges_hash", "")) == edges_key:
		var cached_blocks := _rows(cached.get("blocks", []))
		if not cached_blocks.is_empty():
			var alley_edges := _rows(cached.get("alley_edges", []))
			for alley in alley_edges:
				_append_alley_edge(graph, alley)
			return {
				"blocks": cached_blocks,
				"alley_edges": alley_edges,
				"zone_lots": _rows(cached.get("zone_lots", [])),
				"paths": _rows(cached.get("paths", [])),
				"issues": _rows(cached.get("issues", [])),
				"boundary_issues": _rows(cached.get("boundary_issues", [])),
				"reused": true,
				"hash": key,
				"edges_hash": edges_key,
			}
	var stage_issues: Array[Dictionary] = []
	var boundary_issues: Array[Dictionary] = []
	for raw in ArcEdgeMath.validate_boundary(edges, {}):
		if raw is Dictionary:
			boundary_issues.append((raw as Dictionary).duplicate(true))
	var blocks := BlockExtractor.extract(boundary, graph, zones, params)
	blocks = BlockExtractor.open_to_streets(blocks, boundary, graph, zones, params)
	blocks = _carve_alleys(blocks, params, graph, stage_issues, overrides)
	var zone_stage := _carve_zones(blocks, zones, graph, stage_issues)
	var alley_edges: Array[Dictionary] = []
	for edge in _rows(graph.get("edges", [])):
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(edge)
	return {
		"blocks": _rows(zone_stage["blocks"]),
		"alley_edges": alley_edges,
		"zone_lots": _rows(zone_stage["lots"]),
		"paths": _rows(zone_stage["paths"]),
		"issues": stage_issues,
		"boundary_issues": boundary_issues,
		"reused": false,
		"hash": key,
		"edges_hash": edges_key,
	}


## The block's frontage tagging, as a cache-key component. Every lot carries the key of
## the block it belongs to, so the block key is in the hash too: two blocks with the same
## ring must never share a tiling whose rows name the other block.
##
## The loop is derived from the street graph, and the per-block cache is only consulted
## when `_blocks_hash()` (which keys on `graph_key`, the zones and the alley records) says
## the block stage is unchanged - so today this component cannot move on its own. It is in
## the key anyway: if a future generator ever retags a block's frontage without moving its
## polygon, the lots placed against the old tagging must not be reused.
static func _loop_signature(block: Dictionary) -> Array:
	var loop: Variant = block.get("loop", null)
	if not (loop is Dictionary):
		return []
	var out: Array = []
	for raw in ((loop as Dictionary).get("stretches", []) as Array):
		if not (raw is Dictionary):
			continue
		var stretch: Dictionary = raw
		out.append([
			StringName(str(stretch.get("edge_key", &""))),
			StringName(str(stretch.get("kind", &""))),
			roundf(float(stretch.get("s0", 0.0)) * 100.0),
			roundf(float(stretch.get("s1", 0.0)) * 100.0),
		])
	return out


static func _blocks_hash(
	boundary: PackedVector2Array,
	graph_key: String,
	zones: Array[Dictionary],
	params: Dictionary,
	overrides: Array[Dictionary] = []
) -> String:
	# `hash()` recurses through arrays/dictionaries and is stable for one run, which is all
	# an in-memory cache needs; `var_to_str` on the whole graph cost ~14 ms per evaluation.
	# The `set_block_alley` records are part of the key: they change which blocks are carved
	# even when the boundary, the graph and the params are untouched (CP3.4).
	#
	# CP5.3 keys the stage on `graph_key` (boundary + entries + params + street records +
	# existing) instead of the graph arrays, because the working graph carries derived
	# alley and walk-gap edges that the reused base graph does not. Two passes with the
	# same key generate the same street graph, so the stage result is the same.
	return str(hash([
		boundary,
		graph_key,
		zones,
		float(params.get("tag_tolerance_m", 1.5)),
		float(params.get("min_block_area_m2", 0.0)),
		bool(params.get("rear_alleys", false)),
		_alley_override_rows(overrides),
	]))


# --- incremental reuse and cooperative cancellation (CP5.3) ---------------------------------

## The identity of the street graph: the boundary, the resolved entries, the generation
## parameters and the street records. `hash()` recurses through arrays and dictionaries
## and is stable for one process, which is all an in-memory cache needs - exactly the
## trade-off `_blocks_hash()` already makes. A param change moves the key, so EVERYTHING
## regenerates; a lot or block record does not, so the graph is reused.
static func _graph_key(
	boundary: PackedVector2Array,
	entries: Array[Dictionary],
	params: Dictionary,
	overrides: Array[Dictionary],
	existing: Array
) -> String:
	var street_rows: Array[Dictionary] = []
	for row in overrides:
		if GRAPH_OVERRIDE_KINDS.has(StringName(str(row.get("kind", &"")))):
			street_rows.append(row)
	return str(hash([
		boundary, entries, params, street_rows, existing,
	]))


## The previous pass's graph when the key matches, otherwise empty. Deep-copied: the
## caller appends alley and walk-gap edges to the graph, so the previous result must not
## be mutated through a shared reference.
static func _reused_graph(previous: Dictionary, key: String) -> Dictionary:
	if previous.is_empty():
		return {}
	var cache: Dictionary = _dict(previous.get("_blocks_cache", {}))
	if String(cache.get("graph_key", "")) != key:
		return {}
	var cached: Variant = cache.get("graph_base", null)
	if not (cached is Dictionary):
		return {}
	var graph: Dictionary = cached
	if graph.is_empty():
		return {}
	return graph.duplicate(true)


## True when the pipeline has moved on. A worker that sees this returns early instead of
## finishing a plan whose revision nobody will accept.
static func _stale(job: RefCounted, revision: int) -> bool:
	if job == null:
		return false
	if not job.has_method("is_stale"):
		return false
	return bool(job.call("is_stale", revision))


## The shape a cancelled pass returns: the same keys a caller may read, no items. The
## preview pipeline discards it (it is never the accepted revision), and a test asserts a
## superseded job emits nothing.
static func _cancelled_result(revision: int, started_usec: int, mark_usec: int) -> Dictionary:
	var timings := {"total": Time.get_ticks_usec() - started_usec, "cancelled_at": Time.get_ticks_usec() - mark_usec}
	return {
		"ok": false,
		"cancelled": true,
		"version": RESULT_VERSION,
		"revision": revision,
		"boundary": PackedVector2Array(),
		"edge_rows": [],
		"entries": [],
		"street_graph": {"nodes": [], "edges": [], "issues": []},
		"blocks": [],
		"lots": [],
		"zones": [],
		"paths": [],
		"counts": {},
		"issues": [],
		"orphaned_overrides": [],
		"reused_blocks": 0,
		"reused_block_stage": false,
		"quote": {"items": [], "total_cents": 0, "revision": revision},
		"timings_usec": timings,
	}


## The blocks a street gesture can have changed: those whose frontage carries an edge the
## records moved, deleted, added or re-profiled. Diagnostic only - reuse is still decided
## by the per-block geometry hash, which is the conservative answer - but it is what lets
## the test state "a drag re-tiled only the blocks it touched" instead of "fewer blocks".
static func _affected_block_keys(
	blocks: Array[Dictionary], graph: Dictionary, overrides: Array[Dictionary]
) -> Array[StringName]:
	var dirty_edges: Dictionary = {}
	var dirty_nodes: Dictionary = {}
	for row in overrides:
		var kind := StringName(str(row.get("kind", &"")))
		if not GRAPH_OVERRIDE_KINDS.has(kind):
			continue
		var key := StringName(str(row.get("key", &"")))
		if key == &"":
			continue
		if kind == &"move_node":
			dirty_nodes[key] = true
		else:
			dirty_edges[key] = true
	var edges: Array[Dictionary] = _rows(graph.get("edges", []))
	for edge in edges:
		if dirty_nodes.has(StringName(str(edge.get("a", &"")))) \
				or dirty_nodes.has(StringName(str(edge.get("b", &"")))):
			dirty_edges[StringName(str(edge.get("key", &"")))] = true
	# One hop: a moved junction also moves the disc that BlockExtractor subtracts, so a
	# block on the NEXT street segment can change geometry without carrying the dragged
	# edge itself. Neighbouring edges are therefore touched too; anything further away is
	# not, which is the claim the test makes.
	var hop_nodes: Dictionary = {}
	for edge in edges:
		if not dirty_edges.has(StringName(str(edge.get("key", &"")))):
			continue
		hop_nodes[StringName(str(edge.get("a", &"")))] = true
		hop_nodes[StringName(str(edge.get("b", &"")))] = true
	for edge in edges:
		if hop_nodes.has(StringName(str(edge.get("a", &"")))) \
				or hop_nodes.has(StringName(str(edge.get("b", &"")))):
			dirty_edges[StringName(str(edge.get("key", &"")))] = true
	var out: Array[StringName] = []
	var parents: Dictionary = {}
	for block in blocks:
		var block_key := StringName(str(block.get("key", &"")))
		var loop: Variant = block.get("loop", null)
		if not (loop is Dictionary):
			continue
		for raw in ((loop as Dictionary).get("stretches", []) as Array):
			if not (raw is Dictionary):
				continue
			var edge_key := StringName(str((raw as Dictionary).get("edge_key", &"")))
			if dirty_edges.has(edge_key):
				out.append(block_key)
				# A carved alley half is its own block key; both halves of a changed block
				# are affected, so the parent key is remembered here.
				var source := StringName(str(block.get("source_block_key", &"")))
				parents[block_key] = true
				if source != &"":
					parents[source] = true
				break
	for block in blocks:
		var block_key := StringName(str(block.get("key", &"")))
		if parents.has(block_key):
			continue
		if parents.has(StringName(str(block.get("source_block_key", &"")))):
			out.append(block_key)
	return out


## Override kinds that change a block's lots. Street edits change the block polygon
## instead, so they must not invalidate every block's cached lots.
const LOT_OVERRIDE_KINDS: Array[StringName] = [
	&"pin_station", &"unpin_station", &"move_station", &"place_lot", &"freeform_lot",
	&"merge_lots", &"split_lot", &"add_gap", &"remove_gap", &"set_lot_garage",
]


static func _lot_overrides(overrides: Array[Dictionary], block_key: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in overrides:
		if not LOT_OVERRIDE_KINDS.has(StringName(str(row.get("kind", &"")))):
			continue
		var row_block := StringName(str(row.get("block_key", &"")))
		if row_block == &"":
			row_block = _block_of_lot_key(row.get("lot_key", &""))
		if row_block == &"":
			row_block = _block_of_lot_key(row.get("lot_a", &""))
		if row_block == &"":
			row_block = _block_of_lot_key(row.get("lot_b", &""))
		if row_block != &"" and row_block != block_key:
			continue
		out.append(row)
	return out


## The `set_block_alley` records only. They change which blocks are carved, so they go
## into the block-stage hash; they are not lot records, so `_lot_overrides()` skips them.
static func _alley_override_rows(overrides: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in overrides:
		if StringName(str(row.get("kind", &""))) == &"set_block_alley":
			out.append(row)
	return out


## The override list a block is tiled with: the plan's records plus, for a carved half,
## the garage pins re-keyed for it (see `_rekey_garage_records`). Returns the caller's
## array unchanged when there is nothing extra, so the common path allocates nothing.
static func _block_override_rows(
	overrides: Array[Dictionary], block: Dictionary
) -> Array[Dictionary]:
	var extra: Variant = block.get("garage_records", null)
	if not (extra is Array) or (extra as Array).is_empty():
		return overrides
	var out: Array[Dictionary] = overrides.duplicate()
	for row in extra as Array:
		if row is Dictionary:
			out.append(row as Dictionary)
	return out


## A garage pin is written against the lot the player clicked, which is a parent-block
## lot key. A carved half renumbers its lots, so the pin is carried over positionally:
## the old lot's centre says which half took it, and the half lot containing that centre
## receives the pin under its own key. Without this the alley flip silently drops every
## pinned front/side garage (`garage_pinned` never reaches `LotTiler._make_lot`).
## Returns `{half_key: Array[Dictionary]}`; empty when the plan has no garage pins.
static func _rekey_garage_records(
	parent: Dictionary,
	halves: Array,
	params: Dictionary,
	overrides: Array[Dictionary]
) -> Dictionary:
	var parent_key := StringName(str(parent.get("key", &"")))
	var rows: Array[Dictionary] = []
	for row in overrides:
		if StringName(str(row.get("kind", &""))) != &"set_lot_garage":
			continue
		var row_block := StringName(str(row.get("block_key", &"")))
		if row_block != &"" and row_block != parent_key:
			continue
		rows.append(row)
	if rows.is_empty():
		return {}
	# The player clicked a lot of the block as it was before the alley, so number it that way.
	var before := parent.duplicate()
	before["alley"] = false
	var base_lots := LotTiler.tile(before, params)
	var out := {}
	for raw in halves:
		if not (raw is Dictionary):
			continue
		var half: Dictionary = raw
		var half_key := StringName(str(half.get("key", &"")))
		var half_lots := LotTiler.tile(half, params)
		var mapped: Array[Dictionary] = []
		for row in rows:
			var base_lot := _lot_by_key(base_lots, StringName(str(row.get("lot_key", &""))))
			if base_lot.is_empty():
				continue
			var aim: Variant = _lot_aim(parent, params, base_lot)
			if aim == null:
				continue
			var lot_key := _lot_key_at(half_lots, aim)
			if lot_key == &"":
				continue
			mapped.append({
				"kind": &"set_lot_garage",
				"block_key": half_key,
				"lot_key": lot_key,
				"garage": StringName(str(row.get("garage", &"front"))),
			})
		if not mapped.is_empty():
			out[half_key] = mapped
	return out


static func _lot_by_key(lots: Array, lot_key: StringName) -> Dictionary:
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(str(lot.get("key", &""))) == lot_key:
			return lot
	return {}


## A point just inside a lot from the middle of its frontage. A whole-polygon centroid
## is the wrong probe for a re-key: a corner lot's centre can fall in the alley band or
## in the other half, while a frontage point is always in the half that took the lot.
static func _lot_aim(parent: Dictionary, params: Dictionary, lot: Dictionary) -> Variant:
	var s0 := float(lot.get("s0", -1.0))
	var s1 := float(lot.get("s1", -1.0))
	var loop := LotTiler.loop_for(parent, params)
	if s1 > s0 and float(loop.get("length", 0.0)) > 0.0:
		var ray := FrontageLoop.inward_ray(loop, float(lot.get("front_s", (s0 + s1) * 0.5)))
		var origin: Vector2 = ray.get("origin", Vector2.ZERO)
		var direction: Vector2 = ray.get("direction", Vector2.ZERO)
		if direction.length_squared() > 0.0001:
			return origin + direction.normalized() * 1.5
	var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
	if polygon.size() < 3:
		return null
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


static func _lot_key_at(lots: Array, point: Vector2) -> StringName:
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3 and Geom2D.point_in_polygon(point, polygon):
			return StringName(str(lot.get("key", &"")))
	return &""


## Lot keys are `"<block_key>/lot_<n>"` (LotTiler), so a lot-keyed record can be scoped
## to its block instead of invalidating every block's cached lots. An unrecognised key
## returns empty, which keeps the record global (the conservative choice).
static func _block_of_lot_key(value: Variant) -> StringName:
	var text := str(value)
	var slash := text.rfind("/lot_")
	if slash <= 0:
		return &""
	return StringName(text.substr(0, slash))


# --- generation stages ---------------------------------------------------------------------

## Per-block rear alley. `params.rear_alleys` is the default; a `set_block_alley` record
## overrides it for its block and never the other way round, so the "All blocks" toggle
## (`set_param rear_alleys`) leaves a block's own off/on override intact. Each half also
## carries the garage pins written against the parent key, re-keyed to its own lots.
static func _carve_alleys(
	blocks: Array[Dictionary],
	params: Dictionary,
	graph: Dictionary,
	issues: Array[Dictionary],
	overrides: Array[Dictionary] = []
) -> Array[Dictionary]:
	if blocks.is_empty():
		return blocks
	var out: Array[Dictionary] = []
	for block in blocks:
		var block_key := StringName(str(block.get("key", &"")))
		var wanted := AlleyCarver.alley_enabled(block_key, params, overrides)
		if wanted != bool(block.get("alley", false)):
			block["alley"] = wanted
		if not wanted:
			out.append(block)
			continue
		var carve := AlleyCarver.carve(block, params)
		if bool(carve.get("ok", false)):
			var halves: Array = carve.get("halves", []) as Array
			var pins := _rekey_garage_records(block, halves, params, overrides)
			for raw in halves:
				if not (raw is Dictionary):
					continue
				var half: Dictionary = raw
				var half_key := StringName(str(half.get("key", &"")))
				if pins.has(half_key):
					half["garage_records"] = pins[half_key]
				out.append(half)
			var alley: Variant = carve.get("alley", null)
			if alley is Dictionary:
				_append_alley_edge(graph, alley as Dictionary)
		else:
			# The carve refused, so there is no alley edge and the block must not claim one.
			# `LotTiler` reads `alley` for `full_depth` (a stale `true` tiles wedges to the far
			# frontage instead of the half-depth spine) and the HUD rear-line guide reads it
			# for the far edge. The refusal stays visible as the advisory below.
			block["alley"] = false
			out.append(block)
			issues.append(_issue(
				&"alley_refused", &"advisory",
				str(carve.get("reason", "The alley does not fit this block.")),
				StringName(str(block.get("key", &"")))
			))
	return out


## Returns `{blocks, lots, paths, issues}`. Without CP2.5 the blocks pass through unchanged
## (BlockExtractor already subtracted the zone polygons) and the extra arrays are empty.
static func _carve_zones(
	blocks: Array[Dictionary],
	zones: Array[Dictionary],
	graph: Dictionary,
	issues: Array[Dictionary]
) -> Dictionary:
	var out := {
		"blocks": blocks,
		"lots": [] as Array[Dictionary],
		"paths": [] as Array[Dictionary],
	}
	if blocks.is_empty() or zones.is_empty():
		return out
	var modules := zone_modules()
	var carver: GDScript = modules.get("carver", null)
	var layouts: GDScript = modules.get("layouts", null)
	var working := blocks
	if carver != null and carver.has_method("carve"):
		var carved: Variant = carver.call("carve", working, zones)
		if carved is Array:
			var rows: Array = carved
			var typed: Array[Dictionary] = []
			for raw in rows:
				if raw is Dictionary:
					typed.append(raw as Dictionary)
			if not typed.is_empty():
				working = typed
				out["blocks"] = working
	if layouts == null or not layouts.has_method("layout"):
		return out
	var extra_lots: Array[Dictionary] = out["lots"]
	var extra_paths: Array[Dictionary] = out["paths"]
	for zone in zones:
		var layout: Variant = layouts.call("layout", zone, graph)
		if not (layout is Dictionary):
			continue
		var row: Dictionary = layout
		for extra in _rows(row.get("lots", [])):
			if extra.is_empty():
				continue
			extra_lots.append(extra)
		for extra in _rows(row.get("paths", [])):
			# CP2.5 layouts emit `polyline` (a closed loop is not repeated); the shipped
			# walk/greenway rows use `points`. Accept both, and close a closed ring so the
			# quoted length includes the last segment.
			var source: Variant = extra.get("polyline", null)
			if source == null:
				source = extra.get("points", extra.get("polygon", PackedVector2Array()))
			var points := _polyline(source)
			if points.size() < 2:
				continue
			if bool(extra.get("closed", false)) and points[0].distance_to(points[points.size() - 1]) > 0.01:
				points.append(points[0])
			var half_width := float(extra.get("half_width", -1.0))
			if half_width < 0.0:
				half_width = maxf(float(extra.get("width_m", 3.0)), 0.0) * 0.5
			extra_paths.append({
				"key": StringName(str(extra.get("key", &""))),
				"class": StringName(str(extra.get("class", &"walk"))),
				"kind": StringName(str(extra.get("kind", &""))),
				"points": points,
				"length_m": RoadDraftMath.polyline_length(points),
				"half_width": half_width,
			})
		for extra in _rows(row.get("issues", [])):
			issues.append(extra.duplicate(true))
	return out


static func _append_alley_edge(graph: Dictionary, alley: Dictionary) -> void:
	var edges: Array = graph.get("edges", []) as Array
	var key := StringName(str(alley.get("key", &"")))
	for raw in edges:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("key", &""))) == key:
			return
	edges.append(alley.duplicate(true))
	graph["edges"] = edges


## The short streets outside the boundary that join each entrance to the road it faces
## (`site.links`, resolved by `ExternalLinker`). They are ordinary new streets from here on:
## drawn, priced, built, undone and revised with the rest of the plan.
static func _append_entry_links(graph: Dictionary, snapshot: Dictionary, params: Dictionary) -> void:
	var rows := _rows(_dict(_dict(snapshot.get("site", {})).get("links", {})).get("edges", []))
	if rows.is_empty():
		return
	var edges: Array = graph.get("edges", []) as Array
	var nodes: Array = graph.get("nodes", []) as Array
	var world_nodes := {}
	for node in _rows(_dict(snapshot.get("world", {})).get("road_nodes", [])):
		world_nodes[StringName(str(node.get("node_id", &"")))] = true
	var entrances := {}
	for raw in nodes:
		entrances[StringName(str((raw as Dictionary).get("key", &"")))] = raw
	var widths := _dict(StreetSynth.resolve_params(params)["profile_half_widths"])
	for link in rows:
		var entry_key := StringName(str(link.get("a", &"")))
		if not entrances.has(entry_key):
			continue
		# An entrance already welded to a road junction needs no street of its own.
		if world_nodes.has(StringName(str((entrances[entry_key] as Dictionary).get("external_node_id", &"")))):
			continue
		var street: Dictionary = {}
		for raw in edges:
			var edge: Dictionary = raw
			if StringName(str(edge.get("a", &""))) == entry_key or StringName(str(edge.get("b", &""))) == entry_key:
				street = edge
				break
		var profile := StringName(str(street.get("profile_id", link.get("profile_id", &"street"))))
		var end_key := StringName(String(link["key"]).replace("g:link:", "n:link:"))
		nodes.append({
			"key": end_key, "pos": link["b_pos"], "kind": &"junction",
			"external_node_id": &"", "entry_id": &"",
		})
		edges.append({
			"key": link["key"], "a": entry_key, "b": end_key,
			"class": link.get("class", &"local"), "profile_id": profile,
			"half_width": float(widths.get(profile, 6.0)), "is_curve": false, "bulge": 0.0,
			"source": &"link", "existing_segment_id": &"", "points": link["points"],
		})
	graph["nodes"] = nodes
	graph["edges"] = edges


## Walkway profile the walk gaps are priced at (`QuoteEstimator.PROFILE_TABLE`).
const WALK_GAP_PROFILE := &"walkway"
const WALK_GAP_HALF_WIDTH_M := 1.5


## Append one `walk` edge (plus its two end nodes) per valid ground-to-ground walk gap.
## A gap is ground-to-ground when both ends land on a street or an alley: a walk that stops
## at a block in its interior stays a drawing guide and is not built or charged. A record
## whose block is gone (street moved, lots merged away) is skipped, so removing the gap or
## invalidating it removes the path with no extra bookkeeping - the path list is derived
## from the records on every pass.
static func _append_walk_gaps(
	graph: Dictionary,
	blocks: Array[Dictionary],
	params: Dictionary,
	overrides: Array[Dictionary]
) -> void:
	var rows := _walk_gap_rows(blocks, params, overrides)
	if rows.is_empty():
		return
	var edges: Array = graph.get("edges", []) as Array
	var nodes: Array = graph.get("nodes", []) as Array
	var known := {}
	for raw in edges:
		if raw is Dictionary:
			known[StringName(str((raw as Dictionary).get("key", &"")))] = true
	for row in rows:
		var key := StringName(str(row.get("key", &"")))
		if key == &"" or known.has(key):
			continue
		known[key] = true
		edges.append(row["edge"])
		nodes.append_array(row["nodes"] as Array)
	graph["edges"] = edges
	graph["nodes"] = nodes


static func _walk_gap_rows(
	blocks: Array[Dictionary], params: Dictionary, overrides: Array[Dictionary]
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if overrides.is_empty() or blocks.is_empty():
		return out
	var by_key := {}
	var by_source := {}
	for block in blocks:
		by_key[StringName(str(block.get("key", &"")))] = block
		var source := StringName(str(block.get("source_block_key", &"")))
		if source != &"" and not by_source.has(source):
			by_source[source] = block
	for record in overrides:
		if StringName(str(record.get("kind", &""))) != &"add_gap":
			continue
		if StringName(str(record.get("gap_kind", &""))) != &"walk":
			continue
		var record_block := StringName(str(record.get("block_key", &"")))
		var block: Dictionary = {}
		if by_key.has(record_block):
			block = by_key[record_block]
		elif by_source.has(record_block):
			block = by_source[record_block]
		if block.is_empty():
			continue
		var block_key := StringName(str(block.get("key", &"")))
		var block_params := _block_params(params, block_key, overrides)
		var loop := LotTiler.loop_for(block, block_params)
		var s_center := _gap_center(loop, record)
		if s_center < 0.0:
			continue
		# `walk_span()` is the built line: frontage to frontage across the block, only when
		# both ends are on ground. A walk that would stop at the block's spine is refused
		# there (it stays a hover guide), so nothing half-built reaches the paths or the quote.
		var walk := GapAlleyModule.walk_span(block, block_params, s_center)
		if not bool(walk.get("ok", false)):
			continue
		var points: PackedVector2Array = walk.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var far_kind := StringName(str(walk.get("far_kind", &"")))
		var key := StringName("w:%s:%s" % [
			block_key, BlockExtractor.stable_hash("walk:%.3f" % s_center),
		])
		var node_a := StringName("%s:a" % String(key))
		var node_b := StringName("%s:b" % String(key))
		out.append({
			"key": key,
			"edge": {
				"key": key,
				"a": node_a,
				"b": node_b,
				"class": &"walk",
				"profile_id": WALK_GAP_PROFILE,
				"is_curve": false,
				"bulge": 0.0,
				"points": points,
				"half_width": WALK_GAP_HALF_WIDTH_M,
				"source": &"walk_gap",
				"existing_segment_id": &"",
				"gap_block_key": block_key,
				"gap_far_kind": far_kind,
			},
			"nodes": [
				{
					"key": node_a, "pos": points[0], "kind": &"end",
					"entry_id": &"", "external_node_id": &"", "pinned": false,
				},
				{
					"key": node_b, "pos": points[1], "kind": &"end",
					"entry_id": &"", "external_node_id": &"", "pinned": false,
				},
			],
		})
	return out


## The gap's centre in loop space, from the record's `s0`/`s1` span or its anchored `t0`/`t1`.
static func _gap_center(loop: Dictionary, record: Dictionary) -> float:
	var length := float(loop.get("length", 0.0))
	if length <= 0.0:
		return -1.0
	if record.has("s0") and record.has("s1"):
		var s0 := float(record["s0"])
		var span := float(record["s1"]) - s0
		if span < 0.0:
			span += length
		return FrontageLoop.wrap_s(loop, s0 + span * 0.5)
	var edge_key := StringName(str(record.get("edge_key", &"")))
	var t0 := float(record.get("t0", -1.0))
	var t1 := float(record.get("t1", -1.0))
	if edge_key != &"" and t1 > t0:
		var centred := FrontageLoop.s_for(loop, edge_key, (t0 + t1) * 0.5)
		if centred >= 0.0:
			return centred
	return -1.0


static func _collect_paths(graph: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for edge in _rows(graph.get("edges", [])):
		var edge_class := StringName(str(edge.get("class", &"")))
		if edge_class != &"bike" and edge_class != &"walk":
			continue
		var points := _polyline(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			continue
		out.append({
			"key": StringName(str(edge.get("key", &""))),
			"class": edge_class,
			"points": points,
			"length_m": RoadDraftMath.polyline_length(points),
			"half_width": float(edge.get("half_width", 1.5)),
		})
	return out


static func _counts(
	boundary: PackedVector2Array,
	graph: Dictionary,
	blocks: Array[Dictionary],
	lots: Array[Dictionary],
	paths: Array[Dictionary]
) -> Dictionary:
	var counts := {
		"lots": 0,
		"homes": 0,
		"gaps": 0,
		"commons": 0,
		"blocks": blocks.size(),
		"alley_m": 0.0,
		"street_m": 0.0,
		"path_m": 0.0,
		"area_m2": absf(Geom2D.signed_area(boundary)),
		"junctions": 0,
	}
	for lot in lots:
		match StringName(str(lot.get("kind", &""))):
			&"lot":
				counts["lots"] = int(counts["lots"]) + 1
				counts["homes"] = int(counts["homes"]) + 1
			&"gap":
				counts["gaps"] = int(counts["gaps"]) + 1
			&"commons":
				counts["commons"] = int(counts["commons"]) + 1
	var degree: Dictionary = {}
	var existing_only: Dictionary = {}
	for edge in _rows(graph.get("edges", [])):
		var edge_class := StringName(str(edge.get("class", &"")))
		var source := StringName(str(edge.get("source", &"")))
		var is_existing := source == &"existing" or edge_class == &"existing"
		var length := RoadDraftMath.polyline_length(_polyline(edge.get("points", PackedVector2Array())))
		if not is_existing:
			if edge_class == &"alley":
				counts["alley_m"] = float(counts["alley_m"]) + length
			elif edge_class != &"bike" and edge_class != &"walk":
				counts["street_m"] = float(counts["street_m"]) + length
		for endpoint in [edge.get("a", &""), edge.get("b", &"")]:
			var key := StringName(str(endpoint))
			if key == &"":
				continue
			degree[key] = int(degree.get(key, 0)) + 1
			existing_only[key] = bool(existing_only.get(key, true)) and is_existing
	for path in paths:
		counts["path_m"] = float(counts["path_m"]) + float(path["length_m"])
	for key in degree.keys():
		if int(degree[key]) >= 3 and not bool(existing_only.get(key, false)):
			counts["junctions"] = int(counts["junctions"]) + 1
	return counts


# --- helpers -------------------------------------------------------------------------------

static func _block_params(params: Dictionary, block_key: StringName, overrides: Array[Dictionary]) -> Dictionary:
	var out := params
	for record in overrides:
		if StringName(str(record.get("kind", &""))) != &"set_block_depth":
			continue
		var record_key := StringName(str(record.get("block_key", &"")))
		if record_key != &"" and record_key != block_key:
			continue
		if out == params:
			out = params.duplicate(true)
		out["lot_depth_m"] = float(record.get("depth_m", params.get("lot_depth_m", 33.5)))
	return out


static func _append_issues(target: Array[Dictionary], source: Variant) -> void:
	for raw in _rows(source):
		target.append(raw.duplicate(true))


static func _issue(code: StringName, severity: StringName, reason: String, target_key: StringName) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": target_key,
	}


static func _load_script(path: String) -> GDScript:
	if not ResourceLoader.exists(path):
		return null
	var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
	if resource is GDScript:
		return resource as GDScript
	return null


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in (value as Array):
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _polyline(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in (value as Array):
			if raw is Vector2:
				out.append(raw as Vector2)
	return out


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())
