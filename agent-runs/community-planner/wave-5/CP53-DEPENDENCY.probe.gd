extends SceneTree
## CP5.3 (`test_cp53_perf.gd`) dependency diagnosis, read-only.
##
## The red assertion is
##   `grid_150: every re-tiled block touches a moved edge: got 1, want 0`
## i.e. `retiled_block_keys` contains one key that `dirty_block_keys` does not. This probe
## answers, from data only, and in this order:
##
##   1. the exact block key, and whether it exists before / after the drag;
##   2. its ring: same bytes, rotation/winding only, or a real polygon change (holes too);
##   3. the remnant fingerprint (`remnant_<fnv>` of centroid + area), or the frontage
##      edge-set key, recomputed from the block's own loop;
##   4. geometry dependency: the moved junction, its incident edges, the offender's
##      frontage edges and distance to the moved node;
##   5. cold/warm proof: the warm pass, a second warm drag, and a FRESH cold evaluation of
##      the same drag snapshot, plus the offender's item set before/after.
##
## Run:
##   "$(bash scripts/godot.sh)" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/CP53-DEPENDENCY.probe.gd
##
## It loads the perf test's own fixture and drag override, so this probe cannot drift from
## what the failing test actually does.

const EPS := 0.000001


## Loaded by path, not referenced as `class_name`: with `-s` the engine compiles the main
## script before the autoloads exist, and `PlanEvaluator` -> `GapAlleyModule` -> `EventBus`
## fails at that first compile. Loading after the first frame keeps the log clean.
var _evaluator: Script
var _golden: Script
var _extractor: Script


func _initialize() -> void:
	# Autoload identifiers resolve only after the first frame (same reason `run_tests.gd`
	# awaits before loading a test file).
	await process_frame
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd")
	_golden = load("res://systems/community/pipeline/PlanGolden.gd")
	_extractor = load("res://systems/community/generation/BlockExtractor.gd")
	_run()
	quit(0)


func _run() -> void:
	var test: Object = (load("res://tests/test_cp53_perf.gd") as GDScript).new()
	var cold: Dictionary = test.call("_cold_result", "grid_150")
	var drag: Dictionary = test.call("_street_drag", "grid_150")
	var override: Dictionary = (drag["overrides"] as Array)[0]
	var moved_key := StringName(str(override.get("key", &"")))
	var moved_to: Vector2 = override.get("pos", Vector2.ZERO)
	var base_graph: Dictionary = cold.get("street_graph", {})
	var moved_from := Vector2.ZERO
	for raw in (base_graph.get("nodes", []) as Array):
		var node: Dictionary = raw
		if StringName(str(node.get("key", &""))) == moved_key:
			moved_from = node.get("pos", Vector2.ZERO)

	print("PROBE fixture=grid_150 moved_node=%s from=%s to=%s delta=%s" % [
		moved_key, moved_from, moved_to, moved_to - moved_from,
	])
	_block_table("before", cold)

	# --- 5a. warm control: nothing changed ------------------------------------------------
	var warm: Dictionary = _evaluator.call("evaluate", test.call("_snapshot", "grid_150"), cold)
	var warm_report: Dictionary = _evaluator.call("incremental_report", warm)
	print("PROBE warm_no_edit tile_calls=%d reused=%d sig_eq=%s" % [
		int(warm_report["tile_calls"]), int(warm_report["reused_blocks"]),
		str(_golden.call("signature", warm) == _golden.call("signature", cold)),
	])

	# --- the drag under test ---------------------------------------------------------------
	var result: Dictionary = _evaluator.call("evaluate", drag, cold)
	var report: Dictionary = _evaluator.call("incremental_report", result)
	var retiled: Array = report["retiled_block_keys"]
	var dirty: Array = report["dirty_block_keys"]
	var dirty_set := _as_set(dirty)
	print("PROBE drag tile_calls=%d reused=%d graph_reused=%s blocks=%d" % [
		int(report["tile_calls"]), int(report["reused_blocks"]), str(report["graph_reused"]),
		int(report["blocks"]),
	])
	print("PROBE retiled=%s" % str(_names(retiled)))
	print("PROBE dirty=%s" % str(_names(dirty)))
	var outsiders: Array[String] = []
	for raw in retiled:
		if not dirty_set.has(String(raw)):
			outsiders.append(String(raw))
	print("PROBE outsiders=%d %s" % [outsiders.size(), str(outsiders)])
	print("PROBE dirty_but_not_retiled=%s" % str(_names(_not_in(dirty, _as_set(retiled)))))
	_block_table("after", result)

	var before_all: Array = (cold.get("_blocks_cache", {}) as Dictionary).get("blocks", [])
	var after_all: Array = (result.get("_blocks_cache", {}) as Dictionary).get("blocks", [])
	var before_keys := _key_list(before_all)
	var after_keys := _key_list(after_all)
	print("PROBE appeared=%s dropped=%s" % [str(_not_in(after_keys, _as_set(before_keys))),
		str(_not_in(before_keys, _as_set(after_keys)))])
	for key in outsiders:
		_audit(key, _find_block(before_all, key), _find_block(after_all, key), result, cold,
			moved_key, moved_to)

	# --- 5b. second warm drag: the after-state is itself a stable base ---------------------
	var again: Dictionary = _evaluator.call("evaluate", drag, result)
	var again_report: Dictionary = _evaluator.call("incremental_report", again)
	print("PROBE warm_drag_again tile_calls=%d reused=%d sig_eq_prev=%s sig_eq_fresh=%s" % [
		int(again_report["tile_calls"]), int(again_report["reused_blocks"]),
		str(_golden.call("signature", again) == _golden.call("signature", result)),
		str(_golden.call("signature", again) == _golden.call("signature", _evaluator.call("evaluate", drag))),
	])

	# --- 5c. fresh cold evaluation of the same drag snapshot -------------------------------
	var fresh: Dictionary = _evaluator.call("evaluate", drag)
	print("PROBE fresh_cold sig_eq_incremental=%s first_diff=%s" % [
		str(_golden.call("signature", fresh) == _golden.call("signature", result)),
		_golden.call("first_difference", fresh, result),
	])
	var fresh_all: Array = (fresh.get("_blocks_cache", {}) as Dictionary).get("blocks", [])
	for key in outsiders:
		var incremental_block := _find_block(after_all, key)
		var cold_block := _find_block(fresh_all, key)
		print("PROBE fresh_vs_incremental key=%s present_both=%s ring_bytes_equal=%s holes_bytes_equal=%s" % [
			key, str(not cold_block.is_empty() and not incremental_block.is_empty()),
			str(_ring_bytes(incremental_block) == _ring_bytes(cold_block)),
			str(_holes_bytes(incremental_block) == _holes_bytes(cold_block)),
		])

	# --- exhaustive ring classification for every block of the fixture ---------------------
	var all_keys: Array[String] = []
	for raw_key in before_keys:
		if not all_keys.has(raw_key):
			all_keys.append(raw_key)
	for raw_key in after_keys:
		if not all_keys.has(raw_key):
			all_keys.append(raw_key)
	all_keys.sort()
	var retiled_set := _as_set(retiled)
	var incident: Array[String] = []
	for raw in (result.get("street_graph", {}) as Dictionary).get("edges", []):
		var edge: Dictionary = raw
		if StringName(str(edge.get("a", &""))) == moved_key \
				or StringName(str(edge.get("b", &""))) == moved_key:
			incident.append(String(edge.get("key", &"")))
	incident.sort()
	for key in all_keys:
		var before_block := _find_block(before_all, key)
		var after_block := _find_block(after_all, key)
		var cmp := _compare_rings(_ring(before_block), _ring(after_block))
		var fact := "changed"
		if before_block.is_empty():
			fact = "new"
		elif after_block.is_empty():
			fact = "dropped"
		elif bool(cmp["bytes"]):
			fact = "identical"
		elif bool(cmp["rotation"]):
			fact = "rotation_only"
		elif bool(cmp["reversal"]):
			fact = "winding_only"
		elif bool(cmp["set"]):
			fact = "reordered"
		print("PROBE ring key=%s fact=%s points=%d->%d area=%.4f->%.4f holes=%d->%d dirty=%s retiled=%s" % [
			key, fact, _ring(before_block).size(), _ring(after_block).size(),
			absf(Geom2D.signed_area(_ring(before_block))),
			absf(Geom2D.signed_area(_ring(after_block))),
			_holes(before_block).size(), _holes(after_block).size(),
			str(dirty_set.has(key)), str(retiled_set.has(key)),
		])
		var frontage := _frontage(after_block)
		var shared: Array[String] = []
		for edge_key in frontage:
			if incident.has(edge_key):
				shared.append(edge_key)
		print("PROBE frontage key=%s edges=%s on_moved_junction=%s centre=%s fingerprint=%s" % [
			key, str(frontage), str(shared),
			_centroid(_ring(after_block)), _fingerprint(after_block),
		])

	# --- the new remnant's land: where did the old one go? --------------------------------
	for key in outsiders:
		var after_block := _find_block(after_all, key)
		if after_block.is_empty() or not bool(after_block.get("remnant", false)):
			continue
		_fracture(key, after_all, before_all, result, cold, moved_key)

	# --- structural: can a remnant ever be in `dirty_block_keys`? -------------------------
	var remnants := 0
	var remnant_in_dirty := 0
	for raw in after_all:
		var block: Dictionary = raw
		if not bool(block.get("remnant", false)):
			continue
		remnants += 1
		if dirty_set.has(String(block.get("key", &""))):
			remnant_in_dirty += 1
	print("PROBE remnant_blocks_after=%d of %d, in_dirty=%d" % [
		remnants, after_all.size(), remnant_in_dirty,
	])

## Every fact about one offender: identity, ring, key derivation, junction dependency, items.
func _audit(
	key: String,
	before_block: Dictionary,
	after_block: Dictionary,
	result: Dictionary,
	cold: Dictionary,
	moved_key: StringName,
	moved_to: Vector2
) -> void:
	print("---- AUDIT %s ----" % key)
	print("AUDIT present_before=%s present_after=%s" % [
		str(not before_block.is_empty()), str(not after_block.is_empty()),
	])
	var ring_before := _ring(before_block)
	var ring_after := _ring(after_block)
	var comparison := _compare_rings(ring_before, ring_after)
	print("AUDIT ring before_points=%d after_points=%d bytes_equal=%s set_equal=%s rotation_only=%s reversal_only=%s area_before=%.6f area_after=%.6f" % [
		ring_before.size(), ring_after.size(),
		str(bool(comparison["bytes"])), str(bool(comparison["set"])),
		str(bool(comparison["rotation"])), str(bool(comparison["reversal"])),
		float(comparison["area_a"]), float(comparison["area_b"]),
	])
	print("AUDIT first_point before=%s after=%s winding before=%.1f after=%.1f" % [
		ring_before[0] if ring_before.size() > 0 else Vector2.ZERO,
		ring_after[0] if ring_after.size() > 0 else Vector2.ZERO,
		Geom2D.signed_area(ring_before), Geom2D.signed_area(ring_after),
	])
	var holes_before := _holes(before_block)
	var holes_after := _holes(after_block)
	print("AUDIT holes before=%d after=%d bytes_equal=%s set_equal=%s" % [
		holes_before.size(), holes_after.size(),
		str(_holes_bytes(before_block) == _holes_bytes(after_block)),
		str(_holes_set(before_block) == _holes_set(after_block)),
	])
	for index in maxi(holes_before.size(), holes_after.size()):
		var a: PackedVector2Array = holes_before[index] if index < holes_before.size() else PackedVector2Array()
		var b: PackedVector2Array = holes_after[index] if index < holes_after.size() else PackedVector2Array()
		var hole_cmp := _compare_rings(a, b)
		print("AUDIT hole[%d] points %d->%d bytes_equal=%s set_equal=%s rotation_only=%s reversal_only=%s area %.6f->%.6f" % [
			index, a.size(), b.size(), str(bool(hole_cmp["bytes"])), str(bool(hole_cmp["set"])),
			str(bool(hole_cmp["rotation"])), str(bool(hole_cmp["reversal"])),
			float(hole_cmp["area_a"]), float(hole_cmp["area_b"]),
		])

	# --- 3. key assignment ----------------------------------------------------------------
	var key_name := StringName(key)
	var remnant_before := bool(before_block.get("remnant", false))
	var remnant_after := bool(after_block.get("remnant", false))
	print("AUDIT class remnant_before=%s remnant_after=%s key_prefix=%s source_block_key=%s" % [
		str(remnant_before), str(remnant_after), key.split("_")[0],
		str(after_block.get("source_block_key", &"")),
	])
	if remnant_after:
		var centre := _centroid(ring_after)
		var signature := "%.1f,%.1f,%.1f" % [centre.x, centre.y, absf(Geom2D.signed_area(ring_after))]
		var expected := "remnant_%s" % _extractor.call("stable_hash", signature)
		print("AUDIT remnant_fingerprint centre=%s area=%.2f signature=%s recomputed=%s matches=%s" % [
			centre, absf(Geom2D.signed_area(ring_after)), signature, expected,
			str(expected == key),
		])
		if not before_block.is_empty():
			var centre_b := _centroid(ring_before)
			print("AUDIT remnant_fingerprint_before centre=%s area=%.2f signature=%s" % [
				centre_b, absf(Geom2D.signed_area(ring_before)),
				"%.1f,%.1f,%.1f" % [centre_b.x, centre_b.y, absf(Geom2D.signed_area(ring_before))],
			])
	if not after_block.is_empty() and not remnant_after:
		var loop: Variant = after_block.get("loop", {})
		var recomputed := _key_from_loop(loop if loop is Dictionary else {})
		var stretches: Array[String] = []
		for raw in ((loop as Dictionary).get("stretches", []) if loop is Dictionary else []):
			if raw is Dictionary:
				stretches.append(String((raw as Dictionary).get("edge_key", &"")))
		print("AUDIT loop edge_stretches=%s recomputed_key=%s matches=%s" % [
			str(stretches), recomputed, str(recomputed == key),
		])
		print("AUDIT loop_signature_before=%s after=%s" % [
			str(_loop_sig(before_block)), str(_loop_sig(after_block)),
		])

	# --- 4. geometry dependency -----------------------------------------------------------
	var graph_after: Dictionary = result.get("street_graph", {})
	var incident: Array[String] = []
	for raw in (graph_after.get("edges", []) as Array):
		var edge: Dictionary = raw
		if StringName(str(edge.get("a", &""))) == moved_key or StringName(str(edge.get("b", &""))) == moved_key:
			incident.append(String(edge.get("key", &"")))
	incident.sort()
	print("AUDIT moved_node_incident_edges=%s" % str(incident))
	var bounds_after := _bounds(ring_after)
	print("AUDIT bounds=%s distance_to_moved_node=%.3f" % [
		bounds_after, _rect_distance(bounds_after, moved_to),
	])
	if not before_block.is_empty():
		print("AUDIT bounds_before=%s distance_to_moved_node=%.3f" % [
			_bounds(ring_before), _rect_distance(_bounds(ring_before), moved_to),
		])
	var frontage: Array[String] = []
	if after_block.get("loop", {}) is Dictionary:
		for raw in ((after_block.get("loop", {}) as Dictionary).get("stretches", []) as Array):
			if raw is Dictionary:
				frontage.append(String((raw as Dictionary).get("edge_key", &"")))
	var shared: Array[String] = []
	for edge_key in frontage:
		if incident.has(edge_key):
			shared.append(edge_key)
	print("AUDIT frontage_on_moved_junction=%s block_frontage=%s" % [str(shared), str(frontage)])

	# --- component hashes: which part of the per-block cache key moved --------------------
	if not before_block.is_empty() and not after_block.is_empty():
		print("AUDIT component_hash key=%s->%s polygon=%d->%d holes=%d->%d alley=%d->%d loop=%d->%d" % [
			str(hash(String(key_name))), str(hash(String(key_name))),
			hash(ring_before), hash(ring_after),
			hash(_holes(before_block)), hash(_holes(after_block)),
			hash(bool(before_block.get("alley", false))), hash(bool(after_block.get("alley", false))),
			hash(_loop_sig(before_block)), hash(_loop_sig(after_block)),
		])
		var canonical_before := _canonical_ring(ring_before)
		var canonical_after := _canonical_ring(ring_after)
		print("AUDIT canonical_ring_hash %d->%d equal=%s (start at smallest point)" % [
			hash(canonical_before), hash(canonical_after),
			str(canonical_before == canonical_after),
		])

	# --- items before/after ---------------------------------------------------------------
	var lots_before := _lots_of(cold, key)
	var lots_after := _lots_of(result, key)
	var items_before := _items_fingerprint(lots_before)
	var items_after := _items_fingerprint(lots_after)
	print("AUDIT items before=%d after=%d sum_area=%.4f->%.4f same_keys=%s same_polygons=%s" % [
		int(items_before["count"]), int(items_after["count"]),
		float(items_before["area"]), float(items_after["area"]),
		str((items_before["keys"] as Array) == (items_after["keys"] as Array)),
		str((items_before["polys"] as Array) == (items_after["polys"] as Array)),
	])
	if (items_before["keys"] as Array) != (items_after["keys"] as Array):
		var before_set := _as_set(items_before["keys"])
		var after_set := _as_set(items_after["keys"])
		print("AUDIT items keys_only_before=%s keys_only_after=%s" % [
			str(_not_in(items_before["keys"], after_set)),
			str(_not_in(items_after["keys"], before_set)),
		])


# --- rings ---------------------------------------------------------------------------------

func _ring(block: Dictionary) -> PackedVector2Array:
	var raw: Variant = block.get("polygon", PackedVector2Array())
	return raw if raw is PackedVector2Array else PackedVector2Array()


func _holes(block: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for raw in (block.get("holes", []) as Array):
		if raw is PackedVector2Array:
			out.append(raw)
	return out


func _ring_bytes(block: Dictionary) -> String:
	return var_to_str(_ring(block))


func _holes_bytes(block: Dictionary) -> String:
	return var_to_str(_holes(block))


func _holes_set(block: Dictionary) -> Array:
	var out: Array = []
	for hole in _holes(block):
		out.append(_sorted_points(hole))
	out.sort()
	return out


func _compare_rings(a: PackedVector2Array, b: PackedVector2Array) -> Dictionary:
	return {
		"bytes": var_to_str(a) == var_to_str(b),
		"set": _sorted_points(a) == _sorted_points(b),
		"rotation": _cyclic_shift(a, b),
		"reversal": _cyclic_shift(a, _reversed(b)),
		"area_a": Geom2D.signed_area(a),
		"area_b": Geom2D.signed_area(b),
	}


func _sorted_points(ring: PackedVector2Array) -> Array[String]:
	var out: Array[String] = []
	for point in ring:
		out.append("%.9f,%.9f" % [point.x, point.y])
	out.sort()
	return out


func _cyclic_shift(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	if a.is_empty():
		return true
	for start in a.size():
		if not a[start].is_equal_approx(b[0]):
			continue
		var same := true
		for index in b.size():
			if not a[(start + index) % a.size()].is_equal_approx(b[index]):
				same = false
				break
		if same:
			return true
	return false


func _reversed(ring: PackedVector2Array) -> PackedVector2Array:
	var out := ring.duplicate()
	out.reverse()
	return out


## Start the ring at its lexicographically smallest point. Two rings that differ only by
## where Clipper re-started them get the same canonical array (this is a measurement of
## "same geometry, different representation", not a proposed cache key).
func _canonical_ring(ring: PackedVector2Array) -> PackedVector2Array:
	if ring.is_empty():
		return ring
	var best := 0
	for index in ring.size():
		if ring[index].x < ring[best].x - EPS:
			best = index
			continue
		if absf(ring[index].x - ring[best].x) <= EPS and ring[index].y < ring[best].y - EPS:
			best = index
	var out := PackedVector2Array()
	for index in ring.size():
		out.append(ring[(best + index) % ring.size()])
	return out


func _rect_distance(rect: Rect2, point: Vector2) -> float:
	if rect.has_area() and rect.has_point(point):
		return 0.0
	var dx := maxf(maxf(rect.position.x - point.x, point.x - rect.end.x), 0.0)
	var dy := maxf(maxf(rect.position.y - point.y, point.y - rect.end.y), 0.0)
	return sqrt(dx * dx + dy * dy)


func _centroid(ring: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for point in ring:
		sum += point
	if ring.is_empty():
		return Vector2.ZERO
	return sum / float(ring.size())


func _bounds(ring: PackedVector2Array) -> Rect2:
	if ring.is_empty():
		return Rect2()
	var rect := Rect2(ring[0], Vector2.ZERO)
	for point in ring:
		rect = rect.expand(point)
	return rect


## Recomputes `BlockExtractor._block_key()` from the block's own frontage stretches, so the
## probe can say whether the key is an edge-set identity or a geometric fingerprint.
func _key_from_loop(loop: Dictionary) -> String:
	var keys: Array[String] = []
	for raw in (loop.get("stretches", []) as Array):
		if not (raw is Dictionary):
			continue
		var edge_key := StringName(str((raw as Dictionary).get("edge_key", &"")))
		if edge_key == &"":
			continue
		var label := String(edge_key)
		if not keys.has(label):
			keys.append(label)
	keys.sort()
	var joined := ",".join(keys)
	if joined.is_empty():
		var points: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
		var centroid := _centroid(points)
		joined = "centroid:%.3f,%.3f" % [centroid.x, centroid.y]
	return "block_%s" % _extractor.call("stable_hash", joined)


func _loop_sig(block: Dictionary) -> Array:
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


## For a remnant that exists only after the gesture: how much of the PREVIOUS remnant's land
## it keeps, how much of that land now sits in a block, and the residual. A fracture that
## adds up means the region was re-partitioned (the drag moved the band that bounded it),
## not that new land appeared or that the ring was merely re-started.
func _fracture(
	key: String,
	after_all: Array,
	before_all: Array,
	result: Dictionary,
	cold: Dictionary,
	moved_key: StringName
) -> void:
	var new_block := _find_block(after_all, key)
	var new_ring := _ring(new_block)
	var old_key := ""
	var best := INF
	var new_centre := _centroid(new_ring)
	for raw in before_all:
		var block: Dictionary = raw
		if not bool(block.get("remnant", false)):
			continue
		var distance := new_centre.distance_to(_centroid(_ring(block)))
		if distance < best:
			best = distance
			old_key = String(block.get("key", &""))
	var old_block := _find_block(before_all, old_key)
	var old_ring := _ring(old_block)
	if old_ring.is_empty():
		return
	var new_area := absf(Geom2D.signed_area(new_ring))
	var old_area := absf(Geom2D.signed_area(old_ring))
	var kept := 0.0
	for part in Geometry2D.intersect_polygons(new_ring, old_ring):
		kept += absf(Geom2D.signed_area(part))
	var absorbed := 0.0
	for raw in after_all:
		var block: Dictionary = raw
		if bool(block.get("remnant", false)):
			continue
		for part in Geometry2D.intersect_polygons(old_ring, _ring(block)):
			absorbed += absf(Geom2D.signed_area(part))
	print("FRACTURE new=%s area=%.4f inside_old=%s kept=%.4f" % [
		key, new_area, old_key, kept,
	])
	print("FRACTURE old=%s area=%.4f kept_in_new=%.4f absorbed_by_blocks=%.4f residual=%.4f" % [
		old_key, old_area, kept, absorbed, old_area - kept - absorbed,
	])
	print("FRACTURE old_centre=%s old_fingerprint=%s new_fingerprint=%s" % [
		_centroid(old_ring), _fingerprint(old_block), _fingerprint(new_block),
	])
	var graph: Dictionary = result.get("street_graph", {})
	var graph_before: Dictionary = cold.get("street_graph", {})
	for raw in (graph.get("edges", []) as Array):
		var edge: Dictionary = raw
		if StringName(str(edge.get("a", &""))) != moved_key \
				and StringName(str(edge.get("b", &""))) != moved_key:
			continue
		var points: Variant = edge.get("points", PackedVector2Array())
		if not (points is PackedVector2Array) or (points as PackedVector2Array).size() < 2:
			continue
		var half := float(edge.get("half_width", 0.0))
		var distance := _distance_to_polyline(new_centre, points)
		var before_points := _edge_points(graph_before, String(edge.get("key", &"")))
		var before_distance := _distance_to_polyline(new_centre, before_points) \
			if before_points.size() >= 2 else -1.0
		print("FRACTURE edge=%s half_width=%.3f centroid_distance=%.3f (before %.3f) beyond_band=%.3f" % [
			str(edge.get("key", &"")), half, distance, before_distance, distance - half,
		])
	_fate(old_block, result)


## Where the old remnant's land went: sampled membership in the AFTER blocks and in the
## AFTER road reserve (car-class bands + junction discs, built from the graph only). A
## non-zero `neither` would be genuinely dropped land, which would make the test's invariant
## a real defect report instead of a diagnostic-set gap.
func _fate(old_block: Dictionary, result: Dictionary) -> void:
	var ring := _ring(old_block)
	if ring.is_empty():
		return
	var bounds := _bounds(ring)
	var graph: Dictionary = result.get("street_graph", {})
	var bands: Array[Dictionary] = []
	var widest: Dictionary = {}
	for raw in (graph.get("edges", []) as Array):
		var edge: Dictionary = raw
		var cls := StringName(str(edge.get("class", &"")))
		var half := float(edge.get("half_width", 0.0))
		if half <= 0.0 or cls == &"bike" or cls == &"walk":
			continue
		var points: Variant = edge.get("points", PackedVector2Array())
		if points is PackedVector2Array and (points as PackedVector2Array).size() >= 2:
			bands.append({"points": points, "half": half})
		for endpoint in [edge.get("a", &""), edge.get("b", &"")]:
			var node_key := StringName(str(endpoint))
			widest[node_key] = maxf(float(widest.get(node_key, 0.0)), half)
	var discs: Array[Dictionary] = []
	for raw in (graph.get("nodes", []) as Array):
		var node: Dictionary = raw
		var key := StringName(str(node.get("key", &"")))
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if pos is Vector2 and float(widest.get(key, 0.0)) > 0.0:
			discs.append({"pos": pos, "radius": float(widest[key])})
	var blocks: Array = (result.get("_blocks_cache", {}) as Dictionary).get("blocks", [])
	var step := 0.25
	var counts := {"block": 0, "road": 0, "neither": 0}
	var neither_points: Array[Vector2] = []
	var y := bounds.position.y
	while y <= bounds.end.y:
		var x := bounds.position.x
		while x <= bounds.end.x:
			var point := Vector2(x, y)
			if Geometry2D.is_point_in_polygon(point, ring):
				var state := "neither"
				for raw in blocks:
					if _covers(raw as Dictionary, point):
						state = "block"
						break
				if state == "neither":
					for band in bands:
						if _distance_to_polyline(point, band["points"]) <= float(band["half"]):
							state = "road"
							break
				if state == "neither":
					for disc in discs:
						if point.distance_to(disc["pos"]) <= float(disc["radius"]):
							state = "road"
							break
				counts[state] += 1
				if state == "neither":
					neither_points.append(point)
			x += step
		y += step
	var total: int = int(counts["block"]) + int(counts["road"]) + int(counts["neither"])
	var per_sample := step * step
	print("FATE samples=%d grid=%.2fm block=%.2f road=%.2f neither=%.2f m2" % [
		total, step, float(counts["block"]) * per_sample, float(counts["road"]) * per_sample,
		float(counts["neither"]) * per_sample,
	])
	if not neither_points.is_empty():
		var first := neither_points[0]
		var last := neither_points[neither_points.size() - 1]
		print("FATE neither_span=%s .. %s (first/last sample)" % [first, last])


func _covers(block: Dictionary, point: Vector2) -> bool:
	if not Geometry2D.is_point_in_polygon(point, _ring(block)):
		return false
	for hole in _holes(block):
		if Geometry2D.is_point_in_polygon(point, hole):
			return false
	return true


func _frontage(block: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var loop: Variant = block.get("loop", null)
	if not (loop is Dictionary):
		return out
	for raw in ((loop as Dictionary).get("stretches", []) as Array):
		if raw is Dictionary:
			out.append(String((raw as Dictionary).get("edge_key", &"")))
	return out


## The string a remnant key is hashed from, so the log states the fingerprint itself.
func _fingerprint(block: Dictionary) -> String:
	var ring := _ring(block)
	if ring.is_empty():
		return "-"
	if not bool(block.get("remnant", false)):
		return "e:%s" % ",".join(_frontage(block))
	var centre := _centroid(ring)
	return "%.1f,%.1f,%.1f" % [centre.x, centre.y, absf(Geom2D.signed_area(ring))]


func _edge_points(graph: Dictionary, key: String) -> PackedVector2Array:
	for raw in (graph.get("edges", []) as Array):
		var edge: Dictionary = raw
		if String(edge.get("key", &"")) == key:
			var points: Variant = edge.get("points", PackedVector2Array())
			if points is PackedVector2Array:
				return points
	return PackedVector2Array()


func _distance_to_polyline(point: Vector2, points: PackedVector2Array) -> float:
	var best := INF
	for index in points.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(point, points[index], points[index + 1])
		best = minf(best, point.distance_to(closest))
	return best


# --- blocks and items ----------------------------------------------------------------------

func _find_block(blocks: Array, key: String) -> Dictionary:
	for raw in blocks:
		var block: Dictionary = raw
		if String(block.get("key", &"")) == key:
			return block
	return {}


func _key_list(blocks: Array) -> Array[String]:
	var out: Array[String] = []
	for raw in blocks:
		out.append(String((raw as Dictionary).get("key", &"")))
	return out


func _block_table(label: String, result: Dictionary) -> void:
	var blocks: Array = (result.get("_blocks_cache", {}) as Dictionary).get("blocks", [])
	if blocks.is_empty():
		blocks = result.get("blocks", [])
	var total := 0.0
	for raw in blocks:
		var block: Dictionary = raw
		var ring := _ring(block)
		var area := absf(Geom2D.signed_area(ring))
		total += area
		var lots: Array = _lots_of(result, String(block.get("key", &"")))
		print("PROBE %s block=%s area=%.2f points=%d holes=%d remnant=%s lots=%d bounds=%s" % [
			label, str(block.get("key", &"")), area, ring.size(), _holes(block).size(),
			str(bool(block.get("remnant", false))), lots.size(), _bounds(ring),
		])
	print("PROBE %s blocks=%d area_total=%.2f" % [label, blocks.size(), total])


func _lots_of(result: Dictionary, key: String) -> Array:
	var out: Array = []
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		if StringName(str(lot.get("block_key", &""))) == StringName(key):
			out.append(lot)
	return out


func _items_fingerprint(lots: Array) -> Dictionary:
	var keys: Array[String] = []
	var polys: Array[String] = []
	var area := 0.0
	for raw in lots:
		var lot: Dictionary = raw
		keys.append(String(lot.get("key", &"")))
		var poly: Variant = lot.get("polygon", PackedVector2Array())
		if poly is PackedVector2Array:
			area += absf(Geom2D.signed_area(poly))
			polys.append(var_to_str(poly))
	keys.sort()
	polys.sort()
	return {"count": lots.size(), "keys": keys, "polys": polys, "area": area}


# --- small helpers -------------------------------------------------------------------------

func _as_set(values: Array) -> Dictionary:
	var out: Dictionary = {}
	for value in values:
		out[String(value)] = true
	return out


func _names(values: Array) -> Array[String]:
	var out: Array[String] = []
	for value in values:
		out.append(String(value))
	return out


func _not_in(values: Array, present: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for value in values:
		if not present.has(String(value)):
			out.append(String(value))
	return out
