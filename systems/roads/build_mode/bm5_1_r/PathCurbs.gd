class_name PathCurbs
extends RefCounted
## Driveways stay where they are when a public path cuts their street in two (BM5.1). A curb
## plan names its street by id and by distance along it, and both change with the cut.
## {} everywhere means: nothing to do.

const ALONG := ["s", "cut_start_m", "cut_end_m", "curb_start_m", "curb_end_m", "lot_start_m", "lot_end_m"]


static func capture(network: RoadNetwork, plan: Dictionary) -> Dictionary:
	if not plan.has("path") or RoadService.get_network() != network or RoadService.get_curb_plan_count() == 0:
		return {}
	return RoadService.capture_curb_state()


static func restore(network: RoadNetwork, state: Dictionary) -> void:
	if state.is_empty() or RoadService.get_network() != network:
		return
	if RoadService.capture_curb_state() != state:
		RoadService.restore_curb_state(state)


## Move every driveway of a street that was cut to the piece that carries it now.
static func carry(network: RoadNetwork, before: Dictionary, graph: Dictionary) -> Dictionary:
	if before.is_empty():
		return {}
	var rows: Array = []
	var changed := false
	for row: Dictionary in before["plans"]:
		if network.get_segment(StringName(str(row["segment_id"]))) != null:
			rows.append(row)
			continue
		changed = true
		var moved := _moved(network, row, graph)
		if not moved.is_empty() and bool(DrivewayCurbPlan.validate(network, moved, rows)["ok"]):
			rows.append(moved)
	var after := {"version": before["version"], "plans": rows}
	if changed:
		RoadService.restore_curb_state(after)
		after = RoadService.capture_curb_state()
	return after


static func _moved(network: RoadNetwork, row: Dictionary, graph: Dictionary) -> Dictionary:
	for old: Dictionary in graph["segments"]:
		if old["id"] != str(row["segment_id"]):
			continue
		var street := RoadSegment.new()
		street.control_points = old["points"]
		var middle := street.sample_point(float(row["s"]))
		var spot := Vector2(middle.x, middle.z)
		for piece in network.get_segments():
			if piece.profile == null or piece.profile.is_path():
				continue
			var found := PathShape.nearest(piece.get_plan_polyline(), spot)
			if float(found["distance"]) > 0.05:
				continue
			var shift := float(found["d"]) - float(row["s"])
			if float(row["cut_start_m"]) + shift < -0.001 or float(row["cut_end_m"]) + shift > piece.get_length() + 0.001:
				continue
			var out := row.duplicate(true)
			out["segment_id"] = String(piece.id)
			for key: String in ALONG:
				out[key] = float(row[key]) + shift
			out["road_key"] = DrivewayCurbPlan.road_key(piece)
			return out
	return {}
