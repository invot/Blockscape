extends SceneTree
## CP4.5 follow-up - does the REAL session publish all five preset rows, with
## thumbnails, and does pressing a preset through it load five different plans?
##
## Headless. Machine-readable: writes `cp45_session_probe.json` beside itself and
## prints PASS/FAIL plus a non-zero exit code when any check fails.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s \
##     res://agent-runs/community-planner/wave-4/evidence/cp45_session_probe.gd
##
## This probe touches no HUD and no shared UI: it is the session half of the seam.

const OUT_DIR := "res://agent-runs/community-planner/wave-4/evidence"
const SESSION_PATH := "res://systems/community/CommunityPlannerSession.gd"
const EXPECTED: Array[StringName] = [
	&"garden_suburb", &"alley_grid", &"courts", &"town_centre", &"row_streets",
]
const OWNED := ["pattern", "block_length_m", "lot_width_m", "lot_depth_m", "curviness",
	"rear_alleys", "garage", "greenway"]

var _failures: Array[String] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var script := load(SESSION_PATH) as GDScript
	if script == null or not script.can_instantiate():
		_fail("the real session script does not load")
		_report({})
		return
	var session: Object = script.new()

	var baseline: Dictionary = session.call("get_planner_snapshot")
	var rows: Variant = baseline.get("presets", [])
	_check(rows is Array and (rows as Array).size() == 5, "the session publishes five preset rows")
	var report_rows: Array = []
	var seen_ids: Array[StringName] = []
	if rows is Array:
		for raw in rows as Array:
			if not (raw is Dictionary):
				_fail("a preset row is not a Dictionary")
				continue
			var row: Dictionary = raw
			var id := StringName(str(row.get("id", &"")))
			seen_ids.append(id)
			var thumbnail: Variant = row.get("thumbnail", {})
			var streets: Variant = (thumbnail as Dictionary).get("streets", []) if thumbnail is Dictionary else []
			var lots: Variant = (thumbnail as Dictionary).get("lots", []) if thumbnail is Dictionary else []
			_check(not String(row.get("label", "")).is_empty(), "row %s has a readable label" % id)
			_check(not String(row.get("description", "")).is_empty(), "row %s has a description" % id)
			_check(thumbnail is Dictionary and not (thumbnail as Dictionary).is_empty(),
				"row %s carries a thumbnail through the session snapshot" % id)
			_check(streets is Array and (streets as Array).size() > 0, "row %s thumbnail has streets" % id)
			_check(lots is Array and (lots as Array).size() > 0, "row %s thumbnail has lots" % id)
			report_rows.append({
				"id": String(id),
				"label": String(row.get("label", "")),
				"description": String(row.get("description", "")),
				"streets": (streets as Array).size() if streets is Array else 0,
				"lots": (lots as Array).size() if lots is Array else 0,
				"thumbnail_signature": _hash((thumbnail as Dictionary).get("lots", [])),
			})
	_check(seen_ids == EXPECTED, "the session publishes the five ids in order")

	var applied: Array = []
	var signatures: Dictionary = {}
	for id in EXPECTED:
		var accepted: bool = session.call("request_planner_action", &"apply_preset", {"id": id})
		_check(accepted, "the session applies %s" % id)
		var snapshot: Dictionary = session.call("get_planner_snapshot")
		var params: Dictionary = snapshot.get("params", {})
		var plan: Dictionary = session.call("get_plan_snapshot")
		var edge_area := 0.0
		var edges: Array = plan.get("edges", []) as Array
		if edges.size() >= 3:
			edge_area = absf(Geom2D.signed_area(ArcEdgeMath.boundary_polygon(edges)))
		var signature := ""
		for key in OWNED:
			signature += "%s=%s;" % [key, str(params.get(key, ""))]
		signature += "seed=%d;zones=%d;area=%.0f" % [
			int(snapshot.get("seed", -1)), (plan.get("zones", []) as Array).size(), edge_area,
		]
		_check(not signatures.has(signature), "%s produces its own plan, not another preset's" % id)
		signatures[signature] = String(id)
		_check(is_equal_approx(edge_area, 19200.0), "%s loads the closed 160 x 120 m fixture" % id)
		applied.append({
			"id": String(id),
			"params": params,
			"seed": int(snapshot.get("seed", -1)),
			"zones": (plan.get("zones", []) as Array).size(),
			"boundary_area_m2": edge_area,
			"active": bool(snapshot.get("active", false)),
			"signature": signature,
		})
	_check(signatures.size() == EXPECTED.size(), "all five presets are distinct through the session")

	var payload := {
		"engine": String(Engine.get_version_info()["string"]),
		"presets": report_rows,
		"applied": applied,
		"failures": _failures,
	}
	_report(payload)


func _hash(value: Variant) -> String:
	return BlockExtractor.stable_hash(var_to_str(value))


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   %s" % what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failures.append(what)
	print("  FAIL %s" % what)


func _report(payload: Dictionary) -> void:
	var path := OUT_DIR + "/cp45_session_probe.json"
	if not payload.is_empty():
		payload["failures"] = _failures
		var file := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
		if file == null:
			_failures.append("cannot write %s" % path)
		else:
			file.store_string(JSON.stringify(payload, "  ", true) + "\n")
			file.close()
			print("  wrote %s" % path)
	if _failures.is_empty():
		print("PROBE PASS cp45_session_presets")
		quit(0)
		return
	print("PROBE FAIL cp45_session_presets (%d failures)" % _failures.size())
	quit(1)
