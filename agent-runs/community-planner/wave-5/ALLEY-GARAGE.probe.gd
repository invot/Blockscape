extends SceneTree
## ALLEY-GARAGE (read-only): every lot whose access is an alley must carry `rear_alley`.
##
## S2-PLAYABLE reported 24 lots with genuine alley access and 12 of them still on a front
## garage. This counts, on real evaluated plans with rear alleys on, every lot whose
## `frontage_stretches` include an alley (the resolved access path, including the fallback) and
## prints the garage it ended up with, plus the pinned lots so a user pin is visible.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/ALLEY-GARAGE.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/ALLEY-GARAGE.probe.log"


func _initialize() -> void:
	_note("start")
	_run("grid 200x200 rear alleys", _snapshot("grid", 200.0, 7, {"rear_alleys": true}))
	_run("mixed 400x400 rear alleys", _snapshot("mixed", 400.0, 7, {"rear_alleys": true}))
	_run("grid 200x200 no rear alleys (control)", _snapshot("grid", 200.0, 7, {"rear_alleys": false}))
	_run("grid 200x200 side_turn garages", _snapshot("grid", 200.0, 7, {
		"rear_alleys": true, "garage": "side_turn"}))
	_pin_case()
	_note("done")
	quit()


func _snapshot(pattern: String, size: float, seed_value: int, extra: Dictionary) -> Dictionary:
	var params := {
		"pattern": pattern, "seed": seed_value, "lot_width_m": 12.0, "lot_depth_m": 20.0,
		"block_length_m": 90.0, "curviness": 0.25,
	}
	for key in extra.keys():
		params[key] = extra[key]
	var plan := CommunityPlan.new()
	plan.id = &"alley_garage"
	plan.name = "ALLEY-GARAGE fixture"
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(size, 0), Vector2(size, size), Vector2(0, size),
	]
	for index in corners.size():
		plan.edges.append(_edge(corners[index], corners[(index + 1) % corners.size()]))
	for index in 3:
		var entry := EntryNode.new()
		entry.id = StringName("entry_%d" % index)
		entry.edge_index = index % corners.size()
		entry.t_along_edge = 0.35 + 0.2 * float(index)
		entry.mode = EntryNode.Mode.ROAD
		plan.entries.append(entry)
	plan.params = PlanParams.from_dict(params)
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return snapshot


func _edge(from_point: Vector2, to_point: Vector2) -> CommunityEdge:
	var edge := CommunityEdge.new()
	edge.start = from_point
	edge.end = to_point
	return edge


func _run(label: String, snapshot: Dictionary) -> void:
	var result := PlanEvaluator.evaluate(snapshot)
	var lots: Array = result.get("lots", []) as Array
	var alley_lots := 0
	var front_garage := 0
	var rear := 0
	var pinned := 0
	var missing := 0
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) != &"lot":
			continue
		var alley_stretch := false
		for entry_raw in lot.get("frontage_stretches", []) as Array:
			var entry: Dictionary = entry_raw
			if StringName(entry.get("kind", &"")) == FrontageLoop.KIND_ALLEY \
					and StringName(entry.get("edge_key", &"")) != &"":
				alley_stretch = true
				break
		if not alley_stretch:
			continue
		alley_lots += 1
		var garage := StringName(lot.get("garage", &""))
		if bool(lot.get("pinned", false)):
			pinned += 1
		if garage == &"rear_alley":
			rear += 1
		elif garage == &"front":
			front_garage += 1
		else:
			missing += 1
	_note("%s: lots=%d alley_access=%d rear_alley=%d front=%d other=%d pinned=%d" % [
		label, lots.size(), alley_lots, rear, front_garage, missing, pinned,
	])


## A user pin on an alley lot must survive: `set_lot_garage` is explicit, not a default.
func _pin_case() -> void:
	var snapshot := _snapshot("grid", 200.0, 7, {"rear_alleys": true})
	var first := PlanEvaluator.evaluate(snapshot)
	var target := ""
	var target_block := ""
	for raw in first.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(lot.get("garage", &"")) != &"rear_alley":
			continue
		target = str(lot.get("key", &""))
		target_block = str(lot.get("block_key", &""))
		break
	if target == "":
		_note("pin case: no alley lot in the fixture")
		return
	var override := {
		"kind": &"set_lot_garage", "block_key": StringName(target_block),
		"lot_key": StringName(target), "garage": &"front",
	}
	snapshot["overrides"] = [override]
	var pinned := PlanEvaluator.evaluate(snapshot)
	var garage := ""
	var is_pinned := false
	for raw in pinned.get("lots", []) as Array:
		var lot: Dictionary = raw
		if str(lot.get("key", &"")) != target:
			continue
		garage = str(lot.get("garage", &""))
		is_pinned = bool(lot.get("pinned", false))
	_note("pin case %s: garage=%s pinned=%s (want front/true)" % [
		target, garage, str(is_pinned)])


func _note(line: String) -> void:
	print(line)
	var file := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(line)
	file.close()
