extends SceneTree
## CP5.3 measurement probe - three fixtures, four paths each (cold, warm, lot edit,
## street drag). Headless, no autoload and no scene: it only loads the pure pipeline.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://systems/community/pipeline/dev/cp53_probe.gd
##
## Prints one line per path and writes the same numbers as JSON next to the report, so
## the "before" run and the "after" run can be diffed. Fixtures and measurements mirror
## `tests/test_cp53_perf.gd`; the test is the gate and this probe is the evidence.
##
## A `-s` script is compiled BEFORE the autoloads exist, and `PlanEvaluator` reaches
## `GapAlleyModule`, which names `EventBus`. So nothing here is typed or named statically:
## every planner script is `load()`ed inside `_initialize()`, after the tree is up.

const OUT_PATH := "res://agent-runs/community-planner/wave-5/evidence/cp53_timings.json"
const FIXTURES: Array[String] = ["grid_150", "mixed_400", "courts"]

var _evaluator: GDScript = null
var _golden: GDScript = null


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	_golden = load("res://systems/community/pipeline/PlanGolden.gd") as GDScript
	if _evaluator == null or _golden == null:
		push_error("cp53_probe: cannot load the planner pipeline")
		quit(1)
		return
	var report := {
		"engine": str(Engine.get_version_info().get("string", "")),
		"measured_at_msec": int(Time.get_unix_time_from_system()),
		"fixtures": {},
	}
	for name in FIXTURES:
		var row := _measure(name)
		report["fixtures"][name] = row
		print("PERF %s: %d lots, %d blocks | cold %.1f ms, warm %.1f ms, lot %.1f ms, drag %.1f ms" % [
			name, int(row["lots"]), int(row["blocks"]), float(row["cold_ms"]),
			float(row["warm_ms"]), float(row["lot_ms"]), float(row["drag_ms"]),
		])
		print("PERF %s: tile_calls cold %d, lot %d, drag %d | sig %s" % [
			name, int(row["cold_tile_calls"]), int(row["lot_tile_calls"]),
			int(row["drag_tile_calls"]), str(row["signature"]),
		])
		print("PERF %s stages: cold %s" % [name, str(row["cold_stages"])])
		print("PERF %s stages: warm %s" % [name, str(row["warm_stages"])])
		print("PERF %s stages: lot  %s" % [name, str(row["lot_stages"])])
		print("PERF %s stages: drag %s" % [name, str(row["drag_stages"])])
		_write(OUT_PATH, report)
	print("PROBE OK -> %s" % OUT_PATH)
	quit(0)


func _measure(name: String) -> Dictionary:
	var snapshot := _snapshot(name)
	var started := Time.get_ticks_usec()
	var cold: Dictionary = _evaluator.call("evaluate", snapshot)
	var cold_ms := _ms_since(started)
	started = Time.get_ticks_usec()
	var warm: Dictionary = _evaluator.call("evaluate", snapshot, cold)
	var warm_ms := _ms_since(started)
	var lot_edited := snapshot.duplicate(true)
	lot_edited["overrides"] = [{
		"kind": &"set_lot_garage", "lot_key": _first_lot_key(cold), "garage": &"side_turn",
	}]
	started = Time.get_ticks_usec()
	var lots: Dictionary = _evaluator.call("evaluate", lot_edited, warm)
	var lot_ms := _ms_since(started)
	var drag_edited := snapshot.duplicate(true)
	drag_edited["overrides"] = [_drag_record(cold)]
	started = Time.get_ticks_usec()
	var drag: Dictionary = _evaluator.call("evaluate", drag_edited, warm)
	var drag_ms := _ms_since(started)
	return {
		"cold_ms": cold_ms,
		"warm_ms": warm_ms,
		"lot_ms": lot_ms,
		"drag_ms": drag_ms,
		"lots": int((cold.get("counts", {}) as Dictionary).get("lots", 0)),
		"blocks": int((cold.get("counts", {}) as Dictionary).get("blocks", 0)),
		"cold_tile_calls": _tile_calls(cold),
		"lot_tile_calls": _tile_calls(lots),
		"drag_tile_calls": _tile_calls(drag),
		"cold_stages": cold.get("timings_usec", {}),
		"warm_stages": warm.get("timings_usec", {}),
		"lot_stages": lots.get("timings_usec", {}),
		"drag_stages": drag.get("timings_usec", {}),
		"signature": str(_golden.call("signature", cold)),
		"warm_signature_matches": str(_golden.call("signature", warm)) == str(_golden.call("signature", cold)),
		"graph_reused_lot_edit": bool((_evaluator.call("incremental_report", lots) as Dictionary).get("graph_reused", false)),
		"lot_signature": str(_golden.call("signature", lots)),
		"drag_signature": str(_golden.call("signature", drag)),
	}


## `tile_calls` is CP5.3 instrumentation; before it exists the block count is the only
## number available, so a "before" run reports that instead of 0.
func _tile_calls(result: Dictionary) -> int:
	var report: Dictionary = _evaluator.call("incremental_report", result)
	if int(report.get("blocks", 0)) == 0:
		return int((result.get("counts", {}) as Dictionary).get("blocks", 0))
	return int(report.get("tile_calls", 0))


func _ms_since(started_usec: int) -> float:
	return float(Time.get_ticks_usec() - started_usec) / 1000.0


func _write(path: String, report: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cp53_probe: cannot write %s" % path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()


# --- fixtures ------------------------------------------------------------------------------

func _snapshot(name: String) -> Dictionary:
	match name:
		"grid_150":
			return _rect_snapshot(150.0, 150.0, {
				"pattern": "grid", "lot_width_m": 9.1, "block_length_m": 90.0,
			}, 2, [])
		"mixed_400":
			return _rect_snapshot(400.0, 400.0, {
				"pattern": "mixed", "seed": 7, "lot_width_m": 12.0, "lot_depth_m": 20.0,
				"block_length_m": 120.0, "curviness": 0.45, "rear_alleys": true,
			}, 3, [
				{"key": &"zone_park", "category": 2, "origin": Vector2(40, 40),
					"width": 70.0, "depth": 60.0},
				{"key": &"zone_shops", "category": 1, "origin": Vector2(250, 280),
					"width": 90.0, "depth": 60.0},
			])
		_:
			var library := load("res://systems/community/generation/PresetLibrary.gd") as GDScript
			var snapshot: Dictionary = library.call("plan_snapshot", &"courts")
			snapshot["revision"] = 1
			return snapshot


func _rect_snapshot(
	width: float, depth: float, params: Dictionary, entries: int, zones: Array
) -> Dictionary:
	var plan_script := load("res://data/community/CommunityPlan.gd") as GDScript
	var edge_script := load("res://data/community/CommunityEdge.gd") as GDScript
	var entry_script := load("res://data/community/EntryNode.gd") as GDScript
	var params_script := load("res://data/community/PlanParams.gd") as GDScript
	var zone_script := load("res://data/community/CustomZonePlan.gd") as GDScript
	var plan: Resource = plan_script.new()
	plan.set("id", &"plan_cp53")
	plan.set("name", "CP5.3 fixture")
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(width, 0), Vector2(width, depth), Vector2(0, depth),
	]
	var plan_edges: Array = plan.get("edges")
	for index in corners.size():
		plan_edges.append(_edge(edge_script, corners[index], corners[(index + 1) % corners.size()]))
	var plan_entries: Array = plan.get("entries")
	for index in entries:
		var entry: Resource = entry_script.new()
		entry.set("id", StringName("entry_%d" % index))
		entry.set("edge_index", index % corners.size())
		entry.set("t_along_edge", 0.35 + 0.2 * float(index))
		entry.set("mode", EntryNode.Mode.ROAD)
		plan_entries.append(entry)
	plan.set("params", params_script.call("from_dict", params))
	var plan_zones: Array = plan.get("zones")
	for row in zones:
		var zone: Resource = zone_script.new()
		zone.set("key", StringName(str(row["key"])))
		zone.set("category", int(row["category"]))
		var origin: Vector2 = row["origin"]
		var zone_edges: Array = zone.get("edges")
		zone_edges.append(_edge(edge_script, origin, origin + Vector2(float(row["width"]), 0)))
		zone_edges.append(_edge(edge_script, origin + Vector2(float(row["width"]), 0),
			origin + Vector2(float(row["width"]), float(row["depth"]))))
		zone_edges.append(_edge(edge_script, origin + Vector2(float(row["width"]), float(row["depth"])),
			origin + Vector2(0, float(row["depth"]))))
		zone_edges.append(_edge(edge_script, origin + Vector2(0, float(row["depth"])), origin))
		zone.set("params", zone_script.call("default_params", int(row["category"])))
		plan_zones.append(zone)
	var out: Dictionary = plan.call("to_snapshot")
	out["revision"] = 1
	return out


func _edge(edge_script: GDScript, start: Vector2, end: Vector2) -> Resource:
	var edge: Resource = edge_script.new()
	edge.set("start", start)
	edge.set("end", end)
	return edge


## The first street node a drag would move: a junction, so moving it bends real edges.
func _drag_record(result: Dictionary) -> Dictionary:
	var graph: Dictionary = result.get("street_graph", {})
	for raw in (graph.get("nodes", []) as Array):
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) != &"junction":
			continue
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if not (pos is Vector2):
			continue
		return {
			"kind": &"move_node", "key": StringName(str(node.get("key", &""))),
			"pos": (pos as Vector2) + Vector2(0, 6),
		}
	return {"kind": &"delete_edge", "key": &"none"}


func _first_lot_key(result: Dictionary) -> StringName:
	for raw in (result.get("lots", []) as Array):
		return StringName(str((raw as Dictionary).get("key", &"")))
	return &""
